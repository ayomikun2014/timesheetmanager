import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../shared/utils/week_helper.dart';
import '../../worker/models/job_submission_model.dart';
import '../../auth/models/worker_model.dart';
import '../../payroll/models/payroll_scope.dart';
import '../../projects/models/pay_period.dart';
import '../../projects/models/project_model.dart';

class PayrollProvider extends ChangeNotifier {
  /// Injectable so week-scoping can be verified without a live backend.
  PayrollProvider({AbstractDatabaseService? db})
    : _db = db ?? FirestoreService() {
    _startStreams();
  }

  final AbstractDatabaseService _db;

  List<WorkerModel> _workers = [];
  List<JobSubmissionModel> _allSubmissions = [];

  bool _isLoading = true;
  String? _errorMessage;

  StreamSubscription<List<WorkerModel>>? _workersSubscription;
  StreamSubscription<List<JobSubmissionModel>>? _allSubmissionsSubscription;

  List<WorkerModel> get workers => _workers;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Submissions for [weekId], filtered locally from the full submissions
  /// stream to prevent "no data" flickers when switching weeks.
  ///
  /// Takes the week as an argument rather than reading a shared field: the
  /// dashboard, reports and payroll screens each browse their own week, and a
  /// single shared selection meant changing the week on one screen silently
  /// moved the others — including moving payroll onto a different week's
  /// figures.
  List<JobSubmissionModel> submissionsForWeek(String weekId) {
    final filtered = _allSubmissions
        .where((s) => s.weekId == weekId)
        .toList();

    // Sort descending by date, then creation time.
    return filtered..sort((a, b) {
      final dateCmp = b.date.compareTo(a.date);
      if (dateCmp != 0) return dateCmp;
      return b.createdAt.compareTo(a.createdAt);
    });
  }

  /// Submissions belonging to one payroll run: the right project, over every
  /// week the period covers.
  ///
  /// Both halves matter. Filtering by period alone would pay a worker's
  /// Diamond hours out of Hedgehog's pot, and filtering by project alone
  /// would pay every week at once.
  List<JobSubmissionModel> submissionsForPeriod(PayrollScope scope) {
    final weeks = scope.weekIds.toSet();
    final filtered = _allSubmissions
        .where(
          (s) => weeks.contains(s.weekId) && s.projectId == scope.projectId,
        )
        .toList();

    return filtered..sort((a, b) {
      final dateCmp = b.date.compareTo(a.date);
      if (dateCmp != 0) return dateCmp;
      return b.createdAt.compareTo(a.createdAt);
    });
  }

  /// One row per active worker for [scope], computed live from submissions.
  ///
  /// Workers with no hours on this project still get a row, exactly as the
  /// week-scoped version does — the payroll screen drops zero-hour rows
  /// itself, and reports want to show who logged nothing.
  List<Map<String, dynamic>> payrollRowsForPeriod(PayrollScope scope) =>
      _rowsFrom(submissionsForPeriod(scope));

  int jobsTotalForPeriod(PayrollScope scope) => submissionsForPeriod(
    scope,
  ).fold(0, (sum, sub) => sum + sub.jobsCompleted);

  String hoursFormattedForPeriod(PayrollScope scope) => _formatDuration(
    submissionsForPeriod(scope).fold(0, (sum, s) => sum + s.totalMinutes),
  );

  /// Hours submitted against each account within one payroll run.
  List<AccountHours> accountHoursForPeriod(PayrollScope scope) =>
      AccountHours.groupFrom(submissionsForPeriod(scope));

  /// Logged work in [weekIds] whose project no longer exists.
  ///
  /// These are real hours somebody worked. Because every payroll run filters
  /// by project id, a deleted or renamed-away project would make them vanish
  /// from every run at once with nothing on screen to say so — so the screen
  /// asks for them explicitly and warns.
  List<JobSubmissionModel> submissionsWithUnknownProject(
    List<ProjectModel> projects,
    List<String> weekIds,
  ) {
    final known = projects.map((p) => p.projectId).toSet();
    final weeks = weekIds.toSet();
    return _allSubmissions
        .where((s) => weeks.contains(s.weekId) && !known.contains(s.projectId))
        .toList();
  }

  /// Pay periods worth offering for [project]: the current one, the one
  /// before it, and every period any work was actually logged in — newest
  /// first.
  ///
  /// Built by resolving each worked week onto the project's own grid, so a
  /// fortnightly project offers one entry for a fortnight rather than one per
  /// week inside it.
  List<PayPeriod> availablePeriodsFor(ProjectModel project) {
    final current = PayPeriod.current(project);
    final byId = <String, PayPeriod>{
      current.id: current,
      current.previous.id: current.previous,
    };

    for (final sub in _allSubmissions) {
      if (sub.projectId != project.projectId) continue;
      final period = PayPeriod.forDate(
        project,
        WeekHelper.dateFromWeekId(sub.weekId),
      );
      byId[period.id] = period;
    }

    return byId.values.toList()
      ..sort((a, b) => b.start.compareTo(a.start));
  }

  List<Map<String, dynamic>> _rowsFrom(List<JobSubmissionModel> subs) {
    final List<Map<String, dynamic>> rows = [];

    for (final worker in _workers) {
      if (!worker.active) continue;

      final workerSubs = subs
          .where((s) => s.workerId == worker.workerId)
          .toList();

      int totalJobs = 0;
      int totalMins = 0;
      for (final sub in workerSubs) {
        totalJobs += sub.jobsCompleted;
        totalMins += sub.totalMinutes;
      }

      final actualHours = double.parse((totalMins / 60.0).toStringAsFixed(2));

      rows.add({
        'worker': worker,
        'totalJobs': totalJobs,
        'actualHours': actualHours,
        'lostHours': 0.0,
        'netHours': actualHours,
        'totalMins': totalMins,
        'submissions': workerSubs,
      });
    }

    rows.sort(
      (a, b) => (b['totalMins'] as int).compareTo(a['totalMins'] as int),
    );

    return rows;
  }

  void _startStreams() {
    _isLoading = true;
    notifyListeners();

    _workersSubscription?.cancel();
    _workersSubscription = _db.streamAllWorkers().listen((wList) {
      _workers = wList;
      notifyListeners();
    });

    _allSubmissionsSubscription?.cancel();
    _allSubmissionsSubscription = _db.streamAllSubmissions().listen((all) {
      _allSubmissions = all;
      _isLoading = false;
      notifyListeners();
    });
  }

  List<String> get availableWeekIds {
    final now = DateTime.now();
    final currentWeekId = WeekHelper.getWeekId(now);
    final lastWeekId = WeekHelper.getWeekId(now.subtract(const Duration(days: 7)));

    final ids = <String>{currentWeekId, lastWeekId};
    for (final s in _allSubmissions) {
      ids.add(s.weekId);
    }
    return ids.toList()..sort((a, b) => b.compareTo(a));
  }

  /// All-time aggregation metrics across all workers
  int get totalJobsAllTime {
    return _allSubmissions.fold(0, (sum, sub) => sum + sub.jobsCompleted);
  }

  int get totalMinutesAllTime {
    return _allSubmissions.fold(0, (sum, sub) => sum + sub.totalMinutes);
  }

  String get totalHoursAllTimeFormatted {
    return _formatDuration(totalMinutesAllTime);
  }

  String hoursFormattedForWeek(String weekId) {
    final totalMins = payrollRowsForWeek(weekId).fold(
      0,
      (sum, row) =>
          sum +
          (row['submissions'] as List<JobSubmissionModel>).fold(
            0,
            (sSum, sub) => sSum + sub.totalMinutes,
          ),
    );
    return _formatDuration(totalMins);
  }

  /// Hours submitted against each account for [weekId].
  List<AccountHours> accountHoursForWeek(String weekId) =>
      AccountHours.groupFrom(submissionsForWeek(weekId));

  /// The weekly workload each account is measured against.
  static const int accountWeeklyTargetMinutes = 100 * 60; // 100 hours

  String _formatDuration(int totalMinutes) {
    if (totalMinutes <= 0) return '0h 0m';
    final hrs = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hrs == 0) return '${mins}m';
    if (mins == 0) return '${hrs}h';
    return '${hrs}h ${mins}m';
  }

  /// One row per active worker for [weekId], across every project.
  ///
  /// Still the right question for the dashboard and reports, which show what
  /// a week looked like in total. Payroll asks [payrollRowsForPeriod]
  /// instead, because money is owed per project.
  List<Map<String, dynamic>> payrollRowsForWeek(String weekId) =>
      _rowsFrom(submissionsForWeek(weekId));

  int jobsTotalForWeek(String weekId) {
    return payrollRowsForWeek(weekId).fold(
      0,
      (sum, row) => sum + (row['totalJobs'] as int),
    );
  }

  @override
  void dispose() {
    _workersSubscription?.cancel();
    _allSubmissionsSubscription?.cancel();
    super.dispose();
  }
}

/// One account's submitted workload for a week.
class AccountHours {
  final String account;
  final int totalMinutes;
  final int totalJobs;
  final String formattedHours;

  const AccountHours({
    required this.account,
    required this.totalMinutes,
    required this.totalJobs,
    required this.formattedHours,
  });

  static List<AccountHours> groupFrom(List<JobSubmissionModel> submissions) {
    final minutesByKey = <String, int>{};
    final jobsByKey = <String, int>{};
    final spellingsByKey = <String, Map<String, int>>{};

    for (final sub in submissions) {
      final account = sub.account.trim();
      if (account.isEmpty) continue;

      final key = account.toLowerCase();
      minutesByKey[key] = (minutesByKey[key] ?? 0) + sub.totalMinutes;
      jobsByKey[key] = (jobsByKey[key] ?? 0) + sub.jobsCompleted;

      final spellings = spellingsByKey.putIfAbsent(key, () => <String, int>{});
      spellings[account] = (spellings[account] ?? 0) + 1;
    }

    String labelFor(String key) {
      final spellings = spellingsByKey[key];
      if (spellings == null || spellings.isEmpty) return key;
      final ranked = spellings.entries.toList()
        ..sort((a, b) {
          final byCount = b.value.compareTo(a.value);
          return byCount != 0 ? byCount : a.key.compareTo(b.key);
        });
      return ranked.first.key;
    }

    return minutesByKey.entries
        .map(
          (e) => AccountHours(
            account: labelFor(e.key),
            totalMinutes: e.value,
            totalJobs: jobsByKey[e.key] ?? 0,
            formattedHours: WeekHelper.formatMinutes(e.value),
          ),
        )
        .toList()
      ..sort((a, b) => b.totalMinutes.compareTo(a.totalMinutes));
  }
}
