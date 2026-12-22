import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../models/medicine.dart';
import '../providers/providers.dart';
import '../services/database_service.dart';
import '../services/order_contract.dart';
import '../theme/app_theme.dart';

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  String _selectedFilter = 'All';

  /// Order tally: each order id keeps the indexes of the lines already put in
  /// the bag and checked by the pharmacist before handover.
  final Map<String, Set<int>> _tally = {};

  /// Orders whose stock settlement is running, so two snapshots never race.
  final Set<String> _settling = {};

  static const List<String> _filters = [
    'All',
    'Placed',
    'Confirmed',
    'Packed',
    'In Transit',
    'Delivered',
    'Rejected',
  ];

  bool _matchesFilter(KlinixyOrder order, String filter) {
    switch (filter) {
      case 'Placed':
        return order.isPlaced;
      case 'Confirmed':
        return order.isAccepted;
      case 'Packed':
        return order.isPacked && !order.hasLeftPharmacy;
      case 'In Transit':
        return !order.isDelivered &&
            (order.isRiderAssigned || order.hasLeftPharmacy);
      case 'Delivered':
        return order.isDelivered;
      case 'Rejected':
        return order.isRejected || order.isCancelled;
      case 'All':
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ordersAsync = ref.watch(ordersStreamProvider);
    final inventory = ref.watch(medicinesStreamProvider).valueOrNull;
    final db = ref.watch(databaseServiceProvider);
    final authUser = ref.watch(authUserProvider).valueOrNull;

    // The rider marks the pickup; this keeps the shop's stock truthful even if
    // the rider app writes nothing about stock. The order doc is the ledger,
    // so a settled order is skipped and nothing is ever counted twice.
    ref.listen<AsyncValue<List<KlinixyOrder>>>(ordersStreamProvider, (
      previous,
      next,
    ) {
      final orders = next.valueOrNull;
      if (orders == null) return;
      _settlePickupStock(orders, db, authUser?.uid ?? '');
    });

    // Seeing the orders list clears the new-order badges for every open
    // order shown here.
    final visibleOrders = ordersAsync.valueOrNull;
    if (visibleOrders != null && visibleOrders.isNotEmpty) {
      final ids =
          visibleOrders.where((o) => o.isOpen).map((o) => o.id).toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(seenOrdersProvider.notifier).markSeen(ids);
      });
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 64,
        titleSpacing: 20,
        title: Text(
          'Orders',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 21,
            letterSpacing: -0.4,
            color: colors.textPrimary,
          ),
        ),
        actions: [
          ordersAsync.when(
            data: (orders) {
              final seen = ref.watch(seenOrdersProvider);
              final placedCount =
                  orders
                      .where((o) => o.isPlaced && !seen.contains(o.id))
                      .length;
              if (placedCount == 0) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.only(right: 16),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColors.error,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$placedCount new',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.error,
                      ),
                    ),
                  ],
                ),
              );
            },
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildFilterBar(colors, visibleOrders),
            Expanded(
              child: ordersAsync.when(
                data: (allOrders) {
                  final filteredOrders =
                      allOrders
                          .where((o) => _matchesFilter(o, _selectedFilter))
                          .toList();

                  if (filteredOrders.isEmpty) {
                    return _buildEmptyState(colors);
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                    itemCount: filteredOrders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, index) {
                      final order = filteredOrders[index];
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: _buildOrderCard(
                            context,
                            order,
                            colors,
                            db,
                            authUser?.uid ?? '',
                            inventory,
                          ),
                        ),
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (e, _) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_off_outlined,
                              size: 28,
                              color: colors.textHint,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Could not load orders',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$e',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar(
    AppColors colors,
    List<KlinixyOrder>? visibleOrders,
  ) {
    final isDark = colors.brightness == Brightness.dark;
    final accent = _accentColor(colors);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          bottom: BorderSide(color: colors.surfaceLight, width: 1),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Row(
              children: [
                for (var i = 0; i < _filters.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _buildFilterChip(
                    colors: colors,
                    accent: accent,
                    filter: _filters[i],
                    isDark: isDark,
                    visibleOrders: visibleOrders,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required AppColors colors,
    required Color accent,
    required String filter,
    required bool isDark,
    required List<KlinixyOrder>? visibleOrders,
  }) {
    final isSelected = _selectedFilter == filter;
    final count =
        visibleOrders == null || filter == 'All'
            ? null
            : visibleOrders.where((o) => _matchesFilter(o, filter)).length;
    final showCount = count != null && count > 0;
    final label = showCount ? '$filter ($count)' : filter;
    final selectedForeground = isDark ? Colors.black : Colors.white;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: InkWell(
        onTap: () => setState(() => _selectedFilter = filter),
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? accent : colors.surfaceLight,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected ? selectedForeground : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(AppColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: colors.surface,
                shape: BoxShape.circle,
                border: Border.all(color: colors.surfaceLight),
              ),
              child: Icon(
                Icons.receipt_long_outlined,
                size: 22,
                color: colors.textHint,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              _selectedFilter == 'All'
                  ? 'No online orders yet'
                  : 'No $_selectedFilter orders',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Incoming customer orders will appear here in real time.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderCard(
    BuildContext context,
    KlinixyOrder order,
    AppColors colors,
    DatabaseService? db,
    String currentUid,
    List<Medicine>? inventory,
  ) {
    // Stock check for new orders: every line must exist in this pharmacy's
    // inventory with enough units. A missing line blocks Accept and offers
    // Cancel Order instead.
    final stockByLine = <int, Medicine?>{};
    var hasStockIssue = false;
    if (order.isPlaced && inventory != null) {
      for (var i = 0; i < order.items.length; i++) {
        final item = order.items[i];
        final med = _resolveStock(inventory, item);
        stockByLine[i] = med;
        if (med == null || med.stock < item.quantity) hasStockIssue = true;
      }
    }
    final timeStr = DateFormat('dd MMM, hh:mm a').format(order.createdAt);
    final shortId =
        order.id.length > 8
            ? order.id.substring(0, 8).toUpperCase()
            : order.id.toUpperCase();
    final isDark = colors.brightness == Brightness.dark;
    final accent = _accentColor(colors);
    final payStatus = order.paymentStatus.trim();
    final payStatusLabel =
        payStatus.isEmpty
            ? ''
            : '${payStatus[0].toUpperCase()}${payStatus.substring(1)}';
    final metaLine = [
      order.paymentMethod.toUpperCase(),
      if (payStatusLabel.isNotEmpty) payStatusLabel,
      if (order.deliveryFee > 0)
        'Delivery ₹${order.deliveryFee.toStringAsFixed(0)}',
    ].join(' · ');
    final showInTransitRow =
        (order.isRiderAssigned || order.hasLeftPharmacy) &&
        !order.isDelivered &&
        !order.isPacked;
    final hasPrescription =
        order.prescriptionUrl != null && order.prescriptionUrl!.isNotEmpty;

    Widget? statusStrip;
    if (order.isDelivered) {
      statusStrip = _buildStatusStrip(
        colors: colors,
        icon: Icons.check_circle_outline_rounded,
        label: 'Delivered',
        color: _successColor(colors),
      );
    } else if (order.isRejected || order.isCancelled) {
      statusStrip = _buildStatusStrip(
        colors: colors,
        icon:
            order.isRejected
                ? Icons.cancel_outlined
                : Icons.block_rounded,
        label: _statusLabel(order),
        color: _errorColor(colors),
      );
    } else if (showInTransitRow) {
      final transitLabel =
          order.isOutForDelivery
              ? 'Out for delivery'
              : order.isPicked
              ? 'Picked up · Moving to delivery'
              : 'Rider assigned · Awaiting pickup';
      final stockLabel =
          order.hasLeftPharmacy
              ? (order.stockDeducted ? ' · Stock updated' : ' · Updating stock…')
              : '';
      statusStrip = _buildStatusStrip(
        colors: colors,
        icon: Icons.delivery_dining_rounded,
        label: '$transitLabel$stockLabel',
        color: _infoColor(colors),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color:
              order.isPlaced
                  ? accent.withValues(alpha: isDark ? 0.45 : 0.28)
                  : colors.surfaceLight,
        ),
        boxShadow:
            isDark
                ? null
                : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.025),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Status pill, order id and timestamp
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(child: _buildStatusPill(order, colors)),
                          const SizedBox(width: 10),
                          Text(
                            '#$shortId',
                            style: GoogleFonts.robotoMono(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      timeStr,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: colors.textHint,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Customer & delivery address
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (order.deliveryAddress.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              order.deliveryAddress,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                height: 1.35,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (order.customerPhone.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          order.customerPhone,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                if (hasPrescription) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _infoColor(colors).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.description_outlined,
                            size: 14,
                            color: _infoColor(colors),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Prescription attached',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _infoColor(colors),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // Items + payment summary
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: colors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...order.items.asMap().entries.map((entry) {
                        final item = entry.value;
                        final med = stockByLine[entry.key];
                        final showStock =
                            order.isPlaced && inventory != null;
                        final inStock =
                            showStock &&
                            med != null &&
                            med.stock >= item.quantity;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.medicineName,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: colors.textPrimary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (showStock)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          inStock
                                              ? 'In inventory: ${med.stock}'
                                              : med == null
                                              ? 'Not in inventory'
                                              : 'Only ${med.stock} in inventory',
                                          style: GoogleFonts.inter(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color:
                                                inStock
                                                    ? _successColor(colors)
                                                    : _errorColor(colors),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '×${item.quantity}',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: colors.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 16),
                              SizedBox(
                                width: 68,
                                child: Text(
                                  '₹${item.totalPrice.toStringAsFixed(0)}',
                                  textAlign: TextAlign.right,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      if (order.items.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Divider(
                            height: 1,
                            color: colors.surfaceLight,
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              metaLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '₹${order.total.toStringAsFixed(2)}',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Rejection reason callout if rejected
                if (order.isRejected &&
                    order.rejectionReason != null &&
                    order.rejectionReason!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: _errorColor(colors).withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: _errorColor(colors),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            order.rejectionReason!,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: _errorColor(colors),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Actions / handover
                if (order.isPlaced) ...[
                  const SizedBox(height: 14),
                  if (hasStockIssue)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: _errorColor(colors).withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: _errorColor(colors),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Some items are not in your inventory or have low stock. Cancel this order.',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: _errorColor(colors),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        ElevatedButton(
                          onPressed:
                              () => _handleStockCancel(
                                context,
                                order,
                                db,
                                currentUid,
                              ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.error,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shadowColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            minimumSize: const Size(0, 42),
                          ),
                          child: Text(
                            'Cancel Order',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed:
                                () => _showRejectDialog(
                                  context,
                                  order.id,
                                  db,
                                  currentUid,
                                ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.error,
                              side: BorderSide(
                                color: AppColors.error.withValues(alpha: 0.35),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              minimumSize: const Size(0, 42),
                            ),
                            child: Text(
                              'Reject',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton(
                            onPressed:
                                () => _handleAcceptOrder(
                                  context,
                                  order,
                                  db,
                                  currentUid,
                                ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              minimumSize: const Size(0, 42),
                            ),
                            child: Text(
                              'Accept Order',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                ] else if (order.isAccepted) ...[
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    onPressed:
                        () => _handleMarkPacked(
                          context,
                          order.id,
                          db,
                          currentUid,
                        ),
                    icon: const Icon(Icons.inventory_2_outlined, size: 16),
                    label: Text(
                      'Mark as Packed',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      minimumSize: const Size(0, 42),
                    ),
                  ),
                ] else if (order.isPacked) ...[
                  _buildPickupPanel(order, colors),
                ],
              ],
            ),
          ),
          if (statusStrip != null) statusStrip,
        ],
      ),
    );
  }

  Widget _buildStatusPill(KlinixyOrder order, AppColors colors) {
    final fg = _statusForeground(order, colors);
    final isDark = colors.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        _statusLabel(order),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildStatusStrip({
    required AppColors colors,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final isDark = colors.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.08),
        border: Border(
          top: BorderSide(color: color.withValues(alpha: 0.12)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Takes stock out once per order, when the bag has left the shop.
  Future<void> _settlePickupStock(
    List<KlinixyOrder> orders,
    DatabaseService? db,
    String uid,
  ) async {
    if (db == null) return;
    final pending =
        orders.where((o) => o.hasLeftPharmacy && !o.stockDeducted).toList();
    if (pending.isEmpty) return;
    for (final order in pending) {
      if (_settling.contains(order.id)) continue;
      _settling.add(order.id);
      try {
        await db.settlePickupStock(order: order, byUid: uid);
      } catch (_) {
        // The order stays flagged, so the next snapshot tries again.
      } finally {
        _settling.remove(order.id);
      }
    }
  }

  /// Packed / rider-assigned handover panel.
  ///
  /// The pickup code here is the exact `orders.pickupCode` the rider app
  /// validates against before it will mark the order picked up. Showing the
  /// live value (the orders stream is realtime) lets the pharmacy read the
  /// same code the rider is holding, so the two can never disagree.
  Widget _buildPickupPanel(KlinixyOrder order, AppColors colors) {
    final riderAssigned = order.hasRider;
    final hasCode = order.hasPickupCode;
    final isDark = colors.brightness == Brightness.dark;
    final accent = _accentColor(colors);

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: isDark ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: isDark ? 0.25 : 0.16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                riderAssigned
                    ? Icons.delivery_dining_rounded
                    : Icons.two_wheeler_rounded,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  riderAssigned
                      ? 'Rider assigned · Awaiting pickup'
                      : 'Packed · Awaiting rider',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          if (hasCode) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pickup Code',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Share only after verifying all items.',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          height: 1.3,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceCard,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    order.pickupCode!,
                    style: GoogleFonts.robotoMono(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 4,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 4),
            Text(
              'Pickup code appears here once a rider is assigned.',
              style: GoogleFonts.inter(
                fontSize: 11,
                color: colors.textSecondary,
              ),
            ),
          ],

          // Order tally: the pharmacist ticks each line in the bag before the
          // rider enters the code. The rider must check the same lines in his
          // own app, so both sides count the same items.
          if (order.items.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: colors.surfaceLight),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Bag Checklist',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_checkedItemCount(order)}/${order.items.length} checked',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color:
                        _checkedItemCount(order) == order.items.length
                            ? _successColor(colors)
                            : colors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ...order.items.asMap().entries.map((entry) {
              final checked = _tally[order.id]?.contains(entry.key) ?? false;
              final label =
                  '${entry.value.medicineName} ×${entry.value.quantity}';
              return Semantics(
                button: true,
                checked: checked,
                label: label,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    setState(() {
                      final set = _tally.putIfAbsent(order.id, () => <int>{});
                      if (checked) {
                        set.remove(entry.key);
                      } else {
                        set.add(entry.key);
                      }
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(
                          checked
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 18,
                          color:
                              checked
                                  ? _successColor(colors)
                                  : colors.textHint,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color:
                                  checked
                                      ? colors.textSecondary
                                      : colors.textPrimary,
                              decoration:
                                  checked ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  int _checkedItemCount(KlinixyOrder order) => _tally[order.id]?.length ?? 0;

  /// Shop-facing status name. The raw Firestore value is never shown.
  String _statusLabel(KlinixyOrder order) {
    if (order.isPicked) return 'Picked Up';
    if (order.isOutForDelivery) return 'Out for Delivery';
    switch (order.status) {
      case 'placed':
        return 'New Order';
      case 'confirmed':
      case 'accepted':
        return 'Confirmed';
      case 'packed':
        return order.hasRider ? 'Packed · Rider Assigned' : 'Packed';
      case 'rider_assigned':
        return 'Rider Assigned';
      case 'delivered':
        return 'Delivered';
      case 'rejected':
        return 'Rejected';
      case 'cancelled':
        return 'Cancelled';
      default:
        return order.status;
    }
  }

  Color _accentColor(AppColors colors) =>
      colors.brightness == Brightness.dark
          ? AppColors.primary
          : AppColors.primaryDark;

  Color _successColor(AppColors colors) =>
      colors.brightness == Brightness.dark
          ? AppColors.success
          : const Color(0xFF2E7D32);

  Color _errorColor(AppColors colors) =>
      colors.brightness == Brightness.dark
          ? const Color(0xFFEF9A9A)
          : const Color(0xFFC62828);

  Color _infoColor(AppColors colors) =>
      colors.brightness == Brightness.dark
          ? const Color(0xFF90CAF9)
          : const Color(0xFF2563EB);

  Color _warningColor(AppColors colors) =>
      colors.brightness == Brightness.dark
          ? const Color(0xFFFFCC80)
          : const Color(0xFFB45309);

  Color _statusForeground(KlinixyOrder order, AppColors colors) {
    if (order.isDelivered) return _successColor(colors);
    if (order.isRejected || order.isCancelled) return _errorColor(colors);
    if (order.isRiderAssigned ||
        order.isPicked ||
        order.isOutForDelivery) {
      return _infoColor(colors);
    }
    if (order.isPlaced) return _warningColor(colors);
    if (order.isAccepted || order.isPacked) return _accentColor(colors);
    return colors.textSecondary;
  }

  /// Resolves an order line to this pharmacy's stock row (id or name match).
  Medicine? _resolveStock(List<Medicine> inventory, OrderItem item) {
    String norm(String v) =>
        v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final candidates = [
      if (item.productId?.isNotEmpty ?? false) item.productId!,
      item.medicineId,
      item.medicineName,
    ];
    for (final cand in candidates) {
      final key = norm(cand);
      if (key.isEmpty) continue;
      for (final med in inventory) {
        if (norm(med.id) == key || norm(med.name) == key) return med;
      }
    }
    return null;
  }

  /// Cancels a new order when the stock check finds items missing from the
  /// inventory. Uses the reject path with a fixed reason so the customer and
  /// the other apps see the order closed.
  Future<void> _handleStockCancel(
    BuildContext context,
    KlinixyOrder order,
    DatabaseService? db,
    String uid,
  ) async {
    if (db == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Cancel Order'),
            content: const Text(
              'Some items are not in your inventory. Cancel this order?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Cancel Order'),
              ),
            ],
          ),
    );
    if (ok != true) return;
    try {
      await db.rejectOrder(
        orderId: order.id,
        reason: 'Out of stock — item not available in inventory',
        byUid: uid,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Order cancelled — item not in inventory.'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel order: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _handleAcceptOrder(
    BuildContext context,
    KlinixyOrder order,
    DatabaseService? db,
    String uid,
  ) async {
    if (db == null) return;
    try {
      await db.acceptOrder(order: order, byUid: uid);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Order confirmed. Riders can see it now. Stock updated.',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        showDialog(
          context: context,
          builder:
              (ctx) => AlertDialog(
                title: const Text('Cannot Accept Order'),
                content: Text('$e'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('OK'),
                  ),
                ],
              ),
        );
      }
    }
  }

  Future<void> _handleMarkPacked(
    BuildContext context,
    String orderId,
    DatabaseService? db,
    String uid,
  ) async {
    if (db == null) return;
    try {
      await db.markOrderPacked(orderId: orderId, byUid: uid);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Order marked as packed! Ready for rider pickup.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _showRejectDialog(
    BuildContext context,
    String orderId,
    DatabaseService? db,
    String uid,
  ) {
    final reasonCtrl = TextEditingController();
    String selectedReason = 'Out of stock';
    final options = [
      'Out of stock',
      'Pharmacy closing soon',
      'Invalid prescription',
      'Delivery location out of range',
      'Other reason',
    ];

    showDialog(
      context: context,
      builder:
          (dlgCtx) => StatefulBuilder(
            builder:
                (ctx, setDlgState) => AlertDialog(
                  title: Text(
                    'Reject Order',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Please select a mandatory reason for rejecting this customer order:',
                        style: GoogleFonts.inter(fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: selectedReason,
                        items:
                            options
                                .map(
                                  (o) => DropdownMenuItem(
                                    value: o,
                                    child: Text(o),
                                  ),
                                )
                                .toList(),
                        onChanged:
                            (v) => setDlgState(() => selectedReason = v!),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: reasonCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Additional Notes / Explanation *',
                          hintText: 'e.g. Paracetamol batch exhausted',
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dlgCtx),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.error,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final reason =
                            reasonCtrl.text.trim().isNotEmpty
                                ? '$selectedReason: ${reasonCtrl.text.trim()}'
                                : selectedReason;

                        Navigator.pop(dlgCtx);
                        if (db != null) {
                          try {
                            await db.rejectOrder(
                              orderId: orderId,
                              reason: reason,
                              byUid: uid,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Order rejected with reason logged.',
                                  ),
                                  backgroundColor: AppColors.warning,
                                ),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to reject order: $e'),
                                  backgroundColor: AppColors.error,
                                ),
                              );
                            }
                          }
                        }
                      },
                      child: const Text('Reject Order'),
                    ),
                  ],
                ),
          ),
    );
  }
}
