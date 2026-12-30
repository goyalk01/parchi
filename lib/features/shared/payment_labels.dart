import '../../domain/checkout_payment_plan.dart';

String paymentModeLabel(String mode) => switch (mode) {
  'cash' => 'Cash',
  'upi' => 'UPI',
  'bank' => 'Bank',
  _ => 'Other',
};

String paymentModeEnumLabel(PaymentMode mode) => paymentModeLabel(mode.name);
