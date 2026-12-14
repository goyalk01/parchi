import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';

void main() {
  test('walk-in cash with exact tender has no change or udhaar', () {
    final plan = CheckoutPaymentPlan.compute(
      billTotalPaise: 500,
      tenderedPaise: 500,
      customerId: null,
      mode: PaymentMode.cash,
    );

    expect(plan.mode, PaymentMode.cash);
    expect(plan.billTotalPaise, 500);
    expect(plan.billPaymentPaise, 500);
    expect(plan.advancePaise, 0);
    expect(plan.changeToReturnPaise, 0);
    expect(plan.udhaarPaise, 0);
    expect(plan.canOfferAdvance, isFalse);
  });

  test('walk-in cash excess is change even when the advance flag is set', () {
    final plan = CheckoutPaymentPlan.compute(
      billTotalPaise: 500,
      tenderedPaise: 700,
      customerId: null,
      mode: PaymentMode.cash,
      keepExcessAsAdvance: true,
    );

    expect(plan.billPaymentPaise, 500);
    expect(plan.advancePaise, 0);
    expect(plan.changeToReturnPaise, 200);
    expect(plan.udhaarPaise, 0);
    expect(plan.canOfferAdvance, isFalse);
  });

  test('named cash excess is change by default', () {
    final plan = CheckoutPaymentPlan.compute(
      billTotalPaise: 500,
      tenderedPaise: 700,
      customerId: 1,
      mode: PaymentMode.cash,
    );

    expect(plan.billPaymentPaise, 500);
    expect(plan.advancePaise, 0);
    expect(plan.changeToReturnPaise, 200);
    expect(plan.udhaarPaise, 0);
    expect(plan.canOfferAdvance, isTrue);
  });

  test('named cash excess is advance when the flag is set', () {
    final plan = CheckoutPaymentPlan.compute(
      billTotalPaise: 500,
      tenderedPaise: 700,
      customerId: 1,
      mode: PaymentMode.cash,
      keepExcessAsAdvance: true,
    );

    expect(plan.billPaymentPaise, 500);
    expect(plan.advancePaise, 200);
    expect(plan.changeToReturnPaise, 0);
    expect(plan.udhaarPaise, 0);
    expect(plan.canOfferAdvance, isTrue);
  });

  for (final mode in [PaymentMode.upi, PaymentMode.bank, PaymentMode.other]) {
    test('${mode.name} clamps excess tender to the bill total', () {
      final plan = CheckoutPaymentPlan.compute(
        billTotalPaise: 500,
        tenderedPaise: 700,
        customerId: 1,
        mode: mode,
        keepExcessAsAdvance: true,
      );

      expect(plan.mode, mode);
      expect(plan.billPaymentPaise, 500);
      expect(plan.advancePaise, 0);
      expect(plan.changeToReturnPaise, 0);
      expect(plan.udhaarPaise, 0);
      expect(plan.canOfferAdvance, isFalse);
    });
  }

  for (final mode in [PaymentMode.cash, PaymentMode.upi]) {
    test('${mode.name} part payment leaves the unpaid amount as udhaar', () {
      final plan = CheckoutPaymentPlan.compute(
        billTotalPaise: 500,
        tenderedPaise: 200,
        customerId: 1,
        mode: mode,
        keepExcessAsAdvance: true,
      );

      expect(plan.billPaymentPaise, 200);
      expect(plan.advancePaise, 0);
      expect(plan.changeToReturnPaise, 0);
      expect(plan.udhaarPaise, 300);
      expect(plan.canOfferAdvance, isFalse);
    });
  }

  test('zero tender leaves the full bill in udhaar', () {
    final plan = CheckoutPaymentPlan.compute(
      billTotalPaise: 500,
      tenderedPaise: 0,
      customerId: 1,
      mode: PaymentMode.cash,
    );

    expect(plan.billPaymentPaise, 0);
    expect(plan.advancePaise, 0);
    expect(plan.changeToReturnPaise, 0);
    expect(plan.udhaarPaise, 500);
    expect(plan.canOfferAdvance, isFalse);
  });

  test('a zero-total cash bill returns all walk-in tender as change', () {
    final plan = CheckoutPaymentPlan.compute(
      billTotalPaise: 0,
      tenderedPaise: 100,
      customerId: null,
      mode: PaymentMode.cash,
    );

    expect(plan.billTotalPaise, 0);
    expect(plan.billPaymentPaise, 0);
    expect(plan.advancePaise, 0);
    expect(plan.changeToReturnPaise, 100);
    expect(plan.udhaarPaise, 0);
    expect(plan.canOfferAdvance, isFalse);
  });

  test('negative bill totals and tender amounts throw', () {
    expect(
      () => CheckoutPaymentPlan.compute(
        billTotalPaise: -1,
        tenderedPaise: 0,
        customerId: null,
        mode: PaymentMode.cash,
      ),
      throwsArgumentError,
    );
    expect(
      () => CheckoutPaymentPlan.compute(
        billTotalPaise: 500,
        tenderedPaise: -1,
        customerId: null,
        mode: PaymentMode.cash,
      ),
      throwsArgumentError,
    );
  });
}
