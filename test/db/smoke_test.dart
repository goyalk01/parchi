import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'opens in-memory database with foreign keys enabled and SQLite >= 3.27',
    () async {
      final fkRow = await db.customSelect('PRAGMA foreign_keys;').getSingle();
      expect(fkRow.read<int>('foreign_keys'), 1);

      final versionRow = await db
          .customSelect('SELECT sqlite_version() AS v;')
          .getSingle();
      final version = versionRow.read<String>('v');
      final parts = version.split('.').map(int.parse).toList();
      expect(
        parts[0] > 3 || (parts[0] == 3 && parts[1] >= 27),
        isTrue,
        reason: 'Expected SQLite >= 3.27, got $version',
      );
    },
  );

  test('inserts and reads shop_profile via generated companion', () async {
    await db.into(db.shopProfile).insert(
          const ShopProfileCompanion(
            id: Value(1),
            shopName: Value('Sharma Kirana'),
            updatedAt: Value(1700000000),
          ),
        );

    final profile = await db.select(db.shopProfile).getSingle();
    expect(profile.id, 1);
    expect(profile.shopName, 'Sharma Kirana');
    expect(profile.billPrefix, 'INV-');
    expect(profile.lastBillSeq, 0);
  });

  test('computes customerPending via named query for a new customer', () async {
    final customerId = await db.into(db.customers).insert(
          const CustomersCompanion(
            name: Value('Ramesh'),
            createdAt: Value(1700000000),
          ),
        );

    final pending = await db.customerPending(customerId).getSingle();
    expect(pending, 0);
  });
}
