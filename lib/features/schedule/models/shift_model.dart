import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;
import '../../../shared/utils/date_parser.dart';
import '../../../shared/utils/tz_utils.dart';

/// A standing assignment: one worker, one account, one daily time window.
///
/// Deliberately dateless. The admin's roster is a recurring pattern —
/// "Funsho covers Lumi 8pm–10am" — that holds every day until someone
/// changes it, not a booking for one specific date. That is also what keeps
/// this screen simple: no calendar, no "which week" picker, just who covers
/// what and when.
class ShiftModel {
  final String shiftId;
  final String workerId;

  /// Denormalised so the admin list renders without joining every worker doc.
  final String workerName;

  final String account;

  /// Minutes from midnight, 0–1439. The window repeats every day.
  final int startMinute;
  final int endMinute;

  final String note;
  final DateTime createdAt;

  const ShiftModel({
    required this.shiftId,
    required this.workerId,
    required this.workerName,
    required this.account,
    required this.startMinute,
    required this.endMinute,
    this.note = '',
    required this.createdAt,
  });

  factory ShiftModel.create({
    required String workerId,
    required String workerName,
    required String account,
    required int startMinute,
    required int endMinute,
    String note = '',
  }) {
    return ShiftModel(
      shiftId: '',
      workerId: workerId,
      workerName: workerName,
      account: account,
      startMinute: startMinute,
      endMinute: endMinute,
      note: note,
      createdAt: DateTime.now(),
    );
  }

  /// True for a window that runs past midnight, like 8pm–2am.
  ///
  /// Equal start and end counts as a full 24 hours rather than zero-length —
  /// nobody means "no shift" when they set 8pm–8pm.
  bool get crossesMidnight => endMinute <= startMinute;

  int get durationMinutes => crossesMidnight
      ? (1440 - startMinute) + endMinute
      : endMinute - startMinute;

  /// "8:00 PM – 2:00 AM", with a marker when the window runs into the next day.
  String get timeLabel {
    final label = '${_clock(startMinute)} – ${_clock(endMinute)}';
    return crossesMidnight ? '$label (+1)' : label;
  }

  String get durationLabel {
    final h = durationMinutes ~/ 60;
    final m = durationMinutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  static String _clock(int minuteOfDay) {
    final h = (minuteOfDay ~/ 60) % 24;
    final m = minuteOfDay % 60;
    return DateFormat('h:mm a').format(DateTime(2000, 1, 1, h, m));
  }

  /// A window's occurrences on a repeating 48-hour timeline: once starting at
  /// its own minute, once 24 hours later.
  ///
  /// This is what makes overlap and "in progress" checks work without dates —
  /// comparing two of these against each other on a shared 0–2880 axis catches
  /// every circular case (a window that wraps midnight, one that doesn't, and
  /// pairs that only touch at a shared boundary) with plain interval maths.
  static List<(int, int)> _occurrences(int start, int duration) => [
    (start, start + duration),
    (start + 1440, start + 1440 + duration),
  ];

  /// Whether this window and [other] are ever both active at once, on any day.
  ///
  /// A shared boundary — one shift ending exactly when the next starts — is a
  /// handover, not a clash, so touching intervals do not count.
  bool overlaps(ShiftModel other) {
    for (final a in _occurrences(startMinute, durationMinutes)) {
      for (final b in _occurrences(other.startMinute, other.durationMinutes)) {
        if (a.$1 < b.$2 && b.$1 < a.$2) return true;
      }
    }
    return false;
  }

  /// Whether this window covers the current moment, today — using whichever
  /// clock this device itself is set to.
  ///
  /// That is exactly wrong once the admin and the workforce are in different
  /// time zones: a device's own "now" only matches the schedule's intent when
  /// the viewer happens to be standing in the same zone the schedule was
  /// written in. Prefer [isInProgressIn] wherever the company's schedule zone
  /// is known — this stays only as a zone-unaware fallback.
  bool get isInProgress {
    final now = DateTime.now();
    final nowMinute = now.hour * 60 + now.minute;
    for (final occ in _occurrences(startMinute, durationMinutes)) {
      if ((nowMinute >= occ.$1 && nowMinute < occ.$2) ||
          (nowMinute + 1440 >= occ.$1 && nowMinute + 1440 < occ.$2)) {
        return true;
      }
    }
    return false;
  }

  /// Today's occurrence of this window as real UTC instants, computed from
  /// wall-clock minutes-of-day in [referenceZone] — the zone the schedule's
  /// times are entered in, not the viewer's own.
  ///
  /// Brackets whichever of yesterday/today/tomorrow (in [referenceZone])
  /// contains [nowUtc], so a shift that started yesterday evening and is
  /// still running past midnight is still found. Returns null if
  /// [referenceZone] isn't a recognised IANA name — callers fall back to the
  /// zone-unaware behaviour rather than crash.
  (DateTime start, DateTime end)? _occurrenceBracketing(
    DateTime nowUtc,
    String referenceZone,
  ) {
    final tz.Location location;
    try {
      location = tz.getLocation(referenceZone);
    } catch (_) {
      return null;
    }

    final refNow = tz.TZDateTime.from(nowUtc, location);
    (DateTime, DateTime)? fallback;

    for (final dayOffset in [0, -1, 1]) {
      final day = DateTime(
        refNow.year,
        refNow.month,
        refNow.day,
      ).add(Duration(days: dayOffset));
      final start = tz.TZDateTime(
        location,
        day.year,
        day.month,
        day.day,
        startMinute ~/ 60,
        startMinute % 60,
      );
      var end = tz.TZDateTime(
        location,
        day.year,
        day.month,
        day.day,
        endMinute ~/ 60,
        endMinute % 60,
      );
      if (crossesMidnight) end = end.add(const Duration(days: 1));

      // Stripped to plain DateTimes here, not left as TZDateTime — a
      // TZDateTime's own .toLocal() does not resolve against this device's
      // real system offset, so a caller doing .toLocal() later (timeLabelIn
      // does exactly that) would silently get back UTC unchanged otherwise.
      final startUtc = toPlainUtc(start);
      final endUtc = toPlainUtc(end);
      fallback ??= (startUtc, endUtc);

      if (!nowUtc.isBefore(startUtc) && nowUtc.isBefore(endUtc)) {
        return (startUtc, endUtc);
      }
    }

    // Not currently in progress — today's occurrence is still the
    // meaningful one to report back for a time label.
    return fallback;
  }

  /// Whether this window (interpreted as wall-clock time in [referenceZone])
  /// covers the current moment, correctly regardless of which zone the
  /// viewer's own device happens to be in.
  bool isInProgressIn(String referenceZone) {
    final nowUtc = DateTime.now().toUtc();
    final occurrence = _occurrenceBracketing(nowUtc, referenceZone);
    if (occurrence == null) return isInProgress;
    return !nowUtc.isBefore(occurrence.$1) && nowUtc.isBefore(occurrence.$2);
  }

  /// "8:00 PM – 2:00 AM", converted from wall-clock time in [referenceZone]
  /// to this device's own local zone — so a shift entered as 8pm in Lagos
  /// reads as 3pm to a viewer in New York, not as 8pm.
  String timeLabelIn(String referenceZone) {
    final nowUtc = DateTime.now().toUtc();
    final occurrence = _occurrenceBracketing(nowUtc, referenceZone);
    if (occurrence == null) return timeLabel;

    final startLocal = occurrence.$1.toLocal();
    final endLocal = occurrence.$2.toLocal();
    final fmt = DateFormat('h:mm a');
    final label = '${fmt.format(startLocal)} – ${fmt.format(endLocal)}';

    final crosses =
        DateTime(startLocal.year, startLocal.month, startLocal.day) !=
        DateTime(endLocal.year, endLocal.month, endLocal.day);
    return crosses ? '$label (+1)' : label;
  }

  ShiftModel copyWith({
    String? shiftId,
    String? workerId,
    String? workerName,
    String? account,
    int? startMinute,
    int? endMinute,
    String? note,
  }) {
    return ShiftModel(
      shiftId: shiftId ?? this.shiftId,
      workerId: workerId ?? this.workerId,
      workerName: workerName ?? this.workerName,
      account: account ?? this.account,
      startMinute: startMinute ?? this.startMinute,
      endMinute: endMinute ?? this.endMinute,
      note: note ?? this.note,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'workerId': workerId,
    'workerName': workerName,
    'account': account,
    'startMinute': startMinute,
    'endMinute': endMinute,
    'note': note,
    'createdAt': Timestamp.fromDate(createdAt),
  };

  factory ShiftModel.fromMap(Map<String, dynamic> map, String docId) {
    return ShiftModel(
      shiftId: docId,
      workerId: map['workerId'] as String? ?? '',
      workerName: map['workerName'] as String? ?? '',
      account: map['account'] as String? ?? '',
      startMinute: (map['startMinute'] as num?)?.toInt() ?? 0,
      endMinute: (map['endMinute'] as num?)?.toInt() ?? 0,
      note: map['note'] as String? ?? '',
      createdAt: DateParser.parseOrNow(map['createdAt']),
    );
  }

  /// By time of day, so a worker's card reads top-to-bottom the way their day
  /// actually runs.
  static int byStart(ShiftModel a, ShiftModel b) =>
      a.startMinute.compareTo(b.startMinute);
}
