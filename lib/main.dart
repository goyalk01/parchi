// Flutter 3.50 deprecates package:flutter/material.dart in favor of material_ui;
// keep the SDK import until v0.1 dependencies migrate.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

void main() {
  runApp(const ShopBillApp());
}

class ShopBillApp extends StatelessWidget {
  const ShopBillApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ShopBill',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: const _PlaceholderHomeScreen(),
    );
  }
}

class _PlaceholderHomeScreen extends StatelessWidget {
  const _PlaceholderHomeScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ShopBill')),
      body: const Center(
        child: Text('ShopBill setup ready'),
      ),
    );
  }
}
