import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/formatted_message.dart';
import '../../admin/models/broadcast_model.dart';

/// Modal dialog displaying broadcast announcements to workers.
/// For [BroadcastDisplayType.oneTime] broadcasts, the user is required to
/// scroll to the bottom of the content before the dismissal button activates.
class BroadcastDialog extends StatefulWidget {
  final BroadcastModel broadcast;

  const BroadcastDialog({
    super.key,
    required this.broadcast,
  });

  static Future<bool?> show(
    BuildContext context, {
    required BroadcastModel broadcast,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false, // Must acknowledge to dismiss
      builder: (context) => BroadcastDialog(broadcast: broadcast),
    );
  }

  @override
  State<BroadcastDialog> createState() => _BroadcastDialogState();
}

class _BroadcastDialogState extends State<BroadcastDialog> {
  final ScrollController _scrollController = ScrollController();
  bool _hasScrolledToBottom = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);

    // Ensure we check scroll extent after initial layout frame in case
    // the content is short enough to fit without scrolling.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _checkIfScrollReachedBottom();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    _checkIfScrollReachedBottom();
  }

  void _checkIfScrollReachedBottom() {
    if (!_scrollController.hasClients) return;

    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;

    // Content fits without scrolling (maxScroll <= 0) or user reached bottom threshold
    if (maxScroll <= 0 || currentScroll >= maxScroll - 20) {
      if (!_hasScrolledToBottom) {
        setState(() {
          _hasScrolledToBottom = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOneTime = widget.broadcast.isOneTime;
    final requiresScroll = isOneTime && !_hasScrolledToBottom;

    final priorityColor = widget.broadcast.isCritical
        ? AppTheme.danger
        : (widget.broadcast.isImportant ? AppTheme.warning : AppTheme.primary);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Accent Bar & Header
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: priorityColor.withValues(alpha: 0.08),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                border: const Border(
                  bottom: BorderSide(color: AppTheme.cardBorder),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: priorityColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.campaign_rounded,
                      color: priorityColor,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: priorityColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            widget.broadcast.isCritical
                                ? 'CRITICAL ANNOUNCEMENT'
                                : (widget.broadcast.isImportant
                                    ? 'IMPORTANT ANNOUNCEMENT'
                                    : 'ANNOUNCEMENT'),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.broadcast.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Message Content
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 320),
                padding: const EdgeInsets.all(20),
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FormattedMessage(
                          content: widget.broadcast.content,
                          fontSize: 13.5,
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Bottom Action Area
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppTheme.cardBorder),
                ),
              ),
              child: Column(
                children: [
                  if (requiresScroll) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppTheme.warning.withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.arrow_downward_rounded,
                            size: 16,
                            color: AppTheme.warningDark,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Please scroll to the bottom of the message to acknowledge and dismiss.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.warningDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  CustomButton(
                    label: 'I Understand & Acknowledge',
                    icon: Icons.check_circle_outline_rounded,
                    onPressed: (isOneTime && !_hasScrolledToBottom)
                        ? null
                        : () => Navigator.pop(context, true),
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
