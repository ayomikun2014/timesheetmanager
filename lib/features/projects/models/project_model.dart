import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';
import '../../../shared/utils/week_helper.dart';

/// How often a project pays out.
///
/// The number of [weeks] is what the rest of the app actually uses — a pay
/// period is always a whole number of ISO weeks, so adding a longer cycle
/// later (four-weekly, say) needs nothing but another entry here.
enum PayCycle {
  weekly('Weekly', 1),
  biweekly('Bi-weekly', 2);

  /// Human label for dropdowns and badges.
  final String label;

  /// How many consecutive ISO weeks one pay period covers.
  final int weeks;

  const PayCycle(this.label, this.weeks);

  /// Projects saved before this existed, and anything unrecognised, are
  /// weekly — that is how the app behaved when they were written, so it is
  /// the only reading that keeps their history honest.
  static PayCycle fromString(String? value) {
    if (value == null) return PayCycle.weekly;
    return PayCycle.values.firstWhere(
      (c) => c.name == value || c.label.toLowerCase() == value.toLowerCase(),
      orElse: () => PayCycle.weekly,
    );
  }
}

/// A body of work with its own pay cycle.
///
/// Projects used to be nothing but strings in an admin-editable list. They are
/// a real record now because two projects can pay on different cadences —
/// one weekly, one fortnightly — and a cadence needs somewhere to live.
///
/// [name] stays the identity workers see and the value written onto every
/// submission; [projectId] is a slug of it, so existing submissions can be
/// matched to their project without a data rewrite.
class ProjectModel {
  final String projectId;
  final String name;
  final PayCycle payCycle;

  /// The Monday period 1 starts on. Only meaningful for cycles longer than a
  /// week — it is what decides which fortnight a given week falls into.
  ///
  /// Always stored normalised to a Monday.
  final DateTime anchorMonday;

  /// Inactive projects keep all their history but stop being offered to
  /// workers. Projects are never really deleted for that reason.
  final bool active;

  /// ARGB value used for the project's badge, so two projects stay tellable
  /// apart at a glance on the payroll overview.
  final int colorValue;

  final DateTime createdAt;

  ProjectModel({
    required this.projectId,
    required this.name,
    this.payCycle = PayCycle.weekly,
    DateTime? anchorMonday,
    this.active = true,
    this.colorValue = defaultColorValue,
    required this.createdAt,
  }) : anchorMonday = WeekHelper.getMonday(anchorMonday ?? createdAt);

  /// Indigo 600 — the app's primary, used until the admin picks something.
  static const int defaultColorValue = 0xFF4F46E5;

  /// Palette offered in the project editor. Deliberately small: these are
  /// identity badges, not a theme.
  static const List<int> palette = [
    0xFF4F46E5, // Indigo
    0xFF0EA5E9, // Sky
    0xFF10B981, // Emerald
    0xFFF59E0B, // Amber
    0xFFEF4444, // Red
    0xFF8B5CF6, // Violet
    0xFF14B8A6, // Teal
    0xFFEC4899, // Pink
  ];

  /// Stable document id derived from the name: lowercase, non-alphanumerics
  /// collapsed to single dashes.
  ///
  /// Deriving rather than generating is what lets the migration adopt every
  /// submission already written with a plain project name.
  static String slugify(String name) {
    final slug = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'project' : slug;
  }

  factory ProjectModel.create({
    required String name,
    PayCycle payCycle = PayCycle.weekly,
    DateTime? anchorMonday,
    bool active = true,
    int colorValue = defaultColorValue,
    DateTime? createdAt,
  }) {
    final now = createdAt ?? DateTime.now();
    return ProjectModel(
      projectId: slugify(name),
      name: name.trim(),
      payCycle: payCycle,
      anchorMonday: anchorMonday ?? now,
      active: active,
      colorValue: colorValue,
      createdAt: now,
    );
  }

  /// Whether a pay period on this project spans more than one week — the one
  /// question most of the UI actually asks.
  bool get isMultiWeek => payCycle.weeks > 1;

  ProjectModel copyWith({
    String? name,
    PayCycle? payCycle,
    DateTime? anchorMonday,
    bool? active,
    int? colorValue,
  }) {
    return ProjectModel(
      // Never re-slugged from a new name: the id is what already-written
      // submissions and payroll runs point at, so renaming a project must
      // not orphan its history.
      projectId: projectId,
      name: name ?? this.name,
      payCycle: payCycle ?? this.payCycle,
      anchorMonday: anchorMonday ?? this.anchorMonday,
      active: active ?? this.active,
      colorValue: colorValue ?? this.colorValue,
      createdAt: createdAt,
    );
  }

  factory ProjectModel.fromMap(Map<String, dynamic> map, String docId) {
    final created = DateParser.parseOrNow(map['createdAt']);
    return ProjectModel(
      projectId: docId,
      name: (map['name'] as String?)?.trim() ?? docId,
      payCycle: PayCycle.fromString(map['payCycle'] as String?),
      anchorMonday: map['anchorMonday'] == null
          ? created
          : DateParser.parseOrNow(map['anchorMonday']),
      active: map['active'] as bool? ?? true,
      colorValue: (map['colorValue'] as num?)?.toInt() ?? defaultColorValue,
      createdAt: created,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'payCycle': payCycle.name,
    'anchorMonday': Timestamp.fromDate(anchorMonday),
    'active': active,
    'colorValue': colorValue,
    'createdAt': Timestamp.fromDate(createdAt),
  };

  @override
  bool operator ==(Object other) =>
      other is ProjectModel &&
      other.projectId == projectId &&
      other.name == name &&
      other.payCycle == payCycle &&
      other.anchorMonday == anchorMonday &&
      other.active == active &&
      other.colorValue == colorValue;

  @override
  int get hashCode => Object.hash(
    projectId,
    name,
    payCycle,
    anchorMonday,
    active,
    colorValue,
  );
}
