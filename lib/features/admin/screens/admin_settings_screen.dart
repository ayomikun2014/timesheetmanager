import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/models/worker_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../notifications/models/app_notification_model.dart';
import '../../notifications/widgets/push_notification_settings.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../widgets/clear_data_dialog.dart';
import '../../projects/widgets/projects_settings_section.dart';

class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  final AbstractDatabaseService _db = FirestoreService();

  List<String> _clients = List.from(AppConstants.defaultAccounts);

  final TextEditingController _clientController = TextEditingController();

  final TextEditingController _currentPinController = TextEditingController();
  final TextEditingController _newPinController = TextEditingController();
  final TextEditingController _confirmPinController = TextEditingController();

  bool _isLoading = true;
  bool _isSavingPin = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _clientController.dispose();
    _currentPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = await _db.getAppSettings();

    if (!mounted) return;
    setState(() {
      final clients = settings['clientNames'];
      _clients = (clients == null || clients.isEmpty)
          ? List.from(AppConstants.defaultAccounts)
          : clients;
      _isLoading = false;
    });
  }

  Future<void> _saveSettings() async {
    // The project list is owned by the projects collection now and only
    // mirrored into settings. Re-read it at save time so editing the account
    // list can never write back a stale copy and undo a project change.
    final current = await _db.getAppSettings();
    final projects = current['projectsList'];
    await _db.saveAppSettings(
      clientNames: _clients,
      projectsList: (projects == null || projects.isEmpty)
          ? List.from(AppConstants.defaultProjects)
          : projects,
    );

    if (mounted) {
      await showWebAlert(
        context,
        title: 'Settings Saved',
        message: 'Categories updated successfully!',
        type: AlertType.success,
      );
    }
  }

  void _addItem(List<String> list, TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isNotEmpty && !list.contains(text)) {
      setState(() {
        list.add(text);
        controller.clear();
      });
      _saveSettings();
    }
  }

  void _removeItem(List<String> list, String item) async {
    if (list.length <= 1) {
      await showWebAlert(
        context,
        title: 'Validation Notice',
        message: 'At least one item must remain in the category.',
        type: AlertType.warning,
      );
      return;
    }
    setState(() {
      list.remove(item);
    });
    _saveSettings();
  }

  Future<void> _handleChangePin() async {
    final curPin = _currentPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (curPin.isEmpty) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: 'Please enter your current PIN.',
        type: AlertType.warning,
      );
      return;
    }

    if (newPin.isEmpty) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: 'Please enter a new PIN.',
        type: AlertType.warning,
      );
      return;
    }

    if (newPin != confirmPin) {
      await showWebAlert(
        context,
        title: 'PIN Mismatch',
        message: 'New PIN and Confirm New PIN do not match. Please verify.',
        type: AlertType.error,
      );
      return;
    }

    setState(() => _isSavingPin = true);
    final auth = context.read<AuthProvider>();
    final error = await auth.changeAdminPin(currentPin: curPin, newPin: newPin);
    setState(() => _isSavingPin = false);

    if (!mounted) return;

    if (error == null) {
      _currentPinController.clear();
      _newPinController.clear();
      _confirmPinController.clear();
      await showWebAlert(
        context,
        title: 'PIN Updated',
        message: 'Your PIN has been updated successfully!',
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

  void _openResetPassword(WorkerModel worker) {
    showDialog(
      context: context,
      builder: (_) => _ResetWorkerPasswordDialog(worker: worker),
    );
  }

  Future<void> _handleToggleSuspend(WorkerModel worker) async {
    final displayName = NameUtils.display(worker.username);
    final suspending = worker.active;

    final confirmed = await showWebConfirm(
      context,
      title: suspending ? 'Suspend Worker?' : 'Reactivate Worker?',
      message: suspending
          ? '$displayName will not be able to sign in until reactivated. '
                'They will be told to contact you.'
          : '$displayName will be able to sign in again immediately.',
      confirmLabel: suspending ? 'Suspend' : 'Reactivate',
      destructive: suspending,
    );
    if (confirmed != true || !mounted) return;

    try {
      await _db.setWorkerActiveStatus(worker.workerId, !suspending);
    } catch (e) {
      if (!mounted) return;
      await showWebAlert(
        context,
        title: 'Could Not Update Worker',
        message: '$e',
        type: AlertType.error,
      );
    }
  }

  Future<void> _handleDeleteWorker(WorkerModel worker) async {
    final displayName = NameUtils.display(worker.username);

    final confirmed = await showWebConfirm(
      context,
      title: 'Delete Account?',
      message:
          "$displayName's account will be permanently removed, their name, "
          'password, and bank and personal details. This cannot be undone '
          'and there is no backup. Their existing timesheet and payroll '
          'history is kept.',
      confirmLabel: 'Delete Account',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    try {
      await _db.deleteWorker(worker);
    } catch (e) {
      if (!mounted) return;
      await showWebAlert(
        context,
        title: 'Could Not Delete Worker',
        message: '$e',
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      // Skeleton rather than a spinner, matching the rest of the app.
      return const AppPageSkeleton(hero: false, statTiles: 0, tableRows: 4);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ExpandableSettingCard(
                icon: Icons.notifications_active_rounded,
                title: 'Push Notifications',
                subtitle:
                    'Get alerted on this device even when the site is closed',
                child: const PushNotificationSettings(
                  recipientId: AppNotificationModel.adminAudience,
                ),
              ),
              const SizedBox(height: 12),

              _ExpandableSettingCard(
                icon: Icons.lock_rounded,
                title: 'Change PIN',
                subtitle: 'Update your security PIN used for logging in',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CustomTextField(
                      label: 'Current PIN',
                      hint: 'Enter current PIN',
                      controller: _currentPinController,
                      obscureText: true,
                    ),
                    const SizedBox(height: 14),
                    CustomTextField(
                      label: 'New PIN',
                      hint: 'Enter new PIN',
                      controller: _newPinController,
                      obscureText: true,
                    ),
                    const SizedBox(height: 14),
                    CustomTextField(
                      label: 'Confirm New PIN',
                      hint: 'Re-enter new PIN',
                      controller: _confirmPinController,
                      obscureText: true,
                    ),
                    const SizedBox(height: 20),
                    CustomButton(
                      label: 'Change PIN',
                      icon: Icons.shield_rounded,
                      isLoading: _isSavingPin,
                      onPressed: _handleChangePin,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Expandable Card: Accounts / Clients List
              _ExpandableSettingCard(
                icon: Icons.business_center_rounded,
                title: 'Accounts List',
                subtitle: 'Manage the accounts workers can log work against',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CustomTextField(
                      label: 'New Account / Client Name',
                      hint: 'e.g. Acme Corp',
                      controller: _clientController,
                    ),
                    const SizedBox(height: 14),
                    CustomButton(
                      label: 'Add Account / Client',
                      icon: Icons.add_rounded,
                      onPressed: () => _addItem(_clients, _clientController),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _clients.map((item) {
                        return Chip(
                          label: Text(item),
                          deleteIcon: const Icon(Icons.close_rounded, size: 16),
                          onDeleted: () => _removeItem(_clients, item),
                          backgroundColor: AppTheme.background,
                          side: const BorderSide(color: AppTheme.cardBorder),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Expandable Card: Projects and their pay cycles
              const _ExpandableSettingCard(
                icon: Icons.folder_rounded,
                title: 'Projects & Pay Cycles',
                subtitle: 'How often each project pays, and who can log to it',
                child: ProjectsSettingsSection(),
              ),
              const SizedBox(height: 16),

              // Worker management: suspend, delete, reset password
              _ExpandableSettingCard(
                icon: Icons.manage_accounts_rounded,
                title: 'Worker Management',
                subtitle: 'Suspend, delete or reset a worker\'s password',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Suspending blocks sign-in until reactivated. Deleting '
                      'removes the account permanently, timesheet and '
                      'payroll history are kept, but the account itself '
                      'cannot be recovered.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    StreamBuilder<List<WorkerModel>>(
                      stream: _db.streamAllWorkers(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: SkeletonLine(widthFactor: 0.6),
                          );
                        }

                        final workers = [...snapshot.data!]
                          ..sort(
                            (a, b) => a.username.toLowerCase().compareTo(
                              b.username.toLowerCase(),
                            ),
                          );

                        if (workers.isEmpty) {
                          return const Text(
                            'No worker accounts yet.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.textMuted,
                            ),
                          );
                        }

                        return Column(
                          children: [
                            for (final worker in workers)
                              _WorkerManagementRow(
                                worker: worker,
                                onResetPassword: () =>
                                    _openResetPassword(worker),
                                onToggleSuspend: () =>
                                    _handleToggleSuspend(worker),
                                onDelete: () => _handleDeleteWorker(worker),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Maintenance — last on the page, since it is the one card
              // here that destroys rather than configures.
              _ExpandableSettingCard(
                icon: Icons.cleaning_services_rounded,
                title: 'Clear Data',
                subtitle: 'Permanently delete timesheets, payroll and history',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Wipes accumulated operational data — useful for '
                      'clearing out test entries before going live. Worker '
                      'accounts, the company profile, your PIN and the '
                      'account/project lists are never affected.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Requires typing DELETE and the security key.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.warningDark,
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => ClearDataDialog.show(context),
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: const Text('Choose Data to Clear'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.danger,
                        side: BorderSide(
                          color: AppTheme.danger.withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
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
    );
  }
}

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

/// One worker in the management list: who they are, whether they're
/// suspended, and the menu to reset their password, suspend, or delete them.
class _WorkerManagementRow extends StatelessWidget {
  final WorkerModel worker;
  final VoidCallback onResetPassword;
  final VoidCallback onToggleSuspend;
  final VoidCallback onDelete;

  const _WorkerManagementRow({
    required this.worker,
    required this.onResetPassword,
    required this.onToggleSuspend,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          UserAvatar(
            name: NameUtils.display(worker.username),
            size: 32,
            fontSize: 12,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  NameUtils.display(worker.username),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  worker.active ? 'Active' : 'Suspended',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: worker.active
                        ? AppTheme.textSecondary
                        : AppTheme.danger,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<_WorkerAction>(
            tooltip: 'Manage worker',
            icon: const Icon(
              Icons.more_vert_rounded,
              color: AppTheme.textSecondary,
            ),
            onSelected: (action) {
              switch (action) {
                case _WorkerAction.resetPassword:
                  onResetPassword();
                case _WorkerAction.toggleSuspend:
                  onToggleSuspend();
                case _WorkerAction.delete:
                  onDelete();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: _WorkerAction.resetPassword,
                child: ListTile(
                  leading: Icon(Icons.lock_reset_rounded, size: 18),
                  title: Text('Reset Password'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: _WorkerAction.toggleSuspend,
                child: ListTile(
                  leading: Icon(
                    worker.active
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 18,
                  ),
                  title: Text(worker.active ? 'Suspend' : 'Reactivate'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: _WorkerAction.delete,
                child: ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppTheme.danger,
                  ),
                  title: Text(
                    'Delete Account',
                    style: TextStyle(color: AppTheme.danger),
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _WorkerAction { resetPassword, toggleSuspend, delete }

/// Sets a new password for a worker on the admin's authority. There is no
/// "current password" step — the point is that nobody knows it any more.
class _ResetWorkerPasswordDialog extends StatefulWidget {
  final WorkerModel worker;

  const _ResetWorkerPasswordDialog({required this.worker});

  @override
  State<_ResetWorkerPasswordDialog> createState() =>
      _ResetWorkerPasswordDialogState();
}

class _ResetWorkerPasswordDialogState
    extends State<_ResetWorkerPasswordDialog> {
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  final AuthService _authService = AuthService();
  bool _obscure = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_next.text != _confirm.text) {
      await showWebAlert(
        context,
        title: 'Passwords Do Not Match',
        message: 'The new password and confirmation must match.',
        type: AlertType.warning,
      );
      return;
    }

    setState(() => _isSaving = true);
    final error = await _authService.resetWorkerPassword(
      worker: widget.worker,
      newPassword: _next.text,
    );
    if (mounted) setState(() => _isSaving = false);

    if (!mounted) return;

    if (error == null) {
      Navigator.pop(context);
      await showWebAlert(
        context,
        title: 'Password Reset',
        message:
            'Give ${NameUtils.display(widget.worker.username)} their new '
            'password. They can change it from their profile once signed in.',
        type: AlertType.success,
      );
    } else {
      await showWebAlert(
        context,
        title: 'Could Not Reset Password',
        message: error,
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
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
                      Icons.lock_reset_rounded,
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Reset Password',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          NameUtils.display(widget.worker.username),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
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
                label: 'New Password',
                hint: 'At least 4 characters',
                controller: _next,
                obscureText: _obscure,
                prefixIcon: const Icon(
                  Icons.lock_rounded,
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
              const SizedBox(height: 24),
              CustomButton(
                label: 'Reset Password',
                icon: Icons.check_circle_rounded,
                isLoading: _isSaving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
