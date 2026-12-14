// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/money.dart';
import '../../domain/upi_uri.dart';

enum UpiDecision { paid, udhaar }

class UpiConfirmSheet extends StatelessWidget {
  const UpiConfirmSheet({
    super.key,
    required this.upiId,
    required this.payeeName,
    required this.amountPaise,
  });

  final String? upiId;
  final String payeeName;
  final int amountPaise;

  @override
  Widget build(BuildContext context) {
    final amount = formatRupees(amountPaise);
    final uri = buildUpiPaymentUri(
      upiId: upiId,
      payeeName: payeeName,
      amountPaise: amountPaise,
      transactionNote: 'Bill payment',
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(
          uri == null ? 'Waiting for UPI payment of $amount' : 'Pay $amount by UPI',
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        if (uri != null) ...[
          Center(
            child: QrImageView(
              data: uri,
              size: 200,
              backgroundColor: Colors.white,
            ),
          ),
          Text(upiId!, textAlign: TextAlign.center),
        ],
        const Text(
          'Confirm only after you receive the payment.',
          textAlign: TextAlign.center,
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, UpiDecision.paid),
          child: Text('Confirm Paid ($amount)'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context, UpiDecision.udhaar),
          child: const Text('Save as Udhaar Instead'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Back to Draft'),
        ),
      ],
    );
  }
}
