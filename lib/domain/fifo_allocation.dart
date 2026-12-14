import 'dart:math' show max, min;

enum BillPaymentBadge { paid, partial, unpaid }

class BillFifoInput {
  const BillFifoInput(
    this.billId,
    this.billNumber,
    this.createdAt,
    this.totalPaise,
    this.directPaidPaise,
  );

  final int billId;
  final String billNumber;
  final int createdAt;
  final int totalPaise;
  final int directPaidPaise;
}

class BillFifoStatus {
  const BillFifoStatus(
    this.bill,
    this.allocatedPaise,
    this.remainingDuePaise,
    this.badge,
  );

  final BillFifoInput bill;
  final int allocatedPaise;
  final int remainingDuePaise;
  final BillPaymentBadge badge;
}

class CustomerFifoSummary {
  const CustomerFifoSummary(
    this.billsNewestFirst,
    this.totalPendingPaise,
    this.unallocatedAdvancePaise,
  );

  final List<BillFifoStatus> billsNewestFirst;
  final int totalPendingPaise;
  final int unallocatedAdvancePaise;
}

CustomerFifoSummary computeCustomerFifo({
  required List<BillFifoInput> activeBills,
  required int lumpSumPaidPaise,
}) {
  final bills = List<BillFifoInput>.of(activeBills)
    ..sort((a, b) {
      final dateOrder = a.createdAt.compareTo(b.createdAt);
      return dateOrder == 0 ? a.billId.compareTo(b.billId) : dateOrder;
    });

  final directCredits = <int>[
    for (final bill in bills) min(max(bill.directPaidPaise, 0), bill.totalPaise),
  ];

  final statuses = <BillFifoStatus>[];
  int remainingPool = max(lumpSumPaidPaise, 0);
  int totalPending = 0;
  for (int i = 0; i < bills.length; i++) {
    final bill = bills[i];
    final directCredit = directCredits[i];
    final lumpSumCredit = min(remainingPool, bill.totalPaise - directCredit);
    remainingPool -= lumpSumCredit;

    final allocated = directCredit + lumpSumCredit;
    final due = bill.totalPaise - allocated;
    totalPending += due;
    BillPaymentBadge badge = BillPaymentBadge.unpaid;
    if (due == 0) {
      badge = BillPaymentBadge.paid;
    } else if (allocated > 0) {
      badge = BillPaymentBadge.partial;
    }
    statuses.add(BillFifoStatus(bill, allocated, due, badge));
  }

  return CustomerFifoSummary(
    List<BillFifoStatus>.unmodifiable(statuses.reversed),
    totalPending,
    remainingPool,
  );
}
