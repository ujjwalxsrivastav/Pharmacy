import 'package:cloud_firestore/cloud_firestore.dart';

/// A medicine in the **Root Pharmacy catalogue** (`medicines/{medicineId}`).
///
/// The Root Pharmacy catalogue is the single, admin-approved master list of
/// every medicine Klinixy sells. A pharmacy never adds a new medicine here.
/// It picks an approved entry and creates its own inventory row
/// (`pharmacies/{pharmacyId}/stock/{medicineId}`) that points back to this doc,
/// so the same medicine is never duplicated per pharmacy.
class CatalogueMedicine {
  final String id;
  final String name;
  final String genericName;
  final String manufacturer;
  final String category;
  final String categoryName;
  final String unit;
  final double mrp;
  final String hsn;
  final int gstSlab;
  final bool rxRequired;
  final String description;
  final String imageUrl;

  /// 'approved' for everything a pharmacy may list. Docs written before the
  /// catalogue flow existed carry no status and are treated as approved.
  final String approvalStatus;

  final String source; // 'admin', 'request' or 'migration'
  final String requestId; // request that created this entry, if any
  final DateTime? createdAt;

  const CatalogueMedicine({
    required this.id,
    required this.name,
    this.genericName = '',
    this.manufacturer = '',
    this.category = 'medicines',
    this.categoryName = 'Medicines',
    this.unit = 'Strip',
    this.mrp = 0,
    this.hsn = '3004',
    this.gstSlab = 12,
    this.rxRequired = false,
    this.description = '',
    this.imageUrl = '',
    this.approvalStatus = 'approved',
    this.source = 'admin',
    this.requestId = '',
    this.createdAt,
  });

  bool get isApproved => approvalStatus.isEmpty || approvalStatus == 'approved';

  /// Field name used by the catalogue search index.
  static const String searchKeysField = 'searchKeys';

  /// Lower-case tokens an owner can search by: name words, generic name and
  /// manufacturer. Stored as an array on the doc so Firestore `arrayContains`
  /// finds a medicine by any word of its name without composite indexes.
  static List<String> buildSearchKeys({
    required String name,
    String genericName = '',
    String manufacturer = '',
    int maxKeys = 24,
  }) {
    final raw = '$name $genericName $manufacturer'.toLowerCase();
    final keys = <String>{};
    for (final part in raw.split(RegExp(r'[^a-z0-9]+'))) {
      if (part.isEmpty) continue;
      if (part.length == 1) continue;
      keys.add(part);
      if (keys.length >= maxKeys) break;
    }
    return keys.toList();
  }

  factory CatalogueMedicine.fromMap(Map<String, dynamic> data, String documentId) {
    double numOf(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? 0;
    }

    DateTime? dateOf(dynamic v) {
      if (v is Timestamp) return v.toDate();
      return null;
    }

    final rawCategory = (data['category'] ?? 'medicines').toString();
    final catName = (data['categoryName'] ?? '').toString();

    return CatalogueMedicine(
      id: (data['id'] ?? documentId).toString(),
      name: (data['name'] ?? data['medicineName'] ?? '').toString(),
      genericName:
          (data['genericName'] ?? data['composition'] ?? data['salt'] ?? '')
              .toString(),
      manufacturer:
          (data['manufacturer'] ?? data['brand'] ?? data['company'] ?? '')
              .toString(),
      category: rawCategory,
      categoryName: catName.isNotEmpty
          ? catName
          : (rawCategory.isNotEmpty
              ? '${rawCategory[0].toUpperCase()}${rawCategory.substring(1)}'
              : 'Medicines'),
      unit: (data['unit'] ?? data['packing'] ?? 'Strip').toString(),
      mrp: numOf(data['mrp'] ?? data['marketPrice'] ?? data['price']),
      hsn: (data['hsn'] ?? '3004').toString(),
      gstSlab: (data['gstSlab'] is num)
          ? (data['gstSlab'] as num).toInt()
          : int.tryParse('${data['gstSlab'] ?? 12}') ?? 12,
      rxRequired: data['rxRequired'] == true ||
          data['requiresPrescription'] == true ||
          data['prescriptionRequired'] == true,
      description: (data['description'] ?? data['about'] ?? '').toString(),
      imageUrl: (data['imageUrl'] ?? '').toString(),
      approvalStatus: (data['approvalStatus'] ?? 'approved').toString(),
      source: (data['source'] ?? 'admin').toString(),
      requestId: (data['requestId'] ?? '').toString(),
      createdAt: dateOf(data['createdAt']),
    );
  }

  /// Payload for a NEW central catalogue entry (written only on admin
  /// approval, or by the one-off migration from the existing product master).
  Map<String, dynamic> toCatalogueMap() {
    return {
      'id': id,
      'name': name,
      'medicineName': name,
      'genericName': genericName,
      'composition': genericName,
      'manufacturer': manufacturer,
      'brand': manufacturer.isNotEmpty ? manufacturer : 'Klinixy Verified',
      'category': category,
      'categoryId': category,
      'categoryName': categoryName,
      'unit': unit,
      'mrp': mrp,
      'hsn': hsn,
      'gstSlab': gstSlab,
      'rxRequired': rxRequired,
      'requiresPrescription': rxRequired,
      'description': description,
      'imageUrl': imageUrl,
      'approvalStatus': 'approved',
      'source': source,
      'requestId': requestId,
      searchKeysField: buildSearchKeys(
        name: name,
        genericName: genericName,
        manufacturer: manufacturer,
      ),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }
}
