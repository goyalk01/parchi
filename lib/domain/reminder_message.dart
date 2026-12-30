import 'money.dart';
import 'phone.dart';

String buildReminderMessage({
  required String shopName,
  required int pendingPaise,
  String? customerName,
  String? upiId,
}) {
  final trimmedName = customerName?.trim() ?? '';
  final trimmedUpi = upiId?.trim() ?? '';
  final lines = <String>[
    trimmedName.isNotEmpty ? 'Namaste $trimmedName ji,' : 'Namaste,',
    'Gentle reminder from ${shopName.trim()}: your pending balance is '
        '${formatRupees(pendingPaise)}.',
    if (trimmedUpi.isNotEmpty) 'You can pay via UPI ID: $trimmedUpi',
    'Thank you!',
  ];
  return lines.join('\n');
}

String? reminderWhatsAppUrl({String? phone, required String message}) {
  final trimmedPhone = phone?.trim() ?? '';
  if (trimmedPhone.isEmpty) return null;
  return 'https://wa.me/${whatsAppNumber(trimmedPhone)}'
      '?text=${Uri.encodeComponent(message)}';
}
