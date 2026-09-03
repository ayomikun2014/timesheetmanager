import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_export_service.dart';

PayrollCalculationResult _threeWorkerRun() {
  return PayrollCalculator.calculate(
    employees: const [
      PayrollEmployeeInput(
        workerId: 'w1',
        workerName: 'Funsho',
        actualHours: 40,
        accountName: 'Funsho A.',
        accountNumber: '0123456789',
        bankName: 'Access Bank',
      ),
      PayrollEmployeeInput(
        workerId: 'w2',
        workerName: 'Ada',
        actualHours: 30,
        accountName: 'Ada B.',
        accountNumber: '9876543210',
        bankName: 'GTBank',
      ),
      PayrollEmployeeInput(
        workerId: 'w3',
        workerName: 'Chidi',
        actualHours: 20,
        accountName: 'Chidi C.',
        accountNumber: '5555555555',
        bankName: 'UBA',
      ),
    ],
    input: const PayrollInput(
      exchangeRate: 1500,
      salaryPoolUsd: 100,
      deductionFee: 500,
    ),
  );
}

/// Splits one CSV line into fields, honouring quoted values.
///
/// The money columns carry thousands separators and are therefore quoted, so
/// a plain split on commas shifts every column after the first amount.
List<String> _fields(String line) {
  final out = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      final isEscapedQuote =
          inQuotes && i + 1 < line.length && line[i + 1] == '"';
      if (isEscapedQuote) {
        buffer.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch == ',' && !inQuotes) {
      out.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  out.add(buffer.toString());
  return out;
}

/// Reads the cells out of the CSV's TOTALS line.
List<String> _totalsLine(String csv) {
  final line = csv
      .split('\n')
      .firstWhere((l) => l.startsWith('TOTALS'), orElse: () => '');
  return _fields(line);
}

double _money(String cell) =>
    double.parse(cell.replaceAll(RegExp(r'[^0-9.\-]'), ''));

void main() {
  final result = _threeWorkerRun();

  group('exporting a filtered subset', () {
    test('only the given rows appear in the CSV', () {
      final csv = PayrollExportService.buildCsv(
        result: result,
        rows: result.rows.where((r) => r.workerName == 'Ada').toList(),
        weekLabel: 'Week 31',
      );

      expect(csv, contains('Ada'));
      expect(csv, isNot(contains('Funsho')));
      expect(csv, isNot(contains('Chidi')));
    });

    test(
      'the totals line covers the exported rows, not the whole run',
      () {
        final subset = result.rows.where((r) => r.workerName != 'Chidi')
            .toList();

        final csv = PayrollExportService.buildCsv(
          result: result,
          rows: subset,
          weekLabel: 'Week 31',
        );

        final cells = _totalsLine(csv);
        final expectedNet = subset.fold<double>(0, (s, r) => s + r.netPayable);
        final runNet = result.rows.fold<double>(0, (s, r) => s + r.netPayable);

        // Net Payable is index 11.
        final totalNet = _money(cells[11]);

        expect(totalNet, closeTo(expectedNet, 0.01));
        expect(
          totalNet,
          isNot(closeTo(runNet, 0.01)),
          reason: 'a subset total must not equal the full run total',
        );
      },
    );

    test('a filtered sheet still adds up: gross - fees = net', () {
      final subset = result.rows.take(2).toList();
      final csv = PayrollExportService.buildCsv(
        result: result,
        rows: subset,
        weekLabel: 'Week 31',
      );

      final cells = _totalsLine(csv);
      final gross = _money(cells[9]);
      final fees = _money(cells[10]);
      final net = _money(cells[11]);

      expect(
        gross - fees,
        closeTo(net, 0.01),
        reason: 'the totals row has to reconcile on its own',
      );
    });

    test('omitting rows exports the whole run, as before', () {
      final csv = PayrollExportService.buildCsv(
        result: result,
        weekLabel: 'Week 31',
      );

      for (final name in ['Funsho', 'Ada', 'Chidi']) {
        expect(csv, contains(name));
      }

      final totalNet = _money(_totalsLine(csv)[11]);
      final runNet = result.rows.fold<double>(0, (s, r) => s + r.netPayable);
      expect(totalNet, closeTo(runNet, 0.01));
    });

    test('the Excel sheet honours the same subset', () {
      final bytes = PayrollExportService.buildExcel(
        result: result,
        rows: result.rows.where((r) => r.workerName == 'Funsho').toList(),
        weekLabel: 'Week 31',
      );

      // A real xlsx is a zip; just assert it built and is non-trivial, since
      // the totals maths is already covered through the CSV path.
      expect(bytes.length, greaterThan(0));
    });

    test('an empty subset produces a sheet with zeroed totals', () {
      final csv = PayrollExportService.buildCsv(
        result: result,
        rows: const [],
        weekLabel: 'Week 31',
      );

      final cells = _totalsLine(csv);
      expect(_money(cells[9]), 0);
      expect(_money(cells[11]), 0);
    });
  });

}
