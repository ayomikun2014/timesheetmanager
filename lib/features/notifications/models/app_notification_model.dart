import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';

/// What happened, so the UI can pick an icon and colour without parsing text.
enum NotificationType {
  workSubmitted('Work submitted'),
  workUpdated('Work updated'),
  workDeleted('Work deleted'),
  workerRegistered('New worker'),
  bankDetailsUpdated('Bank details'),
  profileUpdated('Profile updated'),
  paymentMade('Payment'),
  paystubReady('Paystub ready'),
  shiftScheduled('Shift scheduled'),
  shiftCancelled('Shift cancelled'),
  shiftStartingSoon('Shift starting soon'),
  shiftStarted('Shift started'),
  shiftEndingSoon('Shift ending soon'),
  shiftEnded('Shift ended'),
  passwordReset('Password reset'),
  accountDisabled('Account disabled'),
  general('Notification');

  final String label;
  const NotificationType(this.label);

  static NotificationType fromString(String? value) {
    if (value == null) return NotificationType.general;
    return NotificationType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => NotificationType.general,
    );
  }
}

/// A single in-app notification.
///
/// [recipientId] is either a specific worker's id or [adminAudience]. Keeping
/// admins as one shared audience rather than fanning a copy out per admin
/// means a message stays a single document no matter how many admins exist.
class AppNotificationModel {
  /// Sentinel recipient meaning "whoever is signed in as admin".
  static const String adminAudience = 'all_admins';

  final String notificationId;
  final String recipientId;
  final NotificationType type;
  final String title;
  final String message;

  /// Who or what the notification is about (worker id, week id), so tapping it
  /// can navigate somewhere useful.
  final String referenceId;

  /// Read receipts are per-viewer because the admin audience is shared — one
  /// admin reading a message must not mark it read for everyone.
  final List<String> readBy;

  final DateTime timestamp;

  const AppNotificationModel({
    required this.notificationId,
    required this.recipientId,
    required this.type,
    required this.title,
    required this.message,
    this.referenceId = '',
    this.readBy = const [],
    required this.timestamp,
  });

  bool get isForAdmins => recipientId == adminAudience;

  bool isReadBy(String viewerId) => readBy.contains(viewerId);

  Map<String, dynamic> toMap() => {
    'recipientId': recipientId,
    'type': type.name,
    'title': title,
    'message': message,
    'referenceId': referenceId,
    'readBy': readBy,
    'timestamp': Timestamp.fromDate(timestamp),
  };

  factory AppNotificationModel.fromMap(Map<String, dynamic> map, String docId) {
    final rawReadBy = map['readBy'];
    return AppNotificationModel(
      notificationId: docId,
      recipientId: map['recipientId'] as String? ?? adminAudience,
      type: NotificationType.fromString(map['type'] as String?),
      title: map['title'] as String? ?? 'Notification',
      message: map['message'] as String? ?? '',
      referenceId: map['referenceId'] as String? ?? '',
      readBy: rawReadBy is List ? rawReadBy.whereType<String>().toList() : [],
      timestamp: DateParser.parseOrNow(map['timestamp']),
    );
  }
}
