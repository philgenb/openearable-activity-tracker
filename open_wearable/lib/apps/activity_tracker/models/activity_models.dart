import 'dart:math' as math;
import 'run_tracker.dart';

/// Engine modes selected by the user. Running is not a mode: steps keep
/// counting during a run, and [RunTracker] classifies them on top.
enum ActivityKind {
  steps('Steps'),
  squats('Squats'),
  pushUps('Push-ups'),
  jumps('Jump test');

  const ActivityKind(this.label);
  final String label;
}

/// IMU vector in sensor coordinates, using SI units.
class MotionVector {
  const MotionVector(this.x, this.y, this.z);
  static const zero = MotionVector(0, 0, 0);
  final double x, y, z;
  MotionVector operator +(MotionVector b) =>
      MotionVector(x + b.x, y + b.y, z + b.z);
  MotionVector operator -(MotionVector b) =>
      MotionVector(x - b.x, y - b.y, z - b.z);
  MotionVector operator *(double s) => MotionVector(x * s, y * s, z * s);
  double dot(MotionVector b) => x * b.x + y * b.y + z * b.z;
  MotionVector cross(MotionVector b) =>
      MotionVector(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x);
  double get length => math.sqrt(dot(this));
  MotionVector get unit => length > 0 ? this * (1 / length) : zero;
  bool get isFinite => x.isFinite && y.isFinite && z.isFinite;
}

/// One accelerometer sample plus a recent gyroscope sample (rad/s).
/// [seconds] uses the sensor clock, converted using its timestamp exponent.
class MotionSample {
  const MotionSample(this.seconds, this.acceleration, {this.gyroscope});
  final double seconds;
  final MotionVector acceleration;
  final MotionVector? gyroscope;
}

/// Raw optical (PPG) sample in sensor seconds, kept for export.
class OpticalSample {
  const OpticalSample(
    this.seconds, {
    required this.red,
    required this.ir,
    required this.green,
    required this.ambient,
  });
  final double seconds, red, ir, green, ambient;
}

/// Heart-rate estimate from the PPG filter, about once per second.
/// [bpm] is null when the filter rejected the window.
class HeartRateSample {
  const HeartRateSample(this.seconds, this.bpm, this.quality);
  final double seconds;
  final double? bpm;

  /// `good`, `fair`, `bad` or `unavailable`.
  final String quality;

  /// Only estimates the filter rated at least fair are used for statistics.
  bool get usable => bpm != null && (quality == 'good' || quality == 'fair');
}

/// Flight-time estimate. A null height explicitly marks an unusable attempt.
class JumpAttempt {
  const JumpAttempt({
    required this.at,
    required this.flightSeconds,
    this.heightCm,
    this.reason,
  });
  final double at, flightSeconds;
  final double? heightCm;
  final String? reason;
  Map<String, dynamic> toJson() => {
        'at': at,
        'flightSeconds': flightSeconds,
        'heightCm': heightCm,
        'reason': reason,
      };
  factory JumpAttempt.fromJson(Map<String, dynamic> j) => JumpAttempt(
        at: (j['at'] as num).toDouble(),
        flightSeconds: (j['flightSeconds'] as num).toDouble(),
        heightCm: (j['heightCm'] as num?)?.toDouble(),
        reason: j['reason'] as String?,
      );
}

/// A completed manually selected exercise set.
class ExerciseSet {
  const ExerciseSet({
    required this.kind,
    required this.repetitions,
    required this.seconds,
  });
  final ActivityKind kind;
  final int repetitions, seconds;
  Map<String, dynamic> toJson() =>
      {'kind': kind.name, 'repetitions': repetitions, 'seconds': seconds};
  factory ExerciseSet.fromJson(Map<String, dynamic> j) => ExerciseSet(
        kind: ActivityKind.values.byName(j['kind']),
        repetitions: j['repetitions'],
        seconds: j['seconds'],
      );
}

/// Independent ground truth for a single trial; no inferred labels are used.
class ValidationTrial {
  const ValidationTrial({
    required this.participant,
    required this.pattern,
    required this.referenceSource,
    required this.kind,
    required this.detected,
    required this.reference,
    this.estimatedHeightCm,
    this.referenceHeightCm,
    this.resultLabel = '',
    this.capturedAt,
  });
  final String participant, pattern, referenceSource;
  final String resultLabel;
  final DateTime? capturedAt;
  final ActivityKind kind;
  final int detected, reference;
  final double? estimatedHeightCm, referenceHeightCm;
  int get countError => detected - reference;
  double? get absolutePercentageError =>
      reference > 0 ? countError.abs() / reference * 100 : null;
  double? get heightErrorCm =>
      estimatedHeightCm != null && referenceHeightCm != null
          ? estimatedHeightCm! - referenceHeightCm!
          : null;
  Map<String, dynamic> toJson() => {
        'participant': participant,
        'pattern': pattern,
        'referenceSource': referenceSource,
        'resultLabel': resultLabel,
        'capturedAt': capturedAt?.toIso8601String(),
        'kind': kind.name,
        'detected': detected,
        'reference': reference,
        'estimatedHeightCm': estimatedHeightCm,
        'referenceHeightCm': referenceHeightCm,
      };
  factory ValidationTrial.fromJson(Map<String, dynamic> j) => ValidationTrial(
        participant: j['participant'],
        pattern: j['pattern'],
        referenceSource: j['referenceSource'],
        resultLabel: j['resultLabel'] ?? '',
        capturedAt: DateTime.tryParse(j['capturedAt'] ?? ''),
        kind: ActivityKind.values.byName(j['kind']),
        detected: j['detected'],
        reference: j['reference'],
        estimatedHeightCm: (j['estimatedHeightCm'] as num?)?.toDouble(),
        referenceHeightCm: (j['referenceHeightCm'] as num?)?.toDouble(),
      );
}

/// A recorded run. Distance is estimated from steps × step length because
/// the earable has no position sensor; the user can correct it.
class RunRecord {
  RunRecord({
    required this.id,
    required this.startedAt,
    required this.automatic,
    this.endedAt,
    this.endReason,
    this.runStepLengthM = defaultRunStepLengthM,
    this.walkStepLengthM = defaultWalkStepLengthM,
    this.editedDistanceM,
    this.interrupted = false,
    List<RunBin>? bins,
  }) : bins = bins ?? [];

  /// Typical recreational running step at ~10 km/h and ~165 steps/min.
  static const defaultRunStepLengthM = 1.0;

  /// Typical walking step of an adult.
  static const defaultWalkStepLengthM = 0.7;

  final String id;

  /// Wall-clock time of the first running bin (backdated for auto starts).
  DateTime startedAt;
  DateTime? endedAt;
  final bool automatic;

  /// `manual`, `auto` (4 min without running) or `session` (session ended).
  String? endReason;

  /// Step lengths used for the distance estimate of this run.
  final double runStepLengthM, walkStepLengthM;

  /// User-corrected distance; overrides the estimate when set.
  double? editedDistanceM;
  bool interrupted;

  /// Timeline from the first to the last running bin once the run ended.
  List<RunBin> bins;

  RunStats get stats => RunStats.of(
        bins,
        runStepLengthM: runStepLengthM,
        walkStepLengthM: walkStepLengthM,
        editedDistanceM: editedDistanceM,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt?.toIso8601String(),
        'automatic': automatic,
        'endReason': endReason,
        'runStepLengthM': runStepLengthM,
        'walkStepLengthM': walkStepLengthM,
        'editedDistanceM': editedDistanceM,
        'interrupted': interrupted,
        'bins': bins.map((b) => b.toJson()).toList(),
      };

  factory RunRecord.fromJson(Map<String, dynamic> j) => RunRecord(
        id: j['id'],
        startedAt: DateTime.parse(j['startedAt']),
        endedAt: j['endedAt'] == null ? null : DateTime.parse(j['endedAt']),
        automatic: j['automatic'] ?? false,
        endReason: j['endReason'],
        runStepLengthM:
            (j['runStepLengthM'] as num?)?.toDouble() ?? defaultRunStepLengthM,
        walkStepLengthM: (j['walkStepLengthM'] as num?)?.toDouble() ??
            defaultWalkStepLengthM,
        editedDistanceM: (j['editedDistanceM'] as num?)?.toDouble(),
        interrupted: j['interrupted'] ?? false,
        bins: (j['bins'] as List? ?? [])
            .map((e) => RunBin.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// One point of the run charts, per timeline bin.
class RunPoint {
  const RunPoint({
    required this.offsetSeconds,
    required this.running,
    this.cadenceSpm,
    this.paceSecondsPerKm,
    this.heartRateBpm,
  });
  final double offsetSeconds;
  final bool running;
  final double? cadenceSpm, paceSecondsPerKm, heartRateBpm;
}

/// Averages and chart series of a run.
class RunStats {
  const RunStats({
    required this.seconds,
    required this.runningSeconds,
    required this.steps,
    required this.runningSteps,
    required this.estimatedDistanceM,
    required this.distanceM,
    required this.points,
    this.cadenceSpm,
    this.paceSecondsPerKm,
    this.heartRateBpm,
    this.maxHeartRateBpm,
  });

  factory RunStats.of(
    List<RunBin> bins, {
    required double runStepLengthM,
    required double walkStepLengthM,
    double? editedDistanceM,
  }) {
    double binDistance(RunBin b) =>
        b.runningSteps * runStepLengthM + b.walkingSteps * walkStepLengthM;
    final seconds = bins.fold<double>(0, (n, b) => n + b.seconds);
    final runningSeconds = bins.fold<double>(0, (n, b) => n + b.runningSeconds);
    final steps = bins.fold<int>(0, (n, b) => n + b.steps);
    final runningSteps = bins.fold<int>(0, (n, b) => n + b.runningSteps);
    final estimated = bins.fold<double>(0, (n, b) => n + binDistance(b));
    final distance = editedDistanceM ?? estimated;
    // A corrected distance rescales every bin, so charts stay consistent.
    final scale = estimated > 0 ? distance / estimated : 1.0;
    final hrBins = bins.where((b) => b.heartRateBpm != null).toList();
    final hrSeconds = hrBins.fold<double>(0, (n, b) => n + b.seconds);
    return RunStats(
      seconds: seconds,
      runningSeconds: runningSeconds,
      steps: steps,
      runningSteps: runningSteps,
      estimatedDistanceM: estimated,
      distanceM: distance,
      cadenceSpm:
          runningSeconds > 0 ? runningSteps / runningSeconds * 60 : null,
      paceSecondsPerKm: distance > 0 ? seconds / (distance / 1000) : null,
      heartRateBpm: hrSeconds > 0
          ? hrBins.fold<double>(
                0,
                (n, b) => n + b.heartRateBpm! * b.seconds,
              ) /
              hrSeconds
          : null,
      maxHeartRateBpm: hrBins.isEmpty
          ? null
          : hrBins.map((b) => b.maxHeartRateBpm!).reduce(math.max),
      points: [
        for (final b in bins)
          RunPoint(
            offsetSeconds: b.offsetSeconds,
            running: b.isRunning,
            cadenceSpm: b.seconds > 0 ? b.steps / b.seconds * 60 : null,
            paceSecondsPerKm: binDistance(b) > 0
                ? b.seconds / (binDistance(b) * scale / 1000)
                : null,
            heartRateBpm: b.heartRateBpm,
          ),
      ],
    );
  }

  /// Covered time from the first to the last running moment.
  final double seconds;

  /// Time classified as running; [seconds] also includes walking in between.
  final double runningSeconds;
  final int steps, runningSteps;
  final double estimatedDistanceM, distanceM;

  /// Running steps per minute of running time.
  final double? cadenceSpm;

  /// Average pace over [seconds] and [distanceM].
  final double? paceSecondsPerKm;
  final double? heartRateBpm, maxHeartRateBpm;
  final List<RunPoint> points;
}

/// Persisted session, including interrupted sessions recovered after restart.
class ActivitySession {
  ActivitySession({
    required this.id,
    required this.startedAt,
    required this.deviceName,
    this.endedAt,
    this.steps = 0,
    this.interrupted = false,
    this.calibration = const {},
    List<ExerciseSet>? sets,
    List<JumpAttempt>? jumps,
    List<ValidationTrial>? trials,
    List<RunRecord>? runs,
  })  : sets = sets ?? [],
        jumps = jumps ?? [],
        trials = trials ?? [],
        runs = runs ?? [];
  final String id, deviceName;
  final Map<String, double> calibration;
  final DateTime startedAt;
  DateTime? endedAt;
  int steps;
  bool interrupted;
  final List<ExerciseSet> sets;
  final List<JumpAttempt> jumps;
  final List<ValidationTrial> trials;
  final List<RunRecord> runs;
  int get repetitions => sets.fold(0, (n, s) => n + s.repetitions);
  double? get bestHeightCm => jumps
      .map((j) => j.heightCm)
      .whereType<double>()
      .fold<double?>(null, (best, h) => best == null || h > best ? h : best);
  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt?.toIso8601String(),
        'deviceName': deviceName,
        'steps': steps,
        'interrupted': interrupted,
        'calibration': calibration,
        'sets': sets.map((s) => s.toJson()).toList(),
        'jumps': jumps.map((s) => s.toJson()).toList(),
        'trials': trials.map((s) => s.toJson()).toList(),
        'runs': runs.map((r) => r.toJson()).toList(),
      };
  factory ActivitySession.fromJson(Map<String, dynamic> j) => ActivitySession(
        id: j['id'],
        startedAt: DateTime.parse(j['startedAt']),
        endedAt: j['endedAt'] == null ? null : DateTime.parse(j['endedAt']),
        deviceName: j['deviceName'],
        steps: j['steps'] ?? 0,
        interrupted: j['interrupted'] ?? false,
        calibration: (j['calibration'] as Map<String, dynamic>? ?? {})
            .map((key, value) => MapEntry(key, (value as num).toDouble())),
        sets: (j['sets'] as List).map((e) => ExerciseSet.fromJson(e)).toList(),
        jumps:
            (j['jumps'] as List).map((e) => JumpAttempt.fromJson(e)).toList(),
        trials: (j['trials'] as List? ?? [])
            .map((e) => ValidationTrial.fromJson(e))
            .toList(),
        runs: (j['runs'] as List? ?? [])
            .map((e) => RunRecord.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
