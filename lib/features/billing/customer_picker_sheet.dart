// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/app_database.dart';
import '../../domain/phone.dart';
import '../../providers/app_providers.dart';
import '../customers/balance_label.dart';
import '../shared/app_spacing.dart';

typedef CustomerChoice = ({int id, String? name, String? phone});

typedef _CustomerPickerEntry = ({
  int id,
  String? name,
  String? phone,
  int pendingPaise,
  int? lastVisitAt,
});

class CustomerPickerSheet extends ConsumerStatefulWidget {
  const CustomerPickerSheet({super.key, required this.header});

  final String header;

  @override
  ConsumerState<CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends ConsumerState<CustomerPickerSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  late final Stream<List<_CustomerPickerEntry>> _customers;
  String _rawSearch = '';
  String _search = '';
  String? _error;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    final db = ref.read(appDatabaseProvider);
    _customers = db.customerKhata().watch().map((rows) {
      final entries = [
        for (final row in rows)
          (
            id: row.id,
            name: row.displayName ?? row.phone,
            phone: row.phone,
            pendingPaise: row.pendingPaise,
            lastVisitAt: row.lastVisitAt,
          ),
      ];
      entries.sort((a, b) {
        final aOwes = a.pendingPaise > 0;
        final bOwes = b.pendingPaise > 0;
        if (aOwes != bOwes) return aOwes ? -1 : 1;
        final visitOrder = (b.lastVisitAt ?? -1).compareTo(a.lastVisitAt ?? -1);
        if (visitOrder != 0) return visitOrder;
        return b.pendingPaise.compareTo(a.pendingPaise);
      });
      return entries;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool _matches(_CustomerPickerEntry customer) {
    if (_search.isEmpty) return true;
    final digits = _search.replaceAll(RegExp(r'\D'), '');
    return (customer.name ?? '').toLowerCase().contains(_search) ||
        (digits.isNotEmpty && (customer.phone ?? '').contains(digits));
  }

  void _prefillFromSearch() {
    final text = _rawSearch.trim();
    if (text.isEmpty) return;
    final compact = text.replaceAll(RegExp(r'\s+'), '');
    final digits = compact.replaceAll(RegExp(r'\D'), '');
    final mostlyDigits = digits.length >= 3 && digits.length * 2 >= compact.length;
    setState(() {
      if (mostlyDigits) {
        _phone.text = text;
        _phone.selection = TextSelection.collapsed(offset: text.length);
      } else {
        _name.text = text;
        _name.selection = TextSelection.collapsed(offset: text.length);
      }
      _error = null;
    });
  }

  Future<void> _create() async {
    if (_creating) return;
    final name = _name.text.trim();
    final String? phone;
    try {
      phone = parseOptionalPhone(_phone.text);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    if (name.isEmpty && phone == null) {
      setState(() => _error = 'Enter a name or phone number.');
      return;
    }
    setState(() {
      _error = null;
      _creating = true;
    });
    final db = ref.read(appDatabaseProvider);
    final String? customerName = name.isEmpty ? null : name;
    try {
      final id = await db.into(db.customers).insert(
        CustomersCompanion.insert(
          name: Value.absentIfNull(customerName),
          phone: Value.absentIfNull(phone),
          createdAt: ref.read(nowEpochProvider)(),
        ),
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context, (id: id, name: customerName, phone: phone));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = error.toString().contains('UNIQUE constraint failed')
            ? 'This phone is already in use. Search for it above.'
            : 'Could not add the customer. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.compact,
      children: [
        Text(widget.header, style: theme.textTheme.titleLarge),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search by name or phone',
          ),
          onChanged: (value) => setState(() {
            _rawSearch = value;
            _search = value.trim().toLowerCase();
          }),
        ),
        StreamBuilder<List<_CustomerPickerEntry>>(
          stream: _customers,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Could not load customers. Reopen this sheet to retry.');
            }
            final matches = snapshot.data?.where(_matches).toList();
            if (matches == null) return const LinearProgressIndicator();
            if (matches.isEmpty) {
              return Text(_search.isEmpty
                  ? 'Add your first customer below.'
                  : 'No matching customers.');
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final customer = matches[index];
                  final kind = balanceKind(customer.pendingPaise);
                  final balanceColor = switch (kind) {
                    BalanceKind.owes => colors.error,
                    BalanceKind.advance => colors.tertiary,
                    BalanceKind.settled => colors.onSurfaceVariant,
                  };
                  final phone = customer.phone != null &&
                          customer.name != customer.phone
                      ? customer.phone
                      : null;
                  final subtitle = [
                    ?phone,
                    balanceText(customer.pendingPaise),
                  ].join(' · ');
                  return ListTile(
                    title: Text(customer.name ?? customer.phone ?? ''),
                    subtitle: Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: balanceColor,
                      ),
                    ),
                    onTap: _creating
                        ? null
                        : () => Navigator.pop<CustomerChoice>(context, (
                              id: customer.id,
                              name: customer.name,
                              phone: customer.phone,
                            )),
                  );
                },
              ),
            );
          },
        ),
        Row(
          children: [
            Expanded(child: Text('Quick Create', style: theme.textTheme.titleMedium)),
            if (_rawSearch.trim().isNotEmpty)
              TextButton.icon(
                onPressed: _creating ? null : _prefillFromSearch,
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('+ Add customer'),
              ),
          ],
        ),
        TextField(
          controller: _name,
          enabled: !_creating,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Customer name'),
        ),
        TextField(
          controller: _phone,
          enabled: !_creating,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Phone'),
        ),
        if (_error case final message?)
          Text(message, style: TextStyle(color: colors.error)),
        FilledButton(
          onPressed: _creating ? null : _create,
          child: const Text('Create Customer'),
        ),
      ],
    );
  }
}
