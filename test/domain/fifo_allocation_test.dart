import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/fifo_allocation.dart';

void main() {
  test('a direct cash payment stays with its own bill', () {
    const oldBill = BillFifoInput(1, 'INV-1', 10, 50000, 0);
    const cashBill = BillFifoInput(2, 'INV-2', 20, 20000, 20000);
    final summary = computeCustomerFifo(
      activeBills: [oldBill, cashBill],
      lumpSumPaidPaise: 0,
    );

    final newest = summary.billsNewestFirst.first;
    expect(newest.bill, cashBill);
    expect(newest.badge, BillPaymentBadge.paid);
    expect(newest.allocatedPaise, 20000);
    expect(newest.remainingDuePaise, 0);

    final oldest = summary.billsNewestFirst.last;
    expect(oldest.bill, oldBill);
    expect(oldest.badge, BillPaymentBadge.unpaid);
    expect(oldest.allocatedPaise, 0);
    expect(oldest.remainingDuePaise, 50000);
    expect(summary.totalPendingPaise, 50000);
    expect(summary.unallocatedAdvancePaise, 0);
  });

  test('Rs 300 across two unpaid Rs 200 bills leaves the oldest PAID and '
      'the newer PARTIAL with Rs 100 (10000 paise) remaining', () {
    const olderBill = BillFifoInput(1, 'INV-1', 10, 20000, 0);
    const newerBill = BillFifoInput(2, 'INV-2', 10, 20000, 0);
    final input = [newerBill, olderBill];
    final summary = computeCustomerFifo(
      activeBills: input,
      lumpSumPaidPaise: 30000,
    );

    expect(input, [newerBill, olderBill]);
    final newest = summary.billsNewestFirst.first;
    expect(newest.bill, newerBill);
    expect(newest.badge, BillPaymentBadge.partial);
    expect(newest.allocatedPaise, 10000);
    expect(newest.remainingDuePaise, 10000);

    final oldest = summary.billsNewestFirst.last;
    expect(oldest.bill, olderBill);
    expect(oldest.badge, BillPaymentBadge.paid);
    expect(oldest.allocatedPaise, 20000);
    expect(oldest.remainingDuePaise, 0);
    expect(summary.totalPendingPaise, 10000);
    expect(summary.unallocatedAdvancePaise, 0);
  });

  test('lump sum only fills the balance left after direct credit', () {
    final summary = computeCustomerFifo(
      activeBills: const [
        BillFifoInput(1, 'INV-1', 10, 20000, 10000),
        BillFifoInput(2, 'INV-2', 20, 20000, 0),
      ],
      lumpSumPaidPaise: 15000,
    );

    expect(summary.billsNewestFirst.first.allocatedPaise, 5000);
    expect(summary.billsNewestFirst.last.allocatedPaise, 20000);
    expect(summary.totalPendingPaise, 15000);
  });

  test('excess lump sum stays as an unallocated advance', () {
    final summary = computeCustomerFifo(
      activeBills: const [
        BillFifoInput(1, 'INV-1', 10, 20000, 10000),
        BillFifoInput(2, 'INV-2', 20, 20000, 0),
      ],
      lumpSumPaidPaise: 35000,
    );

    expect(
      summary.billsNewestFirst.map((status) => status.badge),
      [BillPaymentBadge.paid, BillPaymentBadge.paid],
    );
    expect(summary.totalPendingPaise, 0);
    expect(summary.unallocatedAdvancePaise, 5000);
  });

  test('clamps direct credit and treats negative lump sums as zero', () {
    final summary = computeCustomerFifo(
      activeBills: const [
        BillFifoInput(1, 'INV-1', 10, 1000, 1500),
        BillFifoInput(2, 'INV-2', 20, 750, -50),
      ],
      lumpSumPaidPaise: -100,
    );

    expect(summary.billsNewestFirst.last.allocatedPaise, 1000);
    expect(summary.billsNewestFirst.last.badge, BillPaymentBadge.paid);
    expect(summary.billsNewestFirst.first.allocatedPaise, 0);
    expect(summary.totalPendingPaise, 750);
    expect(summary.unallocatedAdvancePaise, 0);
  });

  test('net pending agrees with the ledger for valid direct and lump sums', () {
    const billSets = <List<BillFifoInput>>[
      [],
      [BillFifoInput(1, 'INV-1', 10, 500, 0)],
      [
        BillFifoInput(3, 'INV-3', 20, 100, 0),
        BillFifoInput(2, 'INV-2', 10, 200, 200),
        BillFifoInput(1, 'INV-1', 10, 500, 100),
        BillFifoInput(4, 'INV-4', 30, 0, 0),
      ],
    ];
    for (final bills in billSets) {
      final total = bills.fold<int>(0, (sum, bill) => sum + bill.totalPaise);
      final direct = bills.fold<int>(0, (sum, bill) => sum + bill.directPaidPaise);
      for (final lumpSum in <int>[0, 150, 500, 1000]) {
        final summary = computeCustomerFifo(
          activeBills: bills,
          lumpSumPaidPaise: lumpSum,
        );
        expect(
          summary.totalPendingPaise - summary.unallocatedAdvancePaise,
          total - direct - lumpSum,
          reason: '${bills.length} bills, lump sum $lumpSum',
        );
      }
    }
  });
}
