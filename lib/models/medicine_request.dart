import 'package:cloud_firestore/cloud_firestore.dart';

/// A pharmacy owner's ask to add a medicine that is not in the Root Pharmacy
/// catalogue yet: `medicine_requests/{requestId}`.
///
/// Workflow:
///   pending  → the owner submitted it, an admin has not looked yet
///   approved → an admin created `medicines/{medicineId}`; every pharmacy can
///              now list it. `medicineId` on the request points at that doc.
///   rejected → an admin declined it; `adminNote` says why.
enum MedicineRequestStatus { pending, approved, rejected }

MedicineRequestStatus _statusFrom(String raw) {
  switch (raw.toLowerCase()) {
    case 'approved':
      return MedicineRequestStatus.approved;
    case 'rejected':
      return MedicineRequestStatus.rejected;
    default:
      return MedicineRequestStatus.pending;
  }
}

class MedicineRequest {
  final String id;
  final String requestedByUid;
  final String requestedByEmail;
  final String pharmacyId;
  final String pharmacyName;

  final String name;
  final String genericName;
  final String manufacturer;
  final String category;
  final String unit;
  final double mrp;
  final String notes;

  final MedicineRequestStatus status;
  final String adminUid;
  final String adminNote;
  final String medicineId; // catalogue doc created on approval

  final DateTime? createdAt;
  final DateTime? reviewedAt;

  const MedicineRequest({
    required this.id,
    required this.requestedByUid,
    this.requestedByEmail = '',
    this.pharmacyId = '',
    this.pharmacyName = '',
    required this.name,
    this.genericName = '',
    this.manufacturer = '',
    this.category = 'medicines',
    this.unit = 'Strip',
    this.mrp = 0,
    this.notes = '',
    this.status = MedicineRequestStatus.pending,
    this.adminUid = '',
    this.adminNote = '',
    this.medicineId = '',
    this.createdAt,
    this.reviewedAt,
  });

  bool get isPending => status == MedicineRequestStatus.pending;
  bool get isApproved => status == MedicineRequestStatus.approved;

  String get statusLabel {
    switch (status) {
      case MedicineRequestStatus.approved:
        return 'Approved';
      case MedicineRequestStatus.rejected:
        return 'Rejected';
      case MedicineRequestStatus.pending:
        return 'Pending review';
    }
  }

  factory MedicineRequest.fromMap(
      Map<String, dynamic> data, String documentId) {
    double numOf(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

    DateTime? dateOf(dynamic v) => v is Timestamp ? v.toDate() : null;

    return MedicineRequest(
      id: (data['id'] ?? documentId).toString(),
      requestedByUid: (data['requestedByUid'] ?? '').toString(),
      requestedByEmail: (data['requestedByEmail'] ?? '').toString(),
      pharmacyId: (data['pharmacyId'] ?? '').toString(),
      pharmacyName: (data['pharmacyName'] ?? '').toString(),
      name: (data['name'] ?? '').toString(),
      genericName: (data['genericName'] ?? data['composition'] ?? '').toString(),
      manufacturer: (data['manufacturer'] ?? '').toString(),
      category: (data['category'] ?? 'medicines').toString(),
      unit: (data['unit'] ?? 'Strip').toString(),
      mrp: numOf(data['mrp']),
      notes: (data['notes'] ?? '').toString(),
      status: _statusFrom((data['status'] ?? 'pending').toString()),
      adminUid: (data['adminUid'] ?? '').toString(),
      adminNote: (data['adminNote'] ?? '').toString(),
      medicineId: (data['medicineId'] ?? '').toString(),
      createdAt: dateOf(data['createdAt']),
      reviewedAt: dateOf(data['reviewedAt']),
    );
  }

  /// Create payload. `status` is always `pending` from a client; the Firestore
  /// rule refuses any other starting status.
  Map<String, dynamic> toCreateMap() {
    return {
      'requestedByUid': requestedByUid,
      'requestedByEmail': requestedByEmail,
      'pharmacyId': pharmacyId,
      'pharmacyName': pharmacyName,
      'name': name,
      'medicineName': name,
      'genericName': genericName,
      'composition': genericName,
      'manufacturer': manufacturer,
      'category': category,
      'unit': unit,
      'mrp': mrp,
      'notes': notes,
      'status': 'pending',
      'adminUid': '',
      'adminNote': '',
      'medicineId': '',
      'createdAt': FieldValue.serverTimestamp(),
      'reviewedAt': null,
    };
  }
}
