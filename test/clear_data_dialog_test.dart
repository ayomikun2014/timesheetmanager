import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/widgets/clear_data_dialog.dart';
import 'package:timesheetmanager/shared/widgets/custom_button.dart';

/// The delete button is the only thing standing between a stray tap and
/// unrecoverable data loss, so these check it stays disabled until every gate
/// is satisfied.
Future<void> _pumpDialog(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: ClearDataDialog())),
  );
  await tester.pumpAndSettle();
}

/// The armed state is read off the button rather than private fields, which is
/// what actually governs whether data can be destroyed.
bool _deleteEnabled(WidgetTester tester) {
  final button = tester
      .widgetList<CustomButton>(find.byType(CustomButton))
      .firstWhere((b) => b.label.startsWith('Delete'));
  return button.onPressed != null;
}

Future<void> _type(WidgetTester tester, String hint, String value) async {
  await tester.enterText(find.widgetWithText(TextField, hint), value);
  await tester.pumpAndSettle();
}

void main() {
  group('ClearDataDialog gating', () {
    testWidgets('starts disabled with nothing selected', (tester) async {
      await _pumpDialog(tester);
      expect(_deleteEnabled(tester), isFalse);
    });

    testWidgets('the security key field is hidden until DELETE is typed', (
      tester,
    ) async {
      await _pumpDialog(tester);

      expect(find.text('Enter the security key'), findsNothing);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await _type(tester, 'DELETE', 'DELETE');

      expect(find.text('Enter the security key'), findsOneWidget);
    });

    testWidgets('selecting data and typing DELETE alone does not arm it', (
      tester,
    ) async {
      await _pumpDialog(tester);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await _type(tester, 'DELETE', 'DELETE');

      expect(
        _deleteEnabled(tester),
        isFalse,
        reason: 'the security key is still missing',
      );
    });

    testWidgets('a wrong security key does not arm it, and says so', (
      tester,
    ) async {
      await _pumpDialog(tester);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await _type(tester, 'DELETE', 'DELETE');
      await _type(tester, 'Security key', '1234');

      expect(_deleteEnabled(tester), isFalse);
      expect(find.text('Incorrect security key'), findsOneWidget);
    });

    testWidgets('the correct key without any data selected stays disabled', (
      tester,
    ) async {
      await _pumpDialog(tester);

      await _type(tester, 'DELETE', 'DELETE');
      await _type(tester, 'Security key', '0987');

      expect(
        _deleteEnabled(tester),
        isFalse,
        reason: 'nothing was chosen to delete',
      );
    });

    testWidgets('all three gates together arm the button', (tester) async {
      await _pumpDialog(tester);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await _type(tester, 'DELETE', 'DELETE');
      await _type(tester, 'Security key', '0987');

      expect(_deleteEnabled(tester), isTrue);
      expect(find.text('Incorrect security key'), findsNothing);
    });

    testWidgets('clearing the key back out disarms it again', (tester) async {
      await _pumpDialog(tester);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await _type(tester, 'DELETE', 'DELETE');
      await _type(tester, 'Security key', '0987');
      expect(_deleteEnabled(tester), isTrue);

      await _type(tester, 'Security key', '');
      expect(_deleteEnabled(tester), isFalse);
    });
  });
}
