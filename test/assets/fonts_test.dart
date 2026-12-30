import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundled Noto Sans font files exist', () {
    const fonts = [
      'NotoSans-Regular.ttf',
      'NotoSans-Bold.ttf',
      'NotoSansDevanagari-Regular.ttf',
      'NotoSansDevanagari-Bold.ttf',
    ];

    for (final name in fonts) {
      final path = 'assets/fonts/$name';
      expect(
        File(path).existsSync(),
        isTrue,
        reason: 'Missing font file: $path',
      );
    }
  });
}
