import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/utils/week_helper.dart';
import '../models/job_submission_model.dart';

class JobSubmissionProvider extends ChangeNotifier {
  final AbstractDatabaseService _db = FirestoreService();

  List<JobSubmissionModel> _allSubmissions = [];
  String _selectedWeekId = WeekHelper.getWeekId(DateTime.now());
  bool _isLoading = true;
  String? _errorMessage;

  List<String> _availableWeekIds = [WeekHelper.getWeekId(DateTime.now())];

  StreamSubscription<List<JobSubmissionModel>>? _allSubmissionsSubscription;

  /// Submissions for the currently selected week, derived from the main stream.
  List<JobSubmissionModel> get workerSubmissions {
    final filtered = _allSubmissions
        .where((s) => s.weekId == _selectedWeekId)
        .toList();
    
    // Maintain the same stable sort: Date descending, then Creation descending.
    return filtered..sort((a, b) {
      final dateCmp = b.date.compareTo(a.date);
      if (dateCmp != 0) return dateCmp;
      return b.createdAt.compareTo(a.createdAt);
    });
  }

  String get selectedWeekId => _selectedWeekId;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Weeks to show in the dashboard's week filter: the current week is
  /// always present, plus any past week the worker actually submitted work
  /// in. Sorted most-recent first.
  List<String> get availableWeekIds => _availableWeekIds;

  List<String> _accountOptions = List.from(AppConstants.defaultAccounts);
  List<String> _projectOptions = List.from(AppConstants.defaultProjects);

  /// Accounts the worker can log against — the built-in list plus anything
  /// the admin has added in Settings.
  List<String> get accountOptions => _accountOptions;
  List<String> get projectOptions => _projectOptions;

  /// Starts the persistent stream of all submissions for this worker.
  /// Derives available weeks and current view metrics from this single source.
  void loadWorkerData(String workerId, {String? targetWeekId}) {
    if (targetWeekId != null) {
      _selectedWeekId = targetWeekId;
    }

    if (_allSubmissionsSubscription != null) {
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _allSubmissionsSubscription = _db.streamWorkerSubmissions(workerId).listen((
      all,
    ) {
      _allSubmissions = all;
      
      final now = DateTime.now();
      final currentWeekId = WeekHelper.getWeekId(now);
      final ids = <String>{currentWeekId};
      for (final s in all) {
        ids.add(s.weekId);
      }
      
      _availableWeekIds = ids.toList()
        ..sort(
          (a, b) => WeekHelper.dateFromWeekId(b).compareTo(
            WeekHelper.dateFromWeekId(a),
          ),
        );

      // If the currently selected week was deleted or became empty, 
      // revert to the most recent available week.
      if (!_availableWeekIds.contains(_selectedWeekId)) {
        _selectedWeekId = _availableWeekIds.first;
      }

      _isLoading = false;
      notifyListeners();
    });

    _loadDropdownOptions();
  }

  void setWeekId(String workerId, String weekId) {
    _selectedWeekId = weekId;
    notifyListeners();
  }

  Future<void> _loadDropdownOptions() async {
    try {
      final settings = await _db.getAppSettings();
      final accounts = settings['clientNames'];
      _accountOptions = (accounts == null || accounts.isEmpty)
          ? List.from(AppConstants.defaultAccounts)
          : accounts;
      _projectOptions =
          settings['projectsList'] ?? AppConstants.defaultProjects;
      notifyListeners();
    } catch (_) {}
  }

  /// Submits or updates a job submission.
  Future<bool> submitWork({
    required String workerId,
    required String workerCode,
    required String username,
    required DateTime date,
    required String account,
    required String project,
    String? projectId,
    required List<JobEntry> entries,
    String? existingSubmissionId,
  }) async {
    _errorMessage = null;
    notifyListeners();

    try {
      final targetWeekId = WeekHelper.getWeekId(date);

      if (existingSubmissionId != null && existingSubmissionId.isNotEmpty) {
        final updated = JobSubmissionModel.create(
          submissionId: existingSubmissionId,
          workerId: workerId,
          workerCode: workerCode,
          username: username,
          date: date,
          account: account,
          project: project,
          projectId: projectId,
          entries: entries,
        );
        await _db.updateJobSubmission(updated);
      } else {
        final newSub = JobSubmissionModel.create(
          workerId: workerId,
          workerCode: workerCode,
          username: username,
          date: date,
          account: account,
          project: project,
          projectId: projectId,
          entries: entries,
        );
        await _db.createJobSubmission(newSub);
      }

      // Automatically switch worker view to the target week.
      _selectedWeekId = targetWeekId;
      return true;
    } catch (e) {
      _errorMessage = 'Failed to submit work: $e';
      return false;
    } finally {
      notifyListeners();
    }
  }

  /// Deletes a submission.
  Future<bool> deleteSubmission(String submissionId) async {
    try {
      await _db.deleteJobSubmission(submissionId);
      return true;
    } catch (e) {
      _errorMessage = 'Failed to delete submission: $e';
      return false;
    } finally {
      notifyListeners();
    }
  }

  // Dashboard Aggregation Metrics (selected week — computed from the main list)
  int get jobsThisWeek {
    return workerSubmissions.fold(0, (sum, sub) => sum + sub.jobsCompleted);
  }

  int get totalMinutesThisWeek {
    return workerSubmissions.fold(0, (sum, sub) => sum + sub.totalMinutes);
  }

  String get hoursWorkedThisWeekFormatted =>
      _formatDuration(totalMinutesThisWeek);

  double get decimalHoursThisWeek {
    return double.parse((totalMinutesThisWeek / 60.0).toStringAsFixed(2));
  }

  // All-time aggregation metrics — independent of the selected week filter.
  int get totalJobsAllTime {
    return _allSubmissions.fold(0, (sum, sub) => sum + sub.jobsCompleted);
  }

  int get totalMinutesAllTime {
    return _allSubmissions.fold(0, (sum, sub) => sum + sub.totalMinutes);
  }

  String get totalHoursAllTimeFormatted => _formatDuration(totalMinutesAllTime);

  String _formatDuration(int totalMinutes) {
    if (totalMinutes <= 0) return '0h 0m';
    final hrs = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hrs == 0) return '${mins}m';
    if (mins == 0) return '${hrs}h';
    return '${hrs}h ${mins}m';
  }

  @override
  void dispose() {
    _allSubmissionsSubscription?.cancel();
    super.dispose();
  }
}
