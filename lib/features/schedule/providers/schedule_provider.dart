import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../admin/models/company_profile_model.dart';
import '../../auth/models/worker_model.dart';
import '../models/shift_model.dart';

/// Drives the admin's standing schedule board.
///
/// Not week-scoped: the roster is a set of recurring daily windows, so there
/// is one live list rather than a per-week fetch.
class ScheduleProvider extends ChangeNotifier {
  final AbstractDatabaseService _db;

  ScheduleProvider({AbstractDatabaseService? db})
    : _db = db ?? FirestoreService() {
    _init();
  }

  StreamSubscription<List<ShiftModel>>? _shiftsSubscription;
  StreamSubscription<List<WorkerModel>>? _workersSubscription;
  StreamSubscription<CompanyProfileModel>? _companySubscription;

  List<ShiftModel> _shifts = const [];
  List<WorkerModel> _workers = const [];
  List<String> _accounts = const [];
  String _scheduleTimeZone = 'Africa/Lagos';
  bool _isLoading = true;
  String? _error;

  List<ShiftModel> get shifts => _shifts;
  List<String> get accounts => _accounts;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// The zone every shift's minutes are wall-clock time in — the company's
  /// own setting, typically where the workforce is rather than the admin.
  String get scheduleTimeZone => _scheduleTimeZone;

  /// Active workers only — a deactivated account cannot be rostered.
  List<WorkerModel> get workers =>
      _workers.where((w) => w.active).toList()
        ..sort((a, b) => a.username.compareTo(b.username));

  int get totalShifts => _shifts.length;

  /// Sum of every window's daily minutes — total hours committed per day
  /// cycle, not "this week", since the roster has no week boundary.
  int get dailyScheduledMinutes =>
      _shifts.fold(0, (sum, s) => sum + s.durationMinutes);

  /// Workers with at least one standing shift.
  int get rosteredWorkerCount => _shifts.map((s) => s.workerId).toSet().length;

  void _init() {
    _isLoading = true;
    notifyListeners();

    _shiftsSubscription = _db.streamAllShifts().listen(
      (list) {
        _shifts = list;
        _isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object e) {
        _shifts = const [];
        _isLoading = false;
        _error = e.toString();
        notifyListeners();
      },
    );

    _workersSubscription = _db.streamAllWorkers().listen((list) {
      _workers = list;
      notifyListeners();
    });

    _companySubscription = _db.streamCompanyProfile().listen((company) {
      _scheduleTimeZone = company.scheduleTimeZone;
      notifyListeners();
    });

    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    try {
      final settings = await _db.getAppSettings();
      _accounts = settings['clientNames'] ?? const [];
      notifyListeners();
    } catch (_) {
      // The dialog falls back to a free-text warning rather than blocking.
    }
  }

  /// One worker's standing shifts, in the order their day runs.
  List<ShiftModel> shiftsFor(String workerId) =>
      _shifts.where((s) => s.workerId == workerId).toList()
        ..sort(ShiftModel.byStart);

  /// Existing shifts that clash with [candidate] for the same worker.
  ///
  /// Double-booking one person across two accounts at the same hour is the
  /// mistake this screen exists to prevent, so it is surfaced before saving
  /// rather than discovered on the night.
  List<ShiftModel> conflictsFor(ShiftModel candidate) => _shifts
      .where(
        (s) =>
            s.workerId == candidate.workerId &&
            s.shiftId != candidate.shiftId &&
            s.overlaps(candidate),
      )
      .toList();

  Future<String?> assign(List<ShiftModel> shifts) async {
    if (shifts.isEmpty) return 'Add at least one account and time.';
    try {
      await _db.assignShifts(shifts);
      return null;
    } catch (e) {
      return 'Could not save the schedule: $e';
    }
  }

  Future<String?> cancel(ShiftModel shift) async {
    try {
      await _db.cancelShift(shift);
      return null;
    } catch (e) {
      return 'Could not remove the shift: $e';
    }
  }

  @override
  void dispose() {
    _shiftsSubscription?.cancel();
    _workersSubscription?.cancel();
    _companySubscription?.cancel();
    super.dispose();
  }
}
