import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/services/backup_policy.dart';

void main() {
  const now = 1700000000;
  const hour = Duration.secondsPerHour;
  const day = Duration.secondsPerDay;

  test('backup health covers missing, future, and the warning thresholds', () {
    expect(backupHealth(nowEpoch: now), BackupHealth.never);
    expect(backupHealth(lastBackupEpoch: now + day, nowEpoch: now), BackupHealth.fresh);
    expect(backupHealth(lastBackupEpoch: now - (2 * day + 23 * hour), nowEpoch: now), BackupHealth.fresh);
    expect(backupHealth(lastBackupEpoch: now - 3 * day, nowEpoch: now), BackupHealth.amber);
    expect(backupHealth(lastBackupEpoch: now - 7 * day + 1, nowEpoch: now), BackupHealth.amber);
    expect(backupHealth(lastBackupEpoch: now - 7 * day, nowEpoch: now), BackupHealth.red);
  });

  test('age labels use whole elapsed days', () {
    expect(backupAgeText(nowEpoch: now), 'Never');
    expect(backupAgeText(lastBackupEpoch: now + day, nowEpoch: now), 'Today');
    expect(backupAgeText(lastBackupEpoch: now - day + 1, nowEpoch: now), 'Today');
    expect(backupAgeText(lastBackupEpoch: now - day, nowEpoch: now), '1 day ago');
    expect(backupAgeText(lastBackupEpoch: now - 2 * day, nowEpoch: now), '2 days ago');
  });

  test('reminder needs an active bill and stale or missing backup', () {
    for (final health in BackupHealth.values) {
      expect(shouldShowBackupBanner(activeBillCount: 0, health: health), isFalse);
      expect(
        shouldShowBackupBanner(activeBillCount: 1, health: health),
        health != BackupHealth.fresh,
      );
    }
  });

  test('file names use zero-padded local fields and safety epoch seconds', () {
    expect(backupFileName(DateTime(2026, 1, 5, 7, 9)), 'shopbill-backup-20260105-0709.db.gz');
    expect(safetyCopyFileName(now), 'pre-restore-1700000000.db.gz');
  });

  test('safety pruning keeps the newest two and ignores unrelated names', () {
    final names = [for (final epoch in [2, 25, 1, 12, 8]) safetyCopyFileName(epoch)];
    expect(safetyCopiesToDelete([]), isEmpty);
    expect(safetyCopiesToDelete(names.take(1).toList()), isEmpty);
    expect(safetyCopiesToDelete(names.take(2).toList()), isEmpty);
    final oldCopies = [for (final epoch in [8, 2, 1]) safetyCopyFileName(epoch)];
    expect(safetyCopiesToDelete(names), oldCopies);
    expect(safetyCopiesToDelete([...names, 'pre-restore-99.db', 'other.db.gz', 'pre-restore--40.db.gz']), oldCopies);
    expect(safetyCopiesToDelete(names, keep: 0), [names[1], names[3], ...oldCopies]);
  });

  test('only the app schema version is compatible', () {
    expect(checkBackupCompatibility(backupUserVersion: 2, appSchemaVersion: 2), BackupCompat.ok);
    expect(checkBackupCompatibility(backupUserVersion: 3, appSchemaVersion: 2), BackupCompat.backupNewer);
    expect(checkBackupCompatibility(backupUserVersion: 1, appSchemaVersion: 2), BackupCompat.backupOlder);
    expect(compatMessage(BackupCompat.backupNewer), contains('Update the app first.'));
    expect(compatMessage(BackupCompat.backupOlder), contains('older version'));
  });
}
