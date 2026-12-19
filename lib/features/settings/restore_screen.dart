// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../db/app_database.dart';
import '../../providers/app_providers.dart';
import '../../services/backup_service.dart';
import '../shared/app_spacing.dart';

class RestoreRequest {
  const RestoreRequest({
    required this.candidate,
    required this.safetyCopy,
    required this.livePath,
  });

  final File candidate;
  final File safetyCopy;
  final String livePath;
}

class RestoreScreen extends ConsumerStatefulWidget {
  const RestoreScreen({super.key, required this.request});

  final RestoreRequest request;

  @override
  ConsumerState<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends ConsumerState<RestoreScreen> {
  @override
  void initState() {
    super.initState();
    // The first frame unmounts the home shell and its stream builders.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restore();
    });
  }

  AppDatabase _openFreshDatabase() {
    ref.invalidate(appDatabaseProvider);
    ref.invalidate(billingDraftProvider);
    ref.invalidate(lastBillIdProvider);
    return ref.read(appDatabaseProvider);
  }

  Future<void> _verify(AppDatabase db) async {
    final integrity = await db.customSelect('PRAGMA integrity_check').get();
    if (integrity.length != 1 || integrity.single.read<String>('integrity_check') != 'ok') {
      throw StateError('Database integrity check failed.');
    }
    final profile = await (db.select(db.shopProfile)..where((shop) => shop.id.equals(1)))
        .getSingleOrNull();
    if (profile == null) throw StateError('Shop profile is missing.');
  }

  Future<void> _restore() async {
    final request = widget.request;
    ref.invalidate(shopProfileProvider);
    ref.invalidate(lastBillIdProvider);
    ref.invalidate(activeBillCountProvider);
    ref.invalidate(databaseSummaryProvider);
    ref.invalidate(catalogItemsProvider);
    var db = ref.read(appDatabaseProvider);
    try {
      await db.close();
    } catch (_) {
      await _finish(
        title: 'Restore could not start',
        message: 'The current database could not be closed. Restart ShopBill before trying again.',
        canReturnToBilling: false,
      );
      return;
    }

    try {
      await replaceLiveDatabase(livePath: request.livePath, restoredDb: request.candidate);
      db = _openFreshDatabase();
      await _verify(db);
    } catch (_) {
      try {
        await db.close();
        final safetyDatabase = await prepareBackupFile(
          bytes: await request.safetyCopy.readAsBytes(),
          workDir: Directory(path.join(request.candidate.parent.path, 'rollback')),
        );
        await replaceLiveDatabase(livePath: request.livePath, restoredDb: safetyDatabase);
        db = _openFreshDatabase();
        await _verify(db);
      } catch (_) {
        await _finish(
          title: 'Restore failed',
          message: 'ShopBill could not recover the previous database. '
              'Your safety copy is ${path.basename(request.safetyCopy.path)}.',
          canReturnToBilling: false,
        );
        return;
      }
      await _finish(
        title: 'Restore failed',
        message: 'ShopBill recovered your previous data from the safety copy.',
        canReturnToBilling: true,
      );
      return;
    }

    await _finish(
      title: 'Backup restored',
      message: 'Your shop data was restored. The previous data is in a safety copy.',
      canReturnToBilling: true,
    );
  }

  Future<void> _finish({
    required String title,
    required String message,
    required bool canReturnToBilling,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope<void>(
        canPop: false,
        child: AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    if (mounted) Navigator.pop(context, canReturnToBilling);
  }

  @override
  Widget build(BuildContext context) => const PopScope<bool>(
    canPop: false,
    child: Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.field,
          children: [CircularProgressIndicator(), Text('Restoring…')],
        ),
      ),
    ),
  );
}
