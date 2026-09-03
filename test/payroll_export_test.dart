import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_export_service.dart';

PayrollCalculationResult _sampleResult(int workerCount) {
  final employees = [
    for (var i = 0; i < workerCount; i++)
      PayrollEmployeeInput(
        workerId: 'w$i',
        workerName: 'Worker $i',
        actualHours: 12.5 + i * 3.4,
        accountName: 'Worker $i Account',
        accountNumber: '012345678$i',
        bankName: 'Bank $i',
      ),
  ];

  return PayrollCalculator.calculate(
    employees: employees,
    input: const PayrollInput(
      exchangeRate: 1375,
      salaryPoolUsd: 1548.87,
      totalUnclearedHours: 20,
    ),
  );
}

/// Splits one CSV line into fields, honouring RFC-4180 quoting so that values
/// containing commas (money, week labels) count as a single field.
List<String> _splitCsvLine(String line) {
  final fields = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') {
      final isEscapedQuote =
          inQuotes && i + 1 < line.length && line[i + 1] == '"';
      if (isEscapedQuote) {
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

/// Counts `/Type/Page` markers in the raw PDF bytes.
int _pageCount(List<int> bytes) {
  final text = String.fromCharCodes(bytes);
  return RegExp(r'/Type\s*/Page[^s]').allMatches(text).length;
}

void main() {
  // buildPdf loads the logo through rootBundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PayrollExportService — PDF', () {
    test('a small payroll stays compact and paginates cleanly', () async {
      final bytes = await PayrollExportService.buildPdf(
        result: _sampleResult(3),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
        adminName: 'Administrator',
      );

      expect(_pageCount(bytes), lessThanOrEqualTo(2));
    });

    test('a large payroll still paginates rather than overflowing', () async {
      final bytes = await PayrollExportService.buildPdf(
        result: _sampleResult(90),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
        adminName: 'Administrator',
      );

      final pages = _pageCount(bytes);
      expect(pages, greaterThan(1));
      expect(pages, lessThan(8));
    });
  });

  group('PayrollExportService — CSV', () {
    test('emits a header, one line per worker, and a totals row', () {
      final result = _sampleResult(4);
      final csv = PayrollExportService.buildCsv(
        result: result,
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
      );

      expect(csv, contains('Employee'));
      expect(csv, contains('Fixed Lost Hours'));
      expect(csv, contains('Excluded from Lost Hours'));
      expect(csv, contains('Removed Accounts (Lost Hours)'));
      expect(csv, contains('Gross Salary'));
      expect(csv, contains('Deduction Fee'));
      // The sheet sits beside the account numbers and drives the transfers,
      // so the amount actually payable has to be on it.
      expect(csv, contains('Net Payable'));
      expect(csv, contains('TOTALS'));
      expect(csv, contains('Payroll Summary'));
      for (final row in result.rows) {
        expect(csv, contains(row.workerName));
      }
    });

    test("includes each worker's bank details", () {
      final result = _sampleResult(3);
      final csv = PayrollExportService.buildCsv(
        result: result,
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
      );

      expect(csv, contains('Account Name'));
      expect(csv, contains('Account Number'));
      expect(csv, contains('Bank'));
      for (final row in result.rows) {
        expect(csv, contains(row.accountNumber));
        expect(csv, contains(row.bankName));
      }
    });

    test('every body row lines up under the headers', () {
      final result = _sampleResult(3);
      final csv = PayrollExportService.buildCsv(
        result: result,
        weekLabel: 'Week',
      );

      final lines = csv
          .trim()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      final columns = _splitCsvLine(
        lines.firstWhere((l) => l.startsWith('Employee')),
      ).length;

      // Money is formatted with thousands separators, so these cells are
      // quoted — a naive comma split would miscount them.
      final totals = _splitCsvLine(
        lines.firstWhere((l) => l.startsWith('TOTALS')),
      );
      expect(
        totals.length,
        columns,
        reason:
            'a misaligned totals row puts every figure under the wrong header',
      );

      for (final row in result.rows) {
        final line = lines.firstWhere((l) => l.startsWith(row.workerName));
        expect(_splitCsvLine(line).length, columns);
      }
    });

    test('quotes values containing commas', () {
      final csv = PayrollExportService.buildCsv(
        result: _sampleResult(2),
        weekLabel: 'Week, with comma',
      );
      expect(csv, contains('"Week, with comma"'));
    });
  });

  group('PayrollExportService — Excel', () {
    test('produces a non-empty xlsx workbook', () {
      final bytes = PayrollExportService.buildExcel(
        result: _sampleResult(5),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
      );
      expect(bytes.length, greaterThan(0));
      // xlsx is a zip archive — check the magic number.
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
    });
  });
}
