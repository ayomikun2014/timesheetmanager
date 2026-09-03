import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';

/// Money-safety invariants.
///
/// These exist to answer one question: can a payroll run pay out more or less
/// than the business intended? Every case below asserts in **whole kobo**
/// (integers) rather than doubles, because a float comparison can hide exactly
/// the sub-unit drift we are trying to rule out.
///
/// The randomised sweeps use a fixed seed, so any failure is reproducible.

int _kobo(double naira) => (naira * 100).round();

int _allocatedKobo(PayrollCalculationResult r) =>
    r.rows.fold(0, (sum, row) => sum + _kobo(row.salary));

/// Asserts every money guarantee for one result.
void _assertSafe(
  PayrollCalculationResult r, {
  required String scenario,
  required double headlineNgn,
}) {
  final poolKobo = _kobo(r.summary.payrollPoolNgn);
  final paidKobo = _allocatedKobo(r);

  // Nobody is ever paid a negative amount.
  for (final row in r.rows) {
    expect(
      row.salary,
      greaterThanOrEqualTo(0),
      reason: '$scenario: ${row.workerName} has a negative salary',
    );
    expect(
      row.salary.isFinite,
      isTrue,
      reason: '$scenario: ${row.workerName} has a non-finite salary',
    );
  }

  // The pot itself is never negative and never exceeds the headline figure —
  // this is what stops the business paying out more than it budgeted.
  expect(
    r.summary.payrollPoolNgn,
    greaterThanOrEqualTo(0),
    reason: '$scenario: payroll pool went negative',
  );
  expect(
    poolKobo,
    lessThanOrEqualTo(_kobo(headlineNgn)),
    reason: '$scenario: pool exceeds the amount entered',
  );

  // Overpayment is the one that puts the business in debit.
  expect(
    paidKobo,
    lessThanOrEqualTo(poolKobo),
    reason: '$scenario: paid out MORE than the pool (overpayment)',
  );

  // Underpayment is money quietly left behind. Exact reconciliation is
  // guaranteed only within the supported pool range — beyond it the kobo
  // arithmetic saturates, which validate() flags as a typo. Crucially the
  // saturation direction is *under*-distribution, so even there the business
  // never goes into debit.
  final withinRange = r.summary.payrollPoolNgn <= PayrollCalculator.maxPoolNgn;
  final distributable =
      poolKobo > 0 && r.summary.totalNetHours > 0 && withinRange;
  if (distributable) {
    expect(
      paidKobo,
      poolKobo,
      reason: '$scenario: allocations do not reconcile to the pool',
    );
    expect(
      r.isBalanced,
      isTrue,
      reason: '$scenario: result reports itself unbalanced',
    );
  } else if (withinRange) {
    // Nothing distributable: nothing may be paid, and the run must say so
    // rather than silently looking fine.
    expect(
      paidKobo,
      0,
      reason: '$scenario: paid money with no distributable pool',
    );
    if (poolKobo > 0) {
      expect(
        r.isBalanced,
        isFalse,
        reason: '$scenario: undistributed pool must not report balanced',
      );
    }
  } else {
    // Out of range: the run must be rejected outright.
    expect(
      r.hasErrors,
      isTrue,
      reason: '$scenario: oversized pool accepted without complaint',
    );
  }
}

void main() {
  group('Money safety — worked figures', () {
    test('fixed pool pays out exactly what was entered', () {
      final r = PayrollCalculator.calculate(
        employees: const [
          PayrollEmployeeInput(workerId: 'a', workerName: 'A', actualHours: 30),
          PayrollEmployeeInput(workerId: 'b', workerName: 'B', actualHours: 20),
          PayrollEmployeeInput(workerId: 'c', workerName: 'C', actualHours: 10),
        ],
        input: const PayrollInput(
          exchangeRate: 1375,
          salaryPoolUsd: 1548.87,
          totalUnclearedHours: 12.5,
        ),
      );

      expect(_kobo(r.summary.salaryPoolNgn), 212969625);
      expect(_allocatedKobo(r), 212969625, reason: 'not a kobo lost or gained');
      _assertSafe(
        r,
        scenario: 'fixed pool',
        headlineNgn: r.summary.salaryPoolNgn,
      );
    });



    test('an indivisible pool still reconciles to the last kobo', () {
      // 3 equal workers, ₦0.01 — cannot be split evenly.
      final r = PayrollCalculator.calculate(
        employees: const [
          PayrollEmployeeInput(workerId: 'a', workerName: 'A', actualHours: 1),
          PayrollEmployeeInput(workerId: 'b', workerName: 'B', actualHours: 1),
          PayrollEmployeeInput(workerId: 'c', workerName: 'C', actualHours: 1),
        ],
        input: const PayrollInput(exchangeRate: 1, salaryPoolUsd: 0.01),
      );

      expect(_allocatedKobo(r), 1, reason: 'the single kobo must go somewhere');
      expect(r.isBalanced, isTrue);
    });

    test('no one lands more than one kobo from their exact entitlement', () {
      final r = PayrollCalculator.calculate(
        employees: const [
          PayrollEmployeeInput(workerId: 'a', workerName: 'A', actualHours: 1),
          PayrollEmployeeInput(workerId: 'b', workerName: 'B', actualHours: 1),
          PayrollEmployeeInput(workerId: 'c', workerName: 'C', actualHours: 1),
        ],
        input: const PayrollInput(exchangeRate: 1, salaryPoolUsd: 100),
      );

      final poolKobo = _kobo(r.summary.payrollPoolNgn);
      final totalNet = r.summary.totalNetHours;
      for (final row in r.rows) {
        final exact = (row.netHours / totalNet) * poolKobo;
        expect(
          (_kobo(row.salary) - exact).abs(),
          lessThanOrEqualTo(1.0),
          reason: '${row.workerName} is more than a kobo off',
        );
      }
    });
  });

  group('Money safety — randomised sweep (both modes)', () {
    test('4000 random payrolls never over- or under-pay', () {
      final rng = Random(20260731); // fixed seed: failures are reproducible
      var checked = 0;

      for (var iteration = 0; iteration < 4000; iteration++) {
        final workerCount = 1 + rng.nextInt(40);

        final employees = <PayrollEmployeeInput>[];
        for (var i = 0; i < workerCount; i++) {
          employees.add(
            PayrollEmployeeInput(
              workerId: 'w$i',
              workerName: 'W$i',
              // Occasionally zero, to exercise the divide guards.
              actualHours: rng.nextInt(10) == 0 ? 0.0 : rng.nextDouble() * 80,
            ),
          );
        }

        final totalActual = employees.fold<double>(
          0.0,
          (s, e) => s + e.actualHours,
        );

        // Deliberately allow uncleared hours to exceed actual hours sometimes,
        // which is the case most likely to drive a pool negative.
        final uncleared = rng.nextDouble() * totalActual * 1.3;

        final fixed = <FixedDeduction>[];
        if (employees.isNotEmpty && rng.nextBool()) {
          final target = employees[rng.nextInt(employees.length)];
          fixed.add(
            FixedDeduction(
              workerId: target.workerId,
              workerName: target.workerName,
              hours: rng.nextDouble() * 30,
            ),
          );
        }

        final mode = rng.nextBool()
            ? PayrollCalculationMode.fixedSalaryPool
            : PayrollCalculationMode.totalAmount;

        final input = PayrollInput(
          exchangeRate: rng.nextInt(20) == 0 ? 0.0 : rng.nextDouble() * 2000,
          salaryPoolUsd: rng.nextInt(20) == 0 ? 0.0 : rng.nextDouble() * 5000,
          totalUnclearedHours: uncleared,
          calculationMode: mode,
          mode: rng.nextBool()
              ? DistributionMode.mixed
              : DistributionMode.proportional,
          fixedDeductions: fixed,
        );

        final result = PayrollCalculator.calculate(
          employees: employees,
          input: input,
        );

        _assertSafe(
          result,
          scenario: 'iteration $iteration (${mode.name}, $workerCount workers)',
          headlineNgn: input.salaryPoolNgn,
        );
        checked++;
      }

      expect(checked, 4000);
    });

    test('hostile inputs cannot produce money out of nothing', () {
      final nasty = <double>[
        0.0,
        -1.0,
        double.nan,
        double.infinity,
        double.negativeInfinity,
        1e-9,
        1e12,
      ];

      for (final rate in nasty) {
        for (final pool in nasty) {
          for (final uncleared in nasty) {
            for (final mode in PayrollCalculationMode.values) {
              final input = PayrollInput(
                exchangeRate: rate,
                salaryPoolUsd: pool,
                totalUnclearedHours: uncleared,
                calculationMode: mode,
              );

              final result = PayrollCalculator.calculate(
                employees: const [
                  PayrollEmployeeInput(
                    workerId: 'a',
                    workerName: 'A',
                    actualHours: 10,
                  ),
                  PayrollEmployeeInput(
                    workerId: 'b',
                    workerName: 'B',
                    actualHours: 5,
                  ),
                ],
                input: input,
              );

              _assertSafe(
                result,
                scenario:
                    'rate=$rate pool=$pool uncleared=$uncleared '
                    '${mode.name}',
                headlineNgn: input.salaryPoolNgn,
              );
            }
          }
        }
      }
    });
  });

  group('Money safety — mode equivalence', () {
    test('with no lost hours the two modes pay identically', () {
      final rng = Random(7);

      for (var i = 0; i < 300; i++) {
        final employees = List.generate(
          1 + rng.nextInt(12),
          (j) => PayrollEmployeeInput(
            workerId: 'w$j',
            workerName: 'W$j',
            actualHours: 1 + rng.nextDouble() * 50,
          ),
        );

        final rate = 1 + rng.nextDouble() * 1800;
        final pool = 1 + rng.nextDouble() * 4000;

        final fixedPool = PayrollCalculator.calculate(
          employees: employees,
          input: PayrollInput(exchangeRate: rate, salaryPoolUsd: pool),
        );
        final totalAmount = PayrollCalculator.calculate(
          employees: employees,
          input: PayrollInput(
            exchangeRate: rate,
            salaryPoolUsd: pool,
            calculationMode: PayrollCalculationMode.totalAmount,
          ),
        );

        expect(
          _allocatedKobo(totalAmount),
          _allocatedKobo(fixedPool),
          reason: 'modes diverged at iteration $i with zero lost hours',
        );
      }
    });

    test(
      'total amount never pays more than fixed pool for the same inputs',
      () {
        final rng = Random(99);

        for (var i = 0; i < 300; i++) {
          final employees = List.generate(
            1 + rng.nextInt(10),
            (j) => PayrollEmployeeInput(
              workerId: 'w$j',
              workerName: 'W$j',
              actualHours: 1 + rng.nextDouble() * 40,
            ),
          );
          final totalActual = employees.fold<double>(
            0.0,
            (s, e) => s + e.actualHours,
          );

          final base = PayrollInput(
            exchangeRate: 1 + rng.nextDouble() * 1500,
            salaryPoolUsd: 1 + rng.nextDouble() * 3000,
            totalUnclearedHours: rng.nextDouble() * totalActual,
          );

          final fixedPool = PayrollCalculator.calculate(
            employees: employees,
            input: base,
          );
          final totalAmount = PayrollCalculator.calculate(
            employees: employees,
            input: base.copyWith(
              calculationMode: PayrollCalculationMode.totalAmount,
            ),
          );

          expect(
            _allocatedKobo(totalAmount),
            lessThanOrEqualTo(_allocatedKobo(fixedPool)),
            reason: 'deducting lost hours should never increase the payout',
          );
        }
      },
    );
  });
}
