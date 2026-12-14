// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shopbill/features/receipts/receipt_widget.dart';
import 'package:shopbill/services/receipt_data.dart';

void main() {
  Future<void> showReceipt(
    WidgetTester tester, {
    double qty = 1,
    String? unit,
    String? name,
    String? phone,
    String? upiId,
    String status = 'active',
    int paid = 0,
    int discount = 0,
  }) async {
    final subtotal = (qty * 10000).round();
    final data = ReceiptData(
      shopName: 'Corner Shop',
      address: '  ',
      ownerPhone: '',
      gstin: ' ',
      note: '  ',
      upiId: upiId,
      billId: 1,
      billNumber: 'INV-1',
      createdAt: 1700000000,
      asOfEpoch: 1700086400,
      status: status,
      customerId: name != null || phone != null ? 1 : null,
      customerName: name,
      customerPhone: phone,
      visitNumber: name != null || phone != null ? 3 : null,
      subtotalPaise: subtotal,
      discountPaise: discount,
      totalPaise: subtotal - discount,
      paidPaise: paid,
      paymentModeLabel: paid > 0 ? 'Cash' : null,
      lines: [
        ReceiptLine(
          name: 'Sugar',
          qty: qty,
          unit: unit,
          unitPricePaise: 10000,
          lineTotalPaise: subtotal,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ReceiptWidget(data: data)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('simple cash memo omits blank fields and uses two columns', (tester) async {
    await showReceipt(tester, unit: ' ');
    expect(find.text('Cash Memo — Not a Tax Invoice'), findsOneWidget);
    expect(find.text('Bill INV-1'), findsOneWidget);
    expect(find.text('Item'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Balance Due'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    for (final label in [
      'Qty', 'Rate', 'Visit #', 'Phone:', 'GSTIN:', 'Note:', 'Paid',
      'Subtotal', 'Discount', 'Balance as on', 'VOID',
    ]) {
      expect(find.textContaining(label), findsNothing);
    }
    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('a unit or a fractional quantity enables Qty and Rate', (tester) async {
    await showReceipt(tester, unit: 'kg', name: 'Asha', paid: 4000, discount: 500);
    expect(find.text('Qty'), findsOneWidget);
    expect(find.text('Rate'), findsOneWidget);
    expect(find.text('1 kg'), findsOneWidget);
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Discount'), findsOneWidget);
    expect(find.text('Paid (Cash)'), findsOneWidget);
    expect(find.text('₹55'), findsOneWidget);
    expect(find.text('Visit #3'), findsOneWidget);

    await showReceipt(tester, qty: 0.5, phone: '9876543210');
    expect(find.text('0.5'), findsOneWidget);
    expect(find.text('Rate'), findsOneWidget);
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.textContaining('Visit #'), findsNothing);
  });

  testWidgets('payment QR, ID and caption require an active balance and valid ID', (
    tester,
  ) async {
    void expectQr(bool visible) {
      final matcher = visible ? findsOneWidget : findsNothing;
      expect(find.byType(QrImageView), matcher);
      expect(find.text('shop@upi'), matcher);
      expect(find.textContaining('Balance as on'), matcher);
    }

    await showReceipt(tester, upiId: 'shop@upi', paid: 2000);
    expectQr(true);
    expect(find.text('Pay ₹80 by UPI'), findsOneWidget);
    await showReceipt(tester, upiId: 'shop@upi', paid: 10000);
    expectQr(false);
    expect(find.text('Balance Due'), findsNothing);
    await showReceipt(tester, upiId: 'invalid');
    expectQr(false);
    await showReceipt(tester, upiId: 'shop@upi', status: 'void');
    expectQr(false);
    expect(find.text('VOID / CANCELLED BILL'), findsOneWidget);
    expect(find.text('Balance Due'), findsNothing);
  });
}
