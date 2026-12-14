// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/ledger_types.dart';
import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import '../../services/receipt_data.dart';
import '../receipts/receipt_actions.dart';
import '../receipts/receipt_widget.dart';

class BillDetailScreen extends ConsumerStatefulWidget {
  const BillDetailScreen({super.key, required this.billId});

  final int billId;

  @override
  ConsumerState<BillDetailScreen> createState() => _BillDetailScreenState();
}

class _BillDetailScreenState extends ConsumerState<BillDetailScreen> {
  late Future<ReceiptData> _receipt;
  bool _voiding = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _receipt = _load();
  }

  Future<ReceiptData> _load() => loadReceiptData(
    ref.read(appDatabaseProvider),
    widget.billId,
    nowEpoch: ref.read(nowEpochProvider)(),
  );

  void _reload() {
    setState(() {
      _receipt = _load();
    });
  }

  Future<void> _duplicate(ReceiptData bill) async {
    final draft = ref.read(billingDraftProvider);
    if (draft.lines.isNotEmpty || draft.customerId != null ||
        draft.note != null || draft.discountValue > 0) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace the current draft?'),
          content: const Text('Your unsaved bill will be discarded.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace draft'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }
    Navigator.pop(context, bill);
  }

  Future<void> _voidBill() async {
    if (_voiding || _exporting) return;
    setState(() => _voiding = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final preview = await db.getVoidPreview(widget.billId);
      if (!mounted) return;
      if (!preview.isAlreadyVoid) {
        final alsoVoidAdvance = await showDialog<bool>(
          context: context,
          builder: (_) => _VoidDialog(preview: preview),
        );
        // Cancel returns null. False means confirm and keep any advance.
        if (!mounted || alsoVoidAdvance == null) return;
        await db.voidBill(widget.billId, alsoVoidAdvance: alsoVoidAdvance);
      }
      if (mounted) _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not void the bill. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _voiding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bill details')),
      body: FutureBuilder<ReceiptData>(
        future: _receipt,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final bill = snapshot.data;
          if (bill == null) {
            return Center(
              child: TextButton(
                onPressed: _reload,
                child: const Text('Could not load this bill. Retry'),
              ),
            );
          }
          final busy = _voiding || _exporting;
          return SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(child: ReceiptWidget(data: bill)),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ReceiptActions(
                          billId: bill.billId,
                          enabled: !_voiding,
                          onBusyChanged: (value) => setState(() => _exporting = value),
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            TextButton.icon(
                              onPressed: busy ? null : () => _duplicate(bill),
                              icon: const Icon(Icons.copy_outlined),
                              label: const Text('Duplicate as New Bill'),
                            ),
                            if (bill.status == 'active')
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: Theme.of(context).colorScheme.error,
                                ),
                                onPressed: busy ? null : _voidBill,
                                child: const Text('Void Bill'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _VoidDialog extends StatefulWidget {
  const _VoidDialog({required this.preview});

  final VoidPreview preview;

  @override
  State<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends State<_VoidDialog> {
  bool _alsoVoidAdvance = false;

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final payments = formatRupees(preview.billPaymentsToReversePaise);
    final advance = formatRupees(preview.linkedAdvancePaise);
    return AlertDialog(
      scrollable: true,
      title: Text('Void bill ${preview.billNumber}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Payments to reverse: $payments'),
          const Text('This cannot be undone.'),
          if (preview.linkedAdvancePaise > 0) ...[
            const SizedBox(height: 12),
            Text('The $advance advance stays in khata unless you select it below.'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _alsoVoidAdvance,
              title: Text('Also void the $advance advance from this bill'),
              onChanged: (value) => setState(() => _alsoVoidAdvance = value == true),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: () => Navigator.pop(context, _alsoVoidAdvance),
          child: const Text('Confirm Void'),
        ),
      ],
    );
  }
}
