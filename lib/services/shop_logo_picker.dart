import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image_picker/image_picker.dart';

import 'logo_processor.dart';

Future<Uint8List?> pickShopLogo() async {
  final picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
  );
  if (picked == null) return null;
  final bytes = await picked.readAsBytes();
  return compute(processShopLogoBytes, bytes);
}
