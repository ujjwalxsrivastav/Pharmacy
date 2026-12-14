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

  // The catalogue is a small, read-only list (about 900 entries). It is read
  // once and kept in memory, so typing in the search box costs no Firestore
  // reads and no network wait. This is the reason search is instant.
  static const Duration _cacheTtl = Duration(minutes: 20);
  static const int _cacheLimit = 1200;
  List<CatalogueMedicine>? _allCache;
  DateTime? _allCacheAt;

  /// Every approved medicine, sorted by name. One query per session.
  Future<List<CatalogueMedicine>> allApproved({bool force = false}) async {
    final now = DateTime.now();
    final cached = _allCache;
    if (!force &&
        cached != null &&
        _allCacheAt != null &&
        now.difference(_allCacheAt!) < _cacheTtl) {
      return cached;
    }

    final snap = await _db
        .collection(catalogueCollection)
        .limit(_cacheLimit)
        .get();
    final items = <CatalogueMedicine>[];
    for (final doc in snap.docs) {
      final med = CatalogueMedicine.fromMap(doc.data(), doc.id);
      if (!med.isApproved || med.name.trim().isEmpty) continue;
      items.add(med);
    }
    items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _allCache = items;
    _allCacheAt = now;
    return items;
  }

  /// Drop the memory cache, so the next read goes to Firestore.
  void clearCache() {
    _allCache = null;
    _allCacheAt = null;
  }

  /// Search the approved catalogue in memory.
  ///
  /// Empty [query] returns the first page sorted by name. A non-empty query
  /// matches the whole phrase first, then every word (name / generic name /
  /// manufacturer). No Firestore query runs here after the first load.
  Future<List<CatalogueMedicine>> search(String query, {int pageSize = 40}) async {
    final clean = query.trim().toLowerCase();
    final all = await allApproved();

    if (clean.isEmpty) return all.take(pageSize).toList();

    String hay(CatalogueMedicine m) =>
        '${m.name} ${m.genericName} ${m.manufacturer}'.toLowerCase();

    final exact = all.where((m) => hay(m).contains(clean)).toList();
    if (exact.isNotEmpty) return exact.take(pageSize).toList();

    final tokens =
        clean.split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const [];

    final wordMatch = all.where((m) {
      final text = hay(m);
      return tokens.every(text.contains);
    }).toList();
    return wordMatch.take(pageSize).toList();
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
