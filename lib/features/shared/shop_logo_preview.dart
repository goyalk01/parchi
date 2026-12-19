// ignore_for_file: deprecated_member_use

import 'dart:typed_data';

import 'package:flutter/material.dart';

class ShopLogoPreview extends StatelessWidget {
  const ShopLogoPreview({super.key, required this.bytes});

  static const double _size = 72;

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Image.memory(
      bytes,
      width: _size,
      height: _size,
      fit: BoxFit.cover,
      semanticLabel: 'Shop logo preview',
    ),
  );
}
