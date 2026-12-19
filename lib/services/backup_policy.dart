enum BackupHealth { never, fresh, amber, red }

BackupHealth backupHealth({int? lastBackupEpoch, required int nowEpoch}) {
  if (lastBackupEpoch == null) return BackupHealth.never;
  final age = nowEpoch - lastBackupEpoch;
  if (age < const Duration(days: 3).inSeconds) return BackupHealth.fresh;
  if (age < const Duration(days: 7).inSeconds) return BackupHealth.amber;
  return BackupHealth.red;
}

String backupAgeText({int? lastBackupEpoch, required int nowEpoch}) {
  if (lastBackupEpoch == null) return 'Never';
  final days = (nowEpoch - lastBackupEpoch) ~/ Duration.secondsPerDay;
  if (days < 1) return 'Today';
  if (days == 1) return '1 day ago';
  return '$days days ago';
}

bool shouldShowBackupBanner({
  required int activeBillCount,
  required BackupHealth health,
}) => activeBillCount > 0 && health != BackupHealth.fresh;

String backupFileName(DateTime local) {
  final year = local.year.toString().padLeft(4, '0');
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return 'shopbill-backup-$year$month$day-$hour$minute.db.gz';
}

String safetyCopyFileName(int nowEpoch) => 'pre-restore-$nowEpoch.db.gz';

List<String> safetyCopiesToDelete(List<String> fileNames, {int keep = 2}) {
  final pattern = RegExp(r'^pre-restore-(\d+)\.db\.gz$');
  final copies = <({String name, BigInt epoch})>[];
  for (final name in fileNames) {
    final match = pattern.firstMatch(name);
    if (match == null) continue;
    copies.add((name: name, epoch: BigInt.parse(match.group(1)!)));
  }
  copies.sort((a, b) => b.epoch.compareTo(a.epoch));
  return [for (final copy in copies.skip(keep)) copy.name];
}

enum BackupCompat { ok, backupNewer, backupOlder }

BackupCompat checkBackupCompatibility({
  required int backupUserVersion,
  required int appSchemaVersion,
}) {
  if (backupUserVersion > appSchemaVersion) return BackupCompat.backupNewer;
  if (backupUserVersion < appSchemaVersion) return BackupCompat.backupOlder;
  return BackupCompat.ok;
}

String compatMessage(BackupCompat compatibility) => switch (compatibility) {
  BackupCompat.ok => '',
  BackupCompat.backupNewer =>
    'This backup was made by a newer version of the app. Update the app first.',
  BackupCompat.backupOlder =>
    'This backup is from an older version and cannot be restored yet.',
};
