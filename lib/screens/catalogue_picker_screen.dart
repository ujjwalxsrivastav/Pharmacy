import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/catalogue_medicine.dart';
import '../models/medicine_request.dart';
import '../providers/providers.dart';
import '../services/catalogue_service.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';

/// Browse the **Root Pharmacy catalogue** and add an approved medicine to this
/// pharmacy's own inventory.
///
/// Nothing is created in the catalogue from here: the owner only supplies
/// pharmacy-specific details (quantity, selling price, batch, expiry). When a
/// medicine is missing, "Request New Medicine" sends the request to the admins
/// in the Adda console, who approve it into the catalogue.
class CataloguePickerScreen extends ConsumerStatefulWidget {
  const CataloguePickerScreen({super.key});

  @override
  ConsumerState<CataloguePickerScreen> createState() =>
      _CataloguePickerScreenState();
}

class _CataloguePickerScreenState extends ConsumerState<CataloguePickerScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  List<CatalogueMedicine> _results = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref.read(catalogueServiceProvider).search(query);
      if (!mounted) return;
      setState(() {
        _results = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = CatalogueService.isMissingIndex(e)
            ? 'The catalogue search index is not ready yet. Try again in a minute.'
            : 'Could not load the catalogue: $e';
        _loading = false;
      });
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(value));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final owned = (ref.watch(medicinesStreamProvider).valueOrNull ?? const [])
        .map((m) => m.id)
        .toSet();

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(
          'Root Pharmacy Catalogue',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'My medicine requests',
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: _showMyRequests,
          ),
          IconButton(
            tooltip: 'Request new medicine',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () => _openRequestSheet(),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onQueryChanged,
                textInputAction: TextInputAction.search,
                onSubmitted: _load,
                decoration: InputDecoration(
                  hintText: 'Search medicine, salt or brand',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchCtrl.clear();
                            _load('');
                          },
                        ),
                  filled: true,
                  fillColor: colors.surfaceLight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Icon(Icons.verified_rounded,
                      size: 16, color: AppColors.success),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Approved medicines only. Add quantity and price to list it in your store.',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _buildBody(colors, owned)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'catalogue_request_fab',
        onPressed: () => _openRequestSheet(),
        icon: const Icon(Icons.playlist_add_rounded, size: 20),
        label: Text(
          'Request New Medicine',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 12),
        ),
        backgroundColor: AppColors.accent,
        foregroundColor: Colors.white,
      ),
    );
  }

  Widget _buildBody(AppColors colors, Set<String> owned) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, color: AppColors.error, size: 44),
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                    fontSize: 13, color: colors.textSecondary),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _load(_searchCtrl.text),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.search_off_rounded,
                  size: 44, color: colors.textSecondary),
              const SizedBox(height: 10),
              Text(
                'No approved medicine matches your search.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Use "Request New Medicine" to ask the admins to add it.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                    fontSize: 12, color: colors.textSecondary),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () => _openRequestSheet(
                  prefillName: _searchCtrl.text.trim(),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Request New Medicine'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
          child: Text(
            '${_results.length} approved medicine${_results.length == 1 ? '' : 's'}',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.textHint,
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
            itemCount: _results.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final med = _results[i];
              return _CatalogueTile(
                medicine: med,
                inInventory: owned.contains(med.id),
                onAdd: () => _openAddSheet(med),
              );
            },
          ),
        ),
      ],
    );
  }

  // ─── Add to inventory ─────────────────────────────────────────────────────
  void _openAddSheet(CatalogueMedicine med) {
    final colors = AppColors.of(context);
    final formKey = GlobalKey<FormState>();
    final stockCtrl = TextEditingController(text: '10');
    final priceCtrl = TextEditingController(
        text: med.mrp > 0 ? med.mrp.toStringAsFixed(0) : '');
    final costCtrl = TextEditingController();
    final reorderCtrl = TextEditingController(text: '10');
    final batchCtrl = TextEditingController();
    final rackCtrl = TextEditingController();
    DateTime expiry = DateTime.now().add(const Duration(days: 365));
    bool saving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.9,
          ),
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: AppColors.primaryGradient),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.inventory_2_rounded,
                          color: Colors.white, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Add to my inventory',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              '${med.name}${med.genericName.isNotEmpty ? ' · ${med.genericName}' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                  color: Colors.white70, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    children: [
                      Text(
                        'Medicine details come from the catalogue. Enter only your store details.',
                        style: GoogleFonts.inter(
                            fontSize: 11, color: colors.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _field('Available quantity *', stockCtrl,
                                colors,
                                keyboard: TextInputType.number,
                                validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 0) return 'Enter a valid qty';
                              return null;
                            }),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _field('Reorder level', reorderCtrl, colors,
                                keyboard: TextInputType.number),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: _field('Selling price (₹) *', priceCtrl,
                                colors,
                                keyboard: TextInputType.number,
                                validator: (v) {
                              final n = double.tryParse((v ?? '').trim());
                              if (n == null || n < 0) return 'Enter a price';
                              return null;
                            }),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _field('Cost price (₹)', costCtrl, colors,
                                keyboard: TextInputType.number),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: _field('Batch no.', batchCtrl, colors),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _field('Rack / shelf', rackCtrl, colors),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: expiry,
                              firstDate: DateTime.now()
                                  .subtract(const Duration(days: 1)),
                              lastDate: DateTime.now()
                                  .add(const Duration(days: 3650)),
                            );
                            if (picked != null) {
                              setSheetState(() => expiry = picked);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 14),
                            decoration: BoxDecoration(
                              color: colors.surfaceLight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  'Expiry: ${expiry.day}/${expiry.month}/${expiry.year}',
                                  style: GoogleFonts.inter(
                                      color: colors.textPrimary),
                                ),
                                const Spacer(),
                                Icon(Icons.calendar_today_outlined,
                                    size: 18, color: colors.textSecondary),
                              ],
                            ),
                          ),
                        ),
                      ),
                      ElevatedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setSheetState(() => saving = true);
                                final db = ref.read(databaseServiceProvider);
                                if (db == null) {
                                  setSheetState(() => saving = false);
                                  _toast('Pharmacy session not ready yet.');
                                  return;
                                }
                                try {
                                  await db.addCatalogueMedicine(
                                    catalogue: med,
                                    stock: int.parse(stockCtrl.text.trim()),
                                    sellingPrice:
                                        double.parse(priceCtrl.text.trim()),
                                    costPrice: double.tryParse(
                                            costCtrl.text.trim()) ??
                                        0,
                                    reorderLevel: int.tryParse(
                                            reorderCtrl.text.trim()) ??
                                        10,
                                    batchNo: batchCtrl.text.trim(),
                                    rackShelf: rackCtrl.text.trim(),
                                    expiryDate: expiry,
                                    addedByUid: ref
                                            .read(authUserProvider)
                                            .valueOrNull
                                            ?.uid ??
                                        '',
                                  );
                                  if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                  _toast('${med.name} added to your inventory.');
                                } catch (e) {
                                  setSheetState(() => saving = false);
                                  _toast(e.toString().replaceFirst('Exception: ', ''));
                                }
                              },
                        child: saving
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Text(
                                'Add to inventory',
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700, fontSize: 15),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Request new medicine ─────────────────────────────────────────────────
  void _openRequestSheet({String prefillName = ''}) {
    final colors = AppColors.of(context);
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: prefillName);
    final genericCtrl = TextEditingController();
    final manufacturerCtrl = TextEditingController();
    final categoryCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'Strip');
    final mrpCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    bool saving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.92,
          ),
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: AppColors.accentGradient),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.playlist_add_rounded,
                          color: Colors.white, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Request New Medicine',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              'Admins review it, then it appears in the catalogue for all pharmacies.',
                              style: GoogleFonts.inter(
                                  color: Colors.white70, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    children: [
                      _field('Medicine name *', nameCtrl, colors,
                          validator: (v) =>
                              (v ?? '').trim().isEmpty ? 'Required' : null),
                      _field('Salt / composition', genericCtrl, colors),
                      _field('Manufacturer / brand', manufacturerCtrl, colors),
                      Row(
                        children: [
                          Expanded(
                              child: _field('Category', categoryCtrl, colors)),
                          const SizedBox(width: 12),
                          Expanded(child: _field('Unit / packing', unitCtrl, colors)),
                        ],
                      ),
                      _field('MRP (₹)', mrpCtrl, colors,
                          keyboard: TextInputType.number),
                      _field('Note for admin', notesCtrl, colors,
                          maxLines: 3),
                      ElevatedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                final user =
                                    ref.read(authUserProvider).valueOrNull;
                                if (user == null) {
                                  _toast('Please sign in again.');
                                  return;
                                }
                                setSheetState(() => saving = true);
                                final profile =
                                    ref.read(pharmacyProfileProvider).valueOrNull;
                                try {
                                  await ref
                                      .read(catalogueServiceProvider)
                                      .submitRequest(MedicineRequest(
                                        id: '',
                                        requestedByUid: user.uid,
                                        requestedByEmail: user.email ?? '',
                                        pharmacyId: profile?.uid ?? '',
                                        pharmacyName:
                                            profile?.pharmacyName ?? '',
                                        name: nameCtrl.text.trim(),
                                        genericName: genericCtrl.text.trim(),
                                        manufacturer:
                                            manufacturerCtrl.text.trim(),
                                        category: categoryCtrl.text.trim(),
                                        unit: unitCtrl.text.trim(),
                                        mrp: double.tryParse(
                                                mrpCtrl.text.trim()) ??
                                            0,
                                        notes: notesCtrl.text.trim(),
                                      ));
                                  if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                  _toast(
                                      'Request sent. You will see its status in "My requests".');
                                } catch (e) {
                                  setSheetState(() => saving = false);
                                  _toast('Could not send request: $e');
                                }
                              },
                        child: saving
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Text(
                                'Send request',
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700, fontSize: 15),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showMyRequests() {
    final colors = AppColors.of(context);
    final uid = ref.read(authUserProvider).valueOrNull?.uid ?? '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        decoration: BoxDecoration(
          color: colors.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_outlined,
                      color: AppColors.accent),
                  const SizedBox(width: 8),
                  Text(
                    'My medicine requests',
                    style: GoogleFonts.inter(
                        fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(sheetCtx),
                  ),
                ],
              ),
            ),
            Flexible(
              child: StreamBuilder<List<MedicineRequest>>(
                stream: ref.read(catalogueServiceProvider).myRequests(uid),
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final items = snap.data ?? const <MedicineRequest>[];
                  if (items.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No requests yet.',
                        style: GoogleFonts.inter(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final r = items[i];
                      final Color color = r.isApproved
                          ? AppColors.success
                          : (r.isPending ? AppColors.warning : AppColors.error);
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.name,
                                    style: GoogleFonts.inter(
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    r.statusLabel,
                                    style: GoogleFonts.inter(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: color),
                                  ),
                                ),
                              ],
                            ),
                            if (r.genericName.isNotEmpty)
                              Text(
                                r.genericName,
                                style: GoogleFonts.inter(
                                    fontSize: 11, color: colors.textSecondary),
                              ),
                            if (r.adminNote.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Admin: ${r.adminNote}',
                                style: GoogleFonts.inter(
                                    fontSize: 11, color: colors.textSecondary),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController ctrl,
    AppColors colors, {
    TextInputType? keyboard,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: colors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: ctrl,
            keyboardType: keyboard,
            validator: validator,
            maxLines: maxLines,
            style: GoogleFonts.inter(color: colors.textPrimary),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _CatalogueTile extends StatelessWidget {
  const _CatalogueTile({
    required this.medicine,
    required this.inInventory,
    required this.onAdd,
  });

  final CatalogueMedicine medicine;
  final bool inInventory;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subtitle = [
      if (medicine.genericName.isNotEmpty) medicine.genericName,
      if (medicine.manufacturer.isNotEmpty) medicine.manufacturer,
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.surfaceLight),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.medication_rounded,
                color: AppColors.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  medicine.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                        fontSize: 11, color: colors.textSecondary),
                  ),
                Row(
                  children: [
                    Text(
                      medicine.categoryName,
                      style: GoogleFonts.inter(
                          fontSize: 10, color: colors.textSecondary),
                    ),
                    if (medicine.rxRequired) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Rx',
                          style: GoogleFonts.inter(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: AppColors.warning),
                        ),
                      ),
                    ],
                    if (medicine.mrp > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        'MRP ₹${medicine.mrp.toStringAsFixed(0)}',
                        style: GoogleFonts.inter(
                            fontSize: 10, color: colors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          inInventory
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        color: AppColors.success, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      'Added',
                      style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.success),
                    ),
                  ],
                )
              : FilledButton(
                  onPressed: onAdd,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    minimumSize: const Size(0, 34),
                  ),
                  child: Text(
                    'Add',
                    style: GoogleFonts.inter(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
        ],
      ),
    );
  }
}
