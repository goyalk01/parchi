// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import '../receipts/receipt_widget.dart';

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

  String _status(bool cancelled, int total, int paid) {
    if (cancelled) return 'VOID';
    if (paid >= total) return 'Paid';
    return paid > 0 ? 'Part paid' : 'Unpaid';
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    // Keep one live window, including an extra row to detect the next page.
    final bills = db.recentBills(_showVoid ? 1 : 0, _search, _limit + 1, 0);
    return Scaffold(
      appBar: AppBar(title: const Text('All bills')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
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
                const SizedBox(width: 8),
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
            child: StreamBuilder(
              key: ValueKey((_search, _showVoid)),
              stream: bills.watch(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() {}),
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
                    final cancelled = row.status == 'void';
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
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            _status(cancelled, row.totalPaise, row.paidPaise),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: cancelled
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.primary,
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
