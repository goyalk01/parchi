// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/app_database.dart';
import '../../db/ledger_types.dart';
import '../../domain/phone.dart';
import '../../providers/app_providers.dart';
import '../shared/app_spacing.dart';

class CustomerFormSheet extends ConsumerStatefulWidget {
  const CustomerFormSheet({super.key, this.existing});

  final CustomerRecord? existing;

  @override
  ConsumerState<CustomerFormSheet> createState() => _CustomerFormSheetState();
}

class _CustomerFormSheetState extends ConsumerState<CustomerFormSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController _phone = TextEditingController(
    text: widget.existing?.phone ?? '',
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.existing?.notes ?? '',
  );

  String? _phoneError;
  String? _formError;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final notes = _notes.text.trim();
    final String? phone;
    try {
      phone = parseOptionalPhone(_phone.text);
    } on FormatException catch (error) {
      setState(() {
        _phoneError = error.message;
        _formError = null;
      });
      return;
    }

    if (name.isEmpty && phone == null) {
      setState(() {
        _phoneError = null;
        _formError = 'Enter a name or phone number.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _phoneError = null;
      _formError = null;
    });

    final db = ref.read(appDatabaseProvider);
    final existing = widget.existing;
    final String? customerName = name.isEmpty ? null : name;
    final String? customerNotes = notes.isEmpty ? null : notes;

    try {
      if (existing == null) {
        final id = await db.into(db.customers).insert(
          CustomersCompanion.insert(
            name: Value.absentIfNull(customerName),
            phone: Value.absentIfNull(phone),
            notes: Value.absentIfNull(customerNotes),
            createdAt: ref.read(nowEpochProvider)(),
          ),
        );
        if (mounted) Navigator.pop(context, id);
      } else {
        await db.updateCustomer(
          id: existing.id,
          name: customerName,
          phone: phone,
          notes: customerNotes,
        );
        if (mounted) Navigator.pop(context, existing.id);
      }
    } catch (error) {
      if (!mounted) return;
      if (phone != null && error.toString().contains('UNIQUE constraint failed')) {
        String? duplicateName;
        try {
          duplicateName = await db.findCustomerDisplayNameByPhone(
            phone,
            excludeCustomerId: existing?.id,
          );
        } catch (_) {
          duplicateName = null;
        }
        if (!mounted) return;
        setState(() {
          _phoneError =
              'This number is already used by ${duplicateName ?? 'another customer'}';
        });
      } else {
        setState(() => _formError = 'Could not save the customer. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.existing != null;
    return PopScope<void>(
      canPop: !_saving,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.field,
        children: [
          Text(
            isEditing ? 'Edit customer' : 'Add customer',
            style: theme.textTheme.titleLarge,
          ),
          TextField(
            controller: _name,
            enabled: !_saving,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Customer name'),
            onChanged: (_) {
              if (_formError != null) setState(() => _formError = null);
            },
          ),
          TextField(
            controller: _phone,
            enabled: !_saving,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: 'Phone',
              errorText: _phoneError,
              errorMaxLines: 2,
            ),
            onChanged: (_) {
              if (_phoneError != null || _formError != null) {
                setState(() {
                  _phoneError = null;
                  _formError = null;
                });
              }
            },
          ),
          TextField(
            controller: _notes,
            enabled: !_saving,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          if (_formError case final message?)
            Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(isEditing ? 'Save changes' : 'Create Customer'),
          ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}
