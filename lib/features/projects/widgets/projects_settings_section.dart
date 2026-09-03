import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../models/pay_period.dart';
import '../models/project_model.dart';
import '../providers/project_provider.dart';
import 'project_editor_dialog.dart';

/// The admin's project list, with each project's pay cycle on show.
///
/// Replaces the plain name chips this used to be. A project now decides when
/// its work gets paid, which is far too consequential to change by typing a
/// name into a box.
class ProjectsSettingsSection extends StatelessWidget {
  const ProjectsSettingsSection({super.key});

  Future<void> _confirmDelete(
    BuildContext context,
    ProjectModel project,
  ) async {
    final confirmed = await showWebConfirm(
      context,
      title: 'Delete ${project.name}?',
      message:
          'Timesheets, payroll runs and payslips already recorded against '
          'this project are kept — but nothing will name it any more. To stop '
          'workers logging to it while keeping it readable, switch it off '
          'instead.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !context.mounted) return;

    final provider = context.read<ProjectProvider>();
    final ok = await provider.remove(project.projectId);
    if (!ok && context.mounted) {
      await showWebAlert(
        context,
        title: 'Could Not Delete',
        message: provider.errorMessage ?? 'The project was not deleted.',
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Each project pays on its own cycle. Weekly projects pay for one '
          'week at a time; a bi-weekly project pays two weeks together, '
          'starting from the date you set.',
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 16),

        CustomButton(
          label: 'Add Project',
          icon: Icons.add_rounded,
          onPressed: () => ProjectEditorDialog.show(context),
        ),
        const SizedBox(height: 18),

        if (provider.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        else if (!provider.hasProjects)
          const _EmptyProjects()
        else
          for (final project in provider.projects) ...[
            _ProjectRow(
              project: project,
              onEdit: () =>
                  ProjectEditorDialog.show(context, project: project),
              onDelete: () => _confirmDelete(context, project),
            ),
            const SizedBox(height: 10),
          ],

        if (provider.errorMessage != null) ...[
          const SizedBox(height: 6),
          Text(
            provider.errorMessage!,
            style: const TextStyle(fontSize: 12, color: AppTheme.danger),
          ),
        ],
      ],
    );
  }
}

class _EmptyProjects extends StatelessWidget {
  const _EmptyProjects();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: const Column(
        children: [
          Icon(Icons.folder_off_rounded, size: 26, color: AppTheme.textMuted),
          SizedBox(height: 8),
          Text(
            'No projects yet',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 4),
          Text(
            'Workers need at least one project to log work against.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ProjectRow extends StatelessWidget {
  final ProjectModel project;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _ProjectRow({
    required this.project,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Color(project.colorValue);
    final period = PayPeriod.current(project);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: project.active ? AppTheme.surface : AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 38,
            decoration: BoxDecoration(
              // Muted when retired, so an inactive project reads as switched
              // off at a glance rather than needing the badge to be found.
              color: project.active ? accent : AppTheme.textMuted,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        project.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: project.active
                              ? AppTheme.textPrimary
                              : AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _Pill(
                      label: project.payCycle.label,
                      color: project.active ? accent : AppTheme.textMuted,
                    ),
                    if (!project.active) ...[
                      const SizedBox(width: 6),
                      const _Pill(
                        label: 'Off',
                        color: AppTheme.textMuted,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Current period · ${period.shortLabel}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_rounded, size: 18),
            color: AppTheme.textSecondary,
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            color: AppTheme.danger,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
