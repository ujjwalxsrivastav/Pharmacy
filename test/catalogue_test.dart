import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacist_dashboard/models/catalogue_medicine.dart';
import 'package:pharmacist_dashboard/models/medicine_request.dart';
import 'package:pharmacist_dashboard/services/catalogue_service.dart';

void main() {
  group('Root Pharmacy catalogue medicine', () {
    test('fromMap reads the catalogue fields and treats approved as listable', () {
      final med = CatalogueMedicine.fromMap(const {
        'id': 'med-paracetamol-500',
        'name': 'Paracetamol 500mg',
        'genericName': 'Paracetamol',
        'manufacturer': 'Cipla',
        'category': 'pain-relief',
        'categoryName': 'Pain Relief',
        'unit': 'Strip of 10',
        'mrp': 32,
        'hsn': '3004',
        'gstSlab': 12,
        'rxRequired': true,
        'approvalStatus': 'approved',
      }, 'med-paracetamol-500');

      expect(med.id, 'med-paracetamol-500');
      expect(med.name, 'Paracetamol 500mg');
      expect(med.genericName, 'Paracetamol');
      expect(med.manufacturer, 'Cipla');
      expect(med.categoryName, 'Pain Relief');
      expect(med.mrp, 32);
      expect(med.rxRequired, isTrue);
      expect(med.isApproved, isTrue);
    });

    test('a rejected or pending catalogue doc is not listable', () {
      final pending = CatalogueMedicine.fromMap(
        const {'name': 'X', 'approvalStatus': 'pending'},
        'x',
      );
      final rejected = CatalogueMedicine.fromMap(
        const {'name': 'Y', 'approvalStatus': 'rejected'},
        'y',
      );
      expect(pending.isApproved, isFalse);
      expect(rejected.isApproved, isFalse);
    });

    test('fromMap falls back to the document id and a title-cased category', () {
      final med =
          CatalogueMedicine.fromMap(const {'name': 'Crocin'}, 'doc-1');
      expect(med.id, 'doc-1');
      expect(med.categoryName, 'Medicines');
      expect(med.unit, 'Strip');
      expect(med.gstSlab, 12);
    });

    test('searchKeys cover name, salt and brand without one-letter noise', () {
      final keys = CatalogueMedicine.buildSearchKeys(
        name: 'Paracetamol 500 mg',
        genericName: 'Acetaminophen',
        manufacturer: 'Cipla Ltd',
      );

      expect(keys, contains('paracetamol'));
      expect(keys, contains('acetaminophen'));
      expect(keys, contains('cipla'));
      expect(keys, isNot(contains('a')));
      expect(keys.toSet().length, keys.length);
    });

    test('toCatalogueMap always writes an approved status and search keys', () {
      final map = const CatalogueMedicine(
        id: 'm1',
        name: 'Azithromycin 500',
        genericName: 'Azithromycin',
        manufacturer: 'Alkem',
        source: 'request',
        requestId: 'req-9',
      ).toCatalogueMap();

      expect(map['approvalStatus'], 'approved');
      expect(map['source'], 'request');
      expect(map['requestId'], 'req-9');
      expect(map['medicineName'], 'Azithromycin 500');
      expect(
        map[CatalogueMedicine.searchKeysField],
        containsAll(['azithromycin', 'alkem']),
      );
    });
  });

  group('Medicine request workflow', () {
    test('fromMap parses status, review fields and timestamps', () {
      final reviewedAt = DateTime(2026, 1, 2, 10, 30);
      final req = MedicineRequest.fromMap({
        'requestedByUid': 'uid-1',
        'pharmacyName': 'Apollo Selaqui',
        'name': 'Montek LC',
        'genericName': 'Montelukast + Levocetirizine',
        'mrp': 210,
        'status': 'approved',
        'medicineId': 'med-77',
        'adminNote': 'Added',
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'reviewedAt': Timestamp.fromDate(reviewedAt),
      }, 'req-77');

      expect(req.id, 'req-77');
      expect(req.status, MedicineRequestStatus.approved);
      expect(req.isApproved, isTrue);
      expect(req.medicineId, 'med-77');
      expect(req.mrp, 210);
      expect(req.reviewedAt, reviewedAt);
    });

    test('unknown status falls back to pending', () {
      final req = MedicineRequest.fromMap(
        const {'name': 'A', 'status': 'weird'},
        'r1',
      );
      expect(req.status, MedicineRequestStatus.pending);
      expect(req.statusLabel, 'Pending review');
    });

    test('a client can only submit a pending request', () {
      final map = const MedicineRequest(
        id: '',
        requestedByUid: 'uid-9',
        name: 'Insulin Glargine',
        status: MedicineRequestStatus.approved,
      ).toCreateMap();

      expect(map['status'], 'pending');
      expect(map['requestedByUid'], 'uid-9');
      expect(map['medicineId'], '');
    });
  });

  group('Catalogue service helpers', () {
    test('missing index errors are recognised', () {
      expect(
        CatalogueService.isMissingIndex(Exception(
            'cloud_firestore/failed-precondition: The query requires an index')),
        isTrue,
      );
      expect(
        CatalogueService.isMissingIndex(Exception('permission-denied')),
        isFalse,
      );
    });
  });
}
