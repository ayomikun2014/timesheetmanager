import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/main.dart';

void main() {
  testWidgets('WeeklyJobPayrollApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const WeeklyJobPayrollApp());
    expect(find.byType(WeeklyJobPayrollApp), findsOneWidget);
  });
}
