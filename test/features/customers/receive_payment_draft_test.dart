import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/features/customers/receive_payment_draft.dart';

void main() {
  test('validates rupee amounts and rejects empty, zero, or malformed text', () {
    for (final text in ['', '  ', '0', '0.00', '-10', '12.345', 'abc']) {
      final draft = ReceivePaymentDraft(
        pendingPaise: 50000,
        amountText: text,
        mode: PaymentMode.cash,
      );
      expect(draft.amountPaise, 0, reason: 'Expected 0 for "$text"');
      expect(draft.isValid, isFalse, reason: 'Expected invalid for "$text"');
    }

    const valid = ReceivePaymentDraft(
      pendingPaise: 50000,
      amountText: ' 125.50 ',
      mode: PaymentMode.cash,
    );
    expect(valid.amountPaise, 12550);
    expect(valid.isValid, isTrue);
  });

  test('reports partial, settled, and advanceCredit outcomes with exact copy', () {
    const partial = ReceivePaymentDraft(
      pendingPaise: 50000,
      amountText: '200',
      mode: PaymentMode.cash,
    );
    expect(partial.remainingAfterPaise, 30000);
    expect(partial.outcome, PaymentOutcome.partial);
    expect(partial.outcomeText, 'Remaining Udhaar after payment: ₹300');

    const settled = ReceivePaymentDraft(
      pendingPaise: 50000,
      amountText: '500',
      mode: PaymentMode.bank,
    );
    expect(settled.remainingAfterPaise, 0);
    expect(settled.outcome, PaymentOutcome.settled);
    expect(settled.outcomeText, 'Account will be fully settled.');

    const advance = ReceivePaymentDraft(
      pendingPaise: 50000,
      amountText: '650.25',
      mode: PaymentMode.other,
    );
    expect(advance.remainingAfterPaise, -15025);
    expect(advance.outcome, PaymentOutcome.advanceCredit);
    expect(
      advance.outcomeText,
      'Customer will have ₹150.25 advance credit.',
    );
  });

  test('withFull and withHalf compute plain amounts and clear when not owing', () {
    const owing = ReceivePaymentDraft(
      pendingPaise: 50101,
      amountText: '',
      mode: PaymentMode.cash,
    );
    expect(owing.withFull().amountText, '501.01');
    expect(owing.withHalf().amountText, '250.50');

    const settled = ReceivePaymentDraft(
      pendingPaise: 0,
      amountText: '100',
      mode: PaymentMode.cash,
    );
    expect(settled.withFull().amountText, '');
    expect(settled.withHalf().amountText, '');
  });

  test('needsUpiConfirm is true only for PaymentMode.upi', () {
    const base = ReceivePaymentDraft(
      pendingPaise: 10000,
      amountText: '100',
      mode: PaymentMode.cash,
    );
    expect(base.needsUpiConfirm, isFalse);
    expect(base.copyWith(mode: PaymentMode.upi).needsUpiConfirm, isTrue);
    expect(base.copyWith(mode: PaymentMode.bank).needsUpiConfirm, isFalse);
    expect(base.copyWith(mode: PaymentMode.other).needsUpiConfirm, isFalse);
  });
}
