import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';

class AuditLogModel {
  final String logId;
  final String action;
  final String performedBy;
  final String details;
  final DateTime timestamp;

  AuditLogModel({
    required this.logId,
    required this.action,
    required this.performedBy,
    required this.details,
    required this.timestamp,
  });

  factory AuditLogModel.fromMap(Map<String, dynamic> map, String docId) {
    return AuditLogModel(
      logId: docId,
      action: map['action'] ?? '',
      performedBy: map['performedBy'] ?? 'System',
      details: map['details'] ?? '',
      timestamp: DateParser.parseOrNow(map['timestamp']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'action': action,
      'performedBy': performedBy,
      'details': details,
      'timestamp': Timestamp.fromDate(timestamp),
    };
  }
}
