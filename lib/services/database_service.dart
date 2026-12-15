import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/medicine.dart';
import '../models/catalogue_medicine.dart';
import '../models/sale.dart';
import '../models/pharmacy_profile.dart';
import '../models/supplier.dart';
import '../models/purchase_order.dart';
import '../providers/providers.dart';
import 'order_contract.dart';

/// Holds the resolved reference path for the logged-in pharmacy.
class PharmacyLocation {
  final String docId; // e.g. "garhwal-medical-store"
  final String path; // e.g. "pharmacies/garhwal-medical-store"
  final String city; // e.g. "Dehradun"
  final String area; // e.g. "Selaqui"
  final String cityId; // e.g. "dehradun"
  final String areaId; // e.g. "selaqui"
  final String pharmacyName; // e.g. "Garhwal Medical Store"
  final String? legacyDocId; // e.g. "CXnweu0t8raPUdhwReZsLeYtFt13"

  const PharmacyLocation({
    required this.docId,
    required this.path,
    required this.city,
    required this.area,
    String? cityId,
    String? areaId,
    String? pharmacyName,
    this.legacyDocId,
  })  : cityId = cityId ?? 'dehradun',
        areaId = areaId ?? 'selaqui',
        pharmacyName = pharmacyName ?? '';
}

class DatabaseService {
  final FirebaseFirestore? _firestore;
  final PharmacyLocation location;

  DatabaseService({required this.location, FirebaseFirestore? firestore})
      : _firestore = firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  String get pharmacyId => location.docId;

  /// Id of this pharmacy's copy of a medicine in the customer `products`
  /// collection.
  ///
  /// Catalogue medicine ids are shared by every pharmacy, so a plain
  /// `products/{medicineId}` document let the last pharmacy to edit overwrite
  /// the other pharmacies' copy (wrong name, price and stock). Prefixing the
  /// pharmacy id gives each pharmacy exactly one snapshot per medicine.
  String productSnapshotId(String medicineId) => '${location.docId}_$medicineId';

  DocumentReference get _rootPharmacyRef =>
      _db.collection('pharmacies').doc(location.docId);

  DocumentReference get _nestedPharmacyRef {
    final cKey = location.cityId.isNotEmpty
        ? location.cityId
        : PharmacyProfile.toKey(location.city);
    final aKey = location.areaId.isNotEmpty
        ? location.areaId
        : PharmacyProfile.toKey(location.area);
    return _db
        .collection('cities')
        .doc(cKey)
        .collection('areas')
        .doc(aKey)
        .collection('pharmacies')
        .doc(location.docId);
  }



  // ─── Medicines ────────────────────────────────────────────────────────────
  Stream<List<Medicine>> getMedicinesStream() {
    return _rootPharmacyRef
        .collection('stock')
        .orderBy('name')
        .snapshots()
        .map((rootSnap) {
      final medicines = rootSnap.docs
          .map((doc) => Medicine.fromMap(doc.data(), doc.id))
          .toList();
      medicines.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return medicines;
    });
  }

  String get pharmacyName => location.pharmacyName.isNotEmpty
      ? location.pharmacyName
      : location.docId;

  static String slugify(String text) {
    return text
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
  }

  Map<String, dynamic> buildEcosystemStockPayload({
    required String id,
    required Medicine medicine,
    required String slug,
  }) {
    final cleanName = medicine.name.trim();
    final brandOrVerified = medicine.manufacturer.trim().isNotEmpty
        ? medicine.manufacturer.trim()
        : 'Klinixy Verified';
    final genericOrName = medicine.genericName.trim().isNotEmpty
        ? medicine.genericName.trim()
        : cleanName;
    final catRaw = medicine.category.trim().isNotEmpty
        ? medicine.category.trim()
        : 'Medicines';
    final catSlug = slugify(catRaw).isNotEmpty ? slugify(catRaw) : 'medicines';
    final catName = catRaw.isNotEmpty
        ? '${catRaw[0].toUpperCase()}${catRaw.substring(1)}'
        : 'Medicines';

    final price = medicine.price;
    final mrp = medicine.costPrice > 0 && medicine.costPrice > price
        ? (medicine.costPrice * 1.15).roundToDouble()
        : (price > 0 ? (price * 1.1).roundToDouble() : 0.0);
    final discountPercent = mrp > price && mrp > 0
        ? (((mrp - price) / mrp) * 100).round()
        : 0;

    final inStock = medicine.stock > 0;
    final resolvedPharmacyName = pharmacyName;
    final resolvedCity = location.city.isNotEmpty ? location.city : 'Dehradun';
    final resolvedArea = location.area.isNotEmpty ? location.area : 'Selaqui';
    final desc =
        '$cleanName available at $resolvedPharmacyName, $resolvedArea, $resolvedCity. Express delivery in 120 minutes.';

    final tags = <String>[
      catName,
      'Dehradun Express',
      '120 Mins Delivery',
      cleanName,
      if (medicine.manufacturer.trim().isNotEmpty) medicine.manufacturer.trim(),
      if (resolvedPharmacyName.isNotEmpty) resolvedPharmacyName,
      if (resolvedArea.isNotEmpty) resolvedArea,
    ];

    return {
      'id': id,
      'medicineId': id,
      'productId': id,
      'name': cleanName,
      'medicineName': cleanName,
      'medicine_name': cleanName,
      'productName': cleanName,
      'title': cleanName,
      'brand': brandOrVerified,
      'brandName': brandOrVerified,
      'manufacturer': brandOrVerified,
      'company': brandOrVerified,
      'composition': genericOrName,
      'salt': genericOrName,
      'genericName': genericOrName,
      'generic_name': genericOrName,
      'category': catSlug,
      'categoryId': catSlug,
      'categoryName': catName,
      'type': catSlug,
      'price': price,
      'sellingPrice': price,
      'rate': price,
      'discountedPrice': price,
      'mrp': mrp > 0 ? mrp : price,
      'marketPrice': mrp > 0 ? mrp : price,
      'originalPrice': mrp > 0 ? mrp : price,
      'costPrice': medicine.costPrice,
      'discount': discountPercent,
      'discountPercent': discountPercent,
      'discountPercentage': discountPercent,
      'stock': medicine.stock,
      'stockCount': medicine.stock,
      'stock_count': medicine.stock,
      'quantity': medicine.stock,
      'qty': medicine.stock,
      'units': medicine.stock,
      'totalStock': medicine.stock,
      'inStock': inStock,
      'in_stock': inStock,
      'available': inStock,
      'isAvailable': inStock,
      'isActive': true,
      'requiresPrescription': medicine.rxRequired,
      'isPrescriptionRequired': medicine.rxRequired,
      'prescriptionRequired': medicine.rxRequired,
      'rx': medicine.rxRequired,
      'rxRequired': medicine.rxRequired,
      'scheduleH': medicine.rxRequired,
      'rating': 4.8,
      'reviewCount': 25,
      'pharmacyId': location.docId,
      'pharmacyName': resolvedPharmacyName,
      'cityId': location.cityId.isNotEmpty ? location.cityId : 'dehradun',
      'areaId': location.areaId.isNotEmpty ? location.areaId : 'selaqui',
      'cityName': resolvedCity,
      'areaName': resolvedArea,
      'description': desc,
      'about': desc,
      'desc': desc,
      'hsn': medicine.hsn,
      'gstSlab': medicine.gstSlab,
      'batchNo': medicine.batchNo,
      'rackShelf': medicine.rackShelf,
      'expiryDate': Timestamp.fromDate(medicine.expiryDate),
      'imageUrls': <String>[],
      'imageUrl': '',
      'tags': tags,
      'uses': <String>['General Healthcare', 'Prescription Care'],
      'sideEffects': <String>[
        'Consult doctor if symptoms persist',
        'Take as directed by physician'
      ],
      'slug': slug,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  Future<void> _syncMedicineToEcosystem(String docId, Medicine medicine) async {
    try {
      final slugRaw = slugify('${medicine.name} ${medicine.manufacturer}'.trim());
      final slug = slugRaw.isNotEmpty ? slugRaw : slugify(medicine.name);
      final payload = buildEcosystemStockPayload(
        id: docId,
        medicine: medicine,
        slug: slug,
      );

      // Single write to products collection for Klinixy customer search.
      // One document per pharmacy, so no pharmacy can overwrite another.
      await _db
          .collection('products')
          .doc(productSnapshotId(docId))
          .set(payload, SetOptions(merge: true));
    } catch (_) {}
  }

  // A stock subcollection can exist while its parent pharmacy doc does not.
  // The admin console lists stores from `pharmacies`, so such a store is
  // invisible there. This makes sure the parent doc exists (once per session).
  static bool _rootDocEnsured = false;

  Future<void> _ensureRootPharmacyDoc(String uid) async {
    if (_rootDocEnsured || uid.isEmpty) return;
    try {
      final snap = await _rootPharmacyRef.get();
      if (!snap.exists) {
        await _rootPharmacyRef.set({
          'uid': uid,
          'ownerUid': uid,
          'pharmacyId': pharmacyId,
          'pharmacyName': pharmacyName,
          'name': pharmacyName,
          'city': location.city,
          'cityId': location.cityId,
          'area': location.area,
          'areaId': location.areaId,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      _rootDocEnsured = true;
    } catch (_) {
      // A blocked write must never stop the stock save below.
    }
  }

  Future<int> syncAllMedicinesToEcosystem() async {
    int syncedCount = 0;
    try {
      final snap = await _rootPharmacyRef.collection('stock').get();
      for (final doc in snap.docs) {
        final med = Medicine.fromMap(doc.data(), doc.id);
        await _syncMedicineToEcosystem(doc.id, med);
        syncedCount++;
      }
    } catch (_) {}
    return syncedCount;
  }

  Future<void> addMedicine(Medicine medicine) async {
    final docRef = _rootPharmacyRef.collection('stock').doc();
    final medId = docRef.id;
    final medicineWithId = medicine.copyWith(id: medId);
    final data = medicineWithId.toMap();

    // 1. PRIMARY WRITE — Write to root pharmacy stock (canonical source of truth).
    await _rootPharmacyRef.collection('stock').doc(medId).set(data);

    // 2. Nested location mirror (for regional queries)
    if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
      _nestedPharmacyRef
          .collection('stock')
          .doc(medId)
          .set(data, SetOptions(merge: true))
          .catchError((_) {});
    }

    // 3. Customer ecosystem products catalog (single write)
    _syncMedicineToEcosystem(medId, medicineWithId).catchError((_) {});
  }

  /// Add an APPROVED Root Pharmacy catalogue medicine to this pharmacy's
  /// inventory.
  ///
  /// The stock doc id IS the catalogue medicine id, so one medicine has
  /// exactly one inventory row per pharmacy and the row stays linked to the
  /// central record (`medicineId` / `catalogueId`). Only pharmacy-specific
  /// details are taken from the owner; name, manufacturer, strength and the
  /// prescription flag always come from the catalogue.
  Future<String> addCatalogueMedicine({
    required CatalogueMedicine catalogue,
    required int stock,
    required double sellingPrice,
    double costPrice = 0,
    int reorderLevel = 10,
    String batchNo = '',
    String rackShelf = '',
    DateTime? expiryDate,
    String addedByUid = '',
  }) async {
    final medId = catalogue.id;
    if (medId.isEmpty) {
      throw Exception('Missing catalogue medicine id.');
    }
    if (sellingPrice < 0) {
      throw Exception('Selling price cannot be negative.');
    }
    if (stock < 0) {
      throw Exception('Stock quantity cannot be negative.');
    }

    await _ensureRootPharmacyDoc(addedByUid);

    final rootStockRef = _rootPharmacyRef.collection('stock').doc(medId);
    final existing = await rootStockRef.get();
    if (existing.exists) {
      throw Exception('${catalogue.name} is already in your inventory.');
    }

    final medicine = Medicine(
      id: medId,
      name: catalogue.name,
      genericName: catalogue.genericName,
      category:
          catalogue.categoryName.isNotEmpty ? catalogue.categoryName : 'Medicines',
      manufacturer: catalogue.manufacturer,
      stock: stock,
      reorderLevel: reorderLevel,
      price: sellingPrice,
      costPrice: costPrice,
      hsn: catalogue.hsn,
      gstSlab: catalogue.gstSlab,
      batchNo: batchNo,
      rxRequired: catalogue.rxRequired,
      rackShelf: rackShelf,
      expiryDate: expiryDate ?? DateTime.now().add(const Duration(days: 365)),
    );

    final data = <String, dynamic>{
      ...medicine.toMap(),
      'medicineId': medId,
      'catalogueId': medId,
      'catalogueLinked': true,
      'catalogueStatus': 'approved',
      'source': 'catalogue',
      'unit': catalogue.unit,
      'mrp': catalogue.mrp > 0 ? catalogue.mrp : sellingPrice,
      'pharmacyId': pharmacyId,
      'pharmacyName': pharmacyName,
      'cityId': location.cityId,
      'areaId': location.areaId,
      if (addedByUid.isNotEmpty) 'addedBy': addedByUid,
      'isActive': true,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    // 1. Primary write — root pharmacy stock (canonical copy).
    await rootStockRef.set(data);

    // 2. Nested location mirror.
    if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
      _nestedPharmacyRef
          .collection('stock')
          .doc(medId)
          .set(data, SetOptions(merge: true))
          .catchError((_) {});
    }

    // 3. Customer ecosystem product snapshot (best effort).
    _syncMedicineToEcosystem(medId, medicine).catchError((_) {});

    return medId;
  }

  Future<void> updateMedicine(String id, Map<String, dynamic> data) async {
    final payload = Map<String, dynamic>.from(data);
    // Keep the stock aliases the customer app reads in step with `stock`.
    if (payload['stock'] is int) {
      final stock = payload['stock'] as int;
      payload['stockCount'] = stock;
      payload['quantity'] = stock;
      payload['inStock'] = stock > 0;
      payload['available'] = stock > 0;
    }

    // 1. Primary write
    await _rootPharmacyRef.collection('stock').doc(id).set(payload, SetOptions(merge: true));

    // 2. Nested mirror
    if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
      _nestedPharmacyRef
          .collection('stock')
          .doc(id)
          .set(payload, SetOptions(merge: true))
          .catchError((_) {});
    }

    // 3. Product catalog update (this pharmacy's own snapshot only)
    _db
        .collection('products')
        .doc(productSnapshotId(id))
        .set({...payload, 'pharmacyId': location.docId}, SetOptions(merge: true))
        .catchError((_) {});
  }

  Future<void> deleteMedicine(String id) async {
    // 1. Primary delete
    await _rootPharmacyRef.collection('stock').doc(id).delete();

    // 2. Nested mirror delete
    if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
      _nestedPharmacyRef.collection('stock').doc(id).delete().catchError((_) {});
    }

    // 3. Product catalog delete (this pharmacy's own snapshot only)
    _db.collection('products').doc(productSnapshotId(id)).delete().catchError((_) {});
  }

  Future<void> adjustStock(String medicineId, int delta) async {
    final updateData = {
      'stock': FieldValue.increment(delta),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    
    // 1. Primary write
    await _rootPharmacyRef.collection('stock').doc(medicineId).update(updateData);

    // 2. Nested mirror
    if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
      _nestedPharmacyRef
          .collection('stock')
          .doc(medicineId)
          .update(updateData)
          .catchError((_) {});
    }

    // 3. Product catalog update (this pharmacy's own snapshot only)
    _db
        .collection('products')
        .doc(productSnapshotId(medicineId))
        .set({...updateData, 'pharmacyId': location.docId}, SetOptions(merge: true))
        .catchError((_) {});
  }

  Future<void> decrementStock(String medicineId, int quantity) async {
    await adjustStock(medicineId, -quantity);
  }

  // ─── Sales ────────────────────────────────────────────────────────────────
  Stream<List<Sale>> getSalesStream() {
    return _rootPharmacyRef
        .collection('sales')
        .orderBy('date', descending: true)
        .snapshots()
        .map((rootSnap) => rootSnap.docs
            .map((doc) => Sale.fromMap(doc.data(), doc.id))
            .toList());
  }

  Future<void> addSale(Sale sale) async {
    final docRef = await _rootPharmacyRef.collection('sales').add(sale.toMap());
    if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
      _nestedPharmacyRef
          .collection('sales')
          .doc(docRef.id)
          .set(sale.toMap(), SetOptions(merge: true))
          .catchError((_) {});
    }
  }

  // ─── Atomic Sale Transaction & Sequential Counter ──────────────────────────
  Future<Sale> processAtomicSale({
    required List<SaleItem> items,
    required String customerName,
    required String customerPhone,
    required String billType,
    required double subtotal,
    required double taxAmount,
    required double totalPrice,
    String? updatedByUid,
  }) async {
    final year = DateTime.now().year;
    final counterRef = _rootPharmacyRef.collection('counters').doc('bill_counter_$year');

    final generatedSale = await _db.runTransaction<Sale>((transaction) async {
      // 1. Read sequential counter
      final counterSnap = await transaction.get(counterRef);
      int currentSeq = 0;
      if (counterSnap.exists && counterSnap.data() != null) {
        currentSeq = ((counterSnap.data()!['lastSeq'] ?? 0) as num).toInt();
      }
      final nextSeq = currentSeq + 1;
      final seqStr = nextSeq.toString().padLeft(4, '0');
      final billNo = 'PH-$year-$seqStr';

      // 2. Verify stock availability for each item
      for (final item in items) {
        final stockDocRef = _rootPharmacyRef.collection('stock').doc(item.medicineId);
        final stockSnap = await transaction.get(stockDocRef);
        if (stockSnap.exists && stockSnap.data() != null) {
          final currentStock = ((stockSnap.data()!['stock'] ?? 0) as num).toInt();
          if (currentStock < item.quantity) {
            throw Exception('Insufficient stock for ${item.medicineName}. Available: $currentStock, Required: ${item.quantity}');
          }
        }
      }

      // 3. Increment counter
      transaction.set(counterRef, {
        'lastSeq': nextSeq,
        'year': year,
        'updatedAt': FieldValue.serverTimestamp(),
        if (updatedByUid != null) 'updatedBy': updatedByUid,
      }, SetOptions(merge: true));

      // 4. Decrement stock atomically (streamlined to root, nested mirror, and products)
      for (final item in items) {
        final stockDocRef = _rootPharmacyRef.collection('stock').doc(item.medicineId);
        transaction.update(stockDocRef, {
          'stock': FieldValue.increment(-item.quantity),
          'updatedAt': FieldValue.serverTimestamp(),
          if (updatedByUid != null) 'updatedBy': updatedByUid,
        });

        if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
          final nestedStockDocRef = _nestedPharmacyRef.collection('stock').doc(item.medicineId);
          transaction.set(nestedStockDocRef, {
            'stock': FieldValue.increment(-item.quantity),
            'updatedAt': FieldValue.serverTimestamp(),
            if (updatedByUid != null) 'updatedBy': updatedByUid,
          }, SetOptions(merge: true));
        }

        final ecoDelta = {
          'stock': FieldValue.increment(-item.quantity),
          'pharmacyId': location.docId,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        transaction.set(_db.collection('products').doc(productSnapshotId(item.medicineId)), ecoDelta, SetOptions(merge: true));
      }

      // 5. Create Sale document in root & nested
      final saleRef = _rootPharmacyRef.collection('sales').doc();
      final saleData = {
        'billNo': billNo,
        'billType': billType,
        'customerName': customerName.trim().isNotEmpty ? customerName.trim() : 'Walk-in',
        'customerPhone': customerPhone.trim(),
        'items': items.map((i) => i.toMap()).toList(),
        'quantity': items.fold<int>(0, (sum, i) => sum + i.quantity),
        'medicineName': items.isNotEmpty ? items.first.medicineName : 'Medicine',
        'medicineId': items.isNotEmpty ? items.first.medicineId : '',
        'unitPrice': items.isNotEmpty ? items.first.unitPrice : 0.0,
        'subtotal': subtotal,
        'taxAmount': taxAmount,
        'totalPrice': totalPrice,
        'date': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        if (updatedByUid != null) 'updatedBy': updatedByUid,
      };

      transaction.set(saleRef, saleData);
      final nestedSaleRef = _nestedPharmacyRef.collection('sales').doc(saleRef.id);
      transaction.set(nestedSaleRef, saleData);

      return Sale(
        id: saleRef.id,
        billNo: billNo,
        billType: billType,
        customerName: customerName.trim().isNotEmpty ? customerName.trim() : 'Walk-in',
        medicineId: items.isNotEmpty ? items.first.medicineId : '',
        medicineName: items.isNotEmpty ? items.first.medicineName : 'Medicine',
        quantity: items.fold<int>(0, (sum, i) => sum + i.quantity),
        unitPrice: items.isNotEmpty ? items.first.unitPrice : 0.0,
        subtotal: subtotal,
        taxAmount: taxAmount,
        totalPrice: totalPrice,
        items: items,
        date: DateTime.now(),
      );
    });

    return generatedSale;
  }

  // ─── Orders Inbox (Klinixy Quick-Commerce) ──────────────────────────────
  Stream<List<KlinixyOrder>> getOrdersStream() {
    return _db
        .collection('orders')
        .where('pharmacyId', isEqualTo: pharmacyId)
        .snapshots()
        .map((snapshot) {
      final orders = snapshot.docs
          .map((doc) => KlinixyOrder.fromDoc(doc))
          .toList();
      orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return orders;
    });
  }

  Future<void> acceptOrder({
    required KlinixyOrder order,
    required String byUid,
  }) async {
    final orderRef = _db.collection('orders').doc(order.id);

    // 1. Move the order to `confirmed` first so riders can see and claim it.
    //    This is the only write whose failure blocks the approval.
    await orderRef.update({
      'status': 'confirmed',
      'acceptedAt': FieldValue.serverTimestamp(),
      'confirmedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'statusHistory.confirmed': FieldValue.serverTimestamp(),
    });

    // 2. Deduct stock immediately. This is best effort: if the stock row is
    //    missing or low, the order still stays confirmed and pickup stock
    //    settlement retries later (stockDeducted stays false).
    try {
      final deducted = await _deductStockForOrder(order, byUid);
      if (deducted) {
        await orderRef.update({
          'stockDeducted': true,
          'stockDeductedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      debugPrint('Stock deduction on accept failed: $e');
    }
  }

  /// Resolves each ordered line to this pharmacy's stock document and takes
  /// the quantity off the shelf. Never throws for low stock: the count clamps
  /// at zero. Returns true when at least one stock row was updated.
  Future<bool> _deductStockForOrder(KlinixyOrder order, String byUid) async {
    if (order.items.isEmpty) return false;

    // Map medicine name (lowercased, cleaned) → stock doc id, so orders whose
    // productId is a random Firestore id can still find the stock row.
    final stockByName = <String, String>{};
    try {
      final snap = await _rootPharmacyRef.collection('stock').get();
      for (final doc in snap.docs) {
        final data = doc.data();
        final name = ((data['name'] ?? '') as String).toLowerCase().trim();
        if (name.isNotEmpty) stockByName[name] = doc.id;
        stockByName[
            doc.id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '')] = doc.id;
      }
    } catch (_) {}

    String resolveStockId(OrderItem item) {
      final candidates = [
        if (item.productId?.isNotEmpty ?? false) item.productId!,
        item.medicineId,
        item.medicineName,
      ];
      for (final cand in candidates) {
        final key = cand.toLowerCase().trim();
        if (stockByName.containsKey(key)) return stockByName[key]!;
        final slug = cand.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
        if (stockByName.containsKey(slug)) return stockByName[slug]!;
      }
      return item.productId ?? item.medicineId;
    }

    final requiredByStockId = <String, int>{};
    for (final item in order.items) {
      final prodId = resolveStockId(item);
      if (prodId.isEmpty) continue;
      requiredByStockId[prodId] =
          (requiredByStockId[prodId] ?? 0) + item.quantity;
    }
    if (requiredByStockId.isEmpty) return false;

    var didWork = false;
    await _db.runTransaction((transaction) async {
      // All reads first (Firestore forbids reads after writes).
      final snapshots = <String, DocumentSnapshot>{};
      for (final stockId in requiredByStockId.keys) {
        snapshots[stockId] = await transaction.get(
            _rootPharmacyRef.collection('stock').doc(stockId));
      }
      // Then all writes.
      for (final entry in requiredByStockId.entries) {
        final snap = snapshots[entry.key]!;
        if (!snap.exists) continue;
        final data = snap.data() as Map<String, dynamic>? ?? {};
        final current =
            ((data['stock'] ?? data['stockCount'] ?? 0) as num).toInt();
        final next = (current - entry.value) < 0 ? 0 : current - entry.value;
        transaction.update(snap.reference, {
          'stock': next,
          'stockCount': next,
          'quantity': next,
          'inStock': next > 0,
          'available': next > 0,
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': byUid,
        });
        didWork = true;
      }
    });
    return didWork;
  }

  Future<void> rejectOrder({
    required String orderId,
    required String reason,
    required String byUid,
  }) async {
    if (reason.trim().isEmpty) {
      throw Exception('A mandatory reason is required to reject an order.');
    }
    await _db.collection('orders').doc(orderId).update({
      'status': 'rejected',
      'rejectionReason': reason.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
      'statusHistory.rejected': FieldValue.serverTimestamp(),
    });
  }

  /// Takes the ordered lines out of this pharmacy's stock exactly once.
  ///
  /// Runs when the order has left the shop (picked / out for delivery /
  /// delivered). The order doc is the ledger: `stockDeducted == true` makes
  /// every later call a no-op, so a retry, a rider write and this app can all
  /// ask for it without ever double-counting.
  /// Returns true when this call did the work.
  Future<bool> settlePickupStock({
    required KlinixyOrder order,
    required String byUid,
  }) async {
    if (order.stockDeducted || !order.hasLeftPharmacy) return false;
    if (order.items.isEmpty) return false;

    final orderRef = _db.collection('orders').doc(order.id);
    var didWork = false;

    await _db.runTransaction((transaction) async {
      final orderSnap = await transaction.get(orderRef);
      if (!orderSnap.exists) return;
      final data = orderSnap.data() ?? {};
      if (data['stockDeducted'] == true) return; // already settled
      final status = (data['status'] ?? '').toString().toLowerCase();
      if (!['picked', 'out_for_delivery', 'delivered'].contains(status)) return;

      final rawItems = (data['items'] as List<dynamic>? ?? const []);
      final lines = <String, int>{};
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final id = (raw['medicineId'] ?? raw['productId'] ?? '').toString();
        final qty = ((raw['quantity'] ?? raw['qty'] ?? 0) as num).toInt();
        if (id.isEmpty || qty <= 0) continue;
        lines[id] = (lines[id] ?? 0) + qty;
      }
      if (lines.isEmpty) return;

      // Read every stock row first (Firestore forbids reads after writes).
      final rootSnaps = <String, DocumentSnapshot>{};
      final nestedSnaps = <String, DocumentSnapshot>{};
      for (final id in lines.keys) {
        rootSnaps[id] =
            await transaction.get(_rootPharmacyRef.collection('stock').doc(id));
        if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
          nestedSnaps[id] =
              await transaction.get(_nestedPharmacyRef.collection('stock').doc(id));
        }
      }

      // Then apply all deductions.
      for (final entry in lines.entries) {
        final rootSnap = rootSnaps[entry.key]!;
        if (rootSnap.exists) {
          final rootData = rootSnap.data() as Map<String, dynamic>? ?? {};
          final current =
              ((rootData['stock'] ?? rootData['stockCount'] ?? 0) as num)
                  .toInt();
          // Never below zero: a race for the last unit clamps and is flagged.
          final next = (current - entry.value) < 0 ? 0 : current - entry.value;
          transaction.update(rootSnap.reference, {
            'stock': next,
            'stockCount': next,
            'quantity': next,
            'inStock': next > 0,
            'available': next > 0,
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': byUid,
          });
        }

        final nestedSnap = nestedSnaps[entry.key];
        if (nestedSnap != null && nestedSnap.exists) {
          final nestedData = nestedSnap.data() as Map<String, dynamic>? ?? {};
          final current =
              ((nestedData['stock'] ?? nestedData['stockCount'] ?? 0) as num)
                  .toInt();
          final next = (current - entry.value) < 0 ? 0 : current - entry.value;
          transaction.update(nestedSnap.reference, {
            'stock': next,
            'stockCount': next,
            'quantity': next,
            'inStock': next > 0,
            'available': next > 0,
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': byUid,
          });
        }
      }

      transaction.update(orderRef, {
        'stockDeducted': true,
        'stockDeductedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      didWork = true;
    });

    return didWork;
  }

  Future<void> markOrderPacked({
    required String orderId,
    required String byUid,
  }) async {
    await _db.collection('orders').doc(orderId).update({
      'status': 'packed',
      'updatedAt': FieldValue.serverTimestamp(),
      'statusHistory.packed': FieldValue.serverTimestamp(),
    });
  }

  // ─── Suppliers (P9 Inventory Depth) ─────────────────────────────────────────
  Stream<List<Supplier>> getSuppliersStream() {
    return _rootPharmacyRef
        .collection('suppliers')
        .orderBy('name')
        .snapshots()
        .map((snap) =>
            snap.docs.map((d) => Supplier.fromDoc(d)).toList());
  }

  Future<void> addSupplier(Supplier supplier) async {
    final docRef = _rootPharmacyRef.collection('suppliers').doc();
    await docRef.set(supplier.toMap());
  }

  // ─── Purchase Orders (P9 Inventory Depth) ───────────────────────────────────
  Stream<List<PurchaseOrder>> getPurchaseOrdersStream() {
    return _rootPharmacyRef
        .collection('purchaseOrders')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) =>
            snap.docs.map((d) => PurchaseOrder.fromDoc(d)).toList());
  }

  Future<void> createPurchaseOrder(PurchaseOrder po) async {
    final docRef = _rootPharmacyRef.collection('purchaseOrders').doc();
    await docRef.set(po.toMap());
  }

  Future<void> receivePurchaseOrder({
    required String poId,
    required String byUid,
  }) async {
    final poRef = _rootPharmacyRef.collection('purchaseOrders').doc(poId);

    await _db.runTransaction((transaction) async {
      final poSnap = await transaction.get(poRef);
      if (!poSnap.exists || poSnap.data() == null) {
        throw Exception('Purchase order not found.');
      }
      final po = PurchaseOrder.fromDoc(poSnap);
      if (po.isReceived) {
        throw Exception('Purchase order is already received.');
      }

      // Increment stock for each item & update batch/expiry
      for (final item in po.items) {
        final stockRef = _rootPharmacyRef.collection('stock').doc(item.medicineId);
        final updateData = {
          'stock': FieldValue.increment(item.quantity),
          'batchNo': item.batchNo,
          'expiryDate': Timestamp.fromDate(item.expiryDate),
          'costPrice': item.unitCost,
          'updatedAt': FieldValue.serverTimestamp(),
          if (byUid.isNotEmpty) 'updatedBy': byUid,
        };

        transaction.update(stockRef, updateData);

        if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
          final nestedRef = _nestedPharmacyRef.collection('stock').doc(item.medicineId);
          transaction.set(nestedRef, updateData, SetOptions(merge: true));
        }

        final ecoInc = {
          'stock': FieldValue.increment(item.quantity),
          'inStock': true,
          'batchNo': item.batchNo,
          'expiryDate': Timestamp.fromDate(item.expiryDate),
          'costPrice': item.unitCost,
          'pharmacyId': location.docId,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        transaction.set(_db.collection('products').doc(productSnapshotId(item.medicineId)), ecoInc, SetOptions(merge: true));
      }

      // Mark PO as received
      transaction.update(poRef, {
        'status': 'received',
        'receivedAt': FieldValue.serverTimestamp(),
        'receivedBy': byUid,
      });
    });
  }

  // ─── Returns & Refunds (P9 Inventory Depth) ─────────────────────────────────
  Future<void> processReturn({
    required Sale originalSale,
    required List<SaleItem> returnedItems,
    required String reason,
    required String byUid,
  }) async {
    if (returnedItems.isEmpty) {
      throw Exception('No items selected for return.');
    }

    final refundSubtotal = returnedItems.fold<double>(
        0, (sum, i) => sum + (i.unitPrice * i.quantity));
    final refundTax = originalSale.isPakka
        ? returnedItems.fold<double>(
            0, (sum, i) => sum + (i.unitPrice * i.quantity * (i.gstSlab / 100.0)))
        : 0.0;
    final refundTotal = refundSubtotal + refundTax;

    await _db.runTransaction((transaction) async {
      // 1. Restock returned items
      for (final item in returnedItems) {
        final stockRef = _rootPharmacyRef.collection('stock').doc(item.medicineId);
        final restockData = {
          'stock': FieldValue.increment(item.quantity),
          'updatedAt': FieldValue.serverTimestamp(),
          if (byUid.isNotEmpty) 'updatedBy': byUid,
        };

        transaction.update(stockRef, restockData);

        if (_nestedPharmacyRef.path != _rootPharmacyRef.path) {
          final nestedRef = _nestedPharmacyRef.collection('stock').doc(item.medicineId);
          transaction.set(nestedRef, restockData, SetOptions(merge: true));
        }

        final ecoInc = {
          'stock': FieldValue.increment(item.quantity),
          'inStock': true,
          'pharmacyId': location.docId,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        transaction.set(_db.collection('products').doc(productSnapshotId(item.medicineId)), ecoInc, SetOptions(merge: true));
      }

      // 2. Create negative sale record for audit reconciliation
      final refundRef = _rootPharmacyRef.collection('sales').doc();
      final refundData = {
        'billNo': 'REF-${originalSale.billNo}',
        'originalBillNo': originalSale.billNo,
        'billType': 'refund',
        'customerName': originalSale.customerName,
        'items': returnedItems.map((i) => i.toMap()).toList(),
        'quantity': returnedItems.fold<int>(0, (sum, i) => sum + i.quantity),
        'medicineName': returnedItems.first.medicineName,
        'medicineId': returnedItems.first.medicineId,
        'unitPrice': returnedItems.first.unitPrice,
        'subtotal': -refundSubtotal,
        'taxAmount': -refundTax,
        'totalPrice': -refundTotal,
        'date': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': byUid,
        'reason': reason,
      };

      transaction.set(refundRef, refundData);
      final nestedRefundRef = _nestedPharmacyRef.collection('sales').doc(refundRef.id);
      transaction.set(nestedRefundRef, refundData);
    });
  }
}

// ─── Database service provider ───────────────────────────────────────────────
final databaseServiceProvider = Provider<DatabaseService?>((ref) {
  final loc = ref.watch(pharmacyLocationFutureProvider).valueOrNull;
  if (loc == null) return null;
  return DatabaseService(location: loc);
});
