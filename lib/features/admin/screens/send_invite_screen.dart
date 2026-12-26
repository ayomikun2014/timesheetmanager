import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/resend_email_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_background.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../models/company_profile_model.dart';
import '../services/offer_letter_pdf_service.dart';

class SendInviteScreen extends StatefulWidget {
  const SendInviteScreen({super.key});

  @override
  State<SendInviteScreen> createState() => _SendInviteScreenState();
}

class _SendInviteScreenState extends State<SendInviteScreen> {
  final AbstractDatabaseService _db = FirestoreService();
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _titleController = TextEditingController(text: 'Search Quality Rater');
  final _locationController = TextEditingController(
    text: 'Home Office (Remote)',
  );
  final _compensationController = TextEditingController();
  final _siteLinkController = TextEditingController(
    text: 'https://timesheetmanager.app',
  );
  final _customNoteController = TextEditingController();

  DateTime _startDate = DateTime.now().add(const Duration(days: 2));
  bool _sending = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _titleController.dispose();
    _locationController.dispose();
    _compensationController.dispose();
    _siteLinkController.dispose();
    _customNoteController.dispose();
    super.dispose();
  }

  Future<void> _selectStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppTheme.primary,
              onPrimary: Colors.white,
              surface: AppTheme.surface,
              onSurface: AppTheme.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _startDate = picked);
    }
  }

  Future<void> _previewPdf(CompanyProfileModel company) async {
    if (!_formKey.currentState!.validate()) return;

    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final title = _titleController.text.trim();
    final location = _locationController.text.trim();
    final startDateStr = DateFormat('MM/dd/yyyy').format(_startDate);
    final comp = _compensationController.text.trim().isNotEmpty
        ? _compensationController.text.trim()
        : '\$14.50 per hour';
    final link = _siteLinkController.text.trim();
    final note = _customNoteController.text.trim();

    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: 800,
          height: 700,
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.picture_as_pdf_rounded,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Offer Letter Preview — $name',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(height: 20),
              Expanded(
                child: PdfPreview(
                  build: (format) => OfferLetterPdfService.buildPdf(
                    company: company,
                    candidateName: name,
                    candidateEmail: email,
                    jobTitle: title,
                    startDate: startDateStr,
                    location: location,
                    compensation: comp,
                    siteLink: link,
                    customNote: note.isNotEmpty ? note : null,
                  ),
                  allowPrinting: true,
                  allowSharing: true,
                  canChangePageFormat: false,
                  canChangeOrientation: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendInvite(CompanyProfileModel company) async {
    if (!_formKey.currentState!.validate()) return;

    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final title = _titleController.text.trim();
    final location = _locationController.text.trim();
    final startDateStr = DateFormat('MM/dd/yyyy').format(_startDate);
    final comp = _compensationController.text.trim().isNotEmpty
        ? _compensationController.text.trim()
        : '\$14.50 per hour';
    final link = _siteLinkController.text.trim();
    final note = _customNoteController.text.trim();
    final companyName = company.name.isNotEmpty
        ? company.name
        : 'Workforce Solutions';

    setState(() => _sending = true);

    try {
      // 1. Generate PDF
      final pdfBytes = await OfferLetterPdfService.buildPdf(
        company: company,
        candidateName: name,
        candidateEmail: email,
        jobTitle: title,
        startDate: startDateStr,
        location: location,
        compensation: comp,
        siteLink: link,
        customNote: note.isNotEmpty ? note : null,
      );

      // 2. Dispatch email via Resend API
      final resendResult = await ResendEmailService.sendOfferInvite(
        candidateName: name,
        recipientEmail: email,
        companyName: companyName,
        jobTitle: title,
        startDate: startDateStr,
        location: location,
        compensation: comp,
        siteLink: link,
        pdfBytes: pdfBytes,
        customNote: note.isNotEmpty ? note : null,
      );

      if (!mounted) return;
      setState(() => _sending = false);

      if (resendResult.success) {
        await showWebAlert(
          context,
          title: 'Invite Sent Successfully!',
          message:
              'The employment offer letter and portal invitation email have been sent to $email via Resend.\n\nEmail ID: ${resendResult.emailId ?? "OK"}',
          type: AlertType.success,
        );

        // Reset form for next candidate
        _nameController.clear();
        _emailController.clear();
        _customNoteController.clear();
      } else {
        await OfferLetterPdfService.download(
          company: company,
          candidateName: name,
          candidateEmail: email,
          jobTitle: title,
          startDate: startDateStr,
          location: location,
          compensation: comp,
          siteLink: link,
          customNote: note.isNotEmpty ? note : null,
        );

        if (!mounted) return;
        await showWebAlert(
          context,
          title: 'Email Not Sent',
          message:
              'The offer letter could not be emailed to $email.\n\n'
              '${resendResult.error ?? "The mail service did not accept the message."}\n\n'
              'The PDF has been downloaded to your device so you can send it '
              'manually in the meantime.',
          type: AlertType.warning,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        await showWebAlert(
          context,
          title: 'Error',
          message:
              'An error occurred while generating or dispatching the offer letter: $e',
          type: AlertType.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: StreamBuilder<CompanyProfileModel>(
          stream: _db.streamCompanyProfile(),
          builder: (context, companySnap) {
            final company = companySnap.data ?? const CompanyProfileModel();
            final defaultComp = company.currency == 'NGN'
                ? '₦2,500.00 per hour'
                : '\$14.50 per hour';

            if (_compensationController.text.isEmpty) {
              _compensationController.text = defaultComp;
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 850),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.cardBorder),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Page Header Title
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: AppTheme.primary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.mark_email_read_rounded,
                                size: 24,
                                color: AppTheme.primary,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Send Worker Invite & Offer Letter',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Issue formal employment offer PDF & onboarding portal link to new hires.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        const Divider(height: 1, color: AppTheme.divider),
                        const SizedBox(height: 24),

                        // Auto-populated Company Info Banner
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.cardBorder),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.business_rounded,
                                color: AppTheme.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Issuer: ${company.name.isNotEmpty ? company.name : "Time Sheet Manager"}',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Company profile & branding are automatically retrieved from backend settings.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        // Form Inputs Grid (Responsive Layout)
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final isNarrow = constraints.maxWidth < 650;

                            final leftColumn = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildFieldLabel('Candidate Full Name *'),
                                TextFormField(
                                  controller: _nameController,
                                  decoration: _inputDecoration(
                                    hint: 'e.g. Yinka Osuolale',
                                    icon: Icons.person_rounded,
                                  ),
                                  validator: (val) =>
                                      val == null || val.trim().isEmpty
                                      ? 'Enter candidate name'
                                      : null,
                                ),
                                const SizedBox(height: 18),

                                _buildFieldLabel('Candidate Email Address *'),
                                TextFormField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: _inputDecoration(
                                    hint: 'e.g. yinka@example.com',
                                    icon: Icons.email_rounded,
                                  ),
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) {
                                      return 'Enter email address';
                                    }
                                    if (!val.contains('@'))
                                      return 'Enter a valid email address';
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 18),

                                _buildFieldLabel('Job Position / Title *'),
                                TextFormField(
                                  controller: _titleController,
                                  decoration: _inputDecoration(
                                    hint: 'e.g. Search Quality Rater',
                                    icon: Icons.badge_rounded,
                                  ),
                                  validator: (val) =>
                                      val == null || val.trim().isEmpty
                                      ? 'Enter job position'
                                      : null,
                                ),
                                const SizedBox(height: 18),

                                _buildFieldLabel('Hourly Compensation Rate *'),
                                TextFormField(
                                  controller: _compensationController,
                                  decoration: _inputDecoration(
                                    hint: 'e.g. \$14.50 per hour',
                                    icon: Icons.payments_rounded,
                                  ),
                                  validator: (val) =>
                                      val == null || val.trim().isEmpty
                                      ? 'Enter compensation rate'
                                      : null,
                                ),
                              ],
                            );

                            final rightColumn = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildFieldLabel('Anticipated Start Date *'),
                                InkWell(
                                  onTap: _selectStartDate,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surfaceAlt,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppTheme.cardBorder,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.event_available_rounded,
                                          color: AppTheme.primary,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            DateFormat(
                                              'EEEE, MMMM d, yyyy',
                                            ).format(_startDate),
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(
                                          Icons.edit_calendar_rounded,
                                          color: AppTheme.textMuted,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),

                                _buildFieldLabel('Job Location *'),
                                TextFormField(
                                  controller: _locationController,
                                  decoration: _inputDecoration(
                                    hint: 'e.g. Home Office (Remote)',
                                    icon: Icons.location_on_rounded,
                                  ),
                                  validator: (val) =>
                                      val == null || val.trim().isEmpty
                                      ? 'Enter work location'
                                      : null,
                                ),
                                const SizedBox(height: 18),

                                _buildFieldLabel(
                                  'Workforce Portal & Onboarding Link',
                                ),
                                TextFormField(
                                  controller: _siteLinkController,
                                  decoration: _inputDecoration(
                                    hint: 'https://timesheetmanager.app',
                                    icon: Icons.link_rounded,
                                  ),
                                ),
                                const SizedBox(height: 18),

                                _buildFieldLabel(
                                  'Custom Instructions / Note (Optional)',
                                ),
                                TextFormField(
                                  controller: _customNoteController,
                                  maxLines: 2,
                                  decoration: _inputDecoration(
                                    hint:
                                        'Any specific project requirements or onboarding steps...',
                                    icon: Icons.note_alt_rounded,
                                  ),
                                ),
                              ],
                            );

                            if (isNarrow) {
                              return Column(
                                children: [
                                  leftColumn,
                                  const SizedBox(height: 18),
                                  rightColumn,
                                ],
                              );
                            }

                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: leftColumn),
                                const SizedBox(width: 20),
                                Expanded(child: rightColumn),
                              ],
                            );
                          },
                        ),

                        const SizedBox(height: 28),
                        const Divider(height: 1, color: AppTheme.divider),
                        const SizedBox(height: 24),

                        // Action Buttons Bar (Responsive Wrap)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 14,
                            alignment: WrapAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _previewPdf(company),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  side: const BorderSide(
                                    color: AppTheme.primary,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.picture_as_pdf_rounded,
                                  color: AppTheme.primary,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Preview Offer PDF',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _sending
                                    ? null
                                    : () => _sendInvite(company),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: _sending
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                Colors.white,
                                              ),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.send_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                label: Text(
                                  _sending
                                      ? 'Sending Invite...'
                                      : 'Send Invite & Offer Letter',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPrimary,
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, size: 18, color: AppTheme.textMuted),
      filled: true,
      fillColor: AppTheme.surfaceAlt,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppTheme.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppTheme.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
      ),
    );
  }
}
