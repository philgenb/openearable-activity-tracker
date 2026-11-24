import 'activity_models.dart';

/// Fills short data gaps of a run before the algorithms see them, and measures
/// the long ones as missing data.
///
/// Every gap resets the step detector, which then needs three new steps. Lost
/// Bluetooth packets therefore cost several times their own length. Gaps up to
/// [maxFillSeconds] are bridged by linear interpolation; longer ones could hide
/// a real stop and are only reported.
///
/// Only used during runs. Pure Dart and causal: a gap is filled as soon as the
/// first sample after it arrives.
class RunGapFiller {
  /// Shorter sample distances are handled by the filters of the algorithms,
  /// which treat only longer ones as a gap.
  static const minFillSeconds = 0.12;

  /// Longest gap that is filled. On a 10.6 km run with artificial gaps,
  /// filling helped up to here and made step counts worse above (see
  /// `docs/algorithmen/laufen.md`).
  static const maxFillSeconds = 0.6;

  /// Distance of filled samples, the usual 100 Hz.
  static const spacing = 0.01;

  /// A sensor time this far backwards is a clock restart. Smaller steps back
  /// are reordered packets. Same values as in the algorithms.
  static const maxClockJump = 0.5;

  /// A forward jump this much longer than the time since the last arrival is
  /// a changed sensor clock, not lost data.
  static const _clockTolerance = 5.0;

  /// Without arrival times (replay) a longer gap is a changed sensor clock,
  /// e.g. when it is synchronized.
  static const _maxPlausibleGap = 3600.0;

  MotionSample? _last;

  /// Forgets the last sample, so the time until the next one is no gap. For
  /// the start of a run and for pauses.
  void reset() => _last = null;

  /// Takes the next real sample. Returns the samples to insert before it and
  /// the seconds of missing data before it if that gap was too long to fill.
  ///
  /// [elapsedSeconds] is the wall-clock time since the previous arrival. It
  /// replaces the sensor time if the sensor clock changed, e.g. because the
  /// earable restarted.
  ({List<MotionSample> filled, double missingSeconds}) add(
    MotionSample sample, {
    double? elapsedSeconds,
  }) {
    const none = (filled: <MotionSample>[], missingSeconds: 0.0);
    final last = _last;
    if (last == null) {
      _last = sample;
      return none;
    }
    final dt = sample.seconds - last.seconds;
    if (dt <= 0 && dt >= -maxClockJump) return none;
    _last = sample;
    final clockChanged = dt < 0 ||
        (elapsedSeconds == null
            ? dt > _maxPlausibleGap
            : dt > elapsedSeconds + _clockTolerance);
    if (clockChanged) {
      final elapsed = elapsedSeconds ?? 0.0;
      return (
        filled: const [],
        missingSeconds: elapsed > maxFillSeconds ? elapsed : 0.0,
      );
    }
    if (dt > maxFillSeconds) return (filled: const [], missingSeconds: dt);
    if (dt <= minFillSeconds) return none;
    final intervals = (dt / spacing).round();
    MotionVector between(MotionVector a, MotionVector b, double share) =>
        a * (1 - share) + b * share;
    final gyroBefore = last.gyroscope, gyroAfter = sample.gyroscope;
    return (
      filled: [
        for (var i = 1; i < intervals; i++)
          MotionSample(
            last.seconds + dt * i / intervals,
            between(last.acceleration, sample.acceleration, i / intervals),
            gyroscope: gyroBefore == null || gyroAfter == null
                ? null
                : between(gyroBefore, gyroAfter, i / intervals),
            filled: true,
          ),
      ],
      missingSeconds: 0.0,
    );
  }
}
