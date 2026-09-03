import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'user_avatar.dart';

/// A single actionable item inside the [ProfileMenu] dropdown.
class ProfileMenuAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  const ProfileMenuAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });
}

/// A modern nav-bar account control: a gradient avatar (with optional name and
/// role) that opens a rich dropdown card — user header plus actions such as
/// "View Profile" and "Logout".
///
/// Reused across the worker portal and admin panel for a consistent account
/// experience.
class ProfileMenu extends StatelessWidget {
  final String name;
  final String subtitle;
  final String? imageUrl;
  final List<ProfileMenuAction> actions;

  /// When true (desktop) the trigger also shows the name + role next to the
  /// avatar; on compact widths only the avatar is shown.
  final bool showDetails;

  const ProfileMenu({
    super.key,
    required this.name,
    required this.subtitle,
    required this.actions,
    this.imageUrl,
    this.showDetails = true,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      offset: const Offset(0, 8),
      tooltip: 'Account',
      splashRadius: 24,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppTheme.cardBorder),
      ),
      color: Colors.white,
      elevation: 0,
      onSelected: (i) => actions[i].onTap(),
      itemBuilder: (context) => [
        PopupMenuItem<int>(
          enabled: false,
          padding: EdgeInsets.zero,
          child: _MenuHeader(
            name: name,
            subtitle: subtitle,
            imageUrl: imageUrl,
          ),
        ),
        const PopupMenuItem<int>(
          enabled: false,
          height: 1,
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Divider(height: 1, color: AppTheme.divider),
        ),
        for (int i = 0; i < actions.length; i++)
          PopupMenuItem<int>(
            value: i,
            child: _MenuRow(action: actions[i]),
          ),
      ],
      child: Container(
        padding: EdgeInsets.fromLTRB(6, 6, showDetails ? 14 : 6, 6),
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: AppTheme.cardBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UserAvatar(name: name, imageUrl: imageUrl, size: 34, fontSize: 13),
            if (showDetails) ...[
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: AppTheme.textPrimary,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: AppTheme.textSecondary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  final String name;
  final String subtitle;
  final String? imageUrl;

  const _MenuHeader({
    required this.name,
    required this.subtitle,
    this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 244,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Row(
        children: [
          UserAvatar(name: name, imageUrl: imageUrl, size: 44, fontSize: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
    );
  }
}

class _MenuRow extends StatelessWidget {
  final ProfileMenuAction action;

  const _MenuRow({required this.action});

  @override
  Widget build(BuildContext context) {
    final color = action.destructive ? AppTheme.danger : AppTheme.textPrimary;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: (action.destructive ? AppTheme.danger : AppTheme.primary)
                .withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            action.icon,
            size: 16,
            color: action.destructive ? AppTheme.danger : AppTheme.primary,
          ),
        ),
        const SizedBox(width: 12),
        Text(
          action.label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}
