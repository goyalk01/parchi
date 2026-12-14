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
