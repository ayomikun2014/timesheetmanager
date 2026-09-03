import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/worker/screens/worker_dashboard_screen.dart';

/// [HeroStatsLayout] is what decides whether the worker dashboard's two hero
/// stat blocks sit side by side (desktop) or stacked (everything below the
/// desktop breakpoint). Tested directly with an explicit `isDesktop` flag —
/// the surrounding hero card needs live [AuthProvider]/[JobSubmissionProvider]
/// data this widget doesn't, so isolating it is the only practical way to
/// verify the branch without standing up the app's full provider tree.
Future<void> _pump(WidgetTester tester, {required bool isDesktop}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: HeroStatsLayout(
          isDesktop: isDesktop,
          weeklyBlock: const Text('weekly-block', key: Key('weekly')),
          overallBlock: const Text('overall-block', key: Key('overall')),
        ),
      ),
    ),
  );
}

void main() {
  group('HeroStatsLayout', () {
    testWidgets('desktop: the two blocks sit side by side', (tester) async {
      await _pump(tester, isDesktop: true);

      final weeklyTop = tester.getTopLeft(find.byKey(const Key('weekly')));
      final overallTop = tester.getTopLeft(find.byKey(const Key('overall')));

      expect(
        weeklyTop.dy,
        overallTop.dy,
        reason: 'side by side means the same top edge',
      );
      expect(
        weeklyTop.dx,
        lessThan(overallTop.dx),
        reason: 'weekly comes first, to the left of overall',
      );
    });

    testWidgets('below desktop: the two blocks are stacked', (tester) async {
      await _pump(tester, isDesktop: false);

      final weeklyTop = tester.getTopLeft(find.byKey(const Key('weekly')));
      final overallTop = tester.getTopLeft(find.byKey(const Key('overall')));

      expect(
        weeklyTop.dx,
        overallTop.dx,
        reason: 'stacked means the same left edge',
      );
      expect(
        weeklyTop.dy,
        lessThan(overallTop.dy),
        reason: 'weekly comes first, above overall',
      );
    });

    testWidgets('no overflow at a narrow width with the stacked layout', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await _pump(tester, isDesktop: false);

      expect(tester.takeException(), isNull);
    });

    testWidgets('no overflow at a wide width with the side-by-side layout', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await _pump(tester, isDesktop: true);

      expect(tester.takeException(), isNull);
    });
  });
}
