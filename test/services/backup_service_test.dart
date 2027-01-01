import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:shopbill/db/app_database.dart';
import 'package:shopbill/domain/checkout_payment_plan.dart';
import 'package:shopbill/services/backup_policy.dart';
import 'package:shopbill/services/backup_service.dart';

import '../db/test_helpers.dart';

void main() {
  late Directory directory;
  late List<AppDatabase> databases;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('shopbill_backup_test_');
    databases = [];
  });

  tearDown(() async {
    for (final db in databases) {
      await db.close();
    }
    await directory.delete(recursive: true);
  });

  AppDatabase openAt(String filePath) {
    final db = AppDatabase(NativeDatabase(File(filePath)));
    databases.add(db);
    return db;
  }

  Future<AppDatabase> seedDatabase(String fileName, String name) async {
    final db = openAt(path.join(directory.path, fileName));
    await seedShop(db);
    await db.updateShopProfile(shopName: name, billPrefix: 'INV-', nowEpoch: testEpoch);
    final customerId = await addCustomer(db, '$name Customer');
    await db.createBillWithPayments(
      nowEpoch: testEpoch,
      items: [item('$name Tea', 1000)],
      customerId: customerId,
      plan: CheckoutPaymentPlan.compute(
        billTotalPaise: 1000,
        tenderedPaise: 1000,
        customerId: customerId,
        mode: PaymentMode.cash,
      ),
    );
    return db;
  }

  Future<File> snapshot(AppDatabase db) => createBackupGz(
    db: db,
    outDir: Directory(path.join(directory.path, "shop's backups")),
    fileName: backupFileName(DateTime(2026, 1, 5, 7, 9)),
  );

  test('a compressed snapshot includes current WAL data and has the required schema', () async {
    final db = await seedDatabase('live.db', 'Corner Shop');
    final gz = await snapshot(db);
    expect(await File('${gz.path}.tmp').exists(), isFalse);
    final raw = await File(path.join(directory.path, 'raw.db')).writeAsBytes(
      gzip.decode(await gz.readAsBytes()),
    );
    final preview = await inspectBackup(raw);
    expect(preview.integrityOk, isTrue);
    expect(preview.userVersion, db.schemaVersion);
    expect(preview.shopName, 'Corner Shop');
    expect(preview.activeBillCount, 1);
    expect(preview.customerCount, 1);
    expect(preview.hasRequiredTables, isTrue);
    expect(preview.hasRequiredTriggers, isTrue);
    expect(preview.sizeBytes, await raw.length());
  });

  test('preparation accepts gzip and raw SQLite, and rejects invalid input', () async {
    final db = await seedDatabase('live.db', 'Corner Shop');
    final gzBytes = await (await snapshot(db)).readAsBytes();
    final rawBytes = Uint8List.fromList(gzip.decode(gzBytes));
    final work = Directory(path.join(directory.path, 'work'));
    for (final bytes in [gzBytes, rawBytes]) {
      final candidate = await prepareBackupFile(bytes: bytes, workDir: work);
      expect(path.basename(candidate.path), 'restore_candidate.db');
      expect(await candidate.readAsBytes(), rawBytes);
    }
    for (final bytes in [<int>[1, 2, 3], <int>[], <int>[0x1f, 0x8b]]) {
      await expectLater(
        prepareBackupFile(bytes: Uint8List.fromList(bytes), workDir: work),
        throwsFormatException,
      );
    }
    expect(await File(path.join(work.path, 'restore_candidate.db')).exists(), isFalse);
  });

  test('inspection reports corrupt SQLite files as invalid backups', () async {
    final db = await seedDatabase('live.db', 'Corner Shop');
    final bytes = gzip.decode(await (await snapshot(db)).readAsBytes());
    final corrupt = await File(path.join(directory.path, 'corrupt.db')).writeAsBytes(bytes.take(16).toList());
    await expectLater(inspectBackup(corrupt), throwsFormatException);
  });

  test('a closed database reopens with the replacement data after a swap', () async {
    final source = await seedDatabase('source.db', 'Source Shop');
    final target = await seedDatabase('target.db', 'Target Shop');
    final targetPath = await liveDatabasePath(target);
    final candidate = await prepareBackupFile(
      bytes: await (await snapshot(source)).readAsBytes(),
      workDir: Directory(path.join(directory.path, 'work')),
    );
    await target.close();
    await replaceLiveDatabase(livePath: targetPath, restoredDb: candidate);
    final reopened = openAt(targetPath);
    expect((await reopened.select(reopened.shopProfile).getSingle()).shopName, 'Source Shop');
    expect((await reopened.select(reopened.customers).getSingle()).name, 'Source Shop Customer');
    expect((await reopened.select(reopened.billItems).getSingle()).itemName, 'Source Shop Tea');
    expect(await File('$targetPath.restore_tmp').exists(), isFalse);
  });

  test('liveDatabasePath returns the existing file for the open database', () async {
    final expected = path.join(directory.path, 'live.db');
    final db = openAt(expected);
    final actual = await liveDatabasePath(db);
    expect(await File(actual).exists(), isTrue);
    expect(await File(actual).resolveSymbolicLinks(), await File(expected).resolveSymbolicLinks());
  });

  test('creating four safety copies keeps the newest two', () async {
    final db = await seedDatabase('live.db', 'Corner Shop');
    final safety = Directory(path.join(directory.path, 'safety_copies'));
    for (final epoch in [testEpoch, testEpoch + 1, testEpoch + 3, testEpoch + 2]) {
      await createSafetyCopy(db: db, safetyDir: safety, nowEpoch: epoch);
    }
    final names = await safety.list().map((file) => path.basename(file.path)).toList();
    expect(names, unorderedEquals([safetyCopyFileName(testEpoch + 2), safetyCopyFileName(testEpoch + 3)]));
  });

  test('inspection flags a backup missing a required accounting trigger', () async {
    final filePath = path.join(directory.path, 'missing_trigger.db');
    final db = openAt(filePath);
    await seedShop(db);
    await db.customStatement('DROP TRIGGER trg_bills_immutable');
    await db.close();

    final preview = await inspectBackup(File(filePath));
    expect(preview.integrityOk, isTrue);
    expect(preview.hasRequiredTables, isTrue);
    expect(preview.hasRequiredTriggers, isFalse);
  });

  test('prepareBackupFile rejects oversized compressed and decompressed inputs', () async {
    final work = Directory(path.join(directory.path, 'oversized_work'));
    final tooBig = Uint8List(maxBackupCompressedBytes + 1);
    await expectLater(
      prepareBackupFile(bytes: tooBig, workDir: work),
      throwsMessage('too large'),
    );

    final gzipped = Uint8List.fromList(gzip.encode(Uint8List(2048)));
    await expectLater(
      prepareBackupFile(
        bytes: gzipped,
        workDir: work,
        maxDecompressedBytes: 1024,
      ),
      throwsMessage('too large'),
    );
  });
}
