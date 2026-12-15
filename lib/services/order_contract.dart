import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/sale.dart';

/// Returns the trimmed string value, or null when it is missing or blank.
String? _nonEmptyString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// The delivery address as one readable line. New orders carry the customer
/// app's address MAP under `deliveryAddress` and the display line under
/// `address`; older orders may carry a plain string.
String _orderAddress(Map<String, dynamic> data) {
  final line = data['address'];
  if (line is String && line.trim().isNotEmpty) return line.trim();
  final raw = data['deliveryAddress'];
  if (raw is String) return raw.trim();
  if (raw is Map) {
    final direct = raw['address'];
    if (direct is String && direct.trim().isNotEmpty) return direct.trim();
    String part(String key) {
      final v = raw[key];
      return v is String ? v.trim() : '';
    }

    final line1 = part('addressLine1').isNotEmpty
        ? part('addressLine1')
        : part('houseNo');
    final line2 = part('addressLine2').isNotEmpty
        ? part('addressLine2')
        : part('buildingName');
    final parts = [
      line1,
      line2,
      part('city') == part('area') ? '' : part('area'),
      part('city'),
      part('pincode'),
      part('state'),
    ].where((e) => e.isNotEmpty).toList();
    return parts.join(', ');
  }
  return '';
}

/// Item in a Klinixy quick-commerce order.
class OrderItem {
  final String medicineId;
  final String? productId;
  final String medicineName;
  final int quantity;
  final double unitPrice;
  final double totalPrice;

  OrderItem({
    required this.medicineId,
    this.productId,
    required this.medicineName,
    required this.quantity,
    required this.unitPrice,
    required this.totalPrice,
  });

  factory OrderItem.fromMap(Map<String, dynamic> data) {
    final quantity = ((data['quantity'] ?? data['qty'] ?? 1) as num).toInt();
    final unitPrice = ((data['unitPrice'] ?? data['price'] ?? 0.0) as num).toDouble();
    final totalRaw = data['totalPrice'];
    return OrderItem(
      medicineId: data['medicineId'] ?? data['productId'] ?? '',
      productId: data['productId'] ?? data['medicineId'] ?? '',
      medicineName: (data['medicineName'] ?? data['name'] ?? '').toString(),
      quantity: quantity,
      unitPrice: unitPrice,
      totalPrice: totalRaw is num
          ? totalRaw.toDouble()
          : unitPrice * quantity,
    );
  }

  Map<String, dynamic> toMap() => {
        'medicineId': medicineId,
        'medicineName': medicineName,
        'quantity': quantity,
        'qty': quantity,
        'unitPrice': unitPrice,
        'totalPrice': totalPrice,
      };
}

/// Report rows for the pharmacy's DELIVERED online orders. Only delivered
/// orders count as sales. Orders carry no GST split, so tax stays 0 — never
/// invent a tax amount. Used by the Dashboard and the Reports/Analytics tab,
/// which otherwise show ₹0 when the shop has only online orders.
List<Sale> deliveredOrdersAsSales(List<KlinixyOrder> orders) {
  final result = <Sale>[];
  for (final order in orders) {
    if (!order.isDelivered) continue;
    final items = <SaleItem>[];
    for (final item in order.items) {
      if (item.medicineName.trim().isEmpty && item.medicineId.isEmpty) continue;
      items.add(SaleItem(
        medicineId: item.medicineId,
        medicineName: item.medicineName.trim().isNotEmpty
            ? item.medicineName.trim()
            : 'Item',
        quantity: item.quantity > 0 ? item.quantity : 1,
        unitPrice: item.unitPrice,
        totalPrice: item.totalPrice > 0
            ? item.totalPrice
            : item.unitPrice * item.quantity,
        taxAmount: 0.0,
      ));
    }
    if (items.isEmpty) continue;
    // Count only the medicine prices — never the delivery fee.
    final itemsTotal = items.fold<double>(0, (sum, i) => sum + i.totalPrice);
    final medicineTotal = itemsTotal > 0
        ? itemsTotal
        : (order.subtotal > 0 ? order.subtotal : order.total);
    DateTime deliveredAt = order.updatedAt;
    for (final entry in order.statusHistory) {
      if (entry.status == 'delivered') {
        deliveredAt = entry.at;
        break;
      }
    }
    final shortId = order.id.length > 8 ? order.id.substring(0, 8) : order.id;
    result.add(Sale(
      id: 'online_${order.id}',
      billNo: 'ONLINE-$shortId',
      billType: 'pakka',
      medicineId: items.first.medicineId,
      medicineName: items.first.medicineName,
      customerName: order.customerName.isNotEmpty
          ? order.customerName
          : 'Online Customer',
      quantity: items.fold<int>(0, (sum, i) => sum + i.quantity),
      unitPrice: medicineTotal,
      subtotal: medicineTotal,
      taxAmount: 0.0,
      totalPrice: medicineTotal,
      items: items,
      date: deliveredAt,
    ));
  }
  return result;
}

/// History log entry for order status changes.
class OrderStatusEntry {
  final String status;
  final DateTime at;
  final String by;
  final String? reason;

  OrderStatusEntry({
    required this.status,
    required this.at,
    required this.by,
    this.reason,
  });

  factory OrderStatusEntry.fromMap(Map<String, dynamic> data) {
    return OrderStatusEntry(
      status: data['status'] ?? '',
      at: data['at'] != null && data['at'] is Timestamp
          ? (data['at'] as Timestamp).toDate()
          : DateTime.now(),
      by: data['by'] ?? '',
      reason: data['reason'],
    );
  }

  Map<String, dynamic> toMap() => {
        'status': status,
        'at': Timestamp.fromDate(at),
        'by': by,
        if (reason != null) 'reason': reason,
      };
}

/// Klinixy quick-commerce order contract (§5 of Deep-Dive specification).
/// Connects Customer App -> Pharmacy App (this) -> Rider App -> Admin Panel.
class KlinixyOrder {
  final String id;
  final String pharmacyId;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String deliveryAddress;
  final GeoPoint? deliveryLocation;
  final List<OrderItem> items;
  final double subtotal;
  final double deliveryFee;
  final double total;
  final String paymentMethod;
  final String paymentStatus;
  final String status; // placed, accepted, packed, rider_assigned, picked, delivered, rejected, cancelled
  final String? rejectionReason;
  final String? prescriptionUrl;
  /// Rider-side handover proof. Generated by the rider app on claim (or by the
  /// admin console on assignment) and validated by the rider before pickup, so
  /// the pharmacy must show exactly this value to the rider at handover.
  final String? pickupCode;
  final String? assignedRiderId;
  final String? riderName;

  /// Set true once the ordered lines were taken out of this pharmacy's stock.
  /// The flag is the ledger: stock leaves exactly once, at pickup, even if the
  /// app or the rider retries the same order.
  final bool stockDeducted;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<OrderStatusEntry> statusHistory;

  KlinixyOrder({
    required this.id,
    required this.pharmacyId,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryAddress,
    this.deliveryLocation,
    required this.items,
    required this.subtotal,
    this.deliveryFee = 0.0,
    required this.total,
    this.paymentMethod = 'COD',
    this.paymentStatus = 'pending',
    required this.status,
    this.rejectionReason,
    this.prescriptionUrl,
    this.pickupCode,
    this.assignedRiderId,
    this.riderName,
    this.stockDeducted = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<OrderStatusEntry>? statusHistory,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now(),
        statusHistory = statusHistory ?? [];

  bool get isPlaced => status == 'placed';
  bool get isAccepted => status == 'accepted' || status == 'confirmed';
  bool get isPacked => status == 'packed';
  bool get isRiderAssigned => status == 'rider_assigned';
  bool get isPicked => status == 'picked';
  bool get isOutForDelivery => status == 'out_for_delivery';
  bool get isDelivered => status == 'delivered';

  /// True once the bag left the shop, in any of the statuses that mean that.
  bool get hasLeftPharmacy => isPicked || isOutForDelivery || isDelivered;

  /// An order the shop still has to do something with.
  bool get isOpen => !isDelivered && !isRejected && !isCancelled;
  bool get isRejected => status == 'rejected';
  bool get isCancelled => status == 'cancelled';

  /// True once a rider has claimed/was assigned this order. The order status
  /// stays `packed` through the claim, so this is the reliable rider signal.
  bool get hasRider => (assignedRiderId ?? '').trim().isNotEmpty;

  /// A usable 4-digit handover code, or false when none has been issued yet.
  bool get hasPickupCode =>
      pickupCode != null && RegExp(r'^\d{4}$').hasMatch(pickupCode!);

  factory KlinixyOrder.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final rawItems = data['items'] as List<dynamic>? ?? [];
    final itemsList = rawItems
        .map((e) => OrderItem.fromMap(Map<String, dynamic>.from(e)))
        .toList();

    // statusHistory has two shapes in the wild: the customer app writes a
    // MAP (`{placed: <time>, packed: <time>, ...}`) and old orders may carry
    // a LIST of {status, at, by}. Accept both so a new order never breaks
    // the pharmacy inbox.
    final rawHistory = data['statusHistory'];
    final historyList = <OrderStatusEntry>[];
    if (rawHistory is List) {
      for (final e in rawHistory) {
        if (e is Map) {
          historyList.add(
            OrderStatusEntry.fromMap(Map<String, dynamic>.from(e)),
          );
        }
      }
    } else if (rawHistory is Map) {
      rawHistory.forEach((key, value) {
        DateTime? at;
        if (value is Timestamp) {
          at = value.toDate();
        } else if (value is String) {
          at = DateTime.tryParse(value);
        }
        historyList.add(OrderStatusEntry(
          status: key.toString(),
          at: at ?? DateTime.now(),
          by: '',
        ));
      });
    }

    return KlinixyOrder(
      id: doc.id,
      pharmacyId: data['pharmacyId'] ?? '',
      customerId: data['customerId'] ?? '',
      customerName: data['customerName'] ?? 'Customer',
      customerPhone: data['customerPhone'] ?? '',
      deliveryAddress: _orderAddress(data),
      deliveryLocation: data['deliveryLocation'] is GeoPoint
          ? (data['deliveryLocation'] as GeoPoint)
          : null,
      items: itemsList,
      subtotal: ((data['subtotal'] ?? 0.0) as num).toDouble(),
      deliveryFee: ((data['deliveryFee'] ?? 0.0) as num).toDouble(),
      total: ((data['total'] ?? data['totalAmount'] ?? 0.0) as num).toDouble(),
      paymentMethod: data['paymentMethod'] ?? 'COD',
      paymentStatus: data['paymentStatus'] ?? 'pending',
      status: data['status'] ?? 'placed',
      rejectionReason: data['rejectionReason'],
      prescriptionUrl: data['prescriptionUrl'],
      pickupCode: _nonEmptyString(data['pickupCode']),
      assignedRiderId: _nonEmptyString(data['assignedRiderId']),
      riderName: _nonEmptyString(data['riderName']) ??
          _nonEmptyString((data['rider_info'] as Map<String, dynamic>?)?['name']),
      stockDeducted: data['stockDeducted'] == true,
      createdAt: data['createdAt'] != null && data['createdAt'] is Timestamp
          ? (data['createdAt'] as Timestamp).toDate()
          : DateTime.now(),
      updatedAt: data['updatedAt'] != null && data['updatedAt'] is Timestamp
          ? (data['updatedAt'] as Timestamp).toDate()
          : DateTime.now(),
      statusHistory: historyList,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'pharmacyId': pharmacyId,
      'customerId': customerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'deliveryAddress': deliveryAddress,
      if (deliveryLocation != null) 'deliveryLocation': deliveryLocation,
      'items': items.map((i) => i.toMap()).toList(),
      'subtotal': subtotal,
      'deliveryFee': deliveryFee,
      'total': total,
      'paymentMethod': paymentMethod,
      'paymentStatus': paymentStatus,
      'status': status,
      if (rejectionReason != null) 'rejectionReason': rejectionReason,
      if (prescriptionUrl != null) 'prescriptionUrl': prescriptionUrl,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'statusHistory': statusHistory.map((h) => h.toMap()).toList(),
    };
  }
}

