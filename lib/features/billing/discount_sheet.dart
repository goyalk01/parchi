// ignore_for_file: deprecated_member_use

import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../../domain/money.dart';

typedef DiscountChoice = ({DiscountType type, int value});

class DiscountSheet extends StatefulWidget {
  const DiscountSheet({super.key, required this.type, required this.value});

  final DiscountType type;
  final int value;

  @override
  State<DiscountSheet> createState() => _DiscountSheetState();
}

class _DiscountSheetState extends State<DiscountSheet> {
  late DiscountType _type = widget.type;
  late final _amount = TextEditingController(
    text: widget.value == 0 ? '' : formatRupeesPlain(widget.value),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _apply() {
    // Paise per rupee and basis points per percent both scale by 100.
    final parsed = tryParseRupeesToPaise(_amount.text);
    if (parsed == null) {
      setState(() => _error = 'Enter a number with up to two decimal places.');
      return;
    }
    final value = _type == DiscountType.percent ? min(parsed, 10000) : parsed;
    Navigator.pop(context, (type: _type, value: value));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text('Discount', style: Theme.of(context).textTheme.titleLarge),
        SegmentedButton<DiscountType>(
          segments: const [
            ButtonSegment(value: DiscountType.flat, label: Text('Flat (₹)')),
            ButtonSegment(value: DiscountType.percent, label: Text('Percent (%)')),
          ],
          selected: {_type},
          onSelectionChanged: (types) => setState(() {
            _type = types.single;
            _amount.clear();
            _error = null;
          }),
        ),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: _type == DiscountType.flat ? 'Discount amount' : 'Percentage',
            errorText: _error,
            errorMaxLines: 2,
          ),
          onSubmitted: (_) => _apply(),
        ),
        FilledButton(onPressed: _apply, child: const Text('Apply Discount')),
        TextButton(
          onPressed: () => Navigator.pop(context, (type: DiscountType.flat, value: 0)),
          child: const Text('Clear'),
        ),
      ],
    );
  }
}
