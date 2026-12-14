// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import 'billing_draft.dart';

class PaymentControls extends ConsumerWidget {
  const PaymentControls({
    super.key,
    required this.draft,
    required this.received,
    required this.invalidAmount,
    required this.onAmountChanged,
    required this.onSelectionChanged,
  });

  final BillingDraft draft;
  final TextEditingController received;
  final bool invalidAmount;
  final ValueChanged<String> onAmountChanged;
  final ValueChanged<PaymentSelection> onSelectionChanged;

  static const _labels = {
    PaymentSelection.cashFull: 'Cash',
    PaymentSelection.upiFull: 'UPI',
    PaymentSelection.partPay: 'Part Pay',
    PaymentSelection.udhaar: 'Udhaar',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(billingDraftProvider.notifier);
    final colors = Theme.of(context).colorScheme;
    final partPay = draft.selection == PaymentSelection.partPay;
    final plan = draft.plan;
    final excess = plan.advancePaise + plan.changeToReturnPaise;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final entry in _labels.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  showCheckmark: false,
                  selected: draft.selection == entry.key,
                  onSelected: (selected) {
                    if (selected) onSelectionChanged(entry.key);
                  },
                ),
            ],
          ),
        ),
        if (draft.selection == PaymentSelection.cashFull || partPay)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: received,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: partPay ? 'Amount received' : 'Cash received',
                    prefixText: '₹ ',
                    isDense: true,
                    errorText: invalidAmount ? 'Enter a valid amount.' : null,
                    errorMaxLines: 2,
                  ),
                  onChanged: onAmountChanged,
                ),
              ),
              if (partPay) ...[
                const SizedBox(width: 8),
                SegmentedButton<PaymentMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: PaymentMode.cash, label: Text('Cash')),
                    ButtonSegment(value: PaymentMode.upi, label: Text('UPI')),
                  ],
                  selected: {draft.partPayMode},
                  onSelectionChanged: (modes) {
                    notifier.setSelection(
                      PaymentSelection.partPay,
                      partPayMode: modes.single,
                    );
                    notifier.setCustomTendered(draft.customTenderedPaise);
                  },
                ),
              ],
            ],
          ),
        if (!invalidAmount && draft.isCashFullShort)
          ColoredBox(
            color: colors.errorContainer,
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Short by ${formatRupees(draft.cashShortByPaise)}',
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                ),
                TextButton(
                  onPressed: notifier.switchShortCashToPartPay,
                  child: const Text('Switch to Part Pay'),
                ),
              ],
            ),
          ),
        if (draft.selection == PaymentSelection.udhaar || (partPay && !invalidAmount))
          Wrap(
            spacing: 12,
            children: [
              Text('Pending: ${formatRupees(plan.udhaarPaise)}'),
              if (draft.customerId == null && plan.udhaarPaise > 0)
                const Text('Add customer to save udhaar'),
            ],
          ),
        if (!invalidAmount && plan.changeToReturnPaise > 0)
          Text('Return ${formatRupees(plan.changeToReturnPaise)} change'),
        if (!invalidAmount && draft.canShowAdvanceChip)
          Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: Text('Keep ${formatRupees(excess)} as advance'),
              selected: draft.keepExcessAsAdvance,
              onSelected: notifier.setKeepExcessAsAdvance,
            ),
          ),
      ],
    );
  }
}
