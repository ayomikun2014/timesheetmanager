import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/shared/utils/week_helper.dart';

void main() {
  group('WeekHelper Tests', () {
    test('July 30, 2026 week calculation and date range', () {
      final july30 = DateTime(2026, 7, 30); // Thursday
      final monday = WeekHelper.getMonday(july30);
      final sunday = WeekHelper.getSunday(july30);

      expect(monday, DateTime(2026, 7, 27));
      expect(sunday, DateTime(2026, 8, 2));

      final weekId = WeekHelper.getWeekId(july30);
      expect(weekId, '2026-W31');

      final resolvedMonday = WeekHelper.dateFromWeekId(weekId);
      expect(resolvedMonday, DateTime(2026, 7, 27));

      final rangeStr = WeekHelper.formatWeekRange(july30);
      expect(rangeStr, 'Mon 27 July to Sunday 2 Aug');

      final rangeShortStr = WeekHelper.formatWeekRangeShort(july30);
      expect(rangeShortStr, 'Mon 27 July to Sunday 2 Aug');
    });

    test('Identity reversibility for getWeekId and dateFromWeekId', () {
      final testDates = [
        DateTime(2026, 1, 1),
        DateTime(2026, 7, 27),
        DateTime(2026, 7, 30),
        DateTime(2026, 8, 3),
        DateTime(2026, 12, 31),
      ];

      for (final date in testDates) {
        final monday = WeekHelper.getMonday(date);
        final weekId = WeekHelper.getWeekId(date);
        final resolvedMonday = WeekHelper.dateFromWeekId(weekId);
        expect(
          resolvedMonday,
          monday,
          reason: 'Failed for date: $date with weekId: $weekId',
        );
      }
    });
  });
}
