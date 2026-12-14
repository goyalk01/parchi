// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/app.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/features/setup/setup_screen.dart';
import 'package:shopbill/providers/app_providers.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await db.select(db.shopProfile).get();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> openApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const ShopBillApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );
  final startBilling = find.widgetWithText(FilledButton, 'Start Billing');
  final details = find.text('More shop details (optional)');

  testWidgets('first launch opens setup and a trimmed blank name cannot save', (
    tester,
  ) async {
    await openApp(tester);

    expect(find.byType(SetupScreen), findsOneWidget);
    expect(tester.widget<TextField>(field('Shop Name')).autofocus, isTrue);
    expect(field('Owner Phone').hitTestable(), findsNothing);
    expect(tester.widget<FilledButton>(startBilling).onPressed, isNull);
    await tester.enterText(field('Shop Name'), '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(startBilling).onPressed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('invalid owner phone shows an inline error and prevents saving', (
    tester,
  ) async {
    await openApp(tester);
    await tester.enterText(field('Shop Name'), 'Test Shop');
    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.ensureVisible(field('Owner Phone'));
    await tester.enterText(field('Owner Phone'), '123');
    await tester.pumpAndSettle();

    expect(
      find.text('Enter a phone number with 7 to 15 digits.'),
      findsOneWidget,
    );
    await tester.tap(startBilling);
    await tester.pumpAndSettle();
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(await db.select(db.shopProfile).getSingleOrNull(), isNull);

    await tester.enterText(field('Owner Phone'), '+91 98765 43210');
    await tester.pumpAndSettle();
    await tester.ensureVisible(field('Merchant UPI ID'));
    await tester.enterText(field('Merchant UPI ID'), 'shop');
    await tester.pumpAndSettle();

    expect(
      find.text('Include @ in your UPI ID to use it for payment QR codes.'),
      findsOneWidget,
    );
    await tester.tap(startBilling);
    await tester.pumpAndSettle();
    final shop = await db.select(db.shopProfile).getSingle();
    expect(shop.ownerPhone, '9876543210');
    expect(shop.upiId, 'shop');
    expect(find.byType(HomeShell), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a valid name saves profile row 1 and opens the five-tab shell', (
    tester,
  ) async {
    await openApp(tester);
    await tester.enterText(field('Shop Name'), '  Market Corner  ');
    await tester.pump();
    await tester.tap(startBilling);
    await tester.pumpAndSettle();

    final shop = await db.select(db.shopProfile).getSingle();
    expect(shop.id, 1);
    expect(shop.shopName, 'Market Corner');
    expect(shop.billPrefix, 'INV-');
    expect(shop.ownerPhone, isNull);
    expect(shop.logoBytes, isNull);
    expect(find.byType(SetupScreen), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Market Corner'), findsOneWidget);

    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(navigation.selectedIndex, 0);
    expect(
      navigation.destinations
          .whereType<NavigationDestination>()
          .map((tab) => tab.label),
      ['Billing', 'Bills', 'Customers', 'Reports', 'Settings'],
    );

    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
