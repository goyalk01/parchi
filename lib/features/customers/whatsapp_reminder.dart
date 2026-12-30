import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;
import 'package:url_launcher/url_launcher.dart' show LaunchMode, launchUrl;

import '../../domain/reminder_message.dart';

Future<void> sendWhatsAppReminder({
  required String shopName,
  required int pendingPaise,
  String? customerName,
  String? customerPhone,
  String? upiId,
}) async {
  final message = buildReminderMessage(
    shopName: shopName,
    pendingPaise: pendingPaise,
    customerName: customerName,
    upiId: upiId,
  );
  final url = reminderWhatsAppUrl(phone: customerPhone, message: message);
  if (url != null) {
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // Fall through to the share sheet when WhatsApp cannot be opened.
    }
  }
  await SharePlus.instance.share(ShareParams(text: message));
}
