import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:shopbill/services/logo_processor.dart';

void main() {
  test('crops and resizes a large PNG to a square within the logo byte limit', () {
    final source = image.Image(width: 600, height: 400);
    final output = processShopLogoBytes(image.encodePng(source));
    final decoded = image.decodeImage(output)!;

    expect(output.lengthInBytes, lessThanOrEqualTo(65536));
    expect(decoded.width, decoded.height);
    expect(decoded.width, lessThanOrEqualTo(256));
    expect(decoded.height, lessThanOrEqualTo(256));
  });

  test('rejects invalid image bytes', () {
    expect(
      () => processShopLogoBytes(Uint8List.fromList([1, 2, 3, 4])),
      throwsFormatException,
    );
  });
}
