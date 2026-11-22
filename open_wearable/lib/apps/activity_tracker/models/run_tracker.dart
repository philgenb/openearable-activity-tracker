import 'dart:math' as math;

/// One fixed-length slice of a run timeline. Only time with sensor data is
/// covered, so pauses and disconnects do not stretch a run.
///
/// Heart rate was removed: the ear PPG gave no usable value while running.
/// Older sessions may still contain `hr`/`hx` keys, which are ignored.
class RunBin {
  RunBin({
    required this.offsetSeconds,
    this.seconds = 0,
    this.steps = 0,
    this.flightSteps = 0,
    this.runningSeconds = 0,
    int? stepsWhileRunning,
    this.flightSeconds = 0,
    this.contactSeconds = 0,
    this.gaitSteps = 0,
  }) : stepsWhileRunning = stepsWhileRunning ?? flightSteps;

  /// Seconds of covered sensor time before this bin, relative to the run.
  double offsetSeconds;

  /// Covered sensor time in this bin.
  double seconds;

  /// All steps in this bin.
  int steps;

  /// Steps with a flight phase of their own (see [RunTracker.flightThreshold]).
  int flightSteps;

  /// Steps taken while the classifier reported running. Used for the
  /// running/walking breakdown: single steps without a visible flight phase
  /// inside a running stretch still count as running. Older sessions without
  /// this value fall back to [flightSteps].
  int stepsWhileRunning;

  /// Covered time during which the run classifier reported running.
  double runningSeconds;

  /// Sums of estimated flight and ground contact time over [gaitSteps]
  /// running steps with a usable step interval (see [RunTracker]).
  double flightSeconds, contactSeconds;
  int gaitSteps;

  /// Whether this bin contains running: running time and at least one step
  /// with a flight phase. Time alone is not enough, because the classifier
  /// keeps reporting running for up to ~1 s after switching to walking.
  bool get isRunning => runningSeconds > 0 && flightSteps > 0;

  RunBin copy() => RunBin(
        offsetSeconds: offsetSeconds,
        seconds: seconds,
        steps: steps,
        flightSteps: flightSteps,
        runningSeconds: runningSeconds,
        stepsWhileRunning: stepsWhileRunning,
        flightSeconds: flightSeconds,
        contactSeconds: contactSeconds,
        gaitSteps: gaitSteps,
      );

  /// Steps outside running time.
  int get walkingSteps => steps - stepsWhileRunning;

  Map<String, dynamic> toJson() => {
        'o': offsetSeconds,
        'd': seconds,
        's': steps,
        'rs': flightSteps,
        'r': runningSeconds,
        'sr': stepsWhileRunning,
        'fl': flightSeconds,
        'ct': contactSeconds,
        'gs': gaitSteps,
      };

  factory RunBin.fromJson(Map<String, dynamic> j) => RunBin(
        offsetSeconds: (j['o'] as num).toDouble(),
        seconds: (j['d'] as num).toDouble(),
        steps: j['s'] as int,
        flightSteps: j['rs'] as int,
        runningSeconds: (j['r'] as num).toDouble(),
        stepsWhileRunning: j['sr'] as int?,
        flightSeconds: (j['fl'] as num?)?.toDouble() ?? 0,
        contactSeconds: (j['ct'] as num?)?.toDouble() ?? 0,
        gaitSteps: j['gs'] as int? ?? 0,
      );
}

/// Classifies steps as running and records the timeline of a manual run.
///
/// Running is recognised per step: while running both feet leave the ground,
/// so the head is briefly close to free fall and the total acceleration drops
/// far below 1 g once per stride. Walking always keeps one foot on the ground.
/// In ear-worn recordings 96 % of running steps fell below [flightThreshold],
/// no walking step did.
///
/// Runs are only started and stopped by the user (see `docs/algorithmen/
/// laufen.md` for why automatic start/stop was removed).
///
/// Pure Dart and causal; inputs use sensor seconds and m/s².
class RunTracker {
  RunTracker({this.binSeconds = 5});

  /// Length of one timeline bin.
  final double binSeconds;

  /// Total acceleration below this value marks a flight phase (m/s²).
  static const flightThreshold = 3.0;

  /// Recent steps considered for the running decision.
  static const windowSeconds = 6.0;

  /// At least this many steps in the window …
  static const minimumSteps = 4;

  /// … and at least this share of them with a flight phase.
  static const runningShare = 0.6;

  /// Running ends when no step followed for this long (slowest running
  /// cadence ~2.3 steps/s, so ~3 missed steps).
  static const maxStepPause = 1.5;

  /// Larger sensor-time jumps are gaps (pause, disconnect, clock restart).
  static const maxSampleGap = 0.12;

  /// A sensor time this far backwards is a clock restart and counts as a gap.
  /// Smaller backward steps are reordered packets and are skipped.
  static const maxClockJump = 0.5;

  /// Total acceleration below this value counts as airborne for the flight
  /// time estimate (m/s²). Ground contact = step interval − flight time.
  /// Chosen on the outdoor 6 km run of 19.11.2026: the median ground contact
  /// then matched a Garmin running sensor (206 ms). One person, one run; the
  /// estimate did not follow minute-to-minute changes of the reference.
  static const airborneThreshold = 8.0;

  /// Step intervals outside this range (s) are not used for flight/contact,
  /// e.g. bridged or first steps of a bout.
  static const gaitIntervalMin = 0.25, gaitIntervalMax = 0.6;

  final _recentSteps = <(double, bool)>[];
  double _minSinceStep = double.infinity;
  double _airborneSinceStep = 0;
  double? _lastStepTime;
  double? _lastTime;

  bool _running = false;

  /// Closed bins of the active run.
  final _bins = <RunBin>[];
  RunBin? _bin;
  double _covered = 0;

  bool _active = false;

  /// Whether the classifier currently reports running.
  bool get running => _running;

  /// Whether a run is being recorded.
  bool get active => _active;

  /// Bins of the active run so far, including leading/trailing walking.
  /// Offsets start at 0 with the run.
  List<RunBin> get activeBins =>
      _active ? [..._bins, if (_bin != null) _bin!] : [];

  /// Feeds one motion sample.
  void addSample(double time, double accelerationMagnitude) {
    final previous = _lastTime;
    final dt = previous == null ? 0.0 : time - previous;
    // Duplicate or slightly out-of-order packets are skipped, as in the step
    // detector. Treating them as gaps cleared the step history on every
    // duplicate, so live running was never recognised.
    if (previous != null && dt <= 0 && dt >= -maxClockJump) return;
    _lastTime = time;
    _minSinceStep = math.min(_minSinceStep, accelerationMagnitude);
    if (dt <= 0 || dt > maxSampleGap) {
      // Gap: close the bin, keep the run, drop partial classification.
      _closeBin();
      _recentSteps.clear();
      _minSinceStep = double.infinity;
      _airborneSinceStep = 0;
      _lastStepTime = null;
      _running = false;
      return;
    }
    if (accelerationMagnitude < airborneThreshold) _airborneSinceStep += dt;
    _recentSteps.removeWhere((s) => s.$1 < time - windowSeconds);
    _running = _classify(time);
    final bin = _currentBin();
    bin.seconds += dt;
    _covered += dt;
    if (_running) bin.runningSeconds += dt;
    if (bin.seconds >= binSeconds) _closeBin();
  }

  /// Feeds confirmed steps from the step detector.
  void addSteps(double time, int steps) {
    if (steps <= 0) return;
    final flight = _minSinceStep < flightThreshold;
    _minSinceStep = double.infinity;
    final interval = _lastStepTime == null ? null : time - _lastStepTime!;
    final airborne = _airborneSinceStep;
    _lastStepTime = time;
    _airborneSinceStep = 0;
    for (var i = 0; i < steps; i++) {
      _recentSteps.add((time, flight));
    }
    _running = _classify(time);
    final bin = _currentBin();
    bin.steps += steps;
    if (flight) bin.flightSteps += steps;
    if (_running) bin.stepsWhileRunning += steps;
    // Gait timing only from single running steps with a plausible interval.
    if (flight &&
        steps == 1 &&
        interval != null &&
        interval >= gaitIntervalMin &&
        interval <= gaitIntervalMax &&
        airborne < interval) {
      bin
        ..flightSeconds += airborne
        ..contactSeconds += interval - airborne
        ..gaitSteps += 1;
    }
  }

  /// Starts recording a run. Nothing is decided while recording; walking at
  /// either end is trimmed afterwards with [trimRecording].
  void start() {
    if (_active) return;
    _bin = null; // Time before the start does not belong to the run.
    _bins.clear();
    _covered = 0;
    _active = true;
  }

  /// Ends the active run and returns all its bins. Trimming is left to
  /// [trimRecording], so the caller knows what was cut.
  List<RunBin> stop() {
    if (!_active) return const [];
    _closeBin();
    final bins = [..._bins];
    _bins.clear();
    _active = false;
    return bins;
  }

  /// Keeps a recording from the first to the last running bin, offsets
  /// rebased to 0, and reports the covered time removed at each end. Walking
  /// in between stays. A recording without any running is kept whole.
  static ({List<RunBin> bins, double trimmedStart, double trimmedEnd})
      trimRecording(List<RunBin> recording) {
    var first = recording.indexWhere((b) => b.isRunning);
    var last = recording.lastIndexWhere((b) => b.isRunning);
    if (first < 0) (first, last) = (0, recording.length - 1);
    final kept = recording.sublist(first, last + 1);
    final base = kept.isEmpty ? 0.0 : kept.first.offsetSeconds;
    double covered(Iterable<RunBin> bins) =>
        bins.fold(0, (n, b) => n + b.seconds);
    return (
      bins: [for (final b in kept) b.copy()..offsetSeconds -= base],
      trimmedStart: covered(recording.take(first)),
      trimmedEnd: covered(recording.skip(last + 1)),
    );
  }

  bool _classify(double time) {
    if (_recentSteps.length < minimumSteps ||
        time - _recentSteps.last.$1 > maxStepPause) {
      return false;
    }
    final flights = _recentSteps.where((s) => s.$2).length;
    return flights >= _recentSteps.length * runningShare;
  }

  RunBin _currentBin() => _bin ??= RunBin(offsetSeconds: _covered);

  void _closeBin() {
    final bin = _bin;
    if (bin == null) return;
    _bin = null;
    if (_active && (bin.seconds > 0 || bin.steps > 0)) _bins.add(bin);
  }
}
