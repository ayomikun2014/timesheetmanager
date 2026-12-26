import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../admin/models/company_profile_model.dart';
import '../../auth/models/worker_model.dart';
import '../models/payment_record_model.dart';
import '../models/payroll_models.dart';
import '../models/payroll_scope.dart';
import '../models/paystub_model.dart';
import '../services/payroll_calculator.dart';

/// Which column the payroll table is ordered by. The name doubles as the
/// stable key used to persist the admin's column-visibility choices.
enum PayrollSortColumn {
  employee,
  accountName,
  accountNumber,
  bankName,
  actualHours,
  fixedLostHours,
  allocatedLostHours,
  totalLostHours,
  netHours,
  salary,
  deductionFee,
  netPayable,
  paymentStatus,
}

/// Whether the figures on screen have been persisted yet.
enum PayrollSaveState { idle, saving, saved, failed }

/// Owns the admin-controlled inputs for a payroll run and derives results from
/// timesheet hours supplied by the caller.
///
/// Deliberately does **not** stream timesheets itself — worked hours already
/// live in [PayrollProvider], and duplicating that source risks the two
/// drifting apart. The screen feeds hours in via [calculateFor]; this class
/// owns only payroll-specific state (rates, pool, deductions, per-row status)
/// plus history persistence.
class PayrollDistributionProvider extends ChangeNotifier {
  PayrollDistributionProvider({AbstractDatabaseService? db})
    : _db = db ?? FirestoreService() {
    _watchCompanyCurrency();
  }

  final AbstractDatabaseService _db;
  StreamSubscription<CompanyProfileModel>? _companySubscription;
  StreamSubscription<PayrollInput>? _inputSubscription;
  Timer? _saveDebounce;

  /// ISO code every amount on the payroll screens is shown in, kept in step
  /// with the company profile so the figures the admin confirms are written
  /// the same way the payslip will print them.
  String _currency = 'NGN';
  String get currency => _currency;

  void _watchCompanyCurrency() {
    try {
      _companySubscription = _db.streamCompanyProfile().listen((profile) {
        if (_currency == profile.currency) return;
        _currency = profile.currency;
        notifyListeners();
      }, onError: (_) {});
    } catch (_) {
      // Falls back to the default. An unreadable company profile must not
      // stop a payroll run — it only affects which symbol is drawn.
    }
  }

  // ── Payroll inputs ────────────────────────────────────────────────────────
  PayrollInput _input = const PayrollInput();
  PayrollInput get input => _input;

  double get salaryPoolNgn => _input.salaryPoolNgn;

  /// The payroll run [_input] belongs to. Every save is scoped to it, so
  /// figures entered for one project's period can never leak into another's.
  PayrollScope? _inputScope;

  /// Bumped only when [_input] is replaced from the server — never by the
  /// admin's own edits. The screen watches this to know when to refill its
  /// text fields, so it refills on load without fighting live typing.
  int _inputVersion = 0;
  int get inputVersion => _inputVersion;

  /// Whether the figures on screen have reached the server yet.
  ///
  /// Surfaced in the UI because the whole point of saving as you type is that
  /// the work survives a closed tab — a save that silently failed would leave
  /// the admin believing something was stored when it was not.
  PayrollSaveState _saveState = PayrollSaveState.idle;
  PayrollSaveState get saveState => _saveState;

  void _setSaveState(PayrollSaveState state) {
    if (_saveState == state) return;
    _saveState = state;
    notifyListeners();
  }

  /// Points the editor at [weekId], loading that week's saved figures.
  ///
  /// Safe to call on every build — it only reloads when the week changes.
  /// Any pending save for the outgoing week is flushed first, so switching
  /// week mid-edit cannot drop the last keystroke or write it to the wrong
  /// week.
  Future<void> watchPayrollInputFor(PayrollScope scope) async {
    if (_inputScope == scope) return;

    await _flushPendingSave();

    _inputScope = scope;
    _input = const PayrollInput();
    _legacyInput = null;
    _page = 0;
    notifyListeners();

    _inputSubscription?.cancel();

    try {
      final loaded = await _db.getPayrollInputFor(scope);
      if (_inputScope != scope) return; // run changed while loading
      _input = loaded;
      _inputVersion++;
      notifyListeners();

      // Offered, never adopted: see [legacyInput].
      unawaited(_loadLegacyInput(scope));

      _inputSubscription = _db.streamPayrollInputFor(scope).listen((input) {
        // Ignore echoes of a save still in flight, otherwise the server's
        // older copy would overwrite what is being typed.
        if (_saveState == PayrollSaveState.saving) return;
        if (_inputScope != scope) return;
        if (input == _input) return;
        _input = input;
        _inputVersion++;
        notifyListeners();
      }, onError: (_) {});
    } catch (_) {
      // Offline or unreadable — the admin still gets a usable editor, and
      // the first successful save will persist it.
    }
  }

  /// Figures saved for this week before payroll was split by project, when
  /// the current run has none of its own.
  ///
  /// Not adopted automatically. A pre-split run covered every project at
  /// once, so handing its pool to whichever project the admin happens to open
  /// first would invent money that was never budgeted. The screen offers them
  /// and the admin decides — see [adoptLegacyInput].
  PayrollInput? _legacyInput;
  PayrollInput? get legacyInput => _legacyInput;

  Future<void> _loadLegacyInput(PayrollScope scope) async {
    try {
      final legacy = await _db.getLegacyPayrollInputFor(scope);
      if (_inputScope != scope) return;
      if (legacy == null || legacy == const PayrollInput()) return;
      _legacyInput = legacy;
      notifyListeners();
    } catch (_) {
      // The offer is a convenience; failing to make it changes nothing.
    }
  }

  /// Copies the pre-split figures into this run, at the admin's request.
  void adoptLegacyInput() {
    final legacy = _legacyInput;
    if (legacy == null) return;
    _input = legacy;
    _legacyInput = null;
    _inputVersion++;
    notifyListeners();
    _saveInput();
  }

  /// Dismisses the offer without using the figures.
  void dismissLegacyInput() {
    if (_legacyInput == null) return;
    _legacyInput = null;
    notifyListeners();
  }

  /// Debounced so a burst of typing produces one write rather than one per
  /// keystroke, which was both wasteful and prone to landing out of order.
  void _saveInput() {
    final scope = _inputScope;
    if (scope == null) return;

    _saveDebounce?.cancel();
    _setSaveState(PayrollSaveState.saving);
    _saveDebounce = Timer(const Duration(milliseconds: 600), () {
      _writeInput(scope, _input);
    });
  }

  Future<void> _writeInput(PayrollScope scope, PayrollInput input) async {
    try {
      await _db.savePayrollInputFor(scope, input);
      if (_inputScope != scope) return;
      _lastError = null;
      _setSaveState(PayrollSaveState.saved);
    } catch (e) {
      if (_inputScope != scope) return;
      // Kept so the reason stays recoverable — the status chip has room to say
      // that a save failed, not why.
      _lastError = _friendlyError(e);
      _setSaveState(PayrollSaveState.failed);
    }
  }

  /// Writes any debounced edit immediately. Called before switching week and
  /// on dispose so a pending change is never lost.
  Future<void> _flushPendingSave() async {
    final pending = _saveDebounce;
    final scope = _inputScope;
    if (pending == null || !pending.isActive || scope == null) return;
    pending.cancel();
    await _writeInput(scope, _input);
  }

  /// Forces the current figures to the server now, for callers that need the
  /// write to have landed (such as leaving the screen).
  Future<void> flushInput() => _flushPendingSave();

  void setExchangeRate(double value) {
    _input = _input.copyWith(exchangeRate: PayrollCalculator.sanitize(value));
    notifyListeners();
    _saveInput();
  }

  void setSalaryPoolUsd(double value) {
    _input = _input.copyWith(salaryPoolUsd: PayrollCalculator.sanitize(value));
    notifyListeners();
    _saveInput();
  }

  void setTotalUnclearedHours(double value) {
    _input = _input.copyWith(
      totalUnclearedHours: PayrollCalculator.sanitize(value),
    );
    notifyListeners();
    _saveInput();
  }

  void setDeductionFee(double value) {
    _input = _input.copyWith(deductionFee: PayrollCalculator.sanitize(value));
    notifyListeners();
    _saveInput();
  }

  void setMode(DistributionMode mode) {
    _input = _input.copyWith(mode: mode);
    notifyListeners();
    _saveInput();
  }

  /// Switches how the distributable pot is derived. Everything downstream
  /// recomputes on the next build — no recalculate step.
  void setCalculationMode(PayrollCalculationMode mode) {
    _input = _input.copyWith(calculationMode: mode);
    notifyListeners();
    _saveInput();
  }

  /// Wipes this run's payroll figures back to defaults so the admin can start
  /// over. Table view state (search, sort, page) is reset too. Other runs are
  /// untouched — each project period keeps its own saved figures.
  void clearInputs() {
    final scope = _inputScope;
    _saveDebounce?.cancel();
    _input = const PayrollInput();
    _search = '';
    _page = 0;
    _inputVersion++;
    notifyListeners();

    if (scope == null) return;
    _setSaveState(PayrollSaveState.saving);
    _db
        .clearPayrollInputFor(scope)
        .then((_) {
          if (_inputScope == scope) _setSaveState(PayrollSaveState.saved);
        })
        .catchError((_) {
          if (_inputScope == scope) _setSaveState(PayrollSaveState.failed);
        });
  }

  // ── Lost-hour exclusions ──────────────────────────────────────────────────

  bool isExcludedFromLostHours(String workerId) =>
      _input.excludedWorkerIds.contains(workerId);

  /// Takes [workerId] out of the proportional split, or puts them back.
  void setExcludedFromLostHours(String workerId, bool excluded) {
    final next = [..._input.excludedWorkerIds]..remove(workerId);
    if (excluded) next.add(workerId);
    _input = _input.copyWith(excludedWorkerIds: next);
    notifyListeners();
    _saveInput();
  }

  // ── Lost hours by account ──────────────────────────────────────────────────

  /// Which accounts for [workerId] are marked 'Remove from lost hours'.
  List<String> removedAccountsFor(String workerId) =>
      _input.removedAccounts[workerId] ?? const [];

  /// Legacy alias.
  List<String> basisAccountsFor(String workerId) =>
      removedAccountsFor(workerId);

  void setAccountRemovedFromLostHours(
    String workerId,
    String account,
    bool removed,
  ) {
    final current = [..._input.removedAccounts[workerId] ?? const <String>[]]
      ..remove(account);
    if (removed) current.add(account);

    final next = {..._input.removedAccounts};
    if (current.isEmpty) {
      next.remove(workerId);
    } else {
      next[workerId] = current;
    }

    _input = _input.copyWith(removedAccounts: next);
    notifyListeners();
    _saveInput();
  }

  void setBasisAccount(String workerId, String account, bool selected) =>
      setAccountRemovedFromLostHours(workerId, account, selected);

  void clearBasisAccounts(String workerId) {
    if (!_input.removedAccounts.containsKey(workerId)) return;
    final next = {..._input.removedAccounts}..remove(workerId);
    _input = _input.copyWith(removedAccounts: next);
    notifyListeners();
    _saveInput();
  }

  // ── Fixed deductions ──────────────────────────────────────────────────────

  /// Swaps in a whole new set of fixed deductions in one write.
  ///
  /// Used by the per-account lost-hours card, which edits one worker's one
  /// account at a time — going through [updateFixedDeduction]'s index-based
  /// API there would mean tracking which list index belongs to which
  /// (worker, account) pair for no benefit.
  void replaceFixedDeductions(List<FixedDeduction> deductions) {
    _input = _input.copyWith(fixedDeductions: deductions);
    notifyListeners();
    _saveInput();
  }

  void addFixedDeduction([FixedDeduction? deduction]) {
    _input = _input.copyWith(
      fixedDeductions: [
        ..._input.fixedDeductions,
        deduction ??
            const FixedDeduction(workerId: '', workerName: '', hours: 0),
      ],
    );
    notifyListeners();
    _saveInput();
  }

  void updateFixedDeduction(int index, FixedDeduction deduction) {
    if (index < 0 || index >= _input.fixedDeductions.length) return;
    final next = [..._input.fixedDeductions];
    next[index] = deduction;
    _input = _input.copyWith(fixedDeductions: next);
    notifyListeners();
    _saveInput();
  }

  void removeFixedDeduction(int index) {
    if (index < 0 || index >= _input.fixedDeductions.length) return;
    final next = [..._input.fixedDeductions]..removeAt(index);
    _input = _input.copyWith(fixedDeductions: next);
    notifyListeners();
    _saveInput();
  }

  // ── Table view state ──────────────────────────────────────────────────────
  String _search = '';
  PayrollSortColumn _sortColumn = PayrollSortColumn.salary;
  bool _sortAscending = false;
  int _rowsPerPage = 10;
  int _page = 0;

  String get search => _search;
  PayrollSortColumn get sortColumn => _sortColumn;
  bool get sortAscending => _sortAscending;
  int get rowsPerPage => _rowsPerPage;
  int get page => _page;

  void setSearch(String value) {
    _search = value;
    _page = 0;
    notifyListeners();
  }

  void sortBy(PayrollSortColumn column) {
    if (_sortColumn == column) {
      _sortAscending = !_sortAscending;
    } else {
      _sortColumn = column;
      // Text reads best A→Z; numbers read best highest-first.
      _sortAscending = const {
        PayrollSortColumn.employee,
        PayrollSortColumn.accountName,
        PayrollSortColumn.accountNumber,
        PayrollSortColumn.bankName,
      }.contains(column);
    }
    _page = 0;
    notifyListeners();
  }

  void setRowsPerPage(int value) {
    _rowsPerPage = value <= 0 ? 10 : value;
    _page = 0;
    notifyListeners();
  }

  void setPage(int value) {
    _page = value < 0 ? 0 : value;
    notifyListeners();
  }

  // ── Column visibility ─────────────────────────────────────────────────────

  /// The employee column identifies the row, so it is never hideable.
  static const PayrollSortColumn pinnedColumn = PayrollSortColumn.employee;

  /// Shown by default: the payroll maths. Bank details are opt-in so the table
  /// stays readable until the admin actually needs them for payment.
  static const Set<PayrollSortColumn> defaultVisibleColumns = {
    PayrollSortColumn.employee,
    PayrollSortColumn.actualHours,
    PayrollSortColumn.fixedLostHours,
    PayrollSortColumn.allocatedLostHours,
    PayrollSortColumn.totalLostHours,
    PayrollSortColumn.netHours,
    PayrollSortColumn.salary,
    PayrollSortColumn.deductionFee,
    PayrollSortColumn.netPayable,
    PayrollSortColumn.paymentStatus,
  };

  static const String _visibleColumnsPrefsKey = 'payroll_visible_columns';

  Set<PayrollSortColumn> _visibleColumns = {...defaultVisibleColumns};
  Set<PayrollSortColumn> get visibleColumns =>
      Set.unmodifiable(_visibleColumns);

  bool isColumnVisible(PayrollSortColumn column) =>
      column == pinnedColumn || _visibleColumns.contains(column);

  /// Restores the admin's saved column choices. Safe to call more than once.
  Future<void> loadColumnPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_visibleColumnsPrefsKey);
      if (saved == null) return;

      final byName = {for (final c in PayrollSortColumn.values) c.name: c};
      final restored = saved.map((name) => byName[name]).nonNulls.toSet();

      // Ignore an empty/corrupt list rather than rendering a table with no
      // columns at all.
      if (restored.isEmpty) return;
      _visibleColumns = {...restored, pinnedColumn};
      notifyListeners();
    } catch (_) {
      // Preferences are a convenience — never block the table on them.
    }
  }

  Future<void> setVisibleColumns(Set<PayrollSortColumn> columns) async {
    _visibleColumns = {...columns, pinnedColumn};
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _visibleColumnsPrefsKey,
        _visibleColumns.map((c) => c.name).toList(),
      );
    } catch (_) {
      // Non-fatal: the choice still applies for this session.
    }
  }

  // ── Calculation ───────────────────────────────────────────────────────────

  /// Runs the payroll maths against the supplied timesheet hours.
  ///
  /// Pure with respect to this provider — safe to call during build.
  PayrollCalculationResult calculateFor(List<PayrollEmployeeInput> employees) {
    return PayrollCalculator.calculate(
      employees: employees,
      input: _input,
      statuses: {
        for (final id in _paidWorkerIds) id: PayrollPaymentStatus.paid,
      },
    );
  }

  // ── Payment tracking ──────────────────────────────────────────────────────
  // Which workers the admin has marked paid for the week on screen. Held in
  // Firestore per week so it survives reloads and is shared between admins.
  Set<String> _paidWorkerIds = {};
  PayrollScope? _statusScope;
  StreamSubscription<Set<String>>? _paidSubscription;

  /// The run payment tracking is currently pointed at, set by
  /// [watchPaymentStatusFor]. Null until the screen has picked one.
  PayrollScope? get currentScope => _statusScope;

  /// The period id of the current run, for callers that only need the key.
  String? get currentWeekId => _statusScope?.periodId;

  bool isPaid(String workerId) => _paidWorkerIds.contains(workerId);

  int get paidCount => _paidWorkerIds.length;

  /// Points payment tracking at [scope]. Safe to call on every build — it
  /// only re-subscribes when the run actually changes.
  void watchPaymentStatusFor(PayrollScope scope) {
    if (_statusScope == scope) return;
    _statusScope = scope;
    _paidWorkerIds = {};

    _paidSubscription?.cancel();
    _paidSubscription = _db.streamPaidWorkerIds(scope).listen((ids) {
      _paidWorkerIds = ids;
      notifyListeners();
    }, onError: (_) {});
  }

  /// Confirms payment for one worker's row: records the payment detail and
  /// issues the paystub in one step, since a "paid" status without a paystub
  /// to show for it is not actually useful to the worker.
  ///
  /// Refuses up front — before writing anything — if the company profile or
  /// the worker's own employment/bank details are incomplete, since a
  /// paystub generated from a half-filled snapshot would be wrong forever
  /// (snapshots are immutable by design).
  Future<String?> markPaid({
    required PayrollEmployeeResult row,
    required PayrollSummary summary,
    required WorkerModel worker,
    required PaymentMethod paymentMethod,
    required DateTime paymentDate,
    String referenceNumber = '',
    String notes = '',
    String paidBy = 'Administrator',
  }) async {
    final scope = _statusScope;
    if (scope == null) return 'No payroll run selected.';

    if (!worker.hasEmploymentProfile) {
      return '${row.workerName} has not completed their employment profile '
          'yet, a paystub cannot be issued until they do.';
    }
    if (!worker.hasBankDetails) {
      return '${row.workerName} has no bank account on file.';
    }

    CompanyProfileModel company;
    try {
      company = await _db.getCompanyProfile();
    } catch (e) {
      return 'Could not load the company profile: $e';
    }
    if (!company.isComplete) {
      return 'Company profile is incomplete (${company.missingFields.join(', ')}). '
          'Fill it in from Settings before issuing paystubs.';
    }

    _paidWorkerIds = {..._paidWorkerIds, worker.workerId};
    notifyListeners();

    final record = PaymentRecordModel(
      workerId: worker.workerId,
      weekId: scope.periodId,
      projectId: scope.projectId,
      status: PayrollPaymentStatus.paid,
      paymentDate: paymentDate,
      paymentMethod: paymentMethod,
      referenceNumber: referenceNumber.trim(),
      notes: notes.trim(),
      paidBy: paidBy,
      paidAt: DateTime.now(),
    );

    try {
      await _db.setPaymentRecord(scope, record);
      await _savePaystubFor(
        scope: scope,
        row: row,
        summary: summary,
        worker: worker,
        company: company,
        payment: record,
        generatedBy: paidBy,
      );
      return null;
    } catch (e) {
      _paidWorkerIds = {..._paidWorkerIds}..remove(worker.workerId);
      notifyListeners();
      return 'Could not confirm payment: $e';
    }
  }

  /// Marks multiple worker rows as paid in batch and issues paystubs for all.
  Future<String?> markMultiplePaid({
    required List<PayrollEmployeeResult> rows,
    required PayrollSummary summary,
    required List<WorkerModel> workers,
    required PaymentMethod paymentMethod,
    required DateTime paymentDate,
    String referenceNumber = '',
    String notes = '',
    String paidBy = 'Administrator',
  }) async {
    if (_statusScope == null) return 'No payroll run selected.';

    final workerMap = {for (final w in workers) w.workerId: w};
    int processedCount = 0;
    String? lastError;

    for (final row in rows) {
      final worker = workerMap[row.workerId];
      if (worker == null) continue;

      final err = await markPaid(
        row: row,
        summary: summary,
        worker: worker,
        paymentMethod: paymentMethod,
        paymentDate: paymentDate,
        referenceNumber: referenceNumber,
        notes: notes,
        paidBy: paidBy,
      );
      if (err == null) {
        processedCount++;
      } else {
        lastError = err;
      }
    }

    if (processedCount > 0) return null;
    return lastError ?? 'No payments could be processed.';
  }

  Future<void> _savePaystubFor({
    required PayrollScope scope,
    required PayrollEmployeeResult row,
    required PayrollSummary summary,
    required WorkerModel worker,
    required CompanyProfileModel company,
    required PaymentRecordModel payment,
    required String generatedBy,
  }) async {
    final payrollSnapshot = PaystubPayrollSnapshot.fromResult(
      row: row,
      summary: summary,
    );

    final payDate = payment.paymentDate ?? DateTime.now();
    final ytd = await _ytdThrough(
      workerId: worker.workerId,
      weekId: scope.periodId,
      payDate: payDate,
      current: payrollSnapshot,
    );

    await _db.savePaystub(
      PaystubModel(
        paystubId: '',
        payrollId: scope.storageKey,
        weekId: scope.periodId,
        projectId: scope.projectId,
        projectName: scope.projectName,
        // Stored so the payslip states the stretch it actually paid for. A
        // fortnight printed as a week would understate the work behind it.
        periodWeeks: scope.period.weeks,
        workerId: worker.workerId,
        generatedAt: DateTime.now(),
        generatedBy: generatedBy,
        companySnapshot: company,
        employeeSnapshot: PaystubEmployeeSnapshot.fromWorker(worker),
        payrollSnapshot: payrollSnapshot,
        ytdSnapshot: ytd,
        paymentSnapshot: payment,
      ),
    );
  }

  /// Year-to-date totals for this worker up to and including [current].
  ///
  /// Any paystub already issued for the *same week* is excluded: reissuing a
  /// payslip must not make the year's totals count that week's money twice.
  /// A failed lookup degrades to this period's own figures rather than
  /// blocking the payment — a payslip with a conservative YTD is far better
  /// than a payment that could not be confirmed.
  Future<PaystubYtdSnapshot> _ytdThrough({
    required String workerId,
    required String weekId,
    required DateTime payDate,
    required PaystubPayrollSnapshot current,
  }) async {
    try {
      final earlier = await _db.getWorkerPaystubsInYear(workerId, payDate.year);
      return PaystubYtdSnapshot.accumulate(
        previous: earlier
            .where((p) => p.weekId != weekId)
            .map((p) => p.payrollSnapshot),
        current: current,
      );
    } catch (_) {
      return PaystubYtdSnapshot.accumulate(
        previous: const [],
        current: current,
      );
    }
  }

  /// Regenerates a fresh paystub for a worker already marked paid this week,
  /// using the payment detail already on file (no re-asking the admin for
  /// it). Used when the admin needs a fresh copy — e.g. after the company
  /// profile changes, or the original download failed.
  Future<String?> regeneratePaystub({
    required PayrollEmployeeResult row,
    required PayrollSummary summary,
    required WorkerModel worker,
  }) async {
    final scope = _statusScope;
    if (scope == null) return 'No payroll run selected.';

    final record = await _db.getPaymentRecord(scope, worker.workerId);
    if (record == null || !record.status.isPaid) {
      return '${row.workerName} has not been marked paid for this period.';
    }

    CompanyProfileModel company;
    try {
      company = await _db.getCompanyProfile();
    } catch (e) {
      return 'Could not load the company profile: $e';
    }

    try {
      await _savePaystubFor(
        scope: scope,
        row: row,
        summary: summary,
        worker: worker,
        company: company,
        payment: record,
        generatedBy: 'Administrator',
      );
      return null;
    } catch (e) {
      return 'Could not regenerate paystub: $e';
    }
  }

  /// Reverts a row to unpaid. Any paystub already issued is left untouched —
  /// paystubs are a historical record, not a live reflection of status.
  Future<String?> markUnpaid(String workerId) async {
    final scope = _statusScope;
    if (scope == null) return 'No payroll run selected.';

    _paidWorkerIds = {..._paidWorkerIds}..remove(workerId);
    notifyListeners();

    try {
      await _db.setPaymentRecord(
        scope,
        PaymentRecordModel(
          workerId: workerId,
          weekId: scope.periodId,
          projectId: scope.projectId,
          status: PayrollPaymentStatus.pending,
        ),
      );
      return null;
    } catch (e) {
      _paidWorkerIds = {..._paidWorkerIds, workerId};
      notifyListeners();
      return 'Could not update payment status: $e';
    }
  }

  /// Applies the search filter, then sorting.
  /// Pagination is applied separately so totals can reflect the full filter.
  List<PayrollEmployeeResult> applyFilters(List<PayrollEmployeeResult> rows) {
    final query = _search.trim().toLowerCase();

    final filtered = rows.where((row) {
      if (query.isNotEmpty) {
        final haystack = [
          row.workerName,
          row.accountName,
          row.accountNumber,
          row.bankName,
        ].join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();

    int compare(PayrollEmployeeResult a, PayrollEmployeeResult b) {
      final result = switch (_sortColumn) {
        PayrollSortColumn.employee => a.workerName.toLowerCase().compareTo(
          b.workerName.toLowerCase(),
        ),
        PayrollSortColumn.accountName => a.accountName.toLowerCase().compareTo(
          b.accountName.toLowerCase(),
        ),
        PayrollSortColumn.accountNumber => a.accountNumber.compareTo(
          b.accountNumber,
        ),
        PayrollSortColumn.bankName => a.bankName.toLowerCase().compareTo(
          b.bankName.toLowerCase(),
        ),
        PayrollSortColumn.actualHours => a.actualHours.compareTo(b.actualHours),
        PayrollSortColumn.fixedLostHours => a.fixedLostHours.compareTo(
          b.fixedLostHours,
        ),
        PayrollSortColumn.allocatedLostHours => a.allocatedLostHours.compareTo(
          b.allocatedLostHours,
        ),
        PayrollSortColumn.totalLostHours => a.totalLostHours.compareTo(
          b.totalLostHours,
        ),
        PayrollSortColumn.netHours => a.netHours.compareTo(b.netHours),
        PayrollSortColumn.salary => a.salary.compareTo(b.salary),
        PayrollSortColumn.deductionFee => a.deductionFee.compareTo(
          b.deductionFee,
        ),
        PayrollSortColumn.netPayable => a.netPayable.compareTo(b.netPayable),
        // Groups unpaid together so outstanding payments surface first.
        PayrollSortColumn.paymentStatus =>
          (a.paymentStatus.isPaid ? 1 : 0).compareTo(
            b.paymentStatus.isPaid ? 1 : 0,
          ),
      };
      return _sortAscending ? result : -result;
    }

    filtered.sort(compare);
    return filtered;
  }

  /// The slice of [rows] visible on the current page.
  List<PayrollEmployeeResult> paginate(List<PayrollEmployeeResult> rows) {
    if (rows.isEmpty) return const [];
    final start = (_page * _rowsPerPage).clamp(0, rows.length);
    final end = (start + _rowsPerPage).clamp(0, rows.length);
    return rows.sublist(start, end);
  }

  int pageCount(int totalRows) {
    if (totalRows <= 0) return 1;
    return ((totalRows - 1) ~/ _rowsPerPage) + 1;
  }

  String? _lastError;
  String? get lastError => _lastError;

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  @override
  void dispose() {
    // Flush before tearing down, so closing the screen mid-edit still lands
    // the last change rather than discarding it with the timer.
    final pending = _saveDebounce;
    final scope = _inputScope;
    if (pending != null && pending.isActive && scope != null) {
      pending.cancel();
      _writeInput(scope, _input);
    }
    _saveDebounce?.cancel();
    _paidSubscription?.cancel();
    _companySubscription?.cancel();
    _inputSubscription?.cancel();
    super.dispose();
  }
}

/// Turns a raw caught error into something worth showing an admin.
///
/// A raw exception's `toString()` can be a wall of interop noise — in
/// practice, a `TypeError` leaking out of the Firestore web SDK's transport
/// layer when its connection times out — that tells the admin nothing
/// actionable. Anything that looks like a timeout or a dropped connection is
/// reported as exactly that; anything else still shows the original detail,
/// since an unrecognised error is more useful shown than hidden.
String _friendlyError(Object e) {
  final text = e.toString();
  final looksLikeTransportFailure =
      text.contains('TimeoutException') ||
      text.contains('JavaScriptObject') ||
      text.contains('SocketException');
  if (looksLikeTransportFailure) {
    return 'The connection to the server timed out. Check your internet '
        'connection and try again — the payroll was not saved.';
  }
  return 'Failed to save payroll: $text';
}
