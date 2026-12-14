import 'package:drift/drift.dart' hide isNull, isNotNull;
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

  tearDown(() async {
    await db.close();
  });

  Future<CreatedBillResult> saveCashBill({
    int? customerId,
    int tenderedPaise = 1000,
    bool keepExcessAsAdvance = false,
  }) {
    return db.createBillWithPayments(
      nowEpoch: testEpoch,
      items: [item(' Rice ', 500, qty: 2)],
      customerId: customerId,
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 1000,
        tenderedPaise: tenderedPaise,
        customerId: customerId,
        mode: PaymentMode.cash,
        keepExcessAsAdvance: keepExcessAsAdvance,
      ),
    );
  }

  Future<void> expectEmptyLedger() async {
    final shop = await db.select(db.shopProfile).getSingle();
    expect(shop.lastBillSeq, 0);
    expect(await db.select(db.bills).get(), isEmpty);
    expect(await db.select(db.billItems).get(), isEmpty);
    expect(await db.select(db.payments).get(), isEmpty);
  }

  test('walk-in cash with change stores only the bill total', () async {
    final bill = await saveCashBill(tenderedPaise: 1500, keepExcessAsAdvance: true);
    expect(bill.totalPaise, 1000);

    final payment = await db.select(db.payments).getSingle();
    expect(payment.billId, bill.billId);
    expect(payment.customerId, isNull);
    expect(payment.sourceBillId, isNull);
    expect(payment.amountPaise, 1000);
    expect(payment.mode, 'cash');
    expect(payment.paidAt, testEpoch);

    final line = await db.select(db.billItems).getSingle();
    expect(line.billId, bill.billId);
    expect(line.itemName, 'Rice');
    expect(line.qty, 2.0);
    expect(line.unitPricePaise, 500);
    expect(line.lineTotalPaise, 1000);
  });

  test('bill numbers are consecutive and a void bill keeps its number', () async {
    final first = await saveCashBill();
    final second = await saveCashBill();
    expect(await db.voidBill(first.billId), isTrue);
    final third = await saveCashBill();

    expect([first.billNumber, second.billNumber, third.billNumber], [
      'INV-1', 'INV-2', 'INV-3',
    ]);
    final rows = await (db.select(db.bills)
          ..orderBy([(b) => OrderingTerm.asc(b.id)]))
        .get();
    expect(rows.map((row) => row.billNumber), ['INV-1', 'INV-2', 'INV-3']);
    expect(rows.map((row) => row.status), ['void', 'active', 'active']);
    expect((await db.select(db.shopProfile).getSingle()).lastBillSeq, 3);
  });

  test('a plan mismatch leaves the ledger and sequence untouched', () async {
    await expectLater(
      db.createBillWithPayments(
        nowEpoch: testEpoch,
        items: [item('Rice', 1000)],
        plan: CheckoutPaymentPlan.compute(
          billTotalPaise: 900,
          tenderedPaise: 900,
          customerId: null,
          mode: PaymentMode.cash,
        ),
      ),
      throwsMessage('Checkout payment plan does not match the bill total'),
    );
    await expectEmptyLedger();
  });

  test('udhaar without a customer leaves the ledger and sequence untouched', () async {
    await expectLater(
      saveCashBill(tenderedPaise: 0),
      throwsMessage('Add a customer name or phone to save udhaar.'),
    );
    await expectEmptyLedger();
  });

  test('empty items leave the ledger and sequence untouched', () async {
    await expectLater(
      db.createBillWithPayments(
        nowEpoch: testEpoch,
        items: [],
        plan: CheckoutPaymentPlan.compute(
          billTotalPaise: 0,
          tenderedPaise: 0,
          customerId: null,
          mode: PaymentMode.cash,
        ),
      ),
      throwsMessage('A bill must have at least one item.'),
    );
    await expectEmptyLedger();
  });

  test('a missing customer rolls back the bill and sequence on FK failure', () async {
    await expectLater(
      saveCashBill(customerId: 999, tenderedPaise: 0),
      throwsMessage('FOREIGN KEY constraint failed'),
    );
    await expectEmptyLedger();
    expect((await saveCashBill()).billNumber, 'INV-1');
  });

  test('discount is clamped to subtotal and zero totals create no payment', () async {
    final bill = await db.createBillWithPayments(
      nowEpoch: testEpoch,
      items: [item('Rice', 1000)],
      discountPaise: 2000,
      note: '   ',
      shopNameOverride: ' ',
      ownerPhoneOverride: '',
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 0,
        tenderedPaise: 0,
        customerId: null,
        mode: PaymentMode.cash,
      ),
    );

    final row = await db.select(db.bills).getSingle();
    expect(row.subtotalPaise, 1000);
    expect(row.discountPaise, 1000);
    expect(row.totalPaise, 0);
    expect(bill.totalPaise, 0);
    expect(row.note, isNull);
    expect(row.shopNameOverride, isNull);
    expect(row.ownerPhoneOverride, isNull);
    expect(await db.select(db.payments).get(), isEmpty);
  });

  test('direct payment carries the customer and advance links to the source bill', () async {
    final customerId = await addCustomer(db, 'Customer');
    final bill = await saveCashBill(
      customerId: customerId,
      tenderedPaise: 1500,
      keepExcessAsAdvance: true,
    );

    final payments = await db.select(db.payments).get();
    expect(payments, hasLength(2));
    final direct = payments.singleWhere((row) => row.billId == bill.billId);
    expect(direct.customerId, customerId);
    expect(direct.sourceBillId, isNull);
    expect(direct.amountPaise, 1000);

    final advance = payments.singleWhere((row) => row.sourceBillId == bill.billId);
    expect(advance.billId, isNull);
    expect(advance.customerId, customerId);
    expect(advance.amountPaise, 500);
    expect(advance.note, 'Advance from INV-1');
  });

  for (final alsoVoidAdvance in [false, true]) {
    test('void bill with alsoVoidAdvance=$alsoVoidAdvance', () async {
      final customerId = await addCustomer(db, 'Customer');
      final bill = await saveCashBill(
        customerId: customerId,
        tenderedPaise: 1500,
        keepExcessAsAdvance: true,
      );

      final preview = await db.getVoidPreview(bill.billId);
      expect(preview.billNumber, bill.billNumber);
      expect(preview.isAlreadyVoid, isFalse);
      expect(preview.billPaymentsToReversePaise, 1000);
      expect(preview.linkedAdvancePaise, 500);

      expect(await db.voidBill(bill.billId, alsoVoidAdvance: alsoVoidAdvance), isTrue);
      expect(await db.voidBill(bill.billId, alsoVoidAdvance: true), isFalse);

      final after = await db.getVoidPreview(bill.billId);
      expect(after.isAlreadyVoid, isTrue);
      expect(after.billPaymentsToReversePaise, 0);
      expect(after.linkedAdvancePaise, alsoVoidAdvance ? 0 : 500);
      expect(await db.customerPending(customerId).getSingle(), alsoVoidAdvance ? 0 : -500);
    });
  }

  test('recording and voiding a khata payment updates pending', () async {
    final customerId = await addCustomer(db, 'Customer');
    await saveCashBill(customerId: customerId, tenderedPaise: 100);
    expect(await db.customerPending(customerId).getSingle(), 900);

    final billPayment = await db.select(db.payments).getSingle();
    expect(await db.voidKhataPayment(billPayment.id), isFalse);
    final paymentId = await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 300,
      mode: PaymentMode.bank,
      nowEpoch: testEpoch + 1,
      note: '  ',
    );
    expect(await db.customerPending(customerId).getSingle(), 600);
    final payment = await (db.select(db.payments)..where((p) => p.id.equals(paymentId)))
        .getSingle();
    expect(payment.billId, isNull);
    expect(payment.sourceBillId, isNull);
    expect(payment.customerId, customerId);
    expect(payment.mode, 'bank');
    expect(payment.paidAt, testEpoch + 1);
    expect(payment.note, isNull);

    expect(await db.voidKhataPayment(paymentId), isTrue);
    expect(await db.customerPending(customerId).getSingle(), 900);
    expect(await db.voidKhataPayment(paymentId), isFalse);
    expect(await db.voidKhataPayment(999), isFalse);
  });

  test('non-positive khata payments throw and create no rows', () async {
    final customerId = await addCustomer(db, 'Customer');
    for (final amountPaise in [0, -1]) {
      await expectLater(
        db.recordKhataPayment(
          customerId: customerId,
          amountPaise: amountPaise,
          mode: PaymentMode.cash,
          nowEpoch: testEpoch,
        ),
        throwsMessage('Must be positive'),
      );
    }
    expect(await db.select(db.payments).get(), isEmpty);
  });
}
