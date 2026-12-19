import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/db/ledger_types.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';

import 'test_helpers.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = openTestDatabase();
    await seedShop(db);
  });

  tearDown(() => db.close());

  Future<CreatedBillResult> createBill() => db.createBillWithPayments(
    nowEpoch: testEpoch,
    items: [item('Tea', 1000)],
    plan: CheckoutPaymentPlan.compute(
      billTotalPaise: 1000,
      tenderedPaise: 1000,
      customerId: null,
      mode: PaymentMode.cash,
    ),
  );

  test('updates trimmed shop details and stores empty optional fields as null', () async {
    await createBill();
    await db.updateShopProfile(
      shopName: ' Corner Shop ',
      ownerName: ' Asha ',
      ownerPhone: '  ',
      address: ' 7 Market Road ',
      upiId: ' corner@upi ',
      gstin: ' ',
      billPrefix: ' CS- ',
      nowEpoch: testEpoch + 1,
    );
    final shop = await db.watchShopProfile().first;
    expect(shop?.shopName, 'Corner Shop');
    expect(shop?.ownerName, 'Asha');
    expect(shop?.ownerPhone, isNull);
    expect(shop?.address, '7 Market Road');
    expect(shop?.upiId, 'corner@upi');
    expect(shop?.gstin, isNull);
    expect(shop?.billPrefix, 'CS-');
    final row = await db.select(db.shopProfile).getSingle();
    expect(row.lastBillSeq, 1);
    expect(row.updatedAt, testEpoch + 1);
  });

  test('validates shop name and accepts only prefixes of 1 to 10 characters without whitespace', () async {
    await expectLater(db.updateShopProfile(shopName: ' ', billPrefix: 'A', nowEpoch: testEpoch), throwsArgumentError);
    for (final invalid in [' ', 'A B', 'A\tB', '12345678901']) {
      await expectLater(
        db.updateShopProfile(shopName: 'Shop', billPrefix: invalid, nowEpoch: testEpoch),
        throwsArgumentError,
      );
    }
    for (final valid in ['A', '1234567890']) {
      await db.updateShopProfile(shopName: 'Shop', billPrefix: valid, nowEpoch: testEpoch);
      expect((await db.select(db.shopProfile).getSingle()).billPrefix, valid);
    }
  });

  test('keeps, removes and validates a profile logo', () async {
    final logo = Uint8List.fromList([1, 2, 3]);
    await db.updateShopProfile(shopName: 'Shop', billPrefix: 'A', logoBytes: logo, nowEpoch: testEpoch);
    await db.updateShopProfile(shopName: 'Shop', billPrefix: 'A', logoBytes: null, nowEpoch: testEpoch);
    expect((await db.select(db.shopProfile).getSingle()).logoBytes, logo);
    await expectLater(
      db.updateShopProfile(shopName: 'Shop', billPrefix: 'A', logoBytes: Uint8List(65537), nowEpoch: testEpoch),
      throwsArgumentError,
    );
    await db.updateShopProfile(shopName: 'Shop', billPrefix: 'A', logoBytes: logo, clearLogo: true, nowEpoch: testEpoch);
    expect((await db.select(db.shopProfile).getSingle()).logoBytes, isNull);
  });

  test('old bill numbers stay fixed and new bills use the changed prefix', () async {
    final oldBill = await createBill();
    await db.updateShopProfile(shopName: 'Shop', billPrefix: 'NEW-', nowEpoch: testEpoch);
    final newBill = await createBill();
    expect(oldBill.billNumber, 'INV-1');
    expect(newBill.billNumber, 'NEW-2');
    final original = await (db.select(db.bills)..where((bill) => bill.id.equals(oldBill.billId))).getSingle();
    expect(original.billNumber, 'INV-1');
    expect(await db.watchActiveBillCount().first, 2);
    await db.voidBill(oldBill.billId);
    expect(await db.watchActiveBillCount().first, 1);
  });

  test('a new prefix can skip a previously used bill number', () async {
    await db.updateShopProfile(shopName: 'Shop', billPrefix: 'A1', nowEpoch: testEpoch);
    final oldBill = await createBill();
    expect(oldBill.billNumber, 'A11');
    await db.update(db.shopProfile).write(const ShopProfileCompanion(lastBillSeq: Value(10)));
    await db.updateShopProfile(shopName: 'Shop', billPrefix: 'A', nowEpoch: testEpoch);
    expect((await createBill()).billNumber, 'A12');
  });

  test('catalog trims inputs, sorts by name, and validates prices and duplicates', () async {
    final tea = await db.addCatalogItem(name: ' Tea ', pricePaise: 0, unit: ' packet ', nowEpoch: testEpoch);
    final biscuits = await db.addCatalogItem(name: 'biscuits', pricePaise: 1000, unit: ' ', nowEpoch: testEpoch);
    final rows = await db.watchCatalogItems().first;
    expect(rows.map((row) => row.id), [biscuits, tea]);
    expect(rows.first.unit, isNull);
    expect(rows.last.name, 'Tea');
    expect(rows.last.unit, 'packet');
    await expectLater(db.addCatalogItem(name: ' ', pricePaise: 0, nowEpoch: testEpoch), throwsArgumentError);
    await expectLater(db.updateCatalogItem(id: tea, name: 'Tea', pricePaise: -1), throwsArgumentError);
    const duplicateMessage = 'An item with this name already exists.';
    await expectLater(db.addCatalogItem(name: 'tEA', pricePaise: 50, nowEpoch: testEpoch), throwsMessage(duplicateMessage));
    await expectLater(db.updateCatalogItem(id: biscuits, name: 'TEA', pricePaise: 50), throwsMessage(duplicateMessage));
    await db.updateCatalogItem(id: tea, name: 'tEa', pricePaise: 1250);
    final updated = (await db.watchCatalogItems().first).last;
    expect(updated.name, 'tEa');
    expect(updated.pricePaise, 1250);
    expect(updated.unit, isNull);
  });

  test('deactivation hides suggestions and allows a new active item of the same name', () async {
    final oldId = await db.addCatalogItem(name: 'Sugar', pricePaise: 4000, nowEpoch: testEpoch);
    expect((await db.autoSuggestItems('sug').get()).single.unitPricePaise, 4000);
    await db.updateCatalogItem(id: oldId, name: 'Sugar', pricePaise: 4200);
    expect((await db.autoSuggestItems('sug').get()).single.unitPricePaise, 4200);
    await db.setCatalogItemActive(oldId, false);
    expect(await db.autoSuggestItems('sug').get(), isEmpty);
    expect(await db.watchCatalogItems().first, isEmpty);
    final newId = await db.addCatalogItem(name: 'SUGAR', pricePaise: 4500, nowEpoch: testEpoch);
    final all = await db.watchCatalogItems(includeInactive: true).first;
    expect(all.map((row) => (row.id, row.active)), [(oldId, false), (newId, true)]);
    await expectLater(db.setCatalogItemActive(oldId, true), throwsMessage('An item with this name already exists.'));
    await db.setCatalogItemActive(newId, false);
    await db.setCatalogItemActive(oldId, true);
    expect((await db.watchCatalogItems().first).single.id, oldId);
  });

  test('catalog names also compare case-insensitively outside ASCII', () async {
    await db.addCatalogItem(name: 'Éclair', pricePaise: 1000, nowEpoch: testEpoch);
    await expectLater(
      db.addCatalogItem(name: 'éclair', pricePaise: 1000, nowEpoch: testEpoch),
      throwsMessage('An item with this name already exists.'),
    );
  });
}
