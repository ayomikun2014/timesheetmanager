import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';
import 'payroll_models.dart';

/// How a payment was actually made. Shown on the paystub, not used in any
/// calculation.
enum PaymentMethod {
  cash('Cash'),
  transfer('Transfer'),
  cheque('Cheque'),
  other('Other');

  final String label;
  const PaymentMethod(this.label);

  static PaymentMethod fromString(String? value) {
    if (value == null) return PaymentMethod.transfer;
    return PaymentMethod.values.firstWhere(
      (e) => e.name == value || e.label.toLowerCase() == value.toLowerCase(),
      orElse: () => PaymentMethod.transfer,
    );
  }
}

/// One worker's payment detail for one payroll week — captured when the
/// admin marks a row's [PayrollPaymentStatus], not just a paid/unpaid flag.
///
/// Payment tracking is per-week and happens independently of the payroll
/// figures the admin typed, so it lives in its own collection (see the
/// `paidWorkerIds` mechanism this extends).
class PaymentRecordModel {
  final String workerId;

  /// The pay period this payment settles — the week id of the period's first
  /// week. Named [weekId] because on a weekly project that is exactly what it
  /// is, and records written before pay periods existed already say so.
  final String weekId;

  /// Which project's payroll paid it. Empty on records written before payroll
  /// was split by project, when one run covered everything.
  final String projectId;
  final PayrollPaymentStatus status;
  final DateTime? paymentDate;
  final PaymentMethod paymentMethod;
  final String referenceNumber;
  final String notes;

  /// Admin username/id who confirmed the payment.
  final String paidBy;
  final DateTime? paidAt;

  const PaymentRecordModel({
    required this.workerId,
    required this.weekId,
    this.projectId = '',
    this.status = PayrollPaymentStatus.pending,
    this.paymentDate,
    this.paymentMethod = PaymentMethod.transfer,
    this.referenceNumber = '',
    this.notes = '',
    this.paidBy = '',
    this.paidAt,
  });

  PaymentRecordModel copyWith({
    PayrollPaymentStatus? status,
    DateTime? paymentDate,
    PaymentMethod? paymentMethod,
    String? referenceNumber,
    String? notes,
    String? paidBy,
    DateTime? paidAt,
  }) {
    return PaymentRecordModel(
      workerId: workerId,
      weekId: weekId,
      projectId: projectId,
      status: status ?? this.status,
      paymentDate: paymentDate ?? this.paymentDate,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      notes: notes ?? this.notes,
      paidBy: paidBy ?? this.paidBy,
      paidAt: paidAt ?? this.paidAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'workerId': workerId,
    'weekId': weekId,
    'projectId': projectId,
    'status': status.name,
    'paymentDate': paymentDate != null
        ? Timestamp.fromDate(paymentDate!)
        : null,
    'paymentMethod': paymentMethod.name,
    'referenceNumber': referenceNumber,
    'notes': notes,
    'paidBy': paidBy,
    'paidAt': paidAt != null ? Timestamp.fromDate(paidAt!) : null,
  };

  factory PaymentRecordModel.fromMap(Map<String, dynamic> map) {
    return PaymentRecordModel(
      workerId: map['workerId'] as String? ?? '',
      weekId: map['weekId'] as String? ?? '',
      projectId: map['projectId'] as String? ?? '',
      status: PayrollPaymentStatus.fromString(
        map['status'] as String? ?? 'pending',
      ),
      paymentDate: DateParser.parse(map['paymentDate']),
      paymentMethod: PaymentMethod.fromString(map['paymentMethod'] as String?),
      referenceNumber: map['referenceNumber'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
      paidBy: map['paidBy'] as String? ?? '',
      paidAt: DateParser.parse(map['paidAt']),
    );
  }
}
