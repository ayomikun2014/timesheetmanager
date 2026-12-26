import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/storage_service.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../admin/widgets/stat_card.dart';
import '../../auth/models/worker_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/services/firestore_service.dart';
import '../../../shared/utils/week_helper.dart';
import '../../payroll/models/paystub_model.dart';
import '../../payroll/utils/payroll_format.dart';
import '../widgets/bank_details_dialog.dart';
import '../widgets/employment_profile_dialog.dart';

/// High-fidelity, modern profile showcase for workers.
/// Displays identity, membership badges, employment details,
/// payout info summary, and headline stats. Edits happen in Settings.
class WorkerProfileScreen extends StatelessWidget {
  final VoidCallback? onNavigateToSettings;

  const WorkerProfileScreen({super.key, this.onNavigateToSettings});

  @override
  Widget build(BuildContext context) {
    final worker = context.watch<AuthProvider>().currentWorker;

    if (worker == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final displayName = NameUtils.display(worker.username);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hero Profile Banner
              Container(
                padding: const EdgeInsets.fromLTRB(28, 36, 28, 30),
                decoration: BoxDecoration(
                  gradient: AppTheme.primaryGradient,
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  boxShadow: AppTheme.softGlow(AppTheme.primary),
                ),
                child: Column(
                  children: [
                    _ProfileAvatarHeader(
                      worker: worker,
                      displayName: displayName,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          displayName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Edit Display Name',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.edit_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          onPressed: () => showDialog(
                            context: context,
                            builder: (_) => const _EditProfileDialog(),
                          ),
                        ),
                      ],
                    ),
                    if (worker.fullLegalName.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        worker.fullLegalName,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Colors.white.withValues(alpha: 0.85),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _HeroPill(
                          icon: Icons.badge_rounded,
                          label: worker.workerCode.isNotEmpty
                              ? 'ID: ${worker.workerCode}'
                              : 'Worker',
                        ),
                        _HeroPill(
                          icon: worker.active
                              ? Icons.verified_user_rounded
                              : Icons.pause_circle_rounded,
                          label: worker.active ? 'Active Status' : 'Inactive',
                          tint: worker.active
                              ? AppTheme.success
                              : AppTheme.textMuted,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Headline Stats Row (Member Since, Last Week Payment, Total Payment)
              StreamBuilder<List<PaystubModel>>(
                stream: FirestoreService().streamWorkerPaystubs(
                  worker.workerId,
                ),
                builder: (context, snapshot) {
                  final paystubs = snapshot.data ?? [];
                  final totalPayment = paystubs.fold<double>(
                    0.0,
                    (sum, p) => sum + p.payrollSnapshot.netPay,
                  );

                  final currentWeekId = WeekHelper.getWeekId(DateTime.now());
                  final lastWeekId = WeekHelper.getWeekId(
                    DateTime.now().subtract(const Duration(days: 7)),
                  );

                  final lastWeekStub =
                      paystubs
                          .where((p) => p.weekId == lastWeekId)
                          .firstOrNull ??
                      paystubs
                          .where((p) => p.weekId != currentWeekId)
                          .firstOrNull;

                  final lastWeekPayment =
                      lastWeekStub?.payrollSnapshot.netPay ?? 0.0;

                  return Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          title: 'Member Since',
                          value: DateFormat(
                            'MMM yyyy',
                          ).format(worker.createdAt),
                          subtitle: DateFormat(
                            'd MMM yyyy',
                          ).format(worker.createdAt),
                          icon: Icons.calendar_today_rounded,
                          iconColor: AppTheme.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatCard(
                          title: 'Last Week Payment',
                          value: PayrollFormat.naira(lastWeekPayment),
                          subtitle: lastWeekStub != null
                              ? 'Previous payout'
                              : 'No payout yet',
                          icon: Icons.payments_rounded,
                          iconColor: AppTheme.success,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatCard(
                          title: 'Total Payment',
                          value: PayrollFormat.naira(totalPayment),
                          subtitle: 'Lifetime earnings',
                          icon: Icons.account_balance_wallet_rounded,
                          iconColor: AppTheme.primary,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),

              // Personal & Identity Card
              CustomCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.contact_mail_rounded,
                            color: AppTheme.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Identity & Contact Details',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit Personal Details',
                          icon: const Icon(
                            Icons.edit_rounded,
                            color: AppTheme.primary,
                            size: 20,
                          ),
                          onPressed: () =>
                              EmploymentProfileDialog.show(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _ProfileInfoRow(
                      icon: Icons.badge_rounded,
                      label: 'Full Legal Name',
                      value: worker.fullLegalName.isNotEmpty
                          ? worker.fullLegalName
                          : 'Not provided yet',
                    ),
                    _ProfileInfoRow(
                      icon: Icons.phone_rounded,
                      label: 'Phone Number',
                      value: worker.phone.isNotEmpty ? worker.phone : 'Not set',
                    ),
                    _ProfileInfoRow(
                      icon: Icons.email_rounded,
                      label: 'Email Address',
                      value: worker.email.isNotEmpty ? worker.email : 'Not set',
                    ),
                    _ProfileInfoRow(
                      icon: Icons.location_on_rounded,
                      label: 'Address',
                      value: _formatLocation(worker),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Payment & Direct Deposit Showcase Card
              CustomCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.success.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.account_balance_rounded,
                            color: AppTheme.success,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Payout & Direct Deposit',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit Payment Details',
                          icon: const Icon(
                            Icons.edit_rounded,
                            color: AppTheme.success,
                            size: 20,
                          ),
                          onPressed: () => BankDetailsDialog.show(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (!worker.hasBankDetails)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.warning.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.warning.withValues(alpha: 0.2),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: AppTheme.warningDark,
                              size: 20,
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'No payment account added yet. Update your payment details in Settings to receive payouts.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.warningDark,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppTheme.sidebarBg,
                              AppTheme.sidebarBg.withValues(alpha: 0.95),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: AppTheme.cardShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  worker.bankName.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.success.withValues(
                                      alpha: 0.2,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Verified Payout',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.success,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            Text(
                              _maskAccountNumber(worker.accountNumber),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 2.0,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              worker.accountName.toUpperCase(),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.7),
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatLocation(WorkerModel worker) {
    final parts = [
      worker.city,
      worker.state,
      worker.country,
    ].where((p) => p.trim().isNotEmpty).toList();
    return parts.isNotEmpty ? parts.join(', ') : 'Not set';
  }

  static String _maskAccountNumber(String number) {
    final trimmed = number.trim();
    if (trimmed.length <= 4) return trimmed;
    final last4 = trimmed.substring(trimmed.length - 4);
    return '•••• •••• $last4';
  }
}

class _ProfileInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _ProfileInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppTheme.textMuted),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? tint;

  const _HeroPill({required this.icon, required this.label, this.tint});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: tint ?? Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tint ?? Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog();

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    final worker = context.read<AuthProvider>().currentWorker;
    _nameController = TextEditingController(
      text: worker != null ? NameUtils.display(worker.username) : '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _save() async {
    final name = _nameController.text.trim();

    if (name.isEmpty) {
      await showWebAlert(
        context,
        title: 'Name Required',
        message: 'Please enter your name.',
        type: AlertType.warning,
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final error = await auth.updateProfile(newName: name);

    if (!mounted) return;

    if (error == null) {
      Navigator.pop(context);
      await showWebAlert(
        context,
        title: 'Profile Updated',
        message: 'Your display name has been updated successfully.',
        type: AlertType.success,
      );
    } else {
      await showWebAlert(
        context,
        title: 'Update Failed',
        message: error,
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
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
                      Icons.manage_accounts_rounded,
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Edit Display Name',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              CustomTextField(
                label: 'Name',
                hint: 'e.g. Funsho',
                controller: _nameController,
                prefixIcon: const Icon(
                  Icons.person_rounded,
                  color: AppTheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(height: 24),
              CustomButton(
                label: 'Save Changes',
                icon: Icons.save_rounded,
                isLoading: auth.isLoading,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileAvatarHeader extends StatefulWidget {
  final WorkerModel worker;
  final String displayName;

  const _ProfileAvatarHeader({required this.worker, required this.displayName});

  @override
  State<_ProfileAvatarHeader> createState() => _ProfileAvatarHeaderState();
}

class _ProfileAvatarHeaderState extends State<_ProfileAvatarHeader> {
  bool _isUploading = false;

  Future<void> _pickAndUploadPhoto() async {
    final storage = StorageService();
    setState(() => _isUploading = true);

    try {
      final file = await storage.pickImage();
      if (file == null) {
        if (mounted) setState(() => _isUploading = false);
        return;
      }

      final uploaded = await storage.uploadImage(file: file, folder: 'avatars');

      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final oldPath = widget.worker.photoPath;

      final error = await auth.updateProfilePhoto(
        photoUrl: uploaded.url,
        photoPath: uploaded.path,
      );

      if (error == null && oldPath.isNotEmpty && oldPath != uploaded.path) {
        await storage.deleteImage(oldPath);
      }

      if (mounted) {
        if (error != null) {
          await showWebAlert(
            context,
            title: 'Upload Failed',
            message: error,
            type: AlertType.error,
          );
        } else {
          await showWebAlert(
            context,
            title: 'Photo Updated',
            message: 'Your profile picture has been updated successfully.',
            type: AlertType.success,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await showWebAlert(
          context,
          title: 'Upload Error',
          message: 'Failed to upload image: $e',
          type: AlertType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photoUrl = widget.worker.photoUrl.trim();

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        UserAvatar(
          name: widget.displayName,
          imageUrl: photoUrl.isNotEmpty ? photoUrl : null,
          size: 96,
          fontSize: 38,
          showRing: true,
          ringColor: Colors.white.withValues(alpha: 0.85),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Material(
            color: AppTheme.surface,
            shape: const CircleBorder(),
            elevation: 4,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _isUploading ? null : _pickAndUploadPhoto,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: _isUploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(AppTheme.primary),
                        ),
                      )
                    : const Icon(
                        Icons.camera_alt_rounded,
                        size: 16,
                        color: AppTheme.primary,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
