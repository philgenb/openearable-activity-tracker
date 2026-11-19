import 'package:flutter_test/flutter_test.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_models.dart';
import 'package:open_wearable/apps/activity_tracker/models/run_tracker.dart';

/// Feeds a [RunTracker] with 100 Hz acceleration magnitudes and step events.
/// Running steps contain one near-free-fall sample, walking steps do not.
class _Sim {
  _Sim([RunTracker? tracker]) : tracker = tracker ?? RunTracker();
  final RunTracker tracker;
  double time = 0;
  final events = <(double, RunEvent)>[];

  void _sample(double magnitude) {
    time += 0.01;
    final e = tracker.addSample(time, magnitude);
    if (e != null) events.add((time, e));
  }

  void run(double seconds) => _steps(seconds, 0.35, running: true);
  void walk(double seconds) => _steps(seconds, 0.55, running: false);

  void _steps(double seconds, double interval, {required bool running}) {
    final samples = (interval * 100).round();
    for (var n = 0; n < seconds / interval; n++) {
      for (var i = 0; i < samples; i++) {
        _sample(
          running && i == samples ~/ 2
              ? 1.0
              : running
                  ? 12
                  : 8,
        );
      }
      tracker.addSteps(time, 1);
    }
  }

  void still(double seconds) {
    for (var i = 0; i < seconds * 100; i++) {
      _sample(9.81);
    }
  }
}

void main() {
  test('walking is not running, running is recognised after a few steps', () {
    final s = _Sim()..walk(20);
    expect(s.tracker.running, isFalse);
    s.run(3);
    expect(s.tracker.running, isTrue);
    s.walk(8);
    expect(s.tracker.running, isFalse);
  });

  test('a run starts automatically after 2 min of running, backdated', () {
    final s = _Sim()
      ..walk(30)
      ..run(110);
    expect(s.tracker.active, isFalse);
    s.run(15);
    expect(s.events.map((e) => e.$2), [RunEvent.autoStarted]);
    expect(s.tracker.startedAutomatically, isTrue);
    // The run already contains the 2 min that led to the automatic start,
    // but not the walking before.
    final bins = RunTracker.trim(s.tracker.activeBins);
    final covered = bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered, closeTo(125, 6));
    expect(bins.fold<int>(0, (n, b) => n + b.walkingSteps), lessThan(10));
  });

  test('walking at start and end is trimmed, walking in between counts', () {
    final s = _Sim()
      ..walk(60)
      ..run(300)
      ..walk(60)
      ..run(120)
      ..walk(250);
    expect(
      s.events.map((e) => e.$2),
      [RunEvent.autoStarted, RunEvent.autoStopped],
    );
    // Auto stop fires 4 min after the last running moment.
    expect(s.events.last.$1, closeTo(60 + 300 + 60 + 120 + 240, 6));
    final bins = s.tracker.stop();
    final covered = bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered, closeTo(300 + 60 + 120, 10));
    final walking = bins.fold<int>(0, (n, b) => n + b.walkingSteps);
    // ~109 walking steps in the middle; none from the 60 s before or after.
    expect(walking, inInclusiveRange(95, 125));
  });

  test('a short stop keeps the streak, a long one resets it', () {
    final s = _Sim()
      ..run(70)
      ..still(5)
      ..run(65);
    expect(s.tracker.active, isTrue);

    final reset = _Sim()
      ..run(70)
      ..still(30)
      ..run(65);
    expect(reset.tracker.active, isFalse);
  });

  test('manual start trims leading walking, no running gives no run', () {
    final s = _Sim()..tracker.start();
    s
      ..walk(60)
      ..run(60)
      ..walk(30);
    final bins = s.tracker.stop();
    final covered = bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered, closeTo(60, 8));
    expect(s.events, isEmpty);

    final none = _Sim()..tracker.start();
    none.walk(60);
    expect(none.tracker.stop(), isEmpty);
  });

  test('a pause neither counts as run time nor triggers the auto stop', () {
    final s = _Sim()..tracker.start();
    s.run(60);
    // Sensor time jumps by 10 min, e.g. paused tracking.
    s.time += 600;
    s.run(60);
    expect(s.events, isEmpty);
    final bins = s.tracker.stop();
    final covered = bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered, closeTo(120, 8));
  });

  test('stats estimate distance and pace, an edit rescales both', () {
    final bins = [
      RunBin(
        offsetSeconds: 0,
        seconds: 60,
        steps: 170,
        runningSteps: 170,
        runningSeconds: 60,
        heartRateBpm: 150,
        maxHeartRateBpm: 160,
      ),
      RunBin(offsetSeconds: 60, seconds: 60, steps: 100),
    ];
    final run = RunRecord(
      id: 'r',
      startedAt: DateTime(2026),
      automatic: false,
      bins: bins,
    );
    var stats = run.stats;
    expect(stats.estimatedDistanceM, closeTo(170 * 1.0 + 100 * 0.7, 1e-9));
    expect(stats.cadenceSpm, closeTo(170, 1e-9));
    expect(stats.paceSecondsPerKm, closeTo(120 / 0.24, 1e-6));
    expect(stats.heartRateBpm, 150);
    expect(stats.maxHeartRateBpm, 160);
    run.editedDistanceM = 480;
    stats = run.stats;
    expect(stats.distanceM, 480);
    expect(stats.paceSecondsPerKm, closeTo(250, 1e-6));
    // The first bin covered 170 of 240 m, scaled by 2 → 340 m in 60 s.
    expect(stats.points.first.paceSecondsPerKm, closeTo(60 / 0.34, 1e-6));
  });

  test('runs survive a JSON round trip inside a session', () {
    final session = ActivitySession(
      id: 's',
      startedAt: DateTime(2026),
      deviceName: 'ear',
      runs: [
        RunRecord(
          id: 'r',
          startedAt: DateTime(2026),
          automatic: true,
          endReason: 'auto',
          editedDistanceM: 1234,
          bins: [RunBin(offsetSeconds: 0, seconds: 5, steps: 14)],
        ),
      ],
    );
    final restored = ActivitySession.fromJson(session.toJson());
    final run = restored.runs.single;
    expect(run.automatic, isTrue);
    expect(run.endReason, 'auto');
    expect(run.editedDistanceM, 1234);
    expect(run.bins.single.steps, 14);
  });
}
