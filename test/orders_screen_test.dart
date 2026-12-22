import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pharmacist_dashboard/models/medicine.dart';
import 'package:pharmacist_dashboard/providers/providers.dart';
import 'package:pharmacist_dashboard/screens/orders_screen.dart';
import 'package:pharmacist_dashboard/services/order_contract.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final now = DateTime(2026, 12, 16, 1, 0);

  final placedOrder = KlinixyOrder(
    id: 'placed123',
    pharmacyId: 'root',
    customerId: 'cust_1',
    customerName: 'Ananya Verma',
    customerPhone: '9876543210',
    deliveryAddress: 'House 14, Rajpur Road, Dehradun',
    items: [
      OrderItem(
        medicineId: 'med_1',
        medicineName: 'Azithromycin 500mg',
        quantity: 2,
        unitPrice: 120,
        totalPrice: 240,
      ),
    ],
    subtotal: 240,
    deliveryFee: 40,
    total: 280,
    paymentMethod: 'COD',
    paymentStatus: 'pending',
    status: 'placed',
    createdAt: now,
    updatedAt: now,
  );

  final deliveredOrder = KlinixyOrder(
    id: '0D161226',
    pharmacyId: 'root',
    customerId: 'cust_2',
    customerName: 'sitanshu',
    customerPhone: '9939900205',
    deliveryAddress: '1234, mall road, dehradun - 248011',
    items: [
      OrderItem(
        medicineId: 'med_2',
        medicineName: 'A to Z Drop',
        quantity: 6,
        unitPrice: 145,
        totalPrice: 870,
      ),
    ],
    subtotal: 870,
    total: 870,
    paymentMethod: 'COD',
    paymentStatus: 'pending',
    status: 'delivered',
    stockDeducted: true,
    createdAt: now,
    updatedAt: now,
  );

  final medicines = [
    Medicine(
      id: 'med_1',
      name: 'Azithromycin 500mg',
      category: 'Antibiotics',
      price: 120,
      stock: 10,
      reorderLevel: 5,
      expiryDate: now.add(const Duration(days: 200)),
    ),
    Medicine(
      id: 'med_2',
      name: 'A to Z Drop',
      category: 'Supplements',
      price: 145,
      stock: 5,
      reorderLevel: 2,
      expiryDate: now.add(const Duration(days: 200)),
    ),
  ];

  testWidgets('Orders screen renders modern filter chips and order cards',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authUserProvider.overrideWith((ref) => Stream.value(null)),
          ordersStreamProvider.overrideWith(
            (ref) => Stream.value([placedOrder, deliveredOrder]),
          ),
          medicinesStreamProvider.overrideWith(
            (ref) => Stream.value(medicines),
          ),
        ],
        child: const MaterialApp(home: OrdersScreen()),
      ),
    );

    await tester.pumpAndSettle();

    // Header and filter chips with live counts.
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Placed (1)'), findsOneWidget);
    expect(find.text('Delivered (1)'), findsOneWidget);

    // Both order cards render cleanly with customer and item details.
    expect(find.text('Ananya Verma'), findsOneWidget);
    expect(find.text('#PLACED12'), findsOneWidget);
    expect(find.text('Azithromycin 500mg'), findsOneWidget);
    expect(find.text('Accept Order'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    expect(find.text('sitanshu'), findsOneWidget);
    expect(find.text('#0D161226'), findsOneWidget);
    expect(find.text('A to Z Drop'), findsOneWidget);

    // Delivered orders show the bottom status strip, not action buttons.
    expect(find.text('Delivered'), findsWidgets);

    // Switching filters narrows the list.
    await tester.tap(find.text('Delivered (1)'));
    await tester.pumpAndSettle();
    expect(find.text('sitanshu'), findsOneWidget);
    expect(find.text('Ananya Verma'), findsNothing);

    await tester.tap(find.text('Placed (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Ananya Verma'), findsOneWidget);
    expect(find.text('sitanshu'), findsNothing);

    // In Transit excludes delivered orders.
    await tester.tap(find.text('In Transit'));
    await tester.pumpAndSettle();
    expect(find.text('No In Transit orders'), findsOneWidget);
  });
}
