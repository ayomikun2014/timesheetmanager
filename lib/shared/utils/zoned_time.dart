import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import 'tz_utils.dart';

/// Converts between a time picker's own device-local reading and a
/// wall-clock minute-of-day in some other IANA zone.
///
/// This is what lets an admin enter shift times in whatever zone they
/// personally happen to be in, while the schedule itself keeps storing
/// wall-clock minutes in one fixed reference zone (the company's own
/// setting) — only the picker's units differ from what gets saved.
class ZonedTime {
  const ZonedTime._();

  /// [deviceNow] defaults to the real current time; overridable so this is
  /// exactly reproducible in tests. It only supplies *today's date* — the
  /// device's actual UTC offset still comes from the Dart/browser runtime,
  /// since nothing in pure Dart can expose "which IANA zone is this device
  /// in" the way it can for an explicit zone name.
  static int deviceTimeToReferenceMinute(
    TimeOfDay deviceTime,
    String referenceZone, {
    DateTime? deviceNow,
  }) {
    final now = deviceNow ?? DateTime.now();
    final deviceInstant = DateTime(
      now.year,
      now.month,
      now.day,
      deviceTime.hour,
      deviceTime.minute,
    );
    try {
      final location = tz.getLocation(referenceZone);
      final refTime = tz.TZDateTime.from(deviceInstant.toUtc(), location);
      return refTime.hour * 60 + refTime.minute;
    } catch (_) {
      // Unrecognised zone name — fall back to no conversion rather than crash.
      return deviceTime.hour * 60 + deviceTime.minute;
    }
  }

  /// The inverse of [deviceTimeToReferenceMinute] — a reference-zone
  /// wall-clock minute-of-day, converted to this device's own local time
  /// right now. Used to pre-fill a picker when editing an existing shift.
  static TimeOfDay referenceMinuteToDeviceTime(
    int referenceMinute,
    String referenceZone,
  ) {
    try {
      final location = tz.getLocation(referenceZone);
      final refNow = tz.TZDateTime.now(location);
      final refInstant = tz.TZDateTime(
        location,
        refNow.year,
        refNow.month,
        refNow.day,
        referenceMinute ~/ 60,
        referenceMinute % 60,
      );
      final deviceLocal = toPlainUtc(refInstant).toLocal();
      return TimeOfDay(hour: deviceLocal.hour, minute: deviceLocal.minute);
    } catch (_) {
      return TimeOfDay(
        hour: referenceMinute ~/ 60,
        minute: referenceMinute % 60,
      );
    }
  }
}
