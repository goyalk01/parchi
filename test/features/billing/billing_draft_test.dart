import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/domain/money.dart';
import 'package:shopbill/features/billing/billing_draft.dart';

void main() {
  const rice = DraftLine(
    name: 'Rice',
    unitPricePaise: 10000,
    unit: 'kg',
    catalogItemId: 7,
  );
  const draft = BillingDraft(lines: [rice]);

  test('rounds each fractional quantity before adding line totals', () {
    const half = DraftLine(name: 'Tea', unitPricePaise: 101, qty: 0.5);
    const extra = DraftLine(name: 'Oil', unitPricePaise: 102, qty: 1.25);
    final bill = draft.addLine(half).addLine(extra);
    expect(half.lineTotalPaise, 51);
    expect(extra.lineTotalPaise, 128);
    expect(bill.subtotalPaise, 10179);
    expect(bill.totalPaise, 10179);
    expect(draft.lines, [rice]);
  });

  test('quantity edits preserve ledger fields and reject invalid quantities', () {
    final changed = draft.setLineQty(0, 1.25);
    final item = changed.lines.single.toBillItemInput();
    expect(item.name, 'Rice');
    expect(item.unitPricePaise, 10000);
    expect(item.qty, 1.25);
    expect(item.unit, 'kg');
    expect(item.catalogItemId, 7);
    expect(item.lineTotalPaise, 12500);
    expect(changed.totalPaise, item.lineTotalPaise);
    for (final qty in [0.0, -1.0, double.nan, double.infinity]) {
      expect(() => draft.setLineQty(0, qty), throwsArgumentError);
    }
    expect(draft.lines.single.qty, 1.0);
  });

  test('clamps flat discounts and computes percent discounts in basis points', () {
    final free = draft.setDiscount(DiscountType.flat, 11000);
    expect(free.discountPaise, 10000);
    expect(free.totalPaise, 0);
    expect(free.nextSaveAction, SaveAction.saveDirectly);
    final percent = draft.setDiscount(DiscountType.percent, 550);
    expect(percent.discountPaise, 550);
    expect(percent.totalPaise, 9450);
    expect(percent.plan.billPaymentPaise, 9450);
    expect(draft.discountPaise, 0);
  });

  test('empty bills are blocked and exact cash saves directly', () {
    expect(const BillingDraft().nextSaveAction, SaveAction.blockedEmpty);
    expect(draft.activeMode, PaymentMode.cash);
    expect(draft.tenderedPaise, 10000);
    expect(draft.nextSaveAction, SaveAction.saveDirectly);
    expect(draft.setCustomTendered(10000).nextSaveAction, SaveAction.saveDirectly);
    expect(draft.cashShortByPaise, 0);
    expect(draft.upiPayablePaise, 0);
    expect(draft.switchShortCashToPartPay, throwsStateError);
  });

  test('cash shortage blocks saving until explicitly switched to part pay', () {
    final short = draft.copyWith(
      customTenderedPaise: 6000,
      partPayMode: PaymentMode.upi,
      keepExcessAsAdvance: true,
    );
    expect(short.isCashFullShort, isTrue);
    expect(short.cashShortByPaise, 4000);
    expect(short.nextSaveAction, SaveAction.blockedCashShort);
    expect(short.setCustomer(1).nextSaveAction, SaveAction.blockedCashShort);

    final partial = short.switchShortCashToPartPay();
    expect(partial.selection, PaymentSelection.partPay);
    expect(partial.partPayMode, PaymentMode.cash);
    expect(partial.customTenderedPaise, 6000);
    expect(partial.keepExcessAsAdvance, isFalse);
    expect(partial.cashShortByPaise, 0);
    expect(partial.plan.udhaarPaise, 4000);
    expect(partial.nextSaveAction, SaveAction.requireCustomer);
    expect(partial.setCustomer(1).nextSaveAction, SaveAction.saveDirectly);
    expect(partial.switchShortCashToPartPay, throwsStateError);
    expect(short.selection, PaymentSelection.cashFull);
    expect(short.partPayMode, PaymentMode.upi);
    expect(short.keepExcessAsAdvance, isTrue);
    expect(short.customTenderedPaise, 6000);
  });

  test('udhaar ignores tender and requires a customer for a positive balance', () {
    final credit = draft.setSelection(PaymentSelection.udhaar).setCustomTendered(10);
    expect(credit.activeMode, PaymentMode.cash);
    expect(credit.tenderedPaise, 0);
    expect(credit.plan.udhaarPaise, 10000);
    expect(credit.nextSaveAction, SaveAction.requireCustomer);
    expect(credit.setCustomer(1).nextSaveAction, SaveAction.saveDirectly);
  });

  test('UPI part pay resolves customer before confirmation and caps payment', () {
    final part = draft.setSelection(
      PaymentSelection.partPay,
      partPayMode: PaymentMode.upi,
    );
    expect(part.tenderedPaise, 0);
    expect(part.setCustomer(1).nextSaveAction, SaveAction.saveDirectly);
    final paid = part.setCustomTendered(3000);
    expect(paid.upiPayablePaise, 3000);
    expect(paid.nextSaveAction, SaveAction.requireCustomer);
    expect(paid.setCustomer(1).nextSaveAction, SaveAction.showUpiConfirmSheet);
    final excess = part.setCustomTendered(12000);
    expect(excess.upiPayablePaise, 10000);
    expect(excess.nextSaveAction, SaveAction.showUpiConfirmSheet);
  });

  test('full UPI locks to the total and skips confirmation for zero', () {
    final upi = draft.setSelection(PaymentSelection.upiFull).setCustomTendered(1);
    expect(upi.activeMode, PaymentMode.upi);
    expect(upi.tenderedPaise, 10000);
    expect(upi.upiPayablePaise, 10000);
    expect(upi.nextSaveAction, SaveAction.showUpiConfirmSheet);
    final free = upi.setDiscount(DiscountType.flat, 10000);
    expect(free.upiPayablePaise, 0);
    expect(free.nextSaveAction, SaveAction.saveDirectly);
  });

  test('cash excess offers an advance only to a named customer', () {
    final walkIn = draft.setCustomTendered(12000);
    expect(walkIn.nextSaveAction, SaveAction.saveDirectly);
    expect(walkIn.canShowAdvanceChip, isFalse);
    expect(walkIn.plan.changeToReturnPaise, 2000);
    final named = walkIn.setCustomer(1);
    expect(named.nextSaveAction, SaveAction.saveDirectly);
    expect(named.canShowAdvanceChip, isTrue);
    expect(named.setKeepExcessAsAdvance(true).plan.advancePaise, 2000);
    expect(named.keepExcessAsAdvance, isFalse);
    expect(walkIn.customerId, isNull);
    expect(draft.customTenderedPaise, isNull);
  });

  test('line, customer and discount edits reset advance and preserve tender', () {
    final original = draft.copyWith(
      customerId: 1,
      customTenderedPaise: 12000,
      keepExcessAsAdvance: true,
    );
    final added = original.addLine(const DraftLine(name: 'Tea', unitPricePaise: 5));
    final removed = original.removeLineAt(0);
    expect(added.lines, hasLength(2));
    expect(removed.lines, isEmpty);
    for (final edited in [
      added,
      removed,
      original.setLineQty(0, 2),
      original.setCustomer(null),
      original.setCustomer(1),
      original.setDiscount(DiscountType.flat, 100),
    ]) {
      expect(edited, isNot(same(original)));
      expect(edited.keepExcessAsAdvance, isFalse);
      expect(edited.customTenderedPaise, 12000);
    }
    expect(original.setCustomer(null).customerId, isNull);
    expect(original.lines, [rice]);
    expect(original.customerId, 1);
    expect(original.discountValue, 0);
    expect(original.keepExcessAsAdvance, isTrue);
    expect(original.customTenderedPaise, 12000);
  });

  test('every selection clears tender and advance, including reselecting cash', () {
    final original = draft.copyWith(
      customerId: 1,
      customTenderedPaise: 12000,
      keepExcessAsAdvance: true,
    );
    for (final selection in PaymentSelection.values) {
      final edited = original.setSelection(selection);
      expect(edited.selection, selection);
      expect(edited.customTenderedPaise, isNull);
      expect(edited.keepExcessAsAdvance, isFalse);
    }
    expect(original.selection, PaymentSelection.cashFull);
    expect(original.customTenderedPaise, 12000);
    expect(original.keepExcessAsAdvance, isTrue);
  });

  test('note and tender edits preserve unrelated fields and allow clearing', () {
    final original = draft.copyWith(
      customerId: 1,
      note: 'Paid',
      customTenderedPaise: 12000,
      keepExcessAsAdvance: true,
    );
    final cleared = original.setNote(null);
    expect(cleared.note, isNull);
    expect(cleared.customTenderedPaise, 12000);
    expect(cleared.keepExcessAsAdvance, isTrue);
    final reset = original.setCustomTendered(null);
    expect(reset.customTenderedPaise, isNull);
    expect(reset.keepExcessAsAdvance, isTrue);
    expect(reset.note, 'Paid');
    expect(original.note, 'Paid');
    expect(original.customTenderedPaise, 12000);
  });

  test('lines are read-only and copyWith snapshots its input list', () {
    final input = [rice];
    final copied = draft.copyWith(lines: input);
    input.clear();
    expect(copied.lines, [rice]);
    expect(copied.lines.clear, throwsA(isA<UnsupportedError>()));
    expect(draft.lines.clear, throwsA(isA<UnsupportedError>()));
  });

  test('large amount confirmation includes the threshold after discounts', () {
    const large = BillingDraft(lines: [DraftLine(name: 'Bulk', unitPricePaise: 5000000)]);
    expect(large.needsLargeAmountConfirm(), isTrue);
    expect(large.setLineQty(0, 2).needsLargeAmountConfirm(), isTrue);
    final below = large.setDiscount(DiscountType.flat, 1);
    expect(below.needsLargeAmountConfirm(), isFalse);
    expect(draft.needsLargeAmountConfirm(thresholdPaise: 10000), isTrue);
  });
}
