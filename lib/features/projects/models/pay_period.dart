import 'package:intl/intl.dart';

import '../../../shared/utils/week_helper.dart';
import 'project_model.dart';

/// One payable stretch of time on one project.
///
/// A week is still the atomic unit of work — every submission carries a
/// `weekId` and always will. A pay period is simply a run of consecutive
/// weeks, and its **id is the weekId of its first week**.
///
/// That identity is what makes multi-cadence payroll cheap: on a weekly
/// project a period is one week, so `periodId == weekId` and every payroll
/// run, payment record and paystub already written stays exactly where it
/// was. Only longer cycles produce ids that cover more than they used to.
class PayPeriod {
  final String projectId;
  final PayCycle cycle;

  /// Monday the period opens on. Always normalised.
  final DateTime start;

  const PayPeriod._({
    required this.projectId,
    required this.cycle,
    required this.start,
  });

  /// How many weeks this period covers.
  int get weeks => cycle.weeks;

  /// The period's key. Deliberately the first week's id — see the class doc.
  String get id => WeekHelper.getWeekId(start);

  /// Sunday the period closes on, inclusive.
  DateTime get end => start.add(Duration(days: weeks * 7 - 1));

  /// Every ISO week inside the period, in order. This is what payroll filters
  /// submissions by, so a fortnight picks up both of its weeks.
  List<String> get weekIds => List.generate(
    weeks,
    (i) => WeekHelper.getWeekId(start.add(Duration(days: i * 7))),
  );

  bool containsWeek(String weekId) => weekIds.contains(weekId);

  bool containsDate(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  /// "27 Jul – 2 Aug" / "27 Jul – 9 Aug".
  String get shortLabel {
    final fmt = DateFormat('d MMM');
    return '${fmt.format(start)} – ${fmt.format(end)}';
  }

  /// "Mon 27 July to Sunday 2 Aug" — the long form the week pickers already
  /// use, so a weekly project reads exactly as it did before.
  String get label {
    final startStr = DateFormat('EEE d MMMM').format(start);
    final endStr = DateFormat('EEEE d MMM').format(end);
    return '$startStr to $endStr';
  }

  /// Short range with the cadence spelled out, for places showing more than
  /// one project at once: "27 Jul – 9 Aug · Bi-weekly".
  String get labelWithCycle => '$shortLabel · ${cycle.label}';

  PayPeriod get previous => PayPeriod._(
    projectId: projectId,
    cycle: cycle,
    start: start.subtract(Duration(days: weeks * 7)),
  );

  PayPeriod get next => PayPeriod._(
    projectId: projectId,
    cycle: cycle,
    start: start.add(Duration(days: weeks * 7)),
  );

  /// The period [date] falls into on [project].
  ///
  /// Weekly projects need no anchor: the period is simply that date's week.
  /// Longer cycles count whole periods out from the project's anchor Monday,
  /// forwards or backwards, so dates before the anchor still land somewhere
  /// sensible instead of clamping onto period 1.
  factory PayPeriod.forDate(ProjectModel project, DateTime date) {
    final weekMonday = WeekHelper.getMonday(date);
    if (project.payCycle.weeks <= 1) {
      return PayPeriod._(
        projectId: project.projectId,
        cycle: project.payCycle,
        start: weekMonday,
      );
    }

    final anchor = WeekHelper.getMonday(project.anchorMonday);
    final span = project.payCycle.weeks * 7;
    // Floor division, not truncation: a date two weeks before the anchor
    // belongs to period -1, and truncating toward zero would put it in
    // period 0 alongside the anchor's own fortnight.
    final index = (_daysBetween(anchor, weekMonday) / span).floor();

    return PayPeriod._(
      projectId: project.projectId,
      cycle: project.payCycle,
      start: anchor.add(Duration(days: index * span)),
    );
  }

  /// The period [periodId] names on [project].
  ///
  /// Realigns rather than trusting the id: if the admin moved the anchor
  /// after a run was saved, the stored id may no longer sit on a period
  /// boundary, and silently working from a half-period would misreport what
  /// was paid. Resolving through [PayPeriod.forDate] snaps it back onto the
  /// project's real grid.
  factory PayPeriod.fromId(ProjectModel project, String periodId) {
    return PayPeriod.forDate(project, WeekHelper.dateFromWeekId(periodId));
  }

  /// The period containing today.
  factory PayPeriod.current(ProjectModel project) =>
      PayPeriod.forDate(project, DateTime.now());

  /// [count] periods ending with the current one, newest first.
  static List<PayPeriod> recent(ProjectModel project, [int count = 6]) {
    final list = <PayPeriod>[];
    var period = PayPeriod.current(project);
    for (var i = 0; i < count; i++) {
      list.add(period);
      period = period.previous;
    }
    return list;
  }

  /// Whole days between two midnight-local dates.
  ///
  /// Goes through UTC because `DateTime.difference` measures elapsed time: a
  /// DST boundary between the two makes it 23 or 25 hours, and `inDays`
  /// truncates that to the wrong number of days.
  static int _daysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }

  @override
  bool operator ==(Object other) =>
      other is PayPeriod &&
      other.projectId == projectId &&
      other.cycle == cycle &&
      other.start == start;

  @override
  int get hashCode => Object.hash(projectId, cycle, start);

  @override
  String toString() => 'PayPeriod($projectId, $id, $shortLabel)';
}
