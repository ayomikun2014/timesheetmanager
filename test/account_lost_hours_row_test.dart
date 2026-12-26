import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/widgets/lost_hours_cards.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool isRemoved,
  ValueChanged<bool>? onRemovedChanged,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AccountLostHoursRow(
          account: 'Alpha',
          hours: 20,
          isRemoved: isRemoved,
          onRemovedChanged: onRemovedChanged ?? (_) {},
        ),
      ),
    ),
  );
}

Checkbox _checkbox(WidgetTester tester) =>
    tester.widget<Checkbox>(find.byType(Checkbox));

void main() {
  group('AccountLostHoursRow checkbox', () {
    testWidgets('shows checked state when isRemoved is true', (tester) async {
      await _pump(tester, isRemoved: true);
      expect(_checkbox(tester).value, isTrue);
      expect(find.text('Remove from lost hours'), findsOneWidget);
    });

    testWidgets('shows unchecked state when isRemoved is false', (
      tester,
    ) async {
      await _pump(tester, isRemoved: false);
      expect(_checkbox(tester).value, isFalse);
    });

    testWidgets('triggers onRemovedChanged callback on tap', (tester) async {
      bool? toggled;
      await _pump(
        tester,
        isRemoved: false,
        onRemovedChanged: (v) => toggled = v,
      );

      await tester.tap(find.text('Remove from lost hours'));
      await tester.pump();

      expect(toggled, isTrue);
    });
  });
}
