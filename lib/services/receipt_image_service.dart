import 'dart:io';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart' show MimeType;
import 'package:flutter/widgets.dart' show BoxConstraints, MediaQuery, MediaQueryData;
import 'package:path/path.dart' as path;
import 'package:screenshot/screenshot.dart' show ScreenshotController;

import '../features/receipts/receipt_widget.dart';
import 'local_file_exports.dart';
import 'receipt_data.dart';

typedef ReceiptPng = ({File file, Uint8List bytes});

abstract interface class ReceiptImageService {
  Future<ReceiptPng> renderReceiptPng(ReceiptData data);
  Future<void> shareReceiptPng(File file, {String? summaryText});
  Future<bool> saveReceiptToDownloads(Uint8List pngBytes, String billNumber);
  Future<void> clearReceiptCache({Duration maxAge = const Duration(hours: 1)});
}

class CachedReceiptImageService implements ReceiptImageService {
  Future<Directory> _directory() => temporarySubdirectory('receipts_cache');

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
  Future<void> shareReceiptPng(File file, {String? summaryText}) =>
      shareLocalFile(file, mimeType: 'image/png', text: summaryText);

  @override
  Future<bool> saveReceiptToDownloads(Uint8List pngBytes, String billNumber) =>
      saveLocalFileToDownloads(
        name: _safeName(billNumber),
        bytes: pngBytes,
        fileExtension: 'png',
        mimeType: MimeType.png,
      );

  @override
  Future<void> clearReceiptCache({Duration maxAge = const Duration(hours: 1)}) async {
    await clearOldCachedFiles(
      await _directory(),
      cutoff: DateTime.now().subtract(maxAge),
      extension: '.png',
    );
  }
}
