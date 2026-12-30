// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/ledger_types.dart';
import 'features/billing/billing_screen.dart';
import 'features/bills/bill_detail_screen.dart';
import 'features/bills/bills_tab.dart';
import 'features/customers/customers_tab.dart';
import 'features/reports/reports_tab.dart';
import 'features/settings/restore_screen.dart';
import 'features/settings/settings_tab.dart';
import 'features/setup/setup_screen.dart';
import 'providers/app_providers.dart';
import 'services/backup_service.dart' show backupsCacheFolder;
import 'services/local_file_exports.dart';
import 'services/receipt_data.dart';

enum _HomeMode { normal, restoring, recoveryRequired }

class ShopBillApp extends ConsumerStatefulWidget {
  const ShopBillApp({super.key});

  @override
  ConsumerState<ShopBillApp> createState() => _ShopBillAppState();
}

class _ShopBillAppState extends ConsumerState<ShopBillApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _homeMode = ValueNotifier(_HomeMode.normal);

  @override
  void initState() {
    super.initState();
    _clearOldReceipts();
    _clearOldBackups();
  }

  @override
  void dispose() {
    _homeMode.dispose();
    super.dispose();
  }

  Future<void> _clearOldReceipts() async {
    try {
      await ref.read(receiptImageServiceProvider).clearReceiptCache();
    } catch (_) {
      // A missing or unavailable temporary directory must not block billing.
      debugPrint('Receipt cache cleanup unavailable.');
    }
  }

  Future<void> _clearOldBackups() async {
    try {
      final now = DateTime.fromMillisecondsSinceEpoch(
        ref.read(nowEpochProvider)() * 1000,
      );
      await clearOldCachedFiles(
        await temporarySubdirectory(backupsCacheFolder),
        cutoff: now.subtract(const Duration(hours: 1)),
      );
    } catch (_) {
      debugPrint('Backup cache cleanup unavailable.');
    }
  }

  Future<void> _restore(RestoreRequest request) async {
    final navigator = _navigatorKey.currentState;
    if (navigator == null || _homeMode.value != _HomeMode.normal) return;
    _homeMode.value = _HomeMode.restoring;
    final canReturnToBilling = await navigator.push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => RestoreScreen(request: request),
      ),
    );
    if (!mounted) return;
    navigator.popUntil((route) => route.isFirst);
    _homeMode.value = canReturnToBilling == true
        ? _HomeMode.normal
        : _HomeMode.recoveryRequired;
  }

  @override
  Widget build(BuildContext context) {
    final warningColors = ColorScheme.fromSeed(seedColor: Colors.amber);
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Parchi',
      theme: ThemeData(
        useMaterial3: true,
        fontFamilyFallback: const ['NotoSansDevanagari'],
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        visualDensity: VisualDensity.standard,
        bannerTheme: MaterialBannerThemeData(
          backgroundColor: warningColors.primaryContainer,
          contentTextStyle: TextStyle(color: warningColors.onPrimaryContainer),
        ),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        inputDecorationTheme: const InputDecorationThemeData(
          border: OutlineInputBorder(),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
      ),
      home: ValueListenableBuilder<_HomeMode>(
        valueListenable: _homeMode,
        builder: (context, mode, _) => switch (mode) {
          _HomeMode.normal => _ShopHome(onRestore: _restore),
          _HomeMode.restoring => const Scaffold(),
          _HomeMode.recoveryRequired => const Scaffold(
            body: Center(child: Text('ShopBill stopped after a restore error.')),
          ),
        },
      ),
    );
  }
}

class _ShopHome extends ConsumerWidget {
  const _ShopHome({required this.onRestore});

  final Future<void> Function(RestoreRequest request) onRestore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(shopProfileProvider);
    return profile.when(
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
          : HomeShell(profile: shop, onRestore: onRestore),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.profile, required this.onRestore});

  final ShopProfileView profile;
  final Future<void> Function(RestoreRequest request) onRestore;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  static const _settingsIndex = 4;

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
  bool _settingsBusy = false;

  void _selectTab(int index) {
    if (_settingsBusy) return;
    FocusScope.of(context).unfocus();
    setState(() => _selectedIndex = index);
  }

  Future<void> _openBill(int id) async {
    FocusScope.of(context).unfocus();
    final duplicate = await Navigator.push<ReceiptData>(
      context,
      MaterialPageRoute(builder: (_) => BillDetailScreen(billId: id)),
    );
    if (!mounted || duplicate == null) return;
    _duplicateBill(duplicate);
  }

  void _duplicateBill(ReceiptData duplicate) {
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
            shopName: widget.profile.shopName,
            initialCustomerLabel: _customerLabel,
            onOpenBill: _openBill,
            upiId: widget.profile.upiId,
            active: _selectedIndex == 0,
            onOpenSettings: () => _selectTab(_settingsIndex),
          ),
          BillsTab(onOpenBill: _openBill),
          CustomersTab(onDuplicateBill: _duplicateBill),
          const ReportsTab(),
          SettingsTab(
            profile: widget.profile,
            onBusyChanged: (busy) => setState(() => _settingsBusy = busy),
            onRestore: widget.onRestore,
          ),
        ],
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: _settingsBusy ? null : _selectTab,
              destinations: _destinations,
            ),
    );
  }
}
