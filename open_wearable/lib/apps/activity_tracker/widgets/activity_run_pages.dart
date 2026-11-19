import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:open_wearable/widgets/common/app_section_card.dart';
import '../models/activity_models.dart';
import '../view_models/activity_tracker_controller.dart';
import 'activity_session_pages.dart';
import 'activity_tracker_page.dart';
import 'activity_widgets.dart';

/// Overview card: start a run, or continue the active one.
class ActivityRunCard extends StatelessWidget {
  const ActivityRunCard({super.key, required this.controller});
  final ActivityTrackerController controller;
  @override
  Widget build(BuildContext context) {
    final c = controller;
    final stats = c.liveRunStats;
    final active = c.activeRun != null;
    return ActivityCard(
      onTap: active
          ? () => openActivityRun(context)
          : c.canStartRun
              ? () {
                  c.startRun();
                  openActivityRun(context);
                }
              : null,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color:
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.directions_run,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active ? 'Run in progress' : 'Running',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                ActivityCaption(
                  active
                      ? '${runDuration(stats?.seconds ?? 0)} · ${runDistance(stats?.distanceM ?? 0)}'
                      : 'Start a run, or run for 2 minutes to start one automatically',
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

void openActivityRun(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ActivityRunPage()),
    );

/// Live run: time, distance, pace, cadence and heart rate.
class ActivityRunPage extends StatelessWidget {
  const ActivityRunPage({super.key});
  @override
  Widget build(BuildContext context) => Consumer<ActivityTrackerController>(
        builder: (context, c, _) {
          final run = c.activeRun;
          if (!c.isTracking || run == null) {
            final saved = c.current?.runs.lastOrNull;
            return ActivityLayout(
              title: 'Running',
              actions: [
                if (saved != null && c.current != null)
                  OutlinedButton(
                    onPressed: () => Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            RunSummaryPage(session: c.current!, run: saved),
                      ),
                    ),
                    child: const Text('View run'),
                  ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Back to tracking'),
                ),
              ],
              children: [
                ActivityNotice(
                  'Run ended',
                  c.runNotice ?? 'Your run is saved in this session.',
                ),
              ],
            );
          }
          if (!c.connected || c.paused) {
            return ActivityInterruptionView(controller: c);
          }
          final stats = c.liveRunStats!;
          final tracker = c.runTracker;
          final waiting = stats.points.isEmpty;
          return ActivityLayout(
            title: 'Running',
            actions: [
              OutlinedButton(onPressed: c.pause, child: const Text('Pause')),
              ElevatedButton(
                onPressed: () {
                  final before = c.current!.runs.length;
                  c.stopRun();
                  final saved = c.current?.runs.lastOrNull;
                  // A run without any running is discarded, not saved.
                  if (saved != null && c.current!.runs.length > before) {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            RunSummaryPage(session: c.current!, run: saved),
                      ),
                    );
                  }
                },
                child: const Text('Stop run'),
              ),
            ],
            children: [
              if (c.runNotice != null) ActivityNotice('Running', c.runNotice!),
              ActivityCard(
                padding: 18,
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    children: [
                      ActivityBadge(
                        !c.engine.calibrated
                            ? 'Stand still to calibrate'
                            : tracker.running
                                ? 'Running'
                                : waiting
                                    ? 'Waiting for running steps'
                                    : 'Not running · ends in ${runDuration(math.max(0, tracker.autoStopSeconds - tracker.secondsSinceRunning))}',
                        warning: !tracker.running && !waiting,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        runDuration(stats.seconds),
                        style: const TextStyle(
                          fontSize: 64,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const ActivityCaption('run time'),
                    ],
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ActivityMetric(
                      'Distance',
                      runDistance(stats.distanceM),
                      detail: 'Estimated from steps',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ActivityMetric(
                      'Pace',
                      runPace(stats.paceSecondsPerKm),
                      detail: 'Average',
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ActivityMetric(
                      'Cadence',
                      stats.cadenceSpm == null
                          ? '—'
                          : '${stats.cadenceSpm!.round()}',
                      detail: 'Steps per minute',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: _HeartRateMetric(c.heartRate)),
                ],
              ),
              ActivityCaption(
                '${c.current!.steps} steps this session. Walking in between '
                'counts towards the run; walking before the first and after '
                'the last running steps is left out. A run ends after '
                '${(tracker.autoStopSeconds / 60).round()} minutes without running.',
              ),
            ],
          );
        },
      );
}

class _HeartRateMetric extends StatelessWidget {
  const _HeartRateMetric(this.sample);
  final HeartRateSample? sample;
  @override
  Widget build(BuildContext context) {
    final s = sample;
    return ActivityMetric(
      'Heart rate',
      s != null && s.usable ? '${s.bpm!.round()}' : '—',
      detail: s == null
          ? 'No PPG signal'
          : s.usable
              ? 'bpm · ${s.quality} signal'
              : 'Signal ${s.quality}',
    );
  }
}

/// Averages, charts, distance correction and export of one run.
class RunSummaryPage extends StatelessWidget {
  const RunSummaryPage({super.key, required this.session, required this.run});
  final ActivitySession session;
  final RunRecord run;
  @override
  Widget build(BuildContext context) => Consumer<ActivityTrackerController>(
        builder: (context, c, _) {
          final stats = run.stats;
          final edited = run.editedDistanceM != null;
          return ActivityLayout(
            title: 'Run summary',
            actions: [
              OutlinedButton(
                onPressed: () => exportActivitySession(context, session),
                child: const Text('Export'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
            children: [
              Row(
                children: [
                  ActivityBadge(
                    run.interrupted
                        ? 'Run recovered'
                        : run.automatic
                            ? 'Started automatically'
                            : 'Started manually',
                    warning: run.interrupted,
                  ),
                ],
              ),
              Text(
                '${activityDate(run.startedAt)}, ${activityTime(run.startedAt)} · ${runDuration(stats.seconds)}',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              ),
              ActivityCaption(_endText(run)),
              ActivityCard(
                onTap: () => _editDistance(context, c),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const ActivityCaption('Distance'),
                          const SizedBox(height: 6),
                          Text(
                            runDistance(stats.distanceM),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ActivityCaption(
                            edited
                                ? 'Corrected by you · estimate ${runDistance(stats.estimatedDistanceM)}'
                                : 'Estimated from steps · tap to correct',
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.edit_outlined),
                  ],
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ActivityMetric(
                      'Average pace',
                      runPace(stats.paceSecondsPerKm),
                      detail: 'Over the whole run',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ActivityMetric(
                      'Running time',
                      runDuration(stats.runningSeconds),
                      detail: 'Without walking breaks',
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ActivityMetric(
                      'Cadence',
                      stats.cadenceSpm == null
                          ? '—'
                          : '${stats.cadenceSpm!.round()}',
                      detail: 'Average steps/min running',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ActivityMetric(
                      'Heart rate',
                      stats.heartRateBpm == null
                          ? '—'
                          : '${stats.heartRateBpm!.round()}',
                      detail: stats.maxHeartRateBpm == null
                          ? 'No usable PPG signal'
                          : 'Average bpm · max ${stats.maxHeartRateBpm!.round()}',
                    ),
                  ),
                ],
              ),
              ActivityMetric(
                'Steps',
                '${stats.steps}',
                detail:
                    '${stats.runningSteps} running · ${stats.steps - stats.runningSteps} walking',
              ),
              _RunChart(
                title: 'Pace',
                unit: 'min/km · lower is faster',
                points: stats.points,
                value: (p) {
                  final pace = p.paceSecondsPerKm;
                  // Standing or slow walking would flatten the chart.
                  return pace == null || pace > 20 * 60 ? null : pace / 60;
                },
                label: (v) => runPace(v * 60).replaceAll(' /km', ''),
              ),
              _RunChart(
                title: 'Cadence',
                unit: 'steps/min',
                points: stats.points,
                value: (p) => p.cadenceSpm,
                label: (v) => v.round().toString(),
              ),
              _RunChart(
                title: 'Heart rate',
                unit: 'bpm · only windows with a usable PPG signal',
                points: stats.points,
                value: (p) => p.heartRateBpm,
                label: (v) => v.round().toString(),
              ),
              const ActivityCaption(
                'Distance and pace come from steps × step length, because the '
                'earable cannot measure position. Correcting the distance also '
                'adjusts your step length for future runs. Heart rate is '
                'rejected while the PPG signal is disturbed by motion, which '
                'is common while running.',
              ),
            ],
          );
        },
      );

  Future<void> _editDistance(
    BuildContext context,
    ActivityTrackerController c,
  ) async {
    final result = await showDialog<(bool, double?)>(
      context: context,
      builder: (_) => _DistanceDialog(run: run),
    );
    if (result != null && result.$1) c.editRunDistance(run, result.$2);
  }

  static String _endText(RunRecord run) {
    final end =
        run.endedAt == null ? '' : ' · ended ${activityTime(run.endedAt!)}';
    return switch (run.endReason) {
      'auto' => 'Ended automatically after 4 minutes without running$end',
      'session' => 'Ended with the session$end',
      _ => run.interrupted
          ? 'Recovered after interruption$end'
          : 'Stopped manually$end',
    };
  }
}

/// Pops `(true, meters)` to save, `(true, null)` to use the estimate again.
/// Owns its text controller so it outlives the closing animation.
class _DistanceDialog extends StatefulWidget {
  const _DistanceDialog({required this.run});
  final RunRecord run;
  @override
  State<_DistanceDialog> createState() => _DistanceDialogState();
}

class _DistanceDialogState extends State<_DistanceDialog> {
  late final _field = TextEditingController(
    text: (widget.run.stats.distanceM / 1000).toStringAsFixed(2),
  );
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    final km = double.tryParse(_field.text.trim().replaceAll(',', '.'));
    if (km == null || km <= 0 || km > 500) {
      setState(() => _error = 'Enter a distance between 0 and 500 km');
      return;
    }
    Navigator.pop(context, (true, km * 1000));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Correct distance'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _field,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: 'Distance in km',
                suffixText: 'km',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            ActivityCaption(
              'Estimate from steps: ${runDistance(widget.run.stats.estimatedDistanceM)}',
            ),
          ],
        ),
        actions: [
          if (widget.run.editedDistanceM != null)
            TextButton(
              onPressed: () => Navigator.pop(context, (true, null)),
              child: const Text('Use estimate'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}

class _RunChart extends StatelessWidget {
  const _RunChart({
    required this.title,
    required this.unit,
    required this.points,
    required this.value,
    required this.label,
  });
  final String title, unit;
  final List<RunPoint> points;
  final double? Function(RunPoint) value;
  final String Function(double) label;
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final spots = [
      for (final p in points)
        value(p) == null
            ? FlSpot.nullSpot
            : FlSpot(p.offsetSeconds / 60, value(p)!),
    ];
    final values = spots.where((s) => !s.isNull()).map((s) => s.y).toList();
    // About four time ticks, on whole minutes.
    final minutes = points.isEmpty ? 0.0 : points.last.offsetSeconds / 60;
    final timeTick = math.max(1, (minutes / 4).ceil()).toDouble();
    return AppSectionCard(
      title: title,
      subtitle: '$unit · x axis in minutes',
      child: values.isEmpty
          ? const ActivityCaption('No data for this run.')
          : SizedBox(
              height: 160,
              child: LineChart(
                LineChartData(
                  minY: (values.reduce(math.min) * 0.9).floorToDouble(),
                  maxY: (values.reduce(math.max) * 1.1).ceilToDouble(),
                  lineTouchData: const LineTouchData(enabled: false),
                  gridData: const FlGridData(drawVerticalLine: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 40,
                        minIncluded: false,
                        maxIncluded: false,
                        getTitlesWidget: (v, meta) => SideTitleWidget(
                          meta: meta,
                          child: ActivityCaption(label(v)),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: timeTick,
                        maxIncluded: false,
                        getTitlesWidget: (v, meta) => SideTitleWidget(
                          meta: meta,
                          child: ActivityCaption('${v.round()}'),
                        ),
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      color: color,
                      barWidth: 2,
                      dotData: const FlDotData(show: false),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Runs of a session, for the session summary.
class ActivityRunList extends StatelessWidget {
  const ActivityRunList({super.key, required this.session});
  final ActivitySession session;
  @override
  Widget build(BuildContext context) => AppSectionCard(
        title: 'Runs',
        child: Column(
          children: [
            for (var i = 0; i < session.runs.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RunSummaryPage(
                      session: session,
                      run: session.runs[i],
                    ),
                  ),
                ),
                title: Text(
                  'Run ${i + 1} · ${activityTime(session.runs[i].startedAt)}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: ActivityCaption(
                  '${runDuration(session.runs[i].stats.seconds)} · '
                  '${runPace(session.runs[i].stats.paceSecondsPerKm)}'
                  '${session.runs[i].automatic ? ' · auto' : ''}',
                ),
                trailing: Text(
                  runDistance(session.runs[i].stats.distanceM),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      );
}

/// `h:mm:ss` from one hour on, otherwise `mm:ss`.
String runDuration(double seconds) {
  final s = seconds.round();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final rest = (s % 60).toString().padLeft(2, '0');
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:$rest'
      : '${m.toString().padLeft(2, '0')}:$rest';
}

String runDistance(double meters) => '${(meters / 1000).toStringAsFixed(2)} km';

String runPace(double? secondsPerKm) {
  if (secondsPerKm == null || !secondsPerKm.isFinite) return '—';
  final s = secondsPerKm.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')} /km';
}
