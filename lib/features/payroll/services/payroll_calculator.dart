import '../models/payroll_models.dart';

/// Pure payroll maths. No Flutter, no Firebase, no widgets — so it can be
/// exhaustively unit-tested and reused anywhere.
///
/// ## Precision policy
/// Hour figures are carried at full `double` precision the whole way through;
/// rounding to 2dp happens only at display time.
///
/// Money is different. Salary shares are resolved in **integer kobo**
/// (1/100 Naira) rather than floating point, because the sum of the shares
/// must equal the salary pool *exactly* — floating point cannot promise that.
/// Any sub-kobo residual left by the division is settled with the
/// largest-remainder method (see [_distributeKobo]), which is deterministic,
/// never produces a negative share, and never puts anyone more than one kobo
/// away from their mathematically exact entitlement.
class PayrollCalculator {
  const PayrollCalculator._();

  /// Largest pool the kobo arithmetic can settle exactly.
  ///
  /// int64 tops out around 9.2e18 kobo; this sits three orders of magnitude
  /// below that so intermediate products cannot overflow either. At ₦1
  /// quadrillion it is several times Nigeria's GDP — anything larger is a
  /// typo, and [validate] says so rather than silently under-distributing.
  static const double maxPoolNgn = 1e15;

  /// Coerces a user-supplied number into something safe to compute with.
  /// NaN, infinity and negatives all collapse to zero.
  static double sanitize(double? value) {
    if (value == null || value.isNaN || value.isInfinite || value < 0) {
      return 0.0;
    }
    return value;
  }

  /// Parses free-text numeric input (strips currency symbols, spaces and
  /// thousands separators). Returns 0 for anything unparseable.
  static double parseInput(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.\-]'), '');
    if (cleaned.isEmpty) return 0.0;
    return sanitize(double.tryParse(cleaned));
  }

  /// Rounds to 2 decimal places for display. Never use the result to drive
  /// further calculations.
  static double round2(double value) {
    if (value.isNaN || value.isInfinite) return 0.0;
    return (value * 100).roundToDouble() / 100;
  }

  /// Validates a payroll configuration and returns every problem found.
  ///
  /// Runs independently of [calculate] so the UI can surface issues even when
  /// the numbers still technically compute.
  static List<PayrollIssue> validate({
    required List<PayrollEmployeeInput> employees,
    required PayrollInput input,
  }) {
    final issues = <PayrollIssue>[];

    if (employees.isEmpty) {
      issues.add(
        const PayrollIssue(
          'No employees with recorded hours for this period. '
          'Select a week that has submitted timesheets.',
        ),
      );
    }

    if (input.exchangeRate <= 0) {
      issues.add(
        const PayrollIssue('Exchange rate must be greater than zero.'),
      );
    }

    if (input.salaryPoolUsd < 0) {
      issues.add(const PayrollIssue('Salary pool cannot be negative.'));
    }

    // Shares are settled in integer kobo, so a pool beyond [maxPoolNgn] would
    // overflow int64 and quietly under-distribute. Far above any real payroll,
    // so in practice this catches a mistyped figure.
    if (input.salaryPoolNgn > maxPoolNgn) {
      issues.add(
        PayrollIssue(
          'Amount is unrealistically large (over '
          '${maxPoolNgn.toStringAsFixed(0)} NGN). Check the exchange rate and '
          'amount for a typo.',
        ),
      );
    }

    if (input.totalUnclearedHours < 0) {
      issues.add(const PayrollIssue('Uncleared hours cannot be negative.'));
    }

    final totalActual = employees.fold<double>(
      0.0,
      (sum, e) => sum + sanitize(e.actualHours),
    );

    if (input.totalUnclearedHours > totalActual && employees.isNotEmpty) {
      issues.add(
        PayrollIssue(
          'Total uncleared hours (${round2(input.totalUnclearedHours)}) '
          'cannot exceed total actual hours (${round2(totalActual)}).',
        ),
      );
    }

    final seen = <String>{};
    var totalFixed = 0.0;

    for (final deduction in input.fixedDeductions) {
      final hours = sanitize(deduction.hours);
      totalFixed += hours;

      if (deduction.workerId.isEmpty) {
        issues.add(
          const PayrollIssue('Select an employee for every fixed deduction.'),
        );
        continue;
      }

      if (!seen.add('${deduction.workerId}|${deduction.account}')) {
        issues.add(
          PayrollIssue(
            deduction.account.isEmpty
                ? '${deduction.workerName} appears more than once in fixed '
                      'deductions. Combine them into a single row.'
                : '${deduction.workerName} has more than one entry for '
                      '${deduction.account}. Combine them into a single row.',
            workerId: deduction.workerId,
          ),
        );
      }

      PayrollEmployeeInput? employee;
      for (final e in employees) {
        if (e.workerId == deduction.workerId) {
          employee = e;
          break;
        }
      }

      if (employee == null) {
        issues.add(
          PayrollIssue(
            '${deduction.workerName} has no recorded hours this period '
            'and cannot take a fixed deduction.',
            workerId: deduction.workerId,
          ),
        );
      } else if (deduction.account.isNotEmpty &&
          employee.accountHours.isNotEmpty) {
        final onAccount = sanitize(
          employee.accountHours[deduction.account] ?? 0.0,
        );
        if (hours > onAccount) {
          issues.add(
            PayrollIssue(
              '${deduction.workerName} only worked '
              '${round2(onAccount)}h on ${deduction.account}, so '
              '${round2(hours)}h cannot be removed from it.',
              workerId: deduction.workerId,
            ),
          );
        }
      } else if (hours > sanitize(employee.actualHours)) {
        issues.add(
          PayrollIssue(
            'Fixed deduction for ${deduction.workerName} '
            '(${round2(hours)}h) exceeds their actual hours '
            '(${round2(employee.actualHours)}h).',
            workerId: deduction.workerId,
          ),
        );
      }
    }

    if (totalFixed > input.totalUnclearedHours) {
      issues.add(
        PayrollIssue(
          'Total fixed deductions (${round2(totalFixed)}h) exceed the total '
          'uncleared hours (${round2(input.totalUnclearedHours)}h).',
        ),
      );
    }

    final remainder = input.totalUnclearedHours - totalFixed;
    if (remainder > 0.005) {
      final fixedWorkerIds = <String>{};
      final fixedTotals = <String, double>{};
      for (final deduction in input.fixedDeductions) {
        if (deduction.workerId.isEmpty) continue;
        fixedTotals[deduction.workerId] =
            (fixedTotals[deduction.workerId] ?? 0.0) +
            sanitize(deduction.hours);
      }
      fixedTotals.forEach((id, hours) {
        if (hours > 0) fixedWorkerIds.add(id);
      });

      final excludedIds = input.excludedWorkerIds.toSet();
      final shareableHours = employees
          .where(
            (e) =>
                !fixedWorkerIds.contains(e.workerId) &&
                !excludedIds.contains(e.workerId),
          )
          .fold<double>(
            0.0,
            (sum, e) =>
                sum +
                sanitize(e.eligibleHours(input.removedAccounts[e.workerId])),
          );

      if (shareableHours <= 0) {
        issues.add(
          PayrollIssue(
            'No employee is left to absorb the remaining '
            '${round2(remainder)}h of uncleared hours — everyone with '
            'hours is either excluded or has a fixed entry. Assign the '
            'hours to someone, include a worker, or lower the total '
            'uncleared hours to ${round2(totalFixed)}h.',
          ),
        );
      }
    }

    return issues;
  }

  /// Runs a full payroll distribution.
  ///
  /// [statuses] and [remarks] carry per-employee UI state (payment status,
  /// free-text notes) through the recalculation so live edits survive.
  static PayrollCalculationResult calculate({
    required List<PayrollEmployeeInput> employees,
    required PayrollInput input,
    Map<String, PayrollPaymentStatus> statuses = const {},
    Map<String, String> remarks = const {},
  }) {
    final issues = validate(employees: employees, input: input);

    final exchangeRate = sanitize(input.exchangeRate);
    final salaryPoolUsd = sanitize(input.salaryPoolUsd);
    final salaryPoolNgn = round2(salaryPoolUsd * exchangeRate);

    if (employees.isEmpty) {
      return PayrollCalculationResult(
        rows: const [],
        summary: PayrollSummary(
          totalWorkers: 0,
          totalActualHours: 0,
          totalFixedLostHours: 0,
          remainingLostHours: 0,
          totalLostHours: 0,
          totalNetHours: 0,
          salaryPoolUsd: salaryPoolUsd,
          exchangeRate: exchangeRate,
          salaryPoolNgn: salaryPoolNgn,
          totalAllocatedSalary: 0,
        ),
        issues: issues,
        input: input,
        employees: employees,
      );
    }

    // ── Step 1: total actual hours ──────────────────────────────────────────
    final actualHours = <String, double>{
      for (final e in employees) e.workerId: sanitize(e.actualHours),
    };
    final totalActualHours = actualHours.values.fold<double>(
      0.0,
      (sum, h) => sum + h,
    );

    // ── Step 2: fixed deductions ───────────────────────────────────────────
    final fixedByWorker = <String, double>{};
    for (final deduction in input.fixedDeductions) {
      if (deduction.workerId.isEmpty) continue;
      if (!actualHours.containsKey(deduction.workerId)) continue;
      fixedByWorker[deduction.workerId] =
          (fixedByWorker[deduction.workerId] ?? 0.0) +
          sanitize(deduction.hours);
    }
    final totalFixedLostHours = fixedByWorker.values.fold<double>(
      0.0,
      (sum, h) => sum + h,
    );

    // ── Step 3: hours left to spread proportionally ─────────────────────────
    final unclearedHours = sanitize(input.totalUnclearedHours);
    final remainingLostHours = _clampMin0(unclearedHours - totalFixedLostHours);

    // ── Steps 4 & 5: per-employee allocation and net hours ──────────────────
    final excluded = input.excludedWorkerIds.toSet();

    final sharesRemainder = <String, bool>{
      for (final e in employees)
        e.workerId:
            (fixedByWorker[e.workerId] ?? 0.0) <= 0 &&
            !excluded.contains(e.workerId),
    };

    final basisHours = <String, double>{
      for (final e in employees)
        e.workerId: e.eligibleHours(input.removedAccounts[e.workerId]),
    };

    final shareableHours = employees.fold<double>(0.0, (sum, e) {
      if (sharesRemainder[e.workerId] != true) return sum;
      return sum + (basisHours[e.workerId] ?? 0.0);
    });

    final canAllocate = shareableHours > 0 && remainingLostHours > 0;

    final allocated = <String, double>{};
    final totalLost = <String, double>{};
    final netHours = <String, double>{};

    for (final employee in employees) {
      final id = employee.workerId;
      final actual = actualHours[id] ?? 0.0;
      final isExcluded = excluded.contains(id);

      if (isExcluded) {
        allocated[id] = 0.0;
        totalLost[id] = 0.0;
        netHours[id] = actual;
        continue;
      }

      final fixedLost = fixedByWorker[id] ?? 0.0;
      final allocatedLost = (canAllocate && sharesRemainder[id] == true)
          ? ((basisHours[id] ?? 0.0) / shareableHours) * remainingLostHours
          : 0.0;
      final lost = fixedLost + allocatedLost;

      allocated[id] = allocatedLost;
      totalLost[id] = lost;
      netHours[id] = _clampMin0(actual - lost);
    }

    // ── Step 6: total net hours ─────────────────────────────────────────────
    final totalNetHours = netHours.values.fold<double>(
      0.0,
      (sum, h) => sum + h,
    );

    final totalLostHoursSum = totalLost.values.fold<double>(
      0.0,
      (s, h) => s + h,
    );

    // ── Steps 7 & 8: salary shares, settled in whole kobo ───────────────────
    final poolKobo = (salaryPoolNgn * 100).round();
    final weights = employees
        .map((e) => netHours[e.workerId] ?? 0.0)
        .toList(growable: false);
    final salaryKobo = _distributeKobo(poolKobo, weights);

    if (poolKobo > 0 && totalNetHours <= 0) {
      issues.add(
        const PayrollIssue(
          'No net hours remain after deductions, so the salary pool cannot be '
          'distributed. Reduce the uncleared or fixed hours.',
        ),
      );
    }

    final rows = <PayrollEmployeeResult>[];
    for (var i = 0; i < employees.length; i++) {
      final employee = employees[i];
      final id = employee.workerId;
      final net = netHours[id] ?? 0.0;

      rows.add(
        PayrollEmployeeResult(
          workerId: id,
          workerName: employee.workerName,
          accountName: employee.accountName,
          accountNumber: employee.accountNumber,
          bankName: employee.bankName,
          actualHours: actualHours[id] ?? 0.0,
          fixedLostHours: fixedByWorker[id] ?? 0.0,
          allocatedLostHours: allocated[id] ?? 0.0,
          totalLostHours: totalLost[id] ?? 0.0,
          netHours: net,
          salary: salaryKobo[i] / 100,
          deductionFee: input.deductionFee,
          paymentStatus: statuses[id] ?? PayrollPaymentStatus.pending,
          remarks: remarks[id] ?? '',
        ),
      );
    }

    final totalAllocatedKobo = salaryKobo.fold<int>(0, (sum, k) => sum + k);

    final summary = PayrollSummary(
      totalWorkers: employees.length,
      totalActualHours: totalActualHours,
      totalFixedLostHours: totalFixedLostHours,
      remainingLostHours: remainingLostHours,
      totalLostHours: totalLostHoursSum,
      totalNetHours: totalNetHours,
      salaryPoolUsd: salaryPoolUsd,
      exchangeRate: exchangeRate,
      salaryPoolNgn: salaryPoolNgn,
      totalAllocatedSalary: totalAllocatedKobo / 100,
      calculationMode: PayrollCalculationMode.fixedSalaryPool,
      hourlyValue: 0.0,
      lostHourValue: 0.0,
      payrollPoolNgn: salaryPoolNgn,
    );

    return PayrollCalculationResult(
      rows: rows,
      summary: summary,
      issues: issues,
      input: input,
      employees: employees,
    );
  }

  /// Splits [totalKobo] across [weights] so that the parts sum to exactly
  /// [totalKobo].
  ///
  /// Each recipient first gets the floor of their exact entitlement; the
  /// handful of kobo left over by flooring then go, one apiece, to whoever
  /// had the largest fractional remainder (ties resolved by position, so the
  /// result is fully deterministic). This is the standard largest-remainder
  /// apportionment: the total always reconciles, nobody can go negative, and
  /// no one lands more than one kobo from their exact share.
  static List<int> _distributeKobo(int totalKobo, List<double> weights) {
    final n = weights.length;
    if (n == 0) return const [];
    if (totalKobo <= 0) return List<int>.filled(n, 0);

    final totalWeight = weights.fold<double>(0.0, (sum, w) => sum + w);
    if (totalWeight <= 0) return List<int>.filled(n, 0);

    final shares = List<int>.filled(n, 0);
    final remainders = <MapEntry<int, double>>[];
    var assigned = 0;

    for (var i = 0; i < n; i++) {
      final exact = (weights[i] / totalWeight) * totalKobo;
      final floor = exact.floor();
      shares[i] = floor;
      assigned += floor;
      remainders.add(MapEntry(i, exact - floor));
    }

    var leftover = totalKobo - assigned;

    // Sort by descending remainder; index order breaks ties deterministically.
    remainders.sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });

    for (var i = 0; i < remainders.length && leftover > 0; i++) {
      shares[remainders[i].key] += 1;
      leftover--;
    }

    return shares;
  }

  static double _clampMin0(double value) {
    if (value.isNaN || value.isInfinite) return 0.0;
    return value < 0 ? 0.0 : value;
  }
}
