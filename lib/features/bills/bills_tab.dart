// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/app_database.dart';
import '../../domain/fifo_allocation.dart';
import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import '../receipts/receipt_widget.dart';
import '../shared/app_spacing.dart';

typedef _BillListEntry = ({
  int id,
  String billNumber,
  int totalPaise,
  int createdAt,
  String? customerLabel,
  String statusLabel,
  BillPaymentBadge? badge,
  bool cancelled,
});

class BillsTab extends ConsumerStatefulWidget {
  const BillsTab({super.key, required this.onOpenBill});

  final ValueChanged<int> onOpenBill;

  @override
  ConsumerState<BillsTab> createState() => _BillsTabState();
}

class _BillsTabState extends ConsumerState<BillsTab> {
  static const _pageSize = 25;
  int _limit = _pageSize;
  bool _showVoid = false;
  String _search = '';

  AppDatabase? _db;
  bool? _streamShowVoid;
  String? _streamSearch;
  int? _streamLimit;
  Stream<List<_BillListEntry>>? _stream;

  void _ensureStream(AppDatabase db) {
    if (identical(_db, db) &&
        _streamShowVoid == _showVoid &&
        _streamSearch == _search &&
        _streamLimit == _limit) {
      return;
    }
    _db = db;
    _streamShowVoid = _showVoid;
    _streamSearch = _search;
    _streamLimit = _limit;
    _stream = db
        .recentBills(_showVoid ? 1 : 0, _search, _limit + 1, 0)
        .watch()
        .asyncMap((rows) async {
          final customerIds = <int>{
            for (final row in rows)
              if (row.status == 'active' && row.customerId != null)
                row.customerId!,
          };
          final fifoByBill = customerIds.isEmpty
              ? const <int, BillFifoStatus>{}
              : await db.computeFifoStatusesForCustomers(customerIds);
          return [
            for (final row in rows)
              _toEntry(row.id, row.billNumber, row.totalPaise, row.createdAt,
                  row.customerLabel, row.status, row.paidPaise, fifoByBill[row.id]),
          ];
        });
  }

  _BillListEntry _toEntry(
    int id,
    String billNumber,
    int totalPaise,
    int createdAt,
    String? customerLabel,
    String status,
    int directPaidPaise,
    BillFifoStatus? fifo,
  ) {
    final cancelled = status == 'void';
    if (cancelled) {
      return (
        id: id,
        billNumber: billNumber,
        totalPaise: totalPaise,
        createdAt: createdAt,
        customerLabel: customerLabel,
        statusLabel: 'VOID',
        badge: null,
        cancelled: true,
      );
    }
    final BillPaymentBadge badge;
    if (fifo != null) {
      badge = fifo.badge;
    } else if (directPaidPaise >= totalPaise) {
      badge = BillPaymentBadge.paid;
    } else if (directPaidPaise > 0) {
      badge = BillPaymentBadge.partial;
    } else {
      badge = BillPaymentBadge.unpaid;
    }
    final label = switch (badge) {
      BillPaymentBadge.paid => 'Paid',
      BillPaymentBadge.partial => 'Partial',
      BillPaymentBadge.unpaid => 'Unpaid',
    };
    return (
      id: id,
      billNumber: billNumber,
      totalPaise: totalPaise,
      createdAt: createdAt,
      customerLabel: customerLabel,
      statusLabel: label,
      badge: badge,
      cancelled: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    _ensureStream(db);
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('All bills')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.field,
              AppSpacing.compact,
              AppSpacing.field,
              AppSpacing.compact,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      labelText: 'Bill number, name or phone',
                      prefixIcon: Icon(Icons.search),
                    ),
                    textInputAction: TextInputAction.search,
                    onChanged: (value) => setState(() {
                      _search = value.trim();
                      _limit = _pageSize;
                    }),
                  ),
                ),
                const SizedBox(width: AppSpacing.compact),
                FilterChip(
                  label: const Text('Show void'),
                  selected: _showVoid,
                  onSelected: (value) => setState(() {
                    _showVoid = value;
                    _limit = _pageSize;
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<_BillListEntry>>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _db = null;
                        _ensureStream(db);
                      }),
                      child: const Text('Could not load bills. Retry'),
                    ),
                  );
                }
                final rows = snapshot.data;
                if (rows == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (rows.isEmpty) {
                  return Center(
                    child: Text(_search.isEmpty ? 'No bills yet.' : 'No matching bills.'),
                  );
                }
                return ListView.separated(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    if (index == _limit) {
                      return TextButton(
                        onPressed: () => setState(() => _limit += _pageSize),
                        child: const Text('Load more'),
                      );
                    }
                    final row = rows[index];
                    final statusColor = row.cancelled
                        ? colors.error
                        : switch (row.badge) {
                            BillPaymentBadge.paid => colors.tertiary,
                            BillPaymentBadge.partial => colors.secondary,
                            BillPaymentBadge.unpaid || null => colors.error,
                          };
                    return ListTile(
                      isThreeLine: true,
                      title: Text(row.billNumber),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.customerLabel ?? 'Walk-in',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(billDateTime(row.createdAt)),
                        ],
                      ),
                      trailing: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatRupees(row.totalPaise),
                            style: textTheme.titleMedium,
                          ),
                          Text(
                            row.statusLabel,
                            style: textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: statusColor,
                            ),
                          ),
                        ],
                      ),
                      onTap: () => widget.onOpenBill(row.id),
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
