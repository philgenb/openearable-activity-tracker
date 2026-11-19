import 'package:flutter_test/flutter_test.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_models.dart';
import 'package:open_wearable/apps/activity_tracker/models/run_tracker.dart';
import 'package:open_wearable/apps/activity_tracker/view_models/activity_tracker_controller.dart';
import 'activity_test_support.dart';

Future<(ActivityTrackerController, ReplayActivitySource, MemoryActivityStorage)>
    _tracking({RunTracker? runTracker}) async {
  final source = ReplayActivitySource();
  final storage = MemoryActivityStorage();
  final c = ActivityTrackerController(
    source: source,
    storage: storage,
    runTracker: runTracker,
    observeLifecycle: false,
  );
  await c.prepare('ear');
  source.still();
  await c.start();
  return (c, source, storage);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('running steps also count as steps and are classified as running',
      () async {
    final (c, source, _) = await _tracking();
    source.run(20);
    expect(c.current!.steps, inInclusiveRange(52, 57));
    expect(c.runTracker.running, isTrue);
    source.walk(20);
    expect(c.runTracker.running, isFalse);
    c.dispose();
  });

  test('auto start after 2 min of running, auto stop after 4 min without',
      () async {
    final (c, source, _) = await _tracking();
    source.walk(40);
    source.run(110);
    expect(c.activeRun, isNull);
    source.run(20);
    expect(c.activeRun, isNotNull);
    expect(c.activeRun!.automatic, isTrue);
    expect(c.runNotice, contains('automatically'));
    // Live statistics already include the 2 min before the start.
    expect(c.liveRunStats!.seconds, greaterThan(120));
    // walk() takes steps at 2 steps/s: 50 s walking, then 260 s walking.
    source.walk(100);
    source.run(60);
    source.walk(520);
    expect(c.activeRun, isNull);
    final run = c.current!.runs.single;
    expect(run.endReason, 'auto');
    final stats = run.stats;
    // 130 s + 50 s walking + 60 s running; walking before/after trimmed.
    expect(stats.seconds, closeTo(130 + 50 + 60, 15));
    expect(stats.steps - stats.runningSteps, inInclusiveRange(85, 115));
    c.dispose();
  });

  test('manual run trims walking, keeps steps and records heart rate',
      () async {
    final (c, source, storage) = await _tracking();
    c.startRun();
    expect(c.activeRun!.automatic, isFalse);
    source.walk(30);
    for (var i = 0; i < 60; i++) {
      source.run(1);
      source.heartRateAt(150 + i / 6);
    }
    source.heartRateAt(70, quality: 'bad');
    source.walk(30);
    final steps = c.current!.steps;
    c.stopRun();
    final run = c.current!.runs.single;
    final stats = run.stats;
    // Trimming works on 5 s bins: each end may keep up to one bin of walking.
    expect(stats.seconds, inInclusiveRange(58, 72));
    expect(stats.heartRateBpm, closeTo(155, 2));
    expect(stats.maxHeartRateBpm, closeTo(160, 1));
    expect(stats.cadenceSpm, closeTo(168, 10));
    // Every step stays in the step counter, walking or running.
    expect(c.current!.steps, steps);
    expect(steps, greaterThan(stats.steps));
    c.dispose();
    expect(storage.rawSamples, greaterThan(9000));
  });

  test('a manual run without running is discarded', () async {
    final (c, source, _) = await _tracking();
    c.startRun();
    source.walk(30);
    c.stopRun();
    expect(c.current!.runs, isEmpty);
    expect(c.runNotice, contains('No running'));
    c.dispose();
  });

  test('exercises are blocked during a run; ending the session ends it',
      () async {
    final (c, source, _) = await _tracking();
    c.startRun();
    source.run(30);
    c.startExercise(ActivityKind.squats);
    expect(c.mode, ActivityKind.steps);
    final session = await c.finish();
    expect(session!.runs.single.endReason, 'session');
    c.dispose();
  });

  test('editing the distance calibrates the step length of later runs',
      () async {
    final (c, source, _) = await _tracking();
    c.startRun();
    source.run(60);
    c.stopRun();
    final first = c.current!.runs.single;
    final estimate = first.stats.estimatedDistanceM;
    c.editRunDistance(first, estimate * 1.2);
    expect(first.stats.distanceM, closeTo(estimate * 1.2, 1e-6));
    expect(c.runStepScale, closeTo(1.2, 1e-6));
    c.startRun();
    source.run(60);
    c.stopRun();
    final second = c.current!.runs.last;
    expect(second.runStepLengthM, closeTo(1.2, 1e-6));
    c.dispose();
  });

  test('an active run is checkpointed and restored as interrupted', () async {
    final (c, source, storage) = await _tracking();
    c.startRun();
    source.run(60);
    await c.checkpoint();
    c.dispose();
    await Future<void>.delayed(Duration.zero);
    final restored = ActivityTrackerController(
      source: ReplayActivitySource(),
      storage: storage,
      observeLifecycle: false,
    );
    await restored.ready;
    final run = restored.sessions.single.runs.single;
    expect(run.interrupted, isTrue);
    expect(run.stats.seconds, closeTo(60, 8));
    restored.dispose();
  });
}
