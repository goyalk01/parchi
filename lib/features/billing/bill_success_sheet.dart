// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../../db/ledger_types.dart';
import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';
import '../receipts/receipt_actions.dart';

class BillSuccessSheet extends StatelessWidget {
  const BillSuccessSheet({super.key, required this.bill, required this.plan});

  final CreatedBillResult bill;
  final CheckoutPaymentPlan plan;

  String get _status {
    if (bill.totalPaise == 0) return 'No payment due';
    if (plan.billPaymentPaise == 0) return 'Udhaar';
    final mode = plan.mode == PaymentMode.upi ? 'UPI' : 'cash';
    return 'Paid ${formatRupees(plan.billPaymentPaise)} by $mode';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Icon(Icons.check_circle, size: 40, color: theme.colorScheme.primary),
            Text(
              'Bill ${bill.billNumber} Saved',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            Text(
              'Total ${formatRupees(bill.totalPaise)} · $_status',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (plan.udhaarPaise > 0)
              Text('Pending: ${formatRupees(plan.udhaarPaise)}', textAlign: TextAlign.center),
            if (plan.advancePaise > 0)
              Text('Advance: ${formatRupees(plan.advancePaise)}', textAlign: TextAlign.center),
            if (plan.changeToReturnPaise > 0)
              Container(
                color: Colors.orange.shade100,
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Return change: ${formatRupees(plan.changeToReturnPaise)}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(color: Colors.brown.shade900),
                ),
              ),
            ReceiptActions(billId: bill.billId, onSuccessSheet: true),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context),
              child: const Text('New Bill'),
            ),
          ],
        ),
      ),
    );
  }
}
