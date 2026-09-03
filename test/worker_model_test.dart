import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/auth/models/worker_model.dart';

WorkerModel _bareWorker() => WorkerModel(
  workerId: 'w1',
  workerCode: 'w-code-1',
  username: 'jane',
  createdAt: DateTime(2024, 1, 1),
);

WorkerModel _completeWorker() => _bareWorker().copyWith(
  fullLegalName: 'Jane Doe',
  phone: '08000000000',
  email: 'jane@example.com',
  address: '1 Main Street',
  city: 'Lagos',
  state: 'Lagos',
  country: 'Nigeria',
);

void main() {
  group('WorkerModel.hasEmploymentProfile', () {
    test('is false for a brand-new account (matches pre-feature accounts)', () {
      expect(_bareWorker().hasEmploymentProfile, isFalse);
    });

    test('is true once every required field is filled in', () {
      expect(_completeWorker().hasEmploymentProfile, isTrue);
    });

    test('is false if any single required field is missing', () {
      final complete = _completeWorker();
      expect(
        complete.copyWith(fullLegalName: '').hasEmploymentProfile,
        isFalse,
      );
      expect(complete.copyWith(phone: '').hasEmploymentProfile, isFalse);
      expect(complete.copyWith(email: '').hasEmploymentProfile, isFalse);
      expect(complete.copyWith(address: '').hasEmploymentProfile, isFalse);
      expect(complete.copyWith(city: '').hasEmploymentProfile, isFalse);
      expect(complete.copyWith(state: '').hasEmploymentProfile, isFalse);
      expect(complete.copyWith(country: '').hasEmploymentProfile, isFalse);
    });
  });

  group('WorkerModel round-trip', () {
    test('toMap/fromMap preserves every personal-details field', () {
      final worker = _completeWorker().copyWith(postalCode: '100001');

      final restored = WorkerModel.fromMap(worker.toMap(), worker.workerId);

      expect(restored.fullLegalName, worker.fullLegalName);
      expect(restored.phone, worker.phone);
      expect(restored.email, worker.email);
      expect(restored.address, worker.address);
      expect(restored.city, worker.city);
      expect(restored.state, worker.state);
      expect(restored.country, worker.country);
      expect(restored.postalCode, worker.postalCode);
      expect(restored.hasEmploymentProfile, isTrue);
    });

    test(
      'a document saved before these fields existed still parses safely',
      () {
        // Simulates a pre-feature Firestore doc: none of the new keys exist.
        final legacyMap = {
          'workerCode': 'legacy-1',
          'username': 'olduser',
          'active': true,
          'accountNumber': '0123456789',
        };

        final restored = WorkerModel.fromMap(legacyMap, 'legacy-doc-id');

        expect(restored.fullLegalName, isEmpty);
        expect(restored.hasEmploymentProfile, isFalse);
        // Unrelated existing behaviour must still hold too.
        expect(restored.hasBankDetails, isTrue);
      },
    );

    test(
      'a document carrying now-removed legacy fields still parses safely',
      () {
        // Simulates a doc written before employee ID / job title / government
        // fields were dropped — the extra keys must simply be ignored.
        final legacyMap = {
          'workerCode': 'legacy-2',
          'username': 'olduser2',
          'active': true,
          'fullLegalName': 'Old User',
          'employeeId': 'EMP-1',
          'jobTitle': 'Field Agent',
          'department': 'Operations',
          'employmentType': 'contract',
          'nationalId': 'NIN-1',
          'taxId': 'TIN-1',
          'pensionNumber': 'PEN-1',
        };

        final restored = WorkerModel.fromMap(legacyMap, 'legacy-doc-id-2');

        expect(restored.fullLegalName, 'Old User');
        expect(restored.workerCode, 'legacy-2');
      },
    );
  });
}
