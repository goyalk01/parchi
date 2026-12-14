// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/billing/billing_screen.dart';
import 'features/bills/bill_detail_screen.dart';
import 'features/bills/bills_tab.dart';
import 'features/setup/setup_screen.dart';
import 'providers/app_providers.dart';
import 'services/receipt_data.dart';

class ShopBillApp extends ConsumerStatefulWidget {
  const ShopBillApp({super.key});

  @override
  ConsumerState<ShopBillApp> createState() => _ShopBillAppState();
}

class _ShopBillAppState extends ConsumerState<ShopBillApp> {
  @override
  void initState() {
    super.initState();
    _clearOldReceipts();
  }

  Future<void> _clearOldReceipts() async {
    try {
      await ref.read(receiptImageServiceProvider).clearReceiptCache();
    } catch (_) {
      // A missing or unavailable temporary directory must not block billing.
      debugPrint('Receipt cache cleanup unavailable.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(shopProfileProvider);
    return MaterialApp(
      title: 'ShopBill',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        visualDensity: VisualDensity.standard,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        inputDecorationTheme: const InputDecorationThemeData(
          border: OutlineInputBorder(),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
      ),
      home: profile.when(
        skipLoadingOnRefresh: false,
        loading: () => const Scaffold(
          body: Center(
            child: CircularProgressIndicator(semanticsLabel: 'Loading shop'),
          ),
        ),
        error: (_, _) => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not load your shop details.'),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(appDatabaseProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        ),
        data: (shop) => shop == null
            ? const SetupScreen()
            : HomeShell(shopName: shop.shopName, upiId: shop.upiId),
      ),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shopName, this.upiId});

  final String shopName;
  final String? upiId;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  static const _destinations = [
    NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Billing'),
    NavigationDestination(
      icon: Icon(Icons.receipt_long_outlined),
      label: 'Bills',
    ),
    NavigationDestination(icon: Icon(Icons.people_outline), label: 'Customers'),
    NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Reports'),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      label: 'Settings',
    ),
  ];

  int _selectedIndex = 0;
  int _draftVersion = 0;
  String? _customerLabel;

  Future<void> _openBill(int id) async {
    FocusScope.of(context).unfocus();
    final duplicate = await Navigator.push<ReceiptData>(
      context,
      MaterialPageRoute(builder: (_) => BillDetailScreen(billId: id)),
    );
    if (!mounted || duplicate == null) return;
    ref.read(billingDraftProvider.notifier).duplicate(duplicate);
    setState(() {
      // Recreate local editors so tender, overrides and partial input cannot leak.
      _draftVersion++;
      _customerLabel = duplicate.customerName ?? duplicate.customerPhone;
      _selectedIndex = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          BillingScreen(
            key: ValueKey(_draftVersion),
            shopName: widget.shopName,
            initialCustomerLabel: _customerLabel,
            onOpenBill: _openBill,
            upiId: widget.upiId,
            active: _selectedIndex == 0,
          ),
          BillsTab(onOpenBill: _openBill),
          for (final destination in _destinations.skip(2))
            Scaffold(
              appBar: AppBar(title: Text(destination.label)),
              body: Center(child: Text('${destination.label} is coming soon.')),
            ),
        ],
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (index) {
                FocusScope.of(context).unfocus();
                setState(() => _selectedIndex = index);
              },
              destinations: _destinations,
            ),
    );
  }
}
