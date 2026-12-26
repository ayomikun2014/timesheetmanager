import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/worker/models/job_submission_model.dart';

JobSubmissionModel _build(List<JobEntry> entries) => JobSubmissionModel.create(
  workerId: 'w1',
  workerCode: 'funsho',
  username: 'funsho',
  date: DateTime(2026, 7, 29),
  account: 'Lumi',
  project: 'Project Hedgehog',
  entries: entries,
);

void main() {
  group('JobSubmissionModel — multiple job batches', () {
    test('totals sum across every entry', () {
      // The case that used to need two separate submissions.
      final sub = _build(const [
        JobEntry(jobs: 20, minutesPerJob: 5),
        JobEntry(jobs: 10, minutesPerJob: 20),
      ]);

      expect(sub.jobsCompleted, 30);
      expect(sub.totalMinutes, 20 * 5 + 10 * 20); // 300
      expect(sub.decimalHours, 5.0);
    });

    test('incomplete entries are dropped rather than counted as zero', () {
      final sub = _build(const [
        JobEntry(jobs: 10, minutesPerJob: 6),
        JobEntry(jobs: 0, minutesPerJob: 15), // no jobs
        JobEntry(jobs: 5, minutesPerJob: 0), // no duration
      ]);

      expect(sub.entries.length, 1);
      expect(sub.jobsCompleted, 10);
      expect(sub.totalMinutes, 60);
    });

    test('breakdown reads as a sum, and collapses for a single batch', () {
      expect(
        _build(const [
          JobEntry(jobs: 20, minutesPerJob: 5),
          JobEntry(jobs: 10, minutesPerJob: 20),
        ]).formattedBreakdown,
        '20x5m + 10x20m',
      );

      expect(
        _build(const [JobEntry(jobs: 4, minutesPerJob: 15)]).formattedBreakdown,
        '1h',
      );
    });

    test('round-trips through toMap/fromMap', () {
      final original = _build(const [
        JobEntry(jobs: 20, minutesPerJob: 5),
        JobEntry(jobs: 10, minutesPerJob: 20),
      ]);

      final restored = JobSubmissionModel.fromMap(original.toMap(), 'doc1');

      expect(restored.entries.length, 2);
      expect(restored.entries[0].jobs, 20);
      expect(restored.entries[1].minutesPerJob, 20);
      expect(restored.jobsCompleted, 30);
      expect(restored.totalMinutes, 300);
    });
  });

  group('JobSubmissionModel — pre-existing submissions', () {
    test('a document with no entries collapses to a single batch', () {
      // Shape written before multi-batch support existed.
      final legacy = JobSubmissionModel.fromMap({
        'weekId': '2026-W31',
        'workerId': 'w1',
        'username': 'funsho',
        'dateString': '2026-07-29',
        'account': 'Lumi',
        'project': 'Project Hedgehog',
        'jobsCompleted': 12,
        'minutesPerJob': 15,
        'totalMinutes': 180,
      }, 'legacy1');

      expect(legacy.entries.length, 1);
      expect(legacy.entries.single.jobs, 12);
      expect(legacy.entries.single.minutesPerJob, 15);
      expect(legacy.jobsCompleted, 12);
      expect(legacy.totalMinutes, 180);
    });
  });

  group('JobSubmissionModel — project identity', () {
    test('derives the project id from the name when none is given', () {
      final sub = _build(const [JobEntry(jobs: 4, minutesPerJob: 15)]);
      expect(sub.projectId, 'project-hedgehog');
    });

    test('keeps an explicit id, so a renamed project still resolves', () {
      final sub = JobSubmissionModel.create(
        workerId: 'w1',
        workerCode: 'funsho',
        username: 'funsho',
        date: DateTime(2026, 7, 29),
        account: 'Lumi',
        project: 'Diamond Ltd',
        projectId: 'diamond',
        entries: const [JobEntry(jobs: 4, minutesPerJob: 15)],
      );

      expect(sub.projectId, 'diamond');
      expect(sub.project, 'Diamond Ltd');
    });

    test('round-trips the id through toMap/fromMap', () {
      final original = JobSubmissionModel.create(
        workerId: 'w1',
        workerCode: 'funsho',
        username: 'funsho',
        date: DateTime(2026, 7, 29),
        account: 'Lumi',
        project: 'Diamond Ltd',
        projectId: 'diamond',
        entries: const [JobEntry(jobs: 4, minutesPerJob: 15)],
      );

      final restored = JobSubmissionModel.fromMap(original.toMap(), 'doc1');
      expect(restored.projectId, 'diamond');
    });

    test('a submission written before project ids existed still resolves', () {
      // Nothing is backfilled — the id is recovered from the name it was
      // saved with, which is exactly the slug the project doc uses.
      final legacy = JobSubmissionModel.fromMap({
        'weekId': '2026-W31',
        'workerId': 'w1',
        'username': 'funsho',
        'dateString': '2026-07-29',
        'account': 'Lumi',
        'project': 'Diamond',
        'jobsCompleted': 12,
        'minutesPerJob': 15,
        'totalMinutes': 180,
      }, 'legacy1');

      expect(legacy.projectId, 'diamond');
    });

    test(
      'an empty stored id falls back to the name rather than staying blank',
      () {
        final sub = JobSubmissionModel.fromMap({
          'weekId': '2026-W31',
          'workerId': 'w1',
          'username': 'funsho',
          'dateString': '2026-07-29',
          'account': 'Lumi',
          'project': 'Diamond',
          'projectId': '',
          'jobsCompleted': 12,
          'minutesPerJob': 15,
          'totalMinutes': 180,
        }, 'legacy2');

        expect(sub.projectId, 'diamond');
      },
    );

    test('copyWith re-points the id when the project name changes', () {
      final sub = _build(const [JobEntry(jobs: 4, minutesPerJob: 15)]);
      final moved = sub.copyWith(project: 'Diamond');

      expect(moved.project, 'Diamond');
      expect(moved.projectId, 'diamond');
    });

    test('copyWith keeps the id when only the entries change', () {
      final sub = JobSubmissionModel.create(
        workerId: 'w1',
        workerCode: 'funsho',
        username: 'funsho',
        date: DateTime(2026, 7, 29),
        account: 'Lumi',
        project: 'Diamond Ltd',
        projectId: 'diamond',
        entries: const [JobEntry(jobs: 4, minutesPerJob: 15)],
      );

      final edited = sub.copyWith(
        entries: const [JobEntry(jobs: 6, minutesPerJob: 10)],
      );

      expect(edited.projectId, 'diamond');
      expect(edited.jobsCompleted, 6);
    });
  });
}
