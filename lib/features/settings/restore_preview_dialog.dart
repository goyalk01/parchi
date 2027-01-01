// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import '../../db/ledger_types.dart';
import '../../services/backup_policy.dart';
import '../../services/backup_service.dart';
import '../shared/app_spacing.dart';

class RestorePreviewDialog extends StatelessWidget {
  const RestorePreviewDialog({
    super.key,
    required this.fileName,
    required this.fileSize,
    required this.preview,
    required this.current,
    required this.currentShopName,
    required this.compatibility,
  });

  final String fileName;
  final int fileSize;
  final BackupPreview preview;
  final DatabaseSummary current;
  final String currentShopName;
  final BackupCompat compatibility;

  String? get _rejection {
    if (!preview.integrityOk) return 'This backup failed the database integrity check.';
    if (!preview.hasRequiredTables) return 'This backup is missing required ShopBill tables.';
    if (!preview.hasRequiredTriggers) {
      return 'This backup is missing required accounting safeguards.';
    }
    if (compatibility != BackupCompat.ok) return compatMessage(compatibility);
    return null;
  }

  TableRow _row(String label, String currentValue, String backupValue, {TextStyle? style}) {
    return TableRow(
      children: [
        for (final value in [label, currentValue, backupValue])
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.compact, bottom: AppSpacing.compact),
            child: Text(value, style: style),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rejection = _rejection;
    final hasCounts = preview.integrityOk &&
        preview.hasRequiredTables &&
        preview.hasRequiredTriggers;
    return AlertDialog(
      scrollable: true,
      title: const Text('Review backup'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.compact,
        children: [
          Text(fileName),
          Text('$fileSize bytes'),
          Table(
            children: [
              _row('', 'This phone', 'Backup', style: theme.textTheme.titleSmall),
              _row('Shop', currentShopName, preview.shopName ?? '—'),
              _row('Active bills', '${current.activeBillCount}', hasCounts ? '${preview.activeBillCount}' : '—'),
              _row('Customers', '${current.customerCount}', hasCounts ? '${preview.customerCount}' : '—'),
            ],
          ),
          if (rejection != null)
            Text(rejection, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(rejection == null ? 'Cancel' : 'Close'),
        ),
        if (rejection == null)
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            child: const Text('Replace my data'),
          ),
      ],
    );
  }
}
