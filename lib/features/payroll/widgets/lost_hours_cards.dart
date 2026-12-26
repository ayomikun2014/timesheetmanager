import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_card.dart';
import '../models/payroll_models.dart';
import '../providers/payroll_distribution_provider.dart';
import '../utils/payroll_format.dart';

/// Shared header for the two lost-hour targeting cards.
class _CardHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool expanded;
  final VoidCallback onToggle;

  const _CardHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(8),
        child: Row(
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
            Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              color: AppTheme.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Workers taken out of the proportional lost-hours split.
///
/// Chips show who is already out, with a dropdown to add more, so the current
/// state reads at a glance instead of hunting down a checklist.
class ExcludedWorkersCard extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final List<PayrollEmployeeInput> employees;
  final bool expanded;
  final VoidCallback onToggle;

  const ExcludedWorkersCard({
    super.key,
    required this.payroll,
    required this.employees,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final excludedIds = payroll.input.excludedWorkerIds;
    final excluded = employees
        .where((e) => excludedIds.contains(e.workerId))
        .toList();
    final available = employees
        .where((e) => !excludedIds.contains(e.workerId))
        .toList();

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            icon: Icons.person_off_rounded,
            title: 'Excluded from Lost Hours',
            subtitle: excluded.isEmpty
                ? 'Everyone shares the uncleared hours'
                : '${excluded.length} '
                      '${excluded.length == 1 ? "worker" : "workers"} excluded',
            expanded: expanded,
            onToggle: onToggle,
          ),
          if (expanded) ...[
            const SizedBox(height: 14),
            const Text(
              'An excluded worker takes no share of the uncleared hours — for '
              'someone who joined after the shortfall happened. The hours are '
              'still absorbed in full, by everyone else.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (excluded.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final worker in excluded)
                    InputChip(
                      label: Text(worker.workerName),
                      deleteIcon: const Icon(Icons.close_rounded, size: 16),
                      onDeleted: () => payroll.setExcludedFromLostHours(
                        worker.workerId,
                        false,
                      ),
                      backgroundColor: AppTheme.primary.withValues(alpha: 0.08),
                      side: BorderSide(
                        color: AppTheme.primary.withValues(alpha: 0.3),
                      ),
                      labelStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (available.isEmpty)
              const Text(
                'Every worker with hours is already excluded.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
              )
            else
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Add a worker to exclude',
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    isDense: true,
                    value: null,
                    hint: const Text('Select a worker...'),
                    items: [
                      for (final worker in available)
                        DropdownMenuItem(
                          value: worker.workerId,
                          child: Text(
                            '${worker.workerName}  ·  '
                            '${PayrollFormat.hours(worker.actualHours)}h',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) {
                      if (id != null)
                        payroll.setExcludedFromLostHours(id, true);
                    },
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Per-account control over where a worker's lost hours come from.
///
/// Two ways to handle one account: enter hours to take off it, or mark it as
/// the basis for that worker's proportional share. Entering hours anywhere
/// takes the worker out of the remainder split, so the two never both apply.
class AccountLostHoursCard extends StatelessWidget {
  final PayrollDistributionProvider payroll;
  final List<PayrollEmployeeInput> employees;
  final String? selectedWorkerId;
  final ValueChanged<String?> onSelectWorker;
  final bool expanded;
  final VoidCallback onToggle;

  const AccountLostHoursCard({
    super.key,
    required this.payroll,
    required this.employees,
    required this.selectedWorkerId,
    required this.onSelectWorker,
    required this.expanded,
    required this.onToggle,
  });

  PayrollEmployeeInput? _selectedFrom(List<PayrollEmployeeInput> pool) {
    for (final e in pool) {
      if (e.workerId == selectedWorkerId) return e;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final withAccounts = employees
        .where((e) => e.accountHours.isNotEmpty)
        .toList();
    final worker = _selectedFrom(withAccounts);

    final markedItems =
        <
          ({
            PayrollEmployeeInput worker,
            String accountName,
            double accountHours,
            double eligibleBasis,
          })
        >[];

    for (final emp in employees) {
      final removed = payroll.removedAccountsFor(emp.workerId);
      if (removed.isNotEmpty) {
        final eligible = emp.eligibleHours(removed);
        for (final acc in removed) {
          final h = emp.accountHours[acc] ?? 0.0;
          markedItems.add((
            worker: emp,
            accountName: acc,
            accountHours: h,
            eligibleBasis: eligible,
          ));
        }
      }
    }

    final workerCount = markedItems
        .map((i) => i.worker.workerId)
        .toSet()
        .length;

    final String cardSubtitle;
    if (markedItems.isEmpty) {
      cardSubtitle = worker == null
          ? 'No account hours marked for exclusion'
          : worker.workerName;
    } else {
      cardSubtitle =
          '${markedItems.length} marked account ${markedItems.length == 1 ? "exemption" : "exemptions"} '
          '($workerCount ${workerCount == 1 ? "worker" : "workers"})';
    }

    final excludedElsewhere =
        worker != null &&
        payroll.input.excludedWorkerIds.contains(worker.workerId);
    final fixedElsewhere =
        worker != null &&
        payroll.input.fixedDeductions.any(
          (d) => d.workerId == worker.workerId && d.hours > 0,
        );

    final activeWorkerId =
        withAccounts.any((e) => e.workerId == worker?.workerId)
        ? worker?.workerId
        : null;

    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            icon: Icons.account_tree_rounded,
            title: 'Lost Hours by Account',
            subtitle: cardSubtitle,
            expanded: expanded,
            onToggle: onToggle,
          ),
          if (expanded) ...[
            const SizedBox(height: 14),
            const Text(
              'Pick a worker to view their hours by account. Check "Remove from lost hours" '
              'on any account to exclude its hours from being charged with remaining lost hours.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (markedItems.isNotEmpty) ...[
              const Text(
                'Marked Workers & Accounts',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              for (final item in markedItems)
                _MarkedAccountTile(
                  key: ValueKey(
                    'marked|${item.worker.workerId}|${item.accountName}',
                  ),
                  workerName: item.worker.workerName,
                  accountName: item.accountName,
                  accountHours: item.accountHours,
                  actualHours: item.worker.actualHours,
                  eligibleBasisHours: item.eligibleBasis,
                  onTapWorker: () => onSelectWorker(item.worker.workerId),
                  onUnmark: () => payroll.setAccountRemovedFromLostHours(
                    item.worker.workerId,
                    item.accountName,
                    false,
                  ),
                ),
              const SizedBox(height: 14),
            ],
            if (withAccounts.isEmpty)
              const Text(
                'No account breakdown for this pay period yet.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
              )
            else ...[
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Select worker to manage accounts',
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    isDense: true,
                    value: activeWorkerId,
                    hint: const Text('Select a worker...'),
                    items: [
                      for (final e in withAccounts)
                        DropdownMenuItem(
                          value: e.workerId,
                          child: Text(
                            '${e.workerName}  ·  '
                            '${PayrollFormat.hours(e.actualHours)}h',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: onSelectWorker,
                  ),
                ),
              ),
              if (worker != null) ...[
                if (excludedElsewhere) ...[
                  const SizedBox(height: 12),
                  _NoticeBanner(
                    text:
                        '${worker.workerName} is excluded from lost hours '
                        '(see the card above), so they take no share of lost hours.',
                  ),
                ] else if (fixedElsewhere) ...[
                  const SizedBox(height: 12),
                  _NoticeBanner(
                    text:
                        '${worker.workerName} has fixed lost hours assigned, '
                        'so they take no share of the remaining lost hours.',
                  ),
                ],
                const SizedBox(height: 14),
                for (final entry in worker.accountHours.entries)
                  AccountLostHoursRow(
                    key: ValueKey('${worker.workerId}|${entry.key}'),
                    account: entry.key,
                    hours: entry.value,
                    isRemoved: payroll
                        .removedAccountsFor(worker.workerId)
                        .contains(entry.key),
                    onRemovedChanged: (removed) =>
                        payroll.setAccountRemovedFromLostHours(
                          worker.workerId,
                          entry.key,
                          removed,
                        ),
                  ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class _MarkedAccountTile extends StatelessWidget {
  final String workerName;
  final String accountName;
  final double accountHours;
  final double actualHours;
  final double eligibleBasisHours;
  final VoidCallback onTapWorker;
  final VoidCallback onUnmark;

  const _MarkedAccountTile({
    super.key,
    required this.workerName,
    required this.accountName,
    required this.accountHours,
    required this.actualHours,
    required this.eligibleBasisHours,
    required this.onTapWorker,
    required this.onUnmark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTapWorker,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    workerName,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$accountName (${PayrollFormat.hours(accountHours)}h worked)',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Eligible Basis: ${PayrollFormat.hours(eligibleBasisHours)}h (from ${PayrollFormat.hours(actualHours)}h total)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: AppTheme.textSecondary,
                  tooltip: 'Unmark account',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  onPressed: onUnmark,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AccountLostHoursRow extends StatelessWidget {
  final String account;
  final double hours;
  final bool isRemoved;
  final ValueChanged<bool> onRemovedChanged;

  const AccountLostHoursRow({
    super.key,
    required this.account,
    required this.hours,
    required this.isRemoved,
    required this.onRemovedChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isRemoved
                ? AppTheme.warning.withValues(alpha: 0.5)
                : AppTheme.cardBorder,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${PayrollFormat.hours(hours)}h worked',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onRemovedChanged(!isRemoved),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: isRemoved,
                        onChanged: (v) => onRemovedChanged(v ?? false),
                        activeColor: AppTheme.primary,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Remove from lost hours',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A short, dismiss-free explanation for why a control below it currently
/// has no effect.
class _NoticeBanner extends StatelessWidget {
  final String text;

  const _NoticeBanner({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 15,
            color: AppTheme.warningDark,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppTheme.warningDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
