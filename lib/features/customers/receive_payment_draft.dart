import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';

enum PaymentOutcome { partial, settled, advanceCredit }

class ReceivePaymentDraft {
  const ReceivePaymentDraft({
    required this.pendingPaise,
    required this.amountText,
    required this.mode,
  });

  final int pendingPaise;
  final String amountText;
  final PaymentMode mode;

  int get amountPaise => tryParseRupeesToPaise(amountText) ?? 0;

  bool get isValid => amountPaise > 0;

  int get remainingAfterPaise => pendingPaise - amountPaise;

  PaymentOutcome get outcome {
    final remaining = remainingAfterPaise;
    if (remaining > 0) return PaymentOutcome.partial;
    if (remaining == 0) return PaymentOutcome.settled;
    return PaymentOutcome.advanceCredit;
  }

  String get outcomeText => switch (outcome) {
    PaymentOutcome.partial =>
      'Remaining Udhaar after payment: ${formatRupees(remainingAfterPaise)}',
    PaymentOutcome.settled => 'Account will be fully settled.',
    PaymentOutcome.advanceCredit =>
      'Customer will have ${formatRupees(-remainingAfterPaise)} advance credit.',
  };

  bool get needsUpiConfirm => mode == PaymentMode.upi;

  ReceivePaymentDraft withFull() => copyWith(
    amountText: pendingPaise > 0 ? formatRupeesPlain(pendingPaise) : '',
  );

  ReceivePaymentDraft withHalf() => copyWith(
    amountText: pendingPaise > 0 ? formatRupeesPlain(pendingPaise ~/ 2) : '',
  );

  ReceivePaymentDraft copyWith({String? amountText, PaymentMode? mode}) {
    return ReceivePaymentDraft(
      pendingPaise: pendingPaise,
      amountText: amountText ?? this.amountText,
      mode: mode ?? this.mode,
    );
  }
}
