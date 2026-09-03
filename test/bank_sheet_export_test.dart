import 'package:excel/excel.dart' hide Border;
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_export_service.dart';

PayrollCalculationResult _run() => PayrollCalculator.calculate(
  employees: const [
    PayrollEmployeeInput(
      workerId: 'w1',
      workerName: 'Funsho',
      actualHours: 40,
      accountName: 'Ogunfolajin Funsho Ojo',
      // Leading zero: the reason this column is written as text.
      accountNumber: '0123456789',
      bankName: 'Fidelity Bank',
    ),
    PayrollEmployeeInput(
      workerId: 'w2',
      workerName: 'Ada',
      actualHours: 30,
      accountName: 'Ada B.',
      accountNumber: '9876543210',
      bankName: 'GTBank',
    ),
  ],
  input: const PayrollInput(
    exchangeRate: 1500,
    salaryPoolUsd: 100,
    deductionFee: 500,
  ),
);

/// Reads the generated workbook back, so the assertions are about the file a
/// bank would actually open rather than about the code that wrote it.
Sheet _readSheet(List<int> bytes) {
  final book = Excel.decodeBytes(bytes);
  return book[book.getDefaultSheet()!];
}

List<String?> _rowText(Sheet sheet, int rowIndex) => sheet
    .row(rowIndex)
    .map((c) => c?.value?.toString())
    .toList();

void main() {
  final result = _run();

  group('bank sheet', () {
    test('carries exactly the five transfer columns', () {
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: result.rows,
          narration: 'OSULUXE PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      expect(_rowText(sheet, 0), [
        'Payment Narration',
        'Net Payable',
        'Account Name',
        'Account Number',
        'Bank',
      ]);
    });

    test('never leaks the working figures onto the sheet', () {
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: result.rows,
          narration: 'OSULUXE PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      final header = _rowText(sheet, 0).join(' ');
      for (final banned in [
        'Gross',
        'Hours',
        'Deduction',
        'Lost',
        'Employee',
      ]) {
        expect(
          header,
          isNot(contains(banned)),
          reason: 'whoever keys in the transfers should see one amount only',
        );
      }
    });

    test('every row repeats the narration', () {
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: result.rows,
          narration: 'OSULUXE PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      expect(_rowText(sheet, 1).first, 'OSULUXE PAYROLL');
      expect(_rowText(sheet, 2).first, 'OSULUXE PAYROLL');
    });

    test('the amount is net payable, not gross', () {
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: result.rows,
          narration: 'PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      final first = result.rows.first;
      final written = double.parse(_rowText(sheet, 1)[1]!);

      expect(written, closeTo(first.netPayable, 0.01));
      expect(
        written,
        isNot(closeTo(first.salary, 0.01)),
        reason: 'paying gross would overpay by the deduction fee',
      );
    });

    test('account numbers keep their leading zeros', () {
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: result.rows,
          narration: 'PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      expect(
        _rowText(sheet, 1)[3],
        '0123456789',
        reason: 'a numeric cell would drop the zero and misroute the transfer',
      );
    });

    test('TOTAL PAY equals the sum of the rows above it', () {
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: result.rows,
          narration: 'PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      final totalRow = _rowText(sheet, result.rows.length + 1);
      final expected = result.rows.fold<double>(0, (s, r) => s + r.netPayable);

      expect(totalRow.first, 'TOTAL PAY');
      expect(double.parse(totalRow[1]!), closeTo(expected, 0.01));
    });

    test('honours a filtered subset of rows', () {
      final subset = result.rows.where((r) => r.workerName == 'Ada').toList();
      final sheet = _readSheet(
        PayrollExportService.buildBankSheet(
          rows: subset,
          narration: 'PAYROLL',
          weekLabel: 'Week 31',
        ),
      );

      expect(_rowText(sheet, 1)[2], 'Ada B.');
      // Header + one worker + totals.
      expect(_rowText(sheet, 2).first, 'TOTAL PAY');
      expect(
        double.parse(_rowText(sheet, 2)[1]!),
        closeTo(subset.single.netPayable, 0.01),
      );
    });
  });
}
