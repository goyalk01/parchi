import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/upi_uri.dart';

void main() {
  test('returns null for missing or invalid UPI IDs', () {
    for (final id in <String?>[
      null,
      '',
      '  ',
      'sharma',
      'sharma @bank',
      ' sharma@bank',
    ]) {
      expect(
        buildUpiPaymentUri(upiId: id, payeeName: 'Shop', amountPaise: 100),
        isNull,
        reason: 'UPI ID: $id',
      );
    }
  });

  test('returns null for non-positive amounts', () {
    for (final amount in <int>[0, -1]) {
      expect(
        buildUpiPaymentUri(
          upiId: 'sharma@bank',
          payeeName: 'Shop',
          amountPaise: amount,
        ),
        isNull,
      );
    }
  });

  test('preserves the literal UPI ID and encodes payee and note in order', () {
    expect(
      buildUpiPaymentUri(
        upiId: 'sharma@bank',
        payeeName: 'Sharma & Sons',
        amountPaise: 25000,
        transactionNote: 'Bill INV-12',
      ),
      'upi://pay?pa=sharma@bank&pn=Sharma%20%26%20Sons'
      '&am=250.00&cu=INR&tn=Bill%20INV-12',
    );
  });

  test('omits blank payee and note and formats five paise as 0.05', () {
    expect(
      buildUpiPaymentUri(
        upiId: 'sharma@bank',
        payeeName: '  ',
        amountPaise: 5,
        transactionNote: '   ',
      ),
      'upi://pay?pa=sharma@bank&am=0.05&cu=INR',
    );
  });
}
