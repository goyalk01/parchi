// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../../domain/money.dart';
import '../shared/app_spacing.dart';
import '../shared/upi_qr_display.dart';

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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.compact,
      children: [
        UpiQrDisplay(
          upiId: upiId,
          payeeName: payeeName,
          amountPaise: amountPaise,
          transactionNote: 'Bill payment',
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
