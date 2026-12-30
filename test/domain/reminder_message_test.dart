import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/reminder_message.dart';

void main() {
  test('builds message with customer name and UPI ID', () {
    final message = buildReminderMessage(
      shopName: ' Sharma Kirana ',
      pendingPaise: 125050,
      customerName: ' Ramesh ',
      upiId: ' sharma@upi ',
    );
    expect(
      message,
      'Namaste Ramesh ji,\n'
      'Gentle reminder from Sharma Kirana: your pending balance is ₹1,250.50.\n'
      'You can pay via UPI ID: sharma@upi\n'
      'Thank you!',
    );
  });

  test('omits customer name and UPI line when blank or null', () {
    final message = buildReminderMessage(
      shopName: 'Corner Shop',
      pendingPaise: 50000,
      customerName: '   ',
      upiId: '',
    );
    expect(
      message,
      'Namaste,\n'
      'Gentle reminder from Corner Shop: your pending balance is ₹500.\n'
      'Thank you!',
    );
  });

  test('reminderWhatsAppUrl returns null for blank phone and encodes text', () {
    expect(reminderWhatsAppUrl(phone: null, message: 'Hi'), isNull);
    expect(reminderWhatsAppUrl(phone: '   ', message: 'Hi'), isNull);

    const message = 'Hello ₹100\nThanks & bye!';
    expect(
      reminderWhatsAppUrl(phone: ' 9876543210 ', message: message),
      'https://wa.me/919876543210?text=${Uri.encodeComponent(message)}',
    );
  });
}
