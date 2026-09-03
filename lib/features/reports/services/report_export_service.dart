import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' hide Border;
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../shared/utils/week_helper.dart';
import '../../payroll/services/file_download_stub.dart'
    if (dart.library.js_interop) '../../payroll/services/file_download_web.dart';
import '../../worker/models/job_submission_model.dart';

/// One worker's line in a weekly timesheet report, plus the submissions
/// behind it so the export can include a daily breakdown.
class ReportRow {
  final String workerName;
  final int totalJobs;
  final int totalMinutes;
  final List<JobSubmissionModel> submissions;

  const ReportRow({
    required this.workerName,
    required this.totalJobs,
    required this.totalMinutes,
    required this.submissions,
  });
}

/// Exports the weekly timesheet report as CSV, Excel, PDF or a print view.
///
/// Hours only — money lives in the Payroll Distribution export.
class ReportExportService {
  const ReportExportService._();

  static final DateFormat _generatedAt = DateFormat('d MMM yyyy, h:mm a');
  static final DateFormat _rowDate = DateFormat('EEE, d MMM yyyy');

  static const List<String> _summaryHeaders = [
    'Worker',
    'Total Jobs',
    'Total Hours',
  ];

  static const List<String> _detailHeaders = [
    'Worker',
    'Date',
    'Account',
    'Project',
    'Jobs',
    'Duration',
  ];

  static String _safeFilePart(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');

  static int _totalJobs(List<ReportRow> rows) =>
      rows.fold(0, (sum, r) => sum + r.totalJobs);

  static int _totalMinutes(List<ReportRow> rows) =>
      rows.fold(0, (sum, r) => sum + r.totalMinutes);

  // ── CSV ───────────────────────────────────────────────────────────────────

  static String buildCsv({
    required List<ReportRow> rows,
    required String weekLabel,
  }) {
    String escape(String value) {
      final needsQuotes =
          value.contains(',') || value.contains('"') || value.contains('\n');
      return needsQuotes ? '"${value.replaceAll('"', '""')}"' : value;
    }

    String line(List<String> cells) => cells.map(escape).join(',');

    final buffer = StringBuffer()
      ..writeln(line(['Weekly Timesheet Report']))
      ..writeln(line(['Week', weekLabel]))
      ..writeln(line(['Generated', _generatedAt.format(DateTime.now())]))
      ..writeln(line(['Workers', '${rows.length}']))
      ..writeln()
      ..writeln(line(_summaryHeaders));

    for (final row in rows) {
      buffer.writeln(
        line([
          row.workerName,
          '${row.totalJobs}',
          WeekHelper.formatMinutes(row.totalMinutes),
        ]),
      );
    }

    buffer
      ..writeln(
        line([
          'TOTALS',
          '${_totalJobs(rows)}',
          WeekHelper.formatMinutes(_totalMinutes(rows)),
        ]),
      )
      ..writeln()
      ..writeln(line(['Daily Breakdown']))
      ..writeln(line(_detailHeaders));

    for (final row in rows) {
      for (final sub in row.submissions) {
        buffer.writeln(
          line([
            row.workerName,
            _rowDate.format(sub.date),
            sub.account,
            sub.project,
            '${sub.jobsCompleted}',
            sub.formattedDuration,
          ]),
        );
      }
    }

    return buffer.toString();
  }

  static Future<bool> exportCsv({
    required List<ReportRow> rows,
    required String weekLabel,
  }) async {
    final csv = buildCsv(rows: rows, weekLabel: weekLabel);
    // UTF-8 BOM so Excel renders accented names correctly.
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
    return downloadBytes(
      bytes,
      'timesheet_report_${_safeFilePart(weekLabel)}.csv',
      'text/csv;charset=utf-8',
    );
  }

  // ── Excel ─────────────────────────────────────────────────────────────────

  static Uint8List buildExcel({
    required List<ReportRow> rows,
    required String weekLabel,
  }) {
    final workbook = Excel.createExcel();
    const summaryName = 'Summary';
    const detailName = 'Daily Breakdown';

    final summary = workbook[summaryName];
    final detail = workbook[detailName];
    for (final name in workbook.tables.keys.toList()) {
      if (name != summaryName && name != detailName) workbook.delete(name);
    }

    final titleStyle = CellStyle(bold: true, fontSize: 14);
    final headerStyle = CellStyle(
      bold: true,
      backgroundColorHex: ExcelColor.fromHexString('#4F46E5'),
      fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
    );
    final totalStyle = CellStyle(bold: true);

    void writeRow(
      Sheet sheet,
      int rowIndex,
      List<CellValue?> cells, {
      CellStyle? style,
    }) {
      for (var col = 0; col < cells.length; col++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
        );
        cell.value = cells[col];
        if (style != null) cell.cellStyle = style;
      }
    }

    var r = 0;
    writeRow(summary, r++, [
      TextCellValue('Weekly Timesheet Report'),
    ], style: titleStyle);
    writeRow(summary, r++, [TextCellValue('Week'), TextCellValue(weekLabel)]);
    writeRow(summary, r++, [
      TextCellValue('Generated'),
      TextCellValue(_generatedAt.format(DateTime.now())),
    ]);
    r++;
    writeRow(
      summary,
      r++,
      _summaryHeaders.map((h) => TextCellValue(h)).toList(),
      style: headerStyle,
    );

    for (final row in rows) {
      writeRow(summary, r++, [
        TextCellValue(row.workerName),
        IntCellValue(row.totalJobs),
        TextCellValue(WeekHelper.formatMinutes(row.totalMinutes)),
      ]);
    }
    writeRow(summary, r++, [
      TextCellValue('TOTALS'),
      IntCellValue(_totalJobs(rows)),
      TextCellValue(WeekHelper.formatMinutes(_totalMinutes(rows))),
    ], style: totalStyle);

    var d = 0;
    writeRow(
      detail,
      d++,
      _detailHeaders.map((h) => TextCellValue(h)).toList(),
      style: headerStyle,
    );
    for (final row in rows) {
      for (final sub in row.submissions) {
        writeRow(detail, d++, [
          TextCellValue(row.workerName),
          TextCellValue(_rowDate.format(sub.date)),
          TextCellValue(sub.account),
          TextCellValue(sub.project),
          IntCellValue(sub.jobsCompleted),
          TextCellValue(sub.formattedDuration),
        ]);
      }
    }

    return Uint8List.fromList(workbook.encode() ?? <int>[]);
  }

  static Future<bool> exportExcel({
    required List<ReportRow> rows,
    required String weekLabel,
  }) async {
    final bytes = buildExcel(rows: rows, weekLabel: weekLabel);
    return downloadBytes(
      bytes,
      'timesheet_report_${_safeFilePart(weekLabel)}.xlsx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  // ── PDF ───────────────────────────────────────────────────────────────────

  /// The built-in Helvetica is Latin-1 only, so anything outside that range
  /// silently vanishes. Roboto covers the symbols this report uses.
  static Future<pw.ThemeData?> _loadTheme() async {
    try {
      final regular = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final bold = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(regular),
        bold: pw.Font.ttf(bold),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _loadLogo() async {
    try {
      final data = await rootBundle.load('assets/logo/app_logo.png');
      return data.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List> buildPdf({
    required List<ReportRow> rows,
    required String weekLabel,
    required String adminName,
    String companyName = 'Time Sheet Manager',
  }) async {
    final theme = await _loadTheme();
    final doc = pw.Document(
      title: 'Timesheet Report, $weekLabel',
      author: adminName,
      theme: theme,
    );
    final logoBytes = await _loadLogo();
    final logo = logoBytes == null ? null : pw.MemoryImage(logoBytes);
    final generatedAt = DateTime.now();

    const brand = PdfColor.fromInt(0xFF4F46E5);
    const ink = PdfColor.fromInt(0xFF0F172A);
    const muted = PdfColor.fromInt(0xFF64748B);
    const hairline = PdfColor.fromInt(0xFFE7EAF3);
    const zebra = PdfColor.fromInt(0xFFF8FAFC);

    pw.Widget tile(String label, String value) => pw.Container(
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
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: ink,
            ),
          ),
        ],
      ),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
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
                    pw.SizedBox(width: 34, height: 34, child: pw.Image(logo)),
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
                          'Weekly Timesheet Report',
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
                        'Generated ${_generatedAt.format(generatedAt)}',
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
              '$companyName · Timesheet $weekLabel',
              style: const pw.TextStyle(fontSize: 7, color: muted),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 7, color: muted),
            ),
          ],
        ),
        build: (context) => [
          // Plain Rows, not a GridView — a GridView stretches to fill the page
          // inside a MultiPage and pushes everything else to page 2.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(child: tile('Workers', '${rows.length}')),
              pw.SizedBox(width: 6),
              pw.Expanded(child: tile('Total Jobs', '${_totalJobs(rows)}')),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: tile(
                  'Total Hours',
                  WeekHelper.formatMinutes(_totalMinutes(rows)),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 14),

          pw.Text(
            'Worker Summary',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: ink,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: _summaryHeaders,
            data: [
              for (final row in rows)
                [
                  row.workerName,
                  '${row.totalJobs}',
                  WeekHelper.formatMinutes(row.totalMinutes),
                ],
              [
                'TOTALS',
                '${_totalJobs(rows)}',
                WeekHelper.formatMinutes(_totalMinutes(rows)),
              ],
            ],
            border: pw.TableBorder.all(color: hairline, width: 0.5),
            headerStyle: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: brand),
            cellStyle: const pw.TextStyle(fontSize: 8, color: ink),
            oddRowDecoration: const pw.BoxDecoration(color: zebra),
            cellHeight: 16,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
            },
          ),
          pw.SizedBox(height: 16),

          pw.Text(
            'Daily Breakdown',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: ink,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: _detailHeaders,
            data: [
              for (final row in rows)
                for (final sub in row.submissions)
                  [
                    row.workerName,
                    _rowDate.format(sub.date),
                    sub.account,
                    sub.project,
                    '${sub.jobsCompleted}',
                    sub.formattedDuration,
                  ],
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
            cellHeight: 15,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerLeft,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
            },
          ),
        ],
      ),
    );

    return doc.save();
  }

  static Future<bool> exportPdf({
    required List<ReportRow> rows,
    required String weekLabel,
    required String adminName,
    String companyName = 'Time Sheet Manager',
  }) async {
    final bytes = await buildPdf(
      rows: rows,
      weekLabel: weekLabel,
      adminName: adminName,
      companyName: companyName,
    );
    final name = 'timesheet_report_${_safeFilePart(weekLabel)}.pdf';
    final handled = await downloadBytes(bytes, name, 'application/pdf');
    if (handled) return true;

    await Printing.sharePdf(bytes: bytes, filename: name);
    return true;
  }

  static Future<void> printReport({
    required List<ReportRow> rows,
    required String weekLabel,
    required String adminName,
    String companyName = 'Time Sheet Manager',
  }) async {
    await Printing.layoutPdf(
      name: 'Timesheet Report, $weekLabel',
      onLayout: (format) => buildPdf(
        rows: rows,
        weekLabel: weekLabel,
        adminName: adminName,
        companyName: companyName,
      ),
    );
  }
}
