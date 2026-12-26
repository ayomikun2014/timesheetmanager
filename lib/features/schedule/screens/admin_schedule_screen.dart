import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/utils/name_utils.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../auth/models/worker_model.dart';
import '../models/shift_model.dart';
import '../providers/schedule_provider.dart';
import '../widgets/manage_worker_schedule_dialog.dart';

/// Who covers which account, and when — the standing roster, not a calendar.
///
/// Worker-first rather than account-first: the admin's question at this
/// screen is "is everyone covered", and a person with nothing assigned is the
/// thing worth spotting. There is no week or date picker here on purpose —
/// every entry recurs daily until the admin changes it.
class AdminScheduleScreen extends StatelessWidget {
  const AdminScheduleScreen({super.key});

  Future<void> _openManage(BuildContext context, WorkerModel worker) async {
    final provider = context.read<ScheduleProvider>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => ChangeNotifierProvider<ScheduleProvider>.value(
        value: provider,
        child: ManageWorkerScheduleDialog(worker: worker),
      ),
    );

    if (saved == true && context.mounted) {
      await showWebAlert(
        context,
        title: 'Schedule Updated',
        message: '${NameUtils.display(worker.username)} has been notified.',
        type: AlertType.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();

    if (provider.isLoading) {
      return const AppPageSkeleton(hero: false, statTiles: 3, tableRows: 5);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Header(),
          const SizedBox(height: 14),

          _SummaryRow(provider: provider),
          const SizedBox(height: 14),

          if (provider.error != null)
            const _Banner(
              icon: Icons.cloud_off_rounded,
              color: AppTheme.danger,
              title: "Can't load the schedule",
              message: 'Check your connection, then reload the page.',
            )
          else if (provider.workers.isEmpty)
            const _Banner(
              icon: Icons.people_outline_rounded,
              color: AppTheme.textMuted,
              title: 'No active workers',
              message:
                  'Workers appear here once they have signed in and their '
                  'account is active.',
            )
          else
            for (final worker in provider.workers) ...[
              _WorkerScheduleCard(
                worker: worker,
                shifts: provider.shiftsFor(worker.workerId),
                onManage: () => _openManage(context, worker),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return const CustomCard(
      hoverable: false,
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Working Schedule',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
            ),
          ),
          SizedBox(height: 3),
          Text(
            'A standing roster, every entry repeats daily until you change '
            'or remove it. Tap a worker to add accounts and hours.',
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final ScheduleProvider provider;

  const _SummaryRow({required this.provider});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SummaryTile(
            icon: Icons.event_note_rounded,
            label: 'Standing shifts',
            value: '${provider.totalShifts}',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryTile(
            icon: Icons.groups_rounded,
            label: 'Rostered',
            value: '${provider.rosteredWorkerCount}/${provider.workers.length}',
          ),
        ),
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SummaryTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppTheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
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

class _WorkerScheduleCard extends StatelessWidget {
  final WorkerModel worker;
  final List<ShiftModel> shifts;
  final VoidCallback onManage;

  const _WorkerScheduleCard({
    required this.worker,
    required this.shifts,
    required this.onManage,
  });

  Future<void> _confirmCancel(BuildContext context, ShiftModel shift) async {
    final zone = context.read<ScheduleProvider>().scheduleTimeZone;
    final confirmed = await showWebConfirm(
      context,
      title: 'Remove Shift?',
      message:
          '${NameUtils.display(shift.workerName)} will be taken off '
          '${shift.account} (${shift.timeLabelIn(zone)}) and notified.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (confirmed != true || !context.mounted) return;

    final error = await context.read<ScheduleProvider>().cancel(shift);
    if (error != null && context.mounted) {
      await showWebAlert(
        context,
        title: 'Could Not Remove',
        message: error,
        type: AlertType.error,
      );
    }
  }

  Future<void> _openEditShift(BuildContext context, ShiftModel shift) async {
    final provider = context.read<ScheduleProvider>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => ChangeNotifierProvider<ScheduleProvider>.value(
        value: provider,
        child: ManageWorkerScheduleDialog(worker: worker, editShift: shift),
      ),
    );

    if (saved == true && context.mounted) {
      await showWebAlert(
        context,
        title: 'Shift Updated',
        message:
            'Shift for ${NameUtils.display(worker.username)} has been updated.',
        type: AlertType.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalMinutes = shifts.fold(0, (s, e) => s + e.durationMinutes);

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onManage,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  UserAvatar(
                    name: NameUtils.display(worker.username),
                    imageUrl: worker.photoUrl.isNotEmpty
                        ? worker.photoUrl
                        : null,
                    size: 32,
                    fontSize: 13,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      NameUtils.display(worker.username),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    shifts.isEmpty
                        ? 'Not scheduled'
                        : '${shifts.length} shift${shifts.length == 1 ? '' : 's'} • '
                              '${(totalMinutes / 60).toStringAsFixed(totalMinutes % 60 == 0 ? 0 : 1)}h/day',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: shifts.isEmpty
                          ? AppTheme.textMuted
                          : AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: AppTheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (shifts.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (int i = 0; i < shifts.length; i++) ...[
              if (i > 0) const Divider(height: 14, color: AppTheme.divider),
              _ShiftRow(
                shift: shifts[i],
                onEdit: () => _openEditShift(context, shifts[i]),
                onRemove: () => _confirmCancel(context, shifts[i]),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ShiftRow extends StatelessWidget {
  final ShiftModel shift;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  const _ShiftRow({
    required this.shift,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final zone = context.watch<ScheduleProvider>().scheduleTimeZone;
    final live = shift.isInProgressIn(zone);

    return Row(
      children: [
        Container(
          width: 4,
          height: 34,
          decoration: BoxDecoration(
            color: live ? AppTheme.success : AppTheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      shift.account,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  if (live) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(
                          AppTheme.pillRadius,
                        ),
                      ),
                      child: const Text(
                        'On now',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.successDark,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${shift.timeLabelIn(zone)} • ${shift.durationLabel} • daily',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSecondary,
                ),
              ),
              if (shift.note.isNotEmpty)
                Text(
                  shift.note,
                  style: const TextStyle(
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    color: AppTheme.textMuted,
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Edit shift',
          onPressed: onEdit,
          visualDensity: VisualDensity.compact,
          icon: const Icon(
            Icons.edit_rounded,
            size: 17,
            color: AppTheme.primary,
          ),
        ),
        IconButton(
          tooltip: 'Remove shift',
          onPressed: onRemove,
          visualDensity: VisualDensity.compact,
          icon: const Icon(
            Icons.close_rounded,
            size: 17,
            color: AppTheme.textMuted,
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String message;

  const _Banner({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(icon, size: 30, color: color),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
