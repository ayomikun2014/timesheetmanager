import 'package:cloud_firestore/cloud_firestore.dart';

/// Defines how frequently a broadcast is displayed to a user.
class BroadcastDisplayType {
  static const String oncePerDay = 'once_per_day';
  static const String oneTime = 'one_time';
}

/// Defines urgency/priority levels for broadcast messages.
class BroadcastPriority {
  static const String normal = 'normal';
  static const String important = 'important';
  static const String critical = 'critical';
}

/// Represents a broadcast announcement created by an administrator.
class BroadcastModel {
  final String id;
  final String title;
  final String content;
  final String displayType; // 'once_per_day' or 'one_time'
  final String priority; // 'normal', 'important', 'critical'
  final bool isActive;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String createdBy;

  const BroadcastModel({
    required this.id,
    required this.title,
    required this.content,
    required this.displayType,
    this.priority = BroadcastPriority.normal,
    required this.isActive,
    required this.createdAt,
    this.updatedAt,
    required this.createdBy,
  });

  bool get isOneTime => displayType == BroadcastDisplayType.oneTime;
  bool get isOncePerDay => displayType == BroadcastDisplayType.oncePerDay;

  bool get isCritical => priority == BroadcastPriority.critical;
  bool get isImportant => priority == BroadcastPriority.important;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'displayType': displayType,
      'priority': priority,
      'isActive': isActive,
      'createdAt': Timestamp.fromDate(createdAt),
      if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt!),
      'createdBy': createdBy,
    };
  }

  factory BroadcastModel.fromMap(Map<String, dynamic> map, [String? docId]) {
    DateTime parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val) ?? DateTime.now();
      if (val is DateTime) return val;
      return DateTime.now();
    }

    return BroadcastModel(
      id: docId ?? (map['id'] as String? ?? ''),
      title: map['title'] as String? ?? '',
      content: map['content'] as String? ?? '',
      displayType:
          map['displayType'] as String? ?? BroadcastDisplayType.oneTime,
      priority: map['priority'] as String? ?? BroadcastPriority.normal,
      isActive: map['isActive'] as bool? ?? true,
      createdAt: parseDate(map['createdAt']),
      updatedAt: map['updatedAt'] != null ? parseDate(map['updatedAt']) : null,
      createdBy: map['createdBy'] as String? ?? 'Admin',
    );
  }

  BroadcastModel copyWith({
    String? id,
    String? title,
    String? content,
    String? displayType,
    String? priority,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdBy,
  }) {
    return BroadcastModel(
      id: id ?? this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      displayType: displayType ?? this.displayType,
      priority: priority ?? this.priority,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
    );
  }
}
