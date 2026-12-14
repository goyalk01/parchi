// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../services/receipt_data.dart';

class ReceiptActions extends ConsumerStatefulWidget {
  const ReceiptActions({
    super.key,
    required this.billId,
    this.onSuccessSheet = false,
    this.enabled = true,
    this.onBusyChanged,
  });

  final int billId;
  final bool onSuccessSheet;
  final bool enabled;
  final ValueChanged<bool>? onBusyChanged;

  @override
  ConsumerState<ReceiptActions> createState() => _ReceiptActionsState();
}

class _ReceiptActionsState extends ConsumerState<ReceiptActions> {
  bool _busy = false;
  String? _message;

  Future<void> _export({required bool share}) async {
    if (_busy || !widget.enabled) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    widget.onBusyChanged?.call(true);
    try {
      final service = ref.read(receiptImageServiceProvider);
      final data = await loadReceiptData(
        ref.read(appDatabaseProvider),
        widget.billId,
        nowEpoch: ref.read(nowEpochProvider)(),
      );
      if (!mounted) return;
      final png = await service.renderReceiptPng(data);
      if (!mounted) return;
      if (share) {
        await service.shareReceiptPng(png.file);
      } else {
        final saved = await service.saveReceiptToDownloads(png.bytes, data.billNumber);
        if (mounted && saved) setState(() => _message = 'Receipt saved.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Could not export the receipt. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && !_busy;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: enabled ? () => _export(share: true) : null,
              icon: const Icon(Icons.share_outlined),
              label: Text(widget.onSuccessSheet ? 'Share Receipt (PNG)' : 'Share PNG'),
            ),
            OutlinedButton.icon(
              onPressed: enabled ? () => _export(share: false) : null,
              icon: const Icon(Icons.download_outlined),
              label: Text(widget.onSuccessSheet ? 'Download' : 'Download PNG'),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_message case final message?) Text(message),
      ],
    );
  }
}
