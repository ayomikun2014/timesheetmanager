import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../models/broadcast_model.dart';

class BroadcastsScreen extends StatefulWidget {
  const BroadcastsScreen({super.key});

  @override
  State<BroadcastsScreen> createState() => _BroadcastsScreenState();
}

class _BroadcastsScreenState extends State<BroadcastsScreen> {
  final AbstractDatabaseService _db = FirestoreService();

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  String _selectedDisplayType = BroadcastDisplayType.oneTime;
  String _selectedPriority = BroadcastPriority.normal;
  bool _isActive = true;
  bool _isPublishing = false;
  String _filterStatus = 'all'; // 'all', 'active', 'inactive'

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _publishBroadcast() async {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();

    if (title.isEmpty) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: 'Please enter a title for the broadcast message.',
        type: AlertType.warning,
      );
      return;
    }

    if (content.isEmpty) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: 'Please enter the content of the broadcast message.',
        type: AlertType.warning,
      );
      return;
    }

    setState(() => _isPublishing = true);

    try {
      final broadcast = BroadcastModel(
        id: '',
        title: title,
        content: content,
        displayType: _selectedDisplayType,
        priority: _selectedPriority,
        isActive: _isActive,
        createdAt: DateTime.now(),
        createdBy: 'Admin',
      );

      await _db.createBroadcast(broadcast);

      if (mounted) {
        _titleController.clear();
        _contentController.clear();
        setState(() {
          _selectedDisplayType = BroadcastDisplayType.oneTime;
          _selectedPriority = BroadcastPriority.normal;
          _isActive = true;
        });

        await showWebAlert(
          context,
          title: 'Broadcast Published',
          message: 'The announcement has been published to all users.',
          type: AlertType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        await showWebAlert(
          context,
          title: 'Error',
          message: 'Failed to publish broadcast: $e',
          type: AlertType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPublishing = false);
      }
    }
  }

  Future<void> _openEditDialog(BroadcastModel broadcast) async {
    final titleController = TextEditingController(text: broadcast.title);
    final contentController = TextEditingController(text: broadcast.content);
    String displayType = broadcast.displayType;
    String priority = broadcast.priority;
    bool isActive = broadcast.isActive;
    bool resetHistory = false;

    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.edit_note_rounded,
                              color: AppTheme.primary,
                              size: 24,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Edit Broadcast Announcement',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        CustomTextField(
                          controller: titleController,
                          label: 'Broadcast Title',
                          prefixIcon: const Icon(
                            Icons.title_rounded,
                            size: 20,
                            color: AppTheme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 12),
                        CustomTextField(
                          controller: contentController,
                          label: 'Message Content',
                          minLines: 12,
                          maxLines: 24,
                          prefixIcon: const Icon(
                            Icons.notes_rounded,
                            size: 20,
                            color: AppTheme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const _FormattingHint(),
                        const SizedBox(height: 14),

                        const Text(
                          'Display Frequency',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: _FrequencyOptionTile(
                                title: 'One-Time View',
                                subtitle: 'Appears once until read',
                                icon: Icons.filter_1_rounded,
                                isSelected:
                                    displayType == BroadcastDisplayType.oneTime,
                                onTap: () => setModalState(
                                  () => displayType =
                                      BroadcastDisplayType.oneTime,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _FrequencyOptionTile(
                                title: 'Once Per Day',
                                subtitle: 'Appears daily on first login',
                                icon: Icons.today_rounded,
                                isSelected:
                                    displayType ==
                                    BroadcastDisplayType.oncePerDay,
                                onTap: () => setModalState(
                                  () => displayType =
                                      BroadcastDisplayType.oncePerDay,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        const Text(
                          'Urgency / Priority',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            _PriorityChip(
                              label: 'Normal',
                              color: AppTheme.primary,
                              isSelected: priority == BroadcastPriority.normal,
                              onTap: () => setModalState(
                                () => priority = BroadcastPriority.normal,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _PriorityChip(
                              label: 'Important',
                              color: AppTheme.warning,
                              isSelected:
                                  priority == BroadcastPriority.important,
                              onTap: () => setModalState(
                                () => priority = BroadcastPriority.important,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _PriorityChip(
                              label: 'Critical',
                              color: AppTheme.danger,
                              isSelected:
                                  priority == BroadcastPriority.critical,
                              onTap: () => setModalState(
                                () => priority = BroadcastPriority.critical,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Active Status',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Switch.adaptive(
                              value: isActive,
                              activeTrackColor: AppTheme.primary,
                              onChanged: (val) =>
                                  setModalState(() => isActive = val),
                            ),
                          ],
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Require users to re-acknowledge (resets view history)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          value: resetHistory,
                          activeColor: AppTheme.primary,
                          onChanged: (val) =>
                              setModalState(() => resetHistory = val ?? false),
                        ),
                        const SizedBox(height: 20),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Cancel'),
                            ),
                            const SizedBox(width: 12),
                            CustomButton(
                              label: 'Save Changes',
                              width: 140,
                              onPressed: () => Navigator.pop(context, true),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (result == true) {
      final updated = broadcast.copyWith(
        title: titleController.text.trim(),
        content: contentController.text.trim(),
        displayType: displayType,
        priority: priority,
        isActive: isActive,
      );

      await _db.updateBroadcast(updated);

      if (resetHistory) {
        await _db.resetBroadcastViewHistory(broadcast.id);
      }

      if (mounted) {
        await showWebAlert(
          context,
          title: 'Broadcast Updated',
          message: 'The announcement has been updated successfully.',
          type: AlertType.success,
        );
      }
    }
  }

  Future<void> _toggleStatus(BroadcastModel broadcast) async {
    final updated = broadcast.copyWith(isActive: !broadcast.isActive);
    await _db.updateBroadcast(updated);
  }

  Future<void> _deleteBroadcast(BroadcastModel broadcast) async {
    final confirmed = await showWebConfirm(
      context,
      title: 'Confirm Deletion',
      message:
          'Are you sure you want to delete the broadcast "${broadcast.title}"?',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      destructive: true,
    );

    if (confirmed == true) {
      await _db.deleteBroadcast(broadcast.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('MMM dd, yyyy • hh:mm a');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header banner / Hero
          CustomCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.campaign_rounded,
                    color: AppTheme.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Broadcast Announcements',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Broadcast messages to all workers across the platform. Control presentation frequency, urgency, editing, and view metrics.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Create New Broadcast Form Card
          CustomCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.add_circle_outline_rounded,
                      color: AppTheme.primary,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Create New Broadcast',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                CustomTextField(
                  controller: _titleController,
                  label: 'Broadcast Title',
                  hint: 'e.g. Important System Maintenance & Policy Update',
                  prefixIcon: const Icon(
                    Icons.title_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
                ),
                const SizedBox(height: 14),
                CustomTextField(
                  controller: _contentController,
                  label: 'Message Content',
                  hint: 'Write your announcement message here...',
                  minLines: 12,
                  prefixIcon: const Icon(
                    Icons.notes_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
                  maxLines: 24,
                ),
                const SizedBox(height: 8),
                const _FormattingHint(),
                const SizedBox(height: 16),

                // Display Frequency Selection
                const Text(
                  'Display Frequency',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final useStack = constraints.maxWidth < 440;
                    return useStack
                        ? Column(
                            children: [
                              _FrequencyOptionTile(
                                title: 'One-Time View',
                                subtitle:
                                    'Appears once until scrolled & cancelled',
                                icon: Icons.filter_1_rounded,
                                isSelected:
                                    _selectedDisplayType ==
                                    BroadcastDisplayType.oneTime,
                                onTap: () => setState(
                                  () => _selectedDisplayType =
                                      BroadcastDisplayType.oneTime,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _FrequencyOptionTile(
                                title: 'Once Per Day',
                                subtitle: 'Appears on first login of each day',
                                icon: Icons.today_rounded,
                                isSelected:
                                    _selectedDisplayType ==
                                    BroadcastDisplayType.oncePerDay,
                                onTap: () => setState(
                                  () => _selectedDisplayType =
                                      BroadcastDisplayType.oncePerDay,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: _FrequencyOptionTile(
                                  title: 'One-Time View',
                                  subtitle:
                                      'Appears once until scrolled & cancelled',
                                  icon: Icons.filter_1_rounded,
                                  isSelected:
                                      _selectedDisplayType ==
                                      BroadcastDisplayType.oneTime,
                                  onTap: () => setState(
                                    () => _selectedDisplayType =
                                        BroadcastDisplayType.oneTime,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _FrequencyOptionTile(
                                  title: 'Once Per Day',
                                  subtitle:
                                      'Appears on first login of each day',
                                  icon: Icons.today_rounded,
                                  isSelected:
                                      _selectedDisplayType ==
                                      BroadcastDisplayType.oncePerDay,
                                  onTap: () => setState(
                                    () => _selectedDisplayType =
                                        BroadcastDisplayType.oncePerDay,
                                  ),
                                ),
                              ),
                            ],
                          );
                  },
                ),
                const SizedBox(height: 16),

                // Urgency / Priority Selector
                const Text(
                  'Urgency / Priority Level',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _PriorityChip(
                      label: 'Normal',
                      color: AppTheme.primary,
                      isSelected: _selectedPriority == BroadcastPriority.normal,
                      onTap: () => setState(
                        () => _selectedPriority = BroadcastPriority.normal,
                      ),
                    ),
                    _PriorityChip(
                      label: 'Important',
                      color: AppTheme.warning,
                      isSelected:
                          _selectedPriority == BroadcastPriority.important,
                      onTap: () => setState(
                        () => _selectedPriority = BroadcastPriority.important,
                      ),
                    ),
                    _PriorityChip(
                      label: 'Critical',
                      color: AppTheme.danger,
                      isSelected:
                          _selectedPriority == BroadcastPriority.critical,
                      onTap: () => setState(
                        () => _selectedPriority = BroadcastPriority.critical,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Active Switch
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Row(
                          children: [
                            Icon(
                              Icons.power_settings_new_rounded,
                              size: 18,
                              color: AppTheme.textSecondary,
                            ),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Active immediately upon publish',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _isActive,
                        activeTrackColor: AppTheme.primary,
                        onChanged: (val) => setState(() => _isActive = val),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Submit Button
                CustomButton(
                  label: 'Publish Broadcast',
                  icon: Icons.send_rounded,
                  isLoading: _isPublishing,
                  onPressed: _publishBroadcast,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Broadcast History List & Search/Filter
          CustomCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.history_rounded,
                          color: AppTheme.primary,
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Broadcast Stream & Management',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Filter Pills
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _FilterChip(
                          label: 'All',
                          isSelected: _filterStatus == 'all',
                          onTap: () => setState(() => _filterStatus = 'all'),
                        ),
                        _FilterChip(
                          label: 'Active',
                          isSelected: _filterStatus == 'active',
                          onTap: () => setState(() => _filterStatus = 'active'),
                        ),
                        _FilterChip(
                          label: 'Inactive',
                          isSelected: _filterStatus == 'inactive',
                          onTap: () =>
                              setState(() => _filterStatus = 'inactive'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Search Bar
                CustomTextField(
                  controller: _searchController,
                  label: 'Search Broadcasts',
                  hint: 'Search broadcasts by title or content...',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: AppTheme.textMuted,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),

                StreamBuilder<List<BroadcastModel>>(
                  stream: _db.streamAllBroadcasts(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }

                    var broadcasts = snapshot.data ?? [];

                    // Filter search query
                    final query = _searchController.text.trim().toLowerCase();
                    if (query.isNotEmpty) {
                      broadcasts = broadcasts.where((b) {
                        return b.title.toLowerCase().contains(query) ||
                            b.content.toLowerCase().contains(query);
                      }).toList();
                    }

                    // Filter status
                    if (_filterStatus == 'active') {
                      broadcasts = broadcasts.where((b) => b.isActive).toList();
                    } else if (_filterStatus == 'inactive') {
                      broadcasts = broadcasts
                          .where((b) => !b.isActive)
                          .toList();
                    }

                    if (broadcasts.isEmpty) {
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.cardBorder),
                        ),
                        child: const Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.campaign_outlined,
                                size: 40,
                                color: AppTheme.textMuted,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'No matching broadcast messages found.',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: broadcasts.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final broadcast = broadcasts[index];
                        return _BroadcastItemCard(
                          broadcast: broadcast,
                          db: _db,
                          formattedDate: dateFormat.format(broadcast.createdAt),
                          onEdit: () => _openEditDialog(broadcast),
                          onToggleStatus: () => _toggleStatus(broadcast),
                          onDelete: () => _deleteBroadcast(broadcast),
                        );
                      },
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

class _PriorityChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _PriorityChip({
    required this.label,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.15) : AppTheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? color : AppTheme.cardBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: isSelected ? color : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isSelected ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _FrequencyOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _FrequencyOptionTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primary.withValues(alpha: 0.10)
              : AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.cardBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? AppTheme.primary : AppTheme.textMuted,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isSelected
                          ? AppTheme.primary
                          : AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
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

class _BroadcastItemCard extends StatelessWidget {
  final BroadcastModel broadcast;
  final AbstractDatabaseService db;
  final String formattedDate;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;

  const _BroadcastItemCard({
    required this.broadcast,
    required this.db,
    required this.formattedDate,
    required this.onEdit,
    required this.onToggleStatus,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final priorityColor = broadcast.isCritical
        ? AppTheme.danger
        : (broadcast.isImportant ? AppTheme.warning : AppTheme.primary);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: broadcast.isCritical
              ? AppTheme.danger.withValues(alpha: 0.4)
              : AppTheme.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Priority badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: priorityColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  broadcast.priority.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: priorityColor,
                  ),
                ),
              ),

              Expanded(
                child: Text(
                  broadcast.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Status badge
              InkWell(
                onTap: onToggleStatus,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: broadcast.isActive
                        ? AppTheme.success.withValues(alpha: 0.15)
                        : AppTheme.textMuted.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: broadcast.isActive
                              ? AppTheme.success
                              : AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        broadcast.isActive ? 'Active' : 'Inactive',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: broadcast.isActive
                              ? AppTheme.success
                              : AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),

              // Actions Row
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.edit_rounded,
                      color: AppTheme.primary,
                      size: 18,
                    ),
                    onPressed: onEdit,
                    tooltip: 'Edit Broadcast',
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(4),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppTheme.danger,
                      size: 18,
                    ),
                    onPressed: onDelete,
                    tooltip: 'Delete Broadcast',
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(4),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Badges row & Metadata
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  broadcast.isOneTime ? 'One-Time View' : 'Once Per Day',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              Text(
                formattedDate,
                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),

              // Acknowledgment count metric
              FutureBuilder<int>(
                future: db.getBroadcastAcknowledgmentCount(broadcast.id),
                builder: (context, snapshot) {
                  final count = snapshot.data ?? 0;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.remove_red_eye_outlined,
                        size: 14,
                        color: AppTheme.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$count Views',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Message Content
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              broadcast.content,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tells the admin which formatting the worker-facing announcement understands.
/// Without it the syntax is invisible — the field looks like plain text.
class _FormattingHint extends StatelessWidget {
  const _FormattingHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            size: 15,
            color: AppTheme.primary,
          ),
          const SizedBox(width: 9),
          const Expanded(
            child: Text(
              'Formatting: "# Heading"  ·  "**bold**"  ·  "1." numbered list  '
              '·  "-" bullet. Indent a list item by two spaces to nest it. '
              'Leave a blank line between paragraphs.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
