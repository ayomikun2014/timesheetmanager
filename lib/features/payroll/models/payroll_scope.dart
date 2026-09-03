import '../../projects/models/pay_period.dart';
import '../../projects/models/project_model.dart';

/// One payroll run: a project, and one of its pay periods.
///
/// Payroll used to be addressed by week alone, which worked only while every
/// project paid on the same cadence. Two projects can now close different
/// stretches of time, so "which payroll" needs both halves — and every figure,
/// paid mark and paystub is filed under the pair.
///
/// [storageKey] is the document id those records live at. It is deliberately
/// **not** the bare week id any more, with one consequence worth knowing:
/// records written before the split still sit at `{weekId}` and are read back
/// through the legacy fallbacks in the database layer.
class PayrollScope {
  final String projectId;

  /// Denormalised for labels and audit lines, so callers holding a scope do
  /// not have to look the project up again to name it.
  final String projectName;

  final PayPeriod period;

  const PayrollScope({
    required this.projectId,
    required this.projectName,
    required this.period,
  });

  factory PayrollScope.of(ProjectModel project, PayPeriod period) =>
      PayrollScope(
        projectId: project.projectId,
        projectName: project.name,
        period: period,
      );

  /// The scope covering [date] on [project].
  factory PayrollScope.forDate(ProjectModel project, DateTime date) =>
      PayrollScope.of(project, PayPeriod.forDate(project, date));

  /// The scope for the period [periodId] names on [project].
  factory PayrollScope.fromPeriodId(ProjectModel project, String periodId) =>
      PayrollScope.of(project, PayPeriod.fromId(project, periodId));

  /// The period's key — the week id of its first week.
  String get periodId => period.id;

  /// Every ISO week the period covers. Payroll filters timesheets by this, so
  /// a fortnight picks up both of its weeks.
  List<String> get weekIds => period.weekIds;

  /// Whether this scope covers exactly one week, and therefore *could* have a
  /// record from before payroll was split by project. A fortnight never had
  /// one, because fortnights did not exist then.
  bool get mayHaveLegacyRecord => period.weeks == 1;

  /// The week id a pre-split record for this period would have been filed
  /// under, or null when there cannot be one.
  String? get legacyKey => mayHaveLegacyRecord ? periodId : null;

  /// Firestore document id for this run's figures and payment status.
  ///
  /// The separator is doubled so it cannot be produced by either half: week
  /// ids contain a single dash, and project slugs collapse runs of
  /// punctuation to one dash, so `__` only ever appears between them.
  String get storageKey => '${projectId}__$periodId';

  /// Splits a [storageKey] back into its project and period halves.
  ///
  /// A key with no separator is a pre-split record, and is reported as
  /// belonging to no project — which is exactly what it was.
  static ({String projectId, String periodId}) parseKey(String key) {
    final index = key.indexOf('__');
    if (index < 0) return (projectId: '', periodId: key);
    return (
      projectId: key.substring(0, index),
      periodId: key.substring(index + 2),
    );
  }

  /// "Diamond · 27 Jul – 9 Aug"
  String get label => '$projectName · ${period.shortLabel}';

  PayrollScope copyWith({PayPeriod? period}) => PayrollScope(
    projectId: projectId,
    projectName: projectName,
    period: period ?? this.period,
  );

  @override
  bool operator ==(Object other) =>
      other is PayrollScope &&
      other.projectId == projectId &&
      other.period == period;

  @override
  int get hashCode => Object.hash(projectId, period);

  @override
  String toString() => 'PayrollScope($storageKey)';
}
