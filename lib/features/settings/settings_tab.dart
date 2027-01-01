// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:file_saver/file_saver.dart' show MimeType;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart' show getApplicationSupportDirectory;
import 'package:share_plus/share_plus.dart' show ShareResultStatus;

import '../../db/ledger_types.dart';
import '../../providers/app_providers.dart';
import '../../services/backup_file_picker.dart';
import '../../services/backup_policy.dart';
import '../../services/backup_service.dart';
import '../../services/local_file_exports.dart';
import '../shared/app_spacing.dart';
import 'catalog_screen.dart';
import 'restore_preview_dialog.dart';
import 'restore_screen.dart';
import 'shop_profile_screen.dart';

class SettingsTab extends ConsumerStatefulWidget {
  const SettingsTab({
    super.key,
    required this.profile,
    required this.onBusyChanged,
    required this.onRestore,
  });

  final ShopProfileView profile;
  final ValueChanged<bool> onBusyChanged;
  final Future<void> Function(RestoreRequest request) onRestore;

  @override
  ConsumerState<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<SettingsTab> {
  bool _busy = false;

  void _setBusy(bool busy) {
    setState(() => _busy = busy);
    widget.onBusyChanged(busy);
  }

  void _message(String message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );

  Future<void> _recordBackup(int epoch) async {
    try {
      final preferences = await ref.read(preferencesProvider.future);
      final stored = await preferences.setString(lastBackupEpochKey, '$epoch');
      if (!stored) throw StateError('Could not write the backup date.');
      if (mounted) ref.invalidate(lastBackupEpochProvider);
    } catch (_) {
      if (mounted) _message('The backup file was created, but its date could not be saved.');
    }
  }

  Future<void> _exportBackup({required bool share}) async {
    if (_busy) return;
    _setBusy(true);
    try {
      final db = ref.read(appDatabaseProvider);
      final nowEpoch = ref.read(nowEpochProvider);
      final local = DateTime.fromMillisecondsSinceEpoch(nowEpoch() * 1000);
      final file = await createBackupGz(
        db: db,
        outDir: await temporarySubdirectory(backupsCacheFolder),
        fileName: backupFileName(local),
      );
      if (!mounted) return;
      final createdEpoch = nowEpoch();
      if (share) {
        final result = await shareLocalFile(file, mimeType: 'application/gzip');
        if (!mounted) return;
        if (result.status != ShareResultStatus.dismissed) {
          await _recordBackup(createdEpoch);
        } else {
          _message('Backup share cancelled');
        }
      } else {
        final saved = await saveLocalFileToDownloads(
          name: path.basenameWithoutExtension(file.path),
          bytes: await file.readAsBytes(),
          fileExtension: 'gz',
          mimeType: MimeType.other,
        );
        if (!mounted) return;
        if (!saved) {
          _message('Backup not saved');
          return;
        }
        await _recordBackup(createdEpoch);
        if (mounted) _message('Backup saved.');
      }
    } catch (_) {
      if (mounted) _message('Could not export the backup. Try again.');
    } finally {
      if (mounted) _setBusy(false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    _setBusy(true);
    Directory? workDir;
    try {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore from backup file'),
          content: const Text(
            'This replaces ALL data on this phone with the data from the backup '
            'file. A safety copy of the current data is kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Choose file'),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
      final picked = await pickBackupFile();
      if (!mounted || picked == null) return;
      final db = ref.read(appDatabaseProvider);
      final workRoot = await temporarySubdirectory('restore_work');
      await workRoot.create(recursive: true);
      workDir = await workRoot.createTemp('restore_');
      final candidate = await prepareBackupFile(bytes: picked.bytes, workDir: workDir);
      final preview = await inspectBackup(candidate);
      final current = await db.readDatabaseSummary();
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (_) => RestorePreviewDialog(
          fileName: picked.name,
          fileSize: picked.bytes.lengthInBytes,
          preview: preview,
          current: current,
          currentShopName: widget.profile.shopName,
          compatibility: checkBackupCompatibility(
            backupUserVersion: preview.userVersion,
            appSchemaVersion: db.schemaVersion,
          ),
        ),
      );
      if (!mounted || replace != true) return;
      final nowEpoch = ref.read(nowEpochProvider)();
      final livePath = await liveDatabasePath(db);
      if (livePath.isEmpty) throw StateError('Could not find the database file.');
      final support = await getApplicationSupportDirectory();
      final safetyCopy = await createSafetyCopy(
        db: db,
        safetyDir: Directory(path.join(support.path, 'safety_copies')),
        nowEpoch: nowEpoch,
      );
      if (!await safetyCopy.exists()) {
        if (mounted) _message('Could not keep the safety copy. Check the phone clock and try again.');
        return;
      }
      if (!mounted) return;
      await widget.onRestore(
        RestoreRequest(candidate: candidate, safetyCopy: safetyCopy, livePath: livePath),
      );
    } on FormatException catch (error) {
      if (mounted) _message(error.message);
    } catch (_) {
      if (mounted) _message('Could not prepare the restore. Your data is unchanged.');
    } finally {
      if (workDir != null) {
        try {
          await workDir.delete(recursive: true);
        } on FileSystemException {
          // The OS can evict this cache directory while the picker is open.
        }
      }
      if (mounted) _setBusy(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final backup = ref.watch(lastBackupEpochProvider);
    final summary = ref.watch(databaseSummaryProvider);
    final schemaVersion = ref.watch(appDatabaseProvider).schemaVersion;
    final age = backup.when(
      data: (epoch) => backupAgeText(
        lastBackupEpoch: epoch,
        nowEpoch: ref.read(nowEpochProvider)(),
      ),
      loading: () => 'Loading…',
      error: (_, _) => 'Unavailable',
    );
    return PopScope<void>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy) const LinearProgressIndicator(semanticsLabel: 'Working with backup file'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.page),
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.field,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Shop details'),
                          subtitle: Text(widget.profile.shopName),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _busy ? null : () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(builder: (_) => ShopProfileScreen(profile: widget.profile)),
                          ),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Catalog'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _busy ? null : () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(builder: (_) => const CatalogScreen()),
                          ),
                        ),
                        const Divider(),
                        Text('Backup', style: theme.textTheme.titleLarge),
                        Text('Last backup file created: $age'),
                        Wrap(
                          spacing: AppSpacing.compact,
                          runSpacing: AppSpacing.compact,
                          children: [
                            FilledButton.icon(
                              onPressed: _busy ? null : () => _exportBackup(share: true),
                              icon: const Icon(Icons.share_outlined),
                              label: const Text('Back up now (share)'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : () => _exportBackup(share: false),
                              icon: const Icon(Icons.download_outlined),
                              label: const Text('Save backup to phone'),
                            ),
                          ],
                        ),
                        const Text(
                          'This file contains all your customers and bills. Send it only '
                          'to yourself (for example WhatsApp chat with yourself, email, or Google Drive).',
                        ),
                        const Divider(),
                        Text('Restore', style: theme.textTheme.titleLarge?.copyWith(color: colors.error)),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _restore,
                          style: OutlinedButton.styleFrom(foregroundColor: colors.error),
                          icon: const Icon(Icons.restore),
                          label: const Text('Restore from backup file'),
                        ),
                        const Divider(),
                        Text('About', style: theme.textTheme.titleLarge),
                        Text('Schema version: $schemaVersion'),
                        summary.when(
                          data: (value) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppSpacing.compact,
                            children: [
                              Text('SQLite version: ${value.sqliteVersion}'),
                              Text('Customers: ${value.customerCount}'),
                              Text('Bills: ${value.billCount}'),
                            ],
                          ),
                          loading: () => const Text('Loading database details…'),
                          error: (_, _) => const Text('Database details unavailable.'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
