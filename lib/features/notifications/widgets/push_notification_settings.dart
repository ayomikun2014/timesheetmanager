import 'package:flutter/material.dart';

import '../../../core/services/push_notification_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';

/// Controls for browser push on this device.
///
/// Push permission is per browser, not per account, and only the person at the
/// keyboard can grant it — so this surfaces the actual state rather than
/// assuming it worked. Without it a denied prompt looks identical to a working
/// setup that simply has nothing to say yet.
class PushNotificationSettings extends StatefulWidget {
  /// Audience this browser registers for — the admin audience, or a worker id.
  final String recipientId;

  const PushNotificationSettings({super.key, required this.recipientId});

  @override
  State<PushNotificationSettings> createState() =>
      _PushNotificationSettingsState();
}

class _PushNotificationSettingsState extends State<PushNotificationSettings> {
  final _push = PushNotificationService.instance;

  PushPermissionState _state = PushPermissionState.notRequested;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final state = await _push.registerIfAlreadyGranted(widget.recipientId);
    if (mounted) setState(() => _state = state);
  }

  Future<void> _enable() async {
    setState(() => _busy = true);
    // Runs from a button press on purpose: browsers expect the permission
    // prompt to follow a user gesture, and some ignore it otherwise.
    final state = await _push.requestAndRegister(widget.recipientId);
    if (!mounted) return;
    setState(() {
      _state = state;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final (color, icon, headline, detail) = switch (_state) {
      PushPermissionState.granted => (
        AppTheme.success,
        Icons.check_circle_rounded,
        'Push notifications are on',
        'This browser will alert you even when the site is closed. Keep the '
            'browser running in the background to receive them.',
      ),
      PushPermissionState.denied => (
        AppTheme.danger,
        Icons.notifications_off_rounded,
        'Blocked by this browser',
        'Notifications were declined for this site. Only you can undo that, '
            'open the padlock icon in the address bar, set Notifications to '
            'Allow, then reload and try again.',
      ),
      PushPermissionState.unsupported => (
        AppTheme.textMuted,
        Icons.help_outline_rounded,
        'Not available here',
        'This browser cannot register for push. Private/incognito windows and '
            'older browsers commonly cannot.',
      ),
      PushPermissionState.notRequested => (
        AppTheme.warning,
        Icons.notifications_active_outlined,
        'Push notifications are off',
        'Turn these on to be alerted about new submissions and account '
            'changes while the site is closed.',
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_state == PushPermissionState.notRequested)
          CustomButton(
            label: 'Enable push notifications',
            icon: Icons.notifications_active_rounded,
            isLoading: _busy,
            onPressed: _enable,
          )
        else if (_state != PushPermissionState.granted)
          CustomButton(
            label: 'Check again',
            icon: Icons.refresh_rounded,
            isSecondary: true,
            isLoading: _busy,
            onPressed: _refresh,
          ),
        const SizedBox(height: 10),
        const Text(
          'In-app notifications in the bell always work regardless of this '
          'setting; this only controls system alerts outside the site.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.35,
            color: AppTheme.textMuted,
          ),
        ),
      ],
    );
  }
}
