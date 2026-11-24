import 'package:flutter_test/flutter_test.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_engine.dart';
import 'package:open_wearable/apps/activity_tracker/models/activity_models.dart';
import 'package:open_wearable/apps/activity_tracker/models/run_gap_filler.dart';

MotionSample _at(double t, [double z = 0]) => MotionSample(
      t,
      MotionVector(0, 0, z),
      gyroscope: MotionVector(z, 0, 0),
    );

void main() {
  test('fills a short gap linearly', () {
    final filler = RunGapFiller()..add(_at(1));
    final gap = filler.add(_at(1.5, 10));
    expect(gap.missingSeconds, 0);
    expect(gap.filled, hasLength(49));
    for (final (i, s) in gap.filled.indexed) {
      expect(s.filled, isTrue);
      expect(s.seconds, closeTo(1.01 + i * 0.01, 1e-9));
      expect(s.acceleration.z, closeTo((i + 1) * 0.2, 1e-9));
      expect(s.gyroscope!.x, closeTo((i + 1) * 0.2, 1e-9));
    }
  });

  test('limits: normal spacing, 0.6 s, longer', () {
    final filler = RunGapFiller()..add(_at(0));
    expect(filler.add(_at(0.1)).filled, isEmpty);
    expect(filler.add(_at(0.69)).filled, hasLength(58));
    final long = filler.add(_at(1.31));
    expect(long.filled, isEmpty);
    expect(long.missingSeconds, closeTo(0.62, 1e-9));
  });

  test('duplicates, pauses and clock changes are no lost data', () {
    final filler = RunGapFiller()..add(_at(100));
    expect(filler.add(_at(100)).filled, isEmpty);
    expect(filler.add(_at(99.9)).filled, isEmpty);
    expect(filler.add(_at(100.3)).filled, hasLength(29));
    filler.reset();
    expect(filler.add(_at(200)).missingSeconds, 0);
    // The clock restarted after 3 s without data, then jumped forward.
    expect(filler.add(_at(1), elapsedSeconds: 3).missingSeconds, 3);
    final jump = filler.add(_at(1e9), elapsedSeconds: 0.01);
    expect(jump.missingSeconds, 0);
    expect(jump.filled, isEmpty);
    expect(filler.add(_at(2e9)).missingSeconds, 0); // Replay.
  });

  test('filled samples never create a jump', () {
    // Still, take-off, flight, landing: a jump if the samples were measured.
    int jumps({required bool filled}) {
      final engine = ActivityEngine();
      var t = 0.0, count = 0;
      void feed(int samples, double z, {bool filled = false}) {
        for (var i = 0; i < samples; i++) {
          t += 0.01;
          final update = engine.add(
            MotionSample(
              t,
              MotionVector(0, 0, z),
              gyroscope: MotionVector.zero,
              filled: filled,
            ),
          );
          if (update.jump != null) count++;
        }
      }

      feed(250, 9.80665);
      feed(60, 9.80665, filled: filled);
      feed(10, 14);
      feed(40, 0.5, filled: filled);
      feed(10, 16);
      feed(100, 9.80665);
      return count;
    }

    expect(jumps(filled: false), 1);
    expect(jumps(filled: true), 0);
  });
}
