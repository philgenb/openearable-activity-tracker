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
      expect(find.text('•  Waiting for running steps'), findsOneWidget);

      for (var i = 0; i < 40; i++) {
        source.run(1);
        source.heartRateAt(152);
      }
      await tester.pumpAndSettle();
      expect(find.text('•  Running'), findsOneWidget);
      expect(find.text('152'), findsOneWidget);
      expect(find.text('Cadence'), findsOneWidget);

      await tester.tap(find.text('Stop run'));
      await tester.pumpAndSettle();
      expect(find.text('Run summary'), findsOneWidget);
      expect(find.text('•  Started manually'), findsOneWidget);
      expect(find.textContaining('tap to correct'), findsOneWidget);

      await tester.tap(find.text('Distance'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '5,5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('5.50 km'), findsOneWidget);
      expect(find.textContaining('Corrected by you'), findsOneWidget);
      expect(c.current!.runs.single.editedDistanceM, 5500);

      await tester.scrollUntilVisible(find.text('Heart rate').last, 300);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
      await tester.pump();
    });
  }
}
