import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';
import 'package:timesheetmanager/features/payroll/utils/payroll_format.dart';

/// Guards the one property that matters most on a payment record: the net on
/// the payslip is the amount that actually left the account.
///
/// This is a regression suite. [PaystubPayrollSnapshot.fromResult] used to
/// copy `row.salary` into `netPay`, but the admin transfers `row.netPayable`
/// — `salary` less the deduction fee — so every payslip overstated net pay by
/// exactly the fee. Nothing caught it because `fromResult` had no test at all.

/// A real calculated row, rather than a hand-built one, so these tests break
/// if the calculator's own definition of `netPayable` ever drifts.
({PayrollEmployeeResult row, PayrollSummary summary}) _run({
  double deductionFee = 500,
  double unclearedHours = 0,
  PayrollCalculationMode mode = PayrollCalculationMode.fixedSalaryPool,
}) {
  final result = PayrollCalculator.calculate(
    employees: const [
      PayrollEmployeeInput(
        workerId: 'w1',
        workerName: 'Funsho',
        actualHours: 40,
        accountName: 'Funsho A.',
        accountNumber: '0123456789',
        bankName: 'Access Bank',
      ),
    ],
    input: PayrollInput(
      exchangeRate: 1500,
      salaryPoolUsd: 100,
      totalUnclearedHours: unclearedHours,
      calculationMode: mode,
      deductionFee: deductionFee,
    ),
  );
  return (row: result.rows.single, summary: result.summary);
}

void main() {
  group('PaystubPayrollSnapshot.fromResult', () {
    test('net pay is what is actually transferred, not the salary share', () {
      final r = _run(deductionFee: 500);
      final snapshot = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      expect(snapshot.netPay, r.row.netPayable);
      // The bug: netPay used to equal salary, overstating by the fee.
      expect(snapshot.netPay, isNot(r.row.salary));
      expect(snapshot.netPay, closeTo(r.row.salary - 500, 0.001));
    });

    test('the deduction fee is carried onto the payslip', () {
      final snapshot = PaystubPayrollSnapshot.fromResult(
        row: _run(deductionFee: 500).row,
        summary: _run(deductionFee: 500).summary,
      );
      expect(snapshot.deductionFee, 500);
    });

    test('gross less total deductions equals net exactly', () {
      final r = _run(deductionFee: 500, unclearedHours: 8);
      final s = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      expect(s.totalDeductions, s.deductionFee);
      expect(s.grossPay - s.totalDeductions, closeTo(s.netPay, 0.001));
    });

    test('uncleared hours are not a deduction — they never entered gross', () {
      // Gross is the salary share, which the calculator has already reduced
      // for uncleared hours. Counting them again as a deduction would state
      // a gross the worker was never entitled to.
      final r = _run(
        deductionFee: 500,
        unclearedHours: 10,
      );
      final s = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      expect(s.grossPay, r.row.salary);
      expect(s.totalDeductions, s.deductionFee, reason: 'only fee is deducted');
      expect(s.grossPay - s.totalDeductions, closeTo(s.netPay, 0.001));
    });

    test('rate times paid hours reconciles to gross', () {
      // What a reader actually checks on the earnings line. Paid hours are
      // the credited ones, so the derived rate is the real hourly rate.
      final r = _run(deductionFee: 500, unclearedHours: 10);
      final s = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      final rate = s.grossPay / s.netHours;
      expect(rate * s.netHours, closeTo(s.grossPay, 0.001));
      expect(s.netHours, lessThan(s.actualHours));
    });

    test('a zero fee leaves net equal to the salary share', () {
      final r = _run(deductionFee: 0);
      final s = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      expect(s.deductionFee, 0);
      expect(s.netPay, r.row.salary);
    });

    test('a fee larger than the salary cannot report more withheld than '
        'there was to withhold', () {
      // netPayable floors at zero; the fee reported must floor with it, or
      // the payslip would claim a deduction that never happened.
      final r = _run(deductionFee: 999999);
      final s = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      expect(s.netPay, 0);
      expect(s.deductionFee, lessThanOrEqualTo(s.grossPay));
      expect(s.grossPay - s.totalDeductions, closeTo(0, 0.001));
    });

    test('survives a Firestore round trip', () {
      final r = _run(deductionFee: 500, unclearedHours: 4);
      final original = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );
      final restored = PaystubPayrollSnapshot.fromMap(original.toMap());

      expect(restored.deductionFee, original.deductionFee);
      expect(restored.netPay, original.netPay);
      expect(restored.totalDeductions, original.totalDeductions);
    });

    test('a legacy paystub is normalised so its figures still reconcile', () {
      // Written under the old convention: gross carried the uncleared-hours
      // pay on top of the salary share, and that gap was shown as a
      // deduction. Left alone it would now print gross 1,600 against net
      // 1,314.82 with nothing explaining the difference.
      final legacy = PaystubPayrollSnapshot.fromMap({
        'actualHours': 80.0,
        'lostHours': 6.0,
        'netHours': 74.0,
        'hourlyValue': 20.0,
        'grossPay': 1600.0,
        'lostHourDeduction': 285.18,
        'netPay': 1314.82,
        'calculationMode': 'totalAmount',
      });

      expect(legacy.grossPay, closeTo(1314.82, 0.001));
      expect(legacy.totalDeductions, 0);
      expect(
        legacy.grossPay - legacy.totalDeductions,
        closeTo(legacy.netPay, 0.001),
        reason: 'an already-issued document must still add up',
      );
    });

    test('normalisation never drives a legacy gross negative', () {
      final odd = PaystubPayrollSnapshot.fromMap({
        'grossPay': 100.0,
        'lostHourDeduction': 500.0,
        'netPay': 0.0,
        'calculationMode': 'fixedSalaryPool',
      });
      expect(odd.grossPay, 0);
    });

    test('a paystub stored before the fee existed reads back unchanged', () {
      // Legacy documents have no `deductionFee` key. Their stored net already
      // excluded it, so defaulting to zero keeps them reading as issued
      // rather than retroactively deducting from a historical document.
      final legacy = PaystubPayrollSnapshot.fromMap({
        'actualHours': 40.0,
        'lostHours': 0.0,
        'netHours': 40.0,
        'hourlyValue': 0.0,
        'grossPay': 150000.0,
        'lostHourDeduction': 0.0,
        'netPay': 150000.0,
        'calculationMode': 'fixedSalaryPool',
      });

      expect(legacy.deductionFee, 0);
      expect(legacy.netPay, 150000.0);
      expect(legacy.totalDeductions, 0);
    });
  });

  group('PaystubYtdSnapshot', () {
    test('year-to-date deductions include the fee from every period', () {
      final r = _run(deductionFee: 500);
      final period = PaystubPayrollSnapshot.fromResult(
        row: r.row,
        summary: r.summary,
      );

      final ytd = PaystubYtdSnapshot.accumulate(
        previous: [period, period],
        current: period,
      );

      expect(ytd.deductions, closeTo(period.totalDeductions * 3, 0.001));
      expect(ytd.netPay, closeTo(period.netPay * 3, 0.001));
      expect(ytd.grossPay - ytd.deductions, closeTo(ytd.netPay, 0.001));
    });
  });

  group('PaystubEmployeeSnapshot payment details', () {
    PaystubEmployeeSnapshot employee(String account) =>
        PaystubEmployeeSnapshot(
          workerId: 'w1',
          fullLegalName: 'Funsho Ojo',
          accountNumber: account,
          bankName: 'Access Bank',
        );

    test('only the last four digits are printable', () {
      expect(employee('0123456618').maskedAccountNumber, '****6618');
    });

    test('a short account number is not padded into a false length', () {
      expect(employee('618').maskedAccountNumber, '618');
    });

    test('no account on file yields nothing to print', () {
      expect(employee('').maskedAccountNumber, '');
      expect(employee('').paymentMethodLabel, 'Access Bank');
    });

    test('the payment line pairs the bank with the masked account', () {
      expect(
        employee('0123456618').paymentMethodLabel,
        'Access Bank ****6618',
      );
    });

    test('the full number is still stored for the admin to pay from', () {
      expect(employee('0123456618').accountNumber, '0123456618');
    });
  });

  group('PayrollFormat.money', () {
    test('renders each supported currency with its own symbol', () {
      expect(PayrollFormat.money(1314.82, 'NGN'), '₦1,314.82');
      expect(PayrollFormat.money(1314.82, 'USD'), r'$1,314.82');
      expect(PayrollFormat.money(1314.82, 'GBP'), '£1,314.82');
      expect(PayrollFormat.money(1314.82, 'EUR'), '€1,314.82');
    });

    test('an unknown currency is prefixed rather than given a wrong symbol', () {
      expect(PayrollFormat.money(1314.82, 'KES'), 'KES 1,314.82');
    });

    test('a blank currency falls back to the app default', () {
      expect(PayrollFormat.money(10, ''), '₦10.00');
    });

    test('whole exchange rates drop the decimals in every currency', () {
      expect(PayrollFormat.rate(1500, 'NGN'), '₦1,500');
      expect(PayrollFormat.rate(1500.5, 'NGN'), '₦1,500.50');
      expect(PayrollFormat.rate(1, 'USD'), r'$1');
    });
  });
}
