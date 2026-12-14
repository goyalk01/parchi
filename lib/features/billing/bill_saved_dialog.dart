// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../../db/ledger_types.dart';
import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';

class BillSavedDialog extends StatelessWidget {
  const BillSavedDialog({super.key, required this.bill, required this.plan});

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
    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        title: Text('Bill ${bill.billNumber} Saved'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(
              'Total ${formatRupees(bill.totalPaise)}',
              style: theme.textTheme.titleLarge,
            ),
            Text(_status),
            if (plan.udhaarPaise > 0)
              Text('Pending: ${formatRupees(plan.udhaarPaise)}'),
            if (plan.advancePaise > 0)
              Text('Advance: ${formatRupees(plan.advancePaise)}'),
            if (plan.changeToReturnPaise > 0)
              Container(
                color: theme.colorScheme.primaryContainer,
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Return change: ${formatRupees(plan.changeToReturnPaise)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('New Bill'),
          ),
        ],
      ),
    );
  }
}
