import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/domain/fifo_allocation.dart';
import 'package:shopbill/services/receipt_data.dart';

import '../db/test_helpers.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = openTestDatabase();
    await seedShop(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('khata payment settles udhaar bill in loadReceiptData and FIFO map', () async {
    final customerId = await addCustomer(db, 'Asha');
    final bill = await db.createBillWithPayments(
      nowEpoch: testEpoch,
      customerId: customerId,
      items: [item('Rice', 10000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 10000,
        tenderedPaise: 0,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );
    await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 10000,
      mode: PaymentMode.upi,
      nowEpoch: testEpoch + 60,
    );

    final receipt = await loadReceiptData(
      db,
      bill.billId,
      nowEpoch: testEpoch + 120,
    );
    expect(receipt.paidPaise, 10000);
    expect(receipt.duePaise, 0);

    final statuses = await db.computeFifoStatusesForCustomers([
      customerId,
      customerId,
    ]);
    expect(statuses[bill.billId]?.badge, BillPaymentBadge.paid);
    expect(statuses[bill.billId]?.remainingDuePaise, 0);
  });

  test('pre-existing partial advance reduces duePaise on a new bill', () async {
    final customerId = await addCustomer(db, 'Ramesh');
    await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 4000,
      mode: PaymentMode.cash,
      nowEpoch: testEpoch - 60,
    );
    final bill = await db.createBillWithPayments(
      nowEpoch: testEpoch,
      customerId: customerId,
      items: [item('Oil', 10000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 10000,
        tenderedPaise: 0,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );

    final receipt = await loadReceiptData(
      db,
      bill.billId,
      nowEpoch: testEpoch + 10,
    );
    expect(receipt.paidPaise, 4000);
    expect(receipt.duePaise, 6000);

    final statuses = await db.computeFifoStatusesForCustomer(customerId);
    expect(statuses[bill.billId]?.badge, BillPaymentBadge.partial);
    expect(statuses[bill.billId]?.allocatedPaise, 4000);
  });

  test('walk-in and void bills retain direct payment and zero due rules', () async {
    final customerId = await addCustomer(db, 'Meena');
    final walkIn = await db.createBillWithPayments(
      nowEpoch: testEpoch,
      items: [item('Tea', 5000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 5000,
        tenderedPaise: 5000,
        customerId: null,
        mode: PaymentMode.cash,
      ),
    );
    final voided = await db.createBillWithPayments(
      nowEpoch: testEpoch + 5,
      customerId: customerId,
      items: [item('Salt', 2000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 2000,
        tenderedPaise: 0,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );
    expect(await db.voidBill(voided.billId), isTrue);

    final walkInReceipt = await loadReceiptData(db, walkIn.billId, nowEpoch: testEpoch);
    expect(walkInReceipt.paidPaise, 5000);
    expect(walkInReceipt.duePaise, 0);

    final voidReceipt = await loadReceiptData(db, voided.billId, nowEpoch: testEpoch);
    expect(voidReceipt.paidPaise, 0);
    expect(voidReceipt.duePaise, 0);
  });
}
