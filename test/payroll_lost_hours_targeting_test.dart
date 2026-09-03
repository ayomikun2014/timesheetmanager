import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';

/// Three workers. Funsho works three accounts (20 + 40 + 49 = 109h) — the
/// case that prompted per-account targeting.
const _funsho = PayrollEmployeeInput(
  workerId: 'w1',
  workerName: 'Funsho',
  actualHours: 109,
  accountHours: {'Alpha': 20, 'Beta': 40, 'Gamma': 49},
);

const _ada = PayrollEmployeeInput(
  workerId: 'w2',
  workerName: 'Ada',
  actualHours: 50,
  accountHours: {'Alpha': 50},
);

/// Joined this week, so has no share in last week's shortfall.
const _newJoiner = PayrollEmployeeInput(
  workerId: 'w3',
  workerName: 'Chidi',
  actualHours: 41,
  accountHours: {'Beta': 41},
);

const _employees = [_funsho, _ada, _newJoiner];

PayrollCalculationResult _run(PayrollInput input) =>
    PayrollCalculator.calculate(employees: _employees, input: input);

PayrollEmployeeResult _row(PayrollCalculationResult r, String name) =>
    r.rows.firstWhere((e) => e.workerName == name);

const _base = PayrollInput(
  exchangeRate: 1000,
  salaryPoolUsd: 100,
  totalUnclearedHours: 20,
  deductionFee: 0,
);

void main() {
  group('excluding a worker from the split', () {
    test('an excluded worker absorbs none of the shortfall', () {
      final result = _run(_base.copyWith(excludedWorkerIds: ['w3']));

      expect(_row(result, 'Chidi').allocatedLostHours, 0);
      expect(
        _row(result, 'Chidi').netHours,
        41,
        reason: 'a new joiner keeps every hour they worked',
      );
    });

    test('the shortfall still lands in full, on everyone else', () {
      final result = _run(_base.copyWith(excludedWorkerIds: ['w3']));

      final allocated = result.rows.fold<double>(
        0,
        (s, r) => s + r.allocatedLostHours,
      );
      expect(
        allocated,
        closeTo(20, 0.0001),
        reason: 'excluding shifts the burden, it does not shrink it',
      );
    });

    test('it is split between the remaining two by their hours', () {
      final result = _run(_base.copyWith(excludedWorkerIds: ['w3']));

      // Funsho 109h and Ada 50h share 20h across 159h of basis.
      expect(
        _row(result, 'Funsho').allocatedLostHours,
        closeTo(20 * 109 / 159, 0.0001),
      );
      expect(
        _row(result, 'Ada').allocatedLostHours,
        closeTo(20 * 50 / 159, 0.0001),
      );
    });

    test('excluding everyone is reported rather than silently dropped', () {
      final result = _run(
        _base.copyWith(excludedWorkerIds: ['w1', 'w2', 'w3']),
      );

      expect(result.issues, isNotEmpty);
      expect(
        result.issues.map((i) => i.message).join(' '),
        contains('No employee is left to absorb'),
      );
    });
  });

  group('per-account fixed hours', () {
    test('removing 4h from one account charges the worker exactly 4h', () {
      final result = _run(
        _base.copyWith(
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Gamma',
              hours: 4,
            ),
          ],
        ),
      );

      final funsho = _row(result, 'Funsho');
      expect(funsho.fixedLostHours, 4);
      expect(
        funsho.allocatedLostHours,
        0,
        reason: 'a manually handled worker does not also share the remainder',
      );
      expect(funsho.netHours, 109 - 4);
    });

    test('the untouched accounts are left alone', () {
      final result = _run(
        _base.copyWith(
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Gamma',
              hours: 4,
            ),
          ],
        ),
      );

      // 20 + 40 survive untouched; only Gamma gave up hours.
      expect(_row(result, 'Funsho').netHours, 105);
    });

    test('the remaining 16h goes to the others', () {
      final result = _run(
        _base.copyWith(
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Gamma',
              hours: 4,
            ),
          ],
        ),
      );

      final others =
          _row(result, 'Ada').allocatedLostHours +
          _row(result, 'Chidi').allocatedLostHours;
      expect(others, closeTo(16, 0.0001));
    });

    test('more hours than the account holds is refused', () {
      final result = _run(
        _base.copyWith(
          totalUnclearedHours: 60,
          fixedDeductions: [
            // Alpha only has 20h.
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Alpha',
              hours: 40,
            ),
          ],
        ),
      );

      expect(
        result.issues.map((i) => i.message).join(' '),
        contains('only worked 20.0h on Alpha'),
      );
    });

    test('one entry per account is allowed for the same worker', () {
      final result = _run(
        _base.copyWith(
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Alpha',
              hours: 3,
            ),
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Beta',
              hours: 5,
            ),
          ],
        ),
      );

      expect(
        result.issues.map((i) => i.message).join(' '),
        isNot(contains('more than one entry')),
      );
      expect(_row(result, 'Funsho').fixedLostHours, 8);
    });

    test('two entries on the same account are flagged', () {
      final result = _run(
        _base.copyWith(
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Alpha',
              hours: 3,
            ),
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              account: 'Alpha',
              hours: 5,
            ),
          ],
        ),
      );

      expect(
        result.issues.map((i) => i.message).join(' '),
        contains('more than one entry for Alpha'),
      );
    });
  });

  group('choosing which accounts form the basis', () {
    test('weight comes from the chosen accounts only', () {
      final result = _run(
        _base.copyWith(
          // Removing Alpha (20h) and Beta (40h) leaves Gamma (49h) as basis.
          removedAccounts: {
            'w1': ['Alpha', 'Beta'],
          },
        ),
      );

      // Basis: Funsho 49 + Ada 50 + Chidi 41 = 140.
      expect(
        _row(result, 'Funsho').allocatedLostHours,
        closeTo(20 * 49 / 140, 0.0001),
      );
      expect(
        _row(result, 'Ada').allocatedLostHours,
        closeTo(20 * 50 / 140, 0.0001),
      );
    });

    test('narrowing the basis still deducts from their full hours', () {
      final result = _run(
        _base.copyWith(
          removedAccounts: {
            'w1': ['Alpha', 'Beta'],
          },
        ),
      );

      final funsho = _row(result, 'Funsho');
      expect(funsho.netHours, closeTo(109 - funsho.allocatedLostHours, 0.0001));
    });

    test('the whole shortfall is still absorbed', () {
      final result = _run(
        _base.copyWith(
          removedAccounts: {
            'w1': ['Alpha', 'Beta'],
          },
        ),
      );

      expect(
        result.rows.fold<double>(0, (s, r) => s + r.allocatedLostHours),
        closeTo(20, 0.0001),
      );
    });
  });

  group('defaults are unchanged', () {
    test('no exclusions and no basis reproduces plain proportional split', () {
      final result = _run(_base);

      // 20h over the full 200h worked.
      expect(
        _row(result, 'Funsho').allocatedLostHours,
        closeTo(20 * 109 / 200, 0.0001),
      );
      expect(
        _row(result, 'Ada').allocatedLostHours,
        closeTo(20 * 50 / 200, 0.0001),
      );
      expect(
        _row(result, 'Chidi').allocatedLostHours,
        closeTo(20 * 41 / 200, 0.0001),
      );
    });

    test('an account-less fixed entry behaves as it always did', () {
      final result = _run(
        _base.copyWith(
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w1',
              workerName: 'Funsho',
              hours: 4,
            ),
          ],
        ),
      );

      expect(_row(result, 'Funsho').fixedLostHours, 4);
      expect(_row(result, 'Funsho').allocatedLostHours, 0);
    });
  });

  group('money still reconciles', () {
    test('shares sum to the pool exactly with every control in play', () {
      final result = _run(
        _base.copyWith(
          excludedWorkerIds: ['w3'],
          basisAccounts: {
            'w1': ['Gamma'],
          },
          fixedDeductions: [
            const FixedDeduction(
              workerId: 'w2',
              workerName: 'Ada',
              account: 'Alpha',
              hours: 6,
            ),
          ],
        ),
      );

      final allocated = result.rows.fold<double>(0, (s, r) => s + r.salary);
      expect(allocated, closeTo(result.summary.payrollPoolNgn, 0.005));
      expect(result.isBalanced, isTrue);
    });
  });
}
