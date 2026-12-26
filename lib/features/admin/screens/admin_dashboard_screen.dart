import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/utils/week_helper.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/utils/time_ago.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../core/services/firestore_service.dart';
import '../../payroll/models/paystub_model.dart';
import '../../payroll/utils/weekly_payout_breakdown.dart';
import '../../payroll/utils/payroll_format.dart';
import '../providers/payroll_provider.dart';
import '../widgets/stat_card.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  /// This screen's own period. Kept here rather than in the provider so
  /// browsing a past week on the dashboard cannot move the payroll screen
  /// onto that week's figures.
  String _weekId = WeekHelper.getWeekId(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PayrollProvider>();
    final weekSubmissions = provider.submissionsForWeek(_weekId);

    // Placeholder until the week's submissions stream delivers, so the page
    // never renders as blank/zeroed content that then jumps.
    if (provider.isLoading) return const AppPageSkeleton();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        // Stretch so every card fills the width rather than shrinking to fit
        // its own content.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WelcomeHero(
            weekId: _weekId,
            workers: provider.workers.length,
            hours: provider.hoursFormattedForWeek(_weekId),
            availableWeeks: provider.availableWeekIds,
            onWeekSelected: (id) => setState(() => _weekId = id),
          ),
          const SizedBox(height: 5),
          // 4 Stat Cards matching Worker Dashboard metrics
          LayoutBuilder(
            builder: (context, constraints) {
              // Two per row keeps the tiles compact and leaves vertical room
              // for the sections below; only a wide desktop gets all four.
              final crossAxisCount = constraints.maxWidth > 1100 ? 4 : 2;
              // A fixed tile height rather than an aspect ratio: with a ratio
              // the height shrinks as the screen narrows, which left the card
              // content a pixel short on small phones.
              return GridView.count(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: 128,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  StatCard(
                    title: 'Jobs Done (This Week)',
                    value: '${provider.jobsTotalForWeek(_weekId)} Jobs',
                    subtitle: 'Selected week total',
                    icon: Icons.work_rounded,
                    iconColor: AppTheme.primary,
                  ),
                  StatCard(
                    title: 'Hours Worked (This Week)',
                    value: provider.hoursFormattedForWeek(_weekId),
                    subtitle: 'Selected week cumulative',
                    icon: Icons.timer_rounded,
                    iconColor: AppTheme.success,
                  ),
                  StatCard(
                    title: 'All-Time Jobs Completed',
                    value: '${provider.totalJobsAllTime} Jobs',
                    subtitle: 'All workers cumulative',
                    icon: Icons.assignment_turned_in_rounded,
                    iconColor: AppTheme.primaryLight,
                  ),
                  StatCard(
                    title: 'All-Time Hours Worked',
                    value: provider.totalHoursAllTimeFormatted,
                    subtitle: 'All workers cumulative',
                    icon: Icons.history_toggle_off_rounded,
                    iconColor: AppTheme.warning,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),

          const _WeeklyPaymentPieChartCard(),
          const SizedBox(height: 10),

          _AccountHoursCard(accounts: provider.accountHoursForWeek(_weekId)),
          const SizedBox(height: 10),

          // Submissions Feed (Full width)
          CustomCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Weekly Submissions Stream',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                if (weekSubmissions.isEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Center(
                      child: Text(
                        'No submissions recorded for this week.',
                        style: TextStyle(color: AppTheme.textMuted),
                      ),
                    ),
                  ),
                ] else ...[
                  Builder(
                    builder: (context) {
                      final count = weekSubmissions.length > 10
                          ? 10
                          : weekSubmissions.length;
                      return ListView.separated(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: count,
                        separatorBuilder: (context, index) => const Divider(
                          height: 1,
                          color: AppTheme.cardBorder,
                        ),
                        itemBuilder: (context, index) {
                          final sub = weekSubmissions[index];
                          final matchedWorker = provider.workers
                              .where(
                                (w) =>
                                    w.username.toLowerCase() ==
                                    sub.username.toLowerCase(),
                              )
                              .firstOrNull;

                          return Padding(
                            padding: EdgeInsets.only(
                              top: index == 0 ? 0 : 10,
                              bottom: index == count - 1 ? 0 : 10,
                            ),
                            child: Row(
                              children: [
                                UserAvatar(
                                  name: NameUtils.display(sub.username),
                                  imageUrl:
                                      matchedWorker?.photoUrl.isNotEmpty == true
                                      ? matchedWorker!.photoUrl
                                      : null,
                                  size: 32,
                                  fontSize: 12,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        NameUtils.display(sub.username),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        '${sub.account} • ${sub.jobsCompleted} jobs',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      sub.formattedDuration,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      timeAgo(sub.createdAt),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeHero extends StatelessWidget {
  final String weekId;
  final int workers;
  final String hours;
  final List<String> availableWeeks;
  final ValueChanged<String> onWeekSelected;

  const _WelcomeHero({
    required this.weekId,
    required this.workers,
    required this.hours,
    required this.availableWeeks,
    required this.onWeekSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        boxShadow: AppTheme.softGlow(AppTheme.primary),
      ),
      child: Stack(
        children: [
          // Decorative rings
          Positioned(
            right: -30,
            top: -40,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Positioned(
            right: 40,
            bottom: -50,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth > 560;
              final info = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _HeroWeekSelector(
                    selectedWeekId: weekId,
                    availableWeeks: availableWeeks,
                    onWeekSelected: onWeekSelected,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Welcome back, Admin 👋',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "Here's what's happening across your team this week.",
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13.5,
                    ),
                  ),
                ],
              );

              final metrics = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _HeroMetric(label: 'Active workers', value: '$workers'),
                  Container(
                    width: 1,
                    height: 40,
                    margin: const EdgeInsets.symmetric(horizontal: 20),
                    color: Colors.white.withValues(alpha: 0.2),
                  ),
                  _HeroMetric(label: 'Weekly hours', value: hours),
                ],
              );

              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [info, const SizedBox(height: 20), metrics],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: info),
                  metrics,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  final String label;
  final String value;

  const _HeroMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

/// Hours submitted against each account for the selected week.
///
/// Answers "how much do we owe this client this week" at a glance. Live —
/// it recomputes from the same submissions stream the rest of the dashboard
/// uses, so a worker logging new work updates it immediately.
class _AccountHoursCard extends StatelessWidget {
  final List<AccountHours> accounts;

  const _AccountHoursCard({required this.accounts});

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.bar_chart_rounded,
                color: AppTheme.primary,
                size: 22,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Total Account Hours',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (accounts.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  ),
                  child: Text(
                    '${accounts.length} account${accounts.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),

          if (accounts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No work submitted against any account this week.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                ),
              ),
            )
          else
            for (int i = 0; i < accounts.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _AccountRow(data: accounts[i]),
            ],
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  final AccountHours data;

  const _AccountRow({required this.data});

  static const int _targetMinutes = PayrollProvider.accountWeeklyTargetMinutes;

  /// Renders the target as hours when it divides evenly, else as minutes.
  static String get _targetLabel => _targetMinutes % 60 == 0
      ? '${_targetMinutes ~/ 60}h'
      : '$_targetMinutes mins';

  double get progress =>
      (data.totalMinutes / _targetMinutes).clamp(0.0, 1.0).toDouble();

  bool get overTarget => data.totalMinutes > _targetMinutes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                data.account,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Wrap the metrics in a FittedBox so they shrink to fit on small
            // phones rather than pushing off the edge.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${data.totalJobs} jobs',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${data.totalMinutes} mins',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '(${data.formattedHours}) / $_targetLabel',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: overTarget
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: overTarget
                            ? AppTheme.warning
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          child: LinearProgressIndicator(
            // Filled against the fixed weekly target, not against what the
            // other accounts did — so the bar means the same thing every week.
            value: progress,
            minHeight: 3,
            backgroundColor: AppTheme.divider,
            valueColor: AlwaysStoppedAnimation(
              overTarget ? AppTheme.warning : AppTheme.primary,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroWeekSelector extends StatelessWidget {
  final String selectedWeekId;
  final List<String> availableWeeks;
  final ValueChanged<String> onWeekSelected;

  const _HeroWeekSelector({
    required this.selectedWeekId,
    required this.availableWeeks,
    required this.onWeekSelected,
  });

  @override
  Widget build(BuildContext context) {
    final currentWeekId = WeekHelper.getWeekId(DateTime.now());
    final lastWeekId = WeekHelper.getWeekId(
      DateTime.now().subtract(const Duration(days: 7)),
    );

    return PopupMenuButton<String>(
      tooltip: 'Select Week',
      onSelected: onWeekSelected,
      padding: EdgeInsets.zero,
      offset: const Offset(0, 40),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      ),
      itemBuilder: (context) {
        return availableWeeks.map((weekId) {
          String label = WeekHelper.getWeekRangeLabel(weekId);
          if (weekId == currentWeekId) {
            label = 'This Week ($label)';
          } else if (weekId == lastWeekId) {
            label = 'Last Week ($label)';
          }

          final isSelected = weekId == selectedWeekId;

          return PopupMenuItem<String>(
            value: weekId,
            child: Row(
              children: [
                Icon(
                  isSelected
                      ? Icons.check_circle_rounded
                      : Icons.calendar_today_rounded,
                  size: 16,
                  color: isSelected ? AppTheme.primary : AppTheme.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: isSelected
                          ? AppTheme.primary
                          : AppTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.calendar_today_rounded,
              size: 13,
              color: Colors.white,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Active period · ${WeekHelper.getWeekRangeLabel(selectedWeekId)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: Colors.white70,
            ),
          ],
        ),
      ),
    );
  }
}

// ────────────────────────── Weekly Payments Pie Chart ───────────────────────
/// Total actually paid out, split by week.
///
/// Two collections have to agree for a figure here to be real, and they are
/// deliberately kept separate: `paymentStatus/{weekId}.paidWorkerIds` is the
/// only authority on *whether* someone is currently paid (un-marking a payment
/// leaves the paystub behind on purpose, so a surviving paystub is not
/// evidence of payment), while the paystub is the only record of *how much*.
///
/// The week list therefore comes from the payment records themselves rather
/// than from work submissions — a week whose submissions were later deleted
/// still had money leave the account, and dropping it would understate the
/// total.
class _WeeklyPaymentPieChartCard extends StatelessWidget {
  const _WeeklyPaymentPieChartCard();

  static const List<Color> _palette = [
    AppTheme.primary,
    AppTheme.success,
    AppTheme.warning,
    AppTheme.accent,
    Color(0xFF8E24AA),
    Color(0xFF00897B),
    Color(0xFFE65100),
    Color(0xFF3949AB),
    Color(0xFFD81B60),
    Color(0xFF00ACC1),
  ];

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, Set<String>>>(
      stream: FirestoreService().streamAllPaidWorkerIdsPerWeek(),
      builder: (context, paidSnapshot) {
        final paidWorkerMap =
            paidSnapshot.data ?? const <String, Set<String>>{};

        return StreamBuilder<List<PaystubModel>>(
          stream: FirestoreService().streamAllPaystubs(),
          builder: (context, snapshot) {
            final allPaystubs = snapshot.data ?? const <PaystubModel>[];

            final breakdown = WeeklyPayoutBreakdown.from(
              paidWorkerIdsByWeek: paidWorkerMap,
              paystubs: allPaystubs,
            );
            final weekData = breakdown.weeks;
            final grandTotal = breakdown.grandTotal;
            final unaccountedWorkers = breakdown.unaccountedWorkers;

            return CustomCard(
              padding: const EdgeInsets.all(20),
              hoverable: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Overall Weekly Payments Breakdown',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Total paid amounts across all recorded weeks',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: SizedBox(
                      width: 200,
                      height: 200,
                      child: Stack(
                        children: [
                          CustomPaint(
                            size: const Size(200, 200),
                            painter: _PieChartPainter(
                              values: weekData.map((w) => w.amount).toList(),
                              colors: _palette,
                            ),
                          ),
                          Positioned.fill(
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Total Paid',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                  Text(
                                    PayrollFormat.naira(grandTotal),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                      letterSpacing: -0.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (weekData.isEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'No payments recorded yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                  if (unaccountedWorkers > 0) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.warning.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: AppTheme.warningDark,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$unaccountedWorkers marked-paid '
                              '${unaccountedWorkers == 1 ? 'payment is' : 'payments are'} '
                              'missing a paystub, so the amount is not included '
                              'above. The total shown is lower than what was '
                              'actually paid.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.warningDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _PieChartPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;

  _PieChartPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0.0, (s, v) => s + v);
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final strokeWidth = radius * 0.38;

    if (total <= 0) {
      final paint = Paint()
        ..color = AppTheme.cardBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawCircle(center, radius - strokeWidth / 2, paint);
      return;
    }

    var startAngle = -3.141592653589793 / 2; // 12 o'clock

    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweepAngle = (values[i] / total) * 2 * 3.141592653589793;
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;

      final rect = Rect.fromCircle(
        center: center,
        radius: radius - strokeWidth / 2,
      );

      canvas.drawArc(rect, startAngle, sweepAngle, false, paint);
      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant _PieChartPainter oldDelegate) => true;
}
