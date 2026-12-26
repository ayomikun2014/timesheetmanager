import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/core/services/abstract_db_service.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_scope.dart';
import 'package:timesheetmanager/features/payroll/providers/payroll_distribution_provider.dart';
import 'package:timesheetmanager/features/projects/models/project_model.dart';

/// Stands in for Firestore, keeping one stored [PayrollInput] per payroll run
/// so the tests can assert that figures land against the right project and
/// period, and survive a fresh provider (a new browser, another device, or a
/// re-login).
class _FakeDb implements AbstractDatabaseService {
  _FakeDb({Map<String, PayrollInput>? seed}) : store = {...?seed};

  /// Keyed by [PayrollScope.storageKey], the same way Firestore files them.
  final Map<String, PayrollInput> store;
  final List<String> writes = [];
  bool failWrites = false;

  final _controllers = <String, StreamController<PayrollInput>>{};

  @override
  Stream<PayrollInput> streamPayrollInputFor(PayrollScope scope) {
    final controller = _controllers.putIfAbsent(
      scope.storageKey,
      () => StreamController<PayrollInput>.broadcast(),
    );
    return controller.stream;
  }

  /// Pushes a change made elsewhere — another admin, or the same admin in a
  /// second tab.
  void pushRemote(PayrollScope scope, PayrollInput input) {
    store[scope.storageKey] = input;
    _controllers[scope.storageKey]?.add(input);
  }

  @override
  Future<PayrollInput> getPayrollInputFor(PayrollScope scope) async =>
      store[scope.storageKey] ?? const PayrollInput();

  @override
  Future<PayrollInput?> getLegacyPayrollInputFor(PayrollScope scope) async =>
      null;

  @override
  Future<void> savePayrollInputFor(
    PayrollScope scope,
    PayrollInput input,
  ) async {
    if (failWrites) throw Exception('offline');
    writes.add(scope.storageKey);
    store[scope.storageKey] = input;
  }

  @override
  Future<void> clearPayrollInputFor(PayrollScope scope) async {
    store.remove(scope.storageKey);
  }

  @override
  Stream<Set<String>> streamPaidWorkerIds(PayrollScope scope) =>
      const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _hedgehog = ProjectModel(
  projectId: 'hedgehog',
  name: 'Hedgehog',
  createdAt: DateTime(2026, 1, 5),
);

final _diamond = ProjectModel(
  projectId: 'diamond',
  name: 'Diamond',
  payCycle: PayCycle.biweekly,
  anchorMonday: DateTime(2026, 7, 27),
  createdAt: DateTime(2026, 1, 5),
);

/// A weekly run on the default project — what these tests mean by "a week".
PayrollScope scope(String weekId) =>
    PayrollScope.fromPeriodId(_hedgehog, weekId);

/// Where that run's figures are filed.
String key(String weekId) => scope(weekId).storageKey;

/// Auto-save is debounced, so tests have to let the timer fire.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 750));

void main() {
  group('per-run payroll input', () {
    test('figures entered for one week do not leak into another', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setExchangeRate(1500);
      provider.setSalaryPoolUsd(100);
      await _settle();

      await provider.watchPayrollInputFor(scope('2026-W32'));

      expect(
        provider.input.exchangeRate,
        0,
        reason: 'a new week must start from defaults, not the last week',
      );
      expect(provider.input.salaryPoolUsd, 0);
      expect(db.store[key('2026-W31')]!.exchangeRate, 1500);
    });

    test('returning to a week restores exactly what was entered', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setExchangeRate(1500);
      provider.setSalaryPoolUsd(250);
      provider.setDeductionFee(500);
      await _settle();

      await provider.watchPayrollInputFor(scope('2026-W32'));
      await provider.watchPayrollInputFor(scope('2026-W31'));

      expect(provider.input.exchangeRate, 1500);
      expect(provider.input.salaryPoolUsd, 250);
      expect(provider.input.deductionFee, 500);
    });

    test(
      'a brand new provider sees the saved figures — the case of logging out, '
      'clearing browser data, or opening another device',
      () async {
        final db = _FakeDb();

        final first = PayrollDistributionProvider(db: db);
        await first.watchPayrollInputFor(scope('2026-W31'));
        first.setExchangeRate(1500);
        first.setTotalUnclearedHours(12);
        await _settle();
        first.dispose();

        // Nothing carried over in memory: same backend, fresh client.
        final second = PayrollDistributionProvider(db: db);
        addTearDown(second.dispose);
        await second.watchPayrollInputFor(scope('2026-W31'));

        expect(second.input.exchangeRate, 1500);
        expect(second.input.totalUnclearedHours, 12);
      },
    );

    test('fixed deductions are saved per week too', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.addFixedDeduction(
        const FixedDeduction(workerId: 'w1', workerName: 'Funsho', hours: 3),
      );
      await _settle();

      await provider.watchPayrollInputFor(scope('2026-W32'));
      expect(provider.input.fixedDeductions, isEmpty);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      expect(provider.input.fixedDeductions.single.workerName, 'Funsho');
      expect(provider.input.fixedDeductions.single.hours, 3);
    });

    test('a burst of typing collapses into a single write', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setExchangeRate(1);
      provider.setExchangeRate(15);
      provider.setExchangeRate(150);
      provider.setExchangeRate(1500);
      await _settle();

      expect(db.writes.length, 1, reason: 'debounced to one write');
      expect(db.store[key('2026-W31')]!.exchangeRate, 1500);
    });

    test(
      'switching week flushes a pending edit instead of dropping it',
      () async {
        final db = _FakeDb();
        final provider = PayrollDistributionProvider(db: db);
        addTearDown(provider.dispose);

        await provider.watchPayrollInputFor(scope('2026-W31'));
        provider.setExchangeRate(1500);
        // Switch immediately, while the debounce timer is still pending.
        await provider.watchPayrollInputFor(scope('2026-W32'));

        expect(db.store[key('2026-W31')]?.exchangeRate, 1500);
        expect(
          db.store.containsKey(key('2026-W32')),
          isFalse,
          reason:
              "the outgoing week's edit must not be written to the new week",
        );
      },
    );

    test('save state reports failure so a lost edit is visible', () async {
      final db = _FakeDb()..failWrites = true;
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setExchangeRate(1500);
      await _settle();

      expect(provider.saveState, PayrollSaveState.failed);
      expect(provider.lastError, isNotNull);
    });

    test('a successful save reports saved', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setExchangeRate(1500);
      await _settle();

      expect(provider.saveState, PayrollSaveState.saved);
      expect(provider.lastError, isNull);
    });

    test('clearing one week leaves other weeks untouched', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setExchangeRate(1500);
      await _settle();

      await provider.watchPayrollInputFor(scope('2026-W32'));
      provider.setExchangeRate(1600);
      await _settle();

      provider.clearInputs();
      await _settle();

      expect(db.store.containsKey(key('2026-W32')), isFalse);
      expect(db.store[key('2026-W31')]!.exchangeRate, 1500);
    });

    test('a change made in another tab flows in', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      final before = provider.inputVersion;

      db.pushRemote(scope('2026-W31'), const PayrollInput(exchangeRate: 1750));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(provider.input.exchangeRate, 1750);
      expect(
        provider.inputVersion,
        greaterThan(before),
        reason: 'the screen refills its text fields off this counter',
      );
    });

    test('two projects paying the same week keep separate figures', () async {
      // The case that made this change necessary: one week, two projects,
      // two different pools. Sharing a key would have paid one project out of
      // the other's budget.
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      await provider.watchPayrollInputFor(scope('2026-W31'));
      provider.setSalaryPoolUsd(400);
      await _settle();

      await provider.watchPayrollInputFor(
        PayrollScope.fromPeriodId(_diamond, '2026-W31'),
      );
      expect(
        provider.input.salaryPoolUsd,
        0,
        reason: "another project's pool must not carry over",
      );

      provider.setSalaryPoolUsd(900);
      await _settle();

      await provider.watchPayrollInputFor(scope('2026-W31'));
      expect(provider.input.salaryPoolUsd, 400);
    });

    test('a fortnightly run is filed under the week it opens in', () async {
      final db = _FakeDb();
      final provider = PayrollDistributionProvider(db: db);
      addTearDown(provider.dispose);

      final fortnight = PayrollScope.fromPeriodId(_diamond, '2026-W31');
      expect(fortnight.weekIds, ['2026-W31', '2026-W32']);

      await provider.watchPayrollInputFor(fortnight);
      provider.setExchangeRate(1500);
      await _settle();

      expect(db.store['diamond__2026-W31']!.exchangeRate, 1500);

      // Opening the fortnight from its second week is the same run, not a new
      // one, so the figures are already there.
      await provider.watchPayrollInputFor(scope('2026-W30'));
      await provider.watchPayrollInputFor(
        PayrollScope.fromPeriodId(_diamond, '2026-W32'),
      );
      expect(provider.input.exchangeRate, 1500);
    });

    test(
      'an echo of the figures already on screen does not bump the version',
      () async {
        final db = _FakeDb();
        final provider = PayrollDistributionProvider(db: db);
        addTearDown(provider.dispose);

        await provider.watchPayrollInputFor(scope('2026-W31'));
        db.pushRemote(
          scope('2026-W31'),
          const PayrollInput(exchangeRate: 1750),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final settled = provider.inputVersion;
        // The same values arriving again must be recognised as unchanged,
        // otherwise the screen would refill mid-typing.
        db.pushRemote(
          scope('2026-W31'),
          const PayrollInput(exchangeRate: 1750),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(provider.inputVersion, settled);
      },
    );
  });

  group('PayrollInput value equality', () {
    test('same figures compare equal, including fixed deductions', () {
      const a = PayrollInput(
        exchangeRate: 1500,
        fixedDeductions: [
          FixedDeduction(workerId: 'w1', workerName: 'Funsho', hours: 2),
        ],
      );
      const b = PayrollInput(
        exchangeRate: 1500,
        fixedDeductions: [
          FixedDeduction(workerId: 'w1', workerName: 'Funsho', hours: 2),
        ],
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('a changed deduction makes them unequal', () {
      const a = PayrollInput(
        fixedDeductions: [
          FixedDeduction(workerId: 'w1', workerName: 'Funsho', hours: 2),
        ],
      );
      const b = PayrollInput(
        fixedDeductions: [
          FixedDeduction(workerId: 'w1', workerName: 'Funsho', hours: 3),
        ],
      );

      expect(a, isNot(b));
    });
  });
}
