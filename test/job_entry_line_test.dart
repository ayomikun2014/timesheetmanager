import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/reports/screens/admin_reports_screen.dart';
import 'package:timesheetmanager/features/worker/models/job_submission_model.dart';

/// [JobEntryLine] is what the admin now sees inside a worker's submission
/// detail on the Reports screen — the per-batch breakdown the user asked for:
/// how many jobs, how long each took, and the resulting subtotal. Since a
/// submission can carry several batches at different rates on the same day,
/// getting the arithmetic and the singular/plural wording right here is what
/// stops the breakdown from contradicting the totals above it.
Future<void> _pump(WidgetTester tester, JobEntry entry) async {
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: JobEntryLine(entry: entry))),
  );
}

void main() {
  group('JobEntryLine', () {
    testWidgets('shows job count, rate per job, and the correct subtotal', (
      tester,
    ) async {
      await _pump(
        tester,
        const JobEntry(jobs: 20, minutesPerJob: 5), // 100 minutes = 1h 40m
      );

      expect(find.textContaining('20 jobs'), findsOneWidget);
      expect(find.textContaining('5m each'), findsOneWidget);
      expect(find.text('1h 40m'), findsOneWidget);
    });

    testWidgets('uses singular "job" for a batch of exactly one', (
      tester,
    ) async {
      await _pump(tester, const JobEntry(jobs: 1, minutesPerJob: 15));

      expect(find.textContaining('1 job'), findsOneWidget);
      expect(find.textContaining('1 jobs'), findsNothing);
    });

    testWidgets('an exact-hour subtotal drops the minutes', (tester) async {
      // 4 jobs * 30m = 120m = exactly 2h.
      await _pump(tester, const JobEntry(jobs: 4, minutesPerJob: 30));

      expect(find.text('2h'), findsOneWidget);
      expect(find.textContaining('2h 0m'), findsNothing);
    });

    testWidgets('a sub-hour subtotal shows minutes only', (tester) async {
      await _pump(tester, const JobEntry(jobs: 3, minutesPerJob: 10));

      expect(find.text('30m'), findsOneWidget);
    });

    testWidgets(
      'a second, differently-rated batch computes its own subtotal '
      'independent of the first',
      (tester) async {
        // The real-world case that motivated this: 20 jobs at 5m, then 10
        // more at 20m on the same submission — two very different rates.
        await _pump(tester, const JobEntry(jobs: 10, minutesPerJob: 20));

        expect(find.textContaining('10 jobs'), findsOneWidget);
        expect(find.textContaining('20m each'), findsOneWidget);
        expect(find.text('3h 20m'), findsOneWidget); // 200 minutes
      },
    );
  });
}
