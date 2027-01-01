// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shopbill/app.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/features/billing/backup_banner.dart';
import 'package:shopbill/features/billing/quick_entry.dart';
import 'package:shopbill/features/settings/catalog_screen.dart';
import 'package:shopbill/providers/app_providers.dart';

import '../../db/test_helpers.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await seedShop(db);
  });

  tearDown(() => db.close());

  Future<void> open(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          nowEpochProvider.overrideWithValue(() => testEpoch),
        ],
        child: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Settings has the Stage 5B sections and shows Never for an empty preference store', (tester) async {
    await open(tester, const ShopBillApp());
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    for (final title in ['Shop details', 'Catalog', 'Backup', 'Restore', 'About']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Last backup file created: Never'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('catalog contains an explanation when empty', (tester) async {
    await open(tester, const MaterialApp(home: CatalogScreen()));
    expect(find.text('Catalog is optional. You can bill by typing items.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('seeded catalog', () {
    setUp(() async {
      await db.addCatalogItem(name: 'Tea', pricePaise: 5000, nowEpoch: testEpoch);
      await db.addCatalogItem(name: 'Sugar', pricePaise: 4500, nowEpoch: testEpoch);
    });

    testWidgets('seeded items appear and Show inactive reveals a deactivated item', (tester) async {
      await open(tester, const MaterialApp(home: CatalogScreen()));
      expect(find.text('Tea'), findsOneWidget);
      expect(find.text('Sugar'), findsOneWidget);
      final teaTile = find.widgetWithText(ListTile, 'Tea');
      await tester.tap(find.descendant(
        of: teaTile,
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuButton),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deactivate'));
      await tester.pumpAndSettle();
      expect(find.text('Tea'), findsNothing);
      await tester.tap(find.text('Show inactive'));
      await tester.pumpAndSettle();
      expect(find.text('Tea'), findsOneWidget);
      expect(find.textContaining('Inactive'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  final reminder = find.text('Last backup: Never. Back up now');

  testWidgets('Billing hides the backup reminder before any bills exist', (tester) async {
    await open(tester, const ShopBillApp());
    expect(reminder, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('with a bill and no backup', () {
    setUp(() async {
      await db.createBillWithPayments(
        nowEpoch: testEpoch,
        items: [item('Tea', 1000)],
        plan: CheckoutPaymentPlan.compute(
          billTotalPaise: 1000,
          tenderedPaise: 1000,
          customerId: null,
          mode: PaymentMode.cash,
        ),
      );
    });

    testWidgets('Billing shows the reminder and opens Settings', (tester) async {
      await open(tester, const ShopBillApp());
      expect(reminder, findsOneWidget);
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      expect(find.text('Last backup file created: Never'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('dismissing the reminder collapses the banner and keeps focus', (tester) async {
      await open(tester, const ShopBillApp());
      final entry = find.byType(QuickEntry);
      final nameField = find.descendant(of: entry, matching: find.byType(TextField)).first;
      await tester.tap(nameField);
      await tester.pump();
      final focus = tester.widget<TextField>(nameField).focusNode;
      expect(focus?.hasFocus, isTrue);
      await tester.tap(find.byTooltip('Dismiss backup reminder'));
      await tester.pump();
      expect(reminder, findsNothing);
      expect(tester.getSize(find.byType(BackupBanner)).height, 0);
      expect(focus?.hasFocus, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
