import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/activity_models.dart';

/// Disk-backed snapshots and streaming raw traces, kept out of widget state.
/// A serial write queue prevents older checkpoints replacing newer snapshots.
class ActivityStorage {
  Directory? _directory;
  IOSink? _trace, _ppg, _heartRate;
  Object? _traceError;
  Future<void> _writes = Future.value();
  Future<Directory> get directory async => _directory ??= await Directory(
        '${(await getApplicationSupportDirectory()).path}/activity_tracker',
      ).create(recursive: true);
  Future<Map<String, dynamic>?> load() async {
    final f = File('${(await directory).path}/sessions.json');
    if (!await f.exists()) return null;
    return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
  }

  Future<void> save(Map<String, dynamic> snapshot) {
    final encoded = jsonEncode(snapshot);
    final next = _writes.then((_) async {
      final dir = await directory;
      final temp = File('${dir.path}/sessions.tmp');
      await temp.writeAsString(encoded, flush: true);
      await temp.rename('${dir.path}/sessions.json');
    });
    // Keep subsequent saves usable after a single I/O failure.
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> startTrace(String id) async {
    await closeTrace();
    _trace = File('${(await directory).path}/$id.csv')
        .openWrite(mode: FileMode.append);
    _traceError = null;
    _trace!.done.catchError((Object e) {
      _traceError = e;
    });
    _trace!.writeln(
      'sensor_seconds,ax_m_s2,ay_m_s2,az_m_s2,gx_rad_s,gy_rad_s,gz_rad_s,mode,paused,calibrated,step_delta,rep_delta,jump_height_cm',
    );
    final dir = (await directory).path;
    IOSink open(String name, String header) {
      final file = File('$dir/${id}_$name.csv');
      final exists = file.existsSync();
      final sink = file.openWrite(mode: FileMode.append);
      sink.done.catchError((Object e) {
        _traceError = e;
      });
      if (!exists) sink.writeln(header);
      return sink;
    }

    _ppg = open('ppg', 'sensor_seconds,red,ir,green,ambient');
    _heartRate = open('heart_rate', 'sensor_seconds,bpm,quality');
  }

  /// Raw optical (PPG) sample, written next to the IMU trace.
  void appendPpg(
    double seconds,
    double red,
    double ir,
    double green,
    double ambient,
  ) {
    _ppg?.writeln('$seconds,$red,$ir,$green,$ambient');
  }

  /// Heart-rate estimate of the PPG filter, including rejected ones.
  void appendHeartRate(double seconds, double? bpm, String quality) {
    _heartRate?.writeln('$seconds,${bpm ?? ''},$quality');
  }

  void append(
    MotionSample s,
    ActivityKind kind,
    bool paused,
    bool calibrated,
    int steps,
    int reps,
    double? height,
  ) {
    _trace?.writeln(
      '${s.seconds},${s.acceleration.x},${s.acceleration.y},${s.acceleration.z},${s.gyroscope?.x ?? ''},${s.gyroscope?.y ?? ''},${s.gyroscope?.z ?? ''},${kind.name},$paused,$calibrated,$steps,$reps,${height ?? ''}',
    );
  }

  Future<void> flushTrace() async {
    if (_traceError != null) {
      throw FileSystemException('Raw trace write failed: $_traceError');
    }
    await _trace?.flush();
    await _ppg?.flush();
    await _heartRate?.flush();
  }

  Future<void> closeTrace() async {
    final sinks = [_trace, _ppg, _heartRate];
    _trace = _ppg = _heartRate = null;
    for (final sink in sinks) {
      await sink?.flush();
      await sink?.close();
    }
  }

  /// Explicit export includes session metadata, reference trials and raw IMU.
  Future<List<String>> export(ActivitySession session) async {
    await flushTrace();
    final root = (await directory).path;
    final json = File('$root/${session.id}.json');
    await json.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': 1,
        'algorithmVersion': 'heuristic-1',
        'heightModel':
            'g * flight_seconds^2 / 8; equal take-off and landing posture assumed',
        'runModel':
            'running step = flight phase (|a| < 3 m/s²) since the previous step; '
                'distance = running steps × runStepLengthM + walking steps × '
                'walkStepLengthM unless editedDistanceM is set',
        'session': session.toJson(),
      }),
    );
    final trials = File('$root/${session.id}_trials.csv');
    String cell(Object? value) =>
        '"${(value ?? '').toString().replaceAll('"', '""')}"';
    await trials.writeAsString(
      [
        'participant,movement_pattern,reference_source,result,captured_at,activity,detected,reference,count_error,absolute_percentage_error,estimated_height_cm,reference_height_cm,height_error_cm',
        ...session.trials.map(
          (t) => [
            t.participant,
            t.pattern,
            t.referenceSource,
            t.resultLabel,
            t.capturedAt?.toIso8601String(),
            t.kind.name,
            t.detected,
            t.reference,
            t.countError,
            t.absolutePercentageError,
            t.estimatedHeightCm,
            t.referenceHeightCm,
            t.heightErrorCm,
          ].map(cell).join(','),
        ),
      ].join('\n'),
    );
    final runs = File('$root/${session.id}_runs.csv');
    await runs.writeAsString(runTimelineCsv(session));
    final raw = File('$root/${session.id}.csv');
    final ppg = File('$root/${session.id}_ppg.csv');
    final heartRate = File('$root/${session.id}_heart_rate.csv');
    // Optical files hold only a header when the wearable has no PPG sensor.
    Future<bool> hasRows(File f) async =>
        await f.exists() && (await f.length()) > 64;
    return [
      json.path,
      if (await raw.exists()) raw.path,
      if (session.runs.isNotEmpty) runs.path,
      if (await hasRows(heartRate)) heartRate.path,
      if (await hasRows(ppg)) ppg.path,
      trials.path,
    ];
  }

  /// One row per 5 s timeline bin of every run, with derived values.
  static String runTimelineCsv(ActivitySession session) {
    final rows = [
      'run_id,run_started_at,automatic,end_reason,offset_s,duration_s,steps,running_steps,running_s,cadence_spm,distance_m,pace_s_per_km,heart_rate_bpm,max_heart_rate_bpm',
    ];
    String n(double? v) => v == null ? '' : v.toStringAsFixed(2);
    for (final run in session.runs) {
      final stats = run.stats;
      final scale = stats.estimatedDistanceM > 0
          ? stats.distanceM / stats.estimatedDistanceM
          : 1.0;
      for (var i = 0; i < run.bins.length; i++) {
        final b = run.bins[i];
        final point = stats.points[i];
        final distance = (b.runningSteps * run.runStepLengthM +
                b.walkingSteps * run.walkStepLengthM) *
            scale;
        rows.add(
          [
            run.id,
            run.startedAt.toIso8601String(),
            run.automatic,
            run.endReason ?? '',
            n(b.offsetSeconds),
            n(b.seconds),
            b.steps,
            b.runningSteps,
            n(b.runningSeconds),
            n(point.cadenceSpm),
            n(distance),
            n(point.paceSecondsPerKm),
            n(b.heartRateBpm),
            n(b.maxHeartRateBpm),
          ].join(','),
        );
      }
    }
    return rows.join('\n');
  }
}
