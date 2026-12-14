import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/db/ledger_types.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';

const testEpoch = 1700000000;

AppDatabase openTestDatabase() => AppDatabase(NativeDatabase.memory());

Future<int> seedShop(AppDatabase db) {
  return db.into(db.shopProfile).insert(
    ShopProfileCompanion.insert(
      id: const Value(1),
      shopName: 'Test Shop',
      billPrefix: const Value('INV-'),
      updatedAt: testEpoch,
    ),
  );
}

Future<int> addCustomer(AppDatabase db, String name, {String? phone}) {
  return db.into(db.customers).insert(
    CustomersCompanion.insert(
      name: Value(name),
      phone: phone == null ? const Value.absent() : Value(phone),
      createdAt: testEpoch,
    ),
  );
}

BillItemInput item(String name, int pricePaise, {double qty = 1.0}) {
  return BillItemInput(name: name, unitPricePaise: pricePaise, qty: qty);
}

Future<int> insertPayment(
  AppDatabase db, {
  int? billId,
  int? customerId,
  int? sourceBillId,
  required int amountPaise,
  PaymentMode mode = PaymentMode.cash,
  int paidAt = testEpoch,
}) {
  return db.into(db.payments).insert(
    PaymentsCompanion.insert(
      billId: billId == null ? const Value.absent() : Value(billId),
      customerId: customerId == null ? const Value.absent() : Value(customerId),
      sourceBillId: sourceBillId == null
          ? const Value.absent()
          : Value(sourceBillId),
      amountPaise: amountPaise,
      mode: Value(mode.name),
      paidAt: paidAt,
    ),
  );
}

Matcher throwsMessage(String message) => throwsA(
  predicate<Object>((error) => error.toString().contains(message), message),
);
