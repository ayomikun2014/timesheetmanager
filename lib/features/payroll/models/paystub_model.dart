import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../../../shared/utils/date_parser.dart';
import '../../../shared/utils/week_helper.dart';
import '../../admin/models/company_profile_model.dart';
import '../../auth/models/worker_model.dart';
import 'payment_record_model.dart';
import 'payroll_models.dart';

/// The employee-facing details on a paystub, copied by value at generation
/// time so a later edit to the worker's profile never rewrites history.
class PaystubEmployeeSnapshot {
  final String workerId;

  /// The human-readable staff number shown as "Employee ID" on the statement.
  /// Not a government identifier — this app collects none.
  final String employeeCode;

  final String fullLegalName;

  /// The employee's own postal address, as printed under "Pay to the order
  /// of". Snapshotted with everything else — a payslip has to keep showing
  /// where the person lived when it was issued, not where they live now.
  final String address;
  final String city;
  final String state;
  final String country;
  final String postalCode;

  /// Where the payment went, snapshotted alongside everything else — a later
  /// change of bank account must not rewrite what an old paystub says was
  /// paid out at the time.
  final String accountName;
  final String accountNumber;
  final String bankName;

  const PaystubEmployeeSnapshot({
    required this.workerId,
    this.employeeCode = '',
    required this.fullLegalName,
    this.address = '',
    this.city = '',
    this.state = '',
    this.country = '',
    this.postalCode = '',
    this.accountName = '',
    this.accountNumber = '',
    this.bankName = '',
  });

  factory PaystubEmployeeSnapshot.fromWorker(WorkerModel worker) {
    return PaystubEmployeeSnapshot(
      workerId: worker.workerId,
      employeeCode: worker.workerCode,
      fullLegalName: worker.fullLegalName,
      address: worker.address,
      city: worker.city,
      state: worker.state,
      country: worker.country,
      postalCode: worker.postalCode,
      accountName: worker.accountName,
      accountNumber: worker.accountNumber,
      bankName: worker.bankName,
    );
  }

  /// Address as a letterhead sets it: street, then "City, State PostalCode",
  /// then country. Never contains empty strings.
  List<String> get addressLines {
    final lines = <String>[];
    if (address.trim().isNotEmpty) lines.add(address.trim());

    final locality = [
      city.trim(),
      [state.trim(), postalCode.trim()].where((p) => p.isNotEmpty).join(' '),
    ].where((p) => p.isNotEmpty).join(', ');
    if (locality.isNotEmpty) lines.add(locality);

    if (country.trim().isNotEmpty) lines.add(country.trim());
    return lines;
  }

  /// The account number with everything but the last four digits replaced by
  /// asterisks, e.g. `0123456618` → `****6618`.
  ///
  /// The full number is still stored — the admin needs it to actually make
  /// the transfer. Masking happens here, at the point the number would be
  /// printed onto a document that gets emailed and filed.
  String get maskedAccountNumber {
    final digits = accountNumber.trim();
    if (digits.isEmpty) return '';
    if (digits.length <= 4) return digits;
    return '****${digits.substring(digits.length - 4)}';
  }

  /// The payment-method line: where the money went, safe to print.
  /// Empty when no bank details were on file.
  String get paymentMethodLabel {
    final bank = bankName.trim();
    final masked = maskedAccountNumber;
    if (bank.isEmpty && masked.isEmpty) return '';
    if (bank.isEmpty) return masked;
    if (masked.isEmpty) return bank;
    return '$bank $masked';
  }

  Map<String, dynamic> toMap() => {
    'workerId': workerId,
    'employeeCode': employeeCode,
    'fullLegalName': fullLegalName,
    'address': address,
    'city': city,
    'state': state,
    'country': country,
    'postalCode': postalCode,
    'accountName': accountName,
    'accountNumber': accountNumber,
    'bankName': bankName,
  };

  factory PaystubEmployeeSnapshot.fromMap(Map<String, dynamic> map) {
    String str(String key) => map[key] as String? ?? '';
    return PaystubEmployeeSnapshot(
      workerId: str('workerId'),
      employeeCode: str('employeeCode'),
      fullLegalName: str('fullLegalName'),
      address: str('address'),
      city: str('city'),
      state: str('state'),
      country: str('country'),
      postalCode: str('postalCode'),
      accountName: str('accountName'),
      accountNumber: str('accountNumber'),
      bankName: str('bankName'),
    );
  }
}

/// The payroll figures a paystub shows, copied out of a [PayrollEmployeeResult]
/// / [PayrollSummary] pair. Never recomputed — the paystub only ever reads
/// these from an already-calculated payroll run.
///
/// The whole statement reduces to one identity, printed twice (this period
/// and year-to-date):
///
///     Net Pay = Gross Earnings − Total Deductions
///
/// [grossPay] is what the worker earned for the hours actually credited to
/// them, [deductionFee] is the only thing withheld from it, and [netPay] is
/// what left the account.
///
/// Lost hours are deliberately **not** a deduction here. They are hours that
/// were never cleared, so the pay for them was never earned in the first
/// place — it is already absent from [grossPay]. Listing it as a deduction
/// would inflate gross by money that was never on the table.
///
/// This app also carries no tax lines. It computes no statutory withholding,
/// and printing invented tax figures on a payment record would be worse than
/// printing none.
class PaystubPayrollSnapshot {
  final double actualHours;
  final double lostHours;
  final double netHours;

  /// Only meaningful in [PayrollCalculationMode.totalAmount]; zero otherwise.
  final double hourlyValue;

  /// What the worker earned this period, before the deduction fee — the
  /// row's share of the pool, which lost hours have already been excluded
  /// from. Equal to [netPay] plus [totalDeductions].
  final double grossPay;

  /// Pay not earned because the hours were never cleared.
  ///
  /// Kept as a record of the payroll run, but **not printed and not part of
  /// [totalDeductions]** — see the class doc for why it is not a deduction.
  final double lostHourDeduction;

  /// The flat per-worker processing fee the admin sets on the payroll run
  /// (see [PayrollEmployeeResult.deductionFee], default 500). Subtracted from
  /// the salary share to reach what is actually transferred.
  final double deductionFee;

  /// What was actually paid — the same figure as
  /// [PayrollEmployeeResult.netPayable], i.e. the salary share *after* the
  /// deduction fee. This is the amount the admin transfers, so the payslip
  /// and the payment must agree on it exactly.
  final double netPay;
  final PayrollCalculationMode calculationMode;

  const PaystubPayrollSnapshot({
    required this.actualHours,
    required this.lostHours,
    required this.netHours,
    required this.hourlyValue,
    required this.grossPay,
    required this.lostHourDeduction,
    this.deductionFee = 0,
    required this.netPay,
    required this.calculationMode,
  });

  /// Everything withheld between gross and net. The fee is the only one —
  /// lost hours never entered [grossPay], so they cannot come out of it.
  double get totalDeductions => deductionFee;

  /// Effective rate per paid hour for this paystub.
  double get effectiveHourlyRate {
    if (netHours > 0) return grossPay / netHours;
    if (actualHours > 0) return grossPay / actualHours;
    return hourlyValue;
  }

  /// [summary] is the payroll run's aggregate ([PayrollSummary.hourlyValue] is
  /// only set per-run, not per-row) — this multiplies it back out to get one
  /// row's share of the money withheld for lost hours. Zero in fixed-pool
  /// mode, where [PayrollSummary.hourlyValue] is always zero.
  ///
  /// Net comes from [PayrollEmployeeResult.netPayable] rather than `salary`,
  /// because `salary` is the pool share *before* the deduction fee — using it
  /// here would print a net higher than the amount actually transferred.
  factory PaystubPayrollSnapshot.fromResult({
    required PayrollEmployeeResult row,
    required PayrollSummary summary,
  }) {
    // netPayable floors at zero, so a fee larger than the salary share must
    // not be reported as withheld in full — only what there was to withhold.
    final appliedFee = row.deductionFee > row.salary
        ? row.salary
        : row.deductionFee;
    return PaystubPayrollSnapshot(
      actualHours: row.actualHours,
      lostHours: row.totalLostHours,
      netHours: row.netHours,
      hourlyValue: summary.hourlyValue,
      // The salary share already excludes uncleared hours, so this is the
      // earned figure — nothing to add back on.
      grossPay: row.salary,
      lostHourDeduction: summary.hourlyValue * row.totalLostHours,
      deductionFee: appliedFee,
      netPay: row.netPayable,
      calculationMode: summary.calculationMode,
    );
  }

  Map<String, dynamic> toMap() => {
    'actualHours': actualHours,
    'lostHours': lostHours,
    'netHours': netHours,
    'hourlyValue': hourlyValue,
    'grossPay': grossPay,
    'lostHourDeduction': lostHourDeduction,
    'deductionFee': deductionFee,
    'netPay': netPay,
    'calculationMode': calculationMode.name,
  };

  factory PaystubPayrollSnapshot.fromMap(Map<String, dynamic> map) {
    double num_(String key) => (map[key] as num?)?.toDouble() ?? 0.0;

    // Documents written before the fee reached the payslip have no
    // `deductionFee` key at all, which makes its absence a reliable marker
    // for the old storage convention.
    final isLegacy = !map.containsKey('deductionFee');
    final storedGross = num_('grossPay');
    final lostHourDeduction = num_('lostHourDeduction');

    // Under the old convention gross was stored as the salary share *plus*
    // pay for uncleared hours, and that difference was then shown as a
    // deduction. Now that uncleared hours are not a deduction, leaving the
    // old gross alone would print a statement where gross minus deductions
    // does not equal net — the gap being exactly the uncleared-hours figure.
    // Removing it restores the identity on documents already issued.
    final grossPay = isLegacy ? storedGross - lostHourDeduction : storedGross;

    return PaystubPayrollSnapshot(
      actualHours: num_('actualHours'),
      lostHours: num_('lostHours'),
      netHours: num_('netHours'),
      hourlyValue: num_('hourlyValue'),
      grossPay: grossPay < 0 ? 0 : grossPay,
      lostHourDeduction: lostHourDeduction,
      deductionFee: num_('deductionFee'),
      netPay: num_('netPay'),
      calculationMode: PayrollCalculationMode.fromString(
        map['calculationMode'] as String?,
      ),
    );
  }
}

/// Year-to-date totals **including** the payslip they sit on.
///
/// Computed once at generation and then frozen, rather than re-summed each
/// time the PDF is rendered. A payslip states what the YTD figure was on the
/// day it was issued; re-deriving it later would let a back-dated or deleted
/// payment silently change the numbers on a document already in someone's
/// hands.
class PaystubYtdSnapshot {
  final double grossPay;
  final double deductions;
  final double netPay;

  const PaystubYtdSnapshot({
    this.grossPay = 0,
    this.deductions = 0,
    this.netPay = 0,
  });

  /// Sums [previous] payslips' figures and adds [current] on top.
  factory PaystubYtdSnapshot.accumulate({
    required Iterable<PaystubPayrollSnapshot> previous,
    required PaystubPayrollSnapshot current,
  }) {
    var gross = current.grossPay;
    var deductions = current.totalDeductions;
    var net = current.netPay;
    for (final p in previous) {
      gross += p.grossPay;
      deductions += p.totalDeductions;
      net += p.netPay;
    }
    return PaystubYtdSnapshot(
      grossPay: gross,
      deductions: deductions,
      netPay: net,
    );
  }

  Map<String, dynamic> toMap() => {
    'grossPay': grossPay,
    'deductions': deductions,
    'netPay': netPay,
  };

  factory PaystubYtdSnapshot.fromMap(Map<String, dynamic> map) {
    double num_(String key) => (map[key] as num?)?.toDouble() ?? 0.0;
    return PaystubYtdSnapshot(
      grossPay: num_('grossPay'),
      deductions: num_('deductions'),
      netPay: num_('netPay'),
    );
  }
}

/// An immutable, point-in-time payslip. Every field is a snapshot copied at
/// generation — company details, employee details, payroll figures and
/// year-to-date totals all stay exactly as they were on the day it was
/// issued, even if the company profile, worker profile, or the payroll run
/// are edited later.
class PaystubModel {
  final String paystubId;
  final String payrollId;

  /// The pay period this payslip covers, named by the week it opens in. On a
  /// weekly project that is simply the week, which is what every paystub
  /// issued before pay cycles existed means by it.
  final String weekId;

  /// Which project paid it. Empty on paystubs issued before payroll was split
  /// by project, when one run covered everything.
  final String projectId;
  final String projectName;

  /// How long the period ran, in weeks. One unless the project pays
  /// fortnightly or longer.
  final int periodWeeks;

  final String workerId;
  final DateTime generatedAt;
  final String generatedBy;

  final CompanyProfileModel companySnapshot;
  final PaystubEmployeeSnapshot employeeSnapshot;
  final PaystubPayrollSnapshot payrollSnapshot;
  final PaystubYtdSnapshot ytdSnapshot;
  final PaymentRecordModel paymentSnapshot;

  const PaystubModel({
    required this.paystubId,
    required this.payrollId,
    required this.weekId,
    this.projectId = '',
    this.projectName = '',
    this.periodWeeks = 1,
    required this.workerId,
    required this.generatedAt,
    required this.generatedBy,
    required this.companySnapshot,
    required this.employeeSnapshot,
    required this.payrollSnapshot,
    this.ytdSnapshot = const PaystubYtdSnapshot(),
    required this.paymentSnapshot,
  });

  /// First day of the pay period — derived from [weekId] rather than stored,
  /// since the mapping is a pure, reversible function of the week id.
  DateTime get periodStart => WeekHelper.dateFromWeekId(weekId);

  /// Last day of the pay period: the Sunday closing its final week.
  ///
  /// Uses [periodWeeks] rather than assuming one, so a fortnightly payslip
  /// states the fortnight it actually paid for. Paystubs issued before pay
  /// cycles existed default to one week, which is what they were.
  DateTime get periodEnd =>
      periodStart.add(Duration(days: periodWeeks * 7 - 1));

  /// "27 Jul – 9 Aug", the range printed on the payslip.
  String get periodLabel {
    final fmt = DateFormat('d MMM');
    return '${fmt.format(periodStart)} – ${fmt.format(periodEnd)}';
  }

  /// "27 Jul – 9 Aug 2026" — the range plus the year, for lists where the
  /// payslip is not otherwise dated.
  String get periodLabelWithYear => '$periodLabel ${periodEnd.year}';

  /// How this payslip describes its own cadence: "Weekly", "Bi-weekly", or a
  /// plain count for anything longer added later.
  String get cycleLabel => switch (periodWeeks) {
    <= 1 => 'Weekly',
    2 => 'Bi-weekly',
    _ => 'Every $periodWeeks weeks',
  };

  /// The date money actually moved — the "Check Date" on the statement.
  /// Falls back to the issue date for a paystub saved without one.
  DateTime get payDate => paymentSnapshot.paymentDate ?? generatedAt;

  Map<String, dynamic> toMap() => {
    'payrollId': payrollId,
    'weekId': weekId,
    'projectId': projectId,
    'projectName': projectName,
    'periodWeeks': periodWeeks,
    // Stored as well as derived: a payslip is a historical document, and
    // moving a project's anchor later must not re-date one already issued.
    'periodStart': Timestamp.fromDate(periodStart),
    'periodEnd': Timestamp.fromDate(periodEnd),
    'workerId': workerId,
    'generatedAt': Timestamp.fromDate(generatedAt),
    'generatedBy': generatedBy,
    'companySnapshot': companySnapshot.toMap(),
    'employeeSnapshot': employeeSnapshot.toMap(),
    'payrollSnapshot': payrollSnapshot.toMap(),
    'ytdSnapshot': ytdSnapshot.toMap(),
    'paymentSnapshot': paymentSnapshot.toMap(),
  };

  factory PaystubModel.fromMap(Map<String, dynamic> map, String docId) {
    Map<String, dynamic> sub(String key) =>
        Map<String, dynamic>.from(map[key] as Map? ?? {});

    final payroll = PaystubPayrollSnapshot.fromMap(sub('payrollSnapshot'));

    return PaystubModel(
      paystubId: docId,
      payrollId: map['payrollId'] as String? ?? '',
      weekId: map['weekId'] as String? ?? '',
      projectId: map['projectId'] as String? ?? '',
      projectName: map['projectName'] as String? ?? '',
      // One week unless stated: that is what every paystub issued before pay
      // cycles existed covered.
      periodWeeks: (map['periodWeeks'] as num?)?.toInt() ?? 1,
      workerId: map['workerId'] as String? ?? '',
      generatedAt: DateParser.parseOrNow(map['generatedAt']),
      generatedBy: map['generatedBy'] as String? ?? '',
      companySnapshot: CompanyProfileModel.fromMap(sub('companySnapshot')),
      employeeSnapshot: PaystubEmployeeSnapshot.fromMap(
        sub('employeeSnapshot'),
      ),
      payrollSnapshot: payroll,
      // A paystub issued before year-to-date existed has no stored totals.
      // Falling back to this period's own figures keeps the YTD columns
      // truthful-as-far-as-known rather than printing zeroes next to a real
      // payment.
      ytdSnapshot: map['ytdSnapshot'] is Map
          ? PaystubYtdSnapshot.fromMap(sub('ytdSnapshot'))
          : PaystubYtdSnapshot(
              grossPay: payroll.grossPay,
              deductions: payroll.totalDeductions,
              netPay: payroll.netPay,
            ),
      paymentSnapshot: PaymentRecordModel.fromMap(sub('paymentSnapshot')),
    );
  }
}
