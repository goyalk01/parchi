enum DiscountType { flat, percent }

final _wholeRupeePattern = RegExp(r'^\d{1,9}(\.\d{1,2})?$');
final _fractionOnlyPattern = RegExp(r'^\.\d{1,2}$');

int parseRupeesToPaise(String input) {
  final paise = tryParseRupeesToPaise(input);
  if (paise == null) {
    throw FormatException(
      'Enter a rupee amount with up to two decimals.',
      input,
    );
  }
  return paise;
}

int? tryParseRupeesToPaise(String input) {
  final text = input.trim();
  if (!_wholeRupeePattern.hasMatch(text) &&
      !_fractionOnlyPattern.hasMatch(text)) {
    return null;
  }

  final parts = text.split('.');
  final whole = parts.first.isEmpty ? 0 : int.parse(parts.first);
  final fraction = parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0;
  return whole * 100 + fraction;
}

String formatRupees(int paise, {String symbol = '₹'}) =>
    _formatRupees(paise, symbol: symbol, group: true);

String formatRupeesPlain(int paise) =>
    _formatRupees(paise, symbol: '', group: false);

String _formatRupees(int paise, {required String symbol, required bool group}) {
  final sign = paise < 0 ? '-' : '';
  final whole = (paise ~/ 100).abs().toString();
  final fraction = paise.remainder(100).abs();
  final rupees = group ? _groupIndianDigits(whole) : whole;
  final decimals = fraction == 0
      ? ''
      : '.${fraction.toString().padLeft(2, '0')}';
  return '$sign$symbol$rupees$decimals';
}

String _groupIndianDigits(String digits) {
  if (digits.length <= 3) return digits;

  int end = digits.length - 3;
  final groups = <String>[digits.substring(end)];
  while (end > 2) {
    groups.add(digits.substring(end - 2, end));
    end -= 2;
  }
  groups.add(digits.substring(0, end));
  return groups.reversed.join(',');
}

int computeDiscountPaise({
  required int subtotalPaise,
  required DiscountType type,
  required int value,
}) {
  if (subtotalPaise <= 0 || value <= 0) return 0;
  if (type == DiscountType.flat) {
    return value < subtotalPaise ? value : subtotalPaise;
  }
  if (value >= 10000) return subtotalPaise;

  // Split the multiplication to preserve half-up rounding without overflow.
  final whole = subtotalPaise ~/ 10000;
  final remainder = subtotalPaise % 10000;
  return whole * value + (remainder * value + 5000) ~/ 10000;
}
