import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/features/customers/balance_label.dart';

void main() {
  test('classifies and formats positive pending balance as Udhaar', () {
    expect(balanceKind(1250050), BalanceKind.owes);
    expect(balanceText(1250050), 'Udhaar ₹12,500.50');
  });

  test('classifies and formats negative pending balance as Advance', () {
    expect(balanceKind(-5000), BalanceKind.advance);
    expect(balanceText(-5000), 'Advance ₹50');
  });

  test('classifies and formats zero balance as Settled', () {
    expect(balanceKind(0), BalanceKind.settled);
    expect(balanceText(0), 'Settled');
  });
}
