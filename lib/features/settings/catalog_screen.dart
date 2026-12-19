// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/ledger_types.dart';
import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import '../shared/app_spacing.dart';
import '../shared/form_sheet.dart';

enum _CatalogAction { edit, toggleActive }

class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  String _search = '';
  bool _showInactive = false;
  bool _updating = false;

  Future<void> _edit([CatalogEntry? item]) async {
    await showFormSheet<void>(
      context,
      _CatalogItemForm(item: item),
      enableDrag: false,
    );
  }

  Future<void> _toggleActive(CatalogEntry item) async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await ref.read(appDatabaseProvider).setCatalogItemActive(item.id, !item.active);
    } on StateError catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage('Could not change this item. Try again.');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  void _showMessage(String message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(catalogItemsProvider(_showInactive));
    return Scaffold(
      appBar: AppBar(title: const Text('Catalog')),
      floatingActionButton: FloatingActionButton(
        onPressed: _updating ? null : _edit,
        tooltip: 'Add item',
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.field),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Search catalog',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
              ),
            ),
            SwitchListTile(
              title: const Text('Show inactive'),
              value: _showInactive,
              onChanged: (value) => setState(() => _showInactive = value),
            ),
            Expanded(
              child: items.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(catalogItemsProvider(_showInactive)),
                    child: const Text('Could not load the catalog. Retry'),
                  ),
                ),
                data: (all) {
                  if (all.isEmpty) {
                    return const Center(
                      child: Text('Catalog is optional. You can bill by typing items.'),
                    );
                  }
                  final matches = all.where(
                    (item) => item.name.toLowerCase().contains(_search),
                  ).toList();
                  if (matches.isEmpty) return const Center(child: Text('No matching items.'));
                  return ListView.builder(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.only(bottom: AppSpacing.floatingActionClearance),
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final item = matches[index];
                      final details = [
                        formatRupees(item.pricePaise),
                        ?item.unit,
                        if (!item.active) 'Inactive',
                      ];
                      return ListTile(
                        title: Text(item.name),
                        subtitle: Text(details.join(' · ')),
                        trailing: PopupMenuButton<_CatalogAction>(
                          enabled: !_updating,
                          onSelected: (action) async {
                            switch (action) {
                              case _CatalogAction.edit:
                                await _edit(item);
                              case _CatalogAction.toggleActive:
                                await _toggleActive(item);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(value: _CatalogAction.edit, child: Text('Edit')),
                            PopupMenuItem(
                              value: _CatalogAction.toggleActive,
                              child: Text(item.active ? 'Deactivate' : 'Activate'),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogItemForm extends ConsumerStatefulWidget {
  const _CatalogItemForm({this.item});

  final CatalogEntry? item;

  @override
  ConsumerState<_CatalogItemForm> createState() => _CatalogItemFormState();
}

class _CatalogItemFormState extends ConsumerState<_CatalogItemForm> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.item?.name ?? '';
  late String _price = widget.item == null ? '' : formatRupeesPlain(widget.item!.pricePaise);
  late String _unit = widget.item?.unit ?? '';
  String? _nameError;
  String? _saveError;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving || !(_form.currentState?.validate() ?? false)) return;
    final pricePaise = tryParseRupeesToPaise(_price);
    if (pricePaise == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _nameError = null;
      _saveError = null;
    });
    try {
      final db = ref.read(appDatabaseProvider);
      final item = widget.item;
      if (item == null) {
        await db.addCatalogItem(
          name: _name,
          pricePaise: pricePaise,
          unit: _unit,
          nowEpoch: ref.read(nowEpochProvider)(),
        );
      } else {
        await db.updateCatalogItem(id: item.id, name: _name, pricePaise: pricePaise, unit: _unit);
      }
      if (mounted) Navigator.pop(context);
    } on StateError catch (error) {
      if (mounted) setState(() => _nameError = error.message);
    } catch (_) {
      if (mounted) setState(() => _saveError = 'Could not save the item. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<void>(
      canPop: !_saving,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.field,
          children: [
            Text(widget.item == null ? 'Add item' : 'Edit item', style: theme.textTheme.titleLarge),
            TextFormField(
              initialValue: _name,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: 'Item name', errorText: _nameError),
              validator: (value) => (value ?? '').trim().isEmpty ? 'Enter an item name.' : null,
              onChanged: (value) {
                _name = value;
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            TextFormField(
              initialValue: _price,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Price (₹)'),
              validator: (value) => tryParseRupeesToPaise(value ?? '') == null
                  ? 'Enter a rupee amount with up to two decimals.'
                  : null,
              onChanged: (value) => _price = value,
            ),
            TextFormField(
              initialValue: _unit,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Unit (optional)'),
              onChanged: (value) => _unit = value,
            ),
            if (_saveError case final message?)
              Text(message, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
            FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
