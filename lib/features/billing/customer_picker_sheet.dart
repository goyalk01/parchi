// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/app_database.dart';
import '../../domain/phone.dart';
import '../../providers/app_providers.dart';

typedef CustomerChoice = ({int id, String? name, String? phone});

class CustomerPickerSheet extends ConsumerStatefulWidget {
  const CustomerPickerSheet({super.key, required this.header});

  final String header;

  @override
  ConsumerState<CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends ConsumerState<CustomerPickerSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  late final Stream<List<CustomerChoice>> _customers;
  String _search = '';
  String? _error;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    final db = ref.read(appDatabaseProvider);
    _customers = db.select(db.customers).watch().map(
      (rows) => [
        for (final row in rows)
          (id: row.id, name: row.name, phone: row.phone),
      ],
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool _matches(CustomerChoice customer) =>
      _search.isEmpty ||
      (customer.name ?? '').toLowerCase().contains(_search) ||
      (customer.phone ?? '').contains(_search);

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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(widget.header, style: theme.textTheme.titleLarge),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search by name or phone',
          ),
          onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
        ),
        StreamBuilder<List<CustomerChoice>>(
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
              constraints: const BoxConstraints(maxHeight: 160),
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final customer = matches[index];
                  return ListTile(
                    title: Text(customer.name ?? customer.phone ?? ''),
                    subtitle: customer.name != null && customer.phone != null
                        ? Text(customer.phone!)
                        : null,
                    onTap: _creating ? null : () => Navigator.pop(context, customer),
                  );
                },
              ),
            );
          },
        ),
        Text('Quick Create', style: theme.textTheme.titleMedium),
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
          Text(message, style: TextStyle(color: theme.colorScheme.error)),
        FilledButton(
          onPressed: _creating ? null : _create,
          child: const Text('Create Customer'),
        ),
      ],
    );
  }
}
