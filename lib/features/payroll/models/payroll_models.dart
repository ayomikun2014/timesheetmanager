/// Immutable domain models for the Payroll Distribution feature.
///
/// These are deliberately free of Flutter and Firebase imports so the
/// calculation layer that consumes them stays pure and fast to unit-test.
library;

/// How uncleared (lost) hours are shared out across employees.
enum DistributionMode {
  /// Every lost hour is spread across employees in proportion to the hours
  /// they actually worked. Fixed deductions are ignored.
  proportional('Proportional'),

  /// Fixed deductions are taken off first, then whatever uncleared hours
  /// remain are spread proportionally. This is the default.
  mixed('Mixed');

  final String label;
  const DistributionMode(this.label);

  static DistributionMode fromString(String value) {
    return DistributionMode.values.firstWhere(
      (e) => e.name == value || e.label.toLowerCase() == value.toLowerCase(),
      orElse: () => DistributionMode.mixed,
    );
  }
}

/// How the money available for distribution is arrived at.
///
/// This is the *only* thing the two modes change — deductions, net hours,
/// salary shares and the exact-reconciliation guarantee are identical either
/// way. See [PayrollCalculator] for where the branch happens.
enum PayrollCalculationMode {
  /// The admin's pool is paid out in full. Lost hours reduce an employee's
  /// share of it but never the pot itself.
  fixedSalaryPool('Fixed Salary Pool'),

  /// The admin's figure covers all scheduled hours, so lost hours are worth
  /// real money and come off the top before anything is shared out.
  totalAmount('Total Amount (Deduct Lost Hours Value)');

  final String label;
  const PayrollCalculationMode(this.label);

  /// Payrolls saved before this setting existed used the fixed-pool rules,
  /// so anything unrecognised must resolve to that to stay faithful to how
  /// they were originally calculated.
  static PayrollCalculationMode fromString(String? value) {
    if (value == null) return PayrollCalculationMode.fixedSalaryPool;
    return PayrollCalculationMode.values.firstWhere(
      (e) => e.name == value || e.label.toLowerCase() == value.toLowerCase(),
      orElse: () => PayrollCalculationMode.fixedSalaryPool,
    );
  }
}

/// The state of an employee's payment for a payroll run. Admin-tracked only —
/// nothing in the calculation depends on it.
enum PayrollPaymentStatus {
  pending('Pending'),
  processing('Processing'),
  paid('Paid'),
  partiallyPaid('Partially Paid'),
  cancelled('Cancelled');

  final String label;
  const PayrollPaymentStatus(this.label);

  /// Only a full [paid] status counts — paystub generation and "paid" totals
  /// gate on this, not on [partiallyPaid] or [processing].
  bool get isPaid => this == PayrollPaymentStatus.paid;

  /// Snapshots saved before this workflow existed used a two-value enum
  /// ('unpaid'/'paid'); 'unpaid' has no equivalent name any more, so it's
  /// mapped explicitly. Anything else unrecognised reads as pending.
  static PayrollPaymentStatus fromString(String value) {
    if (value == 'unpaid') return PayrollPaymentStatus.pending;
    return PayrollPaymentStatus.values.firstWhere(
      (e) => e.name == value || e.label.toLowerCase() == value.toLowerCase(),
      orElse: () => PayrollPaymentStatus.pending,
    );
  }
}

/// A manually entered deduction applied to one employee before any
/// proportional distribution happens.
class FixedDeduction {
  final String workerId;
  final String workerName;
  final double hours;

  /// Which of the worker's accounts these hours came off.
  ///
  /// Empty means the entry applies to the worker as a whole — how every
  /// deduction behaved before hours were tracked per account, so saved weeks
  /// keep calculating exactly as they did.
  final String account;

  const FixedDeduction({
    required this.workerId,
    required this.workerName,
    required this.hours,
    this.account = '',
  });

  FixedDeduction copyWith({
    String? account,
    String? workerId,
    String? workerName,
    double? hours,
  }) {
    return FixedDeduction(
      workerId: workerId ?? this.workerId,
      workerName: workerName ?? this.workerName,
      hours: hours ?? this.hours,
      account: account ?? this.account,
    );
  }

  Map<String, dynamic> toMap() => {
    'workerId': workerId,
    'workerName': workerName,
    'hours': hours,
    'account': account,
  };

  factory FixedDeduction.fromMap(Map<String, dynamic> map) {
    return FixedDeduction(
      workerId: map['workerId'] as String? ?? '',
      workerName: map['workerName'] as String? ?? '',
      hours: (map['hours'] as num?)?.toDouble() ?? 0.0,
      account: map['account'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FixedDeduction &&
      other.workerId == workerId &&
      other.workerName == workerName &&
      other.hours == hours &&
      other.account == account;

  @override
  int get hashCode => Object.hash(workerId, workerName, hours, account);
}

/// One employee's timesheet-derived input to a payroll run.
///
/// [actualHours] comes from existing approved submissions — payroll never
/// stores its own copy of worked hours.
class PayrollEmployeeInput {
  final String workerId;
  final String workerName;
  final double actualHours;

  /// Payment details supplied by the worker. Empty when they haven't filled
  /// them in yet.
  final String accountName;
  final String accountNumber;
  final String bankName;

  /// Hours worked on each account this week, keyed by account name.
  ///
  /// [actualHours] is the total of these. Kept alongside rather than derived
  /// so a worker with no per-account breakdown still calculates.
  final Map<String, double> accountHours;

  const PayrollEmployeeInput({
    required this.workerId,
    required this.workerName,
    required this.actualHours,
    this.accountName = '',
    this.accountNumber = '',
    this.bankName = '',
    this.accountHours = const {},
  });

  /// Hours on accounts eligible for lost hours calculation (actual hours minus hours on accounts marked 'Remove from lost hours').
  double eligibleHours(Iterable<String>? removedAccounts) {
    if (removedAccounts == null || removedAccounts.isEmpty) return actualHours;
    if (accountHours.isEmpty) return actualHours;
    var total = actualHours;
    for (final account in removedAccounts) {
      total -= (accountHours[account] ?? 0.0);
    }
    return total < 0 ? 0.0 : total;
  }

  /// Hours on the accounts named in [accounts], or [actualHours] when no
  /// selection has been made or the breakdown is unavailable.
  double hoursOnAccounts(Iterable<String>? accounts) {
    if (accounts == null || accounts.isEmpty) return actualHours;
    if (accountHours.isEmpty) return actualHours;
    var total = 0.0;
    for (final account in accounts) {
      total += accountHours[account] ?? 0.0;
    }
    return total;
  }
}

/// Everything the admin controls for a payroll run.
class PayrollInput {
  final double exchangeRate;
  final double salaryPoolUsd;
  final double totalUnclearedHours;
  final DistributionMode mode;
  final PayrollCalculationMode calculationMode;

  final List<FixedDeduction> fixedDeductions;
  final double deductionFee;

  /// Workers taken out of the proportional split entirely.
  final List<String> excludedWorkerIds;

  /// Per worker, which of their accounts are removed from lost hours calculation.
  final Map<String, List<String>> removedAccounts;

  /// Alias for backward compatibility.
  Map<String, List<String>> get basisAccounts => removedAccounts;

  const PayrollInput({
    this.exchangeRate = 0.0,
    this.salaryPoolUsd = 0.0,
    this.totalUnclearedHours = 0.0,
    this.mode = DistributionMode.mixed,
    this.calculationMode = PayrollCalculationMode.fixedSalaryPool,
    this.fixedDeductions = const [],
    this.deductionFee = 500.0,
    this.excludedWorkerIds = const [],
    this.removedAccounts = const {},
  });

  static bool _sameStrings(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameBasis(
    Map<String, List<String>> a,
    Map<String, List<String>> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || !_sameStrings(entry.value, other)) return false;
    }
    return true;
  }

  static bool _sameDeductions(List<FixedDeduction> a, List<FixedDeduction> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is PayrollInput &&
      other.exchangeRate == exchangeRate &&
      other.salaryPoolUsd == salaryPoolUsd &&
      other.totalUnclearedHours == totalUnclearedHours &&
      other.mode == mode &&
      other.calculationMode == calculationMode &&
      other.deductionFee == deductionFee &&
      _sameDeductions(other.fixedDeductions, fixedDeductions) &&
      _sameStrings(other.excludedWorkerIds, excludedWorkerIds) &&
      _sameBasis(other.removedAccounts, removedAccounts);

  @override
  int get hashCode => Object.hash(
    exchangeRate,
    salaryPoolUsd,
    totalUnclearedHours,
    mode,
    calculationMode,
    deductionFee,
    Object.hashAll(fixedDeductions),
    Object.hashAll(excludedWorkerIds),
    Object.hashAll(
      removedAccounts.entries.map(
        (e) => Object.hash(e.key, Object.hashAll(e.value)),
      ),
    ),
  );

  double get salaryPoolNgn {
    final raw = salaryPoolUsd * exchangeRate;
    if (raw.isNaN || raw.isInfinite || raw < 0) return 0.0;
    return (raw * 100).roundToDouble() / 100;
  }

  PayrollInput copyWith({
    double? exchangeRate,
    double? salaryPoolUsd,
    double? totalUnclearedHours,
    DistributionMode? mode,
    PayrollCalculationMode? calculationMode,
    List<FixedDeduction>? fixedDeductions,
    double? deductionFee,
    List<String>? excludedWorkerIds,
    Map<String, List<String>>? removedAccounts,
    Map<String, List<String>>? basisAccounts,
  }) {
    return PayrollInput(
      exchangeRate: exchangeRate ?? this.exchangeRate,
      salaryPoolUsd: salaryPoolUsd ?? this.salaryPoolUsd,
      totalUnclearedHours: totalUnclearedHours ?? this.totalUnclearedHours,
      mode: mode ?? this.mode,
      calculationMode: calculationMode ?? this.calculationMode,
      fixedDeductions: fixedDeductions ?? this.fixedDeductions,
      deductionFee: deductionFee ?? this.deductionFee,
      excludedWorkerIds: excludedWorkerIds ?? this.excludedWorkerIds,
      removedAccounts: removedAccounts ?? basisAccounts ?? this.removedAccounts,
    );
  }

  Map<String, dynamic> toMap() => {
    'exchangeRate': exchangeRate,
    'salaryPoolUsd': salaryPoolUsd,
    'salaryPoolNgn': salaryPoolNgn,
    'totalUnclearedHours': totalUnclearedHours,
    'mode': mode.name,
    'calculationMode': calculationMode.name,
    'fixedDeductions': fixedDeductions.map((d) => d.toMap()).toList(),
    'deductionFee': deductionFee,
    'excludedWorkerIds': excludedWorkerIds,
    'removedAccounts': removedAccounts,
    'basisAccounts': removedAccounts,
  };

  factory PayrollInput.fromMap(Map<String, dynamic> map) {
    final mapAccounts =
        ((map['removedAccounts'] ?? map['basisAccounts'] as Map?) ?? {}).map(
          (key, value) => MapEntry(
            key.toString(),
            ((value as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
          ),
        );

    return PayrollInput(
      exchangeRate: (map['exchangeRate'] as num?)?.toDouble() ?? 0.0,
      salaryPoolUsd: (map['salaryPoolUsd'] as num?)?.toDouble() ?? 0.0,
      totalUnclearedHours:
          (map['totalUnclearedHours'] as num?)?.toDouble() ?? 0.0,
      mode: DistributionMode.fromString(map['mode'] as String? ?? 'mixed'),
      calculationMode: PayrollCalculationMode.fromString(
        map['calculationMode'] as String?,
      ),
      fixedDeductions: ((map['fixedDeductions'] as List<dynamic>?) ?? [])
          .map((e) => FixedDeduction.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      deductionFee: (map['deductionFee'] as num?)?.toDouble() ?? 500.0,
      excludedWorkerIds: ((map['excludedWorkerIds'] as List<dynamic>?) ?? [])
          .map((e) => e.toString())
          .toList(),
      removedAccounts: Map<String, List<String>>.from(mapAccounts),
    );
  }
}

/// A single computed payroll row. Every numeric field carries full precision;
/// only [salary] is pre-rounded to kobo because it participates in the
/// exact-total guarantee.
class PayrollEmployeeResult {
  final String workerId;
  final String workerName;
  final double actualHours;
  final double fixedLostHours;
  final double allocatedLostHours;
  final double totalLostHours;
  final double netHours;

  /// Exact Naira amount, already rounded to 2dp. The sum of these across all
  /// rows is guaranteed to equal the salary pool.
  final double salary;

  /// Fixed deduction fee (default 500 NGN) subtracted from gross salary.
  final double deductionFee;

  double get netPayable => (salary - deductionFee).clamp(0.0, double.infinity);

  final PayrollPaymentStatus paymentStatus;
  final String remarks;

  /// Payment details carried through from the worker's profile so the admin
  /// can pay from the payroll table directly.
  final String accountName;
  final String accountNumber;
  final String bankName;

  const PayrollEmployeeResult({
    required this.workerId,
    required this.workerName,
    required this.actualHours,
    required this.fixedLostHours,
    required this.allocatedLostHours,
    required this.totalLostHours,
    required this.netHours,
    required this.salary,
    this.deductionFee = 500.0,
    this.paymentStatus = PayrollPaymentStatus.pending,
    this.remarks = '',
    this.accountName = '',
    this.accountNumber = '',
    this.bankName = '',
  });

  PayrollEmployeeResult copyWith({
    PayrollPaymentStatus? paymentStatus,
    String? remarks,
    double? deductionFee,
  }) {
    return PayrollEmployeeResult(
      workerId: workerId,
      workerName: workerName,
      actualHours: actualHours,
      fixedLostHours: fixedLostHours,
      allocatedLostHours: allocatedLostHours,
      totalLostHours: totalLostHours,
      netHours: netHours,
      salary: salary,
      deductionFee: deductionFee ?? this.deductionFee,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      remarks: remarks ?? this.remarks,
      accountName: accountName,
      accountNumber: accountNumber,
      bankName: bankName,
    );
  }

  Map<String, dynamic> toMap() => {
    'workerId': workerId,
    'workerName': workerName,
    'actualHours': actualHours,
    'fixedLostHours': fixedLostHours,
    'allocatedLostHours': allocatedLostHours,
    'totalLostHours': totalLostHours,
    'netHours': netHours,
    'salary': salary,
    'deductionFee': deductionFee,
    'netPayable': netPayable,
    'paymentStatus': paymentStatus.name,
    'remarks': remarks,
    'accountName': accountName,
    'accountNumber': accountNumber,
    'bankName': bankName,
  };

  factory PayrollEmployeeResult.fromMap(Map<String, dynamic> map) {
    return PayrollEmployeeResult(
      workerId: map['workerId'] as String? ?? '',
      workerName: map['workerName'] as String? ?? '',
      actualHours: (map['actualHours'] as num?)?.toDouble() ?? 0.0,
      fixedLostHours: (map['fixedLostHours'] as num?)?.toDouble() ?? 0.0,
      allocatedLostHours:
          (map['allocatedLostHours'] as num?)?.toDouble() ?? 0.0,
      totalLostHours: (map['totalLostHours'] as num?)?.toDouble() ?? 0.0,
      netHours: (map['netHours'] as num?)?.toDouble() ?? 0.0,
      salary: (map['salary'] as num?)?.toDouble() ?? 0.0,
      deductionFee: (map['deductionFee'] as num?)?.toDouble() ?? 500.0,
      paymentStatus: PayrollPaymentStatus.fromString(
        map['paymentStatus'] as String? ?? 'pending',
      ),
      remarks: map['remarks'] as String? ?? '',
      accountName: map['accountName'] as String? ?? '',
      accountNumber: map['accountNumber'] as String? ?? '',
      bankName: map['bankName'] as String? ?? '',
    );
  }
}

/// Aggregate totals for a payroll run.
class PayrollSummary {
  final int totalWorkers;
  final double totalActualHours;
  final double totalFixedLostHours;
  final double remainingLostHours;
  final double totalLostHours;
  final double totalNetHours;
  final double salaryPoolUsd;
  final double exchangeRate;
  final double salaryPoolNgn;
  final double totalAllocatedSalary;

  /// Which rules produced [payrollPoolNgn].
  final PayrollCalculationMode calculationMode;

  /// What one hour of the headline amount is worth. Only meaningful in
  /// [PayrollCalculationMode.totalAmount]; zero otherwise.
  final double hourlyValue;

  /// Money withheld because of lost hours ([hourlyValue] × total lost hours).
  /// Always zero in fixed-pool mode, where lost hours cost nothing overall.
  final double lostHourValue;

  /// The pot actually shared out, and what [totalAllocatedSalary] must equal.
  /// Same as [salaryPoolNgn] in fixed-pool mode.
  final double payrollPoolNgn;

  const PayrollSummary({
    required this.totalWorkers,
    required this.totalActualHours,
    required this.totalFixedLostHours,
    required this.remainingLostHours,
    required this.totalLostHours,
    required this.totalNetHours,
    required this.salaryPoolUsd,
    required this.exchangeRate,
    required this.salaryPoolNgn,
    required this.totalAllocatedSalary,
    this.calculationMode = PayrollCalculationMode.fixedSalaryPool,
    this.hourlyValue = 0.0,
    this.lostHourValue = 0.0,
    double? payrollPoolNgn,
  }) : payrollPoolNgn = payrollPoolNgn ?? salaryPoolNgn;

  /// Convenience for the many places that render mode-dependent money.
  bool get isTotalAmountMode =>
      calculationMode == PayrollCalculationMode.totalAmount;

  static const PayrollSummary empty = PayrollSummary(
    totalWorkers: 0,
    totalActualHours: 0,
    totalFixedLostHours: 0,
    remainingLostHours: 0,
    totalLostHours: 0,
    totalNetHours: 0,
    salaryPoolUsd: 0,
    exchangeRate: 0,
    salaryPoolNgn: 0,
    totalAllocatedSalary: 0,
  );

  Map<String, dynamic> toMap() => {
    'totalWorkers': totalWorkers,
    'totalActualHours': totalActualHours,
    'totalFixedLostHours': totalFixedLostHours,
    'remainingLostHours': remainingLostHours,
    'totalLostHours': totalLostHours,
    'totalNetHours': totalNetHours,
    'salaryPoolUsd': salaryPoolUsd,
    'exchangeRate': exchangeRate,
    'salaryPoolNgn': salaryPoolNgn,
    'totalAllocatedSalary': totalAllocatedSalary,
    'calculationMode': calculationMode.name,
    'hourlyValue': hourlyValue,
    'lostHourValue': lostHourValue,
    'payrollPoolNgn': payrollPoolNgn,
  };

  factory PayrollSummary.fromMap(Map<String, dynamic> map) {
    return PayrollSummary(
      totalWorkers: (map['totalWorkers'] as num?)?.toInt() ?? 0,
      totalActualHours: (map['totalActualHours'] as num?)?.toDouble() ?? 0.0,
      totalFixedLostHours:
          (map['totalFixedLostHours'] as num?)?.toDouble() ?? 0.0,
      remainingLostHours:
          (map['remainingLostHours'] as num?)?.toDouble() ?? 0.0,
      totalLostHours: (map['totalLostHours'] as num?)?.toDouble() ?? 0.0,
      totalNetHours: (map['totalNetHours'] as num?)?.toDouble() ?? 0.0,
      salaryPoolUsd: (map['salaryPoolUsd'] as num?)?.toDouble() ?? 0.0,
      exchangeRate: (map['exchangeRate'] as num?)?.toDouble() ?? 0.0,
      salaryPoolNgn: (map['salaryPoolNgn'] as num?)?.toDouble() ?? 0.0,
      totalAllocatedSalary:
          (map['totalAllocatedSalary'] as num?)?.toDouble() ?? 0.0,
      calculationMode: PayrollCalculationMode.fromString(
        map['calculationMode'] as String?,
      ),
      hourlyValue: (map['hourlyValue'] as num?)?.toDouble() ?? 0.0,
      lostHourValue: (map['lostHourValue'] as num?)?.toDouble() ?? 0.0,
      // Older snapshots have no separate pool — it was always the salary pool.
      payrollPoolNgn:
          (map['payrollPoolNgn'] as num?)?.toDouble() ??
          (map['salaryPoolNgn'] as num?)?.toDouble() ??
          0.0,
    );
  }
}

/// Severity of a payroll validation message.
enum PayrollIssueLevel { error, warning }

/// A validation problem found while preparing a payroll run.
class PayrollIssue {
  final String message;
  final PayrollIssueLevel level;

  /// Set when the issue is tied to one fixed-deduction row, so the UI can
  /// highlight it inline.
  final String? workerId;

  const PayrollIssue(
    this.message, {
    this.level = PayrollIssueLevel.error,
    this.workerId,
  });

  bool get isError => level == PayrollIssueLevel.error;
}

/// The full outcome of a payroll calculation.
class PayrollCalculationResult {
  final List<PayrollEmployeeResult> rows;
  final PayrollSummary summary;
  final List<PayrollIssue> issues;
  final PayrollInput? input;
  final List<PayrollEmployeeInput>? employees;

  const PayrollCalculationResult({
    required this.rows,
    required this.summary,
    this.issues = const [],
    this.input,
    this.employees,
  });

  static const PayrollCalculationResult empty = PayrollCalculationResult(
    rows: [],
    summary: PayrollSummary.empty,
  );

  List<PayrollIssue> get errors => issues.where((i) => i.isError).toList();
  List<PayrollIssue> get warnings => issues.where((i) => !i.isError).toList();
  bool get hasErrors => errors.isNotEmpty;

  /// True when the distributed salaries add up to the pool exactly (to the
  /// kobo). Payroll should never be approved when this is false.
  ///
  /// Checked against [PayrollSummary.payrollPoolNgn] — the pot actually
  /// shared out. In Total Amount mode that is less than the headline figure,
  /// and comparing to the headline would report every run as unbalanced.
  bool get isBalanced =>
      ((summary.totalAllocatedSalary - summary.payrollPoolNgn).abs() * 100)
          .round() ==
      0;
}
