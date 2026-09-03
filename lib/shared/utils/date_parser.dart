import 'package:cloud_firestore/cloud_firestore.dart';

/// Robust helper for parsing timestamps across Firestore, JSON, or local storage.
///
/// Handles [Timestamp], [DateTime], ISO [String], milliseconds/seconds [int]/[double],
/// and safely falls back without throwing runtime [TypeError]s.
class DateParser {
  static DateTime? parse(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim());
    }
    if (value is num) {
      final intVal = value.toInt();
      // Heuristic: if less than 1e11 it's seconds, otherwise milliseconds
      if (intVal < 100000000000) {
        return DateTime.fromMillisecondsSinceEpoch(intVal * 1000);
      }
      return DateTime.fromMillisecondsSinceEpoch(intVal);
    }
    return null;
  }

  static DateTime parseOrNow(dynamic value) {
    return parse(value) ?? DateTime.now();
  }
}
