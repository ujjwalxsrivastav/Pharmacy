import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacist_dashboard/services/database_service.dart';

void main() {
  group('Customer product snapshot id', () {
    DatabaseService serviceFor(String pharmacyId) => DatabaseService(
          location: PharmacyLocation(
            docId: pharmacyId,
            path: 'pharmacies/$pharmacyId',
            city: 'Dehradun',
            area: 'Selaqui',
          ),
        );

    test('prefixes the medicine id with the pharmacy id', () {
      expect(
        serviceFor('garhwal-medical-store').productSnapshotId('med123'),
        'garhwal-medical-store_med123',
      );
    });

    test('two pharmacies get different documents for one medicine', () {
      expect(
        serviceFor('alpha-pharmacy').productSnapshotId('med123'),
        isNot(serviceFor('beta-pharmacy').productSnapshotId('med123')),
      );
    });

    test('the same pharmacy and medicine always maps to one document', () {
      expect(
        serviceFor('alpha-pharmacy').productSnapshotId('med123'),
        serviceFor('alpha-pharmacy').productSnapshotId('med123'),
      );
    });
  });
}
