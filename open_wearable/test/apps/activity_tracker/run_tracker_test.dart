import 'package:flutter_test/flutter_test.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_models.dart';
import 'package:open_wearable/apps/activity_tracker/models/run_tracker.dart';

/// Feeds a [RunTracker] with 100 Hz acceleration magnitudes and step events.
/// Running steps contain one near-free-fall sample, walking steps do not.
class _Sim {
  _Sim([RunTracker? tracker]) : tracker = tracker ?? RunTracker();
  final RunTracker tracker;
  double time = 0;

  /// Repeats every n-th sample with the same timestamp (live BLE duplicates),
  /// followed by a stale sample 10 ms in the past. 0 disables this.
  int duplicateEvery = 0;
  int _count = 0;

  void _sample(double magnitude) {
    time += 0.01;
    tracker.addSample(time, magnitude);
    if (duplicateEvery > 0 && ++_count % duplicateEvery == 0) {
      tracker.addSample(time, magnitude);
      tracker.addSample(time - 0.01, magnitude);
    }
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

  test('runs are never started or stopped automatically', () {
    final s = _Sim()..run(300);
    expect(s.tracker.active, isFalse);
    expect(s.tracker.activeBins, isEmpty);
    expect(s.tracker.stop(), isEmpty);

    s.tracker.start();
    s
      ..run(60)
      ..still(600);
    expect(s.tracker.active, isTrue);
    expect(s.tracker.activeBins.first.offsetSeconds, 0);
  });

  test('walking at start and end is trimmed, walking in between counts', () {
    final s = _Sim()
      ..walk(30)
      ..tracker.start();
    s
      ..walk(60)
      ..run(300)
      ..walk(60)
      ..run(120)
      ..walk(250);
    final trimmed = RunTracker.trimRecording(s.tracker.stop());
    final bins = trimmed.bins;
    final covered = bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered, closeTo(300 + 60 + 120, 10));
    // The cut-off ends are reported, in 5 s bins.
    expect(trimmed.trimmedStart, closeTo(60, 6));
    expect(trimmed.trimmedEnd, closeTo(250, 6));
    final walking = bins.fold<int>(0, (n, b) => n + b.walkingSteps);
    // ~109 walking steps in the middle; none from the 60 s before or after.
    expect(walking, inInclusiveRange(95, 125));
  });

  test('duplicate and reordered samples do not reset running', () {
    // Live streams repeat timestamps; every 0.3 s here, i.e. more often than
    // the 4 steps needed for a running decision.
    double runningSeconds(int duplicateEvery) {
      final s = _Sim()
        ..duplicateEvery = duplicateEvery
        ..tracker.start()
        ..walk(10)
        ..run(30);
      expect(s.tracker.running, isTrue);
      return RunTracker.trimRecording(s.tracker.stop())
          .bins
          .fold<double>(0, (n, b) => n + b.runningSeconds);
    }

    final clean = runningSeconds(0);
    expect(clean, greaterThan(25));
    expect(runningSeconds(30), closeTo(clean, 0.05));
  });

  test('a large backward time jump still counts as a gap', () {
    final s = _Sim()..run(10);
    expect(s.tracker.running, isTrue);
    s.tracker.addSample(s.time - 5, 12);
    expect(s.tracker.running, isFalse);
  });

  test('stop returns the whole recording, trimming happens afterwards', () {
    final s = _Sim()..tracker.start();
    s
      ..walk(60)
      ..run(60)
      ..walk(30);
    final recording = s.tracker.stop();
    double covered(List<RunBin> bins) =>
        bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered(recording), closeTo(150, 2));
    expect(recording.first.offsetSeconds, 0);
    expect(covered(RunTracker.trimRecording(recording).bins), closeTo(60, 8));

    // Without any running the whole recording is kept, nothing trimmed.
    final none = _Sim()..tracker.start();
    none.walk(60);
    final walk = RunTracker.trimRecording(none.tracker.stop());
    expect(covered(walk.bins), closeTo(60, 2));
    expect(walk.trimmedStart, 0);
    expect(walk.trimmedEnd, 0);
  });

  test('a pause does not count as run time', () {
    final s = _Sim()..tracker.start();
    s.run(60);
    // Sensor time jumps by 10 min, e.g. paused tracking.
    s.time += 600;
    s.run(60);
    final bins = RunTracker.trimRecording(s.tracker.stop()).bins;
    final covered = bins.fold<double>(0, (n, b) => n + b.seconds);
    expect(covered, closeTo(120, 8));
  });

  test('stats split running and walking, an edit rescales both', () {
    final bins = [
      RunBin(
        offsetSeconds: 0,
        seconds: 60,
        steps: 170,
        flightSteps: 170,
        runningSeconds: 60,
      ),
      RunBin(offsetSeconds: 60, seconds: 60, steps: 100),
    ];
    final run = RunRecord(
      id: 'r',
      startedAt: DateTime(2026),
      bins: bins,
    );
    var stats = run.stats;
    expect(stats.estimatedDistanceM, closeTo(170 * 1.0 + 100 * 0.7, 1e-9));
    expect(stats.runningShare, 0.5);
    expect(stats.runningSeconds, 60);
    expect(stats.walkingSeconds, 60);
    expect(stats.runningSteps, 170);
    expect(stats.walkingSteps, 100);
    expect(stats.runningStepShare, closeTo(170 / 270, 1e-9));
    expect(stats.cadenceSpm, closeTo(135, 1e-9));
    expect(stats.runningCadenceSpm, closeTo(170, 1e-9));
    expect(stats.walkingCadenceSpm, closeTo(100, 1e-9));
    expect(stats.runningDistanceM, closeTo(170, 1e-9));
    expect(stats.walkingDistanceM, closeTo(70, 1e-9));
    expect(stats.paceSecondsPerKm, closeTo(120 / 0.24, 1e-6));
    expect(stats.runningPaceSecondsPerKm, closeTo(60 / 0.17, 1e-6));
    expect(stats.walkingPaceSecondsPerKm, closeTo(60 / 0.07, 1e-6));
    run.editedDistanceM = 480;
    stats = run.stats;
    expect(stats.distanceM, 480);
    expect(stats.paceSecondsPerKm, closeTo(250, 1e-6));
    // Both parts scale by 2: 340 m running, 140 m walking.
    expect(stats.runningDistanceM, closeTo(340, 1e-9));
    expect(stats.walkingDistanceM, closeTo(140, 1e-9));
    expect(stats.runningPaceSecondsPerKm, closeTo(60 / 0.34, 1e-6));
    // The first bin covered 170 of 240 m, scaled by 2 → 340 m in 60 s.
    expect(stats.points.first.paceSecondsPerKm, closeTo(60 / 0.34, 1e-6));
  });

  test('flight and ground contact time come from running steps only', () {
    final s = _Sim()..tracker.start();
    s
      ..walk(20)
      ..run(30);
    final stats = RunRecord(
      id: 'r',
      startedAt: DateTime(2026),
      bins: RunTracker.trimRecording(s.tracker.stop()).bins,
    ).stats;
    // Simulated running: 0.35 s steps with one 10 ms near-free-fall sample.
    expect(stats.flightSeconds, closeTo(0.01, 0.002));
    expect(stats.contactSeconds, closeTo(0.34, 0.002));
  });

  test('steps during running time count as running steps', () {
    final s = _Sim()..tracker.start();
    s.run(30);
    final bins = s.tracker.stop();
    final whileRunning = bins.fold<int>(0, (n, b) => n + b.stepsWhileRunning);
    final withFlight = bins.fold<int>(0, (n, b) => n + b.flightSteps);
    // The first steps of a bout come before the classifier reports running.
    expect(whileRunning, inInclusiveRange(withFlight - 5, withFlight));
    // Older sessions without the value fall back to steps with flight.
    final old = RunBin.fromJson({
      'o': 0,
      'd': 5,
      's': 14,
      'rs': 12,
      'r': 5,
    });
    expect(old.stepsWhileRunning, 12);
    expect(old.walkingSteps, 2);
  });

  RunBin running(double offset, double seconds, int steps) => RunBin(
        offsetSeconds: offset,
        seconds: seconds,
        steps: steps,
        flightSteps: steps,
        runningSeconds: seconds,
      );
  RunBin walking(double offset, double seconds, int steps) =>
      RunBin(offsetSeconds: offset, seconds: seconds, steps: steps);
  RunStats statsOf(List<RunBin> bins) => RunRecord(
        id: 'r',
        startedAt: DateTime(2026),
        bins: bins,
      ).stats;

  test('splits, breaks and halves', () {
    final stats = statsOf([
      running(0, 600, 1700), // 1700 m
      walking(600, 60, 100), // 70 m
      running(660, 600, 1500), // 1500 m
    ]);
    // 1 km after 1000 / 1700 of the first 600 s.
    expect(stats.splits.first.seconds, closeTo(600 * 1000 / 1700, 1e-6));
    expect(stats.splits, hasLength(4));
    expect(stats.splits[1].distanceM, 1000);
    expect(stats.splits.last.distanceM, closeTo(270, 1e-6));
    final total = stats.splits.fold<double>(0, (n, s) => n + s.seconds);
    expect(total, closeTo(1260, 1e-6));
    expect(stats.walkBreaks, 1);
    expect(stats.walkBreakSeconds, 60);
    expect(stats.longestWalkBreakSeconds, 60);
    expect(stats.longestRunningStretchSeconds, 600);
    expect(stats.firstHalf!.cadenceSpm, closeTo(170, 1e-9));
    expect(stats.secondHalf!.cadenceSpm, closeTo(150, 1e-9));
    expect(stats.runningStepLengthM, closeTo(1.0, 1e-9));
    expect(stats.walkingStepLengthM, closeTo(0.7, 1e-9));

    // Walking at the ends is not a break.
    final ends = statsOf([
      walking(0, 30, 50),
      running(30, 60, 170),
      walking(90, 30, 50),
    ]);
    expect(ends.walkBreaks, 0);
  });

  test('cadence steadiness from fully running bins', () {
    final steady = statsOf([
      for (var i = 0; i < 6; i++) running(i * 5.0, 5, 14),
    ]);
    expect(steady.cadenceVariation, closeTo(0, 1e-9));
    final uneven = statsOf([
      for (var i = 0; i < 6; i++) running(i * 5.0, 5, i.isEven ? 12 : 16),
    ]);
    expect(uneven.cadenceVariation, closeTo(2 / 14, 1e-9));
  });

  test('a run is compared with earlier runs only', () {
    RunRecord at(int day, List<RunBin> bins) => RunRecord(
          id: '$day',
          startedAt: DateTime(2026, 11, day),
          bins: bins,
        );
    final earlier1 = at(1, [running(0, 300, 840)]); // 840 m in 300 s
    final earlier2 = at(2, [running(0, 600, 1680)]); // 1680 m in 600 s
    final later = at(9, [running(0, 1200, 3600)]);
    final walkOnly = at(3, [walking(0, 600, 1000)]);
    final run = at(5, [running(0, 900, 2550)]); // 2550 m in 900 s

    final c = RunComparison.of(run, [later, earlier1, run, earlier2, walkOnly]);
    expect(c.previousRuns, 2);
    expect(c.averageDistanceM, closeTo((840 + 1680) / 2, 1e-9));
    expect(c.averageRunningCadenceSpm, closeTo(168, 1e-9));
    expect(c.longestDistance, isTrue);
    // 353 s/km now vs. 357 s/km in both earlier runs.
    expect(c.fastestRunningPace, isTrue);

    expect(RunComparison.of(earlier1, [earlier1, earlier2]).previousRuns, 0);
  });

  test('runs survive a JSON round trip, including older automatic runs', () {
    final session = ActivitySession(
      id: 's',
      startedAt: DateTime(2026),
      deviceName: 'ear',
      runs: [
        RunRecord(
          id: 'r',
          startedAt: DateTime(2026),
          endReason: 'auto',
          editedDistanceM: 1234,
          trimmedStartSeconds: 12,
          trimmedEndSeconds: 34,
          bins: [RunBin(offsetSeconds: 0, seconds: 5, steps: 14)],
        ),
      ],
    );
    final restored = ActivitySession.fromJson(session.toJson());
    final run = restored.runs.single;
    // Older runs stored `automatic`; it is ignored when read.
    expect(
      RunRecord.fromJson({...run.toJson(), 'automatic': true}).endReason,
      'auto',
    );
    expect(run.endReason, 'auto');
    expect(run.editedDistanceM, 1234);
    expect(run.trimmedStartSeconds, 12);
    expect(run.trimmedEndSeconds, 34);
    expect(run.bins.single.steps, 14);
  });
}
