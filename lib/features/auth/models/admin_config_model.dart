import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';

class AdminConfigModel {
  final bool initialized;
  final String adminCodeHash;
  final String companyName;
  final DateTime createdAt;

  AdminConfigModel({
    required this.initialized,
    required this.adminCodeHash,
    this.companyName = 'Time Sheet Manager',
    required this.createdAt,
  });

  factory AdminConfigModel.fromMap(Map<String, dynamic> map) {
    return AdminConfigModel(
      initialized: map['initialized'] ?? false,
      adminCodeHash: map['adminCodeHash'] ?? '',
      companyName: map['companyName'] ?? 'Time Sheet Manager',
      createdAt: DateParser.parseOrNow(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'initialized': initialized,
      'adminCodeHash': adminCodeHash,
      'companyName': companyName,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }
}
