// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/db/ledger_types.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/features/customers/customers_tab.dart';
import 'package:shopbill/features/customers/receive_payment_sheet.dart';
import 'package:shopbill/features/reports/reports_tab.dart';
import 'package:shopbill/providers/app_providers.dart';

import '../../db/test_helpers.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await seedShop(db);
  });

  tearDown(() => db.close());

  Widget wrap(Widget home) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        nowEpochProvider.overrideWithValue(() => testEpoch),
      ],
      child: MaterialApp(home: home),
    );
  }

  testWidgets('Customers tab shows empty state with no customers', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(CustomersTab(onDuplicateBill: (_) {})));
    await tester.pumpAndSettle();

    expect(
      find.text('No customers yet. Tap + to add your first customer.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Customers tab displays Udhaar after seeding unpaid bill', (
    tester,
  ) async {
    final customerId = await addCustomer(db, 'Asha', phone: '9876543210');
    await db.createBillWithPayments(
      nowEpoch: testEpoch,
      customerId: customerId,
      items: const [BillItemInput(name: 'Sugar', unitPricePaise: 25000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 25000,
        tenderedPaise: 0,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );

    await tester.pumpWidget(wrap(CustomersTab(onDuplicateBill: (_) {})));
    await tester.pumpAndSettle();

    expect(find.text('Asha'), findsOneWidget);
    expect(find.textContaining('Udhaar'), findsOneWidget);
    expect(find.text('Udhaar ₹250'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ReceivePaymentSheet shows partial payment outcomeText', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        const Scaffold(
          body: SingleChildScrollView(
            child: ReceivePaymentSheet(
              customerId: 1,
              customerName: 'Asha',
              pendingPaise: 50000,
              shopName: 'Test Shop',
              upiId: 'shop@upi',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final amountField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Amount',
    );
    await tester.enterText(amountField, '200');
    await tester.pumpAndSettle();

    expect(
      find.text('Remaining Udhaar after payment: ₹300'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Reports tab renders zeros cleanly on an empty day', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(wrap(const ReportsTab()));
    await tester.pumpAndSettle();

    expect(find.text('Total sales'), findsOneWidget);
    expect(find.text('Bills'), findsOneWidget);
    expect(find.text('Collected'), findsOneWidget);
    expect(find.text('New udhaar'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('₹0'), findsNWidgets(7));
    expect(
      find.text(
        'Sales and Collected differ: collected includes old udhaar recovered today.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
