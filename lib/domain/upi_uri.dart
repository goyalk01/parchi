final _whitespace = RegExp(r'\s');

String? buildUpiPaymentUri({
  String? upiId,
  required String payeeName,
  required int amountPaise,
  String? transactionNote,
}) {
  if (upiId == null ||
      !upiId.contains('@') ||
      _whitespace.hasMatch(upiId) ||
      amountPaise <= 0) {
    return null;
  }

  final rupees = amountPaise ~/ 100;
  final paise = (amountPaise % 100).toString().padLeft(2, '0');
  final parameters = <String>[
    'pa=$upiId',
    if (payeeName.trim().isNotEmpty) 'pn=${Uri.encodeComponent(payeeName)}',
    'am=$rupees.$paise',
    'cu=INR',
    if (transactionNote != null && transactionNote.trim().isNotEmpty)
      'tn=${Uri.encodeComponent(transactionNote)}',
  ];
  return 'upi://pay?${parameters.join('&')}';
}
