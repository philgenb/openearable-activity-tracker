import 'dart:math' as math;
import 'activity_models.dart';
import 'push_up_detector.dart';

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

  /// Subtracted from every measured jump flight time, in seconds.
  ///
  /// The head drops below 0.75 g after the push-off about 58 ms before the
  /// toes leave the ground on video. Median over 36 clean video jumps
  /// (2 people, 5 sessions, 13.11.-13.12.2026, sd 26 ms); leave-one-session-out
  /// height MAE 1.6 cm. Until 13.12.2026: 40 ms with a 0.36 g crossing.
  static const jumpFlightOffset = 0.058;

  /// Accelerometer range per axis. The group's OE2 firmware runs the BMI160
  /// at ±8 g since 01.12.2026 (previously ±2 g).
  static const accelRange = 8 * gravity;

  /// Per-axis level that steps and repetitions treat as a hard impact. It was
  /// the clipping level of the old ±2 g firmware, and those detectors were
  /// tuned with it, so it stays until they are re-checked with ±8 g data.
  static const hardImpact = 19.4;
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
  MotionVector? _lastPushUpAcceleration;
  double _pushUpClippingSeconds = 0;
  final _steps = _StepDetector();
  final _reps = _RepetitionDetector();
  final _pushUps = PushUpDetector();
  final _jumps = _JumpDetector();

  /// Progress of the current stillness check on the live activity screen.
  double? get holdProgress {
    if (!calibrated) return calibrationProgress;
    return kind == ActivityKind.pushUps ? _pushUps.setupProgress : null;
  }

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
    _smooth = 0;
    movement = 0;
    _steps.reset();
    _reps.reset();
    _pushUps.reset();
    _lastPushUpAcceleration = null;
    _pushUpClippingSeconds = 0;
    _jumps.reset();
    phase = 'Stand still briefly';
  }

  /// Switching modes discards incomplete cycles and provisional steps.
  void select(ActivityKind next) {
    kind = next;
    _steps.reset();
    _reps.reset();
    _pushUps.reset();
    _lastPushUpAcceleration = null;
    _pushUpClippingSeconds = 0;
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
    if (dt <= 0) {
      if (dt < -0.5) {
        recalibrate();
        quality = 'Sensor clock restarted · stand still';
      }
      return const ActivityUpdate();
    }
    if (previousTime != null && dt > 0.12) {
      recalibrate();
      quality = 'Data gap · stand still to resume';
    }
    _lastTime = s.seconds;
    final magnitude = s.acceleration.length;
    final angularSpeed = s.gyroscope?.length ?? 0;
    final peak = [s.acceleration.x, s.acceleration.y, s.acceleration.z]
        .map((v) => v.abs())
        .reduce(math.max);
    final clipped = peak >= hardImpact;
    final saturated = peak >= accelRange * 0.98;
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
      // A still device reading 4 g or 0.25 g means app and firmware disagree
      // on the ±2/±8 g range; it would otherwise never calibrate silently.
      final ratio = magnitude / gravity;
      quality = calibrated
          ? 'Signal ready'
          : angularSpeed < 0.18 &&
                  ((ratio - 4).abs() < 0.3 || (ratio - 0.25).abs() < 0.03)
              ? 'IMU range mismatch · check firmware'
              : 'Stand still briefly';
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
    final vertical = s.acceleration.dot(_up) - _gravityMagnitude;
    if (kind != ActivityKind.pushUps || !clipped) {
      _smooth += dt / (0.055 + dt) * (vertical - _smooth);
    }
    movement = _smooth;
    quality = saturated
        ? 'Sensor range exceeded'
        : clipped
            ? 'Hard impact'
            : dt > 0.035
                ? 'Low sample rate'
                : 'Steady signal';
    final jump = (kind == ActivityKind.steps || kind == ActivityKind.jumps)
        ? _jumps.add(
            s.seconds,
            magnitude,
            angularSpeed,
            dt,
            gravity: _gravityMagnitude,
            vertical: vertical,
            saturated: saturated,
            // In jump mode the user announced jumps; only step tracking needs
            // a still stance first to keep running from looking like jumps.
            armed: kind == ActivityKind.jumps,
          )
        : null;
    if (kind == ActivityKind.steps) {
      phase = 'Tracking steps';
      var count = 0;
      if (_jumps.inMotion || clipped) {
        _steps.reset();
      } else {
        count = _steps.add(s.seconds, _smooth, angularSpeed);
      }
      return ActivityUpdate(steps: count, jump: jump);
    }
    if (kind == ActivityKind.jumps) {
      phase = _jumps.inMotion ? 'Jump in progress' : 'Ready for next jump';
      return ActivityUpdate(jump: jump);
    }
    if (kind == ActivityKind.pushUps) {
      final previousAcceleration = _lastPushUpAcceleration;
      _lastPushUpAcceleration = s.acceleration;
      _pushUpClippingSeconds = clipped ? _pushUpClippingSeconds + dt : 0;
      if (clipped) {
        // Ignore a brief, smooth arrival at the sensor limit in an ongoing
        // cycle. A sudden impact or a longer gap still invalidates the cycle.
        final canBridge = _pushUpClippingSeconds <= 0.04 &&
            previousAcceleration != null &&
            (s.acceleration - previousAcceleration).length < 2 &&
            _pushUps.canBridgeClipping(angularSpeed);
        if (!canBridge) {
          _pushUps.discardMovement();
          _smooth = movement = 0;
        }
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
  double _previous = 0, _slope = 0, _trough = 0, _amplitude = 2;
  double _lastPeak = -100, _previousInterval = 0;
  int _pending = 0;
  bool _confirmedBout = false;
  void reset() {
    _previous = _slope = _trough = 0;
    _amplitude = 2;
    _lastPeak = -100;
    _previousInterval = 0;
    _pending = 0;
    _confirmedBout = false;
  }

  int add(double time, double value, double angularSpeed) {
    _trough = math.min(_trough, value);
    final slope = value - _previous;
    var count = 0;
    if (_slope > 0 &&
        slope <= 0 &&
        _previous > math.max(0.65, _amplitude * 0.28) &&
        _previous - _trough > 1.1 &&
        angularSpeed < 1.6) {
      final interval = time - _lastPeak;
      if (interval >= 0.28) {
        final regular = interval <= 1.5 &&
            (_previousInterval == 0 ||
                (interval - _previousInterval).abs() < _previousInterval * 0.4);
        if (!regular) {
          _pending = 1;
          _confirmedBout = false;
          _previousInterval = 0;
        } else {
          _pending++;
          if (_confirmedBout) {
            count = 1;
          } else if (_pending >= 3) {
            count = _pending; // Confirm the first steps retroactively.
            _confirmedBout = true;
          }
          _previousInterval = interval;
        }
        _lastPeak = time;
        _amplitude = 0.8 * _amplitude + 0.2 * (_previous - _trough);
        _trough = 0;
      }
    }
    _slope = slope;
    _previous = value;
    return count;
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

/// Flight-time jump detector: h = g * t² / 8.
///
/// Landing is the last free-fall up-crossing before an impact. The impact is
/// only accepted once no free fall follows for [_confirm] s; a spike that is
/// followed by free fall again came from pulling the legs up mid-air.
///
/// Take-off is looked up backwards once the landing is known (13.12.2026).
/// The main push is the run above [_impact] with the largest impulse before
/// the flight; the head counts as off the ground at the first crossing below
/// [_unloaded] g after it. Later spikes do not move the take-off: until
/// 13.12. a spike within 80 ms restarted the search, and with the legs pulled
/// up that put the take-off 30-120 ms late (Session 7 and 8 video). Toe-off
/// follows the head crossing by [ActivityEngine.jumpFlightOffset].
///
/// Against 240/120 fps video (2 people, 45 jumps, 5 sessions) this gives a
/// height MAE of 1.5 cm for clean jumps and for jumps with pulled-up legs
/// alike; leave-one-session-out 1.6 cm. Crossings are interpolated between
/// samples, so saturated peaks do not matter.
///
/// Independently, the take-off speed is the vertical acceleration integrated
/// from the last quiet stance (speed zero) to the head crossing, minus
/// g * offset / 2 so that a clean jump gives the same height both ways.
/// It needs the push-off unsaturated, so only the ±8 g firmware works.
class _JumpDetector {
  static const _freeFall = 3.5, _impact = 12.3;
  static const _armWindow = 2.0, _confirm = 0.15, _history = 1.3;

  /// Longest flight looked at, and the shortest raw flight counted as a jump.
  static const _maxFlight = 0.95, _minRaw = 0.12, _maxRaw = 0.85;

  /// Share of gravity below which the head counts as off the ground.
  static const _unloaded = 0.75;

  /// Signs of legs pulled up mid-air (Session 1, 5, 7, 8 video): a spike
  /// above [_impact] between take-off and landing, a mean |a| in the air
  /// above [_tuckMean] m/s², or more than [_tuckHover] s between take-off
  /// and the first free-fall sample. Flags 7 of 9 tucked and 2 of 36 clean
  /// video jumps; the height is right either way.
  static const _tuckMean = 4.5, _tuckHover = 0.1;

  /// Quiet stance: |vertical| below [_quietLimit] m/s² and gyro below
  /// [_quietGyro] rad/s for [_quietFor] s. Replaying ±2 g recordings
  /// (1 person), this found a quiet stance before 10 of 15 jumps with a
  /// pause and 5 of 13 in a fast series without pauses.
  /// Integration starting earlier than [_maxIntegration] s before take-off
  /// is dropped because offsets drift.
  static const _quietLimit = 0.5, _quietGyro = 0.5, _quietFor = 0.2;
  static const _maxIntegration = 2.5;
  double _quietRun = 0, _quietSum = 0, _bias = 0, _anchor = 0;
  int _quietCount = 0;
  bool _anchored = false;

  /// (time, bias-free vertical acceleration, saturated) since [_anchor].
  final _trace = <(double, double, bool)>[];

  /// (time, |a|, push allowed, slow sample) for the last [_history] s.
  final _recent = <(double, double, bool, bool)>[];

  double _still = 0,
      _armedAt = -100,
      _lastFreeFall = -100,
      _pending = -100,
      _settledAfter = -100,
      _previousMagnitude = ActivityEngine.gravity;
  bool _settling = false;

  /// A jump can still end here: a push was allowed within the window that a
  /// flight starting now could reach back to.
  bool get _armedRecently =>
      _recent.isNotEmpty &&
      _recent.last.$1 - _armedAt < _armWindow + _maxFlight + _confirm;

  /// Steps pause only while an eligible jump may be in progress, so free
  /// fall while jogging keeps counting once the arming window has passed.
  bool get inMotion =>
      _armedRecently && (_pending > 0 || _recent.last.$1 - _lastFreeFall < 0.3);

  void reset() {
    _still = 0;
    _armedAt = _lastFreeFall = _pending = _settledAfter = -100;
    _settling = false;
    _quietRun = _quietSum = 0;
    _quietCount = 0;
    _anchored = false;
    _trace.clear();
    _recent.clear();
  }

  /// Keeps the integration window for the take-off speed up to date.
  void _track(double t, double vertical, double gyro, double dt, bool sat) {
    if (vertical.abs() < _quietLimit && gyro < _quietGyro) {
      _quietRun += dt;
      _quietSum += vertical;
      _quietCount++;
      if (_quietRun >= _quietFor) {
        // Standing still: speed is zero here, and the mean is the offset.
        _bias = _quietSum / _quietCount;
        _anchor = t;
        _anchored = true;
        _trace.clear();
        return;
      }
    } else {
      _quietRun = _quietSum = 0;
      _quietCount = 0;
    }
    if (!_anchored) return;
    // A take-off lies at most [_history] s back from the current sample, and
    // the speed needs it within [_maxIntegration] s of the anchor. Anything
    // older can never be used; this also bounds the trace while jogging.
    if (t - _anchor > _maxIntegration + _history) {
      _anchored = false;
      _trace.clear();
      return;
    }
    _trace.add((t, vertical - _bias, sat));
  }

  /// Take-off speed in m/s on the same footing as the reported flight time
  /// (see class docs), or null without a usable window.
  double? _takeoffSpeed(double takeoff) {
    if (!_anchored || _anchor > takeoff) return null;
    if (takeoff - _anchor > _maxIntegration) return null;
    const correction =
        ActivityEngine.gravity * ActivityEngine.jumpFlightOffset / 2;
    var v = 0.0, previousT = _anchor, previousA = 0.0;
    for (final (t, a, sat) in _trace) {
      if (sat) return null;
      if (t >= takeoff) {
        final f = (takeoff - previousT) / (t - previousT);
        final atCrossing = previousA + (a - previousA) * f;
        return v +
            (previousA + atCrossing) / 2 * (takeoff - previousT) -
            correction;
      }
      v += (previousA + a) / 2 * (t - previousT);
      previousT = t;
      previousA = a;
    }
    return null;
  }

  JumpAttempt? add(
    double t,
    double magnitude,
    double gyro,
    double dt, {
    double gravity = ActivityEngine.gravity,
    bool armed = false,
    double vertical = 0,
    bool saturated = false,
  }) {
    _track(t, vertical, gyro, dt, saturated);
    final result = _add(t, magnitude, gyro, dt, gravity, armed);
    _previousMagnitude = magnitude;
    return result;
  }

  JumpAttempt? _add(
    double t,
    double magnitude,
    double gyro,
    double dt,
    double gravity,
    bool armed,
  ) {
    // Calibrated gravity: IMU scale errors of a few percent are common.
    _still = (magnitude - gravity).abs() < 0.8 && gyro < 0.3 ? _still + dt : 0;
    if (armed || _still >= 0.5) _armedAt = t;
    _recent.add((t, magnitude, t - _armedAt < _armWindow, dt > 0.025));
    while (t - _recent.first.$1 > _history) {
      _recent.removeAt(0);
    }
    // After a landing its impact must not serve as the next push-off.
    if (_settling) {
      if (magnitude > _impact) _settledAfter = t;
      if (t - _settledAfter > 0.1) _settling = false;
    }
    if (magnitude < _freeFall) {
      _lastFreeFall = t;
      _pending = -100; // Free fall again: that spike was in the air.
      return null;
    }
    if (_pending > 0) {
      if (t - _pending < _confirm) return null;
      final result = _analyse(gravity);
      _pending = -100;
      if (result != null) {
        _settling = true;
        _settledAfter = t;
      }
      return result;
    }
    if (magnitude > _impact &&
        _previousMagnitude <= _impact &&
        t - _lastFreeFall < 0.3 &&
        _armedRecently) {
      _pending = t;
    }
    return null;
  }

  /// Interpolated time between samples i-1 and i at which |a| crosses [level].
  double _cross(int i, double level) {
    final (t0, m0, _, _) = _recent[i - 1];
    final (t1, m1, _, _) = _recent[i];
    if (m0 == m1) return t1;
    return t0 + (t1 - t0) * ((m0 - level) / (m0 - m1)).clamp(0.0, 1.0);
  }

  JumpAttempt? _analyse(double gravity) {
    final r = _recent;
    // Back from the impact to the last free-fall sample: landing.
    var k = r.length - 1;
    while (k > 0 && r[k].$1 > _pending) {
      k--;
    }
    while (k > 0 && r[k].$2 >= _freeFall) {
      k--;
    }
    if (k == 0) return null;
    final landing = _cross(k + 1, _freeFall);
    // Runs above the impact level before the flight, newest last.
    final runs = <(int, int, double)>[];
    int? runStart;
    var impulse = 0.0;
    for (var i = 0; i <= k; i++) {
      final (t, m, _, _) = r[i];
      final inRun = m > _impact &&
          t > _settledAfter &&
          landing - t <= _maxFlight &&
          landing - t >= 0.08;
      if (inRun) {
        runStart ??= i;
        impulse += m - gravity;
      } else if (runStart != null) {
        runs.add((runStart, i - 1, impulse));
        runStart = null;
        impulse = 0;
      }
    }
    if (runStart != null) runs.add((runStart, k, impulse));
    final pushes = runs.where((run) => r[run.$1].$3 || r[run.$2].$3);
    if (pushes.isEmpty) return null;
    final main = pushes.reduce((a, b) => b.$3 > a.$3 ? b : a);
    var p = main.$2 + 1;
    while (p <= k && r[p].$2 >= _unloaded * gravity) {
      p++;
    }
    if (p > k) return null;
    final takeoff = _cross(p, _unloaded * gravity);
    final raw = landing - takeoff;
    // The landing crossing interpolates towards sample k + 1, so its gap
    // counts as well.
    var sum = 0.0, firstFreeFall = landing, slow = r[k + 1].$4;
    for (var i = p; i <= k; i++) {
      sum += r[i].$2;
      slow |= r[i].$4;
      if (r[i].$2 < _freeFall && firstFreeFall == landing) {
        firstFreeFall = r[i].$1;
      }
    }
    final legPull = runs.any((run) => run.$1 > main.$2) ||
        sum / (k - p + 1) > _tuckMean ||
        firstFreeFall - takeoff > _tuckHover;
    final valid = raw >= _minRaw && raw <= _maxRaw && !slow;
    final flight = raw - ActivityEngine.jumpFlightOffset;
    return JumpAttempt(
      at: r.last.$1,
      flightSeconds: flight,
      heightCm:
          valid ? ActivityEngine.gravity * flight * flight / 8 * 100 : null,
      takeoffSpeed: _takeoffSpeed(takeoff),
      legPull: legPull,
      reason: valid
          ? null
          : slow
              ? 'Sample rate too low'
              : 'Unclear take-off or landing',
    );
  }
}
