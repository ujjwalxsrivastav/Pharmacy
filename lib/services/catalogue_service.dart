import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/catalogue_medicine.dart';
import '../models/medicine_request.dart';

/// Read/write access to the **Root Pharmacy catalogue** (`medicines`) and the
/// **medicine request** workflow (`medicine_requests`).
///
/// The catalogue itself is read-only for pharmacies: entries are created only
/// when an admin approves a request in the Adda console, so every pharmacy
/// lists the same approved medicines and no duplicates appear.
class CatalogueService {
  final FirebaseFirestore? _firestore;

  CatalogueService({FirebaseFirestore? firestore}) : _firestore = firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  static const String catalogueCollection = 'medicines';
  static const String requestsCollection = 'medicine_requests';

  /// True when the error is Firestore telling us a query needs an index.
  static bool isMissingIndex(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('failed-precondition') || text.contains('requires an index');
  }

  /// Browse or search the approved catalogue.
  ///
  /// Empty [query] returns the first page sorted by name. A non-empty query
  /// matches any word of the medicine name / generic name / manufacturer
  /// through the `searchKeys` array, then filters the page on the full query.
  Future<List<CatalogueMedicine>> search(String query, {int pageSize = 40}) async {
    final clean = query.trim().toLowerCase();

    Query<Map<String, dynamic>> ref;
    if (clean.isEmpty) {
      ref = _db.collection(catalogueCollection).orderBy('name').limit(pageSize);
    } else {
      final token = clean
          .split(RegExp(r'[^a-z0-9]+'))
          .firstWhere((t) => t.length > 1, orElse: () => clean);
      ref = _db
          .collection(catalogueCollection)
          .where(CatalogueMedicine.searchKeysField, arrayContains: token)
          .limit(pageSize);
    }

    final snap = await ref.get();
    var items = snap.docs
        .map((doc) => CatalogueMedicine.fromMap(doc.data(), doc.id))
        .where((m) => m.isApproved && m.name.trim().isNotEmpty)
        .toList();

    if (clean.isNotEmpty) {
      final exact = items.where((m) {
        final haystack =
            '${m.name} ${m.genericName} ${m.manufacturer}'.toLowerCase();
        return haystack.contains(clean);
      }).toList();
      // A word match is still useful when the full phrase does not appear.
      if (exact.isNotEmpty) items = exact;
    }

    items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return items;
  }

  /// One catalogue entry by id, or null when it is missing / not approved.
  Future<CatalogueMedicine?> getMedicine(String medicineId) async {
    if (medicineId.isEmpty) return null;
    final snap = await _db.collection(catalogueCollection).doc(medicineId).get();
    if (!snap.exists) return null;
    final med = CatalogueMedicine.fromMap(snap.data()!, snap.id);
    return med.isApproved ? med : null;
  }

  /// Ask the admins to add a medicine that is missing from the catalogue.
  /// Returns the new request id.
  Future<String> submitRequest(MedicineRequest request) async {
    final ref = await _db
        .collection(requestsCollection)
        .add(request.toCreateMap());
    return ref.id;
  }

  /// The signed-in owner's own requests, newest first (sorted on the client so
  /// the query needs no composite index).
  Stream<List<MedicineRequest>> myRequests(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    return _db
        .collection(requestsCollection)
        .where('requestedByUid', isEqualTo: uid)
        .limit(30)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((doc) => MedicineRequest.fromMap(doc.data(), doc.id))
          .toList();
      list.sort((a, b) => (b.createdAt ?? DateTime(1970))
          .compareTo(a.createdAt ?? DateTime(1970)));
      return list;
    });
  }
}

final catalogueServiceProvider =
    Provider<CatalogueService>((ref) => CatalogueService());
