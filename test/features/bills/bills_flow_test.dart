// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'dart:typed_data' as typed;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/app.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/db/ledger_types.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/domain/money.dart';
import 'package:shopbill/features/billing/billing_draft.dart';
import 'package:shopbill/features/bills/bill_detail_screen.dart';
import 'package:shopbill/features/bills/bills_tab.dart';
import 'package:shopbill/providers/app_providers.dart';
import 'package:shopbill/services/receipt_data.dart';
import 'package:shopbill/services/receipt_image_service.dart';

import '../../db/test_helpers.dart';

class _Images implements ReceiptImageService {
  final rendered = <ReceiptData>[];
  final shared = <String>[];
  final downloads = <String>[];
  final cleanups = <Duration>[];

  @override
  Future<void> clearReceiptCache({Duration maxAge = const Duration(hours: 1)}) async {
    cleanups.add(maxAge);
  }

  @override
  Future<ReceiptPng> renderReceiptPng(ReceiptData data) async {
    rendered.add(data);
    return (file: File('${data.billNumber}.png'), bytes: typed.Uint8List.fromList([42]));
  }

  @override
  Future<void> shareReceiptPng(File file, {String? summaryText}) async {
    shared.add(file.path);
  }

  @override
  Future<bool> saveReceiptToDownloads(typed.Uint8List pngBytes, String billNumber) async {
    if (pngBytes.single != 42) throw StateError('Unexpected PNG');
    downloads.add(billNumber);
    return true;
  }
}

void main() {
  late AppDatabase db;
  late _Images images;
  late int customer;

  setUp(() async {
    images = _Images();
    db = AppDatabase(
      DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
    );
    await seedShop(db);
    customer = await addCustomer(db, 'Asha', phone: '9876543210');
  });

  tearDown(() => db.close());

  Future<CreatedBillResult> create({
    int? customerId,
    int received = 9000,
    int epoch = testEpoch,
  }) {
    return db.createBillWithPayments(
      nowEpoch: epoch,
      customerId: customerId,
      items: const [
        BillItemInput(name: 'Rice', unitPricePaise: 5000, qty: 2, unit: 'kg'),
      ],
      discountPaise: 1000,
      note: 'Deliver tomorrow',
      shopNameOverride: 'Market Stall',
      ownerPhoneOverride: '9123456789',
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 9000,
        tenderedPaise: received,
        customerId: customerId,
        mode: PaymentMode.cash,
        keepExcessAsAdvance: true,
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final finder = find.text(text);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openApp(WidgetTester tester, {bool bills = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          receiptImageServiceProvider.overrideWithValue(images),
          nowEpochProvider.overrideWithValue(() => testEpoch + 100),
        ],
        child: const ShopBillApp(),
      ),
    );
    await tester.pumpAndSettle();
    if (bills) await tap(tester, 'Bills');
  }

  testWidgets('success sheet exports, ignores outside taps and allows system back', (
    tester,
  ) async {
    await openApp(tester, bills: false);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeShell)),
      listen: false,
    );
    container.read(billingDraftProvider.notifier).addLine(
      const DraftLine(name: 'Tea', unitPricePaise: 5000),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Save Bill');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Bill INV-1 Saved'), findsOneWidget);
    await tap(tester, 'Share Receipt (PNG)');
    await tap(tester, 'Download');
    expect(images.shared, ['INV-1.png']);
    expect(images.downloads, ['INV-1']);
    expect(images.rendered.first.paidPaise, 5000);
    expect(images.rendered.first.customerId, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bill INV-1 Saved'), findsNothing);
    expect(container.read(billingDraftProvider).lines, isEmpty);
    expect(find.text('Last bill'), findsOneWidget);
    expect(await db.select(db.bills).get(), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('walk-ins and customers appear newest first, searchable with void filter', (
    tester,
  ) async {
    await create();
    await create(customerId: customer, received: 3000);
    final third = await create();
    await db.voidBill(third.billId);
    await openApp(tester);
    expect(find.byType(BillsTab), findsOneWidget);
    expect(find.text('Walk-in'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Part paid'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('INV-3'), findsNothing);
    expect(
      tester.getTopLeft(find.text('INV-2')).dy,
      lessThan(tester.getTopLeft(find.text('INV-1')).dy),
    );

    final search = find.descendant(
      of: find.byType(BillsTab),
      matching: find.byType(TextField),
    );
    for (final term in ['ash', '7654', 'V-2']) {
      await tester.enterText(search, term);
      await tester.pumpAndSettle();
      expect(find.text('INV-1'), findsNothing);
      expect(find.text('INV-2'), findsOneWidget);
    }
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    await tap(tester, 'Show void');
    expect(find.text('INV-3'), findsOneWidget);
    expect(find.text('VOID'), findsOneWidget);
    await tap(tester, 'Show void');
    expect(find.text('INV-3'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final reverseAdvance in [false, true]) {
    testWidgets('void reverses direct cash with reverseAdvance=$reverseAdvance', (
      tester,
    ) async {
      final bill = await create(customerId: customer, received: 12000);
      await openApp(tester);
      await tap(tester, 'INV-1');
      expect(find.byType(BillDetailScreen), findsOneWidget);
      await tap(tester, 'Void Bill');
      expect(find.text('Payments to reverse: ₹90'), findsOneWidget);
      const checkbox = 'Also void the ₹30 advance from this bill';
      expect(find.text(checkbox), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      if (!reverseAdvance) {
        await tap(tester, 'Cancel');
        expect((await db.select(db.bills).getSingle()).status, 'active');
        expect(await db.customerPending(customer).getSingle(), -3000);
        await tap(tester, 'Void Bill');
      }
      if (reverseAdvance) await tap(tester, checkbox);
      await tap(tester, 'Confirm Void');
      expect(find.text('VOID / CANCELLED BILL'), findsOneWidget);
      expect(find.text('Void Bill'), findsNothing);
      expect((await db.select(db.bills).getSingle()).status, 'void');
      final payments = await db.select(db.payments).get();
      expect(payments.singleWhere((p) => p.billId == bill.billId).status, 'void');
      expect(
        payments.singleWhere((p) => p.sourceBillId == bill.billId).status,
        reverseAdvance ? 'void' : 'active',
      );
      expect(await db.customerPending(customer).getSingle(), reverseAdvance ? 0 : -3000);

      await tap(tester, 'Share PNG');
      expect(images.rendered.single.status, 'void');
      expect(images.rendered.single.paidPaise, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('INV-1'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('duplicate prefills a fresh cash draft and returns to Billing', (tester) async {
    await create(customerId: customer, received: 4000);
    await openApp(tester);
    await tap(tester, 'INV-1');
    await tap(tester, 'Duplicate as New Bill');
    final navigation = find.byType(NavigationBar);
    expect(tester.widget<NavigationBar>(navigation).selectedIndex, 0);
    final container = ProviderScope.containerOf(tester.element(navigation), listen: false);
    final draft = container.read(billingDraftProvider);
    expect(draft.customerId, customer);
    expect(find.text('Asha'), findsOneWidget);
    expect(draft.lines.single.name, 'Rice');
    expect(draft.lines.single.qty, 2);
    expect(draft.lines.single.unit, 'kg');
    expect(draft.lines.single.unitPricePaise, 5000);
    expect(draft.discountType, DiscountType.flat);
    expect(draft.discountValue, 1000);
    expect(draft.totalPaise, 9000);
    expect(draft.note, 'Deliver tomorrow');
    expect(draft.selection, PaymentSelection.cashFull);
    expect(draft.customTenderedPaise, isNull);
    expect(await db.select(db.bills).get(), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Last bill recovers a saved receipt and exports the correct snapshot', (
    tester,
  ) async {
    final first = await create(customerId: customer, epoch: testEpoch - 60);
    await db.voidBill(first.billId);
    await create(customerId: customer, epoch: testEpoch + 10);
    final last = await create(customerId: customer, received: 4000);
    await db.recordKhataPayment(
      customerId: customer,
      amountPaise: 500,
      mode: PaymentMode.upi,
      nowEpoch: testEpoch,
    );
    await openApp(tester, bills: false);
    expect(images.cleanups, [const Duration(hours: 1)]);
    await tap(tester, 'Last bill');
    expect(find.text('Bill INV-3'), findsOneWidget);
    await tap(tester, 'Share PNG');
    expect(images.shared, ['INV-3.png']);
    final data = images.rendered.single;
    expect(data.billId, last.billId);
    expect(data.shopName, 'Market Stall');
    expect(data.ownerPhone, '9123456789');
    expect(data.customerName, 'Asha');
    expect(data.customerPhone, '9876543210');
    expect(data.visitNumber, 1);
    expect(data.paidPaise, 4000);
    expect(data.paymentModeLabel, 'Cash');
    expect(data.duePaise, 5000);
    expect(data.asOfEpoch, testEpoch + 100);
    await tap(tester, 'Download PNG');
    expect(images.downloads, ['INV-3']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
