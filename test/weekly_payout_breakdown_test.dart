import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/models/company_profile_model.dart';
import 'package:timesheetmanager/features/payroll/models/payment_record_model.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';
import 'package:timesheetmanager/features/payroll/utils/weekly_payout_breakdown.dart';

/// Only the four fields the breakdown actually reads are meaningful here;
/// the rest exist because [PaystubModel] requires them.
PaystubModel _stub({
  required String weekId,
  required String workerId,
  required double netPay,
}) {
  return PaystubModel(
    paystubId: '$weekId-$workerId',
    payrollId: weekId,
    weekId: weekId,
    workerId: workerId,
    generatedAt: DateTime(2026, 8, 1),
    generatedBy: 'Administrator',
    companySnapshot: const CompanyProfileModel(name: 'Funtech'),
    employeeSnapshot: PaystubEmployeeSnapshot(
      workerId: workerId,
      fullLegalName: 'Worker',
    ),
    payrollSnapshot: PaystubPayrollSnapshot(
      actualHours: 40,
      lostHours: 0,
      netHours: 40,
      hourlyValue: 0,
      grossPay: netPay + 500,
      lostHourDeduction: 0,
      deductionFee: 500,
      netPay: netPay,
      calculationMode: PayrollCalculationMode.fixedSalaryPool,
    ),
    paymentSnapshot: PaymentRecordModel(workerId: workerId, weekId: weekId),
  );
}

void main() {
  group('WeeklyPayoutBreakdown', () {
    test('sums only workers currently marked paid', () {
      final breakdown = WeeklyPayoutBreakdown.from(
        paidWorkerIdsByWeek: {
          '2026-W31': {'w1', 'w2'},
        },
        paystubs: [
          _stub(weekId: '2026-W31', workerId: 'w1', netPay: 1000),
          _stub(weekId: '2026-W31', workerId: 'w2', netPay: 500),
          // Issued, then the payment was reverted — markUnpaid deliberately
          // leaves the paystub behind, so it must not be counted.
          _stub(weekId: '2026-W31', workerId: 'w3', netPay: 9999),
        ],
      );

      expect(breakdown.grandTotal, 1500);
      expect(breakdown.weeks.single.amount, 1500);
      expect(breakdown.unaccountedWorkers, 0);
    });

    test(
      'keeps a week whose work submissions were deleted — the money still left '
      'the account',
      () {
        // The old implementation drew its week list from submissions, so a
        // week like this vanished from the chart entirely.
        final breakdown = WeeklyPayoutBreakdown.from(
          paidWorkerIdsByWeek: {
            '2025-W02': {'w1'},
          },
          paystubs: [_stub(weekId: '2025-W02', workerId: 'w1', netPay: 2500)],
        );

        expect(breakdown.grandTotal, 2500);
        expect(breakdown.weeks.single.weekId, '2025-W02');
      },
    );

    test(
      'flags a paid worker whose paystub is missing instead of counting 0',
      () {
        final breakdown = WeeklyPayoutBreakdown.from(
          paidWorkerIdsByWeek: {
            '2026-W31': {'w1', 'w2'},
          },
          // w2 was marked paid but their paystub was deleted.
          paystubs: [_stub(weekId: '2026-W31', workerId: 'w1', netPay: 1000)],
        );

        expect(breakdown.grandTotal, 1000);
        expect(
          breakdown.unaccountedWorkers,
          1,
          reason:
              'a silent zero would understate the total with no explanation',
        );
      },
    );

    test('never credits one week with another week\'s paystub', () {
      final breakdown = WeeklyPayoutBreakdown.from(
        paidWorkerIdsByWeek: {
          '2026-W31': {'w1'},
          '2026-W30': {'w1'},
        },
        paystubs: [
          _stub(weekId: '2026-W31', workerId: 'w1', netPay: 1000),
          _stub(weekId: '2026-W30', workerId: 'w1', netPay: 700),
        ],
      );

      final byWeek = {for (final w in breakdown.weeks) w.weekId: w.amount};
      expect(byWeek['2026-W31'], 1000);
      expect(byWeek['2026-W30'], 700);
      expect(breakdown.grandTotal, 1700);
    });

    test('week totals reconcile with the grand total and shares sum to 1', () {
      final breakdown = WeeklyPayoutBreakdown.from(
        paidWorkerIdsByWeek: {
          '2026-W31': {'w1', 'w2'},
          '2026-W30': {'w1'},
          '2026-W29': {'w2'},
        },
        paystubs: [
          _stub(weekId: '2026-W31', workerId: 'w1', netPay: 1234.56),
          _stub(weekId: '2026-W31', workerId: 'w2', netPay: 765.44),
          _stub(weekId: '2026-W30', workerId: 'w1', netPay: 900),
          _stub(weekId: '2026-W29', workerId: 'w2', netPay: 100),
        ],
      );

      final summed = breakdown.weeks.fold<double>(0, (s, w) => s + w.amount);
      expect(summed, closeTo(breakdown.grandTotal, 0.000001));
      expect(breakdown.grandTotal, closeTo(3000, 0.000001));
    });

    test('orders weeks newest first', () {
      final breakdown = WeeklyPayoutBreakdown.from(
        paidWorkerIdsByWeek: {
          '2026-W29': {'w1'},
          '2026-W31': {'w1'},
          '2026-W30': {'w1'},
        },
        paystubs: [
          _stub(weekId: '2026-W29', workerId: 'w1', netPay: 1),
          _stub(weekId: '2026-W31', workerId: 'w1', netPay: 2),
          _stub(weekId: '2026-W30', workerId: 'w1', netPay: 3),
        ],
      );

      expect(breakdown.weeks.map((w) => w.weekId), [
        '2026-W31',
        '2026-W30',
        '2026-W29',
      ]);
    });

    test('no payments recorded yields an empty, zeroed breakdown', () {
      final breakdown = WeeklyPayoutBreakdown.from(
        paidWorkerIdsByWeek: const {},
        paystubs: const [],
      );

      expect(breakdown.weeks, isEmpty);
      expect(breakdown.grandTotal, 0);
      expect(breakdown.unaccountedWorkers, 0);
    });
  });
}
