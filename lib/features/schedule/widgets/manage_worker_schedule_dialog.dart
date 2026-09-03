import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/utils/zoned_time.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../auth/models/worker_model.dart';
import '../models/shift_model.dart';
import '../providers/schedule_provider.dart';

/// Adds one or more standing (account, time window) rows to a single worker's
/// schedule.
///
/// Scoped to one worker rather than one account, because the admin's own
/// notes read per person — "Lumi covers three different accounts across the
/// day" — not per account. "Add more" appends a blank row so the whole day
/// can be built up and saved in one go; each existing shift is still removed
/// individually from the worker's card, not from here.
class ManageWorkerScheduleDialog extends StatefulWidget {
  final WorkerModel worker;
  final ShiftModel? editShift;

  const ManageWorkerScheduleDialog({
    super.key,
    required this.worker,
    this.editShift,
  });

  @override
  State<ManageWorkerScheduleDialog> createState() =>
      _ManageWorkerScheduleDialogState();
}

class _ManageWorkerScheduleDialogState
    extends State<ManageWorkerScheduleDialog> {
  late final List<_RowState> _rows;
  late final String _timeZone;

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A one-time read, not a watch — safe in initState, and the schedule's
    // reference zone changing mid-edit is not a case worth reacting to.
    _timeZone = context.read<ScheduleProvider>().scheduleTimeZone;

    if (widget.editShift != null) {
      final shift = widget.editShift!;
      final row = _RowState()
        ..account = shift.account
        ..start = ZonedTime.referenceMinuteToDeviceTime(
          shift.startMinute,
          _timeZone,
        )
        ..end = ZonedTime.referenceMinuteToDeviceTime(
          shift.endMinute,
          _timeZone,
        );
      row.noteController.text = shift.note;
      _rows = [row];
    } else {
      _rows = [_RowState()];
    }
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.noteController.dispose();
    }
    super.dispose();
  }

  void _addRow() => setState(() => _rows.add(_RowState()));

  void _removeRow(int index) {
    setState(() {
      _rows.removeAt(index).noteController.dispose();
      if (_rows.isEmpty) _rows.add(_RowState());
    });
  }

  ShiftModel? _shiftFor(_RowState row) {
    final account = row.account;
    if (account == null) return null;
    final created = ShiftModel.create(
      workerId: widget.worker.workerId,
      workerName: widget.worker.username,
      account: account,
      startMinute: ZonedTime.deviceTimeToReferenceMinute(row.start, _timeZone),
      endMinute: ZonedTime.deviceTimeToReferenceMinute(row.end, _timeZone),
      note: row.noteController.text.trim(),
    );
    if (widget.editShift != null && row == _rows.first) {
      return created.copyWith(shiftId: widget.editShift!.shiftId);
    }
    return created;
  }

  Future<void> _pickTime(_RowState row, {required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? row.start : row.end,
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        row.start = picked;
      } else {
        row.end = picked;
      }
    });
  }

  Future<void> _save() async {
    final provider = context.read<ScheduleProvider>();

    final filled = _rows.where((r) => r.account != null).toList();
    if (filled.isEmpty) {
      setState(() => _error = 'Pick an account for at least one row.');
      return;
    }

    final shifts = filled.map(_shiftFor).whereType<ShiftModel>().toList();

    setState(() {
      _saving = true;
      _error = null;
    });

    final error = await provider.assign(shifts);

    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();
    final existing = provider.shiftsFor(widget.worker.workerId);
    final zone = provider.scheduleTimeZone;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.event_available_rounded,
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.editShift != null
                              ? 'Edit Shift (${widget.editShift!.account})'
                              : NameUtils.display(widget.worker.username),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          widget.editShift != null
                              ? 'Update schedule time and details for ${NameUtils.display(widget.worker.username)}'
                              : 'Accounts and hours this worker covers, every day',
                          style: const TextStyle(
                            fontSize: 12.5,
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
              const SizedBox(height: 12),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.info.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.public_rounded,
                      size: 15,
                      color: AppTheme.info,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Enter times in your own local time — '
                        '${NameUtils.display(widget.worker.username)} will '
                        'see them converted to their zone ($zone).',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.info,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (existing.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final shift in existing)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(
                            AppTheme.pillRadius,
                          ),
                          border: Border.all(color: AppTheme.cardBorder),
                        ),
                        child: Text(
                          '${shift.account} · ${shift.timeLabelIn(zone)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Already on the schedule. Remove a shift from the board '
                  'behind this dialog — this only adds new ones.',
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, color: AppTheme.divider),
                const SizedBox(height: 14),
              ],

              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (int i = 0; i < _rows.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _AssignmentRowEditor(
                          row: _rows[i],
                          accounts: provider.accounts,
                          timeZone: zone,
                          canRemove: _rows.length > 1,
                          onRemove: () => _removeRow(i),
                          onPickStart: () => _pickTime(_rows[i], isStart: true),
                          onPickEnd: () => _pickTime(_rows[i], isStart: false),
                          conflicts: () {
                            final candidate = _shiftFor(_rows[i]);
                            if (candidate == null) return const <ShiftModel>[];
                            final fromServer = provider.conflictsFor(candidate);
                            final fromBatch = <ShiftModel>[
                              for (int j = 0; j < _rows.length; j++)
                                if (j != i)
                                  if (_shiftFor(_rows[j]) case final other?)
                                    if (other.overlaps(candidate)) other,
                            ];
                            return [...fromServer, ...fromBatch];
                          }(),
                          onChanged: () => setState(() {}),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              TextButton.icon(
                onPressed: _addRow,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add more'),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.primary,
                  alignment: Alignment.centerLeft,
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.danger,
                  ),
                ),
              ],

              const SizedBox(height: 14),
              CustomButton(
                label: 'Save Changes',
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

/// Mutable working state for one row, before it becomes a [ShiftModel].
class _RowState {
  String? account;
  TimeOfDay start = const TimeOfDay(hour: 20, minute: 0);
  TimeOfDay end = const TimeOfDay(hour: 2, minute: 0);
  final TextEditingController noteController = TextEditingController();
}

class _AssignmentRowEditor extends StatelessWidget {
  final _RowState row;
  final List<String> accounts;
  final String timeZone;
  final bool canRemove;
  final VoidCallback onRemove;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;
  final VoidCallback onChanged;
  final List<ShiftModel> conflicts;

  const _AssignmentRowEditor({
    required this.row,
    required this.accounts,
    required this.timeZone,
    required this.canRemove,
    required this.onRemove,
    required this.onPickStart,
    required this.onPickEnd,
    required this.onChanged,
    required this.conflicts,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: row.account,
                  isExpanded: true,
                  decoration: _fieldDecoration('Account'),
                  items: [
                    for (final account in accounts)
                      DropdownMenuItem(value: account, child: Text(account)),
                  ],
                  onChanged: (v) {
                    row.account = v;
                    onChanged();
                  },
                ),
              ),
              if (canRemove) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Remove row',
                  onPressed: onRemove,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppTheme.textMuted,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _TimeField(
                  label: 'Start',
                  value: row.start,
                  onTap: onPickStart,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TimeField(
                  label: 'End',
                  value: row.end,
                  onTap: onPickEnd,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: row.noteController,
            decoration: _fieldDecoration('Note (optional)'),
            style: const TextStyle(fontSize: 13),
          ),
          if (conflicts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppTheme.warning.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: AppTheme.warning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Overlaps ${conflicts.map((c) => '${c.account} ${c.timeLabelIn(timeZone)}').join(', ')}. '
                      'You can still save.',
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: AppTheme.textSecondary,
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
  }
}

class _TimeField extends StatelessWidget {
  final String label;
  final TimeOfDay value;
  final VoidCallback onTap;

  const _TimeField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: _fieldDecoration(label),
        child: Text(
          value.format(context),
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(String label) => InputDecoration(
  labelText: label,
  labelStyle: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
  isDense: true,
  filled: true,
  fillColor: Colors.white,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppTheme.cardBorder),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppTheme.cardBorder),
  ),
);
