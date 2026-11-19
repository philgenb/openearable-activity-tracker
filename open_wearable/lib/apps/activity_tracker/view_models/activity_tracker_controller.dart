import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'package:open_wearable/models/app_shutdown_settings.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/activity_engine.dart';
import '../models/activity_models.dart';
import '../models/run_tracker.dart';
import '../services/activity_sensor_source.dart';
import '../services/activity_storage.dart';

/// App-wide session owner: navigation never owns the live sensor subscription.
/// Confirmed results are checkpointed; incomplete cycles are never restored.
class ActivityTrackerController extends ChangeNotifier
    with WidgetsBindingObserver {
  ActivityTrackerController({
    required this.source,
    ActivityStorage? storage,
    RunTracker? runTracker,
    bool observeLifecycle = true,
  })  : storage = storage ?? ActivityStorage(),
        runTracker = runTracker ?? RunTracker(),
        _observeLifecycle = observeLifecycle {
    if (observeLifecycle) WidgetsBinding.instance.addObserver(this);
    ready = _load();
    _sampleSubscription = source.samples.listen(
      _onSample,
      onError: (Object e) => _interrupt('Motion stream interrupted: $e'),
    );
    _statusSubscription = source.interruptions.listen((message) {
      if (message != null) _interrupt(message);
    });
    _heartRateSubscription = source.heartRate.listen(_onHeartRate);
    _opticalSubscription = source.optical.listen((o) {
      if (isTracking) {
        this.storage.appendPpg(o.seconds, o.red, o.ir, o.green, o.ambient);
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (deviceId == null) return;
      if (_lastArrival != null &&
          DateTime.now().difference(_lastArrival!).inSeconds >= 2 &&
          interruption == null) {
        _interrupt('Motion data interrupted');
      }
      if (isTracking && ++_ticks % 5 == 0) unawaited(checkpoint());
      _notify();
    });
  }
  final ActivitySensorSource source;
  final ActivityStorage storage;

  /// Running classification and automatic run start/stop.
  final RunTracker runTracker;
  final bool _observeLifecycle;
  final engine = ActivityEngine();
  late final Future<void> ready;
  late final StreamSubscription<MotionSample> _sampleSubscription;
  late final StreamSubscription<String?> _statusSubscription;
  late final StreamSubscription<HeartRateSample> _heartRateSubscription;
  late final StreamSubscription<OpticalSample> _opticalSubscription;

  /// The run being recorded, if any.
  RunRecord? activeRun;

  /// Latest heart-rate estimate, including rejected ones.
  HeartRateSample? heartRate;

  /// One-off message about an automatic run start/stop or a discarded run.
  String? runNotice;

  /// Personal step-length factor, learnt from distances the user corrected.
  double runStepScale = 1;
  DateTime? _firstRunningAt;
  late final Timer _timer;
  final List<ActivitySession> sessions = [];
  final Map<String, int> _dailySteps = {};
  final Queue<double> _signal = Queue();
  final Queue<MotionSample> _preRoll = Queue();
  List<double> get signal => List.unmodifiable(_signal);
  ActivitySession? current;
  String? deviceId, interruption, storageError;
  bool preparing = false, paused = false, backgrounded = false;
  bool _disposed = false;
  int _ticks = 0, repetitions = 0;
  DateTime? _lastArrival, _lastUiUpdate;
  final Stopwatch _setClock = Stopwatch();
  bool get isTracking => current != null;
  bool get connected =>
      deviceId != null &&
      interruption == null &&
      _lastArrival != null &&
      DateTime.now().difference(_lastArrival!) < const Duration(seconds: 2);
  bool get canCount =>
      isTracking && connected && !paused && !backgrounded && engine.calibrated;
  String get deviceName => isTracking ? current!.deviceName : source.deviceName;
  ActivityKind get mode => engine.kind;
  int get setSeconds => _setClock.elapsed.inSeconds;
  String get _day => DateTime.now().toIso8601String().substring(0, 10);
  int get todaySteps => _dailySteps[_day] ?? 0;
  int get currentSetNumber =>
      1 + (current?.sets.where((s) => s.kind == mode).length ?? 0);

  Future<void> _load() async {
    try {
      final data = await storage.load();
      if (data == null) return;
      _dailySteps.addAll(Map<String, int>.from(data['dailySteps'] ?? {}));
      runStepScale = (data['runStepScale'] as num?)?.toDouble() ?? 1;
      sessions.addAll(
        (data['sessions'] as List? ?? [])
            .map((s) => ActivitySession.fromJson(s)),
      );
      for (final session in sessions.where((s) => s.endedAt == null)) {
        session.interrupted = true;
        session.endedAt =
            DateTime.tryParse(data['checkpointAt'] ?? '') ?? session.startedAt;
        for (final run in session.runs.where((r) => r.endedAt == null)) {
          run
            ..interrupted = true
            ..endedAt = session.endedAt;
        }
      }
    } catch (e) {
      storageError = 'Saved sessions could not be read. $e';
    }
    _notify();
  }

  /// Opens a selected wearable; an existing session keeps its current device.
  Future<void> prepare(String id) async {
    await ready;
    if (isTracking) return;
    preparing = true;
    deviceId = id;
    interruption = 'Waiting for motion data';
    _lastArrival = null;
    _preRoll.clear();
    engine.recalibrate();
    _notify();
    try {
      await source.open(id);
    } catch (e) {
      interruption = 'Unable to start IMU streaming: $e';
    }
    preparing = false;
    _notify();
  }

  Future<void> reconnect() async {
    if (deviceId == null) return;
    engine.recalibrate();
    try {
      await source.open(deviceId!);
    } catch (e) {
      _interrupt('Unable to reconnect: $e');
    }
  }

  /// Cancels readiness streaming if the user leaves without starting a session.
  Future<void> releasePreparedDevice() async {
    if (isTracking) return;
    deviceId = null;
    await source.close();
  }

  Future<void> start() async {
    await ready;
    if (isTracking || !connected || !engine.calibrated) return;
    final now = DateTime.now();
    final session = ActivitySession(
      id: now.microsecondsSinceEpoch.toString(),
      startedAt: now,
      deviceName: source.deviceName,
      calibration: engine.calibration,
    );
    try {
      await storage.startTrace(session.id);
      for (final sample in _preRoll) {
        storage.append(sample, ActivityKind.steps, false, false, 0, 0, null);
      }
      _preRoll.clear();
    } catch (e) {
      storageError = 'Raw motion data could not be recorded. $e';
      _notify();
      return;
    }
    current = session;
    sessions.insert(0, session);
    paused = false;
    engine.select(ActivityKind.steps);
    _keepScreenOn(true);
    await checkpoint();
    _notify();
  }

  void startExercise(ActivityKind kind) {
    if (!canCount ||
        mode != ActivityKind.steps ||
        kind == ActivityKind.steps ||
        activeRun != null) {
      return;
    }
    repetitions = 0;
    _setClock
      ..reset()
      ..start();
    engine.select(kind);
    _signal.clear();
    _notify();
  }

  void pause() {
    if (!isTracking) return;
    paused = true;
    _setClock.stop();
    engine.recalibrate();
    unawaited(checkpoint());
    _notify();
  }

  void resume() {
    if (!isTracking) return;
    paused = false;
    engine.recalibrate();
    if (mode != ActivityKind.steps) _setClock.start();
    _notify();
  }

  void finishSet() {
    if (current == null || mode == ActivityKind.steps) return;
    if (mode != ActivityKind.jumps) {
      current!.sets.add(
        ExerciseSet(
          kind: mode,
          repetitions: repetitions,
          seconds: setSeconds,
        ),
      );
    }
    repetitions = 0;
    _setClock
      ..stop()
      ..reset();
    paused = false;
    engine.select(ActivityKind.steps);
    unawaited(checkpoint());
    _notify();
  }

  /// Whether a run can be started manually now.
  bool get canStartRun =>
      canCount && mode == ActivityKind.steps && activeRun == null;

  /// Live statistics of the active run: from the first running moment to now.
  RunStats? get liveRunStats {
    final run = activeRun;
    if (run == null) return null;
    return RunStats.of(
      RunTracker.trim(runTracker.activeBins, keepEnd: true),
      runStepLengthM: run.runStepLengthM,
      walkStepLengthM: run.walkStepLengthM,
    );
  }

  /// Starts a run manually. Walking before the first running step and after
  /// the last one is trimmed when the run ends.
  void startRun() {
    if (!canStartRun) return;
    runTracker.start();
    _beginRun(automatic: false, startedAt: DateTime.now());
  }

  void _beginRun({required bool automatic, required DateTime startedAt}) {
    activeRun = RunRecord(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      startedAt: startedAt,
      automatic: automatic,
      runStepLengthM: RunRecord.defaultRunStepLengthM * runStepScale,
      walkStepLengthM: RunRecord.defaultWalkStepLengthM * runStepScale,
    );
    _firstRunningAt = automatic ? startedAt : null;
    runNotice = automatic
        ? 'Run detected after 2 minutes of running and started automatically.'
        : null;
    unawaited(checkpoint());
    _notify();
  }

  /// Ends the active run. [reason] is `manual`, `auto` or `session`.
  void stopRun({String reason = 'manual'}) {
    final run = activeRun;
    if (run == null) return;
    final lastRunning = DateTime.now().subtract(
      Duration(
        milliseconds: (runTracker.secondsSinceRunning * 1000).round(),
      ),
    );
    final bins = runTracker.stop();
    activeRun = null;
    if (bins.isEmpty) {
      runNotice = 'No running was detected, so the run was not saved.';
    } else {
      run
        ..bins = bins
        ..endReason = reason
        ..startedAt = _firstRunningAt ?? run.startedAt
        ..endedAt = lastRunning;
      current?.runs.add(run);
      runNotice = reason == 'auto'
          ? 'Run ended automatically after 4 minutes without running.'
          : null;
    }
    _firstRunningAt = null;
    unawaited(checkpoint());
    _notify();
  }

  /// Corrects a run's distance. The ratio to the step-based estimate also
  /// updates the personal step length used for future runs.
  void editRunDistance(RunRecord run, double? meters) {
    final estimate = run.stats.estimatedDistanceM;
    run.editedDistanceM = meters;
    if (meters != null && meters > 0 && estimate > 0) {
      final runScale = run.runStepLengthM / RunRecord.defaultRunStepLengthM;
      runStepScale = (runScale * meters / estimate).clamp(0.5, 2.0);
    }
    unawaited(checkpoint());
    _notify();
  }

  void dismissRunNotice() {
    runNotice = null;
    _notify();
  }

  void _onHeartRate(HeartRateSample sample) {
    heartRate = sample;
    if (!isTracking) return;
    storage.appendHeartRate(sample.seconds, sample.bpm, sample.quality);
    if (sample.usable && canCount && mode == ActivityKind.steps) {
      runTracker.addHeartRate(sample.bpm!);
    }
  }

  void _keepScreenOn(bool on) {
    // Tracking pauses in the background, so keep the screen awake during a
    // session. Respect the global "keep app in foreground" setting.
    try {
      unawaited(
        WakelockPlus.toggle(
          enable: on || AppShutdownSettings.keepAppInForeground,
        ).catchError((Object _) {}),
      );
    } catch (_) {
      // Unsupported platform or test environment.
    }
  }

  Future<ActivitySession?> finish() async {
    if (current == null) return null;
    stopRun(reason: 'session');
    runNotice = null;
    finishSet();
    final result = current!;
    result.endedAt = DateTime.now();
    current = null;
    deviceId = null;
    await checkpoint();
    try {
      await storage.closeTrace();
    } catch (e) {
      storageError = 'Motion trace could not be saved. $e';
    }
    await source.close();
    _keepScreenOn(false);
    _notify();
    return result;
  }

  void addTrial(ActivitySession session, ValidationTrial trial) {
    session.trials.add(trial);
    unawaited(checkpoint());
    _notify();
  }

  void _onSample(MotionSample sample) {
    if (!isTracking) {
      _preRoll.add(sample);
      if (_preRoll.length > 250) _preRoll.removeFirst();
    }
    final wasInterrupted = interruption != null;
    interruption = null;
    _lastArrival = DateTime.now();
    if (wasInterrupted) engine.recalibrate();
    final update =
        paused || backgrounded ? const ActivityUpdate() : engine.add(sample);
    if (mode != ActivityKind.steps) {
      if (canCount) {
        _setClock.start();
      } else {
        _setClock.stop();
      }
    }
    if (isTracking && canCount && mode == ActivityKind.steps) {
      final event =
          runTracker.addSample(sample.seconds, sample.acceleration.length);
      runTracker.addSteps(sample.seconds, update.steps);
      if (activeRun != null && runTracker.running) {
        _firstRunningAt ??= DateTime.now();
      }
      if (event == RunEvent.autoStarted) {
        _beginRun(
          automatic: true,
          startedAt: DateTime.now().subtract(
            Duration(
              milliseconds: (runTracker.streakSeconds * 1000).round(),
            ),
          ),
        );
      } else if (event == RunEvent.autoStopped) {
        stopRun(reason: 'auto');
      }
    }
    if (isTracking) {
      if (update.steps > 0) {
        current!.steps += update.steps;
        _dailySteps[_day] = todaySteps + update.steps;
      }
      repetitions += update.repetitions;
      if (update.jump != null) current!.jumps.add(update.jump!);
      storage.append(
        sample,
        mode,
        paused || backgrounded,
        engine.calibrated,
        update.steps,
        update.repetitions,
        update.jump?.heightCm,
      );
      if (update.steps > 0 || update.repetitions > 0 || update.jump != null) {
        unawaited(checkpoint());
      }
    }
    _signal.add(engine.movement);
    if (_signal.length > 160) _signal.removeFirst();
    // Algorithms consume every sample; widgets redraw at most 10 times/s.
    if (_lastUiUpdate == null ||
        _lastArrival!.difference(_lastUiUpdate!).inMilliseconds >= 100) {
      _lastUiUpdate = _lastArrival;
      _notify();
    }
  }

  void _interrupt(String message) {
    if (interruption == message) return;
    interruption = message;
    _setClock.stop();
    engine.recalibrate();
    _notify();
  }

  /// Checkpoints counts and current partial set without resuming it on restart.
  Future<void> checkpoint() async {
    if (storageError?.startsWith('Saved sessions could not be read') ?? false) {
      return;
    }
    final recentDays = _dailySteps.keys.toList()..sort();
    for (final day in recentDays.take(math.max(0, recentDays.length - 90))) {
      _dailySteps.remove(day);
    }
    final run = activeRun;
    final snapshot = <String, dynamic>{
      'schemaVersion': 1,
      'checkpointAt': DateTime.now().toIso8601String(),
      'dailySteps': _dailySteps,
      'runStepScale': runStepScale,
      'sessions': sessions.take(200).map((s) {
        final json = s.toJson();
        if (identical(s, current) && run != null) {
          // The active run is saved as far as it got; restored as interrupted.
          final partial = RunRecord.fromJson(run.toJson())
            ..bins = RunTracker.trim(runTracker.activeBins);
          json['runs'] = [...s.runs.map((r) => r.toJson()), partial.toJson()];
        }
        if (identical(s, current) &&
            mode != ActivityKind.steps &&
            mode != ActivityKind.jumps) {
          json['sets'] = [
            ...s.sets.map((e) => e.toJson()),
            ExerciseSet(
              kind: mode,
              repetitions: repetitions,
              seconds: setSeconds,
            ).toJson(),
          ];
        }
        return json;
      }).toList(),
    };
    try {
      await storage.save(snapshot);
      await storage.flushTrace();
    } catch (e) {
      storageError = 'Session could not be saved. $e';
      _notify();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      backgrounded = true;
      _setClock.stop();
      engine.recalibrate();
      unawaited(checkpoint());
    } else if (state == AppLifecycleState.resumed && backgrounded) {
      backgrounded = false;
      engine.recalibrate();
      if (!paused && mode != ActivityKind.steps) _setClock.start();
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    unawaited(_sampleSubscription.cancel());
    unawaited(_statusSubscription.cancel());
    unawaited(_heartRateSubscription.cancel());
    unawaited(_opticalSubscription.cancel());
    if (current != null) _keepScreenOn(false);
    unawaited(checkpoint().whenComplete(storage.closeTrace));
    source.dispose();
    super.dispose();
  }
}
