import 'dart:io';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart' show FileSaver, MimeType;
import 'package:flutter/widgets.dart' show BoxConstraints, MediaQuery, MediaQueryData;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart' show ScreenshotController;
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus, XFile;

import '../features/receipts/receipt_widget.dart';
import 'receipt_data.dart';

typedef ReceiptPng = ({File file, Uint8List bytes});

abstract interface class ReceiptImageService {
  Future<ReceiptPng> renderReceiptPng(ReceiptData data);
  Future<void> shareReceiptPng(File file, {String? summaryText});
  Future<bool> saveReceiptToDownloads(Uint8List pngBytes, String billNumber);
  Future<void> clearReceiptCache({Duration maxAge = const Duration(hours: 1)});
}

class CachedReceiptImageService implements ReceiptImageService {
  Future<Directory> _directory() async {
    final temp = await getTemporaryDirectory();
    return Directory(path.join(temp.path, 'receipts_cache'));
  }

  // The shopkeeper controls the prefix, which may contain path separators.
  String _safeName(String number) {
    final safe = number.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return safe.length > 100 ? safe.substring(safe.length - 100) : safe;
  }

  @override
  Future<ReceiptPng> renderReceiptPng(ReceiptData data) async {
    final bytes = await ScreenshotController().captureFromLongWidget(
      MediaQuery(
        data: const MediaQueryData(devicePixelRatio: 3),
        child: ReceiptWidget(data: data),
      ),
      constraints: const BoxConstraints.tightFor(width: ReceiptWidget.width),
      pixelRatio: 3.0,
    );
    final directory = await _directory();
    await directory.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final name = '${_safeName(data.billNumber)}_$stamp.png';
    final file = await File(path.join(directory.path, name)).writeAsBytes(bytes);
    return (file: file, bytes: bytes);
  }

  @override
  Future<void> shareReceiptPng(File file, {String? summaryText}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: summaryText,
      ),
    );
  }

  @override
  Future<bool> saveReceiptToDownloads(Uint8List pngBytes, String billNumber) async {
    final location = await FileSaver.instance.saveAs(
      name: _safeName(billNumber),
      bytes: pngBytes,
      fileExtension: 'png',
      mimeType: MimeType.png,
      initialDirectory: 'content://com.android.externalstorage.documents/'
          'document/primary%3ADownload',
    );
    return location != null && location.isNotEmpty;
  }

  @override
  Future<void> clearReceiptCache({Duration maxAge = const Duration(hours: 1)}) async {
    final directory = await _directory();
    if (!await directory.exists()) return;
    final cutoff = DateTime.now().subtract(maxAge);
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.png')) continue;
      try {
        if ((await entry.lastModified()).isBefore(cutoff)) await entry.delete();
      } on FileSystemException {
        // An OS cache eviction can race this scan. Continue with other files.
        continue;
      }
    }
  }
}
