import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../models/job_submission_model.dart';
import '../providers/job_submission_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../projects/models/pay_period.dart';
import '../../projects/models/project_model.dart';
import '../../projects/providers/project_provider.dart';

class SubmitWorkDialog extends StatefulWidget {
  final JobSubmissionModel? initialSubmission;

  const SubmitWorkDialog({super.key, this.initialSubmission});

  @override
  State<SubmitWorkDialog> createState() => _SubmitWorkDialogState();
}

class _SubmitWorkDialogState extends State<SubmitWorkDialog> {
  late DateTime _selectedDate;
  String? _selectedAccount;
  String? _selectedProject;

  /// One row per batch of jobs that share a duration. Minutes stay null until
  /// picked — they drive every hour total downstream, so there is deliberately
  /// no default to fall back on.
  final List<_JobLine> _lines = [];

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSubmission;
    if (initial != null) {
      _selectedDate = initial.date;
      _selectedAccount = initial.account;
      _selectedProject = initial.project;
      for (final entry in initial.entries) {
        _lines.add(
          _JobLine(jobs: entry.jobs, minutesPerJob: entry.minutesPerJob),
        );
      }
    } else {
      _selectedDate = DateTime.now();
    }
    if (_lines.isEmpty) _lines.add(_JobLine());
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  void _addLine() => setState(() => _lines.add(_JobLine()));

  void _removeLine(int index) {
    setState(() {
      _lines.removeAt(index).dispose();
      if (_lines.isEmpty) _lines.add(_JobLine());
    });
  }

  void _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  void _handleSubmit() async {
    final auth = context.read<AuthProvider>();
    if (auth.currentWorker == null) return;

    // Every field below feeds the hour totals, so each is checked explicitly
    // rather than silently defaulted.
    final String? problem;
    if (_selectedAccount == null) {
      problem = 'Select the account you worked for.';
    } else if (_selectedProject == null) {
      problem = 'Select the project you worked on.';
    } else if (_lines.every((l) => !l.isComplete)) {
      problem =
          'Add at least one line with the number of jobs and how long each took.';
    } else if (_lines.any((l) => l.isPartial)) {
      problem =
          'Every line needs both a job count and a duration. Complete or remove '
          'the unfinished one.';
    } else {
      problem = null;
    }

    if (problem != null) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: problem,
        type: AlertType.warning,
      );
      return;
    }

    final provider = context.read<JobSubmissionProvider>();
    final existingId = widget.initialSubmission?.submissionId;

    final success = await provider.submitWork(
      workerId: auth.currentWorker!.workerId,
      workerCode: auth.currentWorker!.workerCode,
      username: auth.currentWorker!.username,
      date: _selectedDate,
      account: _selectedAccount!,
      project: _selectedProject!,
      projectId: context
          .read<ProjectProvider>()
          .byName(_selectedProject)
          ?.projectId,
      entries: _lines
          .where((l) => l.isComplete)
          .map((l) => JobEntry(jobs: l.jobs, minutesPerJob: l.minutesPerJob!))
          .toList(),
      existingSubmissionId: existingId,
    );

    if (success && mounted) {
      Navigator.pop(context, true);
      await showWebAlert(
        context,
        title: 'Work Logged!',
        message: existingId != null
            ? 'Work submission updated successfully.'
            : 'Work submission logged successfully.',
        type: AlertType.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<JobSubmissionProvider>();
    final isEdit = widget.initialSubmission != null;

    final accounts = provider.accountOptions.isNotEmpty
        ? provider.accountOptions
        : AppConstants.defaultAccounts;
    // Real project records are the source of truth for what can be logged
    // against, and for the pay cycle shown below the dropdown. The old string
    // list is still the fallback, so the dialog keeps working in the moment
    // between an upgrade and the projects being seeded.
    final projectProvider = context.watch<ProjectProvider>();
    final activeProjects = projectProvider.activeProjects;
    final projects = activeProjects.isNotEmpty
        ? activeProjects.map((p) => p.name).toList()
        : (provider.projectOptions.isNotEmpty
              ? provider.projectOptions
              : AppConstants.defaultProjects);

    // Clear a selection the admin has since removed from Settings, rather
    // than handing the dropdown a value that isn't in its items.
    if (_selectedAccount != null && !accounts.contains(_selectedAccount)) {
      _selectedAccount = null;
    }
    if (_selectedProject != null && !projects.contains(_selectedProject)) {
      _selectedProject = null;
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Modal Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.work_rounded,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEdit ? 'Edit Work Submission' : 'Submit Work',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const Text(
                            'Log the jobs you completed for this time sheet',
                            style: TextStyle(
                              fontSize: 13,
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
                const SizedBox(height: 20),

                if (provider.errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.danger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      provider.errorMessage!,
                      style: const TextStyle(
                        color: AppTheme.danger,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Date Picker Field
                const Text(
                  'Work Date',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(AppTheme.inputRadius),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppTheme.cardBorder),
                      borderRadius: BorderRadius.circular(AppTheme.inputRadius),
                      color: Colors.white,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          DateFormat(
                            'EEEE, dd MMMM yyyy',
                          ).format(_selectedDate),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const Icon(
                          Icons.calendar_month_rounded,
                          size: 20,
                          color: AppTheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Account Dropdown
                const Text(
                  'Account',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _selectedAccount,
                  isExpanded: true,
                  hint: const Text(
                    'Select account you work on',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 14),
                  ),
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  items: accounts
                      .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedAccount = val);
                    }
                  },
                ),
                const SizedBox(height: 16),

                // Project Dropdown
                const Text(
                  'Project',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _selectedProject,
                  isExpanded: true,
                  hint: const Text(
                    'Select project you work on',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 14),
                  ),
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  items: projects
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedProject = val);
                    }
                  },
                ),

                // Which pay period this entry lands in. Shown because the
                // answer is not obvious once projects pay on different
                // cadences: the same Tuesday belongs to a one-week period on
                // one project and a fortnight on another.
                if (_selectedProject != null)
                  _PayPeriodHint(
                    project: projectProvider.byName(_selectedProject),
                    date: _selectedDate,
                  ),
                const SizedBox(height: 16),

                // Job batches — one row per set of jobs sharing a duration,
                // so a worker who did 20 jobs at 5 min and 10 at 20 min logs
                // both in a single submission instead of two.
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Jobs & Time',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      '${_lines.length} line${_lines.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                for (int i = 0; i < _lines.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _JobLineRow(
                    line: _lines[i],
                    canRemove: _lines.length > 1,
                    onChanged: () => setState(() {}),
                    onRemove: () => _removeLine(i),
                  ),
                ],

                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _addLine,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add another'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                const SizedBox(height: 24),

                // Submit Button
                CustomButton(
                  label: isEdit ? 'Update Submission' : 'Submit Work',
                  onPressed: _handleSubmit,
                  isLoading: provider.isLoading,
                  icon: isEdit
                      ? Icons.save_rounded
                      : Icons.check_circle_rounded,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Editing state for one "N jobs × M minutes" line in the form.
/// Tells the worker which pay period the entry they are about to save falls
/// into, and how often that project pays.
///
/// Renders nothing when the project cannot be resolved — an unrecognised name
/// means the record has not been created yet, and inventing a period for it
/// would be a guess about when the worker gets paid.
class _PayPeriodHint extends StatelessWidget {
  final ProjectModel? project;
  final DateTime date;

  const _PayPeriodHint({required this.project, required this.date});

  @override
  Widget build(BuildContext context) {
    final project = this.project;
    if (project == null) return const SizedBox.shrink();

    final period = PayPeriod.forDate(project, date);
    final accent = Color(project.colorValue);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            Icon(Icons.event_repeat_rounded, size: 16, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppTheme.textSecondary,
                  ),
                  children: [
                    TextSpan(
                      text: '${project.payCycle.label} · ',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                    const TextSpan(text: 'paid with '),
                    TextSpan(
                      text: period.shortLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JobLine {
  final TextEditingController jobsController;
  int jobs;
  int? minutesPerJob;

  _JobLine({int jobs = 0, this.minutesPerJob})
    : jobs = jobs,
      jobsController = TextEditingController(text: jobs > 0 ? '$jobs' : '');

  /// Both halves filled in — only these are submitted.
  bool get isComplete => jobs > 0 && (minutesPerJob ?? 0) > 0;

  /// Half-filled, which is almost always a mistake worth flagging.
  bool get isPartial => !isComplete && (jobs > 0 || (minutesPerJob ?? 0) > 0);

  int get totalMinutes => isComplete ? jobs * minutesPerJob! : 0;

  void dispose() => jobsController.dispose();
}

/// A single job-count + duration row, with the running subtotal and a delete
/// control on the same line.
class _JobLineRow extends StatelessWidget {
  final _JobLine line;
  final bool canRemove;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  const _JobLineRow({
    required this.line,
    required this.canRemove,
    required this.onChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final flagged = line.isPartial;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: flagged
              ? AppTheme.danger.withValues(alpha: 0.45)
              : AppTheme.cardBorder,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Jobs
              Expanded(
                flex: 3,
                child: TextField(
                  controller: line.jobsController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Jobs',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  onChanged: (v) {
                    line.jobs = int.tryParse(v.trim()) ?? 0;
                    onChanged();
                  },
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '×',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textMuted,
                  ),
                ),
              ),
              // Minutes per job
              Expanded(
                flex: 4,
                child: DropdownButtonFormField<int>(
                  initialValue: line.minutesPerJob,
                  isExpanded: true,
                  hint: const Text(
                    'Minutes',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  items: [
                    for (var m = 1; m <= 60; m++)
                      DropdownMenuItem(
                        value: m,
                        child: Text(m == 1 ? '1 min' : '$m mins'),
                      ),
                  ],
                  onChanged: (val) {
                    line.minutesPerJob = val;
                    onChanged();
                  },
                ),
              ),
              IconButton(
                tooltip: canRemove ? 'Remove line' : 'Clear line',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: canRemove ? AppTheme.danger : AppTheme.textMuted,
                ),
                onPressed: onRemove,
              ),
            ],
          ),
          if (line.isComplete) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '= ${line.totalMinutes} mins',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
