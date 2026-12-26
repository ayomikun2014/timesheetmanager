import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../shared/utils/week_helper.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../admin/providers/payroll_provider.dart';
import '../../worker/models/job_submission_model.dart';
import '../../auth/models/worker_model.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../../shared/widgets/skeleton.dart';
import '../services/report_export_service.dart';

class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  /// This screen's own period — see [_AdminDashboardScreenState] for why the
  /// week is not shared between admin screens.
  String _weekId = WeekHelper.getWeekId(DateTime.now());

  void _showWorkerSubmissionsDialog(
    BuildContext context,
    WorkerModel worker,
    List<JobSubmissionModel> submissions,
    String weekRangeLabel,
  ) {
    final totalJobs = submissions.fold(0, (sum, s) => sum + s.jobsCompleted);
    final totalMins = submissions.fold(0, (sum, s) => sum + s.totalMinutes);
    final totalHoursStr = WeekHelper.formatMinutes(totalMins);

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 10,
          ),
          actionsPadding: const EdgeInsets.all(16),
          title: Row(
            children: [
              UserAvatar(
                name: NameUtils.display(worker.username),
                imageUrl: worker.photoUrl.isNotEmpty ? worker.photoUrl : null,
                size: 36,
                fontSize: 14,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Submissions by ${worker.username}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      weekRangeLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            // Caps at 550 on desktop but shrinks to fit a phone, minus the
            // dialog's own horizontal insets.
            width: (MediaQuery.sizeOf(dialogContext).width - 80).clamp(
              260.0,
              550.0,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Summary Banner
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                      border: Border.all(color: AppTheme.cardBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Column(
                          children: [
                            const Text(
                              'Total Jobs',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            Text(
                              '$totalJobs',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.primary,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          height: 24,
                          width: 1,
                          color: AppTheme.cardBorder,
                        ),
                        Column(
                          children: [
                            const Text(
                              'Total Duration',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            Text(
                              totalHoursStr,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.success,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (submissions.isEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'No submissions found for this worker in this week.',
                          style: TextStyle(color: AppTheme.textMuted),
                        ),
                      ),
                    ),
                  ] else ...[
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: submissions.length,
                      separatorBuilder: (context, index) =>
                          const Divider(height: 1, color: AppTheme.cardBorder),
                      itemBuilder: (context, index) {
                        final sub = submissions[index];
                        final dateStr = WeekHelper.formatDateShort(sub.date);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      dateStr,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: AppTheme.textPrimary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary.withValues(
                                        alpha: 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '${sub.jobsCompleted} Jobs • ${sub.formattedDuration}',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Account: ${sub.account}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Project: ${sub.project}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              // Per-batch breakdown: a submission can log
                              // several job counts at different times each
                              // (e.g. "20 jobs at 5m" plus "10 jobs at 20m" on
                              // the same day), so the totals above alone don't
                              // show how they were arrived at.
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppTheme.background,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (
                                      var i = 0;
                                      i < sub.entries.length;
                                      i++
                                    ) ...[
                                      if (i > 0) const SizedBox(height: 5),
                                      JobEntryLine(entry: sub.entries[i]),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'Close',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PayrollProvider>();

    // Placeholder until the week's submissions stream delivers, so the report
    // never flashes an empty table before the data lands.
    if (provider.isLoading) {
      return const AppPageSkeleton(hero: false, statTiles: 3);
    }

    final availableWeeks = provider.availableWeekIds;
    final selectedWeekId = _weekId;
    final weekRangeLabel = WeekHelper.getWeekRangeLabel(selectedWeekId);

    // Filter only workers who submitted work in the selected week
    final submittedRows = provider.payrollRowsForWeek(_weekId).where((row) {
      final subs = row['submissions'] as List<JobSubmissionModel>;
      return subs.isNotEmpty;
    }).toList();

    // Ensure sorted descending by total hours (totalMins)
    submittedRows.sort((a, b) {
      final subsA = a['submissions'] as List<JobSubmissionModel>;
      final subsB = b['submissions'] as List<JobSubmissionModel>;
      final minsA = subsA.fold(0, (sum, s) => sum + s.totalMinutes);
      final minsB = subsB.fold(0, (sum, s) => sum + s.totalMinutes);
      return minsB.compareTo(minsA);
    });

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        // Stretch, not start: otherwise each card sizes to its own content and
        // the header card ends up narrower than the table card below it.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: report title & date dropdown filter on the same row
          CustomCard(
            hoverable: false,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final title = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: AppTheme.brandGradient,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: AppTheme.softGlow(AppTheme.primary),
                      ),
                      child: const Icon(
                        Icons.summarize_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Flexible(
                      child: Text(
                        'WEEKLY TIMESHEET REPORT',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                );

                final controls = [
                  _ExportMenu(rows: submittedRows, weekLabel: weekRangeLabel),
                  _WeekFilterControl(
                    label: weekRangeLabel,
                    availableWeekIds: availableWeeks,
                    selectedWeekId: selectedWeekId,
                    onSelect: (wId) => setState(() => _weekId = wId),
                  ),
                ];

                // The week label can be long ("Mon 27 July to Sunday 2 Aug"),
                // so below ~640px the controls move onto their own line rather
                // than being squeezed against the title.
                if (constraints.maxWidth < 640) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 12),
                      Wrap(spacing: 10, runSpacing: 10, children: controls),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 12),
                    controls[0],
                    const SizedBox(width: 10),
                    controls[1],
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 14),

          // Report Table displaying ONLY workers who submitted work, sorted by highest total hours
          CustomCard(
            hoverable: false,
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Text(
                    'Worker Weekly Summary',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                const Divider(height: 1, color: AppTheme.cardBorder),
                submittedRows.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'No submissions recorded for this week.',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: constraints.maxWidth,
                              ),
                              child: DataTable(
                                headingRowColor: WidgetStateProperty.all(
                                  AppTheme.surfaceAlt,
                                ),
                                headingTextStyle: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                  color: AppTheme.textPrimary,
                                ),
                                dataRowMinHeight: 52,
                                dataRowMaxHeight: 56,
                                columnSpacing: 24,
                                horizontalMargin: 16,
                                columns: const [
                                  DataColumn(label: Text('#')),
                                  DataColumn(label: Text('Worker')),
                                  DataColumn(label: Text('Total Jobs')),
                                  DataColumn(label: Text('Total Hours')),
                                ],
                                rows: submittedRows.asMap().entries.map((
                                  entry,
                                ) {
                                  final row = entry.value;
                                  final worker = row['worker'] as WorkerModel;
                                  final submissions =
                                      row['submissions']
                                          as List<JobSubmissionModel>;
                                  final displayName = NameUtils.display(
                                    worker.username,
                                  );

                                  // Calculate total hours formatted
                                  final totalMins = submissions.fold(
                                    0,
                                    (sum, s) => sum + s.totalMinutes,
                                  );
                                  final totalHoursFormatted =
                                      WeekHelper.formatMinutes(totalMins);

                                  return DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          '${entry.key + 1}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ),
                                      // Worker Name (Clickable)
                                      DataCell(
                                        InkWell(
                                          onTap: () =>
                                              _showWorkerSubmissionsDialog(
                                                context,
                                                worker,
                                                submissions,
                                                weekRangeLabel,
                                              ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              UserAvatar(
                                                name: displayName,
                                                imageUrl:
                                                    worker.photoUrl.isNotEmpty
                                                    ? worker.photoUrl
                                                    : null,
                                                size: 30,
                                                fontSize: 12,
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                displayName,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  color: AppTheme.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              const Icon(
                                                Icons.info_outline_rounded,
                                                size: 14,
                                                color: AppTheme.textMuted,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),

                                      // Total Jobs
                                      DataCell(
                                        Text(
                                          '${row['totalJobs']} Jobs',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),

                                      // Total Hours
                                      DataCell(
                                        Text(
                                          totalHoursFormatted,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                            color: AppTheme.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                          );
                        },
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dropdown control for date filtering matching user dashboard table style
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
              label: WeekHelper.getWeekRangeLabel(wId),
              selected: wId == selectedWeekId,
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          gradient: AppTheme.primaryGradient,
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.filter_list_rounded,
              size: 16,
              color: Colors.white,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 6),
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

/// Export / print control for the weekly timesheet report.
class _ExportMenu extends StatelessWidget {
  final List<Map<String, dynamic>> rows;
  final String weekLabel;

  const _ExportMenu({required this.rows, required this.weekLabel});

  /// Adapts the screen's untyped payroll rows into the export service's shape.
  List<ReportRow> _toReportRows() {
    return rows.map((row) {
      final worker = row['worker'] as WorkerModel;
      final submissions = row['submissions'] as List<JobSubmissionModel>;
      return ReportRow(
        workerName: NameUtils.display(worker.username),
        totalJobs: (row['totalJobs'] as int?) ?? 0,
        totalMinutes: submissions.fold(0, (sum, s) => sum + s.totalMinutes),
        submissions: submissions,
      );
    }).toList();
  }

  Future<void> _run(BuildContext context, String kind) async {
    if (rows.isEmpty) {
      await showWebAlert(
        context,
        title: 'Nothing to Export',
        message: 'No submissions were recorded for $weekLabel.',
        type: AlertType.warning,
      );
      return;
    }

    final reportRows = _toReportRows();
    try {
      final AbstractDatabaseService db = FirestoreService();
      final companyName = (await db.getCompanyProfile()).displayName;

      switch (kind) {
        case 'pdf':
          await ReportExportService.exportPdf(
            rows: reportRows,
            weekLabel: weekLabel,
            adminName: 'Administrator',
            companyName: companyName,
          );
        case 'excel':
          await ReportExportService.exportExcel(
            rows: reportRows,
            weekLabel: weekLabel,
          );
        case 'csv':
          await ReportExportService.exportCsv(
            rows: reportRows,
            weekLabel: weekLabel,
          );
        case 'print':
          await ReportExportService.printReport(
            rows: reportRows,
            weekLabel: weekLabel,
            adminName: 'Administrator',
            companyName: companyName,
          );
      }
    } catch (e) {
      if (!context.mounted) return;
      await showWebAlert(
        context,
        title: 'Export Failed',
        message: '$e',
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Export report',
      offset: const Offset(0, 6),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTheme.cardBorder),
      ),
      color: Colors.white,
      elevation: 0,
      onSelected: (kind) => _run(context, kind),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'pdf',
          height: 40,
          child: _ExportMenuRow(
            icon: Icons.picture_as_pdf_rounded,
            label: 'Export PDF',
          ),
        ),
        PopupMenuItem(
          value: 'excel',
          height: 40,
          child: _ExportMenuRow(
            icon: Icons.table_chart_rounded,
            label: 'Export Excel',
          ),
        ),
        PopupMenuItem(
          value: 'csv',
          height: 40,
          child: _ExportMenuRow(
            icon: Icons.description_rounded,
            label: 'Export CSV',
          ),
        ),
        PopupMenuItem(
          value: 'print',
          height: 40,
          child: _ExportMenuRow(icon: Icons.print_rounded, label: 'Print'),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppTheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.download_rounded, size: 16, color: AppTheme.primary),
            SizedBox(width: 7),
            Text(
              'Export',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: AppTheme.primary,
              ),
            ),
            SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: AppTheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _ExportMenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: AppTheme.primary),
        const SizedBox(width: 10),
        Text(
          label,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// One job batch within a submission: how many jobs, how long each took, and
/// what that comes to. A submission can log several of these on the same day
/// — e.g. 20 jobs at 5 minutes each, then 10 more at 20 minutes each — so the
/// total alone doesn't show how the hours were actually made up.
class JobEntryLine extends StatelessWidget {
  final JobEntry entry;

  const JobEntryLine({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.circle,
          size: 4,
          color: AppTheme.textMuted.withValues(alpha: 0.6),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${entry.jobs} ${entry.jobs == 1 ? 'job' : 'jobs'}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const TextSpan(
                  text: '  ×  ',
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
                TextSpan(
                  text: '${entry.minutesPerJob}m each',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          WeekHelper.formatMinutes(entry.totalMinutes),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppTheme.success,
          ),
        ),
      ],
    );
  }
}
