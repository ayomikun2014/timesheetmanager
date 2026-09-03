import 'package:flutter/material.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../admin/models/company_profile_model.dart';
import '../models/shift_model.dart';

/// The worker's own standing roster, on their dashboard.
///
/// Every row here recurs daily until the admin changes it — there is no
/// "past" or "upcoming" the way a dated shift would have, so this simply
/// lists what the worker is on, in the order their day runs.
class WorkerScheduleCard extends StatefulWidget {
  final String workerId;

  const WorkerScheduleCard({super.key, required this.workerId});

  @override
  State<WorkerScheduleCard> createState() => _WorkerScheduleCardState();
}

class _WorkerScheduleCardState extends State<WorkerScheduleCard> {
  final AbstractDatabaseService _db = FirestoreService();
  late Stream<List<ShiftModel>> _stream;
  late Stream<CompanyProfileModel> _companyStream;

  @override
  void initState() {
    super.initState();
    _stream = _db.streamWorkerShifts(widget.workerId);
    _companyStream = _db.streamCompanyProfile();
  }

  @override
  void didUpdateWidget(WorkerScheduleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-subscribe if the signed-in worker changes under us.
    if (oldWidget.workerId != widget.workerId) {
      _stream = _db.streamWorkerShifts(widget.workerId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CompanyProfileModel>(
      stream: _companyStream,
      builder: (context, companySnapshot) {
        final zone =
            (companySnapshot.data ?? const CompanyProfileModel())
                .scheduleTimeZone;
        return _buildShifts(zone);
      },
    );
  }

  Widget _buildShifts(String zone) {
    return StreamBuilder<List<ShiftModel>>(
      stream: _stream,
      builder: (context, snapshot) {
        // A schedule that has not loaded, or failed, should not leave an empty
        // card sitting on the dashboard implying "you have nothing on".
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox.shrink();
        }
        if (snapshot.hasError) return const SizedBox.shrink();

        final shifts = (snapshot.data ?? const <ShiftModel>[]).toList()
          ..sort(ShiftModel.byStart);

        if (shifts.isEmpty) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: CustomCard(
            hoverable: false,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.event_available_rounded,
                        size: 16,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Your Schedule',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(
                          AppTheme.pillRadius,
                        ),
                      ),
                      child: Text(
                        '${shifts.length} daily',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (int i = 0; i < shifts.length; i++) ...[
                  if (i > 0) const Divider(height: 16, color: AppTheme.divider),
                  _ShiftRow(shift: shifts[i], timeZone: zone),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ShiftRow extends StatelessWidget {
  final ShiftModel shift;
  final String timeZone;

  const _ShiftRow({required this.shift, required this.timeZone});

  @override
  Widget build(BuildContext context) {
    final live = shift.isInProgressIn(timeZone);

    return Row(
      children: [
        Container(
          width: 4,
          height: 36,
          decoration: BoxDecoration(
            color: live ? AppTheme.success : AppTheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 12),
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
                        fontSize: 13.5,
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
                'Every day',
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
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              shift.timeLabelIn(timeZone),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppTheme.primary,
              ),
            ),
            Text(
              shift.durationLabel,
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ),
      ],
    );
  }
}
