import 'dart:math' show min;

enum PaymentMode { cash, upi, bank, other }

class CheckoutPaymentPlan {
  const CheckoutPaymentPlan._({
    required this.mode,
    required this.billTotalPaise,
    required this.billPaymentPaise,
    required this.advancePaise,
    required this.changeToReturnPaise,
    required this.udhaarPaise,
    required this.canOfferAdvance,
  });

  factory CheckoutPaymentPlan.compute({
    required int billTotalPaise,
    required int tenderedPaise,
    required int? customerId,
    required PaymentMode mode,
    bool keepExcessAsAdvance = false,
  }) {
    if (billTotalPaise < 0) {
      throw ArgumentError.value(
        billTotalPaise,
        'billTotalPaise',
        'Must be non-negative',
      );
    }
    if (tenderedPaise < 0) {
      throw ArgumentError.value(
        tenderedPaise,
        'tenderedPaise',
        'Must be non-negative',
      );
    }

    final billPayment = min(tenderedPaise, billTotalPaise);
    final excess = mode == PaymentMode.cash ? tenderedPaise - billPayment : 0;
    final canOfferAdvance = customerId != null && excess > 0;
    final advance = canOfferAdvance && keepExcessAsAdvance ? excess : 0;

    return CheckoutPaymentPlan._(
      mode: mode,
      billTotalPaise: billTotalPaise,
      billPaymentPaise: billPayment,
      advancePaise: advance,
      changeToReturnPaise: excess - advance,
      udhaarPaise: billTotalPaise - billPayment,
      canOfferAdvance: canOfferAdvance,
    );
  }

  final PaymentMode mode;
  final int billTotalPaise;
  final int billPaymentPaise;
  final int advancePaise;
  final int changeToReturnPaise;
  final int udhaarPaise;
  final bool canOfferAdvance;
}
