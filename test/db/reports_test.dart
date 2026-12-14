import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/db/ledger_types.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/domain/fifo_allocation.dart';
import 'package:shopbill/domain/query_helpers.dart';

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

  Future<CreatedBillResult> saveBill({
    required List<BillItemInput> items,
    required int tenderedPaise,
    int? customerId,
    int nowEpoch = testEpoch,
  }) {
    final total = items.fold<int>(0, (sum, line) => sum + line.lineTotalPaise);
    return db.createBillWithPayments(
      nowEpoch: nowEpoch,
      items: items,
      customerId: customerId,
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: total,
        tenderedPaise: tenderedPaise,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );
  }

  test('dailySummary splits collections and freezes new udhaar at day end', () async {
    const dayStart = 1700000000;
    const dayEnd = dayStart + 86400;
    final customerId = await addCustomer(db, 'Customer');
    final bill = await saveBill(
      items: [item('Rice', 100000)],
      tenderedPaise: 0,
      customerId: customerId,
      nowEpoch: dayStart + 3600,
    );

    for (final payment in [
      (mode: PaymentMode.cash, amount: 20000, time: dayStart + 3700),
      (mode: PaymentMode.bank, amount: 30000, time: dayStart + 3800),
      (mode: PaymentMode.other, amount: 10000, time: dayStart + 3900),
      (mode: PaymentMode.upi, amount: 25000, time: dayEnd + 3600),
    ]) {
      await insertPayment(
        db,
        billId: bill.billId,
        customerId: customerId,
        amountPaise: payment.amount,
        mode: payment.mode,
        paidAt: payment.time,
      );
    }

    final day1 = await db.dailySummary(dayStart, dayEnd).getSingle();
    expect(day1.billCount, 1);
    expect(day1.totalSalesPaise, 100000);
    expect(day1.cashCollectedPaise, 20000);
    expect(day1.upiCollectedPaise, 0);
    expect(day1.bankCollectedPaise, 30000);
    expect(day1.otherCollectedPaise, 10000);
    expect(day1.totalCollectedPaise, 60000);
    expect(day1.newUdhaarPaise, 40000);

    final day2 = await db.dailySummary(dayEnd, dayEnd + 86400).getSingle();
    expect(day2.billCount, 0);
    expect(day2.totalSalesPaise, 0);
    expect(day2.cashCollectedPaise, 0);
    expect(day2.upiCollectedPaise, 25000);
    expect(day2.bankCollectedPaise, 0);
    expect(day2.otherCollectedPaise, 0);
    expect(day2.totalCollectedPaise, 25000);
    expect(day2.newUdhaarPaise, 0);

    expect(await db.voidBill(bill.billId), isTrue);
    final day1AfterVoid = await db.dailySummary(dayStart, dayEnd).getSingle();
    expect(day1AfterVoid.billCount, 0);
    expect(day1AfterVoid.totalSalesPaise, 0);
    expect(day1AfterVoid.totalCollectedPaise, 0);
    expect(day1AfterVoid.newUdhaarPaise, 0);
  });

  test('FIFO report inputs produce the same net balance as customerPending', () async {
    final customerId = await addCustomer(db, 'Customer');
    final oldBill = await saveBill(
      items: [item('Rice', 50000)],
      tenderedPaise: 0,
      customerId: customerId,
    );
    final newBill = await saveBill(
      items: [item('Oil', 20000)],
      tenderedPaise: 20000,
      customerId: customerId,
      nowEpoch: testEpoch + 10,
    );
    final voided = await saveBill(
      items: [item('Tea', 30000)],
      tenderedPaise: 0,
      customerId: customerId,
      nowEpoch: testEpoch + 20,
    );
    expect(await db.voidBill(voided.billId), isTrue);

    final voidedPayment = await db.recordKhataPayment(
      customerId: customerId,
      amountPaise: 7000,
      mode: PaymentMode.cash,
      nowEpoch: testEpoch + 30,
    );
    expect(await db.voidKhataPayment(voidedPayment), isTrue);

    for (final entry in [
      (payment: 30000, pending: 20000, advance: 0, badge: BillPaymentBadge.partial),
      (payment: 25000, pending: 0, advance: 5000, badge: BillPaymentBadge.paid),
    ]) {
      await db.recordKhataPayment(
        customerId: customerId,
        amountPaise: entry.payment,
        mode: PaymentMode.upi,
        nowEpoch: testEpoch + 40,
      );

      final rows = await db.customerBillsForFifo(customerId).get();
      final lumpSum = await db.customerLumpSumPaid(customerId).getSingle();
      final netPending = await db.customerPending(customerId).getSingle();
      final summary = computeCustomerFifo(
        activeBills: [
          for (final row in rows)
            BillFifoInput(
              row.billId,
              row.billNumber,
              row.createdAt,
              row.totalPaise,
              row.directPaidPaise,
            ),
        ],
        lumpSumPaidPaise: lumpSum,
      );

      expect(rows.map((row) => row.billId), [oldBill.billId, newBill.billId]);
      expect(summary.billsNewestFirst.first.bill.billId, newBill.billId);
      expect(summary.billsNewestFirst.first.badge, BillPaymentBadge.paid);
      expect(summary.billsNewestFirst.last.badge, entry.badge);
      expect(summary.totalPendingPaise, entry.pending);
      expect(summary.unallocatedAdvancePaise, entry.advance);
      expect(lumpSum, 50000 - entry.pending + entry.advance);
      expect(netPending, entry.pending - entry.advance);
      expect(summary.totalPendingPaise - summary.unallocatedAdvancePaise, netPending);
    }
  });

  test('autoSuggestItems prefers catalog and uses the latest manual price', () async {
    await db.into(db.catalogItems).insert(
      CatalogItemsCompanion.insert(
        name: 'Sugar',
        defaultPricePaise: 5000,
        createdAt: testEpoch,
      ),
    );
    await saveBill(
      items: [item('sugar', 5500), item('Sugar candy', 7000)],
      tenderedPaise: 12500,
    );
    await saveBill(
      items: [item('SUGAR', 6000), item('sugar candy', 8000)],
      tenderedPaise: 14000,
      nowEpoch: testEpoch + 1,
    );
    final voided = await saveBill(
      items: [item('Sugar candy', 9000), item('Sugar syrup', 2500)],
      tenderedPaise: 11500,
      nowEpoch: testEpoch + 2,
    );
    expect(await db.voidBill(voided.billId), isTrue);

    final results = await db.autoSuggestItems(escapeLikePrefix(' sug ')).get();
    expect(results, hasLength(2));
    expect(results.map((row) => row.name), ['Sugar', 'sugar candy']);
    expect(results.map((row) => row.source), ['catalog', 'history']);
    expect(results.map((row) => row.unitPricePaise), [5000, 8000]);
  });

  test('autoSuggestItems treats percent and underscore as literal prefix characters', () async {
    await db.into(db.catalogItems).insert(
      CatalogItemsCompanion.insert(
        name: 'A%_catalog',
        defaultPricePaise: 100,
        createdAt: testEpoch,
      ),
    );
    await saveBill(
      items: [item('A%_history', 150), item('ABC_history', 200), item('A%Xhistory', 250)],
      tenderedPaise: 600,
    );

    final results = await db.autoSuggestItems(escapeLikePrefix('A%_')).get();
    expect(results.map((row) => row.name), ['A%_catalog', 'A%_history']);
  });

  test('autoSuggestItems returns at most eight matches', () async {
    await saveBill(
      items: [for (int i = 0; i < 10; i++) item('Tea $i', 100)],
      tenderedPaise: 1000,
    );

    final results = await db.autoSuggestItems(escapeLikePrefix('Tea')).get();
    expect(results.map((row) => row.name), [for (int i = 0; i < 8; i++) 'Tea $i']);
  });
}
