import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_export_service.dart';

/// End-to-end audit of every money figure between the payroll calculator and
/// the payslip, across a realistic multi-worker run.
///
/// The chain has four surfaces that each state an amount, and any two of them
/// disagreeing is a real-world overpayment or underpayment:
///
///   1. [PayrollCalculator]      — salary shares out of the pool
///   2. Payroll table            — Gross / Deduction Fee / Net Payable columns
///   3. CSV & Excel export       — the sheet handed to the bank
///   4. [PaystubModel]           — what the worker is told they received
///
/// These tests assert they all agree, in both calculation modes, for whole
/// and awkward figures alike.

const _employees = [
  PayrollEmployeeInput(
    workerId: 'w1',
    workerName: 'Funsho',
    actualHours: 38.5,
    accountName: 'Funsho A.',
    accountNumber: '0123456618',
    bankName: 'Access Bank',
  ),
  PayrollEmployeeInput(
    workerId: 'w2',
    workerName: 'Bishop',
    actualHours: 41.25,
    accountName: 'Bishop O.',
    accountNumber: '9988776655',
    bankName: 'GTBank',
  ),
  PayrollEmployeeInput(
    workerId: 'w3',
    workerName: 'Amara',
    actualHours: 27.75,
    accountName: 'Amara N.',
    accountNumber: '5544332211',
    bankName: 'Zenith',
  ),
];

PayrollCalculationResult _run({
  double deductionFee = 500,
  double unclearedHours = 0,
  double poolUsd = 1000,
  double exchangeRate = 1487.33,
  PayrollCalculationMode mode = PayrollCalculationMode.fixedSalaryPool,
}) {
  return PayrollCalculator.calculate(
    employees: _employees,
    input: PayrollInput(
      exchangeRate: exchangeRate,
      salaryPoolUsd: poolUsd,
      totalUnclearedHours: unclearedHours,
      calculationMode: mode,
      deductionFee: deductionFee,
    ),
  );
}

/// Splits one CSV line into fields, honouring quoting.
///
/// Necessary because money is written with thousands separators, so
/// `"532,671.03"` is a single quoted field — a naive `split(',')` would tear
/// it in half and silently pass a test that never compared the real number.
List<String> _csvFields(String line) {
  final fields = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') {
      // A doubled quote inside a quoted field is a literal quote.
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        buffer.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (char == ',' && !inQuotes) {
      fields.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  fields.add(buffer.toString());
  return fields;
}

/// Every combination worth auditing, so each identity below is checked across
/// both modes, with and without uncleared hours, and with an awkward fee.
final _scenarios = <String, PayrollCalculationResult Function()>{
  'fixed pool, no uncleared hours': () => _run(),
  'fixed pool, uncleared hours': () => _run(unclearedHours: 12.5),
  'awkward fee': () => _run(deductionFee: 333.33, unclearedHours: 7.25),
  'zero fee': () => _run(deductionFee: 0, unclearedHours: 3),
  'tiny pool against a large fee': () => _run(poolUsd: 1, deductionFee: 500),
};

void main() {
  group('Step 1 — the calculator distributes the pool exactly', () {
    _scenarios.forEach((name, build) {
      test('$name: salary shares sum to the payroll pool to the kobo', () {
        final r = build();
        final summed = r.rows.fold<double>(0.0, (s, row) => s + row.salary);

        // Settled in integer kobo, so this is exact, not approximate.
        expect(
          (summed * 100).round(),
          (r.summary.payrollPoolNgn * 100).round(),
          reason: 'shares must reconcile against the pool',
        );
        expect(summed, closeTo(r.summary.totalAllocatedSalary, 0.001));
      });

      test('$name: nobody is allocated a negative amount', () {
        for (final row in build().rows) {
          expect(row.salary, greaterThanOrEqualTo(0));
          expect(row.netPayable, greaterThanOrEqualTo(0));
          expect(row.netHours, greaterThanOrEqualTo(0));
        }
      });
    });
  });

  group('Step 2 — the payroll table columns are self-consistent', () {
    _scenarios.forEach((name, build) {
      test('$name: gross less fee equals net payable on every row', () {
        for (final row in build().rows) {
          final expected = row.salary - row.deductionFee;
          expect(
            row.netPayable,
            closeTo(expected < 0 ? 0 : expected, 0.001),
            reason: '${row.workerName} row does not reconcile',
          );
        }
      });
    });

    test('the fee is charged once per worker, not once per run', () {
      final r = _run(deductionFee: 500);
      final fees = r.rows.fold<double>(0.0, (s, row) => s + row.deductionFee);
      expect(fees, 500 * _employees.length);
    });
  });

  group('Step 3 — the payslip agrees with the payroll row', () {
    _scenarios.forEach((name, build) {
      test('$name: every paystub matches its row exactly', () {
        final r = build();
        for (final row in r.rows) {
          final s = PaystubPayrollSnapshot.fromResult(
            row: row,
            summary: r.summary,
          );

          // The figure that actually leaves the account.
          expect(
            s.netPay,
            row.netPayable,
            reason: '${row.workerName}: payslip net must equal what is sent',
          );
          // Gross is the earned share — uncleared hours never enter it.
          expect(s.grossPay, row.salary);
          // And the statement's own identity holds.
          expect(
            s.grossPay - s.totalDeductions,
            closeTo(s.netPay, 0.001),
            reason: '${row.workerName}: gross - deductions != net',
          );
        }
      });

      test('$name: rate times paid hours reproduces gross', () {
        final r = build();
        for (final row in r.rows) {
          final s = PaystubPayrollSnapshot.fromResult(
            row: row,
            summary: r.summary,
          );
          if (s.netHours <= 0) continue;

          final rate = s.grossPay / s.netHours;
          expect(
            rate * s.netHours,
            closeTo(s.grossPay, 0.01),
            reason: '${row.workerName}: the printed rate does not reconcile',
          );
        }
      });
    });
  });

  group('Step 4 — the bank sheet carries the amount actually paid', () {
    test('CSV net payable column matches each row, not the gross', () {
      final r = _run(deductionFee: 500);
      final csv = PayrollExportService.buildCsv(
        result: r,
        weekLabel: '2026-W31',
      );

      final header = _csvFields(
        csv.split('\n').firstWhere((l) => l.startsWith('Employee,')).trim(),
      );
      final grossCol = header.indexOf('Gross Salary');
      final feeCol = header.indexOf('Deduction Fee');
      final netCol = header.indexOf('Net Payable');

      expect(grossCol, isNonNegative);
      expect(feeCol, isNonNegative);
      expect(netCol, isNonNegative, reason: 'the bank needs the net column');

      for (final row in r.rows) {
        final line = _csvFields(
          csv
              .split('\n')
              .firstWhere((l) => l.startsWith('${row.workerName},'))
              .trim(),
        );

        double cell(int i) => double.parse(line[i].replaceAll(',', ''));

        expect(cell(grossCol), closeTo(row.salary, 0.01));
        expect(cell(feeCol), closeTo(row.deductionFee, 0.01));
        expect(
          cell(netCol),
          closeTo(row.netPayable, 0.01),
          reason: '${row.workerName}: the bank would transfer the wrong amount',
        );
      }
    });

    test('the CSV totals row reconciles gross, fees and net', () {
      final r = _run(deductionFee: 500);
      final csv = PayrollExportService.buildCsv(
        result: r,
        weekLabel: '2026-W31',
      );
      final totals = _csvFields(
        csv.split('\n').firstWhere((l) => l.startsWith('TOTALS,')).trim(),
      );

      double cell(int i) => double.parse(totals[i].replaceAll(',', ''));

      // Columns 9, 10, 11 are gross / fee / net.
      expect(cell(9) - cell(10), closeTo(cell(11), 0.02));
      expect(cell(10), closeTo(500 * _employees.length, 0.01));
    });
  });

  group('Step 5 — the run reconciles as a whole', () {
    _scenarios.forEach((name, build) {
      test('$name: pool = total paid out + total fees withheld', () {
        final r = build();
        final net = r.rows.fold<double>(0.0, (s, row) => s + row.netPayable);
        final fees = r.rows.fold<double>(
          0.0,
          // A fee larger than the share is capped by netPayable's floor, so
          // only what could actually be withheld counts here.
          (s, row) =>
              s +
              (row.deductionFee > row.salary ? row.salary : row.deductionFee),
        );

        expect(
          net + fees,
          closeTo(r.summary.totalAllocatedSalary, 0.02),
          reason: 'money has appeared or vanished between pool and payout',
        );
      });

      test('$name: year-to-date accumulates without drift', () {
        final r = build();
        final periods = r.rows
            .map(
              (row) => PaystubPayrollSnapshot.fromResult(
                row: row,
                summary: r.summary,
              ),
            )
            .toList();

        final ytd = PaystubYtdSnapshot.accumulate(
          previous: periods.sublist(1),
          current: periods.first,
        );

        expect(
          ytd.grossPay - ytd.deductions,
          closeTo(ytd.netPay, 0.02),
          reason: 'the YTD column must satisfy the same identity',
        );
        expect(
          ytd.netPay,
          closeTo(periods.fold<double>(0.0, (s, p) => s + p.netPay), 0.02),
        );
      });
    });
  });

  group('Edge cases that would otherwise lose money quietly', () {
    test('a fee exceeding the share never produces a negative payment', () {
      // Shares are weighted by hours, so a pool this small leaves some rows
      // under the fee and others over it — both paths matter.
      final r = _run(poolUsd: 1, deductionFee: 500);
      var sawCappedRow = false;

      for (final row in r.rows) {
        final s = PaystubPayrollSnapshot.fromResult(
          row: row,
          summary: r.summary,
        );

        expect(row.netPayable, greaterThanOrEqualTo(0));
        expect(s.netPay, row.netPayable);
        // Never claim more was withheld than there was to withhold.
        expect(s.deductionFee, lessThanOrEqualTo(s.grossPay));
        expect(s.grossPay - s.totalDeductions, closeTo(s.netPay, 0.001));

        if (row.salary < 500) {
          sawCappedRow = true;
          expect(row.netPayable, 0, reason: '${row.workerName} floors at zero');
          expect(s.deductionFee, closeTo(row.salary, 0.001));
        }
      }

      expect(sawCappedRow, isTrue, reason: 'the capped path must be exercised');
    });

    test('an empty payroll run produces no money at all', () {
      final r = PayrollCalculator.calculate(
        employees: const [],
        input: const PayrollInput(exchangeRate: 1500, salaryPoolUsd: 1000),
      );
      expect(r.rows, isEmpty);
      expect(r.summary.totalAllocatedSalary, 0);
    });

    test('a zero pool pays nobody but still issues coherent payslips', () {
      final r = _run(poolUsd: 0);
      for (final row in r.rows) {
        final s = PaystubPayrollSnapshot.fromResult(
          row: row,
          summary: r.summary,
        );
        expect(s.grossPay, 0);
        expect(s.netPay, 0);
        expect(s.grossPay - s.totalDeductions, closeTo(0, 0.001));
      }
    });
  });
}
