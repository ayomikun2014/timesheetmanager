import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/core/services/abstract_db_service.dart';
import 'package:timesheetmanager/features/admin/providers/payroll_provider.dart';
import 'package:timesheetmanager/features/auth/models/worker_model.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_scope.dart';
import 'package:timesheetmanager/features/projects/models/pay_period.dart';
import 'package:timesheetmanager/features/projects/models/project_model.dart';
import 'package:timesheetmanager/features/worker/models/job_submission_model.dart';

/// Serves workers and submissions spanning two projects and three weeks, so a
/// period-scoped total can be checked against a figure worked out by hand.
class _FakeDb implements AbstractDatabaseService {
  _FakeDb({required this.workers, required this.submissions});

  final List<WorkerModel> workers;
  final List<JobSubmissionModel> submissions;

  @override
  Stream<List<WorkerModel>> streamAllWorkers() => Stream.value(workers);

  @override
  Stream<List<JobSubmissionModel>> streamAllSubmissions() =>
      Stream.value(submissions);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WorkerModel _worker(String id) => WorkerModel(
  workerId: id,
  username: id,
  workerCode: id,
  active: true,
  createdAt: DateTime(2026, 1, 1),
);

/// 2026-W31 opens Mon 27 Jul; W32 opens Mon 3 Aug; W30 opens Mon 20 Jul.
DateTime _mondayOf(String weekId) => switch (weekId) {
  '2026-W30' => DateTime(2026, 7, 20),
  '2026-W31' => DateTime(2026, 7, 27),
  '2026-W32' => DateTime(2026, 8, 3),
  '2026-W33' => DateTime(2026, 8, 10),
  _ => DateTime(2026, 7, 27),
};

JobSubmissionModel _submission({
  required String workerId,
  required String weekId,
  required String project,
  required int minutes,
  String account = 'Alpha',
  int jobs = 1,
  String? projectId,
}) {
  final date = _mondayOf(weekId);
  return JobSubmissionModel(
    submissionId: '$weekId-$workerId-$project-$account-$minutes',
    workerId: workerId,
    workerCode: workerId,
    username: workerId,
    weekId: weekId,
    date: date,
    entries: [JobEntry(jobs: jobs, minutesPerJob: minutes ~/ jobs)],
    jobsCompleted: jobs,
    totalMinutes: minutes,
    decimalHours: minutes / 60.0,
    account: account,
    project: project,
    projectId: projectId,
    createdAt: date,
    updatedAt: date,
  );
}

final hedgehog = ProjectModel(
  projectId: 'hedgehog',
  name: 'Hedgehog',
  createdAt: DateTime(2026, 1, 5),
);

final diamond = ProjectModel(
  projectId: 'diamond',
  name: 'Diamond',
  payCycle: PayCycle.biweekly,
  anchorMonday: DateTime(2026, 7, 27),
  createdAt: DateTime(2026, 1, 5),
);

PayrollScope scopeFor(ProjectModel project, String weekId) =>
    PayrollScope.forDate(project, _mondayOf(weekId));

Future<PayrollProvider> _providerWith(_FakeDb db) async {
  final provider = PayrollProvider(db: db);
  await Future<void>.delayed(const Duration(milliseconds: 20));
  return provider;
}

void main() {
  late _FakeDb db;

  setUp(() {
    db = _FakeDb(
      workers: [_worker('w1'), _worker('w2')],
      submissions: [
        // Hedgehog, W31: 60 + 30 minutes.
        _submission(
          workerId: 'w1',
          weekId: '2026-W31',
          project: 'Hedgehog',
          minutes: 60,
        ),
        _submission(
          workerId: 'w2',
          weekId: '2026-W31',
          project: 'Hedgehog',
          minutes: 30,
        ),
        // Hedgehog, W32: 45 minutes — a different week, so a different run.
        _submission(
          workerId: 'w1',
          weekId: '2026-W32',
          project: 'Hedgehog',
          minutes: 45,
        ),
        // Diamond, W31 and W32 — both halves of one fortnight.
        _submission(
          workerId: 'w1',
          weekId: '2026-W31',
          project: 'Diamond',
          minutes: 120,
          account: 'Beta',
        ),
        _submission(
          workerId: 'w1',
          weekId: '2026-W32',
          project: 'Diamond',
          minutes: 60,
          account: 'Beta',
        ),
      ],
    );
  });

  group('A payroll run sees only its own project', () {
    test('hours from another project never enter the run', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      // w1 worked 60m on Hedgehog and 120m on Diamond in W31. Hedgehog's run
      // must see only the 60.
      final rows = provider.payrollRowsForPeriod(
        scopeFor(hedgehog, '2026-W31'),
      );
      final w1 = rows.firstWhere((r) => r['worker'].workerId == 'w1');

      expect(w1['actualHours'], 1.0);
      expect(
        provider.hoursFormattedForPeriod(scopeFor(hedgehog, '2026-W31')),
        '1h 30m',
      );
    });

    test('submissions are filtered by project as well as period', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      final subs = provider.submissionsForPeriod(
        scopeFor(hedgehog, '2026-W31'),
      );

      expect(subs.length, 2);
      expect(subs.every((s) => s.projectId == 'hedgehog'), isTrue);
    });

    test('a worker on two projects appears in both runs, separately', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      final onHedgehog = provider
          .payrollRowsForPeriod(scopeFor(hedgehog, '2026-W31'))
          .firstWhere((r) => r['worker'].workerId == 'w1');
      final onDiamond = provider
          .payrollRowsForPeriod(scopeFor(diamond, '2026-W31'))
          .firstWhere((r) => r['worker'].workerId == 'w1');

      expect(onHedgehog['actualHours'], 1.0);
      // Diamond is fortnightly: 120m in W31 plus 60m in W32.
      expect(onDiamond['actualHours'], 3.0);
    });
  });

  group('A fortnightly run covers both of its weeks', () {
    test('totals span the whole period', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      final scope = scopeFor(diamond, '2026-W31');
      expect(scope.weekIds, ['2026-W31', '2026-W32']);
      expect(provider.hoursFormattedForPeriod(scope), '3h');
      expect(provider.submissionsForPeriod(scope).length, 2);
    });

    test('the second week resolves to the same run, not a new one', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(
        provider.submissionsForPeriod(scopeFor(diamond, '2026-W32')).length,
        provider.submissionsForPeriod(scopeFor(diamond, '2026-W31')).length,
      );
    });

    test('a weekly project on the same weeks stays split in two', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(
        provider.hoursFormattedForPeriod(scopeFor(hedgehog, '2026-W31')),
        '1h 30m',
      );
      expect(
        provider.hoursFormattedForPeriod(scopeFor(hedgehog, '2026-W32')),
        '45m',
      );
    });
  });

  group('Submissions written before projects had ids', () {
    test('are matched by the slug of the name they were saved with', () async {
      final legacyDb = _FakeDb(
        workers: [_worker('w1')],
        submissions: [
          _submission(
            workerId: 'w1',
            weekId: '2026-W31',
            project: 'Hedgehog',
            minutes: 90,
          ),
        ],
      );
      final provider = await _providerWith(legacyDb);
      addTearDown(provider.dispose);

      expect(
        provider.hoursFormattedForPeriod(scopeFor(hedgehog, '2026-W31')),
        '1h 30m',
      );
    });
  });

  group('Work that belongs to no known project', () {
    test('is reported rather than silently dropped from every run', () async {
      // A deleted project leaves submissions pointing at an id nothing
      // matches. Those are real logged hours, so payroll has to be able to
      // say they exist instead of quietly paying nobody for them.
      final orphanDb = _FakeDb(
        workers: [_worker('w1')],
        submissions: [
          _submission(
            workerId: 'w1',
            weekId: '2026-W31',
            project: 'Hedgehog',
            minutes: 60,
          ),
          _submission(
            workerId: 'w1',
            weekId: '2026-W31',
            project: 'Deleted Thing',
            minutes: 75,
          ),
        ],
      );
      final provider = await _providerWith(orphanDb);
      addTearDown(provider.dispose);

      final orphans = provider.submissionsWithUnknownProject([
        hedgehog,
        diamond,
      ], PayPeriod.forDate(hedgehog, _mondayOf('2026-W31')).weekIds);

      expect(orphans.length, 1);
      expect(orphans.single.project, 'Deleted Thing');
      expect(orphans.single.totalMinutes, 75);
    });

    test('none are reported when every project is known', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(
        provider.submissionsWithUnknownProject(
          [hedgehog, diamond],
          ['2026-W31', '2026-W32'],
        ),
        isEmpty,
      );
    });
  });

  group('Period options', () {
    test('offers periods on the project own grid, newest first', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      final weekly = provider.availablePeriodsFor(hedgehog);
      final fortnightly = provider.availablePeriodsFor(diamond);

      expect(weekly.every((p) => p.weeks == 1), isTrue);
      expect(fortnightly.every((p) => p.weeks == 2), isTrue);

      // Weeks that were actually worked are offered.
      expect(weekly.map((p) => p.id), contains('2026-W31'));
      expect(weekly.map((p) => p.id), contains('2026-W32'));
      // Diamond's two weeks collapse into the single fortnight that holds
      // them, rather than being offered as two separate runs.
      expect(fortnightly.map((p) => p.id), contains('2026-W31'));
      expect(fortnightly.map((p) => p.id), isNot(contains('2026-W32')));

      for (var i = 1; i < weekly.length; i++) {
        expect(weekly[i].start.isBefore(weekly[i - 1].start), isTrue);
      }
    });
  });
}
