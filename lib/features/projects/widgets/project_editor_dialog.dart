import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/utils/week_helper.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../models/pay_period.dart';
import '../models/project_model.dart';
import '../providers/project_provider.dart';

/// Creates a project or edits an existing one, including the thing that
/// actually matters — how often it pays.
///
/// The period preview is not decoration: a fortnightly cadence is defined by
/// an anchor date, and an anchor is impossible to sanity-check in the
/// abstract. Seeing "27 Jul – 9 Aug, 10 – 23 Aug" is what tells the admin
/// they picked the right Monday.
class ProjectEditorDialog extends StatefulWidget {
  /// The project being edited, or null to create a new one.
  final ProjectModel? project;

  const ProjectEditorDialog({super.key, this.project});

  /// Returns true when a project was saved.
  static Future<bool> show(BuildContext context, {ProjectModel? project}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => ProjectEditorDialog(project: project),
    );
    return saved ?? false;
  }

  @override
  State<ProjectEditorDialog> createState() => _ProjectEditorDialogState();
}

class _ProjectEditorDialogState extends State<ProjectEditorDialog> {
  late final TextEditingController _nameController;
  late PayCycle _cycle;
  late DateTime _anchorMonday;
  late bool _active;
  late int _colorValue;
  bool _saving = false;

  bool get _isEdit => widget.project != null;

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    _nameController = TextEditingController(text: project?.name ?? '');
    _cycle = project?.payCycle ?? PayCycle.weekly;
    _anchorMonday = WeekHelper.getMonday(
      project?.anchorMonday ?? DateTime.now(),
    );
    _active = project?.active ?? true;
    _colorValue = project?.colorValue ?? ProjectModel.defaultColorValue;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// A throwaway project built from the form as it stands, used to draw the
  /// period preview before anything is saved.
  ProjectModel get _draft => ProjectModel(
    projectId: widget.project?.projectId ?? 'preview',
    name: _nameController.text.trim().isEmpty
        ? 'New project'
        : _nameController.text.trim(),
    payCycle: _cycle,
    anchorMonday: _anchorMonday,
    active: _active,
    colorValue: _colorValue,
    createdAt: widget.project?.createdAt ?? DateTime.now(),
  );

  Future<void> _pickAnchor() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _anchorMonday,
      firstDate: DateTime(DateTime.now().year - 2),
      lastDate: DateTime(DateTime.now().year + 2),
      helpText: 'First day of period 1',
      // Only Mondays are offerable: every pay period in the app opens on a
      // Monday, so allowing any other day would just be silently rounded.
      selectableDayPredicate: (day) => day.weekday == DateTime.monday,
    );
    if (picked != null) {
      setState(() => _anchorMonday = WeekHelper.getMonday(picked));
    }
  }

  Future<void> _save() async {
    final provider = context.read<ProjectProvider>();
    final name = _nameController.text.trim();

    if (name.isEmpty) {
      await showWebAlert(
        context,
        title: 'Name Required',
        message: 'Give the project a name workers will recognise.',
        type: AlertType.warning,
      );
      return;
    }

    if (provider.nameExists(name, exceptId: widget.project?.projectId)) {
      await showWebAlert(
        context,
        title: 'Already Exists',
        message: 'A project called "$name" is already set up.',
        type: AlertType.warning,
      );
      return;
    }

    // Changing the cadence or the anchor moves where every period boundary
    // falls, so a run already in progress on the old grid would no longer
    // line up with the weeks it was built from.
    final existing = widget.project;
    final gridMoved =
        existing != null &&
        (existing.payCycle != _cycle ||
            (_cycle.weeks > 1 &&
                WeekHelper.getMonday(existing.anchorMonday) != _anchorMonday));

    if (gridMoved) {
      final proceed = await showWebConfirm(
        context,
        title: 'Change the pay cycle?',
        message:
            'Pay periods on ${existing.name} will be re-cut from '
            '${DateFormat('d MMM y').format(_anchorMonday)}. '
            'Timesheets are untouched, but any payroll figures already '
            'entered for an unpaid period will belong to a different date '
            'range afterwards. Check that period before paying it.',
        confirmLabel: 'Change cycle',
      );
      if (proceed != true) return;
    }

    if (!mounted) return;
    setState(() => _saving = true);

    final project = existing == null
        ? ProjectModel.create(
            name: name,
            payCycle: _cycle,
            anchorMonday: _anchorMonday,
            active: _active,
            colorValue: _colorValue,
          )
        : existing.copyWith(
            name: name,
            payCycle: _cycle,
            anchorMonday: _anchorMonday,
            active: _active,
            colorValue: _colorValue,
          );

    final ok = await provider.save(project);

    if (!mounted) return;
    setState(() => _saving = false);

    if (ok) {
      Navigator.pop(context, true);
    } else {
      await showWebAlert(
        context,
        title: 'Could Not Save',
        message: provider.errorMessage ?? 'The project was not saved.',
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(_colorValue);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.folder_rounded, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _isEdit ? 'Edit Project' : 'New Project',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              CustomTextField(
                label: 'Project Name',
                hint: 'e.g. Diamond',
                controller: _nameController,
                prefixIcon: const Icon(
                  Icons.badge_rounded,
                  color: AppTheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(height: 18),

              const _FieldLabel('Pay Cycle'),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final cycle in PayCycle.values) ...[
                    Expanded(
                      child: _CycleOption(
                        cycle: cycle,
                        selected: _cycle == cycle,
                        accent: accent,
                        onTap: () => setState(() => _cycle = cycle),
                      ),
                    ),
                    if (cycle != PayCycle.values.last)
                      const SizedBox(width: 10),
                  ],
                ],
              ),
              const SizedBox(height: 18),

              // Only a multi-week cycle has anything to anchor: a weekly
              // period is always just the week the work falls in.
              if (_draft.isMultiWeek) ...[
                const _FieldLabel('First Period Starts'),
                const SizedBox(height: 8),
                InkWell(
                  onTap: _pickAnchor,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.cardBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.event_rounded,
                          size: 18,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            DateFormat(
                              'EEEE d MMMM y',
                            ).format(_anchorMonday),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.edit_calendar_rounded,
                          size: 18,
                          color: AppTheme.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              _PeriodPreview(project: _draft, accent: accent),
              const SizedBox(height: 18),

              const _FieldLabel('Badge Colour'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: ProjectModel.palette.map((value) {
                  final selected = value == _colorValue;
                  return InkWell(
                    onTap: () => setState(() => _colorValue = value),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(value),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? AppTheme.textPrimary
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  );
                }).toList(),
              ),

              if (_isEdit) ...[
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  activeThumbColor: AppTheme.success,
                  onChanged: (value) => setState(() => _active = value),
                  title: const Text(
                    'Available to workers',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Turn off to retire the project. Its history and payroll '
                    'runs are kept.',
                    style: TextStyle(fontSize: 12, height: 1.35),
                  ),
                ),
              ],
              const SizedBox(height: 18),

              CustomButton(
                label: _isEdit ? 'Save Changes' : 'Create Project',
                icon: Icons.check_rounded,
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: AppTheme.textSecondary,
    ),
  );
}

class _CycleOption extends StatelessWidget {
  final PayCycle cycle;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _CycleOption({
    required this.cycle,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.10) : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : AppTheme.cardBorder,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 16,
                  color: selected ? accent : AppTheme.textMuted,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    cycle.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: selected ? accent : AppTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              cycle.weeks == 1 ? 'Pays every week' : 'Pays every 2 weeks',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The next few pay periods this configuration produces.
class _PeriodPreview extends StatelessWidget {
  final ProjectModel project;
  final Color accent;

  const _PeriodPreview({required this.project, required this.accent});

  @override
  Widget build(BuildContext context) {
    final periods = <PayPeriod>[];
    var period = PayPeriod.current(project);
    for (var i = 0; i < 3; i++) {
      periods.add(period);
      period = period.next;
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.date_range_rounded, size: 16, color: accent),
              const SizedBox(width: 8),
              Text(
                'Pay periods',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < periods.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    periods[i].shortLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                      color: i == 0
                          ? AppTheme.textPrimary
                          : AppTheme.textSecondary,
                    ),
                  ),
                ),
                if (i == 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'CURRENT',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
