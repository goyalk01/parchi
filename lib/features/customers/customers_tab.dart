// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../db/app_database.dart';
import '../../providers/app_providers.dart';
import '../../services/receipt_data.dart';
import '../shared/app_spacing.dart';
import '../shared/form_sheet.dart';
import 'balance_label.dart';
import 'customer_detail_screen.dart';
import 'customer_form_sheet.dart';
import 'khata_filter.dart';

class CustomersTab extends ConsumerStatefulWidget {
  const CustomersTab({super.key, required this.onDuplicateBill});

  final ValueChanged<ReceiptData> onDuplicateBill;

  @override
  ConsumerState<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends ConsumerState<CustomersTab> {
  static const _filterLabels = {
    KhataFilter.all: 'All',
    KhataFilter.owesMoney: 'Owes money',
    KhataFilter.inactive30: 'Not visited 30+ days',
  };

  AppDatabase? _db;
  Stream<List<KhataRow>>? _khataStream;
  KhataFilter _filter = KhataFilter.all;
  String _search = '';

  void _ensureStream(AppDatabase db) {
    if (identical(_db, db)) return;
    _db = db;
    _khataStream = db.customerKhata().watch().map(
      (rows) => [
        for (final row in rows)
          KhataRow(
            customerId: row.id,
            displayName: row.displayName ?? row.phone ?? '',
            phone: row.phone,
            visitCount: row.visitCount,
            lastVisitAt: row.lastVisitAt,
            totalBilledPaise: row.totalBilledPaise,
            totalPaidPaise: row.totalPaidPaise,
            pendingPaise: row.pendingPaise,
          ),
      ],
    );
  }

  String _formatDate(int epoch) => DateFormat(
    'd MMM yyyy',
    'en_US',
  ).format(DateTime.fromMillisecondsSinceEpoch(epoch * 1000));

  Future<void> _addCustomer() async {
    await showFormSheet<int>(context, const CustomerFormSheet());
  }

  Future<void> _openDetail(int customerId) async {
    FocusScope.of(context).unfocus();
    final duplicate = await Navigator.push<ReceiptData>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerDetailScreen(customerId: customerId),
      ),
    );
    if (!mounted || duplicate == null) return;
    widget.onDuplicateBill(duplicate);
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    _ensureStream(db);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final nowEpoch = ref.read(nowEpochProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('Customers')),
      floatingActionButton: FloatingActionButton(
        onPressed: _addCustomer,
        tooltip: 'Add customer',
        child: const Icon(Icons.person_add_outlined),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.field,
              AppSpacing.compact,
              AppSpacing.field,
              AppSpacing.compact,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.compact,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search by name or phone',
                    prefixIcon: Icon(Icons.search),
                  ),
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _search = value),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: AppSpacing.compact,
                    children: [
                      for (final entry in _filterLabels.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: _filter == entry.key,
                          onSelected: (selected) {
                            if (selected) setState(() => _filter = entry.key);
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<KhataRow>>(
              stream: _khataStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _db = null;
                        _ensureStream(db);
                      }),
                      child: const Text('Could not load customers. Retry'),
                    ),
                  );
                }
                final allRows = snapshot.data;
                if (allRows == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (allRows.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(AppSpacing.page),
                      child: Text(
                        'No customers yet. Tap + to add your first customer.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final filtered = applyKhataFilter(
                  rows: allRows,
                  filter: _filter,
                  query: _search,
                  nowEpoch: nowEpoch,
                );
                if (filtered.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(AppSpacing.page),
                      child: Text(
                        'No customers match this search or filter.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.only(
                    bottom: AppSpacing.floatingActionClearance,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final row = filtered[index];
                    final kind = balanceKind(row.pendingPaise);
                    final balanceColor = switch (kind) {
                      BalanceKind.owes => colors.error,
                      BalanceKind.advance => colors.tertiary,
                      BalanceKind.settled => colors.onSurfaceVariant,
                    };
                    final balanceIcon = switch (kind) {
                      BalanceKind.owes => Icons.arrow_upward,
                      BalanceKind.advance => Icons.arrow_downward,
                      BalanceKind.settled => Icons.check_circle_outline,
                    };
                    final phone = row.phone != null &&
                            row.displayName != row.phone
                        ? row.phone
                        : null;
                    final lastVisit = row.lastVisitAt == null
                        ? null
                        : 'Last ${_formatDate(row.lastVisitAt!)}';
                    final visits = row.visitCount == 1
                        ? '1 visit'
                        : '${row.visitCount} visits';
                    final subtitle = [?phone, visits, ?lastVisit].join(' · ');

                    return InkWell(
                      onTap: () => _openDetail(row.customerId),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.field,
                          vertical: AppSpacing.compact,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          spacing: AppSpacing.compact,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row.displayName,
                                    style: theme.textTheme.titleMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    subtitle,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: AppSpacing.compact,
                              children: [
                                Icon(balanceIcon, color: balanceColor),
                                Text(
                                  balanceText(row.pendingPaise),
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: balanceColor,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
