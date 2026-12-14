// ignore_for_file: deprecated_member_use

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/money.dart';
import '../../domain/query_helpers.dart';
import '../../providers/app_providers.dart';
import 'billing_draft.dart';

typedef _Suggestion = ({
  String name,
  int price,
  String? unit,
  String? source,
});

class QuickEntry extends ConsumerStatefulWidget {
  const QuickEntry({super.key});

  @override
  ConsumerState<QuickEntry> createState() => _QuickEntryState();
}

class _QuickEntryState extends ConsumerState<QuickEntry> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _nameFocus = FocusNode();
  final _amountFocus = FocusNode();
  List<_Suggestion> _suggestions = [];
  String? _unit;
  int? _catalogId;
  String? _error;
  int _request = 0;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Future<void> _search(String text) async {
    final request = ++_request;
    setState(() {
      _suggestions = [];
      _error = null;
      _unit = null;
      _catalogId = null;
    });
    final prefix = escapeLikePrefix(text);
    if (prefix.isEmpty) return;
    try {
      final rows = await ref
          .read(appDatabaseProvider)
          .autoSuggestItems(prefix)
          .get();
      if (!mounted || request != _request) return;
      setState(() {
        _suggestions = [
          for (final row in rows)
            (
              name: row.name,
              price: row.unitPricePaise,
              unit: row.unit,
              source: row.source,
            ),
        ];
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _error = 'Suggestions unavailable. Enter the price manually.';
        });
      }
    }
  }

  Future<void> _choose(_Suggestion item) async {
    final request = ++_request;
    int? catalogId;
    if (item.source == 'catalog') {
      final db = ref.read(appDatabaseProvider);
      try {
        // Match the latest active row selected by the suggestion query.
        final query = db.select(db.catalogItems)
          ..where((c) => c.name.equals(item.name) & c.isActive.equals(1))
          ..orderBy([(c) => OrderingTerm.desc(c.id)])
          ..limit(1);
        final row = await query.getSingle();
        catalogId = row.id;
      } catch (_) {
        if (mounted && request == _request) {
          setState(() => _error = 'Could not load this catalog item. Try again.');
        }
        return;
      }
    }
    if (!mounted || request != _request) return;
    setState(() {
      _name.text = item.name;
      _amount.text = formatRupeesPlain(item.price);
      _amount.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _amount.text.length,
      );
      _unit = item.unit;
      _catalogId = catalogId;
      _suggestions = [];
      _error = null;
    });
    _amountFocus.requestFocus();
  }

  void _add() {
    final name = _name.text.trim();
    final price = tryParseRupeesToPaise(_amount.text);
    if (name.isEmpty || price == null) {
      setState(() {
        _error = name.isEmpty
            ? 'Enter an item name.'
            : 'Enter a valid rupee amount.';
      });
      (name.isEmpty ? _nameFocus : _amountFocus).requestFocus();
      return;
    }

    ref.read(billingDraftProvider.notifier).addLine(
      DraftLine(
        name: name,
        unitPricePaise: price,
        unit: _unit,
        catalogItemId: _catalogId,
      ),
    );
    _name.clear();
    _amount.clear();
    _search('');
    _nameFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              flex: 5,
              child: TextField(
                controller: _name,
                focusNode: _nameFocus,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Item name'),
                onChanged: _search,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: TextField(
                controller: _amount,
                focusNode: _amountFocus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  prefixText: '₹ ',
                ),
                onChanged: (_) {
                  // An in-flight catalog lookup must not replace a typed price.
                  _request++;
                },
                onEditingComplete: _add,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: _add,
              child: const Text('+ Add'),
            ),
          ],
        ),
        if (_error case final message?)
          Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_suggestions.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final item in _suggestions)
                  ActionChip(
                    label: Text('${item.name} · ${formatRupees(item.price)}'),
                    onPressed: () => _choose(item),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
