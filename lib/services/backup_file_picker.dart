import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'backup_service.dart' show maxBackupCompressedBytes;

class PickedBackupFile {
  const PickedBackupFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

Future<PickedBackupFile?> pickBackupFile() async {
  final file = await FilePicker.pickFile();
  if (file == null) return null;
  final reportedSize = file.lengthSync() ?? await file.length();
  if (reportedSize != null && reportedSize > maxBackupCompressedBytes) {
    throw const FormatException('This backup file is too large to restore.');
  }
  final bytes = await file.readAsBytes();
  if (bytes.lengthInBytes > maxBackupCompressedBytes) {
    throw const FormatException('This backup file is too large to restore.');
  }
  return PickedBackupFile(name: file.name, bytes: bytes);
}
