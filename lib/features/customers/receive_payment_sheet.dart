// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/checkout_payment_plan.dart';
import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import '../shared/app_spacing.dart';
import '../shared/payment_labels.dart';
import '../shared/upi_qr_display.dart';
import 'receive_payment_draft.dart';

class ReceivePaymentSheet extends ConsumerStatefulWidget {
  const ReceivePaymentSheet({
    super.key,
    required this.customerId,
    required this.customerName,
    required this.pendingPaise,
    required this.shopName,
    this.upiId,
  });

  final int customerId;
  final String customerName;
  final int pendingPaise;
  final String shopName;
  final String? upiId;

  @override
  ConsumerState<ReceivePaymentSheet> createState() =>
      _ReceivePaymentSheetState();
}

class _ReceivePaymentSheetState extends ConsumerState<ReceivePaymentSheet> {
  late ReceivePaymentDraft _draft;
  late final TextEditingController _amount;
  final _note = TextEditingController();
  bool _showingUpiConfirm = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initialAmount = widget.pendingPaise > 0
        ? formatRupeesPlain(widget.pendingPaise)
        : '';
    _draft = ReceivePaymentDraft(
      pendingPaise: widget.pendingPaise,
      amountText: initialAmount,
      mode: PaymentMode.cash,
    );
    _amount = TextEditingController(text: initialAmount);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setAmountText(String text) {
    _amount.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {
      _draft = _draft.copyWith(amountText: text);
      _error = null;
    });
  }

  Future<void> _savePayment() async {
    if (_saving || !_draft.isValid) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final amountText = formatRupees(_draft.amountPaise);
    try {
      await ref.read(appDatabaseProvider).recordKhataPayment(
        customerId: widget.customerId,
        amountPaise: _draft.amountPaise,
        mode: _draft.mode,
        nowEpoch: ref.read(nowEpochProvider)(),
        note: _note.text,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
      messenger?.showSnackBar(
        SnackBar(content: Text('Payment of $amountText saved.')),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save the payment. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasAmountInput = _draft.amountText.trim().isNotEmpty;
    final amountError = hasAmountInput && !_draft.isValid
        ? 'Enter an amount greater than ₹0.'
        : null;

    return PopScope<void>(
      canPop: !_saving,
      child: _showingUpiConfirm
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.compact,
              children: [
                UpiQrDisplay(
                  upiId: widget.upiId,
                  payeeName: widget.shopName,
                  amountPaise: _draft.amountPaise,
                  transactionNote: 'Khata ${widget.customerName}',
                ),
                if (_error case final message?)
                  Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                FilledButton(
                  onPressed: _saving ? null : _savePayment,
                  child: Text(
                    'Confirm Paid (${formatRupees(_draft.amountPaise)})',
                  ),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                            _showingUpiConfirm = false;
                            _error = null;
                          }),
                  child: const Text('Back'),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.field,
              children: [
                Text(
                  'Receive payment',
                  style: theme.textTheme.titleLarge,
                ),
                TextField(
                  controller: _amount,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    prefixText: '₹ ',
                    errorText: amountError,
                  ),
                  onChanged: (value) => setState(() {
                    _draft = _draft.copyWith(amountText: value);
                    _error = null;
                  }),
                ),
                Wrap(
                  spacing: AppSpacing.compact,
                  runSpacing: AppSpacing.compact,
                  children: [
                    ActionChip(
                      label: const Text('Full'),
                      onPressed: _saving || widget.pendingPaise <= 0
                          ? null
                          : () => _setAmountText(_draft.withFull().amountText),
                    ),
                    ActionChip(
                      label: const Text('Half'),
                      onPressed: _saving || widget.pendingPaise <= 0
                          ? null
                          : () => _setAmountText(_draft.withHalf().amountText),
                    ),
                  ],
                ),
                Wrap(
                  spacing: AppSpacing.compact,
                  runSpacing: AppSpacing.compact,
                  children: [
                    for (final mode in PaymentMode.values)
                      ChoiceChip(
                        label: Text(paymentModeEnumLabel(mode)),
                        selected: _draft.mode == mode,
                        onSelected: _saving
                            ? null
                            : (selected) {
                                if (selected) {
                                  setState(() {
                                    _draft = _draft.copyWith(mode: mode);
                                    _error = null;
                                  });
                                }
                              },
                      ),
                  ],
                ),
                TextField(
                  controller: _note,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                if (_draft.isValid)
                  Text(
                    _draft.outcomeText,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: switch (_draft.outcome) {
                        PaymentOutcome.partial => theme.colorScheme.error,
                        PaymentOutcome.settled =>
                          theme.colorScheme.onSurfaceVariant,
                        PaymentOutcome.advanceCredit =>
                          theme.colorScheme.tertiary,
                      },
                    ),
                  ),
                if (_error case final message?)
                  Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: _saving || !_draft.isValid
                      ? null
                      : () {
                          if (_draft.needsUpiConfirm) {
                            FocusScope.of(context).unfocus();
                            setState(() {
                              _showingUpiConfirm = true;
                              _error = null;
                            });
                          } else {
                            _savePayment();
                          }
                        },
                  child: Text(
                    _draft.needsUpiConfirm ? 'Show UPI QR' : 'Save Payment',
                  ),
                ),
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            ),
    );
  }
}
