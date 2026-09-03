import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';

class WorkerModel {
  final String workerId;
  final String workerCode;
  final String username;
  final bool active;
  final String passwordHash;

  /// Profile image URL and Firebase Storage path
  final String photoUrl;
  final String photoPath;

  /// Bank details the worker supplies so the admin can pay them. Empty until
  /// the worker fills them in.
  final String accountName;
  final String accountNumber;
  final String bankName;

  // ── Employment profile ─────────────────────────────────────────────────
  // Required before a paystub can be issued (see [hasEmploymentProfile]).
  // Blank on every account created before this existed, same as bank details.
  final String fullLegalName;

  final String phone;
  final String email;
  final String address;
  final String city;
  final String state;
  final String country;
  final String postalCode;

  final DateTime createdAt;
  final DateTime? lastLogin;

  WorkerModel({
    required this.workerId,
    required this.workerCode,
    required this.username,
    this.active = true,
    this.passwordHash = '',
    this.photoUrl = '',
    this.photoPath = '',
    this.accountName = '',
    this.accountNumber = '',
    this.bankName = '',
    this.fullLegalName = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.city = '',
    this.state = '',
    this.country = '',
    this.postalCode = '',
    required this.createdAt,
    this.lastLogin,
  });

  /// Whether this account has a password set (accounts created before the
  /// password migration may not).
  bool get hasPassword => passwordHash.isNotEmpty;

  /// Whether the worker has supplied payment details. The account number is
  /// the field payroll actually needs, so it's what gates the prompt.
  bool get hasBankDetails => accountNumber.trim().isNotEmpty;

  /// Required fields for a paystub to carry real employee information.
  bool get hasEmploymentProfile =>
      fullLegalName.trim().isNotEmpty &&
      phone.trim().isNotEmpty &&
      email.trim().isNotEmpty &&
      address.trim().isNotEmpty &&
      city.trim().isNotEmpty &&
      state.trim().isNotEmpty &&
      country.trim().isNotEmpty;

  factory WorkerModel.fromMap(Map<String, dynamic> map, String docId) {
    return WorkerModel(
      workerId: docId,
      workerCode: map['workerCode'] ?? '',
      username: map['username'] ?? '',
      active: map['active'] ?? true,
      passwordHash: map['passwordHash'] ?? '',
      photoUrl: map['photoUrl'] ?? '',
      photoPath: map['photoPath'] ?? '',
      accountName: map['accountName'] ?? '',
      accountNumber: map['accountNumber'] ?? '',
      bankName: map['bankName'] ?? '',
      fullLegalName: map['fullLegalName'] ?? '',
      phone: map['phone'] ?? '',
      email: map['email'] ?? '',
      address: map['address'] ?? '',
      city: map['city'] ?? '',
      state: map['state'] ?? '',
      country: map['country'] ?? '',
      postalCode: map['postalCode'] ?? '',
      createdAt: DateParser.parseOrNow(map['createdAt']),
      lastLogin: DateParser.parse(map['lastLogin']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'workerCode': workerCode,
      'username': username,
      'active': active,
      'passwordHash': passwordHash,
      'photoUrl': photoUrl,
      'photoPath': photoPath,
      'accountName': accountName,
      'accountNumber': accountNumber,
      'bankName': bankName,
      'fullLegalName': fullLegalName,
      'phone': phone,
      'email': email,
      'address': address,
      'city': city,
      'state': state,
      'country': country,
      'postalCode': postalCode,
      'createdAt': Timestamp.fromDate(createdAt),
      'lastLogin': lastLogin != null ? Timestamp.fromDate(lastLogin!) : null,
    };
  }

  WorkerModel copyWith({
    String? workerId,
    String? workerCode,
    String? username,
    bool? active,
    String? passwordHash,
    String? photoUrl,
    String? photoPath,
    String? accountName,
    String? accountNumber,
    String? bankName,
    String? fullLegalName,
    String? phone,
    String? email,
    String? address,
    String? city,
    String? state,
    String? country,
    String? postalCode,
    DateTime? createdAt,
    DateTime? lastLogin,
  }) {
    return WorkerModel(
      workerId: workerId ?? this.workerId,
      workerCode: workerCode ?? this.workerCode,
      username: username ?? this.username,
      active: active ?? this.active,
      passwordHash: passwordHash ?? this.passwordHash,
      photoUrl: photoUrl ?? this.photoUrl,
      photoPath: photoPath ?? this.photoPath,
      accountName: accountName ?? this.accountName,
      accountNumber: accountNumber ?? this.accountNumber,
      bankName: bankName ?? this.bankName,
      fullLegalName: fullLegalName ?? this.fullLegalName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      address: address ?? this.address,
      city: city ?? this.city,
      state: state ?? this.state,
      country: country ?? this.country,
      postalCode: postalCode ?? this.postalCode,
      createdAt: createdAt ?? this.createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
    );
  }
}
