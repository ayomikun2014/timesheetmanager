import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../auth/providers/auth_provider.dart';

/// Collects the personal details a paystub needs (legal name, contact
/// address) before one can be issued for this worker.
///
/// Shown two ways, exactly like [BankDetailsDialog]:
/// * [isPrompt] true — automatic after login when the profile is incomplete.
///   Mandatory: no close button, no barrier dismiss, back/pop blocked.
/// * [isPrompt] false — opened from the profile screen to edit later.
class EmploymentProfileDialog extends StatefulWidget {
  final bool isPrompt;

  const EmploymentProfileDialog({super.key, this.isPrompt = false});

  /// Convenience opener. Returns true when the profile was saved.
  static Future<bool> show(
    BuildContext context, {
    bool isPrompt = false,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: !isPrompt,
      builder: (_) => EmploymentProfileDialog(isPrompt: isPrompt),
    );
    return saved ?? false;
  }

  @override
  State<EmploymentProfileDialog> createState() =>
      _EmploymentProfileDialogState();
}

class _EmploymentProfileDialogState extends State<EmploymentProfileDialog> {
  late final TextEditingController _fullLegalName;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _city;
  late final TextEditingController _state;
  late final TextEditingController _country;
  late final TextEditingController _postalCode;

  @override
  void initState() {
    super.initState();
    final worker = context.read<AuthProvider>().currentWorker;
    _fullLegalName = TextEditingController(text: worker?.fullLegalName ?? '');
    _phone = TextEditingController(text: worker?.phone ?? '');
    _email = TextEditingController(text: worker?.email ?? '');
    _address = TextEditingController(text: worker?.address ?? '');
    _city = TextEditingController(text: worker?.city ?? '');
    _state = TextEditingController(text: worker?.state ?? '');
    _country = TextEditingController(text: worker?.country ?? '');
    _postalCode = TextEditingController(text: worker?.postalCode ?? '');
  }

  @override
  void dispose() {
    _fullLegalName.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    _city.dispose();
    _state.dispose();
    _country.dispose();
    _postalCode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final auth = context.read<AuthProvider>();
    final error = await auth.updateEmploymentProfile(
      fullLegalName: _fullLegalName.text,
      phone: _phone.text,
      email: _email.text,
      address: _address.text,
      city: _city.text,
      state: _state.text,
      country: _country.text,
      postalCode: _postalCode.text,
    );

    if (!mounted) return;

    if (error == null) {
      Navigator.pop(context, true);
    } else {
      await showWebAlert(
        context,
        title: 'Could Not Save',
        message: error,
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return PopScope(
      canPop: !widget.isPrompt,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 26, 26, 0),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.badge_rounded,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.isPrompt
                            ? 'Complete Your Details'
                            : 'Update Your Details',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (!widget.isPrompt)
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context, false),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(26, 0, 26, 26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.info.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: AppTheme.info,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                widget.isPrompt
                                    ? 'This information is required before you '
                                          'can continue, and is used on your '
                                          'paystub.'
                                    : 'Used on your paystub and payroll '
                                          'records.',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.info,
                                  fontWeight: FontWeight.w500,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      const _SectionLabel('PERSONAL INFORMATION'),
                      const SizedBox(height: 10),
                      CustomTextField(
                        label: 'Full Legal Name',
                        hint: 'As it should appear on official documents',
                        controller: _fullLegalName,
                      ),
                      const SizedBox(height: 20),

                      const _SectionLabel('CONTACT INFORMATION'),
                      const SizedBox(height: 10),
                      CustomTextField(
                        label: 'Phone Number',
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 14),
                      CustomTextField(
                        label: 'Email Address',
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 14),
                      CustomTextField(
                        label: 'Residential Address',
                        controller: _address,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: CustomTextField(
                              label: 'City',
                              controller: _city,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: CustomTextField(
                              label: 'State',
                              controller: _state,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: CustomTextField(
                              label: 'Country',
                              controller: _country,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: CustomTextField(
                              label: 'Postal Code (optional)',
                              controller: _postalCode,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),

                      CustomButton(
                        label: 'Save',
                        icon: Icons.check_rounded,
                        isLoading: auth.isLoading,
                        onPressed: _save,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: AppTheme.textMuted,
      ),
    );
  }
}
