import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/reports/services/report_export_service.dart';
import 'package:timesheetmanager/features/worker/models/job_submission_model.dart';

List<ReportRow> _rows(int workers, {int perWorker = 3}) {
  final rows = <ReportRow>[];
  for (var w = 0; w < workers; w++) {
    final name = 'Worker $w';
    final subs = [
      for (var d = 0; d < perWorker; d++)
        JobSubmissionModel.create(
          workerId: 'w$w',
          workerCode: 'w$w',
          username: name,
          date: DateTime(2026, 7, 27 + d),
          account: 'Mary',
          project: 'Project Hedgehog',
          entries: [JobEntry(jobs: 10 + d, minutesPerJob: 16)],
        ),
    ];
    rows.add(
      ReportRow(
        workerName: name,
        totalJobs: subs.fold(0, (s, e) => s + e.jobsCompleted),
        totalMinutes: subs.fold(0, (s, e) => s + e.totalMinutes),
        submissions: subs,
      ),
    );
  }
  return rows;
}

/// Counts `/Type/Page` markers in the raw PDF bytes.
int _pageCount(List<int> bytes) =>
    RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;

void main() {
  // buildPdf loads the logo and fonts through rootBundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReportExportService — PDF', () {
    test('a small report fits on a single page', () async {
      final bytes = await ReportExportService.buildPdf(
        rows: _rows(3),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
        adminName: 'Administrator',
      );
      expect(_pageCount(bytes), 1);
    });

    test('a large report paginates', () async {
      final bytes = await ReportExportService.buildPdf(
        rows: _rows(40),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
        adminName: 'Administrator',
      );
      expect(_pageCount(bytes), greaterThan(1));
    });
  });

  group('ReportExportService — CSV', () {
    test('includes the summary, totals and the daily breakdown', () {
      final csv = ReportExportService.buildCsv(
        rows: _rows(2),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
      );
      expect(csv, contains('Weekly Timesheet Report'));
      expect(csv, contains('Total Hours'));
      expect(csv, contains('TOTALS'));
      expect(csv, contains('Daily Breakdown'));
      expect(csv, contains('Project Hedgehog'));
      expect(csv, contains('Worker 0'));
    });
  });

  group('ReportExportService — Excel', () {
    test('produces a non-empty xlsx workbook', () {
      final bytes = ReportExportService.buildExcel(
        rows: _rows(3),
        weekLabel: 'Mon 27 July to Sunday 2 Aug',
      );
      expect(bytes.length, greaterThan(0));
      // xlsx is a zip archive — check the magic number.
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
    });
  });
}
