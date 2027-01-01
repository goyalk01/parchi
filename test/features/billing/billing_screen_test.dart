// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shopbill/app.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/features/billing/billing_draft.dart';
import 'package:shopbill/features/billing/billing_screen.dart';
import 'package:shopbill/features/billing/customer_picker_sheet.dart';
import 'package:shopbill/providers/app_providers.dart';

void main() {
  const epoch = 1700000000;
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await db.into(db.shopProfile).insert(
      ShopProfileCompanion.insert(
        id: const Value(1),
        shopName: 'Corner Shop',
        upiId: const Value('shop@upi'),
        updatedAt: epoch,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> startBill(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          nowEpochProvider.overrideWithValue(() => epoch),
        ],
        child: const ShopBillApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BillingScreen), findsOneWidget);
    await tester.enterText(field('Item name'), 'Sugar');
    await tester.enterText(field('Amount'), '100');
    await tap(tester, '+ Add');
    expect(find.text('Sugar'), findsOneWidget);
    expect(find.text('Total ₹100'), findsOneWidget);
  }

  BillingDraft draft(WidgetTester tester) {
    final context = tester.element(find.byType(BillingScreen));
    return ProviderScope.containerOf(context, listen: false).read(billingDraftProvider);
  }

  testWidgets('walk-in cash saves one payment and resets the draft', (tester) async {
    await startBill(tester);
    await tester.enterText(field('Cash received'), '150');
    await tester.pumpAndSettle();
    expect(find.text('Return ₹50 change'), findsOneWidget);
    await tap(tester, 'Save Bill');

    final bill = await db.select(db.bills).getSingle();
    expect(bill.status, 'active');
    expect(bill.totalPaise, 10000);
    expect(bill.createdAt, epoch);
    expect(bill.customerId, isNull);
    final payment = await db.select(db.payments).getSingle();
    expect(payment.billId, bill.id);
    expect(payment.status, 'active');
    expect(payment.mode, 'cash');
    expect(payment.amountPaise, 10000);
    expect(find.text('Bill INV-1 Saved'), findsOneWidget);
    expect(find.text('Return change: ₹50'), findsOneWidget);
    expect(draft(tester).lines, isEmpty);
    expect(draft(tester).customTenderedPaise, isNull);
    await tap(tester, 'New Bill');
    expect(find.text('Sugar'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('short cash switches to part pay and requires a customer', (tester) async {
    await startBill(tester);
    await tester.enterText(field('Cash received'), '40');
    await tester.pumpAndSettle();
    expect(find.text('Short by ₹60'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Save Bill');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tap(tester, 'Switch to Part Pay');
    expect(draft(tester).selection, PaymentSelection.partPay);
    expect(draft(tester).customTenderedPaise, 4000);
    expect(tester.widget<TextField>(field('Amount received')).controller!.text, '40');
    await tap(tester, 'Save Bill');
    expect(find.byType(CustomerPickerSheet), findsOneWidget);
    expect(await db.select(db.bills).get(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('udhaar attaches a new customer and leaves the full bill pending', (
    tester,
  ) async {
    await startBill(tester);
    await tap(tester, 'Udhaar');
    await tap(tester, 'Save Bill');
    expect(find.byType(CustomerPickerSheet), findsOneWidget);
    expect(
      tester.widget<CustomerPickerSheet>(find.byType(CustomerPickerSheet)).header,
      'Add customer to save udhaar',
    );
    await tester.enterText(field('Customer name'), 'Asha');
    await tap(tester, 'Create Customer');
    expect(find.text('Bill INV-1 Saved'), findsOneWidget);

    final customer = await db.select(db.customers).getSingle();
    final bill = await db.select(db.bills).getSingle();
    expect(customer.name, 'Asha');
    expect(bill.customerId, customer.id);
    expect(bill.status, 'active');
    expect(await db.select(db.payments).get(), isEmpty);
    expect(await db.customerPending(customer.id).getSingle(), 10000);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('UPI cancellation keeps the draft and confirmation saves once', (
    tester,
  ) async {
    await startBill(tester);
    await tap(tester, 'UPI');
    await tap(tester, 'Show UPI QR');
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('shop@upi'), findsOneWidget);
    await tap(tester, 'Back to Draft');
    expect(await db.select(db.bills).get(), isEmpty);
    expect(await db.select(db.payments).get(), isEmpty);
    expect(draft(tester).lines.single.name, 'Sugar');

    await tap(tester, 'Show UPI QR');
    await tap(tester, 'Confirm Paid (₹100)');
    final bill = await db.select(db.bills).getSingle();
    final payment = await db.select(db.payments).getSingle();
    expect(bill.status, 'active');
    expect(payment.billId, bill.id);
    expect(payment.status, 'active');
    expect(payment.mode, 'upi');
    expect(payment.amountPaise, 10000);
    expect(find.text('Bill INV-1 Saved'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('UPI fallback picks a customer and saves full udhaar', (tester) async {
    final customerId = await db.into(db.customers).insert(
      CustomersCompanion.insert(name: const Value('Asha'), createdAt: epoch),
    );
    await startBill(tester);
    await tap(tester, 'UPI');
    await tap(tester, 'Show UPI QR');
    await tap(tester, 'Save as Udhaar Instead');
    await tap(tester, 'Asha');
    expect((await db.select(db.bills).getSingle()).customerId, customerId);
    expect(await db.select(db.payments).get(), isEmpty);
    expect(await db.customerPending(customerId).getSingle(), 10000);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('catalog suggestions carry the saved price, unit and item ID', (
    tester,
  ) async {
    await startBill(tester);
    await tap(tester, 'Sugar');
    await tester.enterText(field('Qty'), '0.5');
    await tester.enterText(field('Unit'), 'kg');
    await tap(tester, 'Save to catalog');
    final catalog = await db.select(db.catalogItems).getSingle();
    expect(catalog.name, 'Sugar');
    expect(catalog.unit, 'kg');
    expect(catalog.defaultPricePaise, 10000);
    expect(draft(tester).totalPaise, 5000);
    expect(draft(tester).lines.single.catalogItemId, catalog.id);

    await tester.enterText(field('Item name'), 'Sug');
    await tester.pumpAndSettle();
    await tap(tester, 'Sugar · ₹100');
    expect(tester.widget<TextField>(field('Amount')).controller!.text, '100');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final lines = draft(tester).lines;
    expect(lines, hasLength(2));
    expect(lines.last.catalogItemId, catalog.id);
    expect(lines.last.unit, 'kg');
    expect(draft(tester).totalPaise, 15000);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a full discount bypasses previous cash and advance choices', (
    tester,
  ) async {
    await db.into(db.customers).insert(
      CustomersCompanion.insert(name: const Value('Asha'), createdAt: epoch),
    );
    await startBill(tester);
    await tap(tester, '+ Customer');
    await tap(tester, 'Asha');
    await tester.enterText(field('Cash received'), '150');
    await tester.pumpAndSettle();
    await tap(tester, 'Keep ₹50 as advance');
    await tap(tester, '+ Discount');
    await tester.enterText(field('Discount amount'), '100');
    await tap(tester, 'Apply Discount');
    expect(field('Cash received'), findsNothing);
    await tap(tester, 'Save Bill');
    expect((await db.select(db.bills).getSingle()).totalPaise, 0);
    expect(await db.select(db.payments).get(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('compact 360x640 layout with keyboard inset avoids overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          nowEpochProvider.overrideWithValue(() => epoch),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              viewInsets: EdgeInsets.only(bottom: 280),
              textScaler: TextScaler.linear(1.3),
            ),
            child: BillingScreen(
              shopName: 'Corner Shop',
              onOpenBill: (_) {},
              onOpenSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(field('Item name'), 'Sugar');
    await tester.enterText(field('Amount'), '100');
    await tap(tester, '+ Add');

    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(FilledButton, 'Save Bill'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
