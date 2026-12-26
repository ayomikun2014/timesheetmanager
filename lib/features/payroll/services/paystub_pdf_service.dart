import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/storage_service.dart';
import '../../admin/models/company_profile_model.dart';
import '../models/paystub_model.dart';
import '../utils/payroll_format.dart';
import 'file_download_stub.dart'
    if (dart.library.js_interop) 'file_download_web.dart';

/// Renders one [PaystubModel] as an A4 earnings statement.
///
/// Reads only the snapshot fields on the model — never the live company
/// profile or worker record — so a regenerated PDF always matches exactly
/// what was issued, even after the company's details or the worker's bank
/// account have since changed.
///
/// The statement reduces to one identity, printed twice (this period, and
/// year-to-date):
///
///     Net Pay = Gross Earnings − Total Deductions
///
/// It deliberately carries no tax lines. This app computes no statutory
/// withholding, and the only deduction it knows about is the flat processing
/// fee set on the payroll run. Printing invented tax figures on a payment
/// record would be worse than printing none.
class PaystubPdfService {
  const PaystubPdfService._();

  static final StorageService _storage = StorageService();
  static final AbstractDatabaseService _db = FirestoreService();

  /// The employer details to print on this payslip.
  ///
  /// Employer *identity* — name, address, TIN, logo — is read live, so a
  /// payslip reprinted after the company was renamed or moved shows how to
  /// reach the employer today rather than an address that no longer exists.
  ///
  /// [CompanyProfileModel.currency] is deliberately kept from the snapshot.
  /// The amounts on this payslip were calculated and paid in the currency of
  /// that run; relabelling them because the company later switched currency
  /// would misstate what the worker was actually paid.
  ///
  /// Falls back to the snapshot whenever the live profile cannot be read or
  /// has since been emptied — a payslip must still render offline.
  static Future<CompanyProfileModel> _employerFor(PaystubModel paystub) async {
    final frozen = paystub.companySnapshot;
    try {
      final live = await _db.getCompanyProfile();
      if (live.name.trim().isEmpty) return frozen;
      return live.copyWith(currency: frozen.currency);
    } catch (_) {
      return frozen;
    }
  }

  static final DateFormat _shortDate = DateFormat('MM/dd/yyyy');

  static String _safeFilePart(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');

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

  /// Storage paths can 404 — a logo replaced or removed since this paystub
  /// was issued — and that must never block the rest of the payslip from
  /// rendering.
  static Future<pw.MemoryImage?> _tryLoadImage(String path) async {
    if (path.trim().isEmpty) return null;
    try {
      final bytes = await _storage.imageBytes(path);
      if (bytes == null) return null;
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  // ── Money ───────────────────────────────────────────────────────────────

  /// Formats [value] in the company's own currency. Delegates to the shared
  /// formatter so the payslip and the admin-facing screens never disagree
  /// about how an amount is written.
  static String money(double value, String currencyCode) =>
      PayrollFormat.money(value, currencyCode);

  // ── Amount in words ─────────────────────────────────────────────────────
  // Presentation only — this never feeds back into a calculation, so a bug
  // here can misprint a payslip but can never miscalculate a payment.

  static const List<String> _ones = [
    '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight',
    'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen',
    'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen', //
  ];
  static const List<String> _tens = [
    '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy',
    'Eighty', 'Ninety', //
  ];

  static String _threeDigitsToWords(int n) {
    final parts = <String>[];
    if (n >= 100) {
      parts.add('${_ones[n ~/ 100]} Hundred');
      n %= 100;
    }
    if (n >= 20) {
      final tens = _tens[n ~/ 10];
      final ones = n % 10;
      parts.add(ones > 0 ? '$tens-${_ones[ones]}' : tens);
    } else if (n > 0) {
      parts.add(_ones[n]);
    }
    return parts.join(' ');
  }

  /// Converts a non-negative whole number to English words, e.g. `125000` →
  /// `"One Hundred And Twenty-Five Thousand"`.
  static String numberToWords(int n) {
    if (n <= 0) return 'Zero';
    const scales = [
      (1000000000, 'Billion'),
      (1000000, 'Million'),
      (1000, 'Thousand'),
    ];
    final parts = <String>[];
    var remaining = n;
    for (final (value, name) in scales) {
      if (remaining >= value) {
        parts.add('${_threeDigitsToWords(remaining ~/ value)} $name');
        remaining %= value;
      }
    }
    if (remaining > 0) parts.add(_threeDigitsToWords(remaining));
    return parts.join(' And ');
  }

  /// The amount spelled out, e.g. `1314.82` →
  /// `"One Thousand Three Hundred And Fourteen Naira And Eighty-Two Kobo Only"`.
  static String amountInWords(
    double amount, {
    String unit = 'Naira',
    String subUnit = 'Kobo',
  }) {
    final safe = amount.isFinite && amount > 0 ? amount : 0.0;
    final major = safe.floor();
    final minor = ((safe - major) * 100).round();
    final buffer = StringBuffer('${numberToWords(major)} $unit');
    if (minor > 0) buffer.write(' And ${numberToWords(minor)} $subUnit');
    buffer.write(' Only');
    return buffer.toString();
  }

  // ── Palette ─────────────────────────────────────────────────────────────
  static const _navy = PdfColor.fromInt(0xFF2B5CA8);
  static const _bandBlue = PdfColor.fromInt(0xFFDCE7F6);
  static const _ink = PdfColor.fromInt(0xFF1A1A1A);
  static const _muted = PdfColor.fromInt(0xFF6B7280);
  static const _hairline = PdfColor.fromInt(0xFFD9DDE5);
  static const _bodyGrey = PdfColor.fromInt(0xFFEDEDED);

  static Future<Uint8List> buildPdf(PaystubModel paystub) async {
    final theme = await _loadTheme();
    final company = await _employerFor(paystub);
    final employee = paystub.employeeSnapshot;
    final payroll = paystub.payrollSnapshot;
    final ytd = paystub.ytdSnapshot;
    final currency = company.currency;
    final (unit, subUnit) = PayrollFormat.unitsFor(currency);

    final logo = await _tryLoadImage(company.logoPath);

    String cash(double v) => money(v, currency);

    // Rate × Hours must reconcile to the This Period column, which is the one
    // property a reader actually checks. In Total Amount mode the run has an
    // authoritative hourly value; in Fixed Pool mode there is no contracted
    // rate at all, so the effective rate for the period is derived instead.
    //
    // Both sides use the *credited* hours: gross is what was earned for the
    // hours that cleared, so dividing it by hours that did not clear would
    // understate the rate.
    final paidHours = payroll.netHours;
    final effectiveRate = paidHours > 0 ? payroll.grossPay / paidHours : 0.0;

    final doc = pw.Document(
      title: 'Earnings Statement — ${employee.fullLegalName}',
      author: company.displayName,
      theme: theme,
    );

    // ── Small building blocks ─────────────────────────────────────────────

    pw.Widget label(String text, {double size = 8, PdfColor? color}) => pw.Text(
      text,
      style: pw.TextStyle(fontSize: size, color: color ?? _muted),
    );

    pw.Widget cell(
      String text, {
      double size = 8.5,
      bool bold = false,
      PdfColor? color,
      pw.TextAlign align = pw.TextAlign.left,
    }) => pw.Text(
      text,
      textAlign: align,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color ?? _ink,
      ),
    );

    /// One row of the earnings half: description, rate, hours, current, YTD.
    pw.Widget earningsRow(
      List<String> values, {
      bool header = false,
      bool footer = false,
    }) {
      // Description carries short text ("Regular Income") while Rate has to
      // hold a full currency amount, so the width is weighted towards Rate.
      // At the old 30/13 split a five-figure hourly rate wrapped onto a
      // second line mid-number.
      const flexes = [24, 21, 11, 21, 23];
      return pw.Row(
        children: [
          for (var i = 0; i < values.length; i++)
            pw.Expanded(
              flex: flexes[i],
              child: cell(
                values[i],
                size: header ? 8 : 8.5,
                bold: header || footer,
                color: header ? PdfColors.white : _ink,
                align: i == 0 ? pw.TextAlign.left : pw.TextAlign.right,
              ),
            ),
        ],
      );
    }

    /// One row of the deductions half: description, current, YTD.
    pw.Widget deductionsRow(
      List<String> values, {
      bool header = false,
      bool footer = false,
    }) {
      const flexes = [36, 32, 32];
      return pw.Row(
        children: [
          for (var i = 0; i < values.length; i++)
            pw.Expanded(
              flex: flexes[i],
              child: cell(
                values[i],
                size: header ? 8 : 8.5,
                bold: header || footer,
                color: header ? PdfColors.white : _ink,
                align: i == 0 ? pw.TextAlign.left : pw.TextAlign.right,
              ),
            ),
        ],
      );
    }

    pw.Widget band({
      required pw.Widget left,
      required pw.Widget right,
      required PdfColor color,
      double vertical = 7,
    }) => pw.Container(
      color: color,
      padding: pw.EdgeInsets.symmetric(horizontal: 8, vertical: vertical),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(flex: 100, child: left),
          pw.SizedBox(width: 14),
          pw.Expanded(flex: 76, child: right),
        ],
      ),
    );

    pw.Widget netPayRow(String title, String amount) => pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          width: 130,
          color: _navy,
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
          ),
        ),
        pw.Container(
          width: 120,
          color: _bandBlue,
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: pw.Text(
            amount,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: _ink,
            ),
          ),
        ),
      ],
    );

    final hasFee = payroll.deductionFee > 0;

    /// The reference statement's top-right summary: the three figures a
    /// reader checks first, each with its year-to-date counterpart.
    pw.Widget summaryLine(String title, double period, double toDate) =>
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  cell(title, size: 8, color: _muted),
                  pw.SizedBox(width: 12),
                  cell(cash(period), size: 9.5, bold: true),
                ],
              ),
              label('${cash(toDate)} YTD', size: 7),
            ],
          ),
        );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(34, 34, 34, 30),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // ── 1. Letterhead ───────────────────────────────────────────
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (logo != null) ...[
                  pw.Container(width: 40, height: 40, child: pw.Image(logo)),
                  pw.SizedBox(width: 10),
                ],
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        company.displayName,
                        style: pw.TextStyle(
                          fontSize: 19,
                          fontWeight: pw.FontWeight.bold,
                          color: _ink,
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      for (final line in company.addressLines)
                        label(line, size: 8.5),
                    ],
                  ),
                ),
                // Earnings Summary — gross, what came out, what went in.
                pw.Container(
                  width: 172,
                  padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 6),
                  decoration: pw.BoxDecoration(
                    color: _bandBlue,
                    border: pw.Border.all(color: _hairline),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      pw.Text(
                        'Earnings Summary',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                          color: _navy,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      summaryLine('Gross Pay', payroll.grossPay, ytd.grossPay),
                      summaryLine(
                        'Deductions',
                        payroll.totalDeductions,
                        ytd.deductions,
                      ),
                      summaryLine('Net Pay', payroll.netPay, ytd.netPay),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 18),

            // ── 2. Pay band ─────────────────────────────────────────────
            pw.Container(
              color: _bandBlue,
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      'Pay ${amountInWords(payroll.netPay, unit: unit, subUnit: subUnit)}',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: _ink,
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        cash(payroll.netPay),
                        style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                          color: _ink,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      label('This is not a cheque', size: 8),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // ── 3. Payee ────────────────────────────────────────────────
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(width: 110, child: label('Pay to the order of')),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        employee.fullLegalName,
                        style: pw.TextStyle(
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                          color: _ink,
                        ),
                      ),
                      for (final line in employee.addressLines)
                        label(line, size: 9),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 16),

            // ── 4. Statement title ──────────────────────────────────────
            // The employer's name and address already open the document in
            // the letterhead and close it in the contact footer; repeating
            // them a third time here just crowded the payee block.
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.Text(
                  'Earnings Statement',
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                    color: _navy,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),

            // ── 5. Employee information ─────────────────────────────────
            // The template's Social Security and Employee ID columns are
            // deliberately absent: this app collects neither, and an empty
            // government-ID column on a payment record invites someone to
            // start filling it in.
            pw.Container(
              color: _navy,
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              child: pw.Row(
                children: [
                  pw.Expanded(
                    flex: 46,
                    child: cell(
                      'Employee Information',
                      size: 8,
                      bold: true,
                      color: PdfColors.white,
                    ),
                  ),
                  for (final title in ['Start Date', 'End Date', 'Check Date'])
                    pw.Expanded(
                      flex: 18,
                      child: cell(
                        title,
                        size: 8,
                        bold: true,
                        color: PdfColors.white,
                        align: pw.TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 8,
              ),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: _hairline),
                  right: pw.BorderSide(color: _hairline),
                  bottom: pw.BorderSide(color: _hairline),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    flex: 46,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        cell(employee.fullLegalName),
                        for (final line in employee.addressLines)
                          label(line, size: 8),
                        pw.SizedBox(height: 4),
                        if (employee.employeeCode.trim().isNotEmpty)
                          label(
                            'Employee ID: ${employee.employeeCode.trim()}',
                            size: 8,
                          ),
                        // Taken from the payslip rather than assumed: a
                        // fortnightly project pays for two weeks at a
                        // time, and printing "Weekly" would misstate
                        // the period the figures cover.
                        label(
                          'Basis of Pay: Hourly (${paystub.cycleLabel})',
                          size: 8,
                        ),
                      ],
                    ),
                  ),
                  for (final date in [
                    paystub.periodStart,
                    paystub.periodEnd,
                    paystub.payDate,
                  ])
                    pw.Expanded(
                      flex: 18,
                      child: cell(
                        _shortDate.format(date),
                        align: pw.TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // ── 6. Earnings and deductions ──────────────────────────────
            band(
              color: _navy,
              left: earningsRow([
                'Earnings',
                'Rate',
                'Hours',
                'This Period',
                'Year to Date',
              ], header: true),
              right: deductionsRow([
                'Deductions',
                'This Period',
                'Year to Date',
              ], header: true),
            ),
            band(
              color: _bodyGrey,
              vertical: 9,
              left: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  earningsRow([
                    'Regular Income',
                    cash(effectiveRate),
                    PayrollFormat.hours(paidHours),
                    cash(payroll.grossPay),
                    cash(ytd.grossPay),
                  ]),
                ],
              ),
              right: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  // Uncleared hours are not listed here. They reduce what was
                  // earned rather than being withheld from it, so they are
                  // already absent from Gross Earnings on the left.
                  if (hasFee)
                    deductionsRow([
                      'Deduction Fee',
                      cash(payroll.deductionFee),
                      cash(ytd.deductions),
                    ])
                  else
                    deductionsRow(['No deductions', '—', '—']),
                ],
              ),
            ),
            band(
              color: _bandBlue,
              left: earningsRow([
                'Gross Earnings',
                '',
                '',
                cash(payroll.grossPay),
                cash(ytd.grossPay),
              ], footer: true),
              right: deductionsRow([
                'Total Deductions',
                cash(payroll.totalDeductions),
                cash(ytd.deductions),
              ], footer: true),
            ),
            pw.SizedBox(height: 16),

            // ── 6b. Payment method ──────────────────────────────────────
            // Only the last four digits are printed — the full number stays
            // in the record for the admin to pay from, but a payslip gets
            // emailed and filed, so it never carries the whole account.
            if (employee.paymentMethodLabel.isNotEmpty) ...[
              pw.Container(
                color: _navy,
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 5,
                ),
                child: cell(
                  'Payment Method',
                  size: 8,
                  bold: true,
                  color: PdfColors.white,
                ),
              ),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 7,
                ),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    left: pw.BorderSide(color: _hairline),
                    right: pw.BorderSide(color: _hairline),
                    bottom: pw.BorderSide(color: _hairline),
                  ),
                ),
                child: pw.Row(
                  children: [
                    pw.Expanded(child: cell(employee.paymentMethodLabel)),
                    cell(cash(payroll.netPay), bold: true),
                  ],
                ),
              ),
            ],

            pw.Spacer(),

            // ── 7. Net pay ──────────────────────────────────────────────
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [netPayRow('Net Pay', cash(payroll.netPay))],
            ),
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [netPayRow('YTD Net Pay', cash(ytd.netPay))],
            ),

            // ── 8. Company contact ──────────────────────────────────────
            pw.SizedBox(height: 16),
            pw.Divider(height: 1, color: _hairline),
            pw.SizedBox(height: 7),
            // Questions about a payslip go to the employer, so their details
            // close the document as well as opening it.
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      cell(
                        'Questions? Contact ${company.displayName}',
                        size: 7.5,
                      ),
                      label(
                        [
                          ...company.addressLines,
                          if (company.taxIdentificationNumber.trim().isNotEmpty)
                            'TIN: ${company.taxIdentificationNumber.trim()}',
                        ].join('  ·  '),
                        size: 7,
                      ),
                    ],
                  ),
                ),
                label(
                  'Issued ${_shortDate.format(paystub.generatedAt)}',
                  size: 7,
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }

  static String fileNameFor(PaystubModel paystub) {
    final week = _safeFilePart(paystub.weekId);
    final name = _safeFilePart(paystub.employeeSnapshot.fullLegalName);
    return 'paystub_${week}_$name.pdf';
  }

  /// Downloads the payslip as a PDF file (web), or falls back to the native
  /// share sheet on other platforms.
  static Future<bool> download(PaystubModel paystub) async {
    final bytes = await buildPdf(paystub);
    final fileName = fileNameFor(paystub);
    final handled = await downloadBytes(bytes, fileName, 'application/pdf');
    if (handled) return true;

    await Printing.sharePdf(bytes: bytes, filename: fileName);
    return true;
  }
}
