import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/company_profile_model.dart';

class OfferLetterPdfService {
  const OfferLetterPdfService._();

  static Future<pw.ThemeData?> _loadTheme() async {
    try {
      final regular = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final bold = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      return pw.ThemeData.withFont(
        base: pw.Font.ttf(regular),
        bold: pw.Font.ttf(bold),
      );
    } catch (_) {
      try {
        final regular = await rootBundle.load('assets/fonts/Inter-Regular.ttf');
        final bold = await rootBundle.load('assets/fonts/Inter-Bold.ttf');
        return pw.ThemeData.withFont(
          base: pw.Font.ttf(regular),
          bold: pw.Font.ttf(bold),
        );
      } catch (_) {
        return null;
      }
    }
  }

  static Future<Uint8List> buildPdf({
    required CompanyProfileModel company,
    required String candidateName,
    required String candidateEmail,
    required String jobTitle,
    required String startDate,
    required String location,
    required String compensation,
    required String siteLink,
    String? customNote,
  }) async {
    final theme = await _loadTheme();
    final pdf = pw.Document(theme: theme);
    final issueDate = DateFormat('MM/dd/yyyy').format(DateTime.now());

    final primaryColor = PdfColor.fromHex('#1E1B4B');
    final accentColor = PdfColor.fromHex('#4F46E5');
    final darkTextColor = PdfColor.fromHex('#0F172A');
    final secondaryTextColor = PdfColor.fromHex('#475569');
    final boxBgColor = PdfColor.fromHex('#F8FAFC');
    final boxBorderColor = PdfColor.fromHex('#E2E8F0');

    final cleanCustomNote = customNote
        ?.replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('’', "'");

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Company Header Bar
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        company.name.isNotEmpty
                            ? company.name
                            : 'Workforce Solutions',
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: primaryColor,
                        ),
                      ),
                      if (company.address.isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          '${company.address}, ${company.city} ${company.state} ${company.country}'
                              .trim(),
                          style: pw.TextStyle(
                            fontSize: 9,
                            color: secondaryTextColor,
                          ),
                        ),
                      ],
                      if (company.taxIdentificationNumber.isNotEmpty)
                        pw.Text(
                          'TIN / EIN: ${company.taxIdentificationNumber}',
                          style: pw.TextStyle(
                            fontSize: 9,
                            color: secondaryTextColor,
                          ),
                        ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'OFFER OF EMPLOYMENT',
                        style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                          color: accentColor,
                          letterSpacing: 1.0,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Date: $issueDate',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: darkTextColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              pw.SizedBox(height: 14),
              pw.Divider(color: boxBorderColor, thickness: 1),
              pw.SizedBox(height: 14),

              // Salutation & Intro
              pw.Text(
                'Dear $candidateName,',
                style: pw.TextStyle(
                  fontSize: 11.5,
                  fontWeight: pw.FontWeight.bold,
                  color: darkTextColor,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                '${company.name.isNotEmpty ? company.name : 'The Company'} is pleased to offer you employment as an Hourly Workforce Solutions Employee. Upon your acceptance of this offer, we would like for you to begin your employment on $startDate as a $jobTitle.',
                style: pw.TextStyle(fontSize: 10, color: darkTextColor),
              ),

              pw.SizedBox(height: 14),

              // Offer Details Summary Box
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: boxBgColor,
                  borderRadius: const pw.BorderRadius.all(
                    pw.Radius.circular(6),
                  ),
                  border: pw.Border.all(color: boxBorderColor),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'EMPLOYMENT OFFER DETAILS',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                        color: accentColor,
                        letterSpacing: 0.5,
                      ),
                    ),
                    pw.SizedBox(height: 8),
                    _pdfDetailRow(
                      'Job Position / Title:',
                      jobTitle,
                      darkTextColor,
                      secondaryTextColor,
                    ),
                    _pdfDetailRow(
                      'Job Location:',
                      location,
                      darkTextColor,
                      secondaryTextColor,
                    ),
                    _pdfDetailRow(
                      'Work Schedule / FLSA:',
                      'Non-Exempt / Hourly Flexible Schedule',
                      darkTextColor,
                      secondaryTextColor,
                    ),
                    _pdfDetailRow(
                      'Compensation:',
                      compensation,
                      darkTextColor,
                      secondaryTextColor,
                    ),
                    _pdfDetailRow(
                      'Benefits:',
                      '${company.name.isNotEmpty ? company.name : 'Company'} offers benefits based on eligibility, with documentation provided after hire.',
                      darkTextColor,
                      secondaryTextColor,
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 12),

              // Custom Note if available
              if (cleanCustomNote != null &&
                  cleanCustomNote.trim().isNotEmpty) ...[
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    color: PdfColor.fromHex('#FFFBE6'),
                    borderRadius: const pw.BorderRadius.all(
                      pw.Radius.circular(4),
                    ),
                    border: pw.Border.all(color: PdfColor.fromHex('#FFE58F')),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Additional Instructions / Notes:',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#734A00'),
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        cleanCustomNote.trim(),
                        style: pw.TextStyle(
                          fontSize: 9,
                          color: PdfColor.fromHex('#523A00'),
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 12),
              ],

              // Terms & Conditions Body Paragraphs
              pw.Text(
                'Working as a $jobTitle, the hours you work can vary depending on project needs and client requirements. We offer an environment with unique opportunities for involvement, recognition, and growth.',
                style: pw.TextStyle(fontSize: 9.5, color: darkTextColor),
              ),
              pw.SizedBox(height: 8),

              if (siteLink.isNotEmpty) ...[
                pw.Text(
                  'Workforce Portal & Onboarding Link:',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: primaryColor,
                  ),
                ),
                pw.Text(
                  siteLink,
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: accentColor,
                    decoration: pw.TextDecoration.underline,
                  ),
                ),
                pw.SizedBox(height: 8),
              ],

              pw.Text(
                '* This offer is contingent upon successful completion of a post-offer, pre-employment background check and reference verification.',
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontStyle: pw.FontStyle.italic,
                  color: secondaryTextColor,
                ),
              ),
              pw.SizedBox(height: 6),

              pw.Text(
                '"At Will" Employment: Should you accept this offer, your employment with ${company.name.isNotEmpty ? company.name : 'the Company'} is for an unspecified duration and constitutes "at will" employment, meaning either party may terminate the relationship at any time.',
                style: pw.TextStyle(fontSize: 8.5, color: secondaryTextColor),
              ),

              pw.Spacer(),

              // Signatures Section
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Sincerely,',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: darkTextColor,
                        ),
                      ),
                      pw.SizedBox(height: 28),
                      pw.Container(width: 170, height: 1, color: darkTextColor),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        company.name.isNotEmpty
                            ? company.name
                            : 'Operations Management',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: darkTextColor,
                        ),
                      ),
                      pw.Text(
                        'People Success & Workforce Operations',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          color: secondaryTextColor,
                        ),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Accepted & Acknowledged:',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: darkTextColor,
                        ),
                      ),
                      pw.SizedBox(height: 28),
                      pw.Row(
                        children: [
                          pw.Container(
                            width: 130,
                            height: 1,
                            color: darkTextColor,
                          ),
                          pw.SizedBox(width: 10),
                          pw.Container(
                            width: 50,
                            height: 1,
                            color: darkTextColor,
                          ),
                        ],
                      ),
                      pw.SizedBox(height: 4),
                      pw.Row(
                        children: [
                          pw.SizedBox(
                            width: 130,
                            child: pw.Text(
                              candidateName,
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: darkTextColor,
                              ),
                            ),
                          ),
                          pw.SizedBox(width: 10),
                          pw.Text(
                            'Date',
                            style: pw.TextStyle(
                              fontSize: 8.5,
                              color: secondaryTextColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _pdfDetailRow(
    String label,
    String value,
    PdfColor darkText,
    PdfColor secText,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 130,
            child: pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: secText,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(fontSize: 9, color: darkText),
            ),
          ),
        ],
      ),
    );
  }

  /// Downloads or shares the PDF offer letter.
  static Future<void> download({
    required CompanyProfileModel company,
    required String candidateName,
    required String candidateEmail,
    required String jobTitle,
    required String startDate,
    required String location,
    required String compensation,
    required String siteLink,
    String? customNote,
  }) async {
    final bytes = await buildPdf(
      company: company,
      candidateName: candidateName,
      candidateEmail: candidateEmail,
      jobTitle: jobTitle,
      startDate: startDate,
      location: location,
      compensation: compensation,
      siteLink: siteLink,
      customNote: customNote,
    );
    final filename =
        'Offer_Letter_${candidateName.replaceAll(RegExp(r'[^\w\s\-]'), '').trim().replaceAll(RegExp(r'\s+'), '_')}.pdf';
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }
}
