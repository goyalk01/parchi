import 'dart:io';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart' show FileSaver, MimeType;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart' show getTemporaryDirectory;
import 'package:share_plus/share_plus.dart'
    show ShareParams, SharePlus, ShareResult, XFile;

Future<Directory> temporarySubdirectory(String name) async {
  final temp = await getTemporaryDirectory();
  return Directory(path.join(temp.path, name));
}

Future<void> clearOldCachedFiles(
  Directory directory, {
  required DateTime cutoff,
  String? extension,
}) async {
  if (!await directory.exists()) return;
  await for (final entry in directory.list(followLinks: false)) {
    if (entry is! File || (extension != null && !entry.path.endsWith(extension))) {
      continue;
    }
    try {
      if ((await entry.lastModified()).isBefore(cutoff)) await entry.delete();
    } on FileSystemException {
      // The OS may evict a cached file during the scan.
      continue;
    }
  }
}

Future<ShareResult> shareLocalFile(
  File file, {
  required String mimeType,
  String? text,
}) => SharePlus.instance.share(
  ShareParams(files: [XFile(file.path, mimeType: mimeType)], text: text),
);

Future<bool> saveLocalFileToDownloads({
  required String name,
  required Uint8List bytes,
  required String fileExtension,
  required MimeType mimeType,
}) async {
  final location = await FileSaver.instance.saveAs(
    name: name,
    bytes: bytes,
    fileExtension: fileExtension,
    mimeType: mimeType,
    initialDirectory: 'content://com.android.externalstorage.documents/'
        'document/primary%3ADownload',
  );
  return location != null && location.isNotEmpty;
}
