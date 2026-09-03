import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/shared/utils/zoned_time.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('ZonedTime round trip', () {
    const zones = ['Africa/Lagos', 'America/New_York', 'Asia/Kolkata', 'UTC'];
    const times = [
      TimeOfDay(hour: 8, minute: 0),
      TimeOfDay(hour: 23, minute: 45),
      TimeOfDay(hour: 0, minute: 30),
      TimeOfDay(hour: 13, minute: 15),
    ];

    for (final zone in zones) {
      for (final t in times) {
        test('device -> $zone -> device recovers $t exactly', () {
          final refMinute = ZonedTime.deviceTimeToReferenceMinute(t, zone);
          final roundTripped = ZonedTime.referenceMinuteToDeviceTime(
            refMinute,
            zone,
          );

          expect(roundTripped, t);
        });
      }
    }
  });

  group('ZonedTime cross-zone correctness', () {
    test(
      'the gap between two reference zones matches their real UTC offset',
      () {
        // Same device-local pick, converted into two different reference
        // zones, must differ by exactly those zones' current UTC offsets —
        // this is the actual maths the admin's schedule dialog relies on to
        // convert their own time into the workforce's zone.
        const picked = TimeOfDay(hour: 20, minute: 0);

        final lagosMinute = ZonedTime.deviceTimeToReferenceMinute(
          picked,
          'Africa/Lagos',
        );
        final nyMinute = ZonedTime.deviceTimeToReferenceMinute(
          picked,
          'America/New_York',
        );

        final lagosOffset = tz.TZDateTime.now(
          tz.getLocation('Africa/Lagos'),
        ).timeZoneOffset;
        final nyOffset = tz.TZDateTime.now(
          tz.getLocation('America/New_York'),
        ).timeZoneOffset;

        final expectedDiff =
            ((lagosOffset - nyOffset).inMinutes % 1440 + 1440) % 1440;
        final actualDiff = ((lagosMinute - nyMinute) % 1440 + 1440) % 1440;

        expect(actualDiff, expectedDiff);
      },
    );

    test('an unrecognised zone name falls back to no conversion', () {
      const picked = TimeOfDay(hour: 14, minute: 20);

      final minute = ZonedTime.deviceTimeToReferenceMinute(
        picked,
        'Not/A_Real_Zone',
      );

      expect(minute, picked.hour * 60 + picked.minute);
    });
  });
}
