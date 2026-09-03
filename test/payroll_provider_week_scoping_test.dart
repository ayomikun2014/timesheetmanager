import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/core/services/abstract_db_service.dart';
import 'package:timesheetmanager/features/admin/providers/payroll_provider.dart';
import 'package:timesheetmanager/features/auth/models/worker_model.dart';
import 'package:timesheetmanager/features/worker/models/job_submission_model.dart';

/// Serves a fixed set of workers and submissions spanning two weeks, so the
/// week-scoped accessors can be checked against known totals.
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

WorkerModel _worker(String id, String name) => WorkerModel(
  workerId: id,
  username: name,
  workerCode: id,
  active: true,
  createdAt: DateTime(2026, 1, 1),
);

JobSubmissionModel _submission({
  required String workerId,
  required String weekId,
  required int jobs,
  required int minutes,
  String account = 'Alpha',
  int day = 1,
}) {
  return JobSubmissionModel(
    submissionId: '$weekId-$workerId-$day-$account',
    workerId: workerId,
    workerCode: workerId,
    username: workerId,
    weekId: weekId,
    date: DateTime(2026, 7, 20 + day),
    entries: [JobEntry(jobs: jobs, minutesPerJob: minutes ~/ jobs)],
    jobsCompleted: jobs,
    totalMinutes: minutes,
    decimalHours: minutes / 60.0,
    account: account,
    project: 'Proj',
    createdAt: DateTime(2026, 7, 20 + day),
    updatedAt: DateTime(2026, 7, 20 + day),
  );
}

Future<PayrollProvider> _providerWith(_FakeDb db) async {
  final provider = PayrollProvider(db: db);
  // Let the seeded streams deliver.
  await Future<void>.delayed(const Duration(milliseconds: 20));
  return provider;
}

void main() {
  const weekA = '2026-W30';
  const weekB = '2026-W31';

  late _FakeDb db;

  setUp(() {
    db = _FakeDb(
      workers: [_worker('w1', 'funsho'), _worker('w2', 'ada')],
      submissions: [
        // Week A: 10 jobs, 120 minutes total.
        _submission(workerId: 'w1', weekId: weekA, jobs: 6, minutes: 60),
        _submission(workerId: 'w2', weekId: weekA, jobs: 4, minutes: 60),
        // Week B: 3 jobs, 30 minutes, one worker only.
        _submission(
          workerId: 'w1',
          weekId: weekB,
          jobs: 3,
          minutes: 30,
          account: 'Beta',
          day: 8,
        ),
      ],
    );
  });

  group('week-scoped accessors', () {
    test('submissionsForWeek returns only that week', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(provider.submissionsForWeek(weekA).length, 2);
      expect(provider.submissionsForWeek(weekB).length, 1);
      expect(
        provider.submissionsForWeek(weekA).every((s) => s.weekId == weekA),
        isTrue,
      );
    });

    test('jobsTotalForWeek is scoped to the week asked for', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(provider.jobsTotalForWeek(weekA), 10);
      expect(provider.jobsTotalForWeek(weekB), 3);
    });

    test('hoursFormattedForWeek is scoped to the week asked for', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(provider.hoursFormattedForWeek(weekA), '2h');
      expect(provider.hoursFormattedForWeek(weekB), '30m');
    });

    test('payrollRowsForWeek carries only that week\'s submissions', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      final rowsB = provider.payrollRowsForWeek(weekB);
      final withWork = rowsB
          .where((r) => (r['submissions'] as List).isNotEmpty)
          .toList();

      expect(
        withWork.length,
        1,
        reason: 'only w1 worked in week B',
      );
      expect(withWork.single['actualHours'], 0.5);
    });

    test('accountHoursForWeek does not mix accounts across weeks', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(provider.accountHoursForWeek(weekA).map((a) => a.account), [
        'Alpha',
      ]);
      expect(provider.accountHoursForWeek(weekB).map((a) => a.account), [
        'Beta',
      ]);
    });

    test(
      'reading one week never mutates what another week reports — the '
      'cross-screen bug this replaced',
      () async {
        final provider = await _providerWith(db);
        addTearDown(provider.dispose);

        final beforeA = provider.jobsTotalForWeek(weekA);
        // Simulates another screen browsing a different week.
        provider.jobsTotalForWeek(weekB);
        provider.submissionsForWeek(weekB);
        provider.accountHoursForWeek(weekB);

        expect(provider.jobsTotalForWeek(weekA), beforeA);
      },
    );

    test('an unknown week reports empty rather than throwing', () async {
      final provider = await _providerWith(db);
      addTearDown(provider.dispose);

      expect(provider.submissionsForWeek('1999-W01'), isEmpty);
      expect(provider.jobsTotalForWeek('1999-W01'), 0);
      expect(provider.accountHoursForWeek('1999-W01'), isEmpty);
    });
  });
}
