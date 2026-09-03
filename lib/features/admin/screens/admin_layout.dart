import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../../shared/widgets/profile_menu.dart';
import '../../../shared/widgets/app_background.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../notifications/widgets/notification_bell.dart';
import '../models/company_profile_model.dart';
import 'admin_dashboard_screen.dart';
import 'admin_profile_screen.dart';
import 'admin_settings_screen.dart';
import '../../reports/screens/admin_reports_screen.dart';
import '../../payroll/screens/payroll_distribution_screen.dart';
import '../../projects/models/project_model.dart';
import '../../projects/providers/project_provider.dart';
import '../../schedule/screens/admin_schedule_screen.dart';
import 'broadcasts_screen.dart';
import 'send_invite_screen.dart';
import '../../../core/services/push_notification_service.dart';
import '../../notifications/models/app_notification_model.dart';
import '../../notifications/widgets/push_notification_prompt_dialog.dart';

class _NavItem {
  final IconData icon;
  final String label;
  final String subtitle;
  const _NavItem(this.icon, this.label, this.subtitle);
}

/// Matches Flutter's own drawer settle animation (246ms), with a little slack
/// so the incoming screen builds only once the drawer is fully closed.
const Duration _drawerSettleDuration = Duration(milliseconds: 280);

class AdminLayout extends StatefulWidget {
  const AdminLayout({super.key});

  @override
  State<AdminLayout> createState() => _AdminLayoutState();
}

class _AdminLayoutState extends State<AdminLayout> {
  /// Index of the Payroll entry in [_items]. Named because it is the one
  /// section that opens onto a choice rather than straight onto a screen.
  static const int _payrollIndex = 2;

  int _selectedIndex = 0;

  /// Which project's payroll is on screen. Null until the admin picks one,
  /// which the payroll screen reads as "the first active project".
  String? _payrollProjectId;
  final AbstractDatabaseService _db = FirestoreService();
  static bool _hasDismissedAdminNotificationPrompt = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pushState = await PushNotificationService.instance
          .registerIfAlreadyGranted(AppNotificationModel.adminAudience);
      if (pushState != PushPermissionState.granted &&
          !_hasDismissedAdminNotificationPrompt &&
          mounted) {
        final enabled = await PushNotificationPromptDialog.show(
          context,
          recipientId: AppNotificationModel.adminAudience,
        );
        if (!enabled) {
          _hasDismissedAdminNotificationPrompt = true;
        }
      }
    });
  }

  static const List<_NavItem> _items = [
    _NavItem(Icons.dashboard_rounded, 'Dashboard', 'Overview & insights'),
    _NavItem(Icons.badge_rounded, 'Profile', 'Your account & company'),
    _NavItem(
      Icons.account_balance_wallet_rounded,
      'Payroll',
      'Distribute the salary pool',
    ),
    _NavItem(Icons.event_available_rounded, 'Schedule', 'Who works when'),
    _NavItem(Icons.analytics_rounded, 'Reports', 'Export & analyse'),
    _NavItem(
      Icons.campaign_rounded,
      'Broadcasts',
      'Announce to all users',
    ),
    _NavItem(
      Icons.mark_email_read_rounded,
      'Send Invite',
      'Issue worker offer & site link',
    ),
    _NavItem(Icons.settings_rounded, 'Settings', 'Categories & config'),
  ];

  Widget _getScreen(int index) {
    switch (index) {
      case 0:
        return const AdminDashboardScreen();
      case 1:
        return const AdminProfileScreen();
      case _payrollIndex:
        // No key on purpose: the screen keeps its selected period across a
        // project switch and resolves it onto the new project's own grid, so
        // moving between projects lands on the same stretch of time.
        return PayrollDistributionScreen(projectId: _payrollProjectId);
      case 3:
        return const AdminScheduleScreen();
      case 4:
        return const AdminReportsScreen();
      case 5:
        return const BroadcastsScreen();
      case 6:
        return const SendInviteScreen();
      case 7:
        return const AdminSettingsScreen();
      default:
        return const AdminDashboardScreen();
    }
  }

  /// The section's own subtitle, except on payroll where naming the project
  /// and its cadence matters more than restating what payroll is.
  String _subtitleFor(BuildContext context, int index) {
    if (index != _payrollIndex) return _items[index].subtitle;

    final projects = context.watch<ProjectProvider>();
    final project =
        projects.byId(_payrollProjectId) ??
        (projects.activeProjects.isEmpty ? null : projects.activeProjects.first);
    if (project == null) return _items[index].subtitle;
    return '${project.name} · ${project.payCycle.label}';
  }

  void _logout() async {
    final confirmed = await showWebConfirm(
      context,
      title: 'Log Out?',
      message:
          "You're about to be signed out of the admin panel. You'll need to "
          'log back in to manage payroll, schedules, or worker accounts.',
      confirmLabel: 'Log Out',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (mounted) {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  /// True for the single frame right after a nav change, while the skeleton
  /// stands in for the incoming screen.
  bool _switching = false;

  void _select(int index) {
    final closingDrawer =
        !ResponsiveLayout.isDesktop(context) && Navigator.canPop(context);
    if (closingDrawer) Navigator.pop(context);
    if (index == _selectedIndex) return;

    // Paint the skeleton first, then build the real screen. Building a heavy
    // screen synchronously here would freeze on the old one instead — this way
    // the tap registers immediately.
    setState(() {
      _selectedIndex = index;
      _switching = true;
    });

    if (closingDrawer) {
      // Hold the skeleton until the drawer has finished sliding shut. A heavy
      // build landing mid-animation stalls it, which is why the drawer used to
      // linger on the heavier screens but snap shut on a light one.
      Future.delayed(_drawerSettleDuration, () {
        if (mounted) setState(() => _switching = false);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _switching = false);
      });
    }
  }

  /// Opens payroll for one project.
  ///
  /// Handles the case [_select] deliberately ignores — picking a different
  /// project while already on payroll is a real change even though the
  /// section index has not moved.
  void _selectPayrollProject(String projectId) {
    final changingProject = _payrollProjectId != projectId;

    if (_selectedIndex == _payrollIndex) {
      if (!ResponsiveLayout.isDesktop(context) && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      if (changingProject) {
        setState(() => _payrollProjectId = projectId);
      }
      return;
    }

    if (changingProject) _payrollProjectId = projectId;
    _select(_payrollIndex);
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveLayout.isDesktop(context);

    return StreamBuilder<CompanyProfileModel>(
      stream: _db.streamCompanyProfile(),
      builder: (context, snapshot) {
        final company = snapshot.data ?? const CompanyProfileModel();

        return AppBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            drawer: isDesktop
                ? null
                : Drawer(
                    backgroundColor: AppTheme.sidebarBg,
                    width: 264,
                    child: _Sidebar(
                      items: _items,
                      selectedIndex: _selectedIndex,
                      onSelect: _select,
                      onLogout: _logout,
                      companyName: company.displayName,
                      companyLogoUrl: company.logoUrl,
                      payrollIndex: _payrollIndex,
                      payrollProjectId: _payrollProjectId,
                      onSelectPayrollProject: _selectPayrollProject,
                    ),
                  ),
            body: Row(
              children: [
                if (isDesktop)
                  _Sidebar(
                    items: _items,
                    selectedIndex: _selectedIndex,
                    onSelect: _select,
                    onLogout: _logout,
                    companyName: company.displayName,
                    companyLogoUrl: company.logoUrl,
                    payrollIndex: _payrollIndex,
                    payrollProjectId: _payrollProjectId,
                    onSelectPayrollProject: _selectPayrollProject,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TopBar(
                        title: _items[_selectedIndex].label,
                        subtitle: _subtitleFor(context, _selectedIndex),
                        isDesktop: isDesktop,
                        companyLogoUrl: company.logoUrl,
                        onViewProfile: () => _select(1),
                        onLogout: _logout,
                      ),
                      if (snapshot.hasData && !company.isComplete)
                        _CompanyProfileWarningBanner(
                          missingFields: company.missingFields,
                          onComplete: () => _select(1),
                        ),
                      Expanded(
                        child: _switching
                            ? AppPageSkeleton(
                                hero: _selectedIndex == 0,
                                statTiles: switch (_selectedIndex) {
                                  0 => 4,
                                  1 => 0,
                                  _ => 3,
                                },
                              )
                            : _getScreen(_selectedIndex),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Non-blocking reminder shown on every admin page while the company profile
/// is missing required fields — paystubs and reports would otherwise carry
/// incomplete employer information.
class _CompanyProfileWarningBanner extends StatelessWidget {
  final List<String> missingFields;
  final VoidCallback onComplete;

  const _CompanyProfileWarningBanner({
    required this.missingFields,
    required this.onComplete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.12),
        border: Border(
          bottom: BorderSide(
            color: AppTheme.warning.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: AppTheme.warningDark,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Company Profile is incomplete (missing ${missingFields.join(', ')}). Payroll reports and paystubs will show incomplete company information.',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.warningDark,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onComplete,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                foregroundColor: AppTheme.primary,
                backgroundColor: AppTheme.primary.withValues(alpha: 0.10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 15),
              label: const Text(
                'Complete Company Profile',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────── Top bar ──────
class _TopBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isDesktop;
  final String? companyLogoUrl;
  final VoidCallback onViewProfile;
  final VoidCallback onLogout;

  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.isDesktop,
    this.companyLogoUrl,
    required this.onViewProfile,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.cardBorder)),
      ),
      child: Row(
        children: [
          if (!isDesktop)
            Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.menu_rounded),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    color: AppTheme.textPrimary,
                    letterSpacing: -0.4,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const NotificationBell(),
          if (isDesktop) ...[
            const SizedBox(width: 14),
            Container(width: 1, height: 32, color: AppTheme.cardBorder),
            const SizedBox(width: 14),
          ],
          if (isDesktop)
            ProfileMenu(
              name: 'Administrator',
              subtitle: 'System Admin',
              imageUrl: companyLogoUrl,
              showDetails: isDesktop,
              actions: [
                ProfileMenuAction(
                  icon: Icons.badge_rounded,
                  label: 'Profile',
                  onTap: onViewProfile,
                ),
                ProfileMenuAction(
                  icon: Icons.logout_rounded,
                  label: 'Log out',
                  destructive: true,
                  onTap: onLogout,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────── Sidebar ──────
class _Sidebar extends StatelessWidget {
  final List<_NavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onLogout;
  final String companyName;
  final String? companyLogoUrl;

  /// Which entry opens onto a project list rather than straight onto a
  /// screen, and the state that entry needs.
  final int payrollIndex;
  final String? payrollProjectId;
  final ValueChanged<String> onSelectPayrollProject;

  const _Sidebar({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.onLogout,
    required this.companyName,
    this.companyLogoUrl,
    required this.payrollIndex,
    required this.payrollProjectId,
    required this.onSelectPayrollProject,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 264,
      decoration: const BoxDecoration(gradient: AppTheme.sidebarGradient),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 24),
            // Brand
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      gradient: AppTheme.brandGradient,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: AppTheme.softGlow(AppTheme.primary),
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          companyName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const Text(
                          'Admin',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textOnDarkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'MENU',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (int i = 0; i < items.length; i++)
                    if (i == payrollIndex)
                      _PayrollNavSection(
                        item: items[i],
                        isSelected: selectedIndex == i,
                        selectedProjectId: payrollProjectId,
                        onSelectProject: onSelectPayrollProject,
                        onOpenWithoutProjects: () => onSelect(i),
                      )
                    else
                      _SidebarTile(
                        item: items[i],
                        isSelected: selectedIndex == i,
                        onTap: () => onSelect(i),
                      ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 8,
                    ),
                    child: Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  _SidebarSignOutTile(onTap: onLogout),
                ],
              ),
            ),

            // Upgrade / help card
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: AppTheme.brandGradient,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.verified_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'All systems go',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Payroll data syncs live with cloud infrastructure',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Divider
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              color: Colors.white.withValues(alpha: 0.08),
            ),
            // User row + logout
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  UserAvatar(
                    name: 'Administrator',
                    imageUrl: companyLogoUrl,
                    size: 40,
                    fontSize: 15,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Administrator',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'System Admin',
                          style: TextStyle(
                            color: AppTheme.textOnDarkMuted,
                            fontSize: 11,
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
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final _NavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  /// Replaces the selected-dot when the entry does something other than
  /// navigate — the Payroll entry uses it for its expand chevron.
  final Widget? trailing;

  const _SidebarTile({
    required this.item,
    required this.isSelected,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              gradient: isSelected ? AppTheme.brandGradient : null,
              borderRadius: BorderRadius.circular(12),
              boxShadow: isSelected
                  ? AppTheme.softGlow(AppTheme.primary)
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 20,
                  color: isSelected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.6),
                ),
                const SizedBox(width: 14),
                Text(
                  item.label,
                  style: TextStyle(
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 14,
                    color: isSelected
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const Spacer(),
                if (trailing != null)
                  trailing!
                else if (isSelected)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sits at the bottom of the nav list, styled like the other items above it
/// rather than as a standalone icon button — a red tint is the only thing
/// that marks it as the destructive one.
class _SidebarSignOutTile extends StatelessWidget {
  final VoidCallback onTap;

  const _SidebarSignOutTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  Icons.logout_rounded,
                  size: 20,
                  color: AppTheme.danger.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 14),
                Text(
                  'Sign Out',
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                    color: AppTheme.danger.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Payroll entry in the sidebar, which opens onto the project list rather
/// than straight onto a screen.
///
/// Payroll is run one project at a time now, and two projects can be paying
/// different stretches of time at once, so which project is being paid has to
/// be answered before the screen means anything. Asking it here, in the nav,
/// keeps that choice in the same place as every other "where am I" decision.
class _PayrollNavSection extends StatefulWidget {
  final _NavItem item;
  final bool isSelected;
  final String? selectedProjectId;
  final ValueChanged<String> onSelectProject;

  /// Used when there is no project to choose between. The section then
  /// behaves like any other nav entry and opens the screen, which explains
  /// what to do about it.
  final VoidCallback onOpenWithoutProjects;

  const _PayrollNavSection({
    required this.item,
    required this.isSelected,
    required this.selectedProjectId,
    required this.onSelectProject,
    required this.onOpenWithoutProjects,
  });

  @override
  State<_PayrollNavSection> createState() => _PayrollNavSectionState();
}

class _PayrollNavSectionState extends State<_PayrollNavSection> {
  late bool _expanded = widget.isSelected;

  @override
  void didUpdateWidget(_PayrollNavSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reaching payroll from anywhere else (a shortcut, a banner) opens the
    // list too, so the current project is never a mystery.
    if (widget.isSelected && !oldWidget.isSelected) _expanded = true;
  }

  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>();

    // Retired projects stay listed: work logged before a project was switched
    // off still has to be payable.
    final options = projects.projects;

    final resolvedId =
        widget.selectedProjectId ??
        (projects.activeProjects.isEmpty
            ? null
            : projects.activeProjects.first.projectId);

    return Column(
      children: [
        _SidebarTile(
          item: widget.item,
          isSelected: widget.isSelected,
          trailing: options.isEmpty
              ? null
              : AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
          onTap: () {
            if (options.isEmpty) {
              widget.onOpenWithoutProjects();
              return;
            }
            setState(() => _expanded = !_expanded);
          },
        ),
        if (_expanded && options.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 18, top: 2, bottom: 4),
            child: Column(
              children: [
                for (final project in options)
                  _PayrollProjectTile(
                    project: project,
                    isSelected:
                        widget.isSelected && project.projectId == resolvedId,
                    onTap: () => widget.onSelectProject(project.projectId),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PayrollProjectTile extends StatelessWidget {
  final ProjectModel project;
  final bool isSelected;
  final VoidCallback onTap;

  const _PayrollProjectTile({
    required this.project,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Color(project.colorValue);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: isSelected
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: project.active
                        ? accent
                        : Colors.white.withValues(alpha: 0.3),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: Colors.white.withValues(
                            alpha: project.active ? 0.9 : 0.5,
                          ),
                        ),
                      ),
                      Text(
                        project.active
                            ? project.payCycle.label
                            : '${project.payCycle.label} · off',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Colors.white.withValues(alpha: 0.45),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
