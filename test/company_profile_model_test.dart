import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/models/company_profile_model.dart';

void main() {
  group('CompanyProfileModel.scheduleTimeZone', () {
    test('defaults to Africa/Lagos for a brand-new profile', () {
      expect(const CompanyProfileModel().scheduleTimeZone, 'Africa/Lagos');
    });

    test('round-trips through toMap/fromMap', () {
      const original = CompanyProfileModel(
        name: 'Acme Logistics',
        scheduleTimeZone: 'America/New_York',
      );

      final restored = CompanyProfileModel.fromMap(original.toMap());

      expect(restored.scheduleTimeZone, 'America/New_York');
    });

    test(
      'a document saved before this field existed still defaults safely',
      () {
        final restored = CompanyProfileModel.fromMap(const {'name': 'Acme'});

        expect(restored.scheduleTimeZone, 'Africa/Lagos');
      },
    );

    test('copyWith changes only the zone when asked', () {
      const original = CompanyProfileModel(scheduleTimeZone: 'Africa/Lagos');
      final updated = original.copyWith(scheduleTimeZone: 'Europe/London');

      expect(updated.scheduleTimeZone, 'Europe/London');
      expect(updated.name, original.name);
    });
  });
}
