import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/screens/payroll_distribution_screen.dart';

/// [LostHoursSectionGrid] is what arranges the fixed-deductions,
/// excluded-workers and account-lost-hours cards into a responsive column
/// grid on the admin payroll screen. Pumped with plain placeholder children
/// (`SizedBox`es with keys) inside a fixed-width parent — the real cards
/// depend on live [PayrollDistributionProvider] data this widget doesn't
/// need, so testing the column-count logic in isolation, driven purely by
/// available width, is what actually exercises the responsive branch.
Future<void> _pump(WidgetTester tester, {required double width}) async {
  // The default test surface is narrower than the widths this suite needs to
  // exercise — a SizedBox wider than the surface just gets clamped back down
  // by Scaffold's own constraints, silently testing the wrong column count.
  // Sizing the surface itself guarantees the requested width is really what
  // LayoutBuilder sees.
  tester.view.physicalSize = Size(width + 100, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          child: LostHoursSectionGrid(
            children: [
              Container(key: const Key('card1'), height: 40, color: Colors.red),
              Container(
                key: const Key('card2'),
                height: 40,
                color: Colors.green,
              ),
              Container(
                key: const Key('card3'),
                height: 40,
                color: Colors.blue,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Offset _topLeft(WidgetTester tester, String key) =>
    tester.getTopLeft(find.byKey(Key(key)));

void main() {
  group('LostHoursSectionGrid column count', () {
    testWidgets('a wide parent (>1180) puts all three cards in one row', (
      tester,
    ) async {
      await _pump(tester, width: 1600);

      final a = _topLeft(tester, 'card1');
      final b = _topLeft(tester, 'card2');
      final c = _topLeft(tester, 'card3');

      expect(a.dy, b.dy, reason: 'three columns means one shared row');
      expect(b.dy, c.dy);
      expect(a.dx, lessThan(b.dx));
      expect(b.dx, lessThan(c.dx));
    });

    testWidgets(
      'a medium parent (700-1180) puts two cards in the first row, the '
      'third flows onto its own row',
      (tester) async {
        await _pump(tester, width: 900);

        final a = _topLeft(tester, 'card1');
        final b = _topLeft(tester, 'card2');
        final c = _topLeft(tester, 'card3');

        expect(a.dy, b.dy, reason: 'first two share a row');
        expect(
          c.dy,
          greaterThan(a.dy),
          reason: 'the third card can\'t fit, so it flows to a new row',
        );
      },
    );

    testWidgets('a narrow parent (<=700) stacks all three, one per row', (
      tester,
    ) async {
      await _pump(tester, width: 600);

      final a = _topLeft(tester, 'card1');
      final b = _topLeft(tester, 'card2');
      final c = _topLeft(tester, 'card3');

      expect(a.dx, b.dx, reason: 'single column means the same left edge');
      expect(b.dx, c.dx);
      expect(a.dy, lessThan(b.dy));
      expect(b.dy, lessThan(c.dy));
    });

    testWidgets('cards keep their own height instead of being stretched', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1700, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Every real card here expands/collapses independently, so heights
      // routinely differ — the grid must never force them to match.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1600,
              child: LostHoursSectionGrid(
                children: [
                  Container(key: const Key('short'), height: 20),
                  Container(key: const Key('tall'), height: 200),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byKey(const Key('short'))).height, 20);
      expect(tester.getSize(find.byKey(const Key('tall'))).height, 200);
    });

    testWidgets('no overflow at any of the three breakpoints', (tester) async {
      for (final width in [1600.0, 900.0, 600.0]) {
        await _pump(tester, width: width);
        expect(tester.takeException(), isNull, reason: 'width=$width');
      }
    });
  });
}
