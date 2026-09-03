import 'package:flutter/material.dart';

import '../../../core/services/push_notification_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';

/// Modal dialog presented to users and admins who have not enabled browser
/// push notifications yet.
///
/// Has explicit [Enable] and [Dismiss] (Not Now) buttons so users can decide
/// whether to grant push permissions or postpone.
class PushNotificationPromptDialog extends StatefulWidget {
  final String recipientId;

  const PushNotificationPromptDialog({
    super.key,
    required this.recipientId,
  });

  /// Shows the dialog and returns `true` if enabled, or `false` if dismissed or failed.
  static Future<bool> show(
    BuildContext context, {
    required String recipientId,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => PushNotificationPromptDialog(recipientId: recipientId),
    );
    return result ?? false;
  }

  @override
  State<PushNotificationPromptDialog> createState() =>
      _PushNotificationPromptDialogState();
}

class _PushNotificationPromptDialogState
    extends State<PushNotificationPromptDialog> {
  bool _loading = false;
  String? _errorMessage;

  Future<void> _enable() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    final res = await PushNotificationService.instance
        .requestAndRegister(widget.recipientId);

    if (!mounted) return;

    if (res == PushPermissionState.granted) {
      Navigator.of(context).pop(true);
    } else if (res == PushPermissionState.denied) {
      setState(() {
        _loading = false;
        _errorMessage =
            'Notifications were blocked by your browser settings. You can allow them anytime in site settings.';
      });
    } else {
      setState(() {
        _loading = false;
        _errorMessage =
            "Your browser didn't confirm the permission within 30 seconds. "
            'Check for a permission icon in the address bar, or look for '
            '"Notifications" under this site\'s settings (click the padlock '
            'icon) and allow it there.';
      });
    }
  }

  void _dismiss() {
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.notifications_active_rounded,
                  size: 38,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Enable System Notifications',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Receive real-time alerts for work submissions, schedule shifts, timesheet approvals, and payout updates even when the site is closed.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 1.45,
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.touch_app_rounded,
                        color: AppTheme.info,
                        size: 18,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Look for a permission prompt near your address '
                          'bar and click Allow. Some browsers show it there '
                          'rather than in this window.',
                          style: TextStyle(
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
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppTheme.danger.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AppTheme.danger,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.danger,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _loading ? null : _dismiss,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        side: BorderSide(
                          color: AppTheme.cardBorder.withValues(alpha: 0.8),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Dismiss',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CustomButton(
                      label: 'Enable',
                      icon: Icons.check_circle_rounded,
                      isLoading: _loading,
                      onPressed: _enable,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
