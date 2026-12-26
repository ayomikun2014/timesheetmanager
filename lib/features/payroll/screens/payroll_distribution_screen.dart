import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/utils/week_helper.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/copyable_text.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../admin/providers/payroll_provider.dart';
import '../../auth/models/worker_model.dart';
import '../../worker/models/job_submission_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/payroll_models.dart';
import '../models/payroll_scope.dart';
import '../../projects/models/pay_period.dart';
import '../../projects/models/project_model.dart';
import '../../projects/providers/project_provider.dart';
import '../providers/payroll_distribution_provider.dart';
import '../services/payroll_export_service.dart';
import '../models/paystub_model.dart';
import '../services/paystub_pdf_service.dart';
import '../utils/payroll_format.dart';
import '../widgets/bulk_mark_paid_dialog.dart';
import '../widgets/lost_hours_cards.dart';
import '../widgets/mark_paid_dialog.dart';

/// Admin-only payroll distribution workspace.
///
/// Reads worked hours from [PayrollProvider] (the existing timesheet source)
/// and payroll settings from [PayrollDistributionProvider]; every keystroke
/// recalculates, so there is no explicit "calculate" step.
/// Payroll for one project, one pay period at a time.
///
/// The project comes from the sidebar rather than a control on the page: two
/// projects can be paying different stretches of time at once, so "which
/// payroll am I looking at" has to be answered before anything on screen
/// means anything.
class PayrollDistributionScreen extends StatefulWidget {
  /// Which project's payroll to show. Falls back to the first active project
  /// when absent, so the screen is still usable if it is reached directly.
  final String? projectId;

  const PayrollDistributionScreen({super.key, this.projectId});

  @override
  State<PayrollDistributionScreen> createState() =>
      _PayrollDistributionScreenState();
}

class _PayrollDistributionScreenState extends State<PayrollDistributionScreen> {
  final _rateController = TextEditingController();
  final _poolController = TextEditingController();
  final _unclearedController = TextEditingController();
  final _feeController = TextEditingController();
  final _searchController = TextEditingController();

  /// The week the text fields currently mirror. Used to refill them when the
  /// admin switches week, since each week now carries its own saved figures.
  int? _syncedInputVersion;

  /// The period this screen is working on, or null for the current one. Held
  /// here, not in [PayrollProvider], so browsing another week on the
  /// dashboard or reports cannot swap the figures out from under an
  /// in-progress payroll run.
  ///
  /// Kept across a project switch on purpose: it is resolved through the new
  /// project's own grid, so moving from a weekly project to a fortnightly one
  /// lands on the period covering the same dates rather than jumping to today.
  String? _periodId;

  bool _expandSettings = true;
  bool _expandDeductions = false;
  bool _expandExcluded = false;
  bool _expandAccountLostHours = false;
  bool _expandSummary = true;

  /// Worker currently picked in the per-account lost-hours card. Screen-local
  /// — it is a browsing choice, not part of the payroll figures, so it does
  /// not belong in [PayrollInput] or get saved.
  String? _accountLostHoursWorkerId;

  @override
  void initState() {
    super.initState();
    // Restore the admin's saved column choices for this device.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<PayrollDistributionProvider>().loadColumnPreferences();
      }
    });
  }

  @override
  void dispose() {
    _rateController.dispose();
    _poolController.dispose();
    _unclearedController.dispose();
    _feeController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Mirrors provider state into the text fields once (and again whenever a
  /// saved snapshot is loaded), without fighting the user mid-typing.
  void _syncControllers(PayrollInput input) {
    String fmt(double v) => v == 0 ? '' : _trimZeros(v);
    if (_rateController.text != fmt(input.exchangeRate)) {
      _rateController.text = fmt(input.exchangeRate);
    }
    if (_poolController.text != fmt(input.salaryPoolUsd)) {
      _poolController.text = fmt(input.salaryPoolUsd);
    }
    if (_unclearedController.text != fmt(input.totalUnclearedHours)) {
      _unclearedController.text = fmt(input.totalUnclearedHours);
    }
    if (_feeController.text != fmt(input.deductionFee)) {
      _feeController.text = fmt(input.deductionFee);
    }
  }

  static String _trimZeros(double v) {
    final s = v.toStringAsFixed(2);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  List<PayrollEmployeeInput> _employeesFrom(
    PayrollProvider source,
    PayrollScope scope,
  ) {
    final employees = <PayrollEmployeeInput>[];
    for (final row in source.payrollRowsForPeriod(scope)) {
      final worker = row['worker'] as WorkerModel;
      final hours = (row['actualHours'] as double?) ?? 0.0;
      if (hours <= 0) continue; // no timesheet hours this week

      // Hours split by the account they were worked against, so lost hours
      // can be charged to the account that actually fell short instead of
      // everything the worker did that week.
      final accountHours = <String, double>{};
      for (final sub in (row['submissions'] as List<JobSubmissionModel>)) {
        final account = sub.account.trim();
        if (account.isEmpty) continue;
        accountHours[account] =
            (accountHours[account] ?? 0.0) + sub.totalMinutes / 60.0;
      }

      employees.add(
        PayrollEmployeeInput(
          workerId: worker.workerId,
          workerName: NameUtils.display(worker.username),
          actualHours: hours,
          accountName: worker.accountName,
          accountNumber: worker.accountNumber,
          bankName: worker.bankName,
          accountHours: accountHours,
        ),
      );
    }
    employees.sort((a, b) => a.workerName.compareTo(b.workerName));
    return employees;
  }

  /// The project this screen is showing.
  ///
  /// An inactive project is still resolvable by id: retiring a project must
  /// not strand a period of its work that has not been paid yet.
  ProjectModel? _resolveProject(ProjectProvider projects) {
    final named = projects.byId(widget.projectId);
    if (named != null) return named;
    if (projects.activeProjects.isNotEmpty) {
      return projects.activeProjects.first;
    }
    return projects.projects.isEmpty ? null : projects.projects.first;
  }

  @override
  Widget build(BuildContext context) {
    // Payroll moves money, so it re-checks the admin session itself rather
    // than trusting that navigation alone kept workers out.
    if (!context.watch<AuthProvider>().isAdminLoggedIn) {
      return const _AccessDenied();
    }

    final source = context.watch<PayrollProvider>();
    final payroll = context.watch<PayrollDistributionProvider>();
    final projects = context.watch<ProjectProvider>();

    // Placeholder until the period's submissions land — payroll figures
    // derived from a half-loaded employee list would be misleading.
    if (source.isLoading || projects.isLoading) {
      return const AppPageSkeleton(hero: false, statTiles: 0);
    }

    final project = _resolveProject(projects);
    if (project == null) return const _NoProjects();

    // Resolved through this project's own grid, so a period id carried over
    // from another project snaps onto the equivalent period here.
    final period = _periodId == null
        ? PayPeriod.current(project)
        : PayPeriod.fromId(project, _periodId!);
    final scope = PayrollScope.of(project, period);

    // Both paid/unpaid status and the payroll figures belong to one run, so
    // follow whichever is selected. Both no-op unless the run changed.
    payroll.watchPaymentStatusFor(scope);
    payroll.watchPayrollInputFor(scope);

    // Refill the text fields only when figures arrive from the server (a week
    // change or the initial load). Keyed on the provider's load counter rather
    // than on the values themselves, so live typing is never overwritten.
    if (_syncedInputVersion != payroll.inputVersion) {
      _syncedInputVersion = payroll.inputVersion;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncControllers(payroll.input);
      });
    }

    final employees = _employeesFrom(source, scope);
    final result = payroll.calculateFor(employees);
    final weekLabel = '${project.name} · ${period.shortLabel}';
    final isDesktop = ResponsiveLayout.isDesktop(context);

    // Hours logged against a project that no longer exists would otherwise
    // fall out of every run at once, with nothing on screen to say so.
    final orphans = source.submissionsWithUnknownProject(
      projects.projects,
      period.weekIds,
    );

    void clearAll() {
      payroll.clearInputs();
      _rateController.clear();
      _poolController.clear();
      _unclearedController.clear();
      _searchController.clear();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        // Stretch so every section card fills the width rather than shrinking
        // to fit its own content.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(
            project: project,
            period: period,
            periods: source.availablePeriodsFor(project),
            onPeriodSelected: (id) => setState(() => _periodId = id),
            source: source,
            payroll: payroll,
            result: result,
            weekLabel: weekLabel,
            onClear: clearAll,
          ),
          const SizedBox(height: 14),

          if (payroll.legacyInput != null) ...[
            _LegacyFiguresBanner(payroll: payroll, project: project),
            const SizedBox(height: 14),
          ],

          if (orphans.isNotEmpty) ...[
            _OrphanWorkBanner(submissions: orphans),
            const SizedBox(height: 14),
          ],

          _SectionOnePayrollInput(
            payroll: payroll,
            rateController: _rateController,
            poolController: _poolController,
            unclearedController: _unclearedController,
            feeController: _feeController,
            expanded: _expandSettings,
            onToggle: () => setState(() => _expandSettings = !_expandSettings),
          ),
          const SizedBox(height: 14),

          _buildLostHoursSection(
            payroll: payroll,
            employees: employees,
            result: result,
            isDesktop: isDesktop,
          ),
          const SizedBox(height: 14),

          _SectionThreeSummary(
            summary: result.summary,
            result: result,
            expanded: _expandSummary,
            onToggle: () => setState(() => _expandSummary = !_expandSummary),
          ),
          const SizedBox(height: 14),

          _EmployeePayrollTable(
            payroll: payroll,
            result: result,
            employees: employees,
            searchController: _searchController,
            workers: source.workers,
          ),
        ],
      ),
    );
  }

  /// The three lost-hours cards, laid out as a responsive grid on desktop or
  /// today's vertical stack below the desktop breakpoint. Kept as one method
  /// (rather than inline in [build]) since all three need the same toggle
  /// state and share one visibility condition.
  Widget _buildLostHoursSection({
    required PayrollDistributionProvider payroll,
    required List<PayrollEmployeeInput> employees,
    required PayrollCalculationResult result,
    required bool isDesktop,
  }) {
    final sectionTwo = _SectionTwoFixedDeductions(
      payroll: payroll,
      employees: employees,
      result: result,
      expanded: _expandDeductions,
      onToggle: () => setState(() => _expandDeductions = !_expandDeductions),
    );

    final excludedCard = ExcludedWorkersCard(
      payroll: payroll,
      employees: employees,
      expanded: _expandExcluded,
      onToggle: () => setState(() => _expandExcluded = !_expandExcluded),
    );

    final accountLostHoursCard = AccountLostHoursCard(
      payroll: payroll,
      employees: employees,
      selectedWorkerId: _accountLostHoursWorkerId,
      onSelectWorker: (id) => setState(() => _accountLostHoursWorkerId = id),
      expanded: _expandAccountLostHours,
      onToggle: () =>
          setState(() => _expandAccountLostHours = !_expandAccountLostHours),
    );

    if (isDesktop) {
      return LostHoursSectionGrid(
        children: [excludedCard, accountLostHoursCard, sectionTwo],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        excludedCard,
        const SizedBox(height: 14),
        accountLostHoursCard,
        const SizedBox(height: 14),
        sectionTwo,
      ],
    );
  }
}

class _AccessDenied extends StatelessWidget {
  const _AccessDenied();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_rounded, size: 40, color: AppTheme.textMuted),
            SizedBox(height: 14),
            Text(
              'Admin access required',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
            SizedBox(height: 5),
            Text(
              'Payroll distribution is restricted to administrators.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

// ────────────────────────────────────────────────────────────── Toolbar ─────
class _Toolbar extends StatelessWidget {
  final PayrollProvider source;
  final PayrollDistributionProvider payroll;
  final PayrollCalculationResult result;
  final String weekLabel;
  final VoidCallback onClear;

  /// The run this screen is on, and how to change it. Passed down rather than
  /// read from the provider so the selection stays local to this screen.
  final ProjectModel project;
  final PayPeriod period;
  final List<PayPeriod> periods;
  final ValueChanged<String> onPeriodSelected;

  const _Toolbar({
    required this.source,
    required this.payroll,
    required this.result,
    required this.weekLabel,
    required this.onClear,
    required this.project,
    required this.period,
    required this.periods,
    required this.onPeriodSelected,
  });

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        ),
        title: const Text('Clear payroll settings?'),
        content: Text(
          'This resets the exchange rate, salary pool, uncleared hours and '
          'every fixed deduction for ${project.name}, '
          '${period.shortLabel}. Other periods and other projects keep '
          'their own figures.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      onClear();
    }
  }

  Future<void> _export(BuildContext context, String kind) async {
    // Export what the table is showing. The same filter the table applies, so
    // a search narrowed to a few people produces a sheet of exactly those
    // people — including its totals, which are derived from these rows.
    final rows = payroll.applyFilters(result.rows);

    if (rows.isEmpty) {
      await showWebAlert(
        context,
        title: 'Nothing to Export',
        message: result.rows.isEmpty
            ? 'This payroll has no employee rows yet.'
            : 'No rows match the current search, so there is nothing to '
                  'export. Clear the search to export everyone.',
        type: AlertType.warning,
      );
      return;
    }

    try {
      final AbstractDatabaseService db = FirestoreService();
      final companyName = (await db.getCompanyProfile()).displayName;

      switch (kind) {
        case 'bank':
          // Always the same five columns regardless of which columns the
          // table happens to be showing — this sheet exists to be handed
          // straight to the bank.
          await PayrollExportService.exportBankSheet(
            rows: rows,
            narration: '${companyName.toUpperCase()} PAYROLL',
            weekLabel: weekLabel,
          );
        case 'csv':
          await PayrollExportService.exportCsv(
            result: result,
            rows: rows,
            weekLabel: weekLabel,
          );
        case 'excel':
          await PayrollExportService.exportExcel(
            result: result,
            rows: rows,
            weekLabel: weekLabel,
          );
        case 'pdf':
          await PayrollExportService.exportPdf(
            result: result,
            rows: rows,
            weekLabel: weekLabel,
            adminName: 'Administrator',
            companyName: companyName,
          );
        case 'print':
          await PayrollExportService.printReport(
            result: result,
            rows: rows,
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
    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Period picker. Cycle-aware: a fortnightly project offers one
          // entry per fortnight, not one per week inside it.
          PopupMenuButton<String>(
            tooltip: 'Select pay period',
            offset: const Offset(0, 6),
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppTheme.cardBorder),
            ),
            color: Colors.white,
            elevation: 0,
            onSelected: onPeriodSelected,
            itemBuilder: (context) => [
              for (final option in periods)
                PopupMenuItem<String>(
                  value: option.id,
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        option.label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: option == period
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: option == period
                              ? AppTheme.primary
                              : AppTheme.textPrimary,
                        ),
                      ),
                      if (option == period) ...[
                        const SizedBox(width: 10),
                        const Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: AppTheme.primary,
                        ),
                      ],
                    ],
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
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
                      weekLabel,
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
          ),

          _SaveStatusChip(state: payroll.saveState),
          _ToolbarButton(
            icon: Icons.restart_alt_rounded,
            label: 'Clear',
            tone: AppTheme.danger,
            onTap: () => _confirmClear(context),
          ),
          // Export menu
          PopupMenuButton<String>(
            tooltip: 'Export payroll',
            offset: const Offset(0, 6),
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppTheme.cardBorder),
            ),
            color: Colors.white,
            elevation: 0,
            onSelected: (kind) => _export(context, kind),
            itemBuilder: (context) => const [
              // First, because it is the one that moves money.
              PopupMenuItem(
                value: 'bank',
                height: 40,
                child: _ExportMenuRow(
                  icon: Icons.account_balance_rounded,
                  label: 'Bank Sheet',
                ),
              ),
              PopupMenuDivider(height: 8),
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
            ],
            child: const _ToolbarButtonShell(
              icon: Icons.download_rounded,
              label: 'Export',
              trailing: Icons.keyboard_arrow_down_rounded,
            ),
          ),
        ],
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

class _ToolbarButtonShell extends StatelessWidget {
  final IconData icon;
  final String label;
  final IconData? trailing;
  final Color? tone;
  final bool enabled;

  const _ToolbarButtonShell({
    required this.icon,
    required this.label,
    this.trailing,
    this.tone,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final color = enabled ? (tone ?? AppTheme.primary) : AppTheme.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: enabled ? color.withValues(alpha: 0.08) : AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        border: Border.all(
          color: enabled ? color.withValues(alpha: 0.25) : AppTheme.cardBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: color,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 4),
            Icon(trailing, size: 16, color: color),
          ],
        ],
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? tone;

  const _ToolbarButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        child: _ToolbarButtonShell(
          icon: icon,
          label: label,
          tone: tone,
          enabled: onTap != null,
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────── Section 1 — Payroll Input ─────
class _SectionOnePayrollInput extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final TextEditingController rateController;
  final TextEditingController poolController;
  final TextEditingController unclearedController;
  final TextEditingController feeController;
  final bool expanded;
  final VoidCallback onToggle;

  const _SectionOnePayrollInput({
    required this.payroll,
    required this.rateController,
    required this.poolController,
    required this.unclearedController,
    required this.feeController,
    required this.expanded,
    required this.onToggle,
  });

  static final _numeric = <TextInputFormatter>[
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
  ];

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            step: '1',
            title: 'Payroll Settings',
            subtitle: 'Everything recalculates as you type, no run button.',
            icon: Icons.tune_rounded,
            expanded: expanded,
            onToggle: onToggle,
          ),
          if (expanded) ...[
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) {
                final columns = c.maxWidth > 900
                    ? 4
                    : (c.maxWidth > 560 ? 2 : 1);
                final gap = 12.0;
                final width = columns == 1
                    ? c.maxWidth
                    : (c.maxWidth - gap * (columns - 1)) / columns;

                final rateVal = double.tryParse(rateController.text.trim());
                final rateError =
                    (rateController.text.isNotEmpty &&
                        (rateVal == null || rateVal <= 0))
                    ? 'Rate must be > 0'
                    : null;

                final poolVal = double.tryParse(poolController.text.trim());
                final poolError =
                    (poolController.text.isNotEmpty &&
                        (poolVal == null || poolVal < 0))
                    ? 'Pool cannot be negative'
                    : null;

                final unclearedVal = double.tryParse(
                  unclearedController.text.trim(),
                );
                final unclearedError =
                    (unclearedController.text.isNotEmpty &&
                        (unclearedVal == null || unclearedVal < 0))
                    ? 'Uncleared hours cannot be negative'
                    : null;

                final feeVal = double.tryParse(feeController.text.trim());
                final feeError =
                    (feeController.text.isNotEmpty &&
                        (feeVal == null || feeVal < 0))
                    ? 'Fee cannot be negative'
                    : null;

                return Wrap(
                  spacing: gap,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: _NumberField(
                        label: 'Exchange Rate (₦ per \$1)',
                        hint: 'e.g. 1375',
                        controller: rateController,
                        formatters: _numeric,
                        errorText: rateError,
                        onChanged: (v) => payroll.setExchangeRate(_parse(v)),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _NumberField(
                        label: 'Total Salary Pool (USD)',
                        hint: 'e.g. 1548.87',
                        controller: poolController,
                        formatters: _numeric,
                        errorText: poolError,
                        onChanged: (v) => payroll.setSalaryPoolUsd(_parse(v)),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _DerivedField(
                        label: 'Total Salary Pool (NGN)',
                        value: PayrollFormat.money(
                          payroll.salaryPoolNgn,
                          payroll.currency,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _NumberField(
                        label: 'Total Uncleared Hours',
                        hint: 'e.g. 58.78',
                        controller: unclearedController,
                        formatters: _numeric,
                        errorText: unclearedError,
                        onChanged: (v) =>
                            payroll.setTotalUnclearedHours(_parse(v)),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _NumberField(
                        label: 'Fixed Deduction Fee (NGN)',
                        hint: 'e.g. 500',
                        controller: feeController,
                        formatters: _numeric,
                        errorText: feeError,
                        onChanged: (v) => payroll.setDeductionFee(_parse(v)),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  static double _parse(String raw) {
    final v = double.tryParse(raw.trim());
    return (v == null || !v.isFinite || v < 0) ? 0.0 : v;
  }
}

class _NumberField extends StatelessWidget {
  final String label;
  final String hint;
  final TextEditingController controller;
  final List<TextInputFormatter> formatters;
  final ValueChanged<String> onChanged;
  final String? errorText;

  const _NumberField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.formatters,
    required this.onChanged,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12.5,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: formatters,
          onChanged: onChanged,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
            color: AppTheme.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: hint,
            errorText: errorText,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _DerivedField extends StatelessWidget {
  final String label;
  final String value;

  const _DerivedField({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(width: 5),
            const Icon(Icons.bolt_rounded, size: 13, color: AppTheme.primary),
          ],
        ),
        const SizedBox(height: 6),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(AppTheme.inputRadius),
          ),
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

/// Card header for steps 1–3. Tapping anywhere on it (or the chevron)
/// collapses the card body, so the card itself keeps its normal styling —
/// only its contents come and go.
class _SectionHeader extends StatelessWidget {
  final String step;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool expanded;
  final VoidCallback? onToggle;

  const _SectionHeader({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.expanded = true,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: Colors.white),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'STEP $step',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: AppTheme.primary,
                    ),
                  ),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: expanded ? 'Collapse' : 'Expand',
          onPressed: onToggle,
          icon: AnimatedRotation(
            turns: expanded ? 0 : -0.25,
            duration: const Duration(milliseconds: 180),
            child: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 22,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

// ──────────────────────────────── Lost-hours cards, desktop grid ────────────
/// Lays out the fixed-deductions, excluded-workers and account-lost-hours
/// cards side by side on desktop instead of stacking them full-width.
///
/// `Wrap`, not `Row`+`Expanded`: three cards don't split evenly across two
/// columns, so `Wrap` lets the third flow onto its own row — the same
/// technique [_SectionThreeSummary] already uses for its own tile counts.
/// Top-aligned rather than stretched/centered, because each card expands or
/// collapses independently via its own toggle, so their heights routinely
/// differ.
///
/// Public (not `_`-prefixed) so it can be pumped directly in a widget test
/// with plain placeholder children — the real cards it holds need live
/// [PayrollDistributionProvider] data this widget doesn't, so testing this
/// column-count logic in isolation is the only practical way to verify it.
class LostHoursSectionGrid extends StatelessWidget {
  final List<Widget> children;

  const LostHoursSectionGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 1180
            ? 3
            : constraints.maxWidth > 700
            ? 2
            : 1;
        const gap = 14.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

// ────────────────────────────────────── Section 2 — Fixed Deductions ────────
class _SectionTwoFixedDeductions extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final List<PayrollEmployeeInput> employees;
  final PayrollCalculationResult result;

  final bool expanded;
  final VoidCallback onToggle;

  const _SectionTwoFixedDeductions({
    required this.payroll,
    required this.employees,
    required this.result,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final deductions = payroll.input.fixedDeductions;
    final summary = result.summary;

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            step: '2',
            title: 'Fixed Lost Hours',
            subtitle:
                'Deducted from specific employees before anything is shared out.',
            icon: Icons.person_remove_rounded,
            expanded: expanded,
            onToggle: onToggle,
          ),
          if (expanded) ...[
            const SizedBox(height: 14),

            // Explainer, driven by the live figures so it always reflects reality
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppTheme.info.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.info.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 16,
                        color: AppTheme.info,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'How fixed deductions work',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: AppTheme.info,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Fixed lost hours come off the named employees first. '
                    'Whatever uncleared hours remain are then spread across '
                    'everyone in proportion to the hours they actually worked.',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _MathChip(
                        label: 'Uncleared',
                        value: PayrollFormat.hoursWithUnit(
                          payroll.input.totalUnclearedHours,
                        ),
                      ),
                      const Text('−', style: TextStyle(fontSize: 13)),
                      _MathChip(
                        label: 'Fixed',
                        value: PayrollFormat.hoursWithUnit(
                          summary.totalFixedLostHours,
                        ),
                      ),
                      const Text('=', style: TextStyle(fontSize: 13)),
                      _MathChip(
                        label: 'Shared proportionally',
                        value: PayrollFormat.hoursWithUnit(
                          summary.remainingLostHours,
                        ),
                        highlight: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            if (deductions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'No fixed deductions. Every uncleared hour will be shared '
                  'proportionally.',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
                ),
              )
            else
              for (var i = 0; i < deductions.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DeductionRow(
                    index: i,
                    deduction: deductions[i],
                    employees: employees,
                    payroll: payroll,
                    hasIssue: result.issues.any(
                      (issue) =>
                          issue.workerId != null &&
                          issue.workerId == deductions[i].workerId,
                    ),
                  ),
                ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: payroll.addFixedDeduction,
                  borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_circle_outline_rounded,
                          size: 16,
                          color: AppTheme.primary,
                        ),
                        SizedBox(width: 7),
                        Text(
                          'Add Another Employee',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MathChip extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _MathChip({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = highlight ? AppTheme.primary : AppTheme.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlight
            ? AppTheme.primary.withValues(alpha: 0.10)
            : Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        border: Border.all(
          color: highlight
              ? AppTheme.primary.withValues(alpha: 0.3)
              : AppTheme.cardBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label ', style: TextStyle(fontSize: 10.5, color: color)),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: highlight ? AppTheme.primary : AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeductionRow extends StatefulWidget {
  final int index;
  final FixedDeduction deduction;
  final List<PayrollEmployeeInput> employees;
  final PayrollDistributionProvider payroll;
  final bool hasIssue;

  const _DeductionRow({
    required this.index,
    required this.deduction,
    required this.employees,
    required this.payroll,
    required this.hasIssue,
  });

  @override
  State<_DeductionRow> createState() => _DeductionRowState();
}

class _DeductionRowState extends State<_DeductionRow> {
  late final TextEditingController _hoursController;

  @override
  void initState() {
    super.initState();
    _hoursController = TextEditingController(
      text: widget.deduction.hours == 0
          ? ''
          : widget.deduction.hours.toString(),
    );
  }

  @override
  void dispose() {
    _hoursController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedIds = widget.payroll.input.fixedDeductions
        .map((d) => d.workerId)
        .toSet();

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: widget.hasIssue
            ? AppTheme.danger.withValues(alpha: 0.04)
            : AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.hasIssue
              ? AppTheme.danger.withValues(alpha: 0.45)
              : AppTheme.cardBorder,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 620;

          final employeeField = DropdownButtonFormField<String>(
            initialValue: widget.deduction.workerId.isEmpty
                ? null
                : widget.deduction.workerId,
            isExpanded: true,
            hint: const Text(
              'Select employee',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
            ),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
            items: widget.employees.map((e) {
              // Employees already used elsewhere are dimmed to steer the admin
              // away from creating a duplicate row.
              final taken =
                  selectedIds.contains(e.workerId) &&
                  e.workerId != widget.deduction.workerId;
              return DropdownMenuItem(
                value: e.workerId,
                child: Text(
                  e.workerName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: taken ? AppTheme.textMuted : AppTheme.textPrimary,
                  ),
                ),
              );
            }).toList(),
            onChanged: (id) {
              if (id == null) return;
              final employee = widget.employees.firstWhere(
                (e) => e.workerId == id,
              );
              widget.payroll.updateFixedDeduction(
                widget.index,
                widget.deduction.copyWith(
                  workerId: id,
                  workerName: employee.workerName,
                ),
              );
            },
          );

          final hoursField = TextField(
            controller: _hoursController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Hours',
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
            onChanged: (v) {
              final parsed = double.tryParse(v.trim()) ?? 0.0;
              widget.payroll.updateFixedDeduction(
                widget.index,
                widget.deduction.copyWith(
                  hours: parsed.isFinite && parsed >= 0 ? parsed : 0.0,
                ),
              );
            },
          );

          final deleteButton = IconButton(
            tooltip: 'Remove deduction',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: AppTheme.danger,
            ),
            onPressed: () => widget.payroll.removeFixedDeduction(widget.index),
          );

          // Employee, hours and delete stay on one line at every width; the
          // hours box just gets narrower on small screens.
          return Row(
            children: [
              Expanded(child: employeeField),
              const SizedBox(width: 8),
              SizedBox(width: narrow ? 78 : 110, child: hoursField),
              const SizedBox(width: 2),
              deleteButton,
            ],
          );
        },
      ),
    );
  }
}

// ────────────────────────────────────────────── Section 3 — Summary ─────────
class _SectionThreeSummary extends StatelessWidget {
  final PayrollSummary summary;
  final PayrollCalculationResult result;
  final bool expanded;
  final VoidCallback? onToggle;

  const _SectionThreeSummary({
    required this.summary,
    required this.result,
    this.expanded = true,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final currency = context.watch<PayrollDistributionProvider>().currency;
    String cash(double v) => PayrollFormat.money(v, currency);

    final tiles = <_SummaryTileData>[
      _SummaryTileData(
        'Total Workers',
        '${summary.totalWorkers}',
        Icons.groups_rounded,
        AppTheme.primary,
      ),
      _SummaryTileData(
        'Total Actual Hours',
        PayrollFormat.hours(summary.totalActualHours),
        Icons.schedule_rounded,
        AppTheme.accent,
      ),
      _SummaryTileData(
        'Total Fixed Lost',
        PayrollFormat.hours(summary.totalFixedLostHours),
        Icons.person_remove_rounded,
        AppTheme.warning,
      ),
      _SummaryTileData(
        'Remaining Lost',
        PayrollFormat.hours(summary.remainingLostHours),
        Icons.call_split_rounded,
        AppTheme.warning,
      ),
      _SummaryTileData(
        'Total Lost Hours',
        PayrollFormat.hours(summary.totalLostHours),
        Icons.remove_circle_outline_rounded,
        AppTheme.danger,
      ),
      _SummaryTileData(
        'Total Net Hours',
        PayrollFormat.hours(summary.totalNetHours),
        Icons.check_circle_outline_rounded,
        AppTheme.success,
      ),
      // Money tiles depend on the mode: Total Amount shows the deduction
      // trail (amount -> hourly -> withheld -> payable) so it is obvious
      // where the missing money went.
      if (summary.calculationMode == PayrollCalculationMode.totalAmount) ...[
        _SummaryTileData(
          'Total Amount',
          cash(summary.salaryPoolNgn),
          Icons.savings_rounded,
          AppTheme.accent,
        ),
        _SummaryTileData(
          'Hourly Value',
          '${cash(summary.hourlyValue)}/hr',
          Icons.speed_rounded,
          AppTheme.primary,
        ),
        _SummaryTileData(
          'Lost Hour Value',
          cash(summary.lostHourValue),
          Icons.money_off_rounded,
          AppTheme.danger,
        ),
        _SummaryTileData(
          'Payroll Amount',
          cash(summary.payrollPoolNgn),
          Icons.account_balance_wallet_rounded,
          AppTheme.success,
        ),
      ] else ...[
        _SummaryTileData(
          'Salary Pool (USD)',
          PayrollFormat.usd(summary.salaryPoolUsd),
          Icons.attach_money_rounded,
          AppTheme.success,
        ),
        _SummaryTileData(
          'Exchange Rate',
          PayrollFormat.rate(summary.exchangeRate, currency),
          Icons.currency_exchange_rounded,
          AppTheme.accent,
        ),
        _SummaryTileData(
          'Salary Pool (NGN)',
          cash(summary.salaryPoolNgn),
          Icons.account_balance_wallet_rounded,
          AppTheme.primary,
        ),
      ],
      _SummaryTileData(
        'Total Allocated',
        cash(summary.totalAllocatedSalary),
        result.isBalanced
            ? Icons.verified_rounded
            : Icons.report_problem_rounded,
        result.isBalanced ? AppTheme.success : AppTheme.danger,
      ),
    ];

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            step: '3',
            title: 'Payroll Summary',
            subtitle: result.isBalanced
                ? 'Allocated salaries reconcile with the pool exactly.'
                : 'Allocated salaries do not match the pool, check the inputs.',
            icon: Icons.summarize_rounded,
            expanded: expanded,
            onToggle: onToggle ?? () {},
          ),
          if (expanded) ...[
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) {
                final columns = c.maxWidth > 1100
                    ? 5
                    : c.maxWidth > 820
                    ? 4
                    : c.maxWidth > 560
                    ? 3
                    : 2;
                const gap = 10.0;
                final width = (c.maxWidth - gap * (columns - 1)) / columns;

                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tile in tiles)
                      SizedBox(
                        width: width,
                        child: _SummaryTile(data: tile),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryTileData {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const _SummaryTileData(this.label, this.value, this.icon, this.color);
}

class _SummaryTile extends StatelessWidget {
  final _SummaryTileData data;
  const _SummaryTile({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: data.color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: data.color.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(data.icon, size: 14, color: data.color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          // Animates between values so live edits are easy to follow.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 1, end: 1),
            duration: const Duration(milliseconds: 220),
            builder: (context, _, child) => child!,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                data.value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                  letterSpacing: -0.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────── Employee table ────────────
class _EmployeePayrollTable extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final PayrollCalculationResult result;
  final List<PayrollEmployeeInput> employees;
  final TextEditingController searchController;
  final List<WorkerModel> workers;

  const _EmployeePayrollTable({
    required this.payroll,
    required this.result,
    required this.employees,
    required this.searchController,
    required this.workers,
  });

  @override
  Widget build(BuildContext context) {
    final filtered = payroll.applyFilters(result.rows);
    final visible = payroll.paginate(filtered);
    final pages = payroll.pageCount(filtered.length);
    final unpaidRows = result.rows
        .where((r) => !r.paymentStatus.isPaid)
        .toList();
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    String cash(double v) => PayrollFormat.money(v, payroll.currency);

    Future<void> openBulkMarkPaid() async {
      final captured = await BulkMarkPaidDialog.show(
        context,
        unpaidRows: unpaidRows,
        currency: payroll.currency,
      );
      if (captured == null || !context.mounted) return;

      final error = await payroll.markMultiplePaid(
        rows: captured.selectedRows,
        summary: result.summary,
        workers: workers,
        paymentMethod: captured.method,
        paymentDate: captured.paymentDate,
      );

      if (!context.mounted) return;

      if (error != null) {
        await showWebAlert(
          context,
          title: 'Could Not Complete Payments',
          message: error,
          type: AlertType.error,
        );
      } else {
        final count = captured.selectedRows.length;
        final totalNet = captured.selectedRows.fold<double>(
          0,
          (s, r) => s + r.netPayable,
        );
        final totalGross = captured.selectedRows.fold<double>(
          0,
          (s, r) => s + r.salary,
        );
        final totalDeductions = captured.selectedRows.fold<double>(
          0,
          (s, r) => s + r.deductionFee,
        );

        await showWebAlert(
          context,
          title: 'Bulk Payment Completed',
          message:
              'Successfully marked $count worker${count == 1 ? '' : 's'} as Paid and issued paystubs.\n\n'
              '• Total Gross: ${cash(totalGross)}\n'
              '• Total Deductions: -${cash(totalDeductions)}\n'
              '• Total Net Payment: ${cash(totalNet)}',
          type: AlertType.success,
        );
      }
    }

    final showFixedLost = false;

    // Each spec owns both its header and its cell, so a hidden column can
    // never leave the two lists out of step.
    final allSpecs = <_ColumnSpec>[
      _ColumnSpec(
        'Employee',
        PayrollSortColumn.employee,
        cell: (row) => _EmployeeCell(row: row),
      ),
      _ColumnSpec(
        'Actual',
        PayrollSortColumn.actualHours,
        numeric: true,
        cell: (row) => _num(PayrollFormat.hours(row.actualHours)),
      ),
      _ColumnSpec(
        'Fixed Lost',
        PayrollSortColumn.fixedLostHours,
        numeric: true,
        // Fixed deductions only exist in Mixed mode — in Proportional this
        // would be a column of zeroes.
        available: showFixedLost,
        cell: (row) => _num(
          PayrollFormat.hours(row.fixedLostHours),
          color: row.fixedLostHours > 0 ? AppTheme.warning : null,
        ),
      ),
      _ColumnSpec(
        'Allocated',
        PayrollSortColumn.allocatedLostHours,
        numeric: true,
        cell: (row) => _num(PayrollFormat.hours(row.allocatedLostHours)),
      ),
      _ColumnSpec(
        'Total Lost',
        PayrollSortColumn.totalLostHours,
        numeric: true,
        cell: (row) => _num(
          PayrollFormat.hours(row.totalLostHours),
          color: row.totalLostHours > 0 ? AppTheme.danger : null,
        ),
      ),
      _ColumnSpec(
        'Net',
        PayrollSortColumn.netHours,
        numeric: true,
        cell: (row) => _num(
          PayrollFormat.hours(row.netHours),
          color: AppTheme.primary,
          bold: true,
        ),
      ),
      _ColumnSpec(
        'Salary',
        PayrollSortColumn.salary,
        numeric: true,
        cell: (row) => CopyableText(
          text: cash(row.salary),
          // Bank forms want digits, not "₦311,456.66".
          copyValue: row.salary.toStringAsFixed(2),
          label: 'Gross Salary',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: AppTheme.textPrimary,
          ),
        ),
      ),
      _ColumnSpec(
        'Deduction Fee',
        PayrollSortColumn.deductionFee,
        numeric: true,
        cell: (row) => Text(
          row.deductionFee > 0 ? '- ${cash(row.deductionFee)}' : '—',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: row.deductionFee > 0
                ? AppTheme.warningDark
                : AppTheme.textMuted,
          ),
        ),
      ),
      _ColumnSpec(
        'Net Payable',
        PayrollSortColumn.netPayable,
        numeric: true,
        cell: (row) => CopyableText(
          text: cash(row.netPayable),
          copyValue: row.netPayable.toStringAsFixed(2),
          label: 'Net Payable',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: AppTheme.success,
          ),
        ),
      ),
      // Bank details sit at the end so the payroll figures stay grouped
      // together and read left-to-right from hours through to salary.
      _ColumnSpec(
        'Account Name',
        PayrollSortColumn.accountName,
        cell: (row) => _bankText(row.accountName, label: 'Account name'),
      ),
      _ColumnSpec(
        'Account Number',
        PayrollSortColumn.accountNumber,
        cell: (row) =>
            _bankText(row.accountNumber, mono: true, label: 'Account number'),
      ),
      _ColumnSpec(
        'Bank',
        PayrollSortColumn.bankName,
        cell: (row) => _bankText(row.bankName, label: 'Bank name'),
      ),
      // Admin-only bookkeeping — nothing in the payroll maths reads this.
      _ColumnSpec(
        'Status',
        PayrollSortColumn.paymentStatus,
        cell: (row) {
          final worker = workers
              .where((w) => w.workerId == row.workerId)
              .firstOrNull;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PaidToggle(
                row: row,
                summary: result.summary,
                isPaid: row.paymentStatus.isPaid,
                payroll: payroll,
                worker: worker,
              ),
              if (row.paymentStatus.isPaid && worker != null) ...[
                const SizedBox(width: 4),
                _PaystubMenuButton(
                  row: row,
                  summary: result.summary,
                  payroll: payroll,
                  worker: worker,
                ),
              ],
            ],
          );
        },
      ),
    ];

    final specs = allSpecs
        .where((s) => s.available && payroll.isColumnVisible(s.column))
        .toList();

    return CustomCard(
      hoverable: false,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          const Text(
                            'Employee Payroll',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                              letterSpacing: -0.3,
                            ),
                          ),
                          _PaidUnpaidBadge(
                            paid: result.rows
                                .where((r) => r.paymentStatus.isPaid)
                                .length,
                            unpaid: result.rows
                                .where((r) => !r.paymentStatus.isPaid)
                                .length,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${filtered.length} of ${result.rows.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Choose columns',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.tune_rounded,
                        size: 19,
                        color: AppTheme.textSecondary,
                      ),
                      onPressed: () => _ColumnPickerDialog.show(
                        context,
                        payroll: payroll,
                        specs: allSpecs.where((s) => s.available).toList(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 230,
                      child: TextField(
                        controller: searchController,
                        onChanged: payroll.setSearch,
                        style: const TextStyle(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Search employee…',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: AppTheme.textMuted,
                          ),
                          suffixIcon: payroll.search.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                  ),
                                  onPressed: () {
                                    searchController.clear();
                                    payroll.setSearch('');
                                  },
                                ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                        ),
                      ),
                    ),
                    if (unpaidRows.isNotEmpty) ...[
                      if (isMobile)
                        IconButton(
                          tooltip: 'Mark All Paid (${unpaidRows.length})',
                          style: IconButton.styleFrom(
                            backgroundColor: AppTheme.success.withValues(
                              alpha: 0.12,
                            ),
                            foregroundColor: AppTheme.success,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(
                                color: AppTheme.success.withValues(alpha: 0.3),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.done_all_rounded, size: 20),
                          onPressed: openBulkMarkPaid,
                        )
                      else
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.success,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.done_all_rounded, size: 18),
                          label: Text('Mark All Paid (${unpaidRows.length})'),
                          onPressed: openBulkMarkPaid,
                        ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppTheme.cardBorder),

          if (result.rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(34),
              child: Center(
                child: Text(
                  'No timesheet hours recorded for this project this period.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
                ),
              ),
            )
          else if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.all(34),
              child: Center(
                child: Text(
                  'No employees match the current filters.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.of(context).size.width - 330,
                ),
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(AppTheme.surfaceAlt),
                  headingTextStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: AppTheme.textPrimary,
                  ),
                  dataRowMinHeight: 52,
                  dataRowMaxHeight: 60,
                  columnSpacing: 18,
                  horizontalMargin: 18,
                  // Derived from the same spec list as the cells below, so
                  // hiding a column can never desync the sort indicator.
                  sortColumnIndex: _visibleSortIndex(specs, payroll.sortColumn),
                  sortAscending: payroll.sortAscending,
                  columns: [
                    for (final spec in specs)
                      _col(spec.label, spec.column, numeric: spec.numeric),
                  ],
                  rows: [
                    for (final row in visible)
                      DataRow(
                        cells: [
                          for (final spec in specs) DataCell(spec.cell(row)),
                        ],
                      ),
                  ],
                ),
              ),
            ),

          if (filtered.isNotEmpty) ...[
            const Divider(height: 1, color: AppTheme.cardBorder),
            _TableFooter(payroll: payroll, filtered: filtered, pages: pages),
          ],
        ],
      ),
    );
  }

  DataColumn _col(
    String label,
    PayrollSortColumn column, {
    bool numeric = false,
  }) {
    return DataColumn(
      label: Text(label),
      numeric: numeric,
      onSort: (_, _) => payroll.sortBy(column),
    );
  }

  /// Position of the active sort column among the *visible* columns, or null
  /// when it is currently hidden (rows stay sorted, the header just has no
  /// arrow to point at).
  static int? _visibleSortIndex(
    List<_ColumnSpec> specs,
    PayrollSortColumn active,
  ) {
    final index = specs.indexWhere((s) => s.column == active);
    return index < 0 ? null : index;
  }

  static Widget _num(String text, {Color? color, bool bold = false}) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: color ?? AppTheme.textPrimary,
      ),
    );
  }

  /// Bank detail cell. Flags missing values rather than showing a blank, so
  /// the admin can see at a glance who still owes their details.
  static Widget _bankText(String value, {bool mono = false, String? label}) {
    if (value.trim().isEmpty) {
      return const Text(
        'Not provided',
        style: TextStyle(
          fontSize: 12.5,
          fontStyle: FontStyle.italic,
          color: AppTheme.textMuted,
        ),
      );
    }
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: AppTheme.textPrimary,
      letterSpacing: mono ? 0.4 : 0,
    );

    if (label == null) return Text(value, style: style);
    return CopyableText(text: value, label: label, style: style);
  }
}

/// Lets the admin tick which payroll columns appear in the table. Choices are
/// only applied on Save, so an accidental tap changes nothing.
class _ColumnPickerDialog extends StatefulWidget {
  final PayrollDistributionProvider payroll;
  final List<_ColumnSpec> specs;

  const _ColumnPickerDialog({required this.payroll, required this.specs});

  static Future<void> show(
    BuildContext context, {
    required PayrollDistributionProvider payroll,
    required List<_ColumnSpec> specs,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => _ColumnPickerDialog(payroll: payroll, specs: specs),
    );
  }

  @override
  State<_ColumnPickerDialog> createState() => _ColumnPickerDialogState();
}

class _ColumnPickerDialogState extends State<_ColumnPickerDialog> {
  late Set<PayrollSortColumn> _selected;

  @override
  void initState() {
    super.initState();
    _selected = {...widget.payroll.visibleColumns};
  }

  @override
  Widget build(BuildContext context) {
    const pinned = PayrollDistributionProvider.pinnedColumn;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 12, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.tune_rounded,
                      color: AppTheme.primary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Table Columns',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppTheme.divider),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final spec in widget.specs)
                      CheckboxListTile(
                        dense: true,
                        value: spec.column == pinned
                            ? true
                            : _selected.contains(spec.column),
                        title: Text(
                          spec.label,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: spec.column == pinned
                            ? const Text(
                                'Always shown',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textMuted,
                                ),
                              )
                            : null,
                        // The employee column identifies the row, so it can't
                        // be switched off.
                        onChanged: spec.column == pinned
                            ? null
                            : (checked) => setState(() {
                                if (checked == true) {
                                  _selected.add(spec.column);
                                } else {
                                  _selected.remove(spec.column);
                                }
                              }),
                      ),
                  ],
                ),
              ),
            ),

            const Divider(height: 1, color: AppTheme.divider),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _selected = {
                        ...PayrollDistributionProvider.defaultVisibleColumns,
                      };
                    }),
                    child: const Text('Reset'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () {
                      widget.payroll.setVisibleColumns(_selected);
                      Navigator.pop(context);
                    },
                    child: const Text('Save'),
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

/// One payroll table column: its header, how it sorts, and how it renders a
/// cell. Keeping the cell builder here means header and body are generated
/// from a single list, so toggling visibility can't misalign them.
class _ColumnSpec {
  final String label;
  final PayrollSortColumn column;
  final bool numeric;

  /// False when the column makes no sense for the current inputs (e.g. Fixed
  /// Lost in Proportional mode). Distinct from the admin hiding it.
  final bool available;

  final Widget Function(PayrollEmployeeResult row) cell;

  const _ColumnSpec(
    this.label,
    this.column, {
    this.numeric = false,
    this.available = true,
    required this.cell,
  });
}

class _EmployeeCell extends StatelessWidget {
  final PayrollEmployeeResult row;
  const _EmployeeCell({required this.row});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          row.workerName,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _TableFooter extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final List<PayrollEmployeeResult> filtered;
  final int pages;

  const _TableFooter({
    required this.payroll,
    required this.filtered,
    required this.pages,
  });

  @override
  Widget build(BuildContext context) {
    final filteredTotal = filtered.fold<double>(0.0, (s, r) => s + r.salary);
    String cash(double v) => PayrollFormat.money(v, payroll.currency);
    final page = payroll.page.clamp(0, pages - 1);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Filtered total: ',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              Text(
                cash(filteredTotal),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.success,
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Rows',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              const SizedBox(width: 7),
              DropdownButton<int>(
                value: payroll.rowsPerPage,
                underline: const SizedBox.shrink(),
                isDense: true,
                borderRadius: BorderRadius.circular(12),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
                items: const [10, 25, 50, 100]
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                    .toList(),
                onChanged: (v) {
                  if (v != null) payroll.setRowsPerPage(v);
                },
              ),
              const SizedBox(width: 14),
              IconButton(
                tooltip: 'Previous page',
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                onPressed: page > 0 ? () => payroll.setPage(page - 1) : null,
              ),
              Text(
                '${page + 1} / $pages',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              IconButton(
                tooltip: 'Next page',
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                onPressed: page < pages - 1
                    ? () => payroll.setPage(page + 1)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Unpaid ⇄ Paid switch for a payroll row.
///
/// Marking a row paid is more than bookkeeping now: it captures how the
/// payment was made and issues the worker's paystub in the same step, so the
/// two can never drift apart (a "paid" row with no paystub, or vice versa).
class _PaidToggle extends StatefulWidget {
  final PayrollEmployeeResult row;
  final PayrollSummary summary;
  final bool isPaid;
  final PayrollDistributionProvider payroll;
  final WorkerModel? worker;

  const _PaidToggle({
    required this.row,
    required this.summary,
    required this.isPaid,
    required this.payroll,
    required this.worker,
  });

  @override
  State<_PaidToggle> createState() => _PaidToggleState();
}

class _PaidToggleState extends State<_PaidToggle> {
  bool _busy = false;

  Future<void> _showError(String message) => showWebAlert(
    context,
    title: 'Could Not Update Payment',
    message: message,
    type: AlertType.error,
  );

  Future<void> _markPaid() async {
    final worker = widget.worker;
    if (worker == null) {
      await _showError(
        '${widget.row.workerName}\'s worker record could not be found.',
      );
      return;
    }

    final captured = await MarkPaidDialog.show(
      context,
      workerName: widget.row.workerName,
      // The same snapshot the paystub itself is built from, so what the
      // admin confirms and what the payslip prints cannot diverge.
      breakdown: PaystubPayrollSnapshot.fromResult(
        row: widget.row,
        summary: widget.summary,
      ),
      currency: widget.payroll.currency,
    );
    if (captured == null || !mounted) return;

    setState(() => _busy = true);
    final error = await widget.payroll.markPaid(
      row: widget.row,
      summary: widget.summary,
      worker: worker,
      paymentMethod: captured.method,
      paymentDate: captured.paymentDate,
      referenceNumber: captured.referenceNumber,
      notes: captured.notes,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) await _showError(error);
  }

  Future<void> _markUnpaid() async {
    final confirmed = await showWebConfirm(
      context,
      title: 'Mark Unpaid?',
      message:
          '${widget.row.workerName} will show as unpaid again. Their '
          'existing paystub is not affected.',
      confirmLabel: 'Mark Unpaid',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final error = await widget.payroll.markUnpaid(widget.row.workerId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) await _showError(error);
  }

  @override
  Widget build(BuildContext context) {
    final isPaid = widget.isPaid;
    final color = isPaid ? AppTheme.success : AppTheme.textMuted;

    return Tooltip(
      message: isPaid
          ? 'Paid, tap to mark ${widget.row.workerName} unpaid'
          : 'Unpaid, tap to confirm payment and issue a paystub',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _busy ? null : (isPaid ? _markUnpaid : _markPaid),
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: color.withValues(alpha: isPaid ? 0.12 : 0.07),
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_busy)
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: color,
                    ),
                  )
                else
                  Icon(
                    isPaid
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 14,
                    color: color,
                  ),
                const SizedBox(width: 5),
                Text(
                  isPaid ? 'Paid' : 'Unpaid',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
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

/// Download or regenerate a paid row's paystub. Shown only once a row is
/// paid — there is nothing to download before then.
class _PaystubMenuButton extends StatefulWidget {
  final PayrollEmployeeResult row;
  final PayrollSummary summary;
  final PayrollDistributionProvider payroll;
  final WorkerModel worker;

  const _PaystubMenuButton({
    required this.row,
    required this.summary,
    required this.payroll,
    required this.worker,
  });

  @override
  State<_PaystubMenuButton> createState() => _PaystubMenuButtonState();
}

class _PaystubMenuButtonState extends State<_PaystubMenuButton> {
  final AbstractDatabaseService _db = FirestoreService();
  bool _busy = false;

  Future<void> _showError(String message) => showWebAlert(
    context,
    title: 'Paystub',
    message: message,
    type: AlertType.error,
  );

  Future<void> _download() async {
    setState(() => _busy = true);
    try {
      final scope = widget.payroll.currentScope;
      final paystub = scope == null
          ? null
          : await _db.getLatestPaystubFor(scope, widget.worker.workerId);
      if (paystub == null) {
        if (mounted) {
          await _showError('No paystub found for this worker this period.');
        }
        return;
      }
      await PaystubPdfService.download(paystub);
    } catch (e) {
      if (mounted) await _showError('Could not download the paystub: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _regenerate() async {
    setState(() => _busy = true);
    try {
      final error = await widget.payroll.regeneratePaystub(
        row: widget.row,
        summary: widget.summary,
        worker: widget.worker,
      );
      if (!mounted) return;
      if (error != null) {
        await _showError(error);
        return;
      }
      await _download();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          ),
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: 'Paystub',
      icon: const Icon(
        Icons.receipt_long_rounded,
        size: 16,
        color: AppTheme.primary,
      ),
      padding: EdgeInsets.zero,
      onSelected: (value) {
        if (value == 'download') _download();
        if (value == 'regenerate') _regenerate();
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'download', child: Text('Download Paystub')),
        PopupMenuItem(value: 'regenerate', child: Text('Regenerate Paystub')),
      ],
    );
  }
}

class _PaidUnpaidBadge extends StatelessWidget {
  final int paid;
  final int unpaid;

  const _PaidUnpaidBadge({required this.paid, required this.unpaid});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: AppTheme.success,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            'paid $paid',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.success,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: AppTheme.warningDark,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            'unpaid $unpaid',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.warningDark,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows whether the figures on screen have reached the server.
///
/// There is no Save button any more — payroll figures save themselves as they
/// are typed — so this is the admin's only confirmation that a part-finished
/// week is safe to walk away from.
class _SaveStatusChip extends StatelessWidget {
  final PayrollSaveState state;

  const _SaveStatusChip({required this.state});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String label, Color tone) = switch (state) {
      PayrollSaveState.idle => (
        Icons.cloud_done_rounded,
        'Saved',
        AppTheme.textSecondary,
      ),
      PayrollSaveState.saving => (
        Icons.cloud_sync_rounded,
        'Saving…',
        AppTheme.textSecondary,
      ),
      PayrollSaveState.saved => (
        Icons.cloud_done_rounded,
        'Saved',
        AppTheme.success,
      ),
      PayrollSaveState.failed => (
        Icons.cloud_off_rounded,
        'Not saved',
        AppTheme.danger,
      ),
    };

    return Tooltip(
      message: switch (state) {
        PayrollSaveState.failed =>
          'These figures could not be saved. Check your connection — they '
              'will not be here if you close the tab.',
        _ => 'Payroll figures for this period save automatically.',
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppTheme.pillRadius),
          border: Border.all(color: tone.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: tone),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tone,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when no project exists at all — payroll has nothing it could be
/// about, so it points at the one place that fixes it.
class _NoProjects extends StatelessWidget {
  const _NoProjects();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: CustomCard(
          hoverable: false,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.folder_off_rounded,
                size: 34,
                color: AppTheme.textMuted,
              ),
              const SizedBox(height: 12),
              const Text(
                'No projects yet',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text(
                'Payroll is run one project at a time. Add a project in '
                'Settings and choose how often it pays.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers the figures saved for this week before payroll was split by
/// project.
///
/// Deliberately an offer rather than an automatic carry-over. One pre-split
/// run covered every project at once, so silently handing its pool to
/// whichever project the admin opened first would invent money that was never
/// budgeted for.
class _LegacyFiguresBanner extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final ProjectModel project;

  const _LegacyFiguresBanner({required this.payroll, required this.project});

  @override
  Widget build(BuildContext context) {
    final legacy = payroll.legacyInput;
    if (legacy == null) return const SizedBox.shrink();

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, size: 18, color: AppTheme.info),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Figures from before projects were separated',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'This week already has a saved exchange rate, salary pool and '
            'deductions from when one payroll covered every project. They '
            'have not been applied to ${project.name} — that run paid for all '
            'projects at once, so only you can say whose pool it was.',
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: payroll.adoptLegacyInput,
                icon: const Icon(Icons.download_rounded, size: 16),
                label: Text('Use them for ${project.name}'),
              ),
              TextButton(
                onPressed: payroll.dismissLegacyInput,
                child: const Text('Start fresh'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Warns about logged work whose project no longer exists.
///
/// Every payroll run filters by project, so these hours are in none of them.
/// They were still worked, so the screen says so rather than letting them
/// disappear between the cracks.
class _OrphanWorkBanner extends StatelessWidget {
  final List<JobSubmissionModel> submissions;

  const _OrphanWorkBanner({required this.submissions});

  @override
  Widget build(BuildContext context) {
    final minutes = submissions.fold<int>(0, (sum, s) => sum + s.totalMinutes);
    final names = submissions.map((s) => s.project).toSet().toList()..sort();

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.report_problem_rounded,
            size: 18,
            color: AppTheme.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Work logged to a missing project',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '${WeekHelper.formatMinutes(minutes)} in this date range '
                  'was logged against ${names.join(', ')}, which no longer '
                  'exists. Those hours are in no payroll run. Re-create the '
                  'project in Settings to pay them.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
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
