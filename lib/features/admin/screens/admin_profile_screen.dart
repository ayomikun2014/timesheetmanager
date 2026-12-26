import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../models/company_profile_model.dart';

/// High-fidelity admin identity page — mirrors the worker's Profile screen:
/// a hero showcase up top, then the Company Profile that paystubs and
/// reports pull from. Editing stays in place here rather than behind a
/// dialog, since the company profile has too many fields.
class AdminProfileScreen extends StatefulWidget {
  const AdminProfileScreen({super.key});

  @override
  State<AdminProfileScreen> createState() => _AdminProfileScreenState();
}

class _AdminProfileScreenState extends State<AdminProfileScreen> {
  final AbstractDatabaseService _db = FirestoreService();

  bool _isLoading = true;
  bool _isSavingCompany = false;
  bool _isUploadingLogo = false;

  /// Edited as a whole and saved explicitly, so the working copy lives here
  /// rather than being written on every keystroke.
  CompanyProfileModel _company = const CompanyProfileModel();
  final Map<String, TextEditingController> _companyFields = {};

  /// Field key -> label, in the order they appear in the form.
  ///
  /// Every one of these is printed on a payslip. Nothing is collected here
  /// "for the record" — a field the paystub doesn't use is a field the admin
  /// shouldn't be asked to fill in.
  static const Map<String, String> _companyFieldLabels = {
    'name': 'Company Name',
    'address': 'Address',
    'city': 'City',
    'state': 'State',
    'country': 'Country',
    'postalCode': 'Postal Code',
    'taxIdentificationNumber': 'Tax Identification Number (TIN)',
    'currency': 'Currency',
  };

  /// A practical spread rather than the full IANA list — Nigeria plus the
  /// major US zones covers the admin-in-the-US / workforce-in-Nigeria case
  /// this exists for, with enough others to not paint the picker into a
  /// corner.
  static const List<(String, String)> _commonTimeZones = [
    ('Africa/Lagos', 'Lagos, Nigeria (WAT, UTC+1)'),
    ('Africa/Accra', 'Accra, Ghana (GMT, UTC+0)'),
    ('Africa/Nairobi', 'Nairobi, Kenya (EAT, UTC+3)'),
    ('Africa/Johannesburg', 'Johannesburg, South Africa (SAST, UTC+2)'),
    ('America/New_York', 'New York, USA (Eastern)'),
    ('America/Chicago', 'Chicago, USA (Central)'),
    ('America/Denver', 'Denver, USA (Mountain)'),
    ('America/Los_Angeles', 'Los Angeles, USA (Pacific)'),
    ('Europe/London', 'London, UK'),
    ('Europe/Paris', 'Paris, France (CET)'),
    ('Asia/Dubai', 'Dubai, UAE'),
    ('Asia/Kolkata', 'India (IST)'),
    ('UTC', 'UTC'),
  ];

  /// The dropdown's items, guaranteed to include [currentZone] even if it
  /// isn't one of [_commonTimeZones] — a saved value that's since fallen off
  /// the curated list must not crash the dropdown for not matching any item.
  static List<DropdownMenuItem<String>> _timeZoneDropdownItems(
    String currentZone,
  ) {
    final known = _commonTimeZones.map((z) => z.$1).toSet();
    return [
      for (final zone in _commonTimeZones)
        DropdownMenuItem(value: zone.$1, child: Text(zone.$2)),
      if (!known.contains(currentZone))
        DropdownMenuItem(value: currentZone, child: Text(currentZone)),
    ];
  }

  String _companyValue(String key) => switch (key) {
    'name' => _company.name,
    'address' => _company.address,
    'city' => _company.city,
    'state' => _company.state,
    'country' => _company.country,
    'postalCode' => _company.postalCode,
    'taxIdentificationNumber' => _company.taxIdentificationNumber,
    'currency' => _company.currency,
    _ => '',
  };

  CompanyProfileModel _companyWith(String key, String value) => switch (key) {
    'name' => _company.copyWith(name: value),
    'address' => _company.copyWith(address: value),
    'city' => _company.copyWith(city: value),
    'state' => _company.copyWith(state: value),
    'country' => _company.copyWith(country: value),
    'postalCode' => _company.copyWith(postalCode: value),
    'taxIdentificationNumber' => _company.copyWith(
      taxIdentificationNumber: value,
    ),
    'currency' => _company.copyWith(currency: value),
    _ => _company,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _companyFields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final company = await _db.getCompanyProfile();
    if (!mounted) return;
    setState(() {
      _company = company;
      for (final key in _companyFieldLabels.keys) {
        _companyFields[key] = TextEditingController(text: _companyValue(key));
      }
      _isLoading = false;
    });
  }

  Future<void> _pickAndUploadLogo() async {
    setState(() => _isUploadingLogo = true);
    try {
      final storage = StorageService();
      final file = await storage.pickImage();
      if (file == null) {
        if (mounted) setState(() => _isUploadingLogo = false);
        return;
      }

      final uploaded = await storage.uploadImage(file: file, folder: 'logo');

      final previous = _company.logoPath;
      if (previous.isNotEmpty && previous != uploaded.path) {
        await storage.deleteImage(previous);
      }

      final updated = _company.copyWith(
        logoUrl: uploaded.url,
        logoPath: uploaded.path,
      );

      setState(() => _company = updated);
      await _db.saveCompanyProfile(updated);

      if (!mounted) return;
      await showWebAlert(
        context,
        title: 'Company Logo Updated',
        message: 'Your profile image and company logo have been updated.',
        type: AlertType.success,
      );
    } catch (e) {
      if (!mounted) return;
      await showWebAlert(
        context,
        title: 'Upload Failed',
        message: '$e',
        type: AlertType.error,
      );
    } finally {
      if (mounted) setState(() => _isUploadingLogo = false);
    }
  }

  Future<void> _saveCompanyProfile() async {
    setState(() => _isSavingCompany = true);
    try {
      await _db.saveCompanyProfile(_company);
      if (!mounted) return;
      await showWebAlert(
        context,
        title: 'Company Profile Saved',
        message: _company.isComplete
            ? 'Your company details will now appear on paystubs and reports.'
            : 'Saved. Still missing: ${_company.missingFields.join(', ')}.',
        type: _company.isComplete ? AlertType.success : AlertType.warning,
      );
    } catch (e) {
      if (!mounted) return;
      await showWebAlert(
        context,
        title: 'Could Not Save',
        message: '$e',
        type: AlertType.error,
      );
    } finally {
      if (mounted) setState(() => _isSavingCompany = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AppPageSkeleton(hero: false, statTiles: 0, tableRows: 4);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hero: admin identity.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(28, 36, 28, 30),
                decoration: BoxDecoration(
                  gradient: AppTheme.primaryGradient,
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  boxShadow: AppTheme.softGlow(AppTheme.primary),
                ),
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        UserAvatar(
                          name: 'Administrator',
                          imageUrl: _company.logoUrl,
                          size: 104,
                          fontSize: 40,
                          showRing: true,
                          ringColor: Colors.white70,
                        ),
                        if (_isUploadingLogo)
                          Positioned.fill(
                            child: Container(
                              decoration: const BoxDecoration(
                                color: Colors.black45,
                                shape: BoxShape.circle,
                              ),
                              child: const Center(
                                child: SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          bottom: -2,
                          right: -2,
                          child: Material(
                            color: AppTheme.accent,
                            shape: const CircleBorder(),
                            elevation: 4,
                            child: InkWell(
                              onTap: _isUploadingLogo
                                  ? null
                                  : _pickAndUploadLogo,
                              customBorder: const CircleBorder(),
                              child: const Padding(
                                padding: EdgeInsets.all(8.0),
                                child: Icon(
                                  Icons.camera_alt_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: _isUploadingLogo ? null : _pickAndUploadLogo,
                      icon: const Icon(
                        Icons.upload_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                      label: Text(
                        _company.hasLogo
                            ? 'Change Profile Image / Company Logo'
                            : 'Upload Profile Image (Company Logo)',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Administrator',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _company.displayName,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: Colors.white.withValues(alpha: 0.85),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _HeroPill(
                          icon: Icons.shield_rounded,
                          label: 'System Admin',
                        ),
                        _HeroPill(
                          icon: Icons.check_circle_rounded,
                          label: 'Active Session',
                          tint: AppTheme.success,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Company Profile — the employer identity every paystub and
              // report carries.
              _ExpandableProfileCard(
                icon: Icons.apartment_rounded,
                title: 'Company Profile',
                subtitle: _company.isComplete
                    ? 'Appears on paystubs, reports and app branding'
                    : 'Incomplete, ${_company.missingFields.length} required field(s) missing',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_company.isComplete) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.warning.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.warning.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: AppTheme.warning,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Paystubs and reports will show incomplete company information. Missing: ${_company.missingFields.join(', ')}.',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  height: 1.35,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    LayoutBuilder(
                      builder: (context, c) {
                        final columns = c.maxWidth > 720 ? 2 : 1;
                        const gap = 12.0;
                        final width = columns == 1
                            ? c.maxWidth
                            : (c.maxWidth - gap) / 2;

                        return Wrap(
                          spacing: gap,
                          runSpacing: 12,
                          children: [
                            for (final entry in _companyFieldLabels.entries)
                              SizedBox(
                                width: width,
                                child: CustomTextField(
                                  label: entry.value,
                                  controller: _companyFields[entry.key],
                                  onChanged: (v) => setState(
                                    () => _company = _companyWith(entry.key, v),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),

                    const Text(
                      'Working Schedule Time Zone',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'The zone shift times on the Schedule tab are entered '
                      'in, usually where your workforce actually is, not '
                      'where you are.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textMuted,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _company.scheduleTimeZone,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      items: _timeZoneDropdownItems(_company.scheduleTimeZone),
                      onChanged: (z) {
                        if (z != null) {
                          setState(
                            () => _company = _company.copyWith(
                              scheduleTimeZone: z,
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 20),

                    CustomButton(
                      label: 'Save Company Profile',
                      icon: Icons.save_rounded,
                      isLoading: _isSavingCompany,
                      onPressed: _saveCompanyProfile,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? tint;

  const _HeroPill({required this.icon, required this.label, this.tint});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: tint ?? Colors.white),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tint ?? Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandableProfileCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  const _ExpandableProfileCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: true,
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppTheme.primary, size: 20),
            ),
            title: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppTheme.textPrimary,
              ),
            ),
            subtitle: Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary,
              ),
            ),
            children: [child],
          ),
        ),
      ),
    );
  }
}
