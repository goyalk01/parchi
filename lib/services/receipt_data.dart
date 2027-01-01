import 'dart:typed_data' as typed;

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../features/shared/payment_labels.dart';

class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.qty,
    required this.unitPricePaise,
    required this.lineTotalPaise,
    this.unit,
    this.catalogItemId,
  });

  final String name;
  final double qty;
  final int unitPricePaise;
  final int lineTotalPaise;
  final String? unit;
  final int? catalogItemId;
}

class ReceiptData {
  ReceiptData({
    required this.shopName,
    this.ownerPhone,
    this.address,
    this.gstin,
    this.upiId,
    typed.Uint8List? logoBytes,
    required this.billId,
    required this.billNumber,
    required this.createdAt,
    required this.asOfEpoch,
    required this.status,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    this.note,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.visitNumber,
    required List<ReceiptLine> lines,
    required this.paidPaise,
    this.paymentModeLabel,
  }) : lines = List<ReceiptLine>.unmodifiable(lines),
       logoBytes = logoBytes == null
           ? null
           : typed.Uint8List.fromList(logoBytes).asUnmodifiableView();

  final String shopName;
  final String? ownerPhone;
  final String? address;
  final String? gstin;
  final String? upiId;
  final typed.Uint8List? logoBytes;
  final int billId;
  final String billNumber;
  final int createdAt;
  final int asOfEpoch;
  final String status;
  final int subtotalPaise;
  final int discountPaise;
  final int totalPaise;
  final String? note;
  final int? customerId;
  final String? customerName;
  final String? customerPhone;
  final int? visitNumber;
  final List<ReceiptLine> lines;
  final int paidPaise;
  final String? paymentModeLabel;

  int get duePaise => status == 'active' ? totalPaise - paidPaise : 0;
}

String? _nonBlank(String? value) =>
    value == null || value.trim().isEmpty ? null : value.trim();

Future<ReceiptData> loadReceiptData(
  AppDatabase db,
  int billId, {
  required int nowEpoch,
}) {
  // Read one snapshot, including the direct payments and visit count.
  return db.transaction(() async {
    final bill = await (db.select(db.bills)..where((b) => b.id.equals(billId)))
        .getSingle();
    final shop = await (db.select(db.shopProfile)..where((s) => s.id.equals(1)))
        .getSingle();
    final items = await (db.select(db.billItems)
          ..where((i) => i.billId.equals(billId))
          ..orderBy([(i) => OrderingTerm.asc(i.id)]))
        .get();
    final payments = await (db.select(db.payments)
          ..where((p) => p.billId.equals(billId) & p.status.equals('active'))
          ..orderBy([(p) => OrderingTerm.asc(p.id)]))
        .get();

    final customerId = bill.customerId;
    String? customerName;
    String? customerPhone;
    int? visitNumber;
    if (customerId != null) {
      final customer = await (db.select(db.customers)
            ..where((c) => c.id.equals(customerId)))
          .getSingle();
      customerName = customer.name;
      customerPhone = customer.phone;
      final visits = db.bills.id.count();
      final query = db.selectOnly(db.bills)
        ..addColumns([visits])
        ..where(
          db.bills.customerId.equals(customerId) &
              db.bills.status.equals('active') &
              db.bills.createdAt.isSmallerOrEqualValue(bill.createdAt),
        );
      visitNumber = (await query.getSingle()).read(visits);
    }

    var paid = 0;
    final modes = <String>{};
    for (final payment in payments) {
      paid += payment.amountPaise;
      modes.add(paymentModeLabel(payment.mode));
    }
    if (bill.status == 'active' && customerId != null) {
      final statuses = await db.computeFifoStatusesForCustomer(customerId);
      final fifo = statuses[billId];
      if (fifo != null) paid = fifo.allocatedPaise;
    }
    return ReceiptData(
      shopName: _nonBlank(bill.shopNameOverride) ?? shop.shopName,
      ownerPhone: _nonBlank(bill.ownerPhoneOverride) ?? shop.ownerPhone,
      address: shop.address,
      gstin: shop.gstin,
      logoBytes: shop.logoBytes,
      upiId: shop.upiId,
      billId: billId,
      billNumber: bill.billNumber,
      createdAt: bill.createdAt,
      asOfEpoch: nowEpoch,
      status: bill.status,
      subtotalPaise: bill.subtotalPaise,
      discountPaise: bill.discountPaise,
      totalPaise: bill.totalPaise,
      note: bill.note,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      visitNumber: visitNumber,
      lines: [
        for (final item in items)
          ReceiptLine(
            name: item.itemName,
            qty: item.qty,
            unit: item.unit,
            unitPricePaise: item.unitPricePaise,
            lineTotalPaise: item.lineTotalPaise,
            catalogItemId: item.catalogItemId,
          ),
      ],
      paidPaise: paid,
      paymentModeLabel: modes.isEmpty ? null : modes.join(' + '),
    );
  });
}
