import 'dart:math' as math;

/// One fixed-length slice of a run timeline. Only time with sensor data is
/// covered, so pauses and disconnects do not stretch a run.
class RunBin {
  RunBin({
    required this.offsetSeconds,
    this.seconds = 0,
    this.steps = 0,
    this.runningSteps = 0,
    this.runningSeconds = 0,
    this.heartRateBpm,
    this.maxHeartRateBpm,
  });

  /// Seconds of covered sensor time before this bin, relative to the run.
  double offsetSeconds;

  /// Covered sensor time in this bin.
  double seconds;
  int steps, runningSteps;

  /// Covered time during which the run classifier reported running.
  double runningSeconds;
  double? heartRateBpm, maxHeartRateBpm;

  int _heartRateCount = 0;
  double _heartRateSum = 0;

  bool get isRunning => runningSeconds > 0;

  RunBin copy() => RunBin(
        offsetSeconds: offsetSeconds,
        seconds: seconds,
        steps: steps,
        runningSteps: runningSteps,
        runningSeconds: runningSeconds,
        heartRateBpm: heartRateBpm,
        maxHeartRateBpm: maxHeartRateBpm,
      );
  int get walkingSteps => steps - runningSteps;

  void _addHeartRate(double bpm) {
    _heartRateSum += bpm;
    _heartRateCount++;
    heartRateBpm = _heartRateSum / _heartRateCount;
    maxHeartRateBpm = math.max(maxHeartRateBpm ?? bpm, bpm);
  }

  Map<String, dynamic> toJson() => {
        'o': offsetSeconds,
        'd': seconds,
        's': steps,
        'rs': runningSteps,
        'r': runningSeconds,
        'hr': heartRateBpm,
        'hx': maxHeartRateBpm,
      };

  factory RunBin.fromJson(Map<String, dynamic> j) => RunBin(
        offsetSeconds: (j['o'] as num).toDouble(),
        seconds: (j['d'] as num).toDouble(),
        steps: j['s'] as int,
        runningSteps: j['rs'] as int,
        runningSeconds: (j['r'] as num).toDouble(),
        heartRateBpm: (j['hr'] as num?)?.toDouble(),
        maxHeartRateBpm: (j['hx'] as num?)?.toDouble(),
      );
}

/// Classifies steps as running and runs the automatic start/stop logic.
///
/// Running is recognised per step: while running both feet leave the ground,
/// so the head is briefly close to free fall and the total acceleration drops
/// far below 1 g once per stride. Walking always keeps one foot on the ground.
/// In ear-worn recordings 96 % of running steps fell below [flightThreshold],
/// no walking step did.
///
/// Pure Dart and causal; inputs use sensor seconds and m/s².
class RunTracker {
  RunTracker({
    this.autoStartSeconds = 120,
    this.autoStopSeconds = 240,
    this.binSeconds = 5,
  });

  /// Continuous running needed before a run starts automatically.
  final double autoStartSeconds;

  /// Time without running after which an active run stops automatically.
  final double autoStopSeconds;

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

  /// Short non-running moments that do not break a running streak, e.g. a
  /// single misclassified window or crossing a kerb.
  static const streakTolerance = 10.0;

  /// Larger sensor-time jumps are gaps (pause, disconnect, clock restart).
  static const maxSampleGap = 0.12;

  final _recentSteps = <(double, bool)>[];
  double _minSinceStep = double.infinity;
  double? _lastTime;

  bool _running = false;
  double _streak = 0, _streakBreak = 0, _streakStart = 0;
  double _sinceRunning = 0;

  /// Bins kept before a run starts, so an automatic start can be backdated.
  final _history = <RunBin>[];
  RunBin? _bin;
  double _covered = 0;

  bool _active = false, _auto = false, _stopSignalled = false;
  int _activeFrom = 0;

  /// Whether the classifier currently reports running.
  bool get running => _running;

  /// Whether a run is being recorded.
  bool get active => _active;

  /// Whether the active run was started automatically.
  bool get startedAutomatically => _auto;

  /// Covered seconds of the current running streak (for auto start).
  double get streakSeconds => _streak;

  /// Covered seconds since running was last detected (for auto stop).
  double get secondsSinceRunning => _sinceRunning;

  /// Bins of the active run so far, including leading/trailing walking.
  List<RunBin> get activeBins => _active
      ? [..._history.sublist(_activeFrom), if (_bin != null) _bin!]
      : [];

  /// Feeds one motion sample. Returns [RunEvent.autoStarted] or
  /// [RunEvent.autoStopped] when the automatic logic fires.
  RunEvent? addSample(double time, double accelerationMagnitude) {
    final previous = _lastTime;
    _lastTime = time;
    _minSinceStep = math.min(_minSinceStep, accelerationMagnitude);
    final dt = previous == null ? 0.0 : time - previous;
    if (dt <= 0 || dt > maxSampleGap) {
      // Gap: close the bin, keep the run, drop partial classification.
      _closeBin();
      _recentSteps.clear();
      _minSinceStep = double.infinity;
      _running = false;
      return null;
    }
    _recentSteps.removeWhere((s) => s.$1 < time - windowSeconds);
    _running = _classify(time);
    final bin = _currentBin();
    bin.seconds += dt;
    _covered += dt;
    if (_running) bin.runningSeconds += dt;
    if (bin.seconds >= binSeconds) _closeBin();
    return _advanceState(dt);
  }

  /// Feeds confirmed steps from the step detector.
  void addSteps(double time, int steps) {
    if (steps <= 0) return;
    final flight = _minSinceStep < flightThreshold;
    _minSinceStep = double.infinity;
    for (var i = 0; i < steps; i++) {
      _recentSteps.add((time, flight));
    }
    _running = _classify(time);
    final bin = _currentBin();
    bin.steps += steps;
    if (flight) bin.runningSteps += steps;
  }

  /// Adds a heart-rate estimate that passed the caller's quality check.
  void addHeartRate(double bpm) {
    if (!bpm.isFinite || bpm <= 0) return;
    _currentBin()._addHeartRate(bpm);
  }

  /// Starts a run manually. Leading walking is trimmed when it ends.
  void start() {
    if (_active) return;
    _active = true;
    _auto = _stopSignalled = false;
    _closeBin();
    _activeFrom = _history.length;
    _sinceRunning = 0;
  }

  /// Ends the active run and returns its bins from the first to the last
  /// running bin. Walking in between is kept. Empty if no running happened.
  List<RunBin> stop() {
    if (!_active) return const [];
    _closeBin();
    final bins = _history.sublist(_activeFrom);
    _active = _auto = _stopSignalled = false;
    _history.clear();
    _activeFrom = 0;
    _streak = _streakBreak = _sinceRunning = 0;
    return trim(bins);
  }

  /// Copies of the bins from the first to the last bin with running (or to
  /// the end if [keepEnd]), offsets rebased to 0. Walking in between stays.
  static List<RunBin> trim(List<RunBin> bins, {bool keepEnd = false}) {
    final first = bins.indexWhere((b) => b.isRunning);
    if (first < 0) return const [];
    final last =
        keepEnd ? bins.length - 1 : bins.lastIndexWhere((b) => b.isRunning);
    final base = bins[first].offsetSeconds;
    return [
      for (final b in bins.sublist(first, last + 1))
        b.copy()..offsetSeconds -= base,
    ];
  }

  RunEvent? _advanceState(double dt) {
    if (_running) {
      if (_streak == 0) _streakStart = _covered - dt;
      _streak += dt;
      _streakBreak = 0;
      _sinceRunning = 0;
    } else {
      _sinceRunning += dt;
      if (_streak > 0) {
        _streakBreak += dt;
        if (_streakBreak > streakTolerance) _streak = _streakBreak = 0;
      }
    }
    if (!_active && _streak >= autoStartSeconds) {
      _active = _auto = true;
      _stopSignalled = false;
      // Backdate to the bin in which the streak began.
      final index = _history.lastIndexWhere(
        (b) => b.offsetSeconds <= _streakStart,
      );
      _activeFrom = math.max(0, index);
      return RunEvent.autoStarted;
    }
    if (_active && !_stopSignalled && _sinceRunning >= autoStopSeconds) {
      // Reported once; the owner ends the run with [stop].
      _stopSignalled = true;
      return RunEvent.autoStopped;
    }
    if (!_active) _pruneHistory();
    return null;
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
    if (bin.seconds > 0 || bin.steps > 0) _history.add(bin);
  }

  void _pruneHistory() {
    // Keep enough history to backdate an automatic start.
    final keep = autoStartSeconds + streakTolerance + 2 * binSeconds;
    while (
        _history.isNotEmpty && _history.first.offsetSeconds < _covered - keep) {
      _history.removeAt(0);
    }
  }
}

/// Automatic transitions reported by [RunTracker.addSample].
enum RunEvent { autoStarted, autoStopped }
