import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/utils/date_parser.dart';

/// The employer side of every paystub, plus the app's branding.
///
/// Deliberately narrow: every field here earns its place by appearing on a
/// payslip (or, in [scheduleTimeZone]'s case, by anchoring the working
/// schedule). Fields that were only ever collected and never printed —
/// website, registration number, HR/payroll contacts, signature and stamp
/// images — have been removed rather than left as dead data the admin has to
/// keep filling in.
///
/// Admin-owned and edited only from the Admin Profile screen. A paystub
/// copies this wholesale at generation time (see the snapshot on
/// `PaystubModel`), so editing here never rewrites history.
class CompanyProfileModel {
  /// Used wherever the app previously hardcoded a product name.
  static const String fallbackName = 'Time Sheet Manager';

  // ── Employer identity, as printed at the head of a payslip ──────────────
  final String name;
  final String address;
  final String city;
  final String state;
  final String country;
  final String postalCode;

  /// Printed as the "TIN" line under the company's contact block, the same
  /// slot a US payslip uses for an EIN.
  final String taxIdentificationNumber;

  /// The logo lives in Firebase Storage. Kept as both the download URL (for
  /// `Image.network` in the settings preview) and the storage path, which is
  /// what lets the PDF generator pull the raw bytes back through the SDK and
  /// lets an old file be deleted when it is replaced.
  final String logoUrl;
  final String logoPath;

  final String currency;

  /// IANA name of the zone the working schedule's times are entered in —
  /// typically where the workforce actually is, not where the admin is
  /// signed in from. Every shift's start/end minute is wall-clock time in
  /// this zone; the schedule screens convert it to each viewer's own local
  /// time for display.
  final String scheduleTimeZone;

  final DateTime? updatedAt;

  const CompanyProfileModel({
    this.name = '',
    this.address = '',
    this.city = '',
    this.state = '',
    this.country = '',
    this.postalCode = '',
    this.taxIdentificationNumber = '',
    this.logoUrl = '',
    this.logoPath = '',
    this.currency = 'NGN',
    this.scheduleTimeZone = 'Africa/Lagos',
    this.updatedAt,
  });

  /// Name to display, never empty — falls back to the original product name so
  /// the UI and PDFs always have something sensible in the header.
  String get displayName => name.trim().isEmpty ? fallbackName : name.trim();

  /// Fields a paystub genuinely needs to read as a legitimate document.
  ///
  /// The TIN and postal code are deliberately optional: a payslip is still
  /// valid without them, and blocking payroll on a missing tax number would
  /// be a worse failure than printing one without it.
  static const List<String> requiredFieldLabels = [
    'Company Name',
    'Address',
    'City',
    'Country',
  ];

  /// Which of [requiredFieldLabels] are still blank.
  List<String> get missingFields => [
    if (name.trim().isEmpty) 'Company Name',
    if (address.trim().isEmpty) 'Address',
    if (city.trim().isEmpty) 'City',
    if (country.trim().isEmpty) 'Country',
  ];

  bool get isComplete => missingFields.isEmpty;

  bool get hasLogo => logoPath.trim().isNotEmpty;

  /// Address as it should read on a document, skipping the parts not filled
  /// in. Kept as one line for compact contexts.
  String get formattedAddress {
    final parts = [
      address.trim(),
      city.trim(),
      state.trim(),
      [country.trim(), postalCode.trim()].where((p) => p.isNotEmpty).join(' '),
    ].where((p) => p.isNotEmpty);
    return parts.join(', ');
  }

  /// The address split the way a letterhead sets it: street on one line,
  /// then "City, State PostalCode" — matching how the paystub template
  /// stacks the employer block. Never returns empty strings.
  List<String> get addressLines {
    final lines = <String>[];
    if (address.trim().isNotEmpty) lines.add(address.trim());

    final locality = [
      city.trim(),
      [state.trim(), postalCode.trim()].where((p) => p.isNotEmpty).join(' '),
    ].where((p) => p.isNotEmpty).join(', ');
    if (locality.isNotEmpty) lines.add(locality);

    if (country.trim().isNotEmpty) lines.add(country.trim());
    return lines;
  }

  CompanyProfileModel copyWith({
    String? name,
    String? address,
    String? city,
    String? state,
    String? country,
    String? postalCode,
    String? taxIdentificationNumber,
    String? logoUrl,
    String? logoPath,
    String? currency,
    String? scheduleTimeZone,
    DateTime? updatedAt,
  }) {
    return CompanyProfileModel(
      name: name ?? this.name,
      address: address ?? this.address,
      city: city ?? this.city,
      state: state ?? this.state,
      country: country ?? this.country,
      postalCode: postalCode ?? this.postalCode,
      taxIdentificationNumber:
          taxIdentificationNumber ?? this.taxIdentificationNumber,
      logoUrl: logoUrl ?? this.logoUrl,
      logoPath: logoPath ?? this.logoPath,
      currency: currency ?? this.currency,
      scheduleTimeZone: scheduleTimeZone ?? this.scheduleTimeZone,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'address': address,
    'city': city,
    'state': state,
    'country': country,
    'postalCode': postalCode,
    'taxIdentificationNumber': taxIdentificationNumber,
    'logoUrl': logoUrl,
    'logoPath': logoPath,
    'currency': currency,
    'scheduleTimeZone': scheduleTimeZone,
    'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
  };

  factory CompanyProfileModel.fromMap(Map<String, dynamic> map) {
    String str(String key) => (map[key] as String?) ?? '';

    return CompanyProfileModel(
      name: str('name'),
      address: str('address'),
      city: str('city'),
      state: str('state'),
      country: str('country'),
      postalCode: str('postalCode'),
      taxIdentificationNumber: str('taxIdentificationNumber'),
      logoUrl: str('logoUrl'),
      logoPath: str('logoPath'),
      currency: (map['currency'] as String?)?.trim().isNotEmpty == true
          ? map['currency'] as String
          : 'NGN',
      scheduleTimeZone:
          (map['scheduleTimeZone'] as String?)?.trim().isNotEmpty == true
          ? map['scheduleTimeZone'] as String
          : 'Africa/Lagos',
      updatedAt: DateParser.parse(map['updatedAt']),
    );
  }
}
