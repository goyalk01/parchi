// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/money.dart';
import '../../domain/upi_uri.dart';
import 'app_spacing.dart';

class UpiQrDisplay extends StatelessWidget {
  const UpiQrDisplay({
    super.key,
    required this.upiId,
    required this.payeeName,
    required this.amountPaise,
    required this.transactionNote,
  });

  final String? upiId;
  final String payeeName;
  final int amountPaise;
  final String transactionNote;

  static const double _qrSize = 200;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = formatRupees(amountPaise);
    final trimmedUpi = upiId?.trim();
    final uri = buildUpiPaymentUri(
      upiId: trimmedUpi,
      payeeName: payeeName,
      amountPaise: amountPaise,
      transactionNote: transactionNote,
    );
    // Keep a light surface behind the QR so scanners can read it in dark mode.
    final qrBackground = theme.brightness == Brightness.light
        ? theme.colorScheme.surfaceContainerLowest
        : ThemeData.light().colorScheme.surfaceContainerLowest;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.compact,
      children: [
        Text(
          uri == null
              ? 'Waiting for UPI payment of $amount'
              : 'Pay $amount by UPI',
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        if (uri != null && trimmedUpi != null) ...[
          Center(
            child: Container(
              color: qrBackground,
              padding: const EdgeInsets.all(AppSpacing.compact),
              child: QrImageView(
                data: uri,
                size: _qrSize,
                backgroundColor: qrBackground,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
              ),
            ),
          ),
          Text(trimmedUpi, textAlign: TextAlign.center),
        ],
        const Text(
          'Confirm only after you receive the payment.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
