// Flutter 3.50 deprecates package:flutter/material.dart in favor of material_ui;
// keep the SDK import until v0.1 dependencies migrate.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  runApp(const ProviderScope(child: ShopBillApp()));
}
