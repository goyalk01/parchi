import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';

import 'test_helpers.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase();
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> addBill(String number, {int? customerId}) {
    return db.into(db.bills).insert(
      BillsCompanion.insert(
        billNumber: number,
        customerId: customerId == null ? const Value.absent() : Value(customerId),
        subtotalPaise: 1000,
        totalPaise: 1000,
        createdAt: testEpoch,
      ),
    );
  }

  group('T1 customer matching', () {
    const error = 'Payment customer_id must match bill customer_id';

    test('rejects a payment from a different customer', () async {
      final owner = await addCustomer(db, 'Bill owner');
      final other = await addCustomer(db, 'Other customer');
      final billId = await addBill('INV-1', customerId: owner);

      await expectLater(
        insertPayment(db, billId: billId, customerId: other, amountPaise: 100),
        throwsMessage(error),
      );
    });

    test('rejects a customer ID on a walk-in bill payment', () async {
      final customerId = await addCustomer(db, 'Customer');
      final billId = await addBill('INV-1');

      await expectLater(
        insertPayment(db, billId: billId, customerId: customerId, amountPaise: 100),
        throwsMessage(error),
      );
    });

    test('rejects a missing customer ID on a named bill payment', () async {
      final customerId = await addCustomer(db, 'Customer');
      final billId = await addBill('INV-1', customerId: customerId);

      await expectLater(
        insertPayment(db, billId: billId, amountPaise: 100),
        throwsMessage(error),
      );
    });
  });

  group('T2 bill validation', () {
    test('rejects a new payment on a void bill', () async {
      final billId = await addBill('INV-1');
      expect(await db.voidBill(billId), isTrue);

      await expectLater(
        insertPayment(db, billId: billId, amountPaise: 100),
        throwsMessage('Cannot record a payment on a void bill'),
      );
    });

    test('rejects a single payment above the bill total', () async {
      final billId = await addBill('INV-1');

      await expectLater(
        insertPayment(db, billId: billId, amountPaise: 1001),
        throwsMessage('Bill payment exceeds bill total'),
      );
    });

    test('rejects cumulative overpayment and accepts the exact balance', () async {
      final billId = await addBill('INV-1');
      await insertPayment(db, billId: billId, amountPaise: 600);

      await expectLater(
        insertPayment(db, billId: billId, amountPaise: 401),
        throwsMessage('Bill payment exceeds bill total'),
      );
      await insertPayment(db, billId: billId, amountPaise: 400);
      final payments = await db.select(db.payments).get();
      expect(payments.map((row) => row.amountPaise), unorderedEquals([600, 400]));
    });
  });

  group('T3 advance source', () {
    const error = 'Advance source_bill_id must belong to the same customer';

    test('rejects an advance when the source bill has a different customer', () async {
      final owner = await addCustomer(db, 'Bill owner');
      final other = await addCustomer(db, 'Other customer');
      final billId = await addBill('INV-1', customerId: owner);

      await expectLater(
        insertPayment(db, customerId: other, sourceBillId: billId, amountPaise: 100),
        throwsMessage(error),
      );
    });

    test('rejects an advance with both bill IDs set', () async {
      final customerId = await addCustomer(db, 'Customer');
      final billId = await addBill('INV-1', customerId: customerId);

      await expectLater(
        insertPayment(
          db,
          billId: billId,
          sourceBillId: billId,
          customerId: customerId,
          amountPaise: 100,
        ),
        throwsMessage(error),
      );
    });
  });

  test('T4 payment fields are immutable and only voiding is allowed', () async {
    final customer = await addCustomer(db, 'Bill owner');
    final other = await addCustomer(db, 'Other customer');
    final billId = await addBill('INV-1', customerId: customer);
    final otherBill = await addBill('INV-2', customerId: customer);
    final paymentId = await insertPayment(
      db,
      billId: billId,
      customerId: customer,
      amountPaise: 100,
    );
    const error = 'Payments are append-only; only active -> void is allowed';

    Future<int> writePayment(PaymentsCompanion changes) {
      return (db.update(db.payments)..where((p) => p.id.equals(paymentId)))
          .write(changes);
    }

    for (final changes in <PaymentsCompanion>[
      const PaymentsCompanion(amountPaise: Value(200)),
      PaymentsCompanion(billId: Value(otherBill)),
      PaymentsCompanion(customerId: Value(other)),
      const PaymentsCompanion(mode: Value('upi')),
    ]) {
      await expectLater(writePayment(changes), throwsMessage(error));
    }
    expect(await writePayment(const PaymentsCompanion(status: Value('void'))), 1);
    await expectLater(
      writePayment(const PaymentsCompanion(status: Value('active'))),
      throwsMessage(error),
    );
    expect((await db.select(db.payments).getSingle()).status, 'void');
  });

  test('T5 bill fields are immutable while note edits and voiding work', () async {
    final customer = await addCustomer(db, 'Bill owner');
    final other = await addCustomer(db, 'Other customer');
    final billId = await addBill('INV-1', customerId: customer);
    const error = 'Bills are immutable; only active -> void is allowed';

    Future<int> writeBill(BillsCompanion changes) {
      return (db.update(db.bills)..where((b) => b.id.equals(billId))).write(changes);
    }

    for (final changes in <BillsCompanion>[
      const BillsCompanion(totalPaise: Value(1100)),
      const BillsCompanion(billNumber: Value('INV-99')),
      BillsCompanion(customerId: Value(other)),
    ]) {
      await expectLater(writeBill(changes), throwsMessage(error));
    }
    expect(await writeBill(const BillsCompanion(note: Value('Corrected note'))), 1);
    expect(await writeBill(const BillsCompanion(status: Value('void'))), 1);
    await expectLater(
      writeBill(const BillsCompanion(status: Value('active'))),
      throwsMessage(error),
    );
    final bill = await db.select(db.bills).getSingle();
    expect(bill.status, 'void');
    expect(bill.note, 'Corrected note');
  });

  test('customer name CHECK rejects blanks even with a phone', () async {
    await expectLater(
      addCustomer(db, '   ', phone: '9876543210'),
      throwsMessage('CHECK constraint failed'),
    );
  });

  test('duplicate phone is rejected and two NULL phones are allowed', () async {
    await addCustomer(db, 'First', phone: '9876543210');
    await expectLater(
      addCustomer(db, 'Duplicate', phone: '9876543210'),
      throwsMessage('UNIQUE constraint failed'),
    );
    await addCustomer(db, 'No phone 1');
    await addCustomer(db, 'No phone 2');

    final customers = await db.select(db.customers).get();
    expect(customers.map((row) => row.phone), unorderedEquals(['9876543210', null, null]));
  });
}
