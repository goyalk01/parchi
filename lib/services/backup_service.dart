import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:sqlite3/sqlite3.dart';

import '../db/app_database.dart';
import 'backup_policy.dart';

const backupsCacheFolder = 'backups_cache';
const maxBackupCompressedBytes = 25 * 1024 * 1024;
const maxBackupDecompressedBytes = 100 * 1024 * 1024;
const _invalidBackup = FormatException('This file is not a ShopBill backup.');
const _backupTooLarge = FormatException('This backup file is too large to restore.');

Future<String> liveDatabasePath(AppDatabase db) async {
  final row = await db.customSelect(
    "SELECT file FROM pragma_database_list WHERE name = 'main'",
  ).getSingle();
  return row.read<String>('file');
}

Future<File> createBackupGz({
  required AppDatabase db,
  required Directory outDir,
  required String fileName,
}) async {
  await outDir.create(recursive: true);
  final output = File(path.join(outDir.path, fileName));
  final snapshot = File('${output.path}.tmp');
  final compressed = File('${output.path}.writing');
  try {
    if (await snapshot.exists()) await snapshot.delete();
    final sqlPath = snapshot.path.replaceAll("'", "''");
    await db.customStatement("VACUUM INTO '$sqlPath'");
    final bytes = await snapshot.readAsBytes();
    await compressed.writeAsBytes(gzip.encode(bytes), flush: true);
    return await compressed.rename(output.path);
  } finally {
    if (await snapshot.exists()) await snapshot.delete();
    if (await compressed.exists()) await compressed.delete();
  }
}

class BackupPreview {
  const BackupPreview({
    required this.userVersion,
    required this.integrityOk,
    required this.shopName,
    required this.activeBillCount,
    required this.customerCount,
    required this.sizeBytes,
    required this.hasRequiredTables,
    required this.hasRequiredTriggers,
  });

  final int userVersion;
  final bool integrityOk;
  final String? shopName;
  final int activeBillCount;
  final int customerCount;
  final int sizeBytes;
  final bool hasRequiredTables;
  final bool hasRequiredTriggers;
}

const _requiredTables = {
  'shop_profile',
  'customers',
  'catalog_items',
  'bills',
  'bill_items',
  'payments',
};

const _requiredTriggers = {
  'trg_payments_match_bill_customer',
  'trg_payments_validate_bill',
  'trg_payments_match_source_bill_customer',
  'trg_payments_immutable',
  'trg_bills_immutable',
};

Future<BackupPreview> inspectBackup(File dbFile) async {
  Database? opened;
  try {
    final size = await dbFile.length();
    if (size < 100) throw _invalidBackup;
    final db = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
    opened = db;
    final version = db.select('PRAGMA user_version').single['user_version'] as int;
    final integrity = db.select('PRAGMA integrity_check');
    final ok = integrity.length == 1 && integrity.single['integrity_check'] == 'ok';
    final tables = db.select("SELECT name FROM sqlite_master WHERE type = 'table'");
    final names = {for (final row in tables) row['name'] as String};
    final hasTables = names.containsAll(_requiredTables);
    final triggers = db.select("SELECT name FROM sqlite_master WHERE type = 'trigger'");
    final triggerNames = {for (final row in triggers) row['name'] as String};
    final hasTriggers = triggerNames.containsAll(_requiredTriggers);
    String? shopName;
    var billCount = 0;
    var customerCount = 0;
    if (ok && hasTables && hasTriggers) {
      final shop = db.select('SELECT shop_name FROM shop_profile WHERE id = 1');
      if (shop.isNotEmpty) shopName = shop.single['shop_name'] as String?;
      billCount = db.select(
        "SELECT COUNT(*) AS count FROM bills WHERE status = 'active'",
      ).single['count'] as int;
      customerCount = db.select(
        'SELECT COUNT(*) AS count FROM customers',
      ).single['count'] as int;
    }
    return BackupPreview(
      userVersion: version,
      integrityOk: ok,
      shopName: shopName,
      activeBillCount: billCount,
      customerCount: customerCount,
      sizeBytes: size,
      hasRequiredTables: hasTables,
      hasRequiredTriggers: hasTriggers,
    );
  } catch (_) {
    throw _invalidBackup;
  } finally {
    opened?.close();
  }
}

bool _hasSqliteHeader(List<int> bytes) {
  final header = 'SQLite format 3\u0000'.codeUnits;
  if (bytes.length < header.length) return false;
  for (var i = 0; i < header.length; i++) {
    if (bytes[i] != header[i]) return false;
  }
  return true;
}

Future<File> prepareBackupFile({
  required Uint8List bytes,
  required Directory workDir,
  int maxCompressedBytes = maxBackupCompressedBytes,
  int maxDecompressedBytes = maxBackupDecompressedBytes,
}) async {
  if (bytes.lengthInBytes > maxCompressedBytes) throw _backupTooLarge;
  await workDir.create(recursive: true);
  final candidate = File(path.join(workDir.path, 'restore_candidate.db'));
  if (await candidate.exists()) await candidate.delete();
  await _deleteDatabaseSidecars(candidate.path);
  final List<int> decoded;
  if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
    try {
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in gzip.decoder.bind(Stream<List<int>>.value(bytes))) {
        total += chunk.length;
        if (total > maxDecompressedBytes) throw _backupTooLarge;
        builder.add(chunk);
      }
      decoded = builder.takeBytes();
    } on FormatException {
      rethrow;
    } catch (_) {
      throw _invalidBackup;
    }
  } else {
    if (bytes.lengthInBytes > maxDecompressedBytes) throw _backupTooLarge;
    decoded = bytes;
  }
  if (!_hasSqliteHeader(decoded)) throw _invalidBackup;
  return candidate.writeAsBytes(decoded, flush: true);
}

Future<File> createSafetyCopy({
  required AppDatabase db,
  required Directory safetyDir,
  required int nowEpoch,
}) async {
  final backup = await createBackupGz(
    db: db,
    outDir: safetyDir,
    fileName: safetyCopyFileName(nowEpoch),
  );
  final names = await safetyDir.list(followLinks: false)
      .where((entry) => entry is File)
      .map((entry) => path.basename(entry.path))
      .toList();
  for (final name in safetyCopiesToDelete(names, keep: 2)) {
    await File(path.join(safetyDir.path, name)).delete();
  }
  return backup;
}

Future<void> replaceLiveDatabase({
  required String livePath,
  required File restoredDb,
}) async {
  final temporary = File('$livePath.restore_tmp');
  try {
    await restoredDb.copy(temporary.path);
    await _deleteDatabaseSidecars(livePath);
    await temporary.rename(livePath);
  } finally {
    if (await temporary.exists()) await temporary.delete();
  }
}

Future<void> _deleteDatabaseSidecars(String databasePath) async {
  for (final suffix in ['-wal', '-shm']) {
    final sidecar = File('$databasePath$suffix');
    if (await sidecar.exists()) await sidecar.delete();
  }
}
