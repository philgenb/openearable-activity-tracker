import 'dart:math' as math;
import 'activity_models.dart';
import 'push_up_detector.dart';
import 'run_tracker.dart';

/// Events from one sample. Counts are deltas, so UI throttling loses no events.
class ActivityUpdate {
  const ActivityUpdate({this.steps = 0, this.repetitions = 0, this.jump});
  final int steps, repetitions;
  final JumpAttempt? jump;
}

/// Causal, replayable first implementation of the core tracking algorithms.
///
/// Requires still calibration, SI units and strictly increasing sensor time.
/// Gaps reset partial movements, never confirmed counts. These heuristics need
/// ear-worn, participant-independent evaluation before accuracy claims.
class ActivityEngine {
  static const gravity = 9.80665;
  ActivityKind kind = ActivityKind.steps;
  bool calibrated = false;
  double calibrationProgress = 0;
  String phase = 'Stand still briefly';
  double movement = 0;
  String quality = 'Waiting for motion data';
  double? _lastTime;
  MotionVector _up = const MotionVector(0, 0, 1);
  MotionVector _calibrationSum = MotionVector.zero;
  double _calibrationSeconds = 0;
  int _calibrationSamples = 0;
  double _gravityMagnitude = gravity;
  double _smooth = 0;
  final _steps = _StepDetector();
  final _reps = _RepetitionDetector();
  final _pushUps = PushUpDetector();
  final _jumps = _JumpDetector();

  /// Validated calibration snapshot for reproducing a session offline.
  Map<String, double> get calibration =>
      {'x': _up.x, 'y': _up.y, 'z': _up.z, 'gravity': _gravityMagnitude};
  void restoreCalibration(Map<String, double> value) {
    final up = MotionVector(value['x'] ?? 0, value['y'] ?? 0, value['z'] ?? 0);
    final g = value['gravity'] ?? 0;
    if (!up.isFinite ||
        (up.length - 1).abs() > 0.05 ||
        !g.isFinite ||
        (g - gravity).abs() > 0.6) {
      throw ArgumentError('Invalid initial IMU calibration');
    }
    recalibrate();
    _up = up.unit;
    _gravityMagnitude = g;
    calibrated = true;
    calibrationProgress = 1;
  }

  /// Clears transient state on pause/reconnect, requiring a fresh still window.
  void recalibrate() {
    calibrated = false;
    calibrationProgress = 0;
    _lastTime = null;
    _calibrationSum = MotionVector.zero;
    _calibrationSeconds = 0;
    _calibrationSamples = 0;
    _resetMotion();
    phase = 'Stand still briefly';
  }

  /// Discards partial movements of all detectors, keeping the calibration.
  void _resetMotion() {
    _smooth = 0;
    movement = 0;
    _steps.reset();
    _reps.reset();
    _pushUps.reset();
    _jumps.reset();
  }

  /// Switching modes discards incomplete cycles and provisional steps.
  void select(ActivityKind next) {
    kind = next;
    _steps.reset();
    _reps.reset();
    _pushUps.reset();
    _jumps.reset();
    _smooth = 0;
    phase = next == ActivityKind.steps
        ? 'Tracking steps'
        : 'Hold the start position';
  }

  ActivityUpdate add(MotionSample s) {
    if (!s.seconds.isFinite ||
        !s.acceleration.isFinite ||
        (s.gyroscope != null && !s.gyroscope!.isFinite)) {
      recalibrate();
      quality = 'Invalid sample · stand still';
      return const ActivityUpdate();
    }
    final previousTime = _lastTime;
    final dt = previousTime == null ? 0.01 : s.seconds - previousTime;
    // Duplicate/out-of-order packets must not advance any detector.
    if (dt <= 0 && dt >= -0.5) return const ActivityUpdate();
    if (previousTime != null && (dt < -0.5 || dt > 0.12)) {
      // Gap or clock restart: drop partial movements but keep the gravity
      // calibration. Requiring a new still window here stopped all counting
      // during a run after a single 0.2 s BLE gap; the complementary filter
      // below re-aligns the gravity direction while moving.
      _resetMotion();
      _lastTime = s.seconds;
      quality = dt < 0 ? 'Sensor clock restarted' : 'Data gap';
      return const ActivityUpdate();
    }
    _lastTime = s.seconds;
    final magnitude = s.acceleration.length;
    final angularSpeed = s.gyroscope?.length ?? 0;
    final clipped = [s.acceleration.x, s.acceleration.y, s.acceleration.z]
        .any((v) => v.abs() >= 19.4); // OE2 compact IMU format is ±2 g.
    if (!calibrated) {
      final still = (magnitude - gravity).abs() < 0.55 && angularSpeed < 0.18;
      if (!still || dt > 0.12) {
        _calibrationSum = MotionVector.zero;
        _calibrationSamples = 0;
        _calibrationSeconds = 0;
      } else {
        _calibrationSeconds += dt;
        _calibrationSum = _calibrationSum + s.acceleration;
        _calibrationSamples++;
      }
      calibrationProgress = (_calibrationSeconds / 1.5).clamp(0, 1);
      if (_calibrationSeconds >= 1.5 && _calibrationSamples >= 50) {
        final mean = _calibrationSum * (1 / _calibrationSamples);
        _up = mean.unit;
        _gravityMagnitude = mean.length;
        calibrated = true;
      }
      quality = calibrated ? 'Signal ready' : 'Stand still briefly';
      return const ActivityUpdate();
    }
    // Complementary gravity direction: gyro propagation plus slow correction
    // only near 1 g. This avoids interpreting a head turn as vertical motion.
    if (s.gyroscope != null) {
      _up = (_up - s.gyroscope!.cross(_up) * dt).unit;
    }
    if ((magnitude - _gravityMagnitude).abs() < 1.2) {
      final a = dt / (2.5 + dt);
      _up = (_up * (1 - a) + s.acceleration.unit * a).unit;
    }
    // Only tilting (nodding, leaning) distorts the projected vertical signal.
    // Yaw around the gravity axis, e.g. shaking the head while walking, does
    // not, so it must not suppress step peaks.
    final gyro = s.gyroscope;
    final yawRate = gyro == null ? 0.0 : gyro.dot(_up);
    final tiltRate = gyro == null ? 0.0 : (gyro - _up * yawRate).length;
    final vertical = s.acceleration.dot(_up) - _gravityMagnitude;
    _smooth += dt / (0.055 + dt) * (vertical - _smooth);
    movement = _smooth;
    quality = clipped
        ? 'Impact clipped'
        : dt > 0.035
            ? 'Low sample rate'
            : 'Steady signal';
    JumpAttempt? jump;
    if (s.filled) {
      // Interpolated samples are for steps only. A gap discards a jump, as it
      // does without filling; an invented still phase or flight must not
      // create one.
      _jumps.reset();
    } else if (kind == ActivityKind.steps || kind == ActivityKind.jumps) {
      jump = _jumps.add(s.seconds, magnitude, angularSpeed, dt, clipped);
    }
    if (kind == ActivityKind.steps) {
      phase = 'Tracking steps';
      var count = 0;
      if (_jumps.inMotion) {
        _steps.reset();
      } else {
        count = _steps.add(
          s.seconds,
          _smooth,
          tiltRate,
          dt,
          // Interpolation must not invent a flight phase.
          flight: !s.filled && magnitude < RunTracker.flightThreshold,
        );
      }
      return ActivityUpdate(steps: count, jump: jump);
    }
    if (kind == ActivityKind.jumps) {
      phase = _jumps.inMotion ? 'Jump in progress' : 'Ready for next jump';
      return ActivityUpdate(jump: jump);
    }
    if (kind == ActivityKind.pushUps) {
      if (clipped) {
        _pushUps.discardMovement();
        // Do not feed the impact's low-pass tail into the next movement.
        _smooth = movement = 0;
      }
      final count =
          clipped ? 0 : _pushUps.add(s.seconds, _smooth, dt, angularSpeed);
      phase = _pushUps.phase;
      return ActivityUpdate(repetitions: count);
    }
    final count = clipped ? 0 : _reps.add(s.seconds, _smooth, dt, 0.065);
    if (clipped) _reps.reset();
    phase = _reps.phase;
    return ActivityUpdate(repetitions: count);
  }
}

class _StepDetector {
  /// High-pass time constant: 1 / (2π · 0.5 Hz). Together with the 55 ms
  /// low-pass in the engine this forms a 0.5–2.9 Hz band-pass that removes
  /// slow nodding, posture changes and residual gravity error.
  static const _highPassTau = 0.32;

  /// Shortest interval between two steps.
  static const _minInterval = 0.28;

  /// Number of recent single-step intervals that form the cadence estimate.
  static const _cadenceWindow = 4;

  /// High-pass time constant (~0.1 Hz) for measuring dip length only. The
  /// 0.5 Hz step band would split a ~1 s dip, while no high-pass at all lets
  /// gravity error from a tilted head pass as a long dip.
  static const _dipHighPassTau = 1.6;

  /// Longest dip before a step peak, relative to the cadence. In ear-worn
  /// recordings steps dipped for at most 0.70 cadences, sitting down after
  /// walking for 1.39 (lowering the whole body takes ~0.8 s).
  static const _maxDipPerCadence = 1.0;

  /// Absolute dip limit while no cadence is known yet. Covers a symmetric
  /// step at 0.8 Hz (0.63 s dip); sitting down dipped for 0.82 s.
  static const _maxDipWithoutCadence = 0.75;

  /// Start value of the adaptive peak amplitude (m/s²).
  static const _initialAmplitude = 2.0;

  /// Without an accepted peak for this long, the adaptive amplitude relaxes
  /// towards [_initialAmplitude] with time constant [_amplitudeDecayTau]. It
  /// is only updated by accepted peaks, so after running (large peaks) the
  /// threshold otherwise stayed above every walking peak.
  static const _amplitudeHold = 1.0;
  static const _amplitudeDecayTau = 2.0;

  double _baseline = 0, _previous = 0, _slope = 0, _trough = 0;
  double _amplitude = _initialAmplitude;
  double _lastPeak = -100;
  double _dipBaseline = 0, _dipStart = 0, _dipLength = 0;
  bool _inDip = false;
  final _intervals = <double>[];
  int _pending = 0;
  bool _confirmedBout = false, _outlierSeen = false;

  /// Whether there was a flight phase since the last peak, accepted or
  /// skipped as irregular.
  bool _flightSincePeak = false;

  /// The skipped irregular peak, and whether a flight phase preceded it.
  double _skippedPeak = -100;
  bool _flightBeforeSkipped = false;
  void reset() {
    _baseline = _previous = _slope = _trough = 0;
    _amplitude = _initialAmplitude;
    _lastPeak = -100;
    _dipBaseline = _dipStart = _dipLength = 0;
    _inDip = false;
    _intervals.clear();
    _pending = 0;
    _confirmedBout = _outlierSeen = false;
    _flightSincePeak = _flightBeforeSkipped = false;
    _skippedPeak = -100;
  }

  /// Tracks how long the signal stayed below its slow baseline before the
  /// current peak. Sitting down is a long lowering phase followed by a brake
  /// peak; a step dips only briefly.
  double _updateDip(double time, double value, double dt) {
    _dipBaseline += dt / (_dipHighPassTau + dt) * (value - _dipBaseline);
    final below = value < _dipBaseline;
    if (below && !_inDip) {
      _inDip = true;
      _dipStart = time;
    } else if (!below && _inDip) {
      _inDip = false;
      _dipLength = time - _dipStart;
    }
    return _inDip ? time - _dipStart : _dipLength;
  }

  double get _maxDip =>
      _cadence == 0 ? _maxDipWithoutCadence : _cadence * _maxDipPerCadence;

  /// Median of the recent single-step intervals, 0 before the first one.
  /// Unlike the last interval alone, one odd step does not shift it.
  double get _cadence {
    if (_intervals.isEmpty) return 0;
    final sorted = [..._intervals]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  /// Steps this interval represents if it fits the cadence, otherwise 0.
  ///
  /// Inside a confirmed bout an interval close to 2× or 3× the cadence counts
  /// the missed steps in between (e.g. peaks suppressed by tilting). The
  /// tolerance is tighter than for single steps to keep random peaks out.
  int _stepsIn(double interval) {
    final cadence = _cadence;
    if (cadence == 0) return interval <= 1.5 ? 1 : 0;
    final multiple = (interval / cadence).round();
    if (multiple <= 1) {
      return interval <= 1.5 && (interval - cadence).abs() < cadence * 0.4
          ? 1
          : 0;
    }
    if (_confirmedBout &&
        multiple <= 3 &&
        (interval - multiple * cadence).abs() < cadence * 0.25) {
      return multiple;
    }
    return 0;
  }

  /// Whether the skipped irregular peak was a running step. Flight phases only
  /// occur between running steps, so it was one if it lies between two of them.
  ///
  /// Starting to run after walking, every second step fits the walking cadence
  /// and the steps in between do not. The detector then stayed at half the
  /// step rate, because each accepted double interval confirmed it.
  bool _skippedIsStep(double time) =>
      _outlierSeen &&
      _flightBeforeSkipped &&
      _flightSincePeak &&
      time - _skippedPeak >= _minInterval;

  /// [value] is the low-passed vertical acceleration in m/s², [tiltRate] the
  /// gyro rate perpendicular to gravity in rad/s, [flight] whether the total
  /// acceleration is as low as only in a flight phase.
  int add(
    double time,
    double value,
    double tiltRate,
    double dt, {
    bool flight = false,
  }) {
    if (flight) _flightSincePeak = true;
    _baseline += dt / (_highPassTau + dt) * (value - _baseline);
    final signal = value - _baseline;
    final dip = _updateDip(time, value, dt);
    if (time - _lastPeak > _amplitudeHold && _amplitude > _initialAmplitude) {
      _amplitude +=
          dt / (_amplitudeDecayTau + dt) * (_initialAmplitude - _amplitude);
    }
    _trough = math.min(_trough, signal);
    final slope = signal - _previous;
    var count = 0;
    // A rejected long-dip peak is ignored entirely: it neither counts nor
    // moves the last peak, so it cannot be bridged or break a bout.
    if (_slope > 0 &&
        slope <= 0 &&
        _previous > math.max(0.65, _amplitude * 0.28) &&
        _previous - _trough > 1.1 &&
        tiltRate < 1.6 &&
        dip <= _maxDip) {
      final interval = time - _lastPeak;
      if (interval >= _minInterval) {
        var steps = _stepsIn(interval);
        if (steps > 0) {
          final freed = steps == 1 && _skippedIsStep(time);
          if (freed) steps = 2;
          _outlierSeen = false;
          _pending += steps;
          if (_confirmedBout) {
            count = steps;
          } else if (_pending >= 3) {
            count = _pending; // Confirm the first steps retroactively.
            _confirmedBout = true;
          }
          _intervals.add(interval / steps);
          if (freed) _intervals.add(interval / steps);
          while (_intervals.length > _cadenceWindow) {
            _intervals.removeAt(0);
          }
          _acceptPeak(time);
        } else if (_confirmedBout && !_outlierSeen && interval <= 1.5) {
          // Tolerate one irregular peak in a running bout: ignore it, so the
          // next interval is measured from the last accepted step. A spurious
          // extra peak is then skipped, a missed step is bridged above.
          _outlierSeen = true;
          _skippedPeak = time;
          _flightBeforeSkipped = _flightSincePeak;
          _flightSincePeak = false;
        } else {
          _pending = 1;
          _confirmedBout = _outlierSeen = false;
          _intervals.clear();
          _acceptPeak(time);
        }
      }
    }
    _slope = slope;
    _previous = signal;
    return count;
  }

  void _acceptPeak(double time) {
    _lastPeak = time;
    _amplitude = 0.8 * _amplitude + 0.2 * (_previous - _trough);
    _trough = 0;
    _flightSincePeak = false;
  }
}

class _RepetitionDetector {
  double _velocity = 0, _position = 0, _minimum = 0, _began = 0, _settle = 0;
  int _state = 0;
  String phase = 'Hold the start position';
  void reset() {
    _velocity = _position = _minimum = _began = _settle = 0;
    _state = 0;
    phase = 'Hold the start position';
  }

  int add(double t, double a, double dt, double minDepth) {
    // Bounded integration is a movement proxy, not a measurement of depth.
    // Rebase each complete cycle to prevent unbounded displacement drift.
    if (_settle < 0.7) {
      _settle = a.abs() < 0.5 ? _settle + dt : 0;
      return 0;
    }
    _velocity = _velocity * math.exp(-dt / 1.5) + a * dt;
    _position = _position * math.exp(-dt / 4) + _velocity * dt;
    _minimum = math.min(_minimum, _position);
    if (_state == 0) {
      phase = 'Ready · lower your body';
      if (_position < -minDepth * 0.4 && _velocity < -0.035) {
        _state = 1;
        _began = t;
        phase = 'Lowering';
      } else if (a.abs() < 0.15 && _velocity.abs() < 0.025) {
        _position = _minimum = 0;
      }
    } else if (t - _began > 8) {
      reset();
    } else if (_state == 1 && _minimum <= -minDepth && _velocity > 0.025) {
      _state = 2;
      phase = 'Returning to start';
    } else if (_state == 2 &&
        _velocity <= 0 &&
        _position >= _minimum * 0.2 &&
        _position - _minimum >= minDepth * 0.8 &&
        t - _began >= 0.65) {
      _state = 0;
      _velocity = _position = _minimum = 0;
      phase = 'Repetition complete';
      return 1;
    }
    return 0;
  }
}

class _JumpDetector {
  double _still = 0,
      _armedAt = -100,
      _takeoff = -100,
      _endFlight = -100,
      _cooldown = -100;
  bool _airborne = false, _clipped = false, _slow = false;
  bool get inMotion => _airborne || _endFlight > 0;
  void reset() {
    _still = 0;
    _armedAt = _takeoff = _endFlight = _cooldown = -100;
    _airborne = _clipped = _slow = false;
  }

  JumpAttempt? add(
    double t,
    double magnitude,
    double gyro,
    double dt,
    bool clipped,
  ) {
    if (t < _cooldown) return null;
    _still = (magnitude - ActivityEngine.gravity).abs() < 0.8 && gyro < 0.3
        ? _still + dt
        : 0;
    if (!_airborne && _endFlight < 0) {
      if (_still >= 0.5) _armedAt = t;
      if (t - _armedAt < 0.7 && magnitude > 12.3) {
        _takeoff = t;
        _clipped |= clipped;
      }
      if (t - _takeoff < 0.5 && magnitude < 3.5) {
        _airborne = true;
        _takeoff = t;
        _clipped |= clipped;
        _slow = dt > 0.025;
      }
      return null;
    }
    _clipped |= clipped;
    _slow |= dt > 0.025;
    if (_airborne && magnitude >= 3.5) {
      _airborne = false;
      _endFlight = t;
    }
    if (_airborne && t - _takeoff > 0.85) {
      reset();
      return null;
    }
    if (_endFlight > 0 && (magnitude > 12.3 || t - _endFlight > 0.12)) {
      final flight = _endFlight - _takeoff;
      final landed = magnitude > 12.3;
      final valid =
          flight >= 0.12 && flight <= 0.85 && landed && !_clipped && !_slow;
      final result = flight >= 0.08
          ? JumpAttempt(
              at: t,
              flightSeconds: flight,
              heightCm: valid
                  ? ActivityEngine.gravity * flight * flight / 8 * 100
                  : null,
              reason: valid
                  ? null
                  : _clipped
                      ? 'Impact clipped'
                      : _slow
                          ? 'Sample rate too low'
                          : 'Unclear take-off or landing',
            )
          : null;
      reset();
      _cooldown = t + 0.8;
      return result;
    }
    return null;
  }
}
