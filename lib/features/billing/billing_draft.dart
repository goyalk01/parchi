import 'dart:collection' show UnmodifiableListView;

import '../../db/ledger_types.dart';
import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';

class DraftLine {
  const DraftLine({
    required this.name,
    required this.unitPricePaise,
    this.qty = 1.0,
    this.unit,
    this.catalogItemId,
  });

  final String name;
  final int unitPricePaise;
  final double qty;
  final String? unit;
  final int? catalogItemId;

  int get lineTotalPaise => (qty * unitPricePaise).round();

  BillItemInput toBillItemInput() => BillItemInput(
    name: name,
    unitPricePaise: unitPricePaise,
    qty: qty,
    unit: unit,
    catalogItemId: catalogItemId,
  );
}

enum PaymentSelection { cashFull, upiFull, partPay, udhaar }

enum SaveAction {
  blockedEmpty,
  blockedCashShort,
  requireCustomer,
  showUpiConfirmSheet,
  saveDirectly,
}

class BillingDraft {
  /// Pass a constant or unmodifiable list. Use copyWith to snapshot a mutable list.
  const BillingDraft({
    List<DraftLine> lines = const [],
    this.customerId,
    this.discountType = DiscountType.flat,
    this.discountValue = 0,
    this.note,
    this.selection = PaymentSelection.cashFull,
    this.partPayMode = PaymentMode.cash,
    this.customTenderedPaise,
    this.keepExcessAsAdvance = false,
  }) : _lines = lines;

  final List<DraftLine> _lines;
  List<DraftLine> get lines => UnmodifiableListView(_lines);

  final int? customerId;
  final DiscountType discountType;
  final int discountValue;
  final String? note;
  final PaymentSelection selection;
  final PaymentMode partPayMode;
  final int? customTenderedPaise;
  final bool keepExcessAsAdvance;

  // An omitted argument preserves the field. Explicit null clears it.
  static const _unchanged = Object();

  BillingDraft copyWith({
    List<DraftLine>? lines,
    Object? customerId = _unchanged,
    DiscountType? discountType,
    int? discountValue,
    Object? note = _unchanged,
    PaymentSelection? selection,
    PaymentMode? partPayMode,
    Object? customTenderedPaise = _unchanged,
    bool? keepExcessAsAdvance,
  }) {
    return BillingDraft(
      lines: List<DraftLine>.unmodifiable(lines ?? _lines),
      customerId: identical(customerId, _unchanged)
          ? this.customerId
          : customerId as int?,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      note: identical(note, _unchanged) ? this.note : note as String?,
      selection: selection ?? this.selection,
      partPayMode: partPayMode ?? this.partPayMode,
      customTenderedPaise: identical(customTenderedPaise, _unchanged)
          ? this.customTenderedPaise
          : customTenderedPaise as int?,
      keepExcessAsAdvance: keepExcessAsAdvance ?? this.keepExcessAsAdvance,
    );
  }

  int get subtotalPaise =>
      _lines.fold<int>(0, (sum, line) => sum + line.lineTotalPaise);

  int get discountPaise => computeDiscountPaise(
    subtotalPaise: subtotalPaise,
    type: discountType,
    value: discountValue,
  );

  int get totalPaise => subtotalPaise - discountPaise;

  PaymentMode get activeMode => switch (selection) {
    PaymentSelection.cashFull || PaymentSelection.udhaar => PaymentMode.cash,
    PaymentSelection.upiFull => PaymentMode.upi,
    PaymentSelection.partPay => partPayMode,
  };

  int get tenderedPaise => switch (selection) {
    PaymentSelection.cashFull => customTenderedPaise ?? totalPaise,
    PaymentSelection.upiFull => totalPaise,
    PaymentSelection.partPay => customTenderedPaise ?? 0,
    PaymentSelection.udhaar => 0,
  };

  CheckoutPaymentPlan get plan => CheckoutPaymentPlan.compute(
    billTotalPaise: totalPaise,
    tenderedPaise: tenderedPaise,
    customerId: customerId,
    mode: activeMode,
    keepExcessAsAdvance: keepExcessAsAdvance,
  );

  bool get isCashFullShort =>
      selection == PaymentSelection.cashFull &&
      customTenderedPaise != null &&
      tenderedPaise < totalPaise;

  int get cashShortByPaise => isCashFullShort ? totalPaise - tenderedPaise : 0;

  int get upiPayablePaise =>
      activeMode == PaymentMode.upi ? plan.billPaymentPaise : 0;

  bool get canShowAdvanceChip => plan.canOfferAdvance;

  SaveAction get nextSaveAction {
    if (_lines.isEmpty) return SaveAction.blockedEmpty;
    if (isCashFullShort) return SaveAction.blockedCashShort;
    if (plan.udhaarPaise > 0 && customerId == null) {
      return SaveAction.requireCustomer;
    }
    if (upiPayablePaise > 0) return SaveAction.showUpiConfirmSheet;
    return SaveAction.saveDirectly;
  }

  bool needsLargeAmountConfirm({int thresholdPaise = 5000000}) =>
      totalPaise >= thresholdPaise;

  BillingDraft addLine(DraftLine line) =>
      copyWith(lines: [..._lines, line], keepExcessAsAdvance: false);

  BillingDraft removeLineAt(int index) {
    final updated = List<DraftLine>.of(_lines)..removeAt(index);
    return copyWith(lines: updated, keepExcessAsAdvance: false);
  }

  BillingDraft setLineQty(int index, double qty) {
    if (!qty.isFinite || qty <= 0) {
      throw ArgumentError.value(qty, 'qty', 'Must be finite and positive');
    }
    return _replaceLine(index, qty: qty, unit: _lines[index].unit);
  }

  BillingDraft setLineUnit(int index, String? unit) =>
      _replaceLine(index, qty: _lines[index].qty, unit: unit);

  BillingDraft markLineSavedToCatalog(int index, int catalogItemId) =>
      _replaceLine(
        index,
        qty: _lines[index].qty,
        unit: _lines[index].unit,
        catalogItemId: catalogItemId,
      );

  BillingDraft _replaceLine(
    int index, {
    required double qty,
    required String? unit,
    int? catalogItemId,
  }) {
    final line = _lines[index];
    final updated = List<DraftLine>.of(_lines);
    updated[index] = DraftLine(
      name: line.name,
      unitPricePaise: line.unitPricePaise,
      qty: qty,
      unit: unit,
      catalogItemId: catalogItemId ?? line.catalogItemId,
    );
    return copyWith(lines: updated, keepExcessAsAdvance: false);
  }

  BillingDraft setCustomer(int? id) =>
      copyWith(customerId: id, keepExcessAsAdvance: false);

  BillingDraft setDiscount(DiscountType type, int value) => copyWith(
    discountType: type,
    discountValue: value,
    keepExcessAsAdvance: false,
  );

  BillingDraft setNote(String? note) => copyWith(note: note);

  BillingDraft setSelection(
    PaymentSelection selection, {
    PaymentMode? partPayMode,
  }) => copyWith(
    selection: selection,
    partPayMode: partPayMode,
    customTenderedPaise: null,
    keepExcessAsAdvance: false,
  );

  BillingDraft setCustomTendered(int? paise) =>
      copyWith(customTenderedPaise: paise);

  BillingDraft setKeepExcessAsAdvance(bool keep) =>
      copyWith(keepExcessAsAdvance: keep);

  BillingDraft switchShortCashToPartPay() {
    if (!isCashFullShort) {
      throw StateError('Switching to part pay requires a cash shortfall.');
    }
    return copyWith(
      selection: PaymentSelection.partPay,
      partPayMode: PaymentMode.cash,
      keepExcessAsAdvance: false,
    );
  }
}
