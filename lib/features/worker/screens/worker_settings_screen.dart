import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/copyable_text.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../notifications/widgets/push_notification_settings.dart';

/// Everything the worker can configure about their own account:
/// notifications and their password. Payments live in their own section.
class WorkerSettingsScreen extends StatelessWidget {
  const WorkerSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final worker = context.watch<AuthProvider>().currentWorker;

    if (worker == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Notification Card
              CustomCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Notifications',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 16),
                    PushNotificationSettings(recipientId: worker.workerId),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Expandable Change Password Card
              const _ExpandableSettingCard(
                icon: Icons.lock_rounded,
                title: 'Change Password',
                subtitle: 'Update your login password securely',
                child: _ChangePasswordCardContent(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expandable card wrapper for worker settings.
class _ExpandableSettingCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  const _ExpandableSettingCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: false,
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppTheme.primary, size: 20),
            ),
            title: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppTheme.textPrimary,
              ),
            ),
            subtitle: Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary,
              ),
            ),
            children: [child],
          ),
        ),
      ),
    );
  }
}

/// Inline change password form inside the expandable setting card.
class _ChangePasswordCardContent extends StatefulWidget {
  const _ChangePasswordCardContent();

  @override
  State<_ChangePasswordCardContent> createState() =>
      _ChangePasswordCardContentState();
}

class _ChangePasswordCardContentState
    extends State<_ChangePasswordCardContent> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_current.text.trim().isEmpty) {
      await showWebAlert(
        context,
        title: 'Current Password Required',
        message: 'Please enter your current password.',
        type: AlertType.warning,
      );
      return;
    }

    if (_next.text.trim().length < 4) {
      await showWebAlert(
        context,
        title: 'Password Too Short',
        message: 'New password must be at least 4 characters long.',
        type: AlertType.warning,
      );
      return;
    }

    if (_next.text != _confirm.text) {
      await showWebAlert(
        context,
        title: 'Passwords Do Not Match',
        message: 'The new password and confirmation must match.',
        type: AlertType.warning,
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final error = await auth.changePassword(
      currentPassword: _current.text,
      newPassword: _next.text,
    );

    if (!mounted) return;

    if (error == null) {
      _current.clear();
      _next.clear();
      _confirm.clear();
      await showWebAlert(
        context,
        title: 'Password Changed',
        message: 'Use your new password the next time you sign in.',
        type: AlertType.success,
      );
    } else {
      await showWebAlert(
        context,
        title: 'Could Not Change Password',
        message: error,
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        CustomTextField(
          label: 'Current Password',
          hint: 'Enter your current password',
          controller: _current,
          obscureText: _obscure,
          prefixIcon: const Icon(
            Icons.lock_outline_rounded,
            color: AppTheme.primary,
            size: 20,
          ),
          suffixIcon: IconButton(
            icon: Icon(
              _obscure
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              size: 20,
              color: AppTheme.textMuted,
            ),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        const SizedBox(height: 14),
        CustomTextField(
          label: 'New Password',
          hint: 'At least 4 characters',
          controller: _next,
          obscureText: _obscure,
          prefixIcon: const Icon(
            Icons.lock_rounded,
            color: AppTheme.primary,
            size: 20,
          ),
        ),
        const SizedBox(height: 14),
        CustomTextField(
          label: 'Confirm New Password',
          hint: 'Re-enter new password',
          controller: _confirm,
          obscureText: _obscure,
          prefixIcon: const Icon(
            Icons.lock_reset_rounded,
            color: AppTheme.primary,
            size: 20,
          ),
        ),
        const SizedBox(height: 20),
        CustomButton(
          label: 'Update Password',
          icon: Icons.shield_rounded,
          isLoading: auth.isLoading,
          onPressed: _save,
        ),
      ],
    );
  }
}

/// A labelled value row, used across settings cards.
class ProfileDetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool copyable;

  const ProfileDetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.copyable = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppTheme.textSecondary),
          const SizedBox(width: 12),
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: copyable && value.trim().isNotEmpty
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: CopyableText(
                      text: value,
                      label: label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  )
                : Text(
                    value,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
