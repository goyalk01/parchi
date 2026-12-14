import 'dart:math' show min;
import 'dart:typed_data';

import 'package:image/image.dart' as image;

Uint8List processShopLogoBytes(Uint8List rawBytes) {
  final image.Image? decoded;
  try {
    decoded = image.decodeImage(rawBytes);
  } catch (_) {
    throw const FormatException('Choose a supported image for the shop logo.');
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    throw const FormatException('Choose a supported image for the shop logo.');
  }

  final oriented = image.bakeOrientation(decoded);
  final side = min(oriented.width, oriented.height);
  final square = image.copyCrop(
    oriented,
    x: (oriented.width - side) ~/ 2,
    y: (oriented.height - side) ~/ 2,
    width: side,
    height: side,
  );
  // Store the cropped image without metadata from the original photo.
  square.exif = image.ExifData();

  int size = min(side, 256);
  while (true) {
    final thumbnail = size == side
        ? square
        : image.copyResize(
            square,
            width: size,
            height: size,
            interpolation: image.Interpolation.average,
          );
    for (final quality in [90, 75, 60]) {
      final encoded = image.encodeJpg(thumbnail, quality: quality);
      if (encoded.lengthInBytes <= 65536) return encoded;
    }
    if (size <= 32) break;
    size ~/= 2;
  }

  throw const FormatException('The shop logo could not be reduced to 64 KB.');
}
