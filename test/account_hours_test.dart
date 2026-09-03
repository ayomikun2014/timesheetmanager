import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/providers/payroll_provider.dart';
import 'package:timesheetmanager/features/worker/models/job_submission_model.dart';

JobSubmissionModel _sub({
  required String account,
  required int jobs,
  required int minutesPerJob,
}) => JobSubmissionModel.create(
  workerId: 'w1',
  workerCode: 'w1',
  username: 'worker',
  date: DateTime(2026, 7, 27),
  account: account,
  project: 'Project Hedgehog',
  entries: [JobEntry(jobs: jobs, minutesPerJob: minutesPerJob)],
);

void main() {
  group('AccountHours.groupFrom', () {
    test('merges spellings that differ only by case', () {
      final rows = AccountHours.groupFrom([
        _sub(account: 'yinka', jobs: 10, minutesPerJob: 6),
        _sub(account: 'Yinka', jobs: 5, minutesPerJob: 6),
        _sub(account: 'YINKA', jobs: 5, minutesPerJob: 6),
      ]);

      expect(rows, hasLength(1), reason: 'one client, not three');
      expect(rows.single.totalJobs, 20);
      expect(rows.single.totalMinutes, 120);
    });

    test('surrounding whitespace does not split a client', () {
      final rows = AccountHours.groupFrom([
        _sub(account: 'Lumi', jobs: 2, minutesPerJob: 10),
        _sub(account: '  lumi  ', jobs: 3, minutesPerJob: 10),
      ]);

      expect(rows, hasLength(1));
      expect(rows.single.totalJobs, 5);
    });

    test('labels the group with its most common spelling', () {
      final rows = AccountHours.groupFrom([
        _sub(account: 'Lumi', jobs: 1, minutesPerJob: 5),
        _sub(account: 'Lumi', jobs: 1, minutesPerJob: 5),
        _sub(account: 'lumi', jobs: 1, minutesPerJob: 5),
      ]);

      expect(rows.single.account, 'Lumi');
    });

    test('distinct clients stay separate, ordered by hours', () {
      final rows = AccountHours.groupFrom([
        _sub(account: 'Mary', jobs: 1, minutesPerJob: 10),
        _sub(account: 'Tolu', jobs: 10, minutesPerJob: 10),
      ]);

      expect(rows.map((r) => r.account), ['Tolu', 'Mary']);
    });

    test('blank account names are ignored', () {
      final rows = AccountHours.groupFrom([
        _sub(account: '   ', jobs: 4, minutesPerJob: 5),
        _sub(account: 'John', jobs: 1, minutesPerJob: 5),
      ]);

      expect(rows, hasLength(1));
      expect(rows.single.account, 'John');
    });

    test('no submissions yields no rows', () {
      expect(AccountHours.groupFrom([]), isEmpty);
    });
  });
}
