import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';

/// Sum of every distributed salary, in whole kobo, so comparisons are exact
/// rather than subject to floating point noise.
int _totalKobo(PayrollCalculationResult result) =>
    result.rows.fold<int>(0, (sum, r) => sum + (r.salary * 100).round());

int _poolKobo(PayrollCalculationResult result) =>
    (result.summary.salaryPoolNgn * 100).round();

List<PayrollEmployeeInput> _employees(Map<String, double> hoursByName) {
  return hoursByName.entries
      .map(
        (e) => PayrollEmployeeInput(
          workerId: e.key,
          workerName: e.key,
          actualHours: e.value,
        ),
      )
      .toList();
}

void main() {
  group('PayrollCalculator — bank details', () {
    test("carries each worker's payment details onto their result row", () {
      final result = PayrollCalculator.calculate(
        employees: const [
          PayrollEmployeeInput(
            workerId: 'w1',
            workerName: 'Funsho',
            actualHours: 10,
            accountName: 'Funsho A.',
            accountNumber: '0123456789',
            bankName: 'Access Bank',
          ),
          PayrollEmployeeInput(
            workerId: 'w2',
            workerName: 'Timmy',
            actualHours: 5,
          ),
        ],
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 3,
        ),
      );

      final funsho = result.rows.firstWhere((r) => r.workerId == 'w1');
      expect(funsho.accountName, 'Funsho A.');
      expect(funsho.accountNumber, '0123456789');
      expect(funsho.bankName, 'Access Bank');

      // A worker who hasn't supplied details still gets a row, just blank.
      final timmy = result.rows.firstWhere((r) => r.workerId == 'w2');
      expect(timmy.accountNumber, isEmpty);
    });
  });

  group('PayrollCalculator — normal distribution', () {
    test('splits the pool proportionally to net hours', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 30.0, 'b': 20.0, 'c': 10.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 600, // ₦600,000
          totalUnclearedHours: 0,
          mode: DistributionMode.mixed,
        ),
      );

      expect(result.hasErrors, isFalse);
      expect(result.summary.totalActualHours, 60.0);
      expect(result.summary.totalNetHours, 60.0);
      expect(result.summary.salaryPoolNgn, 600000.0);

      // 30/60, 20/60, 10/60 of ₦600,000
      expect(result.rows[0].salary, 300000.0);
      expect(result.rows[1].salary, 200000.0);
      expect(result.rows[2].salary, 100000.0);
      expect(result.isBalanced, isTrue);
    });

    test('salaries track net hours and sum to the pool', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 30.0, 'b': 20.0, 'c': 10.0}),
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 600),
      );

      // 30/20/10 of 60 hours => 1/2, 1/3, 1/6 of a 600,000 pool.
      expect(result.rows[0].salary, closeTo(300000.0, 1e-9));
      expect(result.rows[1].salary, closeTo(200000.0, 1e-9));
      expect(result.rows[2].salary, closeTo(100000.0, 1e-9));

      final total = result.rows.fold<double>(0.0, (s, r) => s + r.salary);
      expect(total, closeTo(600000.0, 1e-9));
    });
  });

  group('PayrollCalculator — proportional lost hours', () {
    test('spreads uncleared hours in proportion to actual hours', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 60.0, 'b': 40.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 10,
        ),
      );

      // 60% and 40% of the 10 lost hours.
      expect(result.rows[0].allocatedLostHours, closeTo(6.0, 1e-9));
      expect(result.rows[1].allocatedLostHours, closeTo(4.0, 1e-9));
      expect(result.rows[0].netHours, closeTo(54.0, 1e-9));
      expect(result.rows[1].netHours, closeTo(36.0, 1e-9));
      expect(result.summary.totalNetHours, closeTo(90.0, 1e-9));
    });
  });

  group('PayrollCalculator — fixed deductions', () {
    test('fixed hours covering the whole uncleared figure spread nothing', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 60.0, 'b': 40.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 12,
          mode: DistributionMode.mixed,
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 12),
          ],
        ),
      );

      expect(result.summary.totalFixedLostHours, 12.0);
      expect(result.summary.remainingLostHours, 0.0);
      expect(result.rows[0].allocatedLostHours, 0.0);
      expect(result.rows[1].allocatedLostHours, 0.0);
      expect(result.rows[0].netHours, closeTo(48.0, 1e-9));
      expect(result.rows[1].netHours, closeTo(40.0, 1e-9));
    });

    test('duplicate rows for one employee are summed', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 60.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 12,
          mode: DistributionMode.mixed,
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 5),
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 7),
          ],
        ),
      );

      expect(result.rows[0].fixedLostHours, 12.0);
      // ...and it is still flagged for the admin to fix.
      expect(
        result.errors.any((e) => e.message.contains('more than once')),
        isTrue,
      );
    });
  });

  group(
    'PayrollCalculator — fixed employees are excluded from the remainder',
    () {
      // A fixed deduction says "this shortfall was this person's". Letting them
      // also take a proportional cut of what is left charged them twice for the
      // same hours and under-charged everyone else.

      test('a named employee takes none of the remainder', () {
        final result = PayrollCalculator.calculate(
          employees: _employees({'a': 40.0, 'b': 40.0, 'c': 20.0}),
          input: const PayrollInput(
            exchangeRate: 1000,
            salaryPoolUsd: 100,
            totalUnclearedHours: 30,
            mode: DistributionMode.mixed,
            fixedDeductions: [
              FixedDeduction(workerId: 'a', workerName: 'a', hours: 10),
            ],
          ),
        );

        final byId = {for (final r in result.rows) r.workerId: r};

        expect(byId['a']!.allocatedLostHours, 0.0);
        expect(byId['a']!.totalLostHours, closeTo(10, 1e-9));

        // 20h remaining across b (40h) and c (20h) only — two thirds / one third.
        expect(byId['b']!.allocatedLostHours, closeTo(13.3333333333, 1e-6));
        expect(byId['c']!.allocatedLostHours, closeTo(6.6666666667, 1e-6));
      });

      test('the remainder is still fully accounted for', () {
        final result = PayrollCalculator.calculate(
          employees: _employees({
            'a': 49.82,
            'b': 120.3,
            'c': 105.36,
            'd': 75.0,
          }),
          input: const PayrollInput(
            exchangeRate: 1375,
            salaryPoolUsd: 1548.87,
            totalUnclearedHours: 58.78,
            mode: DistributionMode.mixed,
            fixedDeductions: [
              FixedDeduction(workerId: 'c', workerName: 'c', hours: 12),
              FixedDeduction(workerId: 'a', workerName: 'a', hours: 4.5),
            ],
          ),
        );

        expect(
          result.rows.fold<double>(0, (s, r) => s + r.totalLostHours),
          closeTo(58.78, 1e-9),
          reason: 'no uncleared hour may be created or lost',
        );
        for (final id in ['a', 'c']) {
          expect(
            result.rows.firstWhere((r) => r.workerId == id).allocatedLostHours,
            0.0,
          );
        }
      });

      test('two named employees do not subsidise each other', () {
        // Both are named, so the whole remainder lands on the one worker who
        // is not — previously it was smeared back across all three.
        final result = PayrollCalculator.calculate(
          employees: _employees({'a': 30.0, 'b': 30.0, 'c': 40.0}),
          input: const PayrollInput(
            exchangeRate: 1000,
            salaryPoolUsd: 100,
            totalUnclearedHours: 25,
            mode: DistributionMode.mixed,
            fixedDeductions: [
              FixedDeduction(workerId: 'a', workerName: 'a', hours: 5),
              FixedDeduction(workerId: 'b', workerName: 'b', hours: 5),
            ],
          ),
        );

        final byId = {for (final r in result.rows) r.workerId: r};
        expect(byId['a']!.totalLostHours, closeTo(5, 1e-9));
        expect(byId['b']!.totalLostHours, closeTo(5, 1e-9));
        expect(byId['c']!.totalLostHours, closeTo(15, 1e-9));
      });

      test('being named no longer costs an employee part of their pay', () {
        // The money consequence: under the old behaviour the named employee
        // lost hours twice over, so their salary came out lower than the
        // shortfall attributed to them actually justified.
        PayrollCalculationResult run(List<FixedDeduction> fixed) =>
            PayrollCalculator.calculate(
              employees: _employees({'a': 50.0, 'b': 50.0}),
              input: PayrollInput(
                exchangeRate: 1000,
                salaryPoolUsd: 100,
                totalUnclearedHours: 20,
                mode: DistributionMode.mixed,
                fixedDeductions: fixed,
              ),
            );

        final named = run(const [
          FixedDeduction(workerId: 'a', workerName: 'a', hours: 10),
        ]);
        final byId = {for (final r in named.rows) r.workerId: r};

        // 10h named to a, 10h remaining onto b alone: both end on 40 net hours,
        // so an even split of the pool.
        expect(byId['a']!.netHours, closeTo(40, 1e-9));
        expect(byId['b']!.netHours, closeTo(40, 1e-9));
        expect(byId['a']!.salary, closeTo(byId['b']!.salary, 0.01));
      });

      test('everyone named leaves the remainder unassignable, and says so', () {
        final result = PayrollCalculator.calculate(
          employees: _employees({'a': 40.0, 'b': 40.0}),
          input: const PayrollInput(
            exchangeRate: 1000,
            salaryPoolUsd: 100,
            totalUnclearedHours: 30,
            mode: DistributionMode.mixed,
            fixedDeductions: [
              FixedDeduction(workerId: 'a', workerName: 'a', hours: 5),
              FixedDeduction(workerId: 'b', workerName: 'b', hours: 5),
            ],
          ),
        );

        expect(
          result.errors.any(
            (e) => e.message.contains('No employee is left to absorb'),
          ),
          isTrue,
          reason:
              'silently dropping 20h of uncleared time would change the pay',
        );
      });

      test('account-based lost hours exclusion reduces worker basis hours', () {
        final funsho = PayrollEmployeeInput(
          workerId: 'funsho',
          workerName: 'Funsho',
          actualHours: 6.0,
          accountHours: const {
            'Account 1': 3.0,
            'Account 2': 2.0,
            'Account 3': 1.0,
          },
        );
        final timmy = const PayrollEmployeeInput(
          workerId: 'timmy',
          workerName: 'Timmy',
          actualHours: 4.0,
        );

        final result = PayrollCalculator.calculate(
          employees: [funsho, timmy],
          input: const PayrollInput(
            exchangeRate: 1000,
            salaryPoolUsd: 100,
            totalUnclearedHours: 4.0,
            removedAccounts: {
              'funsho': [
                'Account 2',
              ], // 2 hours removed, so basis = 6 - 2 = 4 hours
            },
          ),
        );

        // Funsho basis = 4h, Timmy basis = 4h. Total shareable = 8h.
        // 4h lost hours split 50-50 (2h each).
        expect(result.rows[0].allocatedLostHours, closeTo(2.0, 1e-9));
        expect(result.rows[1].allocatedLostHours, closeTo(2.0, 1e-9));
      });
    },
  );

  group('PayrollCalculator — mixed mode', () {
    test('takes fixed hours off the top, then spreads the remainder', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'olaniyi': 25.0, 'bunmi': 75.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 58.78,
          mode: DistributionMode.mixed,
          fixedDeductions: [
            FixedDeduction(
              workerId: 'olaniyi',
              workerName: 'Olaniyi',
              hours: 12,
            ),
          ],
        ),
      );

      // 58.78 - 12 = 46.78 left to spread. Olaniyi's share of the shortfall
      // was already named explicitly, so the remainder falls entirely on
      // Bunmi — the only employee without a fixed entry.
      expect(result.summary.remainingLostHours, closeTo(46.78, 1e-9));
      expect(
        result.rows[0].allocatedLostHours,
        0.0,
        reason: 'a named employee must not also take a proportional share',
      );
      expect(result.rows[1].allocatedLostHours, closeTo(46.78, 1e-9));

      expect(result.rows[0].totalLostHours, closeTo(12.0, 1e-9));
      expect(result.rows[1].totalLostHours, closeTo(46.78, 1e-9));

      // The uncleared total is still fully accounted for.
      expect(
        result.rows.fold<double>(0, (s, r) => s + r.totalLostHours),
        closeTo(58.78, 1e-9),
      );
    });

    test('total lost hours reconcile back to the uncleared figure', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 49.82, 'b': 120.3, 'c': 105.36, 'd': 75.0}),
        input: const PayrollInput(
          exchangeRate: 1375,
          salaryPoolUsd: 1548.87,
          totalUnclearedHours: 58.78,
          mode: DistributionMode.mixed,
          fixedDeductions: [
            FixedDeduction(workerId: 'c', workerName: 'c', hours: 12),
          ],
        ),
      );

      expect(result.summary.totalLostHours, closeTo(58.78, 1e-9));
      expect(
        result.summary.totalNetHours,
        closeTo(result.summary.totalActualHours - 58.78, 1e-9),
      );
      expect(result.summary.salaryPoolNgn, 2129696.25);
      expect(result.isBalanced, isTrue);
    });
  });

  group('PayrollCalculator — exact pool reconciliation', () {
    test('awkward thirds still reconcile to the last kobo', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 1.0, 'b': 1.0, 'c': 1.0}),
        input: const PayrollInput(
          exchangeRate: 1,
          salaryPoolUsd: 100.0, // ₦100.00 ÷ 3 does not divide evenly
        ),
      );

      expect(_totalKobo(result), _poolKobo(result));
      expect(result.isBalanced, isTrue);

      // Largest-remainder keeps everyone within one kobo of exact.
      for (final row in result.rows) {
        expect((row.salary - 33.3333).abs() < 0.01, isTrue);
      }
    });

    test('holds across many employees with messy hours', () {
      final hours = <String, double>{};
      for (var i = 0; i < 47; i++) {
        hours['w$i'] = 3.17 + i * 1.29;
      }

      final result = PayrollCalculator.calculate(
        employees: _employees(hours),
        input: const PayrollInput(
          exchangeRate: 1375.33,
          salaryPoolUsd: 1548.87,
          totalUnclearedHours: 58.78,
          mode: DistributionMode.mixed,
          fixedDeductions: [
            FixedDeduction(workerId: 'w3', workerName: 'w3', hours: 12.5),
            FixedDeduction(workerId: 'w11', workerName: 'w11', hours: 4.25),
          ],
        ),
      );

      expect(_totalKobo(result), _poolKobo(result));
      expect(result.isBalanced, isTrue);
    });

    test('reconciles across a wide sweep of pool values', () {
      for (var cents = 1; cents <= 400; cents++) {
        final result = PayrollCalculator.calculate(
          employees: _employees({'a': 12.34, 'b': 56.78, 'c': 90.12, 'd': 3.4}),
          input: PayrollInput(
            exchangeRate: 1,
            salaryPoolUsd: cents / 100,
            totalUnclearedHours: 7.77,
          ),
        );
        expect(
          _totalKobo(result),
          _poolKobo(result),
          reason: 'failed to reconcile at pool of $cents kobo',
        );
      }
    });

    test('no employee is ever handed a negative salary', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 0.01, 'b': 500.0, 'c': 0.02}),
        input: const PayrollInput(exchangeRate: 1, salaryPoolUsd: 0.03),
      );

      for (final row in result.rows) {
        expect(row.salary >= 0, isTrue);
      }
      expect(_totalKobo(result), _poolKobo(result));
    });
  });

  group('PayrollCalculator — boundary conditions', () {
    test('zero uncleared hours means nobody loses time', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 10.0, 'b': 20.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 30,
          totalUnclearedHours: 0,
        ),
      );

      expect(result.summary.totalLostHours, 0.0);
      expect(result.summary.totalNetHours, 30.0);
      expect(result.hasErrors, isFalse);
      expect(_totalKobo(result), _poolKobo(result));
    });

    test('zero salary pool pays everyone zero and still balances', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 10.0, 'b': 20.0}),
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 0),
      );

      expect(result.summary.salaryPoolNgn, 0.0);
      for (final row in result.rows) {
        expect(row.salary, 0.0);
      }
      expect(result.isBalanced, isTrue);
    });

    test('a single employee takes the entire pool', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'solo': 37.42}),
        input: const PayrollInput(
          exchangeRate: 1375,
          salaryPoolUsd: 1548.87,
          totalUnclearedHours: 5.5,
        ),
      );

      expect(result.rows.single.salary, 2129696.25);
      expect(result.isBalanced, isTrue);
    });

    test('no employees yields an empty, error-flagged result', () {
      final result = PayrollCalculator.calculate(
        employees: const [],
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 100),
      );

      expect(result.rows, isEmpty);
      expect(result.summary.totalWorkers, 0);
      expect(result.hasErrors, isTrue);
    });

    test('net hours clamp at zero rather than going negative', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 10.0, 'b': 90.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 20,
          mode: DistributionMode.mixed,
          // 'a' loses more than they worked once allocation is added.
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 9.5),
          ],
        ),
      );

      expect(result.rows[0].netHours >= 0, isTrue);
      for (final row in result.rows) {
        expect(row.netHours >= 0, isTrue);
      }
    });

    test('zero total hours does not divide by zero', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 0.0, 'b': 0.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 0,
        ),
      );

      for (final row in result.rows) {
        expect(row.allocatedLostHours.isNaN, isFalse);
        expect(row.salary.isNaN, isFalse);
        expect(row.salary, 0.0);
      }
    });

    test(
      'an undistributable pool is reported rather than silently dropped',
      () {
        final result = PayrollCalculator.calculate(
          employees: _employees({'a': 10.0}),
          input: const PayrollInput(
            exchangeRate: 1000,
            salaryPoolUsd: 100,
            totalUnclearedHours: 10,
            mode: DistributionMode.mixed,
            fixedDeductions: [
              FixedDeduction(workerId: 'a', workerName: 'a', hours: 10),
            ],
          ),
        );

        expect(result.summary.totalNetHours, 0.0);
        expect(
          result.errors.any((e) => e.message.contains('cannot be distributed')),
          isTrue,
        );
      },
    );
  });

  group('PayrollCalculator — input sanitisation', () {
    test('NaN and infinity never reach the output', () {
      final result = PayrollCalculator.calculate(
        employees: [
          PayrollEmployeeInput(
            workerId: 'a',
            workerName: 'a',
            actualHours: double.nan,
          ),
          PayrollEmployeeInput(
            workerId: 'b',
            workerName: 'b',
            actualHours: double.infinity,
          ),
          const PayrollEmployeeInput(
            workerId: 'c',
            workerName: 'c',
            actualHours: 10,
          ),
        ],
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 100),
      );

      for (final row in result.rows) {
        expect(row.actualHours.isFinite, isTrue);
        expect(row.netHours.isFinite, isTrue);
        expect(row.salary.isFinite, isTrue);
      }
      expect(result.summary.totalActualHours, 10.0);
      expect(_totalKobo(result), _poolKobo(result));
    });

    test('negative hours are treated as zero', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': -50.0, 'b': 10.0}),
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 100),
      );

      expect(result.rows[0].actualHours, 0.0);
      expect(result.summary.totalActualHours, 10.0);
    });

    test('parseInput strips currency formatting', () {
      expect(PayrollCalculator.parseInput('₦1,375.50'), 1375.50);
      expect(PayrollCalculator.parseInput('1 548.87'), 1548.87);
      expect(PayrollCalculator.parseInput(''), 0.0);
      expect(PayrollCalculator.parseInput('abc'), 0.0);
    });
  });

  group('PayrollCalculator — validation', () {
    test('rejects a non-positive exchange rate', () {
      final issues = PayrollCalculator.validate(
        employees: _employees({'a': 10.0}),
        input: const PayrollInput(exchangeRate: 0, salaryPoolUsd: 100),
      );
      expect(issues.any((i) => i.message.contains('Exchange rate')), isTrue);
    });

    test('rejects uncleared hours above total actual hours', () {
      final issues = PayrollCalculator.validate(
        employees: _employees({'a': 10.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 50,
        ),
      );
      expect(issues.any((i) => i.message.contains('cannot exceed')), isTrue);
    });

    test('rejects a fixed deduction larger than the employee worked', () {
      final issues = PayrollCalculator.validate(
        employees: _employees({'a': 10.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 10,
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 25),
          ],
        ),
      );
      expect(
        issues.any((i) => i.message.contains('exceeds their actual hours')),
        isTrue,
      );
    });

    test('rejects fixed deductions exceeding total uncleared hours', () {
      final issues = PayrollCalculator.validate(
        employees: _employees({'a': 100.0, 'b': 100.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 10,
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 8),
            FixedDeduction(workerId: 'b', workerName: 'b', hours: 8),
          ],
        ),
      );
      expect(
        issues.any((i) => i.message.contains('exceed the total uncleared')),
        isTrue,
      );
    });

    test('flags a duplicate employee in fixed deductions', () {
      final issues = PayrollCalculator.validate(
        employees: _employees({'a': 100.0}),
        input: const PayrollInput(
          exchangeRate: 1000,
          salaryPoolUsd: 100,
          totalUnclearedHours: 30,
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 5),
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 6),
          ],
        ),
      );
      expect(issues.any((i) => i.message.contains('more than once')), isTrue);
    });

    test('a clean configuration produces no issues', () {
      final issues = PayrollCalculator.validate(
        employees: _employees({'a': 100.0, 'b': 50.0}),
        input: const PayrollInput(
          exchangeRate: 1375,
          salaryPoolUsd: 1548.87,
          totalUnclearedHours: 20,
          fixedDeductions: [
            FixedDeduction(workerId: 'a', workerName: 'a', hours: 12),
          ],
        ),
      );
      expect(issues, isEmpty);
    });
  });

  group('PayrollCalculator — per-row UI state', () {
    test('payment status and remarks survive recalculation', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 10.0, 'b': 20.0}),
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 30),
        statuses: {'a': PayrollPaymentStatus.paid},
        remarks: {'b': 'Paid by transfer'},
      );

      expect(result.rows[0].paymentStatus, PayrollPaymentStatus.paid);
      expect(result.rows[1].paymentStatus, PayrollPaymentStatus.pending);
      expect(result.rows[1].remarks, 'Paid by transfer');
    });

    test('rows default to pending when no status is supplied', () {
      final result = PayrollCalculator.calculate(
        employees: _employees({'a': 10.0}),
        input: const PayrollInput(exchangeRate: 1000, salaryPoolUsd: 10),
      );

      expect(result.rows.single.paymentStatus, PayrollPaymentStatus.pending);
      expect(result.rows.single.paymentStatus.isPaid, isFalse);
    });

    test('legacy status values from old snapshots read as pending', () {
      // Snapshots written before the current 5-state workflow existed can
      // still hold these ('unpaid' from the original two-value enum, plus
      // even older values); none of them should be mistaken for paid.
      for (final legacy in ['unpaid', 'partial', 'overdue', 'nonsense', '']) {
        expect(
          PayrollPaymentStatus.fromString(legacy),
          PayrollPaymentStatus.pending,
          reason: 'legacy value "$legacy" should not read as paid',
        );
      }

      expect(
        PayrollPaymentStatus.fromString('paid'),
        PayrollPaymentStatus.paid,
      );
      expect(
        PayrollPaymentStatus.fromString('Paid'),
        PayrollPaymentStatus.paid,
      );
      expect(PayrollPaymentStatus.paid.isPaid, isTrue);
      expect(PayrollPaymentStatus.partiallyPaid.isPaid, isFalse);
      expect(PayrollPaymentStatus.processing.isPaid, isFalse);
      expect(PayrollPaymentStatus.cancelled.isPaid, isFalse);
    });
  });
}
