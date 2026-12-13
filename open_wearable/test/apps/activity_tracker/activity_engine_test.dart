import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_engine.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_models.dart';

/// Flight time the engine reports for a raw [measured] flight.
double _reported(double measured) => measured - ActivityEngine.jumpFlightOffset;

/// Height in cm for a reported flight time.
double _height(double flight) =>
    ActivityEngine.gravity * flight * flight / 8 * 100;

class _Replay {
  final engine = ActivityEngine();
  double time = 0;
  int steps = 0, reps = 0;
  final jumps = <JumpAttempt>[];
  void sample(
    double z, {
    double dt = 0.01,
    MotionVector? acceleration,
    MotionVector gyro = MotionVector.zero,
  }) {
    time += dt;
    final e = engine.add(
      MotionSample(
        time,
        acceleration ?? MotionVector(0, 0, z),
        gyroscope: gyro,
      ),
    );
    steps += e.steps;
    reps += e.repetitions;
    if (e.jump != null) jumps.add(e.jump!);
  }

  void still([double seconds = 2]) {
    for (var i = 0; i < seconds * 100; i++) {
      sample(ActivityEngine.gravity);
    }
  }

  void walk(int count, double hz) {
    for (var i = 0; i < count / hz * 100; i++) {
      sample(
        ActivityEngine.gravity + 2.8 * math.sin(2 * math.pi * hz * i / 100),
      );
    }
    still(0.4);
  }

  void repeat(ActivityKind kind, int count) {
    engine.select(kind);
    still(1);
    final depth = kind == ActivityKind.squats ? 0.35 : 0.16;
    final period = kind == ActivityKind.squats ? 2.4 : 1.8;
    final omega = 2 * math.pi / period;
    for (var i = 0; i < count * period * 100; i++) {
      sample(
        ActivityEngine.gravity -
            depth / 2 * omega * omega * math.cos(omega * i / 100),
      );
    }
    still(0.8);
  }

  void jump({double flight = 0.4, double landing = 17, double dt = 0.01}) {
    still(1);
    for (var i = 0; i < 10; i++) {
      sample(15);
    }
    for (var i = 0; i < flight / dt; i++) {
      sample(0.2, dt: dt);
    }
    for (var i = 0; i < 6; i++) {
      sample(landing, dt: dt);
    }
    still(1);
  }

  /// Countermovement jump: 0.25 s dip at -4 m/s², 0.3 s push at [push]
  /// m/s², [flightSamples] free-fall samples, landing. Take-off speed at the
  /// free-fall crossing is about -1 + 0.3 * [push] m/s.
  void countermovement({
    int flightSamples = 53,
    double push = 12,
    bool quietStart = true,
  }) {
    if (quietStart) still(1);
    for (var i = 0; i < 25; i++) {
      sample(ActivityEngine.gravity - 4);
    }
    for (var i = 0; i < 30; i++) {
      sample(ActivityEngine.gravity + push);
    }
    for (var i = 0; i < flightSamples; i++) {
      sample(0.2);
    }
    for (var i = 0; i < 6; i++) {
      sample(17);
    }
    still(1);
  }
}

void main() {
  test('requires a still window and rejects invalid/duplicate timestamps', () {
    final r = _Replay()..still(1);
    expect(r.engine.calibrated, isFalse);
    r.still();
    expect(r.engine.calibrated, isTrue);
    expect(
      r.engine.add(MotionSample(r.time, const MotionVector(0, 0, 100))).steps,
      0,
    );
    r.sample(double.nan);
    expect(r.engine.calibrated, isFalse);
  });
  for (final frequency in [0.8, 1.5, 2.2, 3.0]) {
    test('counts periodic steps at $frequency Hz including the initial bout',
        () {
      final r = _Replay()
        ..still()
        ..walk(20, frequency);
      expect(r.steps, 20);
      expect(r.jumps, isEmpty);
    });
  }
  test('isolated peaks and slow unrelated head movements are not steps', () {
    final r = _Replay()..still();
    for (var i = 0; i < 1000; i++) {
      r.sample(
        ActivityEngine.gravity + 2 * math.sin(2 * math.pi * 0.25 * i / 100),
      );
    }
    expect(r.steps, 0);
  });
  test('gyro propagation rejects pure changes in head orientation', () {
    final r = _Replay()..still();
    for (var i = 0; i < 1000; i++) {
      final t = i / 100;
      final angle = 0.35 * math.sin(2 * math.pi * t);
      final omega = 0.35 * 2 * math.pi * math.cos(2 * math.pi * t);
      r.sample(
        0,
        acceleration: MotionVector(
          ActivityEngine.gravity * math.sin(angle),
          0,
          ActivityEngine.gravity * math.cos(angle),
        ),
        gyro: MotionVector(0, -omega, 0),
      );
    }
    expect(r.steps, 0);
  });
  for (final kind in [ActivityKind.squats, ActivityKind.pushUps]) {
    test('${kind.label} counts full cycles without counting steps', () {
      final r = _Replay()
        ..still()
        ..repeat(kind, 6);
      expect(r.reps, 6);
      expect(r.steps, 0);
    });
  }
  test('incomplete lowering does not count a repetition', () {
    final r = _Replay()..still();
    r.engine.select(ActivityKind.squats);
    r.still(1);
    for (var i = 0; i < 40; i++) {
      r.sample(8.8);
    }
    expect(r.reps, 0);
    r.engine.recalibrate();
    r.still(2);
    expect(r.reps, 0);
  });
  test('estimates jump height from flight time and excludes steps', () {
    final r = _Replay()..still();
    r.engine.select(ActivityKind.jumps);
    r.jump();
    expect(r.jumps, hasLength(1));
    expect(r.jumps.single.heightCm, closeTo(_height(_reported(0.4)), 1.1));
    expect(r.jumps.single.legPull, isFalse);
    expect(r.steps, 0);
  });
  test('jogging with brief unloading still counts steps in step mode', () {
    // Each stride dips below the free-fall threshold. Once the arming window
    // after standing still has passed, these dips must not hold steps back.
    final r = _Replay()..still();
    for (var i = 0; i < 2000; i++) {
      r.sample(
        ActivityEngine.gravity + 7 * math.sin(2 * math.pi * 3 * i / 100),
      );
    }
    expect(r.steps, greaterThan(40));
  });
  test('clipped impacts keep the height, slow samples do not', () {
    // Flight time only depends on the free-fall crossings, not on the peak.
    final clipped = _Replay()..still();
    clipped.engine.select(ActivityKind.jumps);
    clipped.jump(landing: 19.6);
    expect(
      clipped.jumps.single.heightCm,
      closeTo(_height(_reported(0.4)), 1.1),
    );
    final slow = _Replay()..still();
    slow.engine.select(ActivityKind.jumps);
    slow.jump(dt: 0.04);
    expect(slow.jumps.single.heightCm, isNull);
  });
  group('take-off speed cross-check', () {
    // Speed at the crossing is about 2.6 m/s, so a ballistic head flies
    // 2 * 2.6 / g = 0.53 s: the default 53 flight samples. Both heights then
    // use the same offset, which takes g * offset / 2 off the speed.
    const toeOffSpeed =
        2.6 - ActivityEngine.gravity * ActivityEngine.jumpFlightOffset / 2;
    final toeOffHeight =
        toeOffSpeed * toeOffSpeed / (2 * ActivityEngine.gravity) * 100;

    test('agrees with the flight time for a clean jump', () {
      final r = _Replay()..still();
      r.engine.select(ActivityKind.jumps);
      r.countermovement();
      final j = r.jumps.single;
      expect(j.takeoffSpeed, closeTo(toeOffSpeed, 0.08));
      expect(j.takeoffHeightCm, closeTo(toeOffHeight, 2));
      expect(j.heightCm, closeTo(j.takeoffHeightCm!, 1.5));
      expect(j.consistent, isTrue);
      expect(j.crossCheck, startsWith('Take-off agrees'));
    });

    test('flags a flight longer than the push-off allows', () {
      // Same push-off, 0.12 s more flight than it allows: bent-knee landing.
      final r = _Replay()..still();
      r.engine.select(ActivityKind.jumps);
      r.countermovement(flightSamples: 65);
      final j = r.jumps.single;
      expect(j.takeoffHeightCm, closeTo(toeOffHeight, 2));
      expect(j.heightGapCm, greaterThan(10));
      expect(j.consistent, isFalse);
      expect(j.crossCheck, startsWith('Landed on bent knees?'));
      expect(j.warning, isTrue);
      expect(j.heightCm, isNotNull, reason: 'flight height stays reported');
    });

    test('a saturated push-off gives no speed but keeps the height', () {
      final r = _Replay()..still();
      r.engine.select(ActivityKind.jumps);
      r.countermovement(push: 70);
      final j = r.jumps.single;
      expect(j.takeoffSpeed, isNull);
      expect(j.consistent, isNull);
      expect(j.heightCm, isNotNull);
      expect(j.crossCheck, 'Take-off not measured');
    });

    test('needs a quiet stance within 2.5 s before take-off', () {
      final r = _Replay()..still();
      r.engine.select(ActivityKind.jumps);
      r.still(1); // Anchor, then 3 s of fidgeting push it out of range.
      for (var i = 0; i < 300; i++) {
        r.sample(ActivityEngine.gravity + (i.isEven ? 0.5 : -0.5));
      }
      r.countermovement(quietStart: false);
      expect(r.jumps.single.takeoffSpeed, isNull);
      expect(r.jumps.single.heightCm, isNotNull);
    });

    test('survives a JSON round trip', () {
      const j = JumpAttempt(
        at: 1,
        flightSeconds: 0.45,
        heightCm: 24.8,
        takeoffSpeed: 2.2,
      );
      final copy = JumpAttempt.fromJson(j.toJson());
      expect(copy.takeoffSpeed, 2.2);
      expect(copy.consistent, j.consistent);
    });
  });
  test('a still device at 4 g or 0.25 g reports an IMU range mismatch', () {
    for (final factor in [4.0, 0.25]) {
      final r = _Replay();
      for (var i = 0; i < 100; i++) {
        r.sample(ActivityEngine.gravity * factor);
      }
      expect(r.engine.calibrated, isFalse);
      expect(r.engine.quality, 'IMU range mismatch · check firmware');
    }
  });
  test('flight offset corrects the value, not which jumps get a height', () {
    // A flat hop (21.11.2026, ~1 cm on video) measures about 0.15 s at the
    // ear. The minimum flight applies to that raw time, before the offset.
    final r = _Replay()..still();
    r.engine.select(ActivityKind.jumps);
    r.jump(flight: 0.15);
    expect(r.jumps.single.heightCm, isNotNull);
    expect(r.jumps.single.flightSeconds, lessThan(0.12));
  });
  test('a spike right after unloading does not restart the take-off', () {
    // Shape of an ear-worn recording (2026-11-13) with a fidgeting head, a
    // slow dip and a strong push. Right after the head unloads (20 -> 2.4) a
    // single 12.4 sample follows. Until 13.12.2026 it restarted the take-off
    // search; on 240 fps video such spikes come with the feet already up
    // (Session 8), so the take-off stays at the first unloading.
    final r = _Replay()..still();
    r.engine.select(ActivityKind.jumps);
    for (var i = 0; i < 100; i++) {
      r.sample(ActivityEngine.gravity + (i.isEven ? 1.2 : -1.2));
    }
    for (var i = 0; i < 40; i++) {
      r.sample(8.5);
    }
    for (var i = 0; i < 30; i++) {
      r.sample(20);
    }
    for (final v in [2.4, 12.4, 10.9, 4.0, 7.7, 3.2, 4.0, 3.7]) {
      r.sample(v);
    }
    for (var i = 0; i < 37; i++) {
      r.sample(1);
    }
    for (var i = 0; i < 10; i++) {
      r.sample(20);
    }
    r.still(1);
    expect(r.jumps, hasLength(1));
    // Head unloads (0.75 g) between the last 20 and the 2.4 sample, the
    // landing crossing is 1.3 ms after the last free-fall sample.
    const takeoff = 0.01 * (20 - 0.75 * ActivityEngine.gravity) / (20 - 2.4);
    const landing = 0.45 + 0.01 * 2.5 / 19;
    expect(
      r.jumps.single.flightSeconds,
      closeTo(_reported(landing - takeoff), 0.001),
    );
    expect(r.jumps.single.heightCm, isNotNull);
    expect(r.jumps.single.legPull, isTrue, reason: 'spike in the air');
  });
  test('in-air bumps without impact neither split nor end the flight', () {
    // Video comparison (2026-11-15): pulling the legs up lifts |a| at the
    // head above the free-fall threshold mid-air. Only an impact lands.
    final r = _Replay()..still();
    r.engine.select(ActivityKind.jumps);
    void flight(List<double> middle) {
      r.still(1);
      for (var i = 0; i < 10; i++) {
        r.sample(15);
      }
      for (var i = 0; i < 20; i++) {
        r.sample(0.5);
      }
      for (final v in middle) {
        r.sample(v);
      }
      for (var i = 0; i < 18; i++) {
        r.sample(0.5);
      }
      for (var i = 0; i < 6; i++) {
        r.sample(18);
      }
      r.still(1);
    }

    flight([6, 7, 6]);
    expect(r.jumps, hasLength(1));
    expect(r.jumps.single.flightSeconds, closeTo(_reported(0.41), 0.01));
    expect(r.jumps.single.heightCm, isNotNull);
    // A longer lift is still in the air (Session 8 hop into a deep squat):
    // only the impact lands.
    flight(List.filled(15, 6));
    expect(r.jumps, hasLength(2));
    expect(r.jumps.last.flightSeconds, closeTo(_reported(0.526), 0.002));
  });
  test('legs pulled up: take-off kept, spikes in the air flagged', () {
    // Session 8 (13.12.2026): with the legs pulled up the head hangs at
    // about 0.5 g after toe-off, then falls freely and spikes once more
    // before landing. Height comes from the first unloading; the spike is no
    // landing because free fall follows it.
    final r = _Replay()..still();
    r.engine.select(ActivityKind.jumps);
    r.still(1);
    for (var i = 0; i < 15; i++) {
      r.sample(25);
    }
    for (var i = 0; i < 12; i++) {
      r.sample(5); // Unloaded, not yet in free fall: 0.12 s hover.
    }
    for (var i = 0; i < 15; i++) {
      r.sample(1);
    }
    r.sample(14);
    r.sample(14);
    for (var i = 0; i < 20; i++) {
      r.sample(1);
    }
    for (var i = 0; i < 8; i++) {
      r.sample(25);
    }
    r.still(1);
    expect(r.jumps, hasLength(1));
    // Unloading 0.53 sample after the last push sample, landing 0.13 sample
    // after the last free-fall sample.
    const takeoff = 0.01 * (25 - 0.75 * ActivityEngine.gravity) / 20;
    const landing = 0.49 + 0.01 * 2.5 / 24;
    expect(
      r.jumps.single.flightSeconds,
      closeTo(_reported(landing - takeoff), 0.001),
    );
    expect(r.jumps.single.legPull, isTrue);
    expect(r.jumps.single.crossCheck, 'Legs pulled up?');
  });
  test('interpolates take-off and landing between samples', () {
    // Piecewise-linear profile: the crossings (take-off at 0.75 g, landing at
    // 3.5 m/s²) fall between samples
    // and move with the sampling phase. Without interpolation the error
    // would reach one sample period (10 ms).
    double profile(double t) {
      double ramp(double t0, double a, double b) =>
          a + (b - a) * ((t - t0) / 0.04).clamp(0.0, 1.0);
      if (t < 0) return ActivityEngine.gravity;
      if (t < 0.1) return 15;
      if (t < 0.6) return ramp(0.1, 15, 0.2);
      if (t < 0.7) return ramp(0.6, 0.2, 17);
      return ActivityEngine.gravity;
    }

    const truth = (0.6 + 0.04 * 3.3 / 16.8) -
        (0.1 + 0.04 * (15 - 0.75 * ActivityEngine.gravity) / 14.8);
    for (final phase in [0.0, 0.0025, 0.005, 0.0075]) {
      final r = _Replay()..still();
      r.engine.select(ActivityKind.jumps);
      r.still(1);
      final start = r.time + phase;
      for (var i = 0; i < 150; i++) {
        r.sample(profile(r.time + 0.01 - start));
      }
      r.still(1);
      expect(r.jumps.single.flightSeconds, closeTo(_reported(truth), 0.001));
    }
  });
  test('data gaps discard partial flight and do not invent counts', () {
    final r = _Replay()
      ..still()
      ..walk(10, 2);
    final previous = r.steps;
    r.sample(9.8, dt: 3);
    expect(r.engine.calibrated, isFalse);
    expect(r.steps, previous);
    r.still();
    r.walk(5, 2);
    expect(r.steps, previous + 5);
  });
  test('clock restarts recover and initial calibration can be replayed', () {
    final r = _Replay()..still();
    final saved = r.engine.calibration;
    r.time = 0;
    r.sample(ActivityEngine.gravity);
    expect(r.engine.calibrated, isFalse);
    r.still();
    expect(r.engine.calibrated, isTrue);
    r.engine.restoreCalibration(saved);
    r.walk(5, 2);
    expect(r.steps, 5);
    expect(
      () => r.engine.restoreCalibration({'x': double.nan}),
      throwsArgumentError,
    );
  });
}
