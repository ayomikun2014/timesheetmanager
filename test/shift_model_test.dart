import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/schedule/models/shift_model.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// The admin's real roster is full of overnight slots — "8pm–2am", "2am–7am",
/// "1am–6am" — and every entry is a standing daily recurrence with no date
/// attached. So the two things that have to be right are: duration/overlap
/// maths across the midnight wrap, and that none of it depends on "today".

ShiftModel shift({
  String workerId = 'w1',
  String account = 'Yinka',
  required int startMinute,
  required int endMinute,
}) => ShiftModel.create(
  workerId: workerId,
  workerName: 'banky',
  account: account,
  startMinute: startMinute,
  endMinute: endMinute,
);

int at(int hour, [int minute = 0]) => hour * 60 + minute;

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('Duration across the midnight wrap', () {
    test('8pm–2am runs six hours into the next day', () {
      final s = shift(startMinute: at(20), endMinute: at(2));

      expect(s.crossesMidnight, isTrue);
      expect(s.durationMinutes, 6 * 60);
    });

    test('2am–7am stays inside one day', () {
      final s = shift(startMinute: at(2), endMinute: at(7));

      expect(s.crossesMidnight, isFalse);
      expect(s.durationMinutes, 5 * 60);
    });

    test('8am–8pm, the long day slot', () {
      final s = shift(startMinute: at(8), endMinute: at(20));

      expect(s.crossesMidnight, isFalse);
      expect(s.durationMinutes, 12 * 60);
      expect(s.durationLabel, '12h');
    });

    test('equal start and end reads as a full day, never zero', () {
      // 8pm–8pm is meant as 24-hour cover, not "no shift".
      final s = shift(startMinute: at(20), endMinute: at(20));

      expect(s.crossesMidnight, isTrue);
      expect(s.durationMinutes, 24 * 60);
    });

    test('duration is never non-positive for any pair of times', () {
      for (var start = 0; start < 1440; start += 37) {
        for (var end = 0; end < 1440; end += 53) {
          final s = shift(startMinute: start, endMinute: end);
          expect(
            s.durationMinutes,
            greaterThan(0),
            reason: 'start=$start end=$end produced a non-positive duration',
          );
          expect(s.durationMinutes, lessThanOrEqualTo(24 * 60));
        }
      }
    });
  });

  group('Conflict detection (circular, dateless)', () {
    test('two windows the same evening clash', () {
      final a = shift(startMinute: at(20), endMinute: at(2));
      final b = shift(account: 'Lumi', startMinute: at(22), endMinute: at(23));

      expect(a.overlaps(b), isTrue);
      expect(b.overlaps(a), isTrue, reason: 'overlap must be symmetric');
    });

    test('an overnight window clashes with the following morning', () {
      // 8pm–2am against 1am–6am: comparing clock times alone would miss the
      // 1am–2am overlap since 20:00 > 01:00. Comparing occurrences catches it.
      final evening = shift(startMinute: at(20), endMinute: at(2));
      final morning = shift(
        account: 'Lumi',
        startMinute: at(1),
        endMinute: at(6),
      );

      expect(evening.overlaps(morning), isTrue);
    });

    test('8pm–1am and 1am–6am chain without counting as an overlap', () {
      // A shared boundary is a handover, not a clash.
      final evening = shift(startMinute: at(20), endMinute: at(1));
      final night = shift(startMinute: at(1), endMinute: at(6));

      expect(evening.overlaps(night), isFalse);
      expect(night.overlaps(evening), isFalse);
    });

    test('8am–8pm and 8pm–8am hand over cleanly at both boundaries', () {
      final day = shift(startMinute: at(8), endMinute: at(20));
      final overnight = shift(startMinute: at(20), endMinute: at(8));

      expect(day.overlaps(overnight), isFalse);
      expect(overnight.overlaps(day), isFalse);
    });

    test('a short window inside a long one always overlaps', () {
      final wide = shift(startMinute: at(8), endMinute: at(20));
      final narrow = shift(
        account: 'Lumi',
        startMinute: at(10),
        endMinute: at(11),
      );

      expect(wide.overlaps(narrow), isTrue);
    });

    test('windows on opposite sides of the clock never overlap', () {
      final morning = shift(startMinute: at(6), endMinute: at(9));
      final evening = shift(
        account: 'Lumi',
        startMinute: at(18),
        endMinute: at(21),
      );

      expect(morning.overlaps(evening), isFalse);
    });
  });

  group('isInProgress', () {
    test('a window built around right now is in progress', () {
      final now = DateTime.now();
      final nowMinute = now.hour * 60 + now.minute;
      final s = shift(
        startMinute: (nowMinute - 30 + 1440) % 1440,
        endMinute: (nowMinute + 30) % 1440,
      );

      expect(s.isInProgress, isTrue);
    });

    test('a window two hours from now is not in progress', () {
      final now = DateTime.now();
      final nowMinute = now.hour * 60 + now.minute;
      final s = shift(
        startMinute: (nowMinute + 120) % 1440,
        endMinute: (nowMinute + 180) % 1440,
      );

      expect(s.isInProgress, isFalse);
    });

    test('a near-24h window wrapping midnight still covers "now"', () {
      // The window covers everything except a small gap placed twelve hours
      // away from "now", so it wraps midnight (regardless of what time it
      // actually is) while still leaving "now" solidly inside the covered
      // region rather than right at an edge.
      final now = DateTime.now();
      final nowMinute = now.hour * 60 + now.minute;
      final oppositeMinute = (nowMinute + 720) % 1440;
      final gapStart = (oppositeMinute - 60 + 1440) % 1440;
      final gapEnd = (oppositeMinute + 60) % 1440;

      final s = shift(startMinute: gapEnd, endMinute: gapStart);

      expect(s.isInProgress, isTrue);
    });
  });

  group('Storage and labels', () {
    test('survives a round trip', () {
      final original = shift(startMinute: at(20), endMinute: at(2));
      final restored = ShiftModel.fromMap(original.toMap(), 'abc');

      expect(restored.shiftId, 'abc');
      expect(restored.workerId, original.workerId);
      expect(restored.account, original.account);
      expect(restored.startMinute, original.startMinute);
      expect(restored.endMinute, original.endMinute);
      expect(restored.durationMinutes, original.durationMinutes);
    });

    test('a document missing every field still parses', () {
      final restored = ShiftModel.fromMap(const {}, 'x');

      expect(restored.workerId, '');
      expect(restored.startMinute, 0);
      expect(restored.endMinute, 0);
    });

    test('the time label flags an overnight window', () {
      expect(
        shift(startMinute: at(20), endMinute: at(2)).timeLabel,
        contains('(+1)'),
      );
      expect(
        shift(startMinute: at(8), endMinute: at(20)).timeLabel,
        isNot(contains('(+1)')),
      );
    });

    test('shifts sort into the order the day actually runs', () {
      final night = shift(startMinute: at(2), endMinute: at(7));
      final day = shift(startMinute: at(8), endMinute: at(20));
      final evening = shift(startMinute: at(20), endMinute: at(2));

      final list = [evening, night, day]..sort(ShiftModel.byStart);

      expect(list.map((s) => s.startMinute).toList(), [at(2), at(8), at(20)]);
    });

    test('a note round-trips untouched', () {
      final original = ShiftModel.create(
        workerId: 'w1',
        workerName: 'Lumi',
        account: 'Fabulous',
        startMinute: at(20),
        endMinute: at(1),
        note: 'covers for the night desk',
      );
      final restored = ShiftModel.fromMap(original.toMap(), 'n1');

      expect(restored.note, 'covers for the night desk');
    });
  });

  group('isInProgressIn — timezone-aware', () {
    // Every case here builds a window around Lagos's *actual* current
    // wall-clock time, then checks it — the point being that the answer must
    // come from Africa/Lagos specifically, not from whatever zone the
    // machine running the test happens to be in.
    tz.TZDateTime lagosNow() =>
        tz.TZDateTime.now(tz.getLocation('Africa/Lagos'));

    test('a window centred on Lagos "now" is in progress in Lagos', () {
      final now = lagosNow();
      final nowMinute = now.hour * 60 + now.minute;
      final s = shift(
        startMinute: (nowMinute - 30 + 1440) % 1440,
        endMinute: (nowMinute + 30) % 1440,
      );

      expect(s.isInProgressIn('Africa/Lagos'), isTrue);
    });

    test('a window two hours from Lagos "now" is not in progress in Lagos', () {
      final now = lagosNow();
      final nowMinute = now.hour * 60 + now.minute;
      final s = shift(
        startMinute: (nowMinute + 120) % 1440,
        endMinute: (nowMinute + 180) % 1440,
      );

      expect(s.isInProgressIn('Africa/Lagos'), isFalse);
    });

    test(
      'the same wall-clock window reads differently in a zone hours away',
      () {
        // Built to be active right now *in Lagos*. Lagos (UTC+1) and New
        // York (UTC-4/-5) are far enough apart that the same clock numbers
        // can never both be "now" in both zones at once for a 1-hour window.
        final now = lagosNow();
        final nowMinute = now.hour * 60 + now.minute;
        final s = shift(
          startMinute: (nowMinute - 30 + 1440) % 1440,
          endMinute: (nowMinute + 30) % 1440,
        );

        expect(s.isInProgressIn('Africa/Lagos'), isTrue);
        expect(s.isInProgressIn('America/New_York'), isFalse);
      },
    );

    test('an unrecognised zone name falls back to the naive check', () {
      final now = DateTime.now();
      final nowMinute = now.hour * 60 + now.minute;
      final s = shift(
        startMinute: (nowMinute - 30 + 1440) % 1440,
        endMinute: (nowMinute + 30) % 1440,
      );

      expect(s.isInProgressIn('Not/A_Real_Zone'), s.isInProgress);
    });
  });

  group('timeLabelIn — timezone-aware', () {
    test('renders a plausible clock label without throwing', () {
      final s = shift(startMinute: at(20), endMinute: at(2));
      final label = s.timeLabelIn('Africa/Lagos');

      expect(
        RegExp(
          r'^\d{1,2}:\d{2} (AM|PM) – \d{1,2}:\d{2} (AM|PM)',
        ).hasMatch(label),
        isTrue,
        reason: 'unexpected label shape: $label',
      );
    });

    test('an unrecognised zone name falls back to the naive label', () {
      final s = shift(startMinute: at(20), endMinute: at(2));

      expect(s.timeLabelIn('Not/A_Real_Zone'), s.timeLabel);
    });
  });
}
