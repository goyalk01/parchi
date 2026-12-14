final _nonDigit = RegExp(r'\D');

String? parseOptionalPhone(String? raw, {bool allowNonStandard = false}) {
  if (raw == null || raw.trim().isEmpty) return null;

  String digits = raw.replaceAll(_nonDigit, '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }

  final isValid = allowNonStandard
      ? digits.length >= 7 && digits.length <= 15
      : digits.length == 10;
  if (!isValid) throw const FormatException('Enter a 10-digit phone number.');
  return digits;
}

String whatsAppNumber(String normalizedPhone) =>
    normalizedPhone.length == 10 ? '91$normalizedPhone' : normalizedPhone;
