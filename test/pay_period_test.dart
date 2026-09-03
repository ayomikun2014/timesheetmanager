import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/projects/models/pay_period.dart';
import 'package:timesheetmanager/features/projects/models/project_model.dart';
import 'package:timesheetmanager/shared/utils/week_helper.dart';

/// 2026-W31 is Mon 27 Jul – Sun 2 Aug, the week the rest of the suite anchors
/// its examples on.
ProjectModel weekly() => ProjectModel.create(
  name: 'Project Hedgehog',
  createdAt: DateTime(2026, 1, 5),
);

ProjectModel biweekly({DateTime? anchor}) => ProjectModel.create(
  name: 'Diamond',
  payCycle: PayCycle.biweekly,
  anchorMonday: anchor ?? DateTime(2026, 7, 27),
  createdAt: DateTime(2026, 1, 5),
);

void main() {
  group('Weekly projects are unchanged by pay periods', () {
    test('a period is exactly its own week, and its id is the weekId', () {
      final period = PayPeriod.forDate(weekly(), DateTime(2026, 7, 30));

      expect(period.start, DateTime(2026, 7, 27));
      expect(period.end, DateTime(2026, 8, 2));
      expect(period.weeks, 1);
      expect(period.id, '2026-W31');
      expect(period.weekIds, ['2026-W31']);
    });

    test('periodId equals weekId for every day of a year', () {
      // The whole migration rests on this: weekly projects keep addressing
      // payroll runs, payment records and paystubs by the same key they
      // always used, so nothing already written has to move.
      final project = weekly();
      var day = DateTime(2026, 1, 1);
      for (var i = 0; i < 365; i++) {
        expect(
          PayPeriod.forDate(project, day).id,
          WeekHelper.getWeekId(day),
          reason: 'periodId drifted from weekId on $day',
        );
        day = day.add(const Duration(days: 1));
      }
    });

    test('the long label matches the existing week range wording', () {
      final period = PayPeriod.forDate(weekly(), DateTime(2026, 7, 30));
      expect(period.label, WeekHelper.formatWeekRange(DateTime(2026, 7, 30)));
    });
  });

  group('Bi-weekly periods', () {
    test('cover two weeks from the anchor', () {
      final period = PayPeriod.forDate(biweekly(), DateTime(2026, 7, 30));

      expect(period.start, DateTime(2026, 7, 27));
      expect(period.end, DateTime(2026, 8, 9));
      expect(period.weeks, 2);
      expect(period.weekIds, ['2026-W31', '2026-W32']);
      expect(period.id, '2026-W31');
    });

    test('the second week resolves to the same period as the first', () {
      final project = biweekly();
      final first = PayPeriod.forDate(project, DateTime(2026, 7, 27));
      final second = PayPeriod.forDate(project, DateTime(2026, 8, 5));

      expect(second, first);
      expect(second.id, '2026-W31');
    });

    test('the following fortnight is a distinct period', () {
      final project = biweekly();
      final next = PayPeriod.forDate(project, DateTime(2026, 8, 10));

      expect(next.start, DateTime(2026, 8, 10));
      expect(next.weekIds, ['2026-W33', '2026-W34']);
      expect(next, PayPeriod.forDate(project, DateTime(2026, 7, 30)).next);
    });

    test('dates before the anchor fall into earlier periods, not period 1', () {
      final project = biweekly();

      // One week before the anchor is the back half of the previous period.
      final justBefore = PayPeriod.forDate(project, DateTime(2026, 7, 20));
      expect(justBefore.start, DateTime(2026, 7, 13));
      expect(justBefore.weekIds, ['2026-W29', '2026-W30']);

      // Two weeks before is the whole previous period.
      final earlier = PayPeriod.forDate(project, DateTime(2026, 7, 13));
      expect(earlier.start, DateTime(2026, 7, 13));

      final wayBack = PayPeriod.forDate(project, DateTime(2026, 5, 4));
      expect(wayBack.containsDate(DateTime(2026, 5, 4)), isTrue);
      expect(wayBack.start.weekday, DateTime.monday);
    });

    test('periods tile the calendar with no gap and no overlap', () {
      final project = biweekly();
      var day = DateTime(2026, 1, 1);
      final seen = <String, PayPeriod>{};

      for (var i = 0; i < 400; i++) {
        final period = PayPeriod.forDate(project, day);
        expect(
          period.containsDate(day),
          isTrue,
          reason: '$day fell outside the period it resolved to',
        );
        final existing = seen[period.id];
        if (existing != null) {
          expect(existing, period, reason: 'two periods share id ${period.id}');
        }
        seen[period.id] = period;
        day = day.add(const Duration(days: 1));
      }

      // Each period claims exactly its 14 days across the scan.
      for (final period in seen.values) {
        expect(period.end.difference(period.start).inDays, 13);
      }
    });

    test('moving the anchor by one week re-cuts the grid', () {
      final shifted = biweekly(anchor: DateTime(2026, 8, 3));
      final period = PayPeriod.forDate(shifted, DateTime(2026, 8, 5));

      expect(period.start, DateTime(2026, 8, 3));
      expect(period.weekIds, ['2026-W32', '2026-W33']);
    });
  });

  group('PayPeriod.fromId', () {
    test('round-trips a period id', () {
      final project = biweekly();
      final period = PayPeriod.forDate(project, DateTime(2026, 7, 30));

      expect(PayPeriod.fromId(project, period.id), period);
    });

    test('snaps an off-grid id back onto the project period', () {
      // W32 is the back half of the 27 Jul fortnight, not a period start.
      // A stored id like that can only come from an anchor that moved after
      // the run was saved, and working from a half-period would misreport
      // what was paid.
      final project = biweekly();
      final period = PayPeriod.fromId(project, '2026-W32');

      expect(period.start, DateTime(2026, 7, 27));
      expect(period.weekIds, ['2026-W31', '2026-W32']);
    });
  });

  group('Navigation and labels', () {
    test('previous and next step a whole period at a time', () {
      final period = PayPeriod.forDate(biweekly(), DateTime(2026, 7, 30));

      expect(period.previous.start, DateTime(2026, 7, 13));
      expect(period.next.start, DateTime(2026, 8, 10));
      expect(period.next.previous, period);
    });

    test('recent returns consecutive periods, newest first', () {
      final periods = PayPeriod.recent(biweekly(), 4);

      expect(periods.length, 4);
      for (var i = 1; i < periods.length; i++) {
        expect(periods[i], periods[i - 1].previous);
      }
    });

    test('labels read as a date range, with the cadence where needed', () {
      final period = PayPeriod.forDate(biweekly(), DateTime(2026, 7, 30));

      expect(period.shortLabel, '27 Jul – 9 Aug');
      expect(period.labelWithCycle, '27 Jul – 9 Aug · Bi-weekly');
    });

    test('containsWeek finds both weeks of a fortnight and nothing else', () {
      final period = PayPeriod.forDate(biweekly(), DateTime(2026, 7, 30));

      expect(period.containsWeek('2026-W31'), isTrue);
      expect(period.containsWeek('2026-W32'), isTrue);
      expect(period.containsWeek('2026-W30'), isFalse);
      expect(period.containsWeek('2026-W33'), isFalse);
    });
  });
}
