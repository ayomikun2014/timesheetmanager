import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

class ResendEmailResult {
  final bool success;
  final String? emailId;
  final String? error;

  const ResendEmailResult({required this.success, this.emailId, this.error});
}

/// Queues transactional email for the `sendOutboundEmail` Cloud Function to
/// deliver through Resend.
///
/// The browser deliberately never talks to Resend directly. Resend serves no
/// CORS headers, so a browser-origin request is blocked outright — and that
/// block is the point: an API key reachable from a browser is a public key,
/// readable by anyone who opens dev tools. This class therefore writes a
/// request document and waits for the function to report back, the same
/// Firestore-trigger shape the push notifications already use.
class ResendEmailService {
  ResendEmailService._();

  static CollectionReference<Map<String, dynamic>> get _outboundRef =>
      FirebaseFirestore.instance
          .collection('timesheet_manager')
          .doc('app')
          .collection('outbound_emails');

  /// Firestore caps a document at 1 MiB, and base64 inflates by about a
  /// third. Held well under that so a large attachment fails here, with an
  /// explanation, rather than as an opaque write rejection.
  static const int _maxPdfBytes = 600 * 1024;

  /// How long to wait for the function to pick the request up and report
  /// back. Generous: a cold start plus the Resend round trip.
  static const Duration _timeout = Duration(seconds: 45);

  /// Sends an official offer letter email with the attached PDF.
  static Future<ResendEmailResult> sendOfferInvite({
    required String candidateName,
    required String recipientEmail,
    required String companyName,
    required String jobTitle,
    required String startDate,
    required String location,
    required String compensation,
    required String siteLink,
    required Uint8List pdfBytes,
    String? customNote,
  }) async {
    if (pdfBytes.lengthInBytes > _maxPdfBytes) {
      return const ResendEmailResult(
        success: false,
        error:
            'The offer letter PDF is too large to send automatically. '
            'Download it and attach it manually.',
      );
    }

    final safePdfFilename =
        'Offer_Letter_${candidateName.replaceAll(RegExp(r'[^\w\s\-]'), '').trim().replaceAll(RegExp(r'\s+'), '_')}.pdf';

    try {
      final doc = await _outboundRef.add({
        'type': 'offer_invite',
        'status': 'pending',
        'recipientEmail': recipientEmail.trim(),
        'subject': 'Employment Offer & Official Invite — $companyName',
        'html': _buildHtml(
          candidateName: candidateName,
          companyName: companyName,
          jobTitle: jobTitle,
          startDate: startDate,
          location: location,
          compensation: compensation,
          siteLink: siteLink,
          customNote: customNote,
          pdfFilename: safePdfFilename,
        ),
        'pdfFilename': safePdfFilename,
        'pdfBase64': base64Encode(pdfBytes),
        'candidateName': candidateName,
        'createdAt': FieldValue.serverTimestamp(),
      });

      return await _awaitOutcome(doc);
    } catch (e) {
      debugPrint('[ResendEmailService] Could not queue the email: $e');
      return ResendEmailResult(success: false, error: e.toString());
    }
  }

  /// Watches the queued request until the function marks it sent or failed.
  static Future<ResendEmailResult> _awaitOutcome(
    DocumentReference<Map<String, dynamic>> doc,
  ) async {
    final completer = Completer<ResendEmailResult>();
    late final StreamSubscription<DocumentSnapshot<Map<String, dynamic>>> sub;

    sub = doc.snapshots().listen(
      (snapshot) {
        final data = snapshot.data();
        if (data == null) return;

        final status = data['status'] as String?;
        if (status == 'sent') {
          if (!completer.isCompleted) {
            completer.complete(
              ResendEmailResult(
                success: true,
                emailId: data['emailId']?.toString(),
              ),
            );
          }
        } else if (status == 'failed') {
          if (!completer.isCompleted) {
            completer.complete(
              ResendEmailResult(
                success: false,
                error: data['error']?.toString() ?? 'The email was rejected.',
              ),
            );
          }
        }
      },
      onError: (Object e) {
        if (!completer.isCompleted) {
          completer.complete(
            ResendEmailResult(success: false, error: e.toString()),
          );
        }
      },
    );

    try {
      return await completer.future.timeout(
        _timeout,
        onTimeout: () => const ResendEmailResult(
          success: false,
          error:
              'The mail service did not respond in time. It may still go out '
              '— check the recipient before resending.',
        ),
      );
    } finally {
      await sub.cancel();
    }
  }

  static String _buildHtml({
    required String candidateName,
    required String companyName,
    required String jobTitle,
    required String startDate,
    required String location,
    required String compensation,
    required String siteLink,
    required String pdfFilename,
    String? customNote,
  }) {
    final noteBlock = customNote != null && customNote.trim().isNotEmpty
        ? '''
      <div class="note-box">
        <strong>Special Note from Employer:</strong><br>
        ${customNote.trim().replaceAll('\n', '<br>')}
      </div>
      '''
        : '';

    final linkBlock = siteLink.isNotEmpty
        ? '''
      <p style="margin-bottom: 8px; font-size: 14px; color: #334155;">To access your portal, view schedules, and submit timesheets once active, please visit the link below:</p>
      <a href="$siteLink" class="action-btn" target="_blank">Access Workforce Portal &rarr;</a>
      '''
        : '';

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #1e293b; background-color: #f8fafc; margin: 0; padding: 20px; }
    .container { max-width: 600px; margin: 0 auto; background: #ffffff; border-radius: 12px; overflow: hidden; border: 1px solid #e2e8f0; box-shadow: 0 4px 6px -1px rgba(0, 0, 0, 0.05); }
    .header { background: #1e1b4b; padding: 28px 32px; color: #ffffff; text-align: left; }
    .header h1 { margin: 0; font-size: 22px; font-weight: 700; letter-spacing: -0.5px; }
    .header p { margin: 6px 0 0 0; color: #a5b4fc; font-size: 13.5px; }
    .content { padding: 32px; }
    .greeting { font-size: 16px; font-weight: 600; color: #0f172a; margin-bottom: 16px; }
    .intro { font-size: 14.5px; line-height: 1.6; color: #334155; margin-bottom: 24px; }
    .details-box { background: #f1f5f9; border-left: 4px solid #4f46e5; border-radius: 8px; padding: 20px; margin-bottom: 24px; }
    .details-title { font-size: 13px; font-weight: 700; text-transform: uppercase; color: #475569; letter-spacing: 0.5px; margin-bottom: 12px; }
    .detail-row { margin-bottom: 8px; font-size: 14px; }
    .detail-label { font-weight: 600; color: #475569; display: inline-block; width: 140px; }
    .detail-value { color: #0f172a; font-weight: 500; }
    .action-btn { display: inline-block; background-color: #4f46e5; color: #ffffff !important; font-weight: 600; font-size: 14.5px; padding: 12px 24px; text-decoration: none; border-radius: 8px; margin: 16px 0; text-align: center; }
    .note-box { background: #fffbe6; border: 1px solid #ffe58f; border-radius: 8px; padding: 14px 18px; font-size: 13.5px; color: #734a00; margin-bottom: 24px; }
    .pdf-notice { background: #eef2ff; border-radius: 8px; padding: 14px 18px; font-size: 13.5px; color: #3730a3; margin-bottom: 24px; }
    .footer { padding: 24px 32px; background: #f8fafc; border-top: 1px solid #e2e8f0; font-size: 12px; color: #64748b; text-align: center; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>$companyName</h1>
      <p>Official Employment Offer &amp; Team Onboarding</p>
    </div>
    <div class="content">
      <div class="greeting">Dear $candidateName,</div>
      <div class="intro">
        We are thrilled to extend an official offer of employment to join <strong>$companyName</strong> as a <strong>$jobTitle</strong>! We look forward to working together and welcoming you to our team.
      </div>

      <div class="details-box">
        <div class="details-title">Employment Overview</div>
        <div class="detail-row"><span class="detail-label">Position / Title:</span> <span class="detail-value">$jobTitle</span></div>
        <div class="detail-row"><span class="detail-label">Start Date:</span> <span class="detail-value">$startDate</span></div>
        <div class="detail-row"><span class="detail-label">Work Location:</span> <span class="detail-value">$location</span></div>
        <div class="detail-row"><span class="detail-label">Compensation:</span> <span class="detail-value">$compensation</span></div>
      </div>
$noteBlock
      <div class="pdf-notice">
        📄 <strong>Official Document Attached:</strong> Your formal <strong>Employment Offer Letter ($pdfFilename)</strong> has been attached to this email for your records and review.
      </div>
$linkBlock
      <p style="margin-top: 24px; font-size: 14px; color: #334155;">
        If you have any questions regarding your start date or onboarding process, please reply directly to this email.<br><br>
        Warm regards,<br>
        <strong>The $companyName Team</strong>
      </p>
    </div>
    <div class="footer">
      &copy; ${DateTime.now().year} $companyName. All rights reserved.<br>
      This is an official communication dispatched via Workforce Manager.
    </div>
  </div>
</body>
</html>
''';
  }
}
