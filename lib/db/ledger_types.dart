import 'dart:typed_data';

typedef DatabaseSummary = ({
  int activeBillCount,
  int billCount,
  int customerCount,
  String sqliteVersion,
});

typedef CustomerRecord = ({
  int id,
  String? name,
  String? phone,
  String? notes,
  int createdAt,
});

String? billPrefixError(String input) {
  final prefix = input.trim();
  if (prefix.isEmpty || prefix.runes.length > 10 || RegExp(r'\s').hasMatch(prefix)) {
    return 'Use 1 to 10 characters without spaces.';
  }
  return null;
}

class ShopProfileView {
  const ShopProfileView({
    required this.shopName,
    required this.billPrefix,
    this.ownerName,
    this.ownerPhone,
    this.address,
    this.upiId,
    this.gstin,
    this.logoBytes,
  });

  final String shopName;
  final String billPrefix;
  final String? ownerName;
  final String? ownerPhone;
  final String? address;
  final String? upiId;
  final String? gstin;
  final Uint8List? logoBytes;
}

class CatalogEntry {
  const CatalogEntry({
    required this.id,
    required this.name,
    required this.pricePaise,
    required this.active,
    this.unit,
  });

  final int id;
  final String name;
  final int pricePaise;
  final bool active;
  final String? unit;
}

class BillItemInput {
  const BillItemInput({
    this.catalogItemId,
    required this.name,
    this.qty = 1.0,
    this.unit,
    required this.unitPricePaise,
  });

  final int? catalogItemId;
  final String name;
  final double qty;
  final String? unit;
  final int unitPricePaise;

  int get lineTotalPaise => (qty * unitPricePaise).round();
}

class CreatedBillResult {
  const CreatedBillResult(this.billId, this.billNumber, this.totalPaise);

  final int billId;
  final String billNumber;
  final int totalPaise;
}

class VoidPreview {
  const VoidPreview(
    this.billNumber,
    this.isAlreadyVoid,
    this.billPaymentsToReversePaise,
    this.linkedAdvancePaise,
  );

  final String billNumber;
  final bool isAlreadyVoid;
  final int billPaymentsToReversePaise;
  final int linkedAdvancePaise;
}

class CustomerPaymentRow {
  const CustomerPaymentRow({
    required this.paymentId,
    required this.amountPaise,
    required this.mode,
    required this.status,
    this.note,
    required this.paidAt,
    this.billId,
    this.sourceBillId,
    this.billNumber,
    this.sourceBillNumber,
  });

  final int paymentId;
  final int amountPaise;
  final String mode;
  final String status;
  final String? note;
  final int paidAt;
  final int? billId;
  final int? sourceBillId;
  final String? billNumber;
  final String? sourceBillNumber;
}

class DailyReportSummary {
  const DailyReportSummary({
    required this.billCount,
    required this.totalSalesPaise,
    required this.cashCollectedPaise,
    required this.upiCollectedPaise,
    required this.bankCollectedPaise,
    required this.otherCollectedPaise,
    required this.totalCollectedPaise,
    required this.newUdhaarPaise,
  });

  final int billCount;
  final int totalSalesPaise;
  final int cashCollectedPaise;
  final int upiCollectedPaise;
  final int bankCollectedPaise;
  final int otherCollectedPaise;
  final int totalCollectedPaise;
  final int newUdhaarPaise;
}
