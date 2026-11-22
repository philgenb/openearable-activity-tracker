import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:open_wearable/apps/activity_tracker/view_models/activity_tracker_controller.dart';
import 'package:open_wearable/apps/activity_tracker/widgets/activity_tracker_page.dart';
import 'package:open_wearable/theme/app_theme.dart';
import 'activity_test_support.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('run flow: start, live stats, summary, distance edit at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final source = ReplayActivitySource();
      final c = ActivityTrackerController(
        source: source,
        storage: MemoryActivityStorage(),
        observeLifecycle: false,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: c,
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: ActivityTrackerPage(wearable: TestActivityWearable()),
          ),
        ),
      );
      await tester.pump();
      source.still();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start tracking'));
      await tester.pumpAndSettle();

      final runCard = find.text('Running');
      await tester.scrollUntilVisible(runCard, 200);
      await tester.tap(runCard);
      await tester.pumpAndSettle();
      // Recording starts at once; running or walking is not shown live.
      expect(find.text('•  Recording'), findsOneWidget);
      expect(find.textContaining('Waiting'), findsNothing);

      source.walk(30); // 15 s walking, trimmed at the end
      for (var i = 0; i < 40; i++) {
        source.run(1);
      }
      await tester.pumpAndSettle();
      expect(find.text('•  Recording'), findsOneWidget);
      expect(find.text('•  Running'), findsNothing);
      expect(find.text('Heart rate'), findsNothing);
      expect(find.text('Cadence'), findsOneWidget);

      await tester.tap(find.text('Stop run'));
      await tester.pumpAndSettle();
      expect(find.text('Run summary'), findsOneWidget);
      expect(find.text('•  Run recovered'), findsNothing);
      expect(find.textContaining('tap to correct'), findsOneWidget);
      expect(find.text('Total pace'), findsOneWidget);
      expect(find.text('Running pace'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('Not counted:'), 200);
      expect(find.text('Share of time'), findsOneWidget);
      final correct = find.textContaining('tap to correct');
      await tester.scrollUntilVisible(correct, -200);
      await Scrollable.ensureVisible(tester.element(correct), alignment: 0.5);
      await tester.pumpAndSettle();

      await tester.tap(correct);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '5,5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('5.50 km'), findsWidgets);
      expect(find.textContaining('Corrected by you'), findsOneWidget);
      expect(c.current!.runs.single.editedDistanceM, 5500);

      await tester.scrollUntilVisible(find.text('Cadence').last, 300);
      expect(find.text('Heart rate'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
      await tester.pump();
    });
  }
}
