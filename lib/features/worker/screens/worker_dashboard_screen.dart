import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../admin/models/broadcast_model.dart';
import '../../admin/models/company_profile_model.dart';
import '../../../shared/utils/week_helper.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../../shared/widgets/profile_menu.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../../shared/widgets/app_background.dart';
import '../../auth/providers/auth_provider.dart';
import '../../notifications/widgets/notification_bell.dart';
import '../../schedule/widgets/worker_schedule_card.dart';
import '../models/job_submission_model.dart';
import '../providers/job_submission_provider.dart';
import '../widgets/submit_work_dialog.dart';
import '../widgets/bank_details_dialog.dart';
import '../widgets/employment_profile_dialog.dart';
import '../widgets/broadcast_dialog.dart';
import '../../notifications/widgets/push_notification_prompt_dialog.dart';
import '../../../core/services/push_notification_service.dart';
import 'worker_profile_screen.dart';
import 'worker_payment_history_screen.dart';
import 'worker_settings_screen.dart';

class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem(this.icon, this.label);
}

/// Matches Flutter's own drawer settle animation (246ms), with a little slack
/// so the incoming section builds only once the drawer is fully closed.
const Duration _drawerSettleDuration = Duration(milliseconds: 280);

/// Top-level shell for the worker/user side of the app: a persistent sidebar
/// and top bar (mirroring the admin panel's layout) with the Dashboard and
/// Profile sections switched in-place — no screen pushes, no back arrows.
class WorkerDashboardScreen extends StatefulWidget {
  const WorkerDashboardScreen({super.key});

  @override
  State<WorkerDashboardScreen> createState() => _WorkerDashboardScreenState();
}

class _WorkerDashboardScreenState extends State<WorkerDashboardScreen> {
  int _selectedIndex = 0;
  final AbstractDatabaseService _db = FirestoreService();
  static bool _hasDismissedNotificationPrompt = false;

  static const List<_NavItem> _items = [
    _NavItem(Icons.dashboard_rounded, 'Dashboard'),
    _NavItem(Icons.person_rounded, 'Profile'),
    _NavItem(Icons.receipt_long_rounded, 'Payment History'),
    _NavItem(Icons.settings_rounded, 'Settings'),
  ];

  StreamSubscription<List<BroadcastModel>>? _broadcastSub;
  bool _isProcessingBroadcasts = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final worker = context.read<AuthProvider>().currentWorker;
      if (worker == null) return;
      context.read<JobSubmissionProvider>().loadWorkerData(worker.workerId);

      // Broadcasts: start listening and check for anything pending right
      // away, instead of waiting behind the onboarding steps below. That
      // used to mean a worker who was already signed in — or midway through
      // filling in their profile — wouldn't see a new announcement until
      // every other step finished. _processPendingBroadcasts already waits
      // for any other dialog to close before popping one up, so this can't
      // collide with the steps that follow.
      _listenForLiveBroadcasts(worker.workerId);
      unawaited(_processPendingBroadcasts(worker.workerId));

      // Sequence Step 1: Employment Profile (if incomplete)
      if (!worker.hasEmploymentProfile && mounted) {
        await EmploymentProfileDialog.show(context, isPrompt: true);
      }

      // Sequence Step 2: Bank Details (if incomplete)
      if (!mounted) return;
      final refreshed1 = context.read<AuthProvider>().currentWorker;
      if (refreshed1 != null && !refreshed1.hasBankDetails && mounted) {
        await BankDetailsDialog.show(context, isPrompt: true);
      }

      // Sequence Step 3: Push Notifications (if not enabled & not dismissed this session)
      if (!mounted) return;
      final refreshed2 = context.read<AuthProvider>().currentWorker;
      if (refreshed2 != null && mounted) {
        final pushState = await PushNotificationService.instance
            .registerIfAlreadyGranted(refreshed2.workerId);
        if (pushState != PushPermissionState.granted &&
            !_hasDismissedNotificationPrompt &&
            mounted) {
          final enabled = await PushNotificationPromptDialog.show(
            context,
            recipientId: refreshed2.workerId,
          );
          if (!enabled) {
            _hasDismissedNotificationPrompt = true;
          }
        }
      }
    });
  }

  void _listenForLiveBroadcasts(String workerId) {
    _broadcastSub?.cancel();
    _broadcastSub = _db.streamAllBroadcasts().listen((_) async {
      if (!mounted || _isProcessingBroadcasts) return;
      _isProcessingBroadcasts = true;
      try {
        await _processPendingBroadcasts(workerId);
      } finally {
        _isProcessingBroadcasts = false;
      }
    });
  }

  @override
  void dispose() {
    _broadcastSub?.cancel();
    super.dispose();
  }

  Future<void> _processPendingBroadcasts(String workerId) async {
    if (!mounted) return;

    // Do not show broadcast popups while user is currently interacting with another modal/form
    while (mounted && ModalRoute.of(context)?.isCurrent == false) {
      await Future.delayed(const Duration(seconds: 1));
    }

    if (!mounted) return;

    try {
      final eligible = await _db.getEligibleBroadcastsForWorker(workerId);
      if (eligible.isEmpty) return;

      // Display broadcasts randomly or one after another
      eligible.shuffle();

      for (final broadcast in eligible) {
        if (!mounted) return;

        // Ensure user is not currently in a modal/form submission before popping broadcast
        while (mounted && ModalRoute.of(context)?.isCurrent == false) {
          await Future.delayed(const Duration(seconds: 1));
        }

        if (!mounted) return;

        final acknowledged = await BroadcastDialog.show(
          context,
          broadcast: broadcast,
        );

        if (acknowledged == true && mounted) {
          await _db.recordBroadcastDismissal(
            broadcast.id,
            workerId,
            broadcast.displayType,
          );
        }
      }
    } catch (_) {
      // Ignore broadcast errors so worker dashboard flow remains smooth
    }
  }

  /// True for the single frame right after a nav change, while the skeleton
  /// stands in for the incoming section.
  bool _switching = false;

  void _select(int index) {
    final closingDrawer =
        !ResponsiveLayout.isDesktop(context) && Navigator.canPop(context);
    if (closingDrawer) Navigator.pop(context);
    if (index == _selectedIndex) return;

    // Paint the skeleton first so the tap registers immediately, then build
    // the real section.
    setState(() {
      _selectedIndex = index;
      _switching = true;
    });

    if (closingDrawer) {
      // Hold the skeleton until the drawer has finished sliding shut — a heavy
      // build landing mid-animation stalls the close.
      Future.delayed(_drawerSettleDuration, () {
        if (mounted) setState(() => _switching = false);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _switching = false);
      });
    }
  }

  void _logout() async {
    final confirmed = await showWebConfirm(
      context,
      title: 'Log Out?',
      message:
          "You're about to be signed out of your account. You'll need to "
          'log back in to submit work, view your schedule, or check your '
          'payment history.',
      confirmLabel: 'Log Out',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    await context.read<AuthProvider>().logout();
    if (mounted) Navigator.pushReplacementNamed(context, '/login');
  }

  @override
  Widget build(BuildContext context) {
    final worker = context.watch<AuthProvider>().currentWorker;

    if (worker == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final displayName = NameUtils.display(worker.username);
    final isDesktop = ResponsiveLayout.isDesktop(context);
    final photoUrl = worker.photoUrl.trim();
    final imageUrl = photoUrl.isNotEmpty ? photoUrl : null;

    // Caption shown under the worker's name in the sidebar and account menu.
    final accountSubtitle = worker.workerCode.isNotEmpty
        ? 'ID: ${worker.workerCode}'
        : 'Worker';

    return StreamBuilder<CompanyProfileModel>(
      stream: _db.streamCompanyProfile(),
      builder: (context, snapshot) {
        final companyName =
            (snapshot.data ?? const CompanyProfileModel()).displayName;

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
                      displayName: displayName,
                      subtitle: accountSubtitle,
                      companyName: companyName,
                      imageUrl: imageUrl,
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
                    displayName: displayName,
                    subtitle: accountSubtitle,
                    companyName: companyName,
                    imageUrl: imageUrl,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TopBar(
                        title: _items[_selectedIndex].label,
                        isDesktop: isDesktop,
                        displayName: displayName,
                        subtitle: accountSubtitle,
                        imageUrl: imageUrl,
                        onViewProfile: () => _select(1),
                        onViewPayments: () => _select(2),
                        onViewSettings: () => _select(3),
                        onLogout: _logout,
                      ),
                      Expanded(
                        child: _switching
                            ? AppPageSkeleton(
                                statTiles: _selectedIndex >= 2 ? 0 : 4,
                              )
                            : switch (_selectedIndex) {
                                0 => _DashboardContent(
                                  displayName: displayName,
                                ),
                                1 => WorkerProfileScreen(
                                    onNavigateToSettings: () => _select(3),
                                  ),
                                2 => const WorkerPaymentHistoryScreen(),
                                _ => const WorkerSettingsScreen(),
                              },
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

// ───────────────────────────────────────────────────────────── Top bar ──────
class _TopBar extends StatelessWidget {
  final String title;
  final bool isDesktop;
  final String displayName;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onViewProfile;
  final VoidCallback onViewPayments;
  final VoidCallback onViewSettings;
  final VoidCallback onLogout;

  const _TopBar({
    required this.title,
    required this.isDesktop,
    required this.displayName,
    required this.subtitle,
    this.imageUrl,
    required this.onViewProfile,
    required this.onViewPayments,
    required this.onViewSettings,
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
            child: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 20,
                color: AppTheme.textPrimary,
                letterSpacing: -0.4,
              ),
            ),
          ),
          NotificationBell(
            // Almost every notification a worker receives is about a payment,
            // and that is the one they act on, so taps land on Payment
            // History rather than being routed by type.
            onNotificationTap: (_) => onViewPayments(),
          ),
          if (isDesktop) ...[
            const SizedBox(width: 14),
            Container(width: 1, height: 32, color: AppTheme.cardBorder),
            const SizedBox(width: 14),
          ],
          if (isDesktop)
            ProfileMenu(
              name: displayName,
              subtitle: subtitle,
              imageUrl: imageUrl,
              showDetails: isDesktop,
              actions: [
                ProfileMenuAction(
                  icon: Icons.person_rounded,
                  label: 'View profile',
                  onTap: onViewProfile,
                ),
                ProfileMenuAction(
                  icon: Icons.receipt_long_rounded,
                  label: 'Payment history',
                  onTap: onViewPayments,
                ),
                ProfileMenuAction(
                  icon: Icons.settings_rounded,
                  label: 'Settings',
                  onTap: onViewSettings,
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

class _Sidebar extends StatelessWidget {
  final List<_NavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onLogout;
  final String displayName;
  final String subtitle;
  final String companyName;
  final String? imageUrl;

  const _Sidebar({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.onLogout,
    required this.displayName,
    required this.subtitle,
    required this.companyName,
    this.imageUrl,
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
                      Icons.access_time_filled_rounded,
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
                            fontSize: 15,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const Text(
                          'Worker Portal',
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
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              color: Colors.white.withValues(alpha: 0.08),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  UserAvatar(
                    name: displayName,
                    imageUrl: imageUrl,
                    size: 40,
                    fontSize: 15,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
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

  const _SidebarTile({
    required this.item,
    required this.isSelected,
    required this.onTap,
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

// ───────────────────────────────────────────────────────── Dashboard body ───
class _DashboardContent extends StatefulWidget {
  final String displayName;
  const _DashboardContent({required this.displayName});

  @override
  State<_DashboardContent> createState() => _DashboardContentState();
}

class _DashboardContentState extends State<_DashboardContent> {
  void _openSubmitDialog([JobSubmissionModel? initialSub]) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => SubmitWorkDialog(initialSubmission: initialSub),
    );
    if (result == true && mounted) {
      final worker = context.read<AuthProvider>().currentWorker;
      if (worker != null) {
        context.read<JobSubmissionProvider>().loadWorkerData(worker.workerId);
      }
    }
  }

  void _confirmDelete(JobSubmissionModel sub) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Work Submission'),
        content: Text(
          'Delete submission for ${sub.account} (${sub.jobsCompleted} jobs)?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
            onPressed: () async {
              Navigator.pop(context);
              await context.read<JobSubmissionProvider>().deleteSubmission(
                sub.submissionId,
              );
              if (context.mounted) {
                await showWebAlert(
                  context,
                  title: 'Record Deleted',
                  message: 'The submission record has been deleted.',
                  type: AlertType.info,
                );
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final worker = context.watch<AuthProvider>().currentWorker;
    final provider = context.watch<JobSubmissionProvider>();

    if (worker == null) {
      return const Center(child: CircularProgressIndicator());
    }

    const isWeekOpen = true;
    final currentWeekId = WeekHelper.getWeekId(DateTime.now());
    final selectedMonday = WeekHelper.dateFromWeekId(provider.selectedWeekId);
    final weekRange = WeekHelper.formatWeekRangeShort(selectedMonday);
    final isDesktop = ResponsiveLayout.isDesktop(context);

    // Weekly stats — reflect the selected week filter below. Names the week
    // these two stats actually describe, so the heading follows the week
    // filter instead of always claiming to be the current week.
    final weeklyBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _HeroSectionLabel(
          provider.selectedWeekId == currentWeekId
              ? 'WEEKLY STATISTICS: CURRENT WEEK'
              : 'WEEKLY STATISTICS: '
                    '${WeekHelper.formatWeekRangeCompact(selectedMonday).toUpperCase()}',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _HeroStat(
                title: 'Jobs Completed',
                value: '${provider.jobsThisWeek}',
                icon: Icons.work_outline_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeroStat(
                title: 'Hours Worked',
                value: provider.hoursWorkedThisWeekFormatted,
                icon: Icons.timer_outlined,
              ),
            ),
          ],
        ),
      ],
    );

    // Overall stats — all-time totals, independent of week filter.
    final overallBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _HeroSectionLabel('OVERALL STATISTICS'),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _HeroStat(
                title: 'Total Jobs',
                value: '${provider.totalJobsAllTime}',
                icon: Icons.done_all_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeroStat(
                title: 'Total Hours',
                value: provider.totalHoursAllTimeFormatted,
                icon: Icons.history_rounded,
              ),
            ),
          ],
        ),
      ],
    );

    final dashboardColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Greeting hero — identity + at-a-glance stats (2 reflect the
        // selected week filter below, 2 are all-time totals)
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            boxShadow: AppTheme.softGlow(AppTheme.primary),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UserAvatar(
                    name: widget.displayName,
                    imageUrl: worker.photoUrl.isNotEmpty ? worker.photoUrl : null,
                    size: 52,
                    fontSize: 20,
                    showRing: true,
                    ringColor: Colors.white.withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Welcome back, ${widget.displayName}!',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          "Here's your time sheet for the week.",
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              HeroStatsLayout(
                isDesktop: isDesktop,
                weeklyBlock: weeklyBlock,
                overallBlock: overallBlock,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Sits above the time sheet: what you have been asked to work comes
        // before what you have logged. Renders nothing when there is no
        // upcoming shift, so it never takes up space for an empty state.
        WorkerScheduleCard(workerId: worker.workerId),

        CustomCard(
            hoverable: false,
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Flexible(
                      child: Text(
                        'WEEKLY TIME SHEET',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SubmitButton(
                      isWeekOpen: isWeekOpen,
                      onTap: () => _openSubmitDialog(),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _WeekFilterControl(
                  label: weekRange,
                  availableWeekIds: provider.availableWeekIds,
                  selectedWeekId: provider.selectedWeekId,
                  onSelect: (wId) => provider.setWeekId(worker.workerId, wId),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Submissions table for the selected week
          CustomCard(
            hoverable: false,
            padding: EdgeInsets.zero,
            child: provider.isLoading
                ? const _TableSkeleton()
                : provider.workerSubmissions.isEmpty
                    ? _EmptyState(
                        icon: Icons.assignment_outlined,
                        title: 'No work submitted for $weekRange yet',
                        subtitle:
                            'Tap "Submit Work" to log the jobs you completed this week.',
                      )
                    : SubmissionsTable(
                        submissions: provider.workerSubmissions,
                        onEdit: _openSubmitDialog,
                        onDelete: _confirmDelete,
                      ),
          ),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      // Capped and centered on desktop so content doesn't stretch edge to
      // edge on a wide monitor; below the desktop breakpoint this is the
      // exact same Column with no wrapper, unchanged from before.
      child: isDesktop
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: dashboardColumn,
              ),
            )
          : dashboardColumn,
    );
  }
}

/// Shows only the currently selected week by default (a pill with a filter
/// icon in front of it). Tapping it opens a dropdown listing every week the
/// worker has records for — picking one swaps the active week in place,
/// which cascades to the header stats and the submissions table below.
class _WeekFilterControl extends StatelessWidget {
  final String label;
  final List<String> availableWeekIds;
  final String selectedWeekId;
  final ValueChanged<String> onSelect;

  const _WeekFilterControl({
    required this.label,
    required this.availableWeekIds,
    required this.selectedWeekId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Filter by week',
      offset: const Offset(0, 6),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTheme.cardBorder),
      ),
      color: Colors.white,
      elevation: 0,
      onSelected: onSelect,
      itemBuilder: (context) => [
        for (final wId in availableWeekIds)
          PopupMenuItem<String>(
            value: wId,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: _WeekMenuRow(
              label: WeekHelper.formatWeekRangeShort(
                WeekHelper.dateFromWeekId(wId),
              ),
              selected: wId == selectedWeekId,
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: AppTheme.primaryGradient,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.filter_list_rounded,
              size: 15,
              color: Colors.white,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekMenuRow extends StatelessWidget {
  final String label;
  final bool selected;

  const _WeekMenuRow({required this.label, required this.selected});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppTheme.primary : AppTheme.textPrimary,
          ),
        ),
        if (selected) ...[
          const SizedBox(width: 10),
          const Icon(Icons.check_rounded, size: 17, color: AppTheme.primary),
        ],
      ],
    );
  }
}

class _SubmitButton extends StatelessWidget {
  final bool isWeekOpen;
  final VoidCallback onTap;
  const _SubmitButton({required this.isWeekOpen, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = isWeekOpen ? AppTheme.primary : AppTheme.textMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        onTap: isWeekOpen ? onTap : null,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isWeekOpen
                ? AppTheme.primary.withValues(alpha: 0.08)
                : AppTheme.surfaceAlt,
            borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            border: Border.all(
              color: isWeekOpen
                  ? AppTheme.primary.withValues(alpha: 0.3)
                  : AppTheme.cardBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isWeekOpen
                    ? Icons.add_circle_outline_rounded
                    : Icons.lock_rounded,
                size: 14,
                color: color,
              ),
              const SizedBox(width: 4),
              Text(
                isWeekOpen ? 'Submit Work' : 'Week Locked',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────── Reusable submissions table ─────────
class SubmissionsTable extends StatelessWidget {
  final List<JobSubmissionModel> submissions;
  final void Function(JobSubmissionModel)? onEdit;
  final void Function(JobSubmissionModel)? onDelete;

  const SubmissionsTable({
    super.key,
    required this.submissions,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final hasActions = onEdit != null || onDelete != null;
    final dateFmt = DateFormat('EEE, dd MMM');

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(AppTheme.surfaceAlt),
              headingTextStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                color: AppTheme.textPrimary,
              ),
              dataRowMaxHeight: 56,
              columnSpacing: 10,
              horizontalMargin: 12,
              // Jobs and Duration sit right after Date — they're what the
              // worker cares about most; account/project are context.
              columns: [
                const DataColumn(label: Text('Date')),
                const DataColumn(label: Text('Jobs')),
                const DataColumn(label: Text('Duration')),
                const DataColumn(label: Text('Account')),
                const DataColumn(label: Text('Project')),
                if (hasActions) const DataColumn(label: Text('Actions')),
              ],
              rows: submissions.map((sub) {
                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        dateFmt.format(sub.date),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${sub.jobsCompleted}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        sub.formattedDuration,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(sub.account, style: const TextStyle(fontSize: 13)),
                    ),
                    DataCell(
                      Text(sub.project, style: const TextStyle(fontSize: 13)),
                    ),
                    if (hasActions)
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (onEdit != null)
                              IconButton(
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 17,
                                  color: AppTheme.primary,
                                ),
                                tooltip: 'Edit',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 30,
                                  minHeight: 30,
                                ),
                                onPressed: () => onEdit!(sub),
                              ),
                            if (onEdit != null && onDelete != null)
                              const SizedBox(width: 4),
                            if (onDelete != null)
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 17,
                                  color: AppTheme.danger,
                                ),
                                tooltip: 'Delete',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 30,
                                  minHeight: 30,
                                ),
                                onPressed: () => onDelete!(sub),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────── Empty state ────────
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 40, color: AppTheme.primary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────── Hero stats layout ─────
/// Arranges the hero's two stat blocks: side by side on desktop, stacked
/// below the desktop breakpoint.
///
/// Public (not `_`-prefixed) so it can be pumped directly in a widget test —
/// the surrounding hero `Container` depends on live provider data
/// ([JobSubmissionProvider], [AuthProvider]) this widget doesn't need, so
/// testing this piece in isolation is the only practical way to verify the
/// responsive branch without standing up the whole provider tree.
class HeroStatsLayout extends StatelessWidget {
  final bool isDesktop;
  final Widget weeklyBlock;
  final Widget overallBlock;

  const HeroStatsLayout({
    super.key,
    required this.isDesktop,
    required this.weeklyBlock,
    required this.overallBlock,
  });

  @override
  Widget build(BuildContext context) {
    if (isDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: weeklyBlock),
          const SizedBox(width: 18),
          Container(
            width: 1,
            height: 64,
            color: Colors.white.withValues(alpha: 0.2),
          ),
          const SizedBox(width: 18),
          Expanded(child: overallBlock),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [weeklyBlock, const SizedBox(height: 18), overallBlock],
    );
  }
}

// ───────────────────────────────────────────────────────── Hero stat ────────
/// Small all-caps label that groups related stats within the gradient hero
/// (e.g. "WEEKLY STATISTICS: CURRENT WEEK" vs "OVERALL STATISTICS").
class _HeroSectionLabel extends StatelessWidget {
  final String label;
  const _HeroSectionLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
        color: Colors.white.withValues(alpha: 0.72),
      ),
    );
  }
}

/// A stat tile styled for the colored gradient hero: a translucent "glass"
/// surface with white text, since it sits on the brand gradient rather than
/// the app's neutral card background.
class _HeroStat extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _HeroStat({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.82),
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

class _TableSkeleton extends StatelessWidget {
  const _TableSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            for (int i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              Row(
                children: [
                  const SkeletonBox(width: 20, height: 20, radius: 6),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SkeletonLine(widthFactor: 0.4, height: 12),
                        const SizedBox(height: 6),
                        SkeletonLine(widthFactor: i.isEven ? 0.6 : 0.45, height: 10),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const SkeletonBox(width: 40, height: 12, radius: 6),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
