import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/models/company_profile_model.dart';
import 'package:timesheetmanager/features/payroll/models/payment_record_model.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';

PaystubModel _paystub({int periodWeeks = 1, String projectId = ''}) {
  return PaystubModel(
    paystubId: 'ps1',
    payrollId: 'run',
    weekId: '2026-W31',
    projectId: projectId,
    projectName: projectId.isEmpty ? '' : 'Diamond',
    periodWeeks: periodWeeks,
    workerId: 'w1',
    generatedAt: DateTime(2026, 8, 10),
    generatedBy: 'Administrator',
    companySnapshot: const CompanyProfileModel(name: 'Funtech'),
    employeeSnapshot: const PaystubEmployeeSnapshot(
      workerId: 'w1',
      fullLegalName: 'Ogunfolajin Funsho',
    ),
    payrollSnapshot: const PaystubPayrollSnapshot(
      actualHours: 10,
      lostHours: 0,
      netHours: 10,
      hourlyValue: 100,
      grossPay: 1000,
      lostHourDeduction: 0,
      netPay: 1000,
      calculationMode: PayrollCalculationMode.fixedSalaryPool,
    ),
    paymentSnapshot: const PaymentRecordModel(
      workerId: 'w1',
      weekId: '2026-W31',
    ),
  );
}

void main() {
  group('The period a payslip states', () {
    test('a weekly payslip covers Monday to Sunday', () {
      final stub = _paystub();

      expect(stub.periodStart, DateTime(2026, 7, 27));
      expect(stub.periodEnd, DateTime(2026, 8, 2));
      expect(stub.periodLabel, '27 Jul – 2 Aug');
      expect(stub.cycleLabel, 'Weekly');
    });

    test('a fortnightly payslip covers both of its weeks', () {
      // The whole point of storing the length: deriving it from the week id
      // would print half the period the worker was actually paid for.
      final stub = _paystub(periodWeeks: 2, projectId: 'diamond');

      expect(stub.periodStart, DateTime(2026, 7, 27));
      expect(stub.periodEnd, DateTime(2026, 8, 9));
      expect(stub.periodLabel, '27 Jul – 9 Aug');
      expect(stub.periodLabelWithYear, '27 Jul – 9 Aug 2026');
      expect(stub.cycleLabel, 'Bi-weekly');
    });

    test('a payslip issued before pay cycles existed reads as weekly', () {
      final legacy = PaystubModel.fromMap({
        'payrollId': 'run',
        'weekId': '2026-W31',
        'workerId': 'w1',
      }, 'old1');

      expect(legacy.periodWeeks, 1);
      expect(legacy.projectId, '');
      expect(legacy.periodEnd, DateTime(2026, 8, 2));
      expect(legacy.cycleLabel, 'Weekly');
    });

    test('the period survives a round trip through storage', () {
      final restored = PaystubModel.fromMap(
        _paystub(periodWeeks: 2, projectId: 'diamond').toMap(),
        'ps1',
      );

      expect(restored.periodWeeks, 2);
      expect(restored.projectId, 'diamond');
      expect(restored.projectName, 'Diamond');
      expect(restored.periodEnd, DateTime(2026, 8, 9));
    });
  });
}
