import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/models/company_profile_model.dart';
import 'package:timesheetmanager/features/payroll/models/payment_record_model.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';
import 'package:timesheetmanager/features/worker/widgets/payment_history_card.dart';

PaystubModel _paystub({
  double netPay = 176105.98,
  double grossPay = 176605.98,
  double deductionFee = 500,
  double actualHours = 27.10,
  double netHours = 25.10,
  double lostHours = 2.0,
  String accountNumber = '6329486618',
  String bankName = 'Access Bank',
  String weekId = '2026-W31',
}) {
  return PaystubModel(
    paystubId: 'stub-1',
    payrollId: weekId,
    weekId: weekId,
    workerId: 'w1',
    generatedAt: DateTime(2026, 8, 6),
    generatedBy: 'Administrator',
    companySnapshot: const CompanyProfileModel(name: 'Funtech', currency: 'NGN'),
    employeeSnapshot: PaystubEmployeeSnapshot(
      workerId: 'w1',
      fullLegalName: 'Ogunfolajin Funsho Ojo',
      accountNumber: accountNumber,
      bankName: bankName,
    ),
    payrollSnapshot: PaystubPayrollSnapshot(
      actualHours: actualHours,
      lostHours: lostHours,
      netHours: netHours,
      hourlyValue: 0,
      grossPay: grossPay,
      lostHourDeduction: 0,
      deductionFee: deductionFee,
      netPay: netPay,
      calculationMode: PayrollCalculationMode.fixedSalaryPool,
    ),
    paymentSnapshot: PaymentRecordModel(
      workerId: 'w1',
      weekId: weekId,
      paymentDate: DateTime(2026, 8, 6),
    ),
  );
}

Future<void> _pump(WidgetTester tester, PaystubModel paystub) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PaymentHistoryRow(paystub: paystub),
        ),
      ),
    ),
  );
}

void main() {
  group('maskAccountNumber', () {
    test('shows only the last four digits', () {
      expect(PaymentHistoryRow.maskAccountNumber('6329486618'), '••6618');
    });

    test('never returns the full account number', () {
      const full = '0123456789';
      final masked = PaymentHistoryRow.maskAccountNumber(full);

      expect(masked, isNot(contains(full)));
      expect(masked.length, lessThan(full.length));
    });

    test('degrades safely on short or empty input', () {
      // Better to show nothing identifiable than to render a 3-digit account
      // in full because it fell under the slice length.
      expect(PaymentHistoryRow.maskAccountNumber(''), '••••');
      expect(PaymentHistoryRow.maskAccountNumber('12'), '••••');
      expect(PaymentHistoryRow.maskAccountNumber('  '), '••••');
    });
  });

  group('periodLabel', () {
    test('uses the compact range with a year', () {
      // The long form ("Mon 27 July to Sunday 2 Aug") wrapped onto three
      // lines in the card, which is what prompted the redesign.
      final label = PaymentHistoryRow.periodLabel('2026-W31');

      expect(label, contains('2026'));
      expect(label, isNot(contains('Monday')));
      expect(label, isNot(contains('Sunday')));
      expect(label.length, lessThan(30));
    });
  });

  group('PaymentHistoryRow', () {
    testWidgets('leads with the amount actually received', (tester) async {
      await _pump(tester, _paystub());

      expect(find.text('₦176,105.98'), findsOneWidget);
    });

    testWidgets('never renders the full account number', (tester) async {
      await _pump(tester, _paystub(accountNumber: '6329486618'));

      expect(find.textContaining('6329486618'), findsNothing);
      expect(find.textContaining('••6618'), findsOneWidget);
    });

    testWidgets('keeps payroll mechanics behind the breakdown toggle', (
      tester,
    ) async {
      await _pump(tester, _paystub());

      // Collapsed: no fee, no uncleared-hours line competing with the amount.
      expect(find.text('Processing fee'), findsNothing);
      expect(find.text('Lost Hours'), findsNothing);

      await tester.tap(find.text('Breakdown'));
      await tester.pumpAndSettle();

      expect(find.text('Processing fee'), findsOneWidget);
      expect(find.text('Amount paid to you'), findsOneWidget);
    });

    testWidgets('omits the uncleared-hours line when there are none', (
      tester,
    ) async {
      await _pump(tester, _paystub(lostHours: 0, netHours: 27.10));

      await tester.tap(find.text('Breakdown'));
      await tester.pumpAndSettle();

      expect(
        find.text('Lost Hours'),
        findsNothing,
        reason: 'a zero line is noise on a clean week',
      );
      expect(find.text('Hours paid'), findsOneWidget);
    });

    testWidgets('shows the uncleared-hours line when there are some', (
      tester,
    ) async {
      await _pump(tester, _paystub(lostHours: 2.0));

      await tester.tap(find.text('Breakdown'));
      await tester.pumpAndSettle();

      expect(find.text('Lost Hours'), findsOneWidget);
    });

    testWidgets('omits the fee line when no fee was charged', (tester) async {
      await _pump(tester, _paystub(deductionFee: 0, grossPay: 176105.98));

      await tester.tap(find.text('Breakdown'));
      await tester.pumpAndSettle();

      expect(find.text('Processing fee'), findsNothing);
    });

    testWidgets('the breakdown reconciles: earned − fee = paid', (
      tester,
    ) async {
      await _pump(
        tester,
        _paystub(grossPay: 176605.98, deductionFee: 500, netPay: 176105.98),
      );

      await tester.tap(find.text('Breakdown'));
      await tester.pumpAndSettle();

      expect(find.text('₦176,605.98'), findsOneWidget); // earned
      expect(find.text('− ₦500.00'), findsOneWidget); // fee
      expect(find.text('₦176,105.98'), findsWidgets); // paid (also in header)
    });

    testWidgets('renders without overflow on a narrow phone', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PaymentHistoryRow(paystub: _paystub()),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
