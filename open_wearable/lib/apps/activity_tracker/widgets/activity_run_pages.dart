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

/// Overview card: get ready for a run, or continue the active one. Opening it
/// does not start a run.
class ActivityRunCard extends StatelessWidget {
  const ActivityRunCard({super.key, required this.controller});
  final ActivityTrackerController controller;
  @override
  Widget build(BuildContext context) {
    final c = controller;
    final stats = c.liveRunStats;
    final active = c.activeRun != null;
    return ActivityCard(
      onTap: active || c.mode == ActivityKind.steps
          ? () => openActivityRun(context)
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
                      : 'Get ready, then press start',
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

/// Run screen: ready until the start button is pressed, then live time,
/// distance, pace, cadence and steps.
class ActivityRunPage extends StatelessWidget {
  const ActivityRunPage({super.key});
  @override
  Widget build(BuildContext context) => Consumer<ActivityTrackerController>(
        builder: (context, c, _) {
          final run = c.activeRun;
          if (!c.isTracking) {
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
          final started = run != null;
          // Before the start all values are empty.
          final stats = c.liveRunStats ??
              RunStats.of(
                const [],
                runStepLengthM: RunRecord.defaultRunStepLengthM,
                walkStepLengthM: RunRecord.defaultWalkStepLengthM,
              );
          return ActivityLayout(
            title: 'Running',
            actions: started
                ? [
                    OutlinedButton(
                      onPressed: c.pause,
                      child: const Text('Pause'),
                    ),
                    ActivityHoldButton(
                      key: const ValueKey('end-run'),
                      label: 'Hold to end run',
                      onHeld: () {
                        final saved = c.stopRun();
                        // An empty recording is discarded, not saved.
                        if (saved != null) {
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RunSummaryPage(
                                session: c.current!,
                                run: saved,
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ]
                : [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Back'),
                    ),
                    ElevatedButton(
                      onPressed: c.canStartRun ? c.startRun : null,
                      child: const Text('Start run'),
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
                      // Running or walking does not change the recording;
                      // only a missing calibration stops step counting.
                      ActivityBadge(
                        !c.engine.calibrated
                            ? 'Stand still to calibrate'
                            : started
                                ? 'Recording'
                                : 'Ready',
                        warning: !c.engine.calibrated,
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
                      ActivityCaption(
                        started ? 'since start' : 'press start to begin',
                      ),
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
                      detail: 'Average so far',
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
                      detail: 'Average steps/min',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ActivityMetric(
                      'Steps',
                      '${stats.steps}',
                      detail: 'This run',
                    ),
                  ),
                ],
              ),
              if (c.runMissingSeconds > 0)
                ActivityCaption(runMissingText(c.runMissingSeconds)),
              ActivityCaption(
                started
                    ? '${c.current!.steps} steps this session. Everything is '
                        'recorded until you end the run. Then walking and '
                        'standing before your first and after your last '
                        'running stretch are removed; walking in between '
                        'counts towards the run.'
                    : 'Nothing is recorded as a run yet. Your steps already '
                        'count towards the session.',
              ),
            ],
          );
        },
      );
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
              if (run.interrupted)
                const Row(
                  children: [ActivityBadge('Run recovered', warning: true)],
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
                          const SizedBox(height: 2),
                          ActivityCaption(
                            '${runDistance(stats.runningDistanceM)} running · '
                            '${runDistance(stats.walkingDistanceM)} walking',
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
                      'Total pace',
                      runPace(stats.paceSecondsPerKm),
                      detail: 'Running and walking',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ActivityMetric(
                      'Running pace',
                      runPace(stats.runningPaceSecondsPerKm),
                      detail: 'Running parts only',
                    ),
                  ),
                ],
              ),
              RunBreakdownCard(stats: stats),
              if (stats.missingSeconds > 0)
                ActivityCaption(runMissingText(stats.missingSeconds)),
              if (run.trimmedStartSeconds > 0 || run.trimmedEndSeconds > 0)
                ActivityCaption(
                  'Not counted: ${runDuration(run.trimmedStartSeconds)} before '
                  'your first and ${runDuration(run.trimmedEndSeconds)} after '
                  'your last running stretch.',
                ),
              if (stats.splits.isNotEmpty) RunSplitsCard(stats: stats),
              RunInsightsCard(stats: stats),
              RunComparisonCard(
                comparison: RunComparison.of(
                  run,
                  [for (final s in c.sessions) ...s.runs],
                ),
                stats: stats,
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
              const ActivityCaption(
                'Distance and pace come from steps × step length, because the '
                'earable cannot measure position. Correcting the distance also '
                'adjusts your step length for future runs. Walking time also '
                'contains standing between running stretches.',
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
      // Runs from before automatic stopping was removed.
      'auto' => 'Ended automatically$end',
      'session' => 'Ended with the session$end',
      _ => run.interrupted
          ? 'Recovered after interruption$end'
          : 'Stopped manually$end',
    };
  }
}

/// Side-by-side running and walking figures of a finished run.
class RunBreakdownCard extends StatelessWidget {
  const RunBreakdownCard({super.key, required this.stats});
  final RunStats stats;

  @override
  Widget build(BuildContext context) {
    String percent(double share) => '${(share * 100).round()} %';
    String cadence(double? spm) => spm == null ? '—' : '${spm.round()} /min';
    TableRow row(String label, String running, String walking) => TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: ActivityCaption(label),
            ),
            for (final value in [running, walking])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        );
    const header = TextStyle(fontWeight: FontWeight.w700);
    return ActivityCard(
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.1),
          1: FlexColumnWidth(),
          2: FlexColumnWidth(),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          const TableRow(
            children: [
              SizedBox.shrink(),
              Text('Running', textAlign: TextAlign.right, style: header),
              Text('Walking', textAlign: TextAlign.right, style: header),
            ],
          ),
          row(
            'Share of time',
            percent(stats.runningShare),
            percent(1 - stats.runningShare),
          ),
          row(
            'Time',
            runDuration(stats.runningSeconds),
            runDuration(stats.walkingSeconds),
          ),
          row(
            'Steps',
            '${stats.runningSteps}',
            '${stats.walkingSteps}',
          ),
          row(
            'Share of steps',
            percent(stats.runningStepShare),
            percent(1 - stats.runningStepShare),
          ),
          row(
            'Distance',
            runDistance(stats.runningDistanceM),
            runDistance(stats.walkingDistanceM),
          ),
          row(
            'Cadence',
            cadence(stats.runningCadenceSpm),
            cadence(stats.walkingCadenceSpm),
          ),
          row(
            'Pace',
            runPace(stats.runningPaceSecondsPerKm),
            runPace(stats.walkingPaceSecondsPerKm),
          ),
          row(
            'Step length',
            runStepLength(stats.runningStepLengthM),
            runStepLength(stats.walkingStepLengthM),
          ),
        ],
      ),
    );
  }
}

/// A titled card with label/value rows.
class _RunFactsCard extends StatelessWidget {
  const _RunFactsCard({
    required this.title,
    required this.rows,
    this.note,
  });
  final String title;
  final List<(String, String)> rows;
  final String? note;

  @override
  Widget build(BuildContext context) => ActivityCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: ActivityCaption(label)),
                    const SizedBox(width: 8),
                    // Long values (e.g. pace changes) wrap instead of
                    // overflowing on narrow phones.
                    Flexible(
                      child: Text(
                        value,
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            if (note != null) ...[
              const SizedBox(height: 6),
              ActivityCaption(note!),
            ],
          ],
        ),
      );
}

/// Time per kilometre.
class RunSplitsCard extends StatelessWidget {
  const RunSplitsCard({super.key, required this.stats});
  final RunStats stats;

  @override
  Widget build(BuildContext context) {
    final splits = stats.splits;
    final full = splits.where((s) => s.distanceM >= 1000).toList();
    final fastest = full.isEmpty
        ? null
        : full.map((s) => s.paceSecondsPerKm).reduce(math.min);
    return _RunFactsCard(
      title: 'Splits',
      rows: [
        for (var i = 0; i < splits.length; i++)
          (
            splits[i].distanceM >= 1000
                ? 'Km ${i + 1}'
                : 'Last ${runDistance(splits[i].distanceM)}',
            '${runPace(splits[i].paceSecondsPerKm)}'
                '${splits[i].distanceM >= 1000 && splits[i].paceSecondsPerKm == fastest && full.length > 1 ? ' · fastest' : ''}',
          ),
      ],
      note: 'Walking in between is included. Distance is estimated from '
          'steps, so splits are only as exact as the distance.',
    );
  }
}

/// Breaks, first vs. second half, cadence steadiness and running form.
class RunInsightsCard extends StatelessWidget {
  const RunInsightsCard({super.key, required this.stats});
  final RunStats stats;

  @override
  Widget build(BuildContext context) {
    final first = stats.firstHalf, second = stats.secondHalf;
    String change(double? a, double? b) {
      if (a == null || b == null || a == 0) return '';
      final percent = (b - a) / a * 100;
      if (percent.abs() < 0.5) return ' (same)';
      return ' (${percent > 0 ? '+' : ''}${percent.toStringAsFixed(0)} %)';
    }

    String ms(double? seconds) =>
        seconds == null ? '—' : '${(seconds * 1000).round()} ms';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RunFactsCard(
          title: 'Breaks',
          rows: [
            ('Walking breaks', '${stats.walkBreaks}'),
            if (stats.walkBreaks > 0) ...[
              ('Total break time', runDuration(stats.walkBreakSeconds)),
              ('Longest break', runDuration(stats.longestWalkBreakSeconds)),
            ],
            (
              'Longest running stretch',
              runDuration(stats.longestRunningStretchSeconds),
            ),
          ],
          note: 'Measured in 5 s steps.',
        ),
        const SizedBox(height: 12),
        _RunFactsCard(
          title: 'First vs. second half',
          rows: [
            if (first != null && second != null) ...[
              (
                'Running pace',
                '${runPaceValue(first.paceSecondsPerKm)} → '
                    '${runPace(second.paceSecondsPerKm)}',
              ),
              (
                'Running cadence',
                '${first.cadenceSpm.round()} → ${second.cadenceSpm.round()}'
                    '${change(first.cadenceSpm, second.cadenceSpm)}',
              ),
            ] else
              ('Halves', 'Not enough running'),
            (
              'Cadence steadiness',
              stats.cadenceVariation == null
                  ? '—'
                  : '± ${(stats.cadenceVariation! * 100).toStringAsFixed(1)} %',
            ),
          ],
          note: 'A dropping cadence late in a run can be a sign of fatigue. '
              'Steadiness is the variation between 5 s stretches of running.',
        ),
        const SizedBox(height: 12),
        _RunFactsCard(
          title: 'Running form',
          rows: [
            ('Ground contact time', ms(stats.contactSeconds)),
            ('Flight time', ms(stats.flightSeconds)),
          ],
          note: 'Estimated from head motion per running step. Tuned on one '
              'run against a Garmin running sensor; treat as a rough value.',
        ),
      ],
    );
  }
}

/// This run against the average of earlier runs.
class RunComparisonCard extends StatelessWidget {
  const RunComparisonCard({
    super.key,
    required this.comparison,
    required this.stats,
  });
  final RunComparison comparison;
  final RunStats stats;

  @override
  Widget build(BuildContext context) {
    final c = comparison;
    if (c.previousRuns == 0) {
      return const _RunFactsCard(
        title: 'Compared with earlier runs',
        rows: [],
        note: 'This is your first run with running. Later runs will be '
            'compared with it.',
      );
    }
    String cadence(double? spm) => spm == null ? '—' : '${spm.round()}';
    return _RunFactsCard(
      title: 'Compared with earlier runs',
      rows: [
        if (c.longestDistance)
          ('Longest run so far', runDistance(stats.distanceM)),
        if (c.fastestRunningPace)
          (
            'Fastest running pace so far',
            runPace(stats.runningPaceSecondsPerKm),
          ),
        (
          'Distance',
          '${runDistance(stats.distanceM)} · Ø '
              '${((c.averageDistanceM ?? 0) / 1000).toStringAsFixed(2)}',
        ),
        (
          'Running pace',
          '${runPaceValue(stats.runningPaceSecondsPerKm)} · '
              'Ø ${runPace(c.averageRunningPaceSecondsPerKm)}',
        ),
        (
          'Running cadence',
          '${cadence(stats.runningCadenceSpm)} · '
              'Ø ${cadence(c.averageRunningCadenceSpm)} /min',
        ),
      ],
      note: 'Ø = average of your ${c.previousRuns} earlier '
          '${c.previousRuns == 1 ? 'run' : 'runs'} stored on this phone.',
    );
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
                  '${runPace(session.runs[i].stats.paceSecondsPerKm)}',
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

/// How long a run had no data, shown only if there was such a time.
String runMissingText(double seconds) =>
    'Data missing due to connection issues: ${runDuration(seconds)}. '
    'Not counted in the run.';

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

String runStepLength(double? meters) =>
    meters == null ? '—' : '${meters.toStringAsFixed(2)} m';

/// Pace without the unit, for "a → b /km" style values.
String runPaceValue(double? secondsPerKm) =>
    runPace(secondsPerKm).replaceAll(' /km', '');

String runPace(double? secondsPerKm) {
  if (secondsPerKm == null || !secondsPerKm.isFinite) return '—';
  final s = secondsPerKm.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')} /km';
}
