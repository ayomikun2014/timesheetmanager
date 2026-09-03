import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../auth/providers/auth_provider.dart';

/// Collects the bank details the admin needs in order to pay this worker.
///
/// Shown two ways:
/// * [isPrompt] true — automatically after login when details are missing.
///   Mandatory: no close button, no barrier dismiss, and back/pop is blocked,
///   so the only way out is to fill it in.
/// * [isPrompt] false — opened from the profile screen to edit later, and
///   freely cancellable.
class BankDetailsDialog extends StatefulWidget {
  final bool isPrompt;

  const BankDetailsDialog({super.key, this.isPrompt = false});

  /// Convenience opener. Returns true when details were saved.
  static Future<bool> show(
    BuildContext context, {
    bool isPrompt = false,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      // The post-login prompt can't be tapped away — payroll can't pay anyone
      // without these details.
      barrierDismissible: !isPrompt,
      builder: (_) => BankDetailsDialog(isPrompt: isPrompt),
    );
    return saved ?? false;
  }

  @override
  State<BankDetailsDialog> createState() => _BankDetailsDialogState();
}

class _BankDetailsDialogState extends State<BankDetailsDialog> {
  late final TextEditingController _accountName;
  late final TextEditingController _accountNumber;
  late final TextEditingController _bankName;

  @override
  void initState() {
    super.initState();
    final worker = context.read<AuthProvider>().currentWorker;
    _accountName = TextEditingController(text: worker?.accountName ?? '');
    _accountNumber = TextEditingController(text: worker?.accountNumber ?? '');
    _bankName = TextEditingController(text: worker?.bankName ?? '');
  }

  @override
  void dispose() {
    _accountName.dispose();
    _accountNumber.dispose();
    _bankName.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final auth = context.read<AuthProvider>();
    final error = await auth.updateBankDetails(
      accountName: _accountName.text,
      accountNumber: _accountNumber.text,
      bankName: _bankName.text,
    );

    if (!mounted) return;

    if (error == null) {
      // Saving is the whole job — close and get out of the way rather than
      // stacking a confirmation the worker has to dismiss as well.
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
      // Blocks the system/browser back gesture for the mandatory prompt.
      canPop: !widget.isPrompt,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.account_balance_rounded,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.isPrompt
                            ? 'Add Your Account Details'
                            : 'Update Account Details',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    // No way out of the mandatory prompt except filling it in.
                    if (!widget.isPrompt)
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context, false),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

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
                              ? 'Your bank details are required before you can '
                                    'continue. Please fill them in to be paid.'
                              : 'These details are used to pay you.',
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

                CustomTextField(
                  label: 'Account Name',
                  hint: 'Name exactly as it appears on the account',
                  controller: _accountName,
                  prefixIcon: const Icon(
                    Icons.person_rounded,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(height: 14),
                CustomTextField(
                  label: 'Account Number',
                  hint: 'e.g. 0123456789',
                  controller: _accountNumber,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  prefixIcon: const Icon(
                    Icons.numbers_rounded,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(height: 14),
                CustomTextField(
                  label: 'Bank Name',
                  hint: 'e.g. Access Bank',
                  controller: _bankName,
                  prefixIcon: const Icon(
                    Icons.account_balance_rounded,
                    color: AppTheme.primary,
                    size: 20,
                  ),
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
      ),
    );
  }
}
