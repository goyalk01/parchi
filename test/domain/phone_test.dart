import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/phone.dart';

void main() {
  test('returns null for missing and blank phones', () {
    expect(parseOptionalPhone(null), isNull);
    expect(parseOptionalPhone(''), isNull);
    expect(parseOptionalPhone('  '), isNull);
  });

  test('normalizes Indian phone numbers', () {
    for (final input in <String>[
      '98765 43210',
      '+91 98765 43210',
      '09876543210',
      '919876543210',
    ]) {
      expect(parseOptionalPhone(input), '9876543210', reason: input);
    }
  });

  test('requires ten digits by default', () {
    expect(
      () => parseOptionalPhone('12345'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'Enter a 10-digit phone number.',
        ),
      ),
    );
    expect(() => parseOptionalPhone('---'), throwsFormatException);
  });

  test('accepts only seven to fifteen digits in non-standard mode', () {
    expect(parseOptionalPhone('1234567', allowNonStandard: true), '1234567');
    expect(
      parseOptionalPhone('123456789012345', allowNonStandard: true),
      '123456789012345',
    );
    expect(
      () => parseOptionalPhone('123456', allowNonStandard: true),
      throwsFormatException,
    );
    expect(
      () => parseOptionalPhone('1234567890123456', allowNonStandard: true),
      throwsFormatException,
    );
  });

  test('prefixes only ten-digit WhatsApp numbers', () {
    expect(whatsAppNumber('9876543210'), '919876543210');
    expect(whatsAppNumber('919876543210'), '919876543210');
    expect(whatsAppNumber('1234567'), '1234567');
  });
}
