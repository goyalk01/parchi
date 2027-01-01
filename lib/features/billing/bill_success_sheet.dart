// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../../db/ledger_types.dart';
import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';
import '../receipts/receipt_actions.dart';
import '../shared/app_spacing.dart';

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

  Widget _banner(
    BuildContext context, {
    required IconData icon,
    required String text,
    required Color background,
    required Color foreground,
  }) {
    final theme = Theme.of(context);
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(AppSpacing.compact),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.field),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: AppSpacing.compact,
          children: [
            Icon(icon, color: foreground),
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.field,
          children: [
            Icon(Icons.check_circle, color: colors.primary),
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
            if (plan.changeToReturnPaise > 0)
              _banner(
                context,
                icon: Icons.currency_rupee,
                text: 'Return change: ${formatRupees(plan.changeToReturnPaise)}',
                background: colors.tertiaryContainer,
                foreground: colors.onTertiaryContainer,
              ),
            if (plan.udhaarPaise > 0)
              _banner(
                context,
                icon: Icons.schedule,
                text: 'Pending Udhaar: ${formatRupees(plan.udhaarPaise)}',
                background: colors.errorContainer,
                foreground: colors.onErrorContainer,
              ),
            if (plan.advancePaise > 0)
              _banner(
                context,
                icon: Icons.savings_outlined,
                text: 'Advance kept: ${formatRupees(plan.advancePaise)}',
                background: colors.secondaryContainer,
                foreground: colors.onSecondaryContainer,
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('New Bill'),
            ),
            ReceiptActions(billId: bill.billId, onSuccessSheet: true),
          ],
        ),
      ),
    );
  }
}
