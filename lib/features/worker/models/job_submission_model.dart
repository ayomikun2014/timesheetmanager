import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';
import '../../../shared/utils/week_helper.dart';
import '../../projects/models/project_model.dart';

/// One batch of identically-timed jobs inside a submission.
///
/// A worker often does several batches for the same client on the same day at
/// different rates — 20 jobs at 5 minutes plus 10 at 20 — so a submission
/// holds a list of these rather than a single jobs/minutes pair.
class JobEntry {
  final int jobs;
  final int minutesPerJob;

  const JobEntry({required this.jobs, required this.minutesPerJob});

  int get totalMinutes => jobs * minutesPerJob;

  JobEntry copyWith({int? jobs, int? minutesPerJob}) => JobEntry(
    jobs: jobs ?? this.jobs,
    minutesPerJob: minutesPerJob ?? this.minutesPerJob,
  );

  Map<String, dynamic> toMap() => {
    'jobs': jobs,
    'minutesPerJob': minutesPerJob,
  };

  factory JobEntry.fromMap(Map<String, dynamic> map) => JobEntry(
    jobs: (map['jobs'] as num?)?.toInt() ?? 0,
    minutesPerJob: (map['minutesPerJob'] as num?)?.toInt() ?? 0,
  );
}

class JobSubmissionModel {
  final String submissionId;
  final String weekId;
  final String workerId;
  final String workerCode;
  final String username;
  final DateTime date;
  final String account;

  /// The project's display name, as the worker picked it. Kept alongside
  /// [projectId] so an old submission still reads correctly after its project
  /// is renamed or deleted.
  final String project;

  /// Which project this work belongs to, and therefore which pay cycle pays
  /// for it.
  ///
  /// Derived from [project] when absent rather than backfilled: the id is a
  /// slug of the name, so every submission written before projects were real
  /// records resolves to the right one on read, with nothing to migrate.
  final String projectId;

  /// The job batches making up this submission. Always has at least one entry;
  /// submissions saved before multi-entry support collapse to a single one.
  final List<JobEntry> entries;

  final int jobsCompleted;
  final int totalMinutes;
  final double decimalHours;
  final DateTime createdAt;
  final DateTime updatedAt;

  JobSubmissionModel({
    required this.submissionId,
    required this.weekId,
    required this.workerId,
    required this.workerCode,
    required this.username,
    required this.date,
    required this.account,
    required this.project,
    String? projectId,
    required this.entries,
    required this.jobsCompleted,
    required this.totalMinutes,
    required this.decimalHours,
    required this.createdAt,
    required this.updatedAt,
    // Defaulted rather than required so the id can never disagree with the
    // name: a caller that knows the project passes it, and everyone else
    // gets the slug of whatever name they supplied.
  }) : projectId = (projectId == null || projectId.isEmpty)
           ? ProjectModel.slugify(project)
           : projectId;

  /// Builds a submission from its job batches, deriving the aggregate totals
  /// and the week id. Entries with no jobs or no minutes are dropped.
  factory JobSubmissionModel.create({
    String submissionId = '',
    required String workerId,
    required String workerCode,
    required String username,
    required DateTime date,
    required String account,
    required String project,
    String? projectId,
    required List<JobEntry> entries,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final cleaned = entries
        .where((e) => e.jobs > 0 && e.minutesPerJob > 0)
        .toList();

    final totalJobs = cleaned.fold<int>(0, (acc, e) => acc + e.jobs);
    final totMins = cleaned.fold<int>(0, (acc, e) => acc + e.totalMinutes);
    final decHours = double.parse((totMins / 60.0).toStringAsFixed(2));
    final week = WeekHelper.getWeekId(date);
    final now = DateTime.now();

    return JobSubmissionModel(
      submissionId: submissionId,
      weekId: week,
      workerId: workerId,
      workerCode: workerCode,
      username: username,
      date: DateTime(date.year, date.month, date.day),
      account: account,
      project: project,
      projectId: projectId,
      entries: cleaned,
      jobsCompleted: totalJobs,
      totalMinutes: totMins,
      decimalHours: decHours,
      createdAt: createdAt ?? now,
      updatedAt: updatedAt ?? now,
    );
  }

  /// Human-readable breakdown, e.g. "20 x 5m + 10 x 20m". Falls back to the
  /// plain duration when there's only one batch.
  String get formattedBreakdown {
    if (entries.length <= 1) return formattedDuration;
    return entries.map((e) => '${e.jobs}x${e.minutesPerJob}m').join(' + ');
  }

  String get formattedDuration {
    if (totalMinutes <= 0) return '0m';
    final hrs = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hrs == 0) return '${mins}m';
    if (mins == 0) return '${hrs}h';
    return '${hrs}h ${mins}m';
  }

  String get dateIso {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  factory JobSubmissionModel.fromMap(Map<String, dynamic> map, String docId) {
    // Submissions written before multi-entry support have a single
    // jobsCompleted/minutesPerJob pair; represent those as one entry so the
    // rest of the app only ever deals with the list form.
    final rawEntries = map['entries'];
    final entries = <JobEntry>[];
    if (rawEntries is List && rawEntries.isNotEmpty) {
      for (final e in rawEntries) {
        if (e is Map) {
          entries.add(JobEntry.fromMap(Map<String, dynamic>.from(e)));
        }
      }
    }
    if (entries.isEmpty) {
      entries.add(
        JobEntry(
          jobs: (map['jobsCompleted'] as num?)?.toInt() ?? 0,
          minutesPerJob: (map['minutesPerJob'] as num?)?.toInt() ?? 0,
        ),
      );
    }

    final jobs =
        (map['jobsCompleted'] as num?)?.toInt() ??
        entries.fold<int>(0, (acc, e) => acc + e.jobs);
    final totMins =
        (map['totalMinutes'] as num?)?.toInt() ??
        entries.fold<int>(0, (acc, e) => acc + e.totalMinutes);
    final decHours =
        (map['decimalHours'] as num?)?.toDouble() ??
        double.parse((totMins / 60.0).toStringAsFixed(2));

    DateTime parsedDate;
    if (map['dateString'] is String &&
        (map['dateString'] as String).isNotEmpty) {
      final str = map['dateString'] as String;
      final parts = str.split('-');
      if (parts.length == 3) {
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null && m != null && d != null) {
          parsedDate = DateTime(y, m, d);
        } else {
          parsedDate = DateTime.tryParse(str) ?? DateTime.now();
        }
      } else {
        parsedDate = DateTime.tryParse(str) ?? DateTime.now();
      }
    } else if (map['date'] != null) {
      parsedDate = DateParser.parseOrNow(map['date']);
    } else {
      parsedDate = DateTime.now();
    }

    final projectName =
        (map['project'] ?? map['projectName'] ?? 'General') as String;

    return JobSubmissionModel(
      submissionId: docId,
      weekId: map['weekId'] ?? WeekHelper.getWeekId(parsedDate),
      workerId: map['workerId'] ?? '',
      workerCode: map['workerCode'] ?? '',
      username: map['username'] ?? '',
      date: DateTime(parsedDate.year, parsedDate.month, parsedDate.day),
      account:
          map['account'] ?? map['clientName'] ?? map['workedFor'] ?? 'Other',
      project: projectName,
      projectId: (map['projectId'] as String?)?.trim().isNotEmpty == true
          ? map['projectId'] as String
          : ProjectModel.slugify(projectName),
      entries: entries,
      jobsCompleted: jobs,
      totalMinutes: totMins,
      decimalHours: decHours,
      createdAt: DateParser.parseOrNow(map['createdAt']),
      updatedAt: DateParser.parseOrNow(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'weekId': weekId,
      'workerId': workerId,
      'workerCode': workerCode,
      'username': username,
      'date': Timestamp.fromDate(date),
      'dateString': dateIso,
      'account': account,
      'project': project,
      'projectId': projectId,
      'entries': entries.map((e) => e.toMap()).toList(),
      'jobsCompleted': jobsCompleted,
      'totalMinutes': totalMinutes,
      'decimalHours': decimalHours,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  JobSubmissionModel copyWith({
    String? submissionId,
    String? weekId,
    String? workerId,
    String? workerCode,
    String? username,
    DateTime? date,
    String? account,
    String? project,
    String? projectId,
    List<JobEntry>? entries,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return JobSubmissionModel.create(
      submissionId: submissionId ?? this.submissionId,
      workerId: workerId ?? this.workerId,
      workerCode: workerCode ?? this.workerCode,
      username: username ?? this.username,
      date: date ?? this.date,
      account: account ?? this.account,
      project: project ?? this.project,
      // Re-slugged from a new name only when the caller did not name the
      // project itself, so renaming in place cannot silently repoint the
      // submission at a project that does not exist.
      projectId: projectId ?? (project == null ? this.projectId : null),
      entries: entries ?? this.entries,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }
}
