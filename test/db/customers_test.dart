import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';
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

  test('watchCustomerPayments orders newest first, keeps void rows, and joins bill numbers', () async {
    final customerId = await addCustomer(db, 'Asha');
    final bill = await db.createBillWithPayments(
      nowEpoch: testEpoch,
      customerId: customerId,
      items: [item('Rice', 10000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 10000,
        tenderedPaise: 12000,
        customerId: customerId,
        mode: PaymentMode.cash,
        keepExcessAsAdvance: true,
      ),
    );
    final khataId = await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 3000,
      mode: PaymentMode.upi,
      nowEpoch: testEpoch + 10,
      note: 'Settlement',
    );
    final voidedKhataId = await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 1000,
      mode: PaymentMode.bank,
      nowEpoch: testEpoch + 10,
    );
    expect(await db.voidKhataPayment(voidedKhataId), isTrue);

    final rows = await db.watchCustomerPayments(customerId).first;
    expect(rows, hasLength(4));
    // Same paidAt ties break by id DESC; bill payment and advance share testEpoch.
    expect(rows[0].paymentId, voidedKhataId);
    expect(rows[0].status, 'void');
    expect(rows[0].billId, isNull);
    expect(rows[0].sourceBillId, isNull);
    expect(rows[0].billNumber, isNull);
    expect(rows[0].sourceBillNumber, isNull);

    expect(rows[1].paymentId, khataId);
    expect(rows[1].status, 'active');
    expect(rows[1].mode, 'upi');
    expect(rows[1].note, 'Settlement');
    expect(rows[1].billNumber, isNull);
    expect(rows[1].sourceBillNumber, isNull);

    expect(rows[2].sourceBillId, bill.billId);
    expect(rows[2].billId, isNull);
    expect(rows[2].billNumber, isNull);
    expect(rows[2].sourceBillNumber, bill.billNumber);

    expect(rows[3].billId, bill.billId);
    expect(rows[3].sourceBillId, isNull);
    expect(rows[3].billNumber, bill.billNumber);
    expect(rows[3].sourceBillNumber, isNull);
  });

  test('updateCustomer trims values, stores blanks as null, and enforces unique phone', () async {
    final firstId = await addCustomer(db, 'Asha', phone: '9876543210');
    final secondId = await addCustomer(db, 'Ramesh', phone: '9123456789');

    await db.updateCustomer(
      id: firstId,
      name: '  Asha Devi  ',
      phone: ' 9876543210 ',
      notes: '   ',
    );
    final updated = await db.watchCustomerById(firstId).first;
    expect(updated, isNotNull);
    expect(updated!.name, 'Asha Devi');
    expect(updated.phone, '9876543210');
    expect(updated.notes, isNull);

    await db.updateCustomer(
      id: firstId,
      name: 'Asha Devi',
      phone: '  ',
      notes: '  Regular  ',
    );
    final clearedPhone = await db.watchCustomerById(firstId).first;
    expect(clearedPhone!.phone, isNull);
    expect(clearedPhone.notes, 'Regular');

    await expectLater(
      db.updateCustomer(id: firstId, name: 'Asha Devi', phone: '9123456789'),
      throwsMessage('UNIQUE constraint failed'),
    );
    expect(
      await db.findCustomerDisplayNameByPhone('9123456789', excludeCustomerId: firstId),
      'Ramesh',
    );
    expect(
      await db.findCustomerDisplayNameByPhone('9123456789', excludeCustomerId: secondId),
      isNull,
    );

    await expectLater(
      db.updateCustomer(id: firstId, name: '  ', phone: ''),
      throwsMessage('CHECK constraint failed'),
    );
    expect(await db.watchCustomerById(999).first, isNull);
  });

  test('customerKhata reflects bills, khata payments, and voided bills', () async {
    final customerId = await db.into(db.customers).insert(
      CustomersCompanion.insert(
        phone: const Value('9988776655'),
        createdAt: testEpoch,
      ),
    );
    await db.createBillWithPayments(
      nowEpoch: testEpoch,
      customerId: customerId,
      items: [item('Sugar', 50000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 50000,
        tenderedPaise: 0,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );
    final second = await db.createBillWithPayments(
      nowEpoch: testEpoch + 10,
      customerId: customerId,
      items: [item('Tea', 20000)],
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 20000,
        tenderedPaise: 0,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );
    await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 15000,
      mode: PaymentMode.cash,
      nowEpoch: testEpoch + 20,
    );

    final beforeVoid = await db.customerKhata().getSingle();
    expect(beforeVoid.displayName, '9988776655');
    expect(beforeVoid.visitCount, 2);
    expect(beforeVoid.lastVisitAt, testEpoch + 10);
    expect(beforeVoid.totalBilledPaise, 70000);
    expect(beforeVoid.totalPaidPaise, 15000);
    expect(beforeVoid.pendingPaise, 55000);

    expect(await db.voidBill(second.billId), isTrue);
    final afterVoid = await db.customerKhata().getSingle();
    expect(afterVoid.visitCount, 1);
    expect(afterVoid.lastVisitAt, testEpoch);
    expect(afterVoid.totalBilledPaise, 50000);
    expect(afterVoid.totalPaidPaise, 15000);
    expect(afterVoid.pendingPaise, 35000);
  });
}
