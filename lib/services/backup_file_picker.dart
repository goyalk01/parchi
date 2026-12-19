import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

class PickedBackupFile {
  const PickedBackupFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

Future<PickedBackupFile?> pickBackupFile() async {
  final file = await FilePicker.pickFile();
  if (file == null) return null;
  return PickedBackupFile(name: file.name, bytes: await file.readAsBytes());
}
