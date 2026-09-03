import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/utils/time_ago.dart';
import '../models/app_notification_model.dart';
import '../providers/notification_provider.dart';

/// The nav-bar notification bell, shared by the admin panel and worker portal.
///
/// Reads whichever inbox [NotificationProvider] is currently bound to, so the
/// same widget serves both roles without knowing which one it is in.
class NotificationBell extends StatelessWidget {
  /// Called when a notification is tapped, after the popup has closed — lets
  /// each shell (worker/admin) decide where "open this" actually goes, since
  /// that differs by role.
  final void Function(AppNotificationModel notification)? onNotificationTap;

  const NotificationBell({super.key, this.onNotificationTap});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<NotificationProvider>();
    final unread = provider.unreadCount;

    // Leave room on narrow screens rather than letting the panel run off-edge.
    final panelWidth = (MediaQuery.sizeOf(context).width - 32).clamp(
      240.0,
      380.0,
    );

    return PopupMenuButton<void>(
      tooltip: 'Notifications',
      offset: const Offset(0, 8),
      position: PopupMenuPosition.under,
      elevation: 0,
      color: Colors.white,
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppTheme.cardBorder),
      ),
      // Opening the panel is the read signal — the same gesture that shows the
      // items clears their badge.
      onOpened: provider.markAllRead,
      itemBuilder: (context) => [
        PopupMenuItem<void>(
          enabled: false,
          padding: EdgeInsets.zero,
          // The provider is handed over rather than looked up: menu items are
          // built into an overlay route, whose context is the Navigator's and
          // need not sit below this widget's providers.
          child: _NotificationPanel(
            provider: provider,
            width: panelWidth,
            onTap: onNotificationTap,
          ),
        ),
      ],
      child: _BellIcon(unread: unread),
    );
  }
}

class _BellIcon extends StatelessWidget {
  final int unread;

  const _BellIcon({required this.unread});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      // The badge sits proud of the pill, so it must not be clipped.
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Icon(
            unread > 0
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            size: 20,
            color: unread > 0 ? AppTheme.primary : AppTheme.textSecondary,
          ),
          if (unread > 0)
            Positioned(
              top: 4,
              right: 2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                constraints: const BoxConstraints(minWidth: 16),
                height: 16,
                decoration: BoxDecoration(
                  color: AppTheme.danger,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppTheme.surfaceAlt, width: 1.5),
                ),
                child: Center(
                  child: Text(
                    // Past 9 the exact number stops mattering and starts
                    // stretching the pill.
                    unread > 9 ? '9+' : '$unread',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationPanel extends StatelessWidget {
  final NotificationProvider provider;
  final double width;
  final void Function(AppNotificationModel notification)? onTap;

  const _NotificationPanel({
    required this.provider,
    required this.width,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Listens directly, so an item arriving while the panel is open still
    // shows up without depending on an inherited lookup.
    return ListenableBuilder(
      listenable: provider,
      builder: (context, _) => _buildPanel(),
    );
  }

  Widget _buildPanel() {
    final items = provider.items;

    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Text(
                  'Notifications',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                if (items.isNotEmpty)
                  Text(
                    '${items.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textMuted,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppTheme.divider),
          if (provider.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (provider.error != null)
            const _InboxError()
          else if (items.isEmpty)
            const _EmptyInbox()
          else
            ConstrainedBox(
              // Tall enough to browse, short enough to stay a dropdown.
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: AppTheme.divider),
                itemBuilder: (context, i) => _NotificationTile(
                  notification: items[i],
                  viewerId: provider.viewerId,
                  onTap: onTap == null
                      ? null
                      : () {
                          // Close the popup first — the destination screen
                          // should be what's on top, not the panel over it.
                          Navigator.of(context).pop();
                          onTap!(items[i]);
                        },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown when the inbox query itself fails.
///
/// Distinct from the empty state on purpose: a broken listener and a quiet
/// week look identical otherwise, which makes a real fault invisible.
class _InboxError extends StatelessWidget {
  const _InboxError();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_rounded, size: 26, color: AppTheme.danger),
          SizedBox(height: 10),
          Text(
            "Can't load notifications",
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: AppTheme.textPrimary,
            ),
          ),
          SizedBox(height: 3),
          Text(
            'The connection to your inbox failed. Check your network, then '
            'reload the page.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyInbox extends StatelessWidget {
  const _EmptyInbox();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.notifications_off_outlined,
              size: 28,
              color: AppTheme.textMuted,
            ),
            SizedBox(height: 10),
            Text(
              'Nothing yet',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
            SizedBox(height: 3),
            Text(
              'Activity will show up here as it happens.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotificationModel notification;
  final String viewerId;
  final VoidCallback? onTap;

  const _NotificationTile({
    required this.notification,
    required this.viewerId,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isUnread = !notification.isReadBy(viewerId);
    final accent = _accentFor(notification.type);

    final content = Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      color: isUnread ? AppTheme.primary.withValues(alpha: 0.04) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_iconFor(notification.type), size: 16, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        notification.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isUnread
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    if (isUnread)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(left: 6),
                        decoration: const BoxDecoration(
                          color: AppTheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  notification.message,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  timeAgo(notification.timestamp),
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}

IconData _iconFor(NotificationType type) => switch (type) {
  NotificationType.workSubmitted => Icons.post_add_rounded,
  NotificationType.workUpdated => Icons.edit_note_rounded,
  NotificationType.workDeleted => Icons.delete_outline_rounded,
  NotificationType.workerRegistered => Icons.person_add_alt_1_rounded,
  NotificationType.bankDetailsUpdated => Icons.account_balance_rounded,
  NotificationType.profileUpdated => Icons.badge_outlined,
  NotificationType.paymentMade => Icons.payments_rounded,
  NotificationType.paystubReady => Icons.receipt_long_rounded,
  NotificationType.shiftScheduled => Icons.event_available_rounded,
  NotificationType.shiftCancelled => Icons.event_busy_rounded,
  NotificationType.shiftStartingSoon ||
  NotificationType.shiftEndingSoon => Icons.alarm_rounded,
  NotificationType.shiftStarted => Icons.play_circle_outline_rounded,
  NotificationType.shiftEnded => Icons.stop_circle_outlined,
  NotificationType.passwordReset => Icons.lock_reset_rounded,
  NotificationType.accountDisabled => Icons.block_rounded,
  NotificationType.general => Icons.notifications_none_rounded,
};

Color _accentFor(NotificationType type) => switch (type) {
  NotificationType.paymentMade ||
  NotificationType.paystubReady => AppTheme.success,
  NotificationType.shiftScheduled => AppTheme.accent,
  NotificationType.workDeleted ||
  NotificationType.shiftCancelled ||
  NotificationType.accountDisabled => AppTheme.danger,
  NotificationType.passwordReset ||
  NotificationType.workUpdated ||
  NotificationType.shiftStartingSoon ||
  NotificationType.shiftEndingSoon => AppTheme.warning,
  NotificationType.workerRegistered ||
  NotificationType.bankDetailsUpdated => AppTheme.info,
  NotificationType.shiftStarted => AppTheme.success,
  _ => AppTheme.primary,
};
