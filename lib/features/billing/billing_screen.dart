// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/ledger_types.dart';
import '../../domain/money.dart';
import '../../domain/phone.dart';
import '../../providers/app_providers.dart';
import '../shared/form_sheet.dart';
import 'backup_banner.dart';
import 'bill_success_sheet.dart';
import 'billing_draft.dart';
import 'customer_picker_sheet.dart';
import 'discount_sheet.dart';
import 'payment_controls.dart';
import 'quick_entry.dart';
import 'upi_confirm_sheet.dart';

enum _Edit { note, overrides }

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({
    super.key,
    required this.shopName,
    required this.onOpenBill,
    this.initialCustomerLabel,
    this.upiId,
    this.active = true,
    this.onOpenSettings,
  });

  final String shopName;
  final ValueChanged<int> onOpenBill;
  final String? initialCustomerLabel;
  final String? upiId;
  final bool active;
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  final _received = TextEditingController();
  final _qty = TextEditingController();
  final _unit = TextEditingController();
  int? _expanded;
  late String? _customerLabel = widget.initialCustomerLabel;
  String? _shopOverride;
  String? _phoneOverride;
  String? _error;
  bool _invalidAmount = false;
  bool _invalidQty = false;
  bool _busy = false;
  int _billGeneration = 0;

  BillingDraftNotifier get _notifier => ref.read(billingDraftProvider.notifier);
  BillingDraft get _draft => ref.read(billingDraftProvider);

  @override
  void dispose() {
    _received.dispose();
    _qty.dispose();
    _unit.dispose();
    super.dispose();
  }

  Future<T?> _sheet<T>(Widget child) => showFormSheet<T>(context, child);

  Future<bool> _pickCustomer({bool requiredForUdhaar = false}) async {
    final customer = await _sheet<CustomerChoice>(
      CustomerPickerSheet(
        header: requiredForUdhaar ? 'Add customer to save udhaar' : 'Add customer',
      ),
    );
    if (!mounted || customer == null) return false;
    _notifier.setCustomer(customer.id);
    setState(() => _customerLabel = customer.name ?? customer.phone);
    return true;
  }

  Future<void> _discount() async {
    final result = await _sheet<DiscountChoice>(
      DiscountSheet(type: _draft.discountType, value: _draft.discountValue),
    );
    if (!mounted || result == null) return;
    _notifier.setDiscount(result.type, result.value);
  }

  Future<void> _edit(_Edit edit) async {
    final note = edit == _Edit.note;
    String first = (note ? _draft.note : _shopOverride) ?? '';
    String phone = _phoneOverride ?? '';
    String? phoneError;
    final apply = await _sheet<bool>(
      StatefulBuilder(
        builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text(
              note ? 'Add/Edit Note' : 'Override Shop Name / Phone',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            TextFormField(
              initialValue: first,
              autofocus: true,
              maxLines: note ? 3 : 1,
              textCapitalization: note
                  ? TextCapitalization.sentences
                  : TextCapitalization.words,
              decoration: InputDecoration(
                labelText: note ? 'Note' : 'Shop name for this bill',
              ),
              onChanged: (value) => first = value,
            ),
            if (!note)
              TextFormField(
                initialValue: phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'Owner phone for this bill',
                  errorText: phoneError,
                ),
                onChanged: (value) => phone = value,
              ),
            FilledButton(
              onPressed: () {
                if (!note) {
                  try {
                    phone = parseOptionalPhone(phone, allowNonStandard: true) ?? '';
                  } on FormatException {
                    update(() {
                      phoneError = 'Enter a phone number with 7 to 15 digits.';
                    });
                    return;
                  }
                }
                Navigator.pop(context, true);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || apply != true) return;
    final text = first.trim().isEmpty ? null : first.trim();
    if (note) {
      _notifier.setNote(text);
    } else {
      setState(() {
        _shopOverride = text;
        _phoneOverride = phone.isEmpty ? null : phone;
      });
    }
  }

  Future<bool> _confirm(String question, String action) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return accepted == true;
  }

  void _clearLocalFields() {
    _received.clear();
    setState(() {
      _billGeneration++;
      _expanded = null;
      _customerLabel = null;
      _shopOverride = null;
      _phoneOverride = null;
      _invalidAmount = false;
      _invalidQty = false;
      _error = null;
    });
  }

  Future<void> _discard() async {
    if (_busy) return;
    final discard = await _confirm('Discard this bill?', 'Discard');
    if (!mounted || !discard) return;
    _notifier.reset();
    _clearLocalFields();
  }

  Future<void> _checkout() async {
    if (_busy || _invalidQty || (_invalidAmount && _draft.totalPaise > 0)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var customerPrompts = 0;
      while (true) {
        switch (_draft.nextSaveAction) {
          case SaveAction.blockedEmpty:
          case SaveAction.blockedCashShort:
            return;
          case SaveAction.requireCustomer:
            if (++customerPrompts > 1) return;
            final picked = await _pickCustomer(requiredForUdhaar: true);
            if (!mounted || !picked) return;
            continue;
          case SaveAction.showUpiConfirmSheet:
            final decision = await _sheet<UpiDecision>(
              UpiConfirmSheet(
                upiId: widget.upiId,
                payeeName: _shopOverride ?? widget.shopName,
                amountPaise: _draft.upiPayablePaise,
              ),
            );
            if (!mounted || decision == null) return;
            if (decision == UpiDecision.udhaar) {
              if (_draft.customerId == null) {
                final picked = await _pickCustomer(requiredForUdhaar: true);
                if (!mounted || !picked) return;
              }
              _notifier.setSelection(PaymentSelection.udhaar);
              _received.clear();
            }
          case SaveAction.saveDirectly:
            if (_draft.needsLargeAmountConfirm()) {
              final confirmed = await _confirm(
                'Save a bill for ${formatRupees(_draft.totalPaise)}?',
                'Save Bill',
              );
              if (!mounted || !confirmed) return;
            }
        }
        break;
      }
      // A full discount can leave a previously typed cash amount in the draft.
      if (_draft.totalPaise == 0) {
        _notifier.setSelection(PaymentSelection.cashFull);
        _received.clear();
        _invalidAmount = false;
      }
      final plan = _draft.plan;
      final CreatedBillResult bill;
      try {
        bill = await _notifier.saveBill(
          shopNameOverride: _shopOverride,
          ownerPhoneOverride: _phoneOverride,
        );
      } catch (_) {
        if (mounted) setState(() => _error = 'Could not save this bill. Try again.');
        return;
      }
      if (!mounted) return;
      _clearLocalFields();
      await showModalBottomSheet<void>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => BillSuccessSheet(bill: bill, plan: plan),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveToCatalog(int index) async {
    if (_busy || _invalidQty) return;
    FocusScope.of(context).unfocus();
    final line = _draft.lines[index];
    if (line.catalogItemId != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final db = ref.read(appDatabaseProvider);
      final id = await db.addCatalogItem(
        name: line.name,
        pricePaise: line.unitPricePaise,
        unit: line.unit,
        nowEpoch: ref.read(nowEpochProvider)(),
      );
      if (!mounted) return;
      _notifier.markLineSavedToCatalog(index, id);
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not add this item to the catalog.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggleLine(int index) {
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidQty = false;
      if (_expanded == index) {
        _expanded = null;
      } else {
        _expanded = index;
        final line = _draft.lines[index];
        _qty.text = _quantityText(line.qty);
        _unit.text = line.unit ?? '';
      }
    });
  }

  void _changeQty(int index, String text) {
    final qty = double.tryParse(text);
    final price = _draft.lines[index].unitPricePaise;
    if (qty == null || !qty.isFinite || qty <= 0 || !(qty * price).isFinite) {
      setState(() => _invalidQty = true);
      return;
    }
    setState(() => _invalidQty = false);
    _notifier.setLineQty(index, qty);
  }

  void _stepQty(int index, int step) {
    final qty = _draft.lines[index].qty + step;
    _qty.text = _quantityText(qty);
    _changeQty(index, _qty.text);
  }

  Widget _line(int index, DraftLine line) {
    final unit = line.unit;
    final quantity = [
      _quantityText(line.qty),
      ?unit,
    ].join(' ');
    final expanded = _expanded == index;
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => _toggleLine(index),
          title: Text(line.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: line.qty == 1 && unit == null
              ? null
              : Text('$quantity × ${formatRupees(line.unitPricePaise)}'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(formatRupees(line.lineTotalPaise)),
              IconButton(
                tooltip: 'Remove ${line.name}',
                onPressed: () {
                  setState(() {
                    _expanded = null;
                    _invalidQty = false;
                  });
                  _notifier.removeLineAt(index);
                },
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        if (expanded) ...[
          Row(
            children: [
              IconButton(
                tooltip: 'Decrease quantity',
                onPressed: line.qty > 1 ? () => _stepQty(index, -1) : null,
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: TextField(
                  controller: _qty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Qty'),
                  onChanged: (value) => _changeQty(index, value),
                ),
              ),
              IconButton(
                tooltip: 'Increase quantity',
                onPressed: () => _stepQty(index, 1),
                icon: const Icon(Icons.add),
              ),
              Expanded(
                child: TextField(
                  controller: _unit,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  onChanged: (value) {
                    final text = value.trim();
                    _notifier.setLineUnit(index, text.isEmpty ? null : text);
                  },
                ),
              ),
            ],
          ),
          if (_invalidQty)
            Text(
              'Enter a quantity greater than zero.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (line.catalogItemId == null)
            ActionChip(
              label: const Text('Save to catalog'),
              onPressed: _invalidQty ? null : () => _saveToCatalog(index),
            )
          else
            const Text('In catalog'),
        ],
      ],
    );
  }

  Widget _options(BillingDraft draft) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 6,
        children: [
          if (draft.customerId == null)
            ActionChip(
              label: const Text('+ Customer'),
              onPressed: () => _pickCustomer(),
            )
          else
            InputChip(
              label: Text(_customerLabel ?? 'Customer ${draft.customerId}'),
              onPressed: () => _pickCustomer(),
              onDeleted: () {
                setState(() => _customerLabel = null);
                _notifier.setCustomer(null);
              },
            ),
          ActionChip(
            label: Text(draft.discountValue > 0
                ? 'Discount ${formatRupees(draft.discountPaise)}'
                : '+ Discount'),
            onPressed: _discount,
          ),
          ActionChip(
            label: Text(draft.note == null ? '+ Note' : 'Edit Note'),
            onPressed: () => _edit(_Edit.note),
          ),
        ],
      ),
    );
  }

  Widget _payment(BillingDraft draft) {
    return PaymentControls(
      draft: draft,
      received: _received,
      invalidAmount: _invalidAmount,
      onSelectionChanged: (selection) {
        _received.clear();
        setState(() => _invalidAmount = false);
        _notifier.setSelection(selection);
      },
      onAmountChanged: (value) {
        final parsed = tryParseRupeesToPaise(value);
        setState(() => _invalidAmount = value.trim().isNotEmpty && parsed == null);
        _notifier.setCustomTendered(parsed);
      },
    );
  }

  Widget _summary(BillingDraft draft) {
    final action = draft.nextSaveAction;
    final blocked = _busy ||
        _invalidQty ||
        (_invalidAmount && draft.totalPaise > 0) ||
        action == SaveAction.blockedEmpty ||
        action == SaveAction.blockedCashShort;
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error case final message?)
          Text(message, style: TextStyle(color: theme.colorScheme.error)),
        if (draft.discountPaise > 0)
          Text(
            'Subtotal ${formatRupees(draft.subtotalPaise)} · '
            'Discount ${formatRupees(draft.discountPaise)}',
            style: theme.textTheme.bodySmall,
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Total ${formatRupees(draft.totalPaise)}',
                style: theme.textTheme.titleLarge,
              ),
            ),
            FilledButton(
              onPressed: blocked ? null : _checkout,
              child: Text(action == SaveAction.showUpiConfirmSheet
                  ? 'Show UPI QR'
                  : 'Save Bill'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(billingDraftProvider);
    final lastBillId = ref.watch(lastBillIdProvider).asData?.value;
    return PopScope(
      canPop: !_busy && (!widget.active || draft.lines.isEmpty),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy && widget.active && draft.lines.isNotEmpty) {
          _discard();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_shopOverride ?? widget.shopName),
          actions: [
            if (lastBillId != null)
              TextButton(
                onPressed: _busy ? null : () => widget.onOpenBill(lastBillId),
                child: const Text('Last bill'),
              ),
            PopupMenuButton<_Edit>(
              enabled: !_busy,
              onSelected: _edit,
              itemBuilder: (_) => const [
                PopupMenuItem(value: _Edit.note, child: Text('Add/Edit Note')),
                PopupMenuItem(
                  value: _Edit.overrides,
                  child: Text('Override Shop Name / Phone'),
                ),
              ],
            ),
          ],
        ),
        body: IgnorePointer(
          ignoring: _busy,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                final compact = height < 420;
                final lines = draft.lines;
                final hasPayment = draft.totalPaise > 0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.onOpenSettings case final openSettings?)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: compact ? height * 0.18 : double.infinity,
                        ),
                        child: SingleChildScrollView(
                          child: BackupBanner(onOpenSettings: openSettings),
                        ),
                      ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: height * (compact ? 0.30 : 0.27),
                      ),
                      child: SingleChildScrollView(
                        child: QuickEntry(key: ValueKey(_billGeneration)),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          if (lines.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Text(
                                'Enter an item name and amount to start a bill.',
                              ),
                            ),
                          for (int i = 0; i < lines.length; i++)
                            _line(i, lines[i]),
                          _options(draft),
                          if (compact && hasPayment) ...[
                            const Divider(),
                            _payment(draft),
                          ],
                        ],
                      ),
                    ),
                    if (height >= 160) const Divider(height: 1),
                    if (!compact && hasPayment)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: height * 0.44),
                        child: SingleChildScrollView(child: _payment(draft)),
                      ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: height * 0.24),
                      child: SingleChildScrollView(child: _summary(draft)),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

String _quantityText(double qty) => qty.toString().replaceFirst(RegExp(r'\.0$'), '');
