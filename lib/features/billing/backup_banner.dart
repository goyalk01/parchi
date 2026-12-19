// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../services/backup_policy.dart';
import '../shared/app_spacing.dart';

class BackupBanner extends ConsumerWidget {
  const BackupBanner({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final billCount = ref.watch(activeBillCountProvider).asData?.value ?? 0;
    if (billCount == 0) return const SizedBox.shrink();
    final backup = ref.watch(lastBackupEpochProvider).asData;
    if (backup == null) return const SizedBox.shrink();

    final nowEpoch = ref.read(nowEpochProvider)();
    final health = backupHealth(lastBackupEpoch: backup.value, nowEpoch: nowEpoch);
    if (!shouldShowBackupBanner(activeBillCount: billCount, health: health)) {
      return const SizedBox.shrink();
    }
    final dismissed = ref.watch(backupBannerDismissedProvider);
    final age = backupAgeText(lastBackupEpoch: backup.value, nowEpoch: nowEpoch);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final amber = health == BackupHealth.amber;
    final background = amber
        ? theme.bannerTheme.backgroundColor ?? colors.tertiaryContainer
        : colors.errorContainer;
    final foreground = amber
        ? theme.bannerTheme.contentTextStyle?.color ?? colors.onTertiaryContainer
        : colors.onErrorContainer;

    return Visibility(
      visible: !dismissed,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: Material(
        color: background,
        child: Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: onOpenSettings,
                style: TextButton.styleFrom(
                  foregroundColor: foreground,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.compact),
                ),
                child: Text('Last backup: $age. Back up now'),
              ),
            ),
            TextFieldTapRegion(
              child: IconButton(
                onPressed: ref.read(backupBannerDismissedProvider.notifier).dismiss,
                tooltip: 'Dismiss backup reminder',
                color: foreground,
                icon: const Icon(Icons.close),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
