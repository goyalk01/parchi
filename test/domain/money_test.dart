import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/money.dart';

void main() {
  test('parses rupee amounts with integer precision', () {
    const amounts = <String, int>{
      '12': 1200,
      '12.5': 1250,
      '12.50': 1250,
      '.5': 50,
      '0': 0,
      '  0.05  ': 5,
      '999999999.99': 99999999999,
    };
    for (final entry in amounts.entries) {
      expect(parseRupeesToPaise(entry.key), entry.value, reason: entry.key);
      expect(tryParseRupeesToPaise(entry.key), entry.value, reason: entry.key);
    }
  });

  test('rejects invalid amounts in both parsing APIs', () {
    const invalid = <String>[
      '',
      '   ',
      '-1',
      '1,200',
      '12.345',
      '12x50',
      '1/50',
      '₹12',
      'abc',
      '1000000000',
      '0000000000.01',
      '12.',
      '.',
      '+12',
      '1 2',
    ];
    for (final input in invalid) {
      expect(
        () => parseRupeesToPaise(input),
        throwsFormatException,
        reason: input,
      );
      expect(tryParseRupeesToPaise(input), isNull, reason: input);
    }
  });

  test('formats Indian digit groups, signs and paise', () {
    expect(formatRupees(12500000), '₹1,25,000');
    expect(formatRupees(45000), '₹450');
    expect(formatRupees(45050), '₹450.50');
    expect(formatRupees(-5000), '-₹50');
    expect(formatRupees(99900), '₹999');
    expect(formatRupees(100000), '₹1,000');
    expect(formatRupees(12345678905), '₹12,34,56,789.05');
    expect(formatRupees(5, symbol: 'Rs '), 'Rs 0.05');
  });

  test('formats editable amounts without grouping or a symbol', () {
    expect(formatRupeesPlain(45000), '450');
    expect(formatRupeesPlain(45050), '450.50');
    expect(formatRupeesPlain(12500000), '125000');
    expect(formatRupeesPlain(-5), '-0.05');
    expect(formatRupeesPlain(0), '0');
  });

  test('computes and clamps discounts with half-up rounding', () {
    int discount(int subtotal, DiscountType type, int value) =>
        computeDiscountPaise(subtotalPaise: subtotal, type: type, value: value);

    expect(discount(1000, DiscountType.flat, 1200), 1000);
    expect(discount(1000, DiscountType.flat, 155), 155);
    expect(discount(10000, DiscountType.percent, 550), 550);
    expect(discount(1, DiscountType.percent, 5000), 1);
    expect(discount(1, DiscountType.percent, 4999), 0);
    expect(discount(1000, DiscountType.percent, 12500), 1000);
    expect(discount(1000, DiscountType.flat, -1), 0);
    expect(discount(1000, DiscountType.percent, -1), 0);
    expect(discount(0, DiscountType.percent, 5000), 0);
    expect(discount(-1, DiscountType.flat, 500), 0);
    expect(
      discount(8000000000000000, DiscountType.percent, 5000),
      4000000000000000,
    );
  });
}
