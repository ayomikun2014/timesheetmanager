import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' hide Border;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/payroll_models.dart';
import '../utils/payroll_format.dart';
import 'file_download_stub.dart'
    if (dart.library.js_interop) 'file_download_web.dart';

/// Turns a payroll run into the artefacts an admin actually needs to hand out:
/// CSV, Excel, PDF and a print view.
///
/// Kept free of widgets so the same output can be produced from anywhere.
class PayrollExportService {
  const PayrollExportService._();

  /// Column titles for the employee table.
  ///
  /// Gross, fee and net are all present on purpose. This sheet sits next to
  /// the account numbers and is what an admin hands to the bank, so the
  /// to be on it explicitly, and has to agree with the payslip.
  static const List<String> _headers = [
    'Employee',
    'Actual Hours',
    'Fixed Lost Hours',
    'Excluded from Lost Hours',
    'Removed Accounts (Lost Hours)',
    'Eligible Basis Hours',
    'Allocated Lost Hours',
    'Total Lost Hours',
    'Net Hours',
    'Gross Salary',
    'Deduction Fee',
    'Net Payable',
    'Account Name',
    'Account Number',
    'Bank',
  ];

  static List<String> _rowCells(
    PayrollEmployeeResult r,
    PayrollCalculationResult result,
  ) {
    final input = result.input;
    final employees = result.employees;
    final isExcluded = input?.excludedWorkerIds.contains(r.workerId) ?? false;
    final removedList = input?.removedAccounts[r.workerId];

    PayrollEmployeeInput? empInput;
    if (employees != null) {
      for (final e in employees) {
        if (e.workerId == r.workerId) {
          empInput = e;
          break;
        }
      }
    }

    String removedStr = 'None';
    if (removedList != null && removedList.isNotEmpty) {
      final formatted = <String>[];
      for (final acc in removedList) {
        final h = empInput?.accountHours[acc] ?? 0.0;
        formatted.add('$acc (${PayrollFormat.hours(h)}h)');
      }
      removedStr = formatted.join('; ');
    }

    final eligibleHours = empInput?.eligibleHours(removedList) ?? r.actualHours;

    return [
      r.workerName,
      PayrollFormat.hours(r.actualHours),
      PayrollFormat.hours(r.fixedLostHours),
      isExcluded ? 'Yes' : 'No',
      removedStr,
      PayrollFormat.hours(eligibleHours),
      PayrollFormat.hours(r.allocatedLostHours),
      PayrollFormat.hours(r.totalLostHours),
      PayrollFormat.hours(r.netHours),
      PayrollFormat.nairaPlain(r.salary),
      PayrollFormat.nairaPlain(r.deductionFee),
      PayrollFormat.nairaPlain(r.netPayable),
      r.accountName,
      r.accountNumber,
      r.bankName,
    ];
  }

  /// Column totals derived from the rows actually written to the sheet.
  static _ExportTotals _totalsOf(
    List<PayrollEmployeeResult> rows,
    PayrollCalculationResult result,
  ) => _ExportTotals.from(rows, result);

  static String _safeFilePart(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');

  // ── CSV ───────────────────────────────────────────────────────────────────

  /// Builds an RFC-4180 style CSV, including a totals row and a settings block.
  static String buildCsv({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
  }) {
    final exported = rows ?? result.rows;

    String escape(String value) {
      final needsQuotes =
          value.contains(',') || value.contains('"') || value.contains('\n');
      final escaped = value.replaceAll('"', '""');
      return needsQuotes ? '"$escaped"' : escaped;
    }

    String line(List<String> cells) => cells.map(escape).join(',');

    final summary = result.summary;
    final buffer = StringBuffer()
      ..writeln(line(['Payroll Distribution']))
      ..writeln(line(['Week', weekLabel]))
      ..writeln(line(['Generated', PayrollFormat.dateTime(DateTime.now())]))
      ..writeln(
        line(['Exchange Rate', summary.exchangeRate.toStringAsFixed(2)]),
      )
      ..writeln(line(['Payroll Mode', summary.calculationMode.label]))
      ..writeln(
        line([
          summary.isTotalAmountMode
              ? 'Total Amount (USD)'
              : 'Salary Pool (USD)',
          summary.salaryPoolUsd.toStringAsFixed(2),
        ]),
      )
      ..writeln(
        line([
          summary.isTotalAmountMode
              ? 'Total Amount (NGN)'
              : 'Salary Pool (NGN)',
          PayrollFormat.nairaPlain(summary.salaryPoolNgn),
        ]),
      )
      ..writeln(
        line([
          'Total Uncleared Hours',
          PayrollFormat.hours(summary.totalLostHours),
        ]),
      )
      ..writeln()
      ..writeln(line(_headers));

    for (final row in exported) {
      buffer.writeln(line(_rowCells(row, result)));
    }

    final totals = _totalsOf(exported, result);

    buffer
      ..writeln()
      ..writeln(
        line([
          'TOTALS',
          PayrollFormat.hours(totals.actualHours),
          PayrollFormat.hours(totals.fixedLostHours),
          '',
          '',
          PayrollFormat.hours(totals.eligibleHours),
          PayrollFormat.hours(totals.allocatedLostHours),
          PayrollFormat.hours(totals.totalLostHours),
          PayrollFormat.hours(totals.netHours),
          PayrollFormat.nairaPlain(totals.salary),
          PayrollFormat.nairaPlain(totals.deductionFee),
          PayrollFormat.nairaPlain(totals.netPayable),
          '',
          '',
          '',
        ]),
      )
      ..writeln()
      ..writeln(line(['Payroll Summary']))
      ..writeln(line(['Metric', 'Value']))
      ..writeln(line(['Total Workers', '${summary.totalWorkers}']))
      ..writeln(
        line(['Salary Pool (USD)', summary.salaryPoolUsd.toStringAsFixed(2)]),
      )
      ..writeln(
        line(['Exchange Rate', summary.exchangeRate.toStringAsFixed(2)]),
      )
      ..writeln(
        line([
          'Salary Pool (NGN)',
          PayrollFormat.nairaPlain(summary.salaryPoolNgn),
        ]),
      )
      ..writeln(
        line([
          'Total Worked Hours',
          PayrollFormat.hours(summary.totalActualHours),
        ]),
      )
      ..writeln(
        line([
          'Total Uncleared Hours',
          PayrollFormat.hours(
            result.input?.totalUnclearedHours ?? summary.totalLostHours,
          ),
        ]),
      )
      ..writeln(
        line([
          'Total Fixed Lost Hours',
          PayrollFormat.hours(summary.totalFixedLostHours),
        ]),
      )
      ..writeln(
        line([
          'Remaining Lost Hours',
          PayrollFormat.hours(summary.remainingLostHours),
        ]),
      )
      ..writeln(
        line(['Total Lost Hours', PayrollFormat.hours(summary.totalLostHours)]),
      )
      ..writeln(
        line([
          'Total Net Paid Hours',
          PayrollFormat.hours(summary.totalNetHours),
        ]),
      )
      ..writeln(
        line([
          'Total Gross Salary',
          PayrollFormat.nairaPlain(summary.totalAllocatedSalary),
        ]),
      )
      ..writeln(
        line([
          'Total Deduction Fees',
          PayrollFormat.nairaPlain(totals.deductionFee),
        ]),
      )
      ..writeln(
        line([
          'Total Net Payable',
          PayrollFormat.nairaPlain(totals.netPayable),
        ]),
      );

    return buffer.toString();
  }

  static Future<bool> exportCsv({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
  }) async {
    final csv = buildCsv(result: result, rows: rows, weekLabel: weekLabel);
    // Prefix a UTF-8 BOM so Excel opens accented names and ₦ correctly.
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
    return downloadBytes(
      bytes,
      'payroll_${_safeFilePart(weekLabel)}.csv',
      'text/csv;charset=utf-8',
    );
  }

  // ── Bank sheet ────────────────────────────────────────────────────────────

  /// The five columns a bank actually needs to run the transfers.
  static const List<String> _bankSheetHeaders = [
    'Payment Narration',
    'Net Payable',
    'Account Name',
    'Account Number',
    'Bank',
  ];

  /// A transfer instruction sheet: narration, amount, and where it goes.
  ///
  /// Deliberately separate from the detailed export rather than a variant of
  /// it. Hours, lost-hours and gross figures are working notes — putting them
  /// in front of whoever keys in the transfers only invites the wrong number
  /// being paid. The amount here is **Net Payable**, the figure that matches
  /// the payslip.
  ///
  /// [narration] is the reference the recipient sees on their statement; it
  /// appears only on this sheet, never in the on-screen payroll table.
  static Uint8List buildBankSheet({
    required List<PayrollEmployeeResult> rows,
    required String narration,
    required String weekLabel,
  }) {
    final workbook = Excel.createExcel();
    final sheetName = workbook.getDefaultSheet() ?? 'Sheet1';
    final sheet = workbook[sheetName];

    var rowIndex = 0;
    void writeRow(List<CellValue?> cells, {CellStyle? style}) {
      for (var col = 0; col < cells.length; col++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
        );
        cell.value = cells[col];
        if (style != null) cell.cellStyle = style;
      }
      rowIndex++;
    }

    final headerStyle = CellStyle(bold: true);
    final totalStyle = CellStyle(bold: true);

    writeRow(
      _bankSheetHeaders.map((h) => TextCellValue(h)).toList(),
      style: headerStyle,
    );

    for (final row in rows) {
      writeRow([
        TextCellValue(narration),
        // Numeric, not text, so the sheet can be summed and checked.
        DoubleCellValue(_round2(row.netPayable)),
        TextCellValue(row.accountName),
        // Text: account numbers have leading zeros that a numeric cell eats.
        TextCellValue(row.accountNumber),
        TextCellValue(row.bankName),
      ]);
    }

    final totalPay = rows.fold<double>(0.0, (sum, r) => sum + r.netPayable);

    writeRow([
      TextCellValue('TOTAL PAY'),
      DoubleCellValue(_round2(totalPay)),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
    ], style: totalStyle);

    final encoded = workbook.encode();
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static Future<bool> exportBankSheet({
    required List<PayrollEmployeeResult> rows,
    required String narration,
    required String weekLabel,
  }) async {
    final bytes = buildBankSheet(
      rows: rows,
      narration: narration,
      weekLabel: weekLabel,
    );
    return downloadBytes(
      bytes,
      'bank_sheet_${_safeFilePart(weekLabel)}.xlsx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  // ── Excel ─────────────────────────────────────────────────────────────────

  /// Builds a real .xlsx workbook with numeric cells (not text), so totals can
  /// be re-derived in the spreadsheet.
  static Uint8List buildExcel({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
  }) {
    final exported = rows ?? result.rows;
    final excelTotals = _totalsOf(exported, result);
    final workbook = Excel.createExcel();
    final sheetName = 'Payroll';
    final sheet = workbook[sheetName];

    // Excel starts life with a default sheet we do not want.
    for (final name in workbook.tables.keys.toList()) {
      if (name != sheetName) workbook.delete(name);
    }

    final summary = result.summary;
    final titleStyle = CellStyle(bold: true, fontSize: 14);
    final headerStyle = CellStyle(
      bold: true,
      backgroundColorHex: ExcelColor.fromHexString('#4F46E5'),
      fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
    );
    final totalStyle = CellStyle(bold: true);

    var rowIndex = 0;

    void writeRow(List<CellValue?> cells, {CellStyle? style}) {
      for (var col = 0; col < cells.length; col++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
        );
        cell.value = cells[col];
        if (style != null) cell.cellStyle = style;
      }
      rowIndex++;
    }

    writeRow([TextCellValue('Payroll Distribution')], style: titleStyle);
    writeRow([TextCellValue('Week'), TextCellValue(weekLabel)]);
    writeRow([
      TextCellValue('Generated'),
      TextCellValue(PayrollFormat.dateTime(DateTime.now())),
    ]);
    writeRow([
      TextCellValue('Exchange Rate'),
      DoubleCellValue(summary.exchangeRate),
    ]);
    writeRow([
      TextCellValue('Payroll Mode'),
      TextCellValue(summary.calculationMode.label),
    ]);
    writeRow([
      TextCellValue(
        summary.isTotalAmountMode ? 'Total Amount (USD)' : 'Salary Pool (USD)',
      ),
      DoubleCellValue(summary.salaryPoolUsd),
    ]);
    writeRow([
      TextCellValue(
        summary.isTotalAmountMode ? 'Total Amount (NGN)' : 'Salary Pool (NGN)',
      ),
      DoubleCellValue(summary.salaryPoolNgn),
    ]);
    if (summary.isTotalAmountMode) {
      writeRow([
        TextCellValue('Hourly Value'),
        DoubleCellValue(summary.hourlyValue),
      ]);
      writeRow([
        TextCellValue('Lost Hour Value'),
        DoubleCellValue(summary.lostHourValue),
      ]);
      writeRow([
        TextCellValue('Payroll Amount'),
        DoubleCellValue(summary.payrollPoolNgn),
      ]);
    }
    writeRow([]);

    writeRow(
      _headers.map((h) => TextCellValue(h)).toList(),
      style: headerStyle,
    );

    final input = result.input;
    final employees = result.employees;

    for (final row in exported) {
      final isExcluded =
          input?.excludedWorkerIds.contains(row.workerId) ?? false;
      final removedList = input?.removedAccounts[row.workerId];

      PayrollEmployeeInput? empInput;
      if (employees != null) {
        for (final e in employees) {
          if (e.workerId == row.workerId) {
            empInput = e;
            break;
          }
        }
      }

      String removedStr = 'None';
      if (removedList != null && removedList.isNotEmpty) {
        final formatted = <String>[];
        for (final acc in removedList) {
          final h = empInput?.accountHours[acc] ?? 0.0;
          formatted.add('$acc (${PayrollFormat.hours(h)}h)');
        }
        removedStr = formatted.join('; ');
      }

      final eligibleHours =
          empInput?.eligibleHours(removedList) ?? row.actualHours;

      writeRow([
        TextCellValue(row.workerName),
        DoubleCellValue(_round2(row.actualHours)),
        DoubleCellValue(_round2(row.fixedLostHours)),
        TextCellValue(isExcluded ? 'Yes' : 'No'),
        TextCellValue(removedStr),
        DoubleCellValue(_round2(eligibleHours)),
        DoubleCellValue(_round2(row.allocatedLostHours)),
        DoubleCellValue(_round2(row.totalLostHours)),
        DoubleCellValue(_round2(row.netHours)),
        DoubleCellValue(row.salary),
        DoubleCellValue(row.deductionFee),
        DoubleCellValue(row.netPayable),
        TextCellValue(row.accountName),
        TextCellValue(row.accountNumber),
        TextCellValue(row.bankName),
      ]);
    }

    writeRow([
      TextCellValue('TOTALS'),
      DoubleCellValue(_round2(excelTotals.actualHours)),
      DoubleCellValue(_round2(excelTotals.fixedLostHours)),
      TextCellValue(''),
      TextCellValue(''),
      DoubleCellValue(_round2(excelTotals.eligibleHours)),
      DoubleCellValue(_round2(excelTotals.allocatedLostHours)),
      DoubleCellValue(_round2(excelTotals.totalLostHours)),
      DoubleCellValue(_round2(excelTotals.netHours)),
      DoubleCellValue(excelTotals.salary),
      DoubleCellValue(_round2(excelTotals.deductionFee)),
      DoubleCellValue(_round2(excelTotals.netPayable)),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
    ], style: totalStyle);

    // End-of-file Payroll Summary block
    final uncleared = input?.totalUnclearedHours ?? summary.totalLostHours;

    writeRow([]);
    writeRow([]);
    writeRow([TextCellValue('Payroll Summary')], style: titleStyle);
    writeRow([
      TextCellValue('Metric'),
      TextCellValue('Value'),
    ], style: headerStyle);
    writeRow([
      TextCellValue('Total Workers'),
      IntCellValue(summary.totalWorkers),
    ]);
    writeRow([
      TextCellValue('Salary Pool (USD)'),
      DoubleCellValue(summary.salaryPoolUsd),
    ]);
    writeRow([
      TextCellValue('Exchange Rate'),
      DoubleCellValue(summary.exchangeRate),
    ]);
    writeRow([
      TextCellValue('Salary Pool (NGN)'),
      DoubleCellValue(summary.salaryPoolNgn),
    ]);
    writeRow([
      TextCellValue('Total Worked Hours'),
      DoubleCellValue(_round2(summary.totalActualHours)),
    ]);
    writeRow([
      TextCellValue('Total Uncleared Hours'),
      DoubleCellValue(_round2(uncleared)),
    ]);
    writeRow([
      TextCellValue('Total Fixed Lost Hours'),
      DoubleCellValue(_round2(summary.totalFixedLostHours)),
    ]);
    writeRow([
      TextCellValue('Remaining Lost Hours'),
      DoubleCellValue(_round2(summary.remainingLostHours)),
    ]);
    writeRow([
      TextCellValue('Total Lost Hours'),
      DoubleCellValue(_round2(summary.totalLostHours)),
    ]);
    writeRow([
      TextCellValue('Total Paid Net Hours'),
      DoubleCellValue(_round2(summary.totalNetHours)),
    ]);
    writeRow([
      TextCellValue('Total Gross Salary'),
      DoubleCellValue(summary.totalAllocatedSalary),
    ]);
    writeRow([
      TextCellValue('Total Deduction Fees'),
      DoubleCellValue(_round2(excelTotals.deductionFee)),
    ]);
    writeRow([
      TextCellValue('Total Net Payable'),
      DoubleCellValue(_round2(excelTotals.netPayable)),
    ]);

    final encoded = workbook.encode();
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static Future<bool> exportExcel({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
  }) async {
    final bytes = buildExcel(result: result, rows: rows, weekLabel: weekLabel);
    return downloadBytes(
      bytes,
      'payroll_${_safeFilePart(weekLabel)}.xlsx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  static double _round2(double value) {
    if (!value.isFinite) return 0.0;
    return (value * 100).roundToDouble() / 100;
  }

  // ── PDF ───────────────────────────────────────────────────────────────────

  /// PDF's built-in Helvetica is Latin-1 only, so the Naira sign, em dash and
  /// middot silently drop out of the output. Roboto covers all three.
  static Future<pw.ThemeData?> _loadTheme() async {
    try {
      final regular = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final bold = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(regular),
        bold: pw.Font.ttf(bold),
      );
    } catch (_) {
      // Fall back to the built-in fonts rather than failing the export.
      return null;
    }
  }

  static Future<Uint8List?> _loadLogo() async {
    try {
      final data = await rootBundle.load('assets/logo/app_logo.png');
      return data.buffer.asUint8List();
    } catch (_) {
      // A missing logo should never block a payroll export.
      return null;
    }
  }

  /// Renders a print-ready payroll report.
  static Future<Uint8List> buildPdf({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
    required String adminName,
    String companyName = 'Time Sheet Manager',
  }) async {
    final exported = rows ?? result.rows;
    final pdfTotals = _totalsOf(exported, result);
    final theme = await _loadTheme();
    final doc = pw.Document(
      title: 'Payroll, $weekLabel',
      author: adminName,
      theme: theme,
    );
    final logoBytes = await _loadLogo();
    final logo = logoBytes == null ? null : pw.MemoryImage(logoBytes);
    final summary = result.summary;
    final generatedAt = DateTime.now();

    const brand = PdfColor.fromInt(0xFF4F46E5);
    const ink = PdfColor.fromInt(0xFF0F172A);
    const muted = PdfColor.fromInt(0xFF64748B);
    const hairline = PdfColor.fromInt(0xFFE7EAF3);
    const zebra = PdfColor.fromInt(0xFFF8FAFC);

    // Two rows of five: (label, value).
    final summaryRows = <List<(String, String)>>[
      [
        ('Total Workers', '${summary.totalWorkers}'),
        ('Total Actual Hours', PayrollFormat.hours(summary.totalActualHours)),
        ('Fixed Lost Hours', PayrollFormat.hours(summary.totalFixedLostHours)),
        (
          'Remaining Lost Hours',
          PayrollFormat.hours(summary.remainingLostHours),
        ),
        ('Total Lost Hours', PayrollFormat.hours(summary.totalLostHours)),
      ],
      // The money row depends on the mode: Total Amount shows the deduction
      // trail so the report explains the gap between what was budgeted and
      // what was paid.
      if (summary.isTotalAmountMode)
        [
          ('Total Net Hours', PayrollFormat.hours(summary.totalNetHours)),
          ('Total Amount', PayrollFormat.naira(summary.salaryPoolNgn)),
          ('Hourly Value', PayrollFormat.naira(summary.hourlyValue)),
          ('Lost Hour Value', PayrollFormat.naira(summary.lostHourValue)),
          ('Payroll Amount', PayrollFormat.naira(summary.payrollPoolNgn)),
          (
            'Total Allocated',
            PayrollFormat.naira(summary.totalAllocatedSalary),
          ),
        ]
      else
        [
          ('Total Net Hours', PayrollFormat.hours(summary.totalNetHours)),
          ('Salary Pool (USD)', summary.salaryPoolUsd.toStringAsFixed(2)),
          ('Exchange Rate', PayrollFormat.rate(summary.exchangeRate)),
          ('Salary Pool (NGN)', PayrollFormat.naira(summary.salaryPoolNgn)),
          (
            'Total Allocated',
            PayrollFormat.naira(summary.totalAllocatedSalary),
          ),
        ],
    ];

    pw.Widget summaryTile(String label, String value) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: zebra,
          borderRadius: pw.BorderRadius.circular(6),
          border: pw.Border.all(color: hairline),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label.toUpperCase(),
              style: const pw.TextStyle(fontSize: 6.5, color: muted),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: ink,
              ),
            ),
          ],
        ),
      );
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 36),
        header: (context) {
          if (context.pageNumber > 1) return pw.SizedBox();
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (logo != null) ...[
                    pw.Container(width: 34, height: 34, child: pw.Image(logo)),
                    pw.SizedBox(width: 10),
                  ],
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          companyName,
                          style: pw.TextStyle(
                            fontSize: 15,
                            fontWeight: pw.FontWeight.bold,
                            color: ink,
                          ),
                        ),
                        pw.Text(
                          'Payroll Distribution Report',
                          style: const pw.TextStyle(fontSize: 9, color: brand),
                        ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        weekLabel,
                        style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                          color: ink,
                        ),
                      ),
                      pw.Text(
                        'Generated ${PayrollFormat.dateTime(generatedAt)}',
                        style: const pw.TextStyle(fontSize: 7.5, color: muted),
                      ),
                      pw.Text(
                        'By $adminName',
                        style: const pw.TextStyle(fontSize: 7.5, color: muted),
                      ),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 10),
              pw.Divider(color: hairline, thickness: 1),
              pw.SizedBox(height: 8),
            ],
          );
        },
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              '$companyName · Payroll $weekLabel',
              style: const pw.TextStyle(fontSize: 7, color: muted),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 7, color: muted),
            ),
          ],
        ),
        build: (context) => [
          // Summary tiles.
          //
          // Laid out as explicit Rows rather than a GridView: inside a
          // MultiPage a GridView stretches to the full remaining height, which
          // pushed the table onto its own page.
          for (final row in summaryRows) ...[
            pw.Row(
              // Not `stretch` — that leaves the row's height unbounded inside
              // a MultiPage and blows up the layout.
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < row.length; i++) ...[
                  pw.Expanded(child: summaryTile(row[i].$1, row[i].$2)),
                  if (i != row.length - 1) pw.SizedBox(width: 6),
                ],
              ],
            ),
            pw.SizedBox(height: 6),
          ],
          pw.SizedBox(height: 8),

          // Employee table
          pw.TableHelper.fromTextArray(
            headers: _headers,
            data: exported.map((r) => _rowCells(r, result)).toList(),
            border: pw.TableBorder.all(color: hairline, width: 0.5),
            headerStyle: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: brand),
            cellStyle: const pw.TextStyle(fontSize: 7.5, color: ink),
            oddRowDecoration: const pw.BoxDecoration(color: zebra),
            cellHeight: 16,
            headerAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.center,
              4: pw.Alignment.centerLeft,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.centerRight,
              9: pw.Alignment.centerRight,
              10: pw.Alignment.centerRight,
              11: pw.Alignment.centerRight,
              12: pw.Alignment.centerLeft,
              13: pw.Alignment.centerLeft,
              14: pw.Alignment.centerLeft,
            },
          ),

          // Totals strip
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 8),
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: zebra,
              border: pw.Border.all(color: hairline),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'TOTALS: ${exported.length} '
                  '${exported.length == 1 ? 'worker' : 'workers'} · '
                  '${PayrollFormat.hours(pdfTotals.netHours)} net hours · '
                  'net payable',
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: ink,
                  ),
                ),
                pw.Text(
                  PayrollFormat.naira(pdfTotals.netPayable),
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: brand,
                  ),
                ),
              ],
            ),
          ),

          // End-of-file Payroll Summary block
          pw.SizedBox(height: 14),
          pw.Text(
            'Payroll Summary',
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: ink,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Metric', 'Value'],
            data: [
              ['Total Workers', '${summary.totalWorkers}'],
              ['Salary Pool (USD)', summary.salaryPoolUsd.toStringAsFixed(2)],
              ['Exchange Rate', PayrollFormat.rate(summary.exchangeRate)],
              ['Salary Pool (NGN)', PayrollFormat.naira(summary.salaryPoolNgn)],
              [
                'Total Worked Hours',
                PayrollFormat.hours(summary.totalActualHours),
              ],
              [
                'Total Uncleared Hours',
                PayrollFormat.hours(
                  result.input?.totalUnclearedHours ?? summary.totalLostHours,
                ),
              ],
              [
                'Total Fixed Lost Hours',
                PayrollFormat.hours(summary.totalFixedLostHours),
              ],
              [
                'Remaining Lost Hours',
                PayrollFormat.hours(summary.remainingLostHours),
              ],
              ['Total Lost Hours', PayrollFormat.hours(summary.totalLostHours)],
              [
                'Total Net Paid Hours',
                PayrollFormat.hours(summary.totalNetHours),
              ],
              [
                'Total Gross Salary',
                PayrollFormat.naira(summary.totalAllocatedSalary),
              ],
              [
                'Total Deduction Fees',
                PayrollFormat.naira(pdfTotals.deductionFee),
              ],
              ['Total Net Payable', PayrollFormat.naira(pdfTotals.netPayable)],
            ],
            border: pw.TableBorder.all(color: hairline, width: 0.5),
            headerStyle: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: brand),
            cellStyle: const pw.TextStyle(fontSize: 7.5, color: ink),
            oddRowDecoration: const pw.BoxDecoration(color: zebra),
            cellHeight: 14,
            headerAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
            },
          ),

          // Signature area
          pw.SizedBox(height: 32),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              for (final role in const [
                'Prepared By',
                'Reviewed By',
                'Approved By',
              ])
                pw.Container(
                  width: 200,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(
                        height: 0.8,
                        color: const PdfColor.fromInt(0xFF94A3B8),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        role,
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                          color: ink,
                        ),
                      ),
                      pw.Text(
                        'Name · Signature · Date',
                        style: const pw.TextStyle(fontSize: 6.5, color: muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }

  /// Downloads the report as a PDF file.
  static Future<bool> exportPdf({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
    required String adminName,
    String companyName = 'Time Sheet Manager',
  }) async {
    final bytes = await buildPdf(
      result: result,
      rows: rows,
      weekLabel: weekLabel,
      adminName: adminName,
      companyName: companyName,
    );
    final handled = await downloadBytes(
      bytes,
      'payroll_${_safeFilePart(weekLabel)}.pdf',
      'application/pdf',
    );
    if (handled) return true;

    // Non-web platforms get the native share sheet instead.
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'payroll_${_safeFilePart(weekLabel)}.pdf',
    );
    return true;
  }

  /// Opens the platform print dialog on the same report.
  static Future<void> printReport({
    required PayrollCalculationResult result,
    List<PayrollEmployeeResult>? rows,
    required String weekLabel,
    required String adminName,
    String companyName = 'Time Sheet Manager',
  }) async {
    await Printing.layoutPdf(
      name: 'Payroll, $weekLabel',
      onLayout: (format) => buildPdf(
        result: result,
        rows: rows,
        weekLabel: weekLabel,
        adminName: adminName,
        companyName: companyName,
      ),
    );
  }
}

/// Column totals for exactly the rows written to an export.
class _ExportTotals {
  final double actualHours;
  final double fixedLostHours;
  final double eligibleHours;
  final double allocatedLostHours;
  final double totalLostHours;
  final double netHours;
  final double salary;
  final double deductionFee;
  final double netPayable;

  const _ExportTotals({
    required this.actualHours,
    required this.fixedLostHours,
    required this.eligibleHours,
    required this.allocatedLostHours,
    required this.totalLostHours,
    required this.netHours,
    required this.salary,
    required this.deductionFee,
    required this.netPayable,
  });

  factory _ExportTotals.from(
    List<PayrollEmployeeResult> rows,
    PayrollCalculationResult result,
  ) {
    var actual = 0.0,
        fixedLost = 0.0,
        eligible = 0.0,
        allocatedLost = 0.0,
        totalLost = 0.0,
        net = 0.0,
        salary = 0.0,
        fee = 0.0,
        payable = 0.0;

    final employees = result.employees;
    final input = result.input;

    for (final r in rows) {
      actual += r.actualHours;
      fixedLost += r.fixedLostHours;

      PayrollEmployeeInput? empInput;
      if (employees != null) {
        for (final e in employees) {
          if (e.workerId == r.workerId) {
            empInput = e;
            break;
          }
        }
      }
      final removedList = input?.removedAccounts[r.workerId];
      eligible += empInput?.eligibleHours(removedList) ?? r.actualHours;

      allocatedLost += r.allocatedLostHours;
      totalLost += r.totalLostHours;
      net += r.netHours;
      salary += r.salary;
      fee += r.deductionFee;
      payable += r.netPayable;
    }

    return _ExportTotals(
      actualHours: actual,
      fixedLostHours: fixedLost,
      eligibleHours: eligible,
      allocatedLostHours: allocatedLost,
      totalLostHours: totalLost,
      netHours: net,
      salary: salary,
      deductionFee: fee,
      netPayable: payable,
    );
  }
}
