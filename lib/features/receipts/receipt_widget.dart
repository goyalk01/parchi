// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/money.dart';
import '../../domain/upi_uri.dart';
import '../../services/receipt_data.dart';
import '../shared/app_spacing.dart';

DateTime _local(int epoch) => DateTime.fromMillisecondsSinceEpoch(epoch * 1000);

String billDateTime(int epoch) =>
    DateFormat('d MMM yyyy, h:mm a', 'en_US').format(_local(epoch));

String? _text(String? value) =>
    value == null || value.trim().isEmpty ? null : value.trim();

class ReceiptWidget extends StatelessWidget {
  const ReceiptWidget({super.key, required this.data});

  static const width = 360.0;
  final ReceiptData data;

  static const _bold = TextStyle(
    fontFamily: 'NotoSans',
    fontFamilyFallback: ['NotoSansDevanagari'],
    fontWeight: FontWeight.bold,
  );
  static const _muted = TextStyle(
    fontFamily: 'NotoSans',
    fontFamilyFallback: ['NotoSansDevanagari'],
    color: Color(0xff505c60),
    fontSize: 12,
  );
  static const _red = Color(0xffb42318);
  static const _rule = Divider(color: Color(0xffcbd5d5), height: 20);

  String _quantity(ReceiptLine line) {
    final qty = line.qty.toString().replaceFirst(RegExp(r'\.0$'), '');
    final unit = _text(line.unit);
    return unit == null ? qty : '$qty $unit';
  }

  TableRow _row(List<String> cells, {bool heading = false}) {
    return TableRow(
      decoration: heading ? const BoxDecoration(color: Color(0xffeef4f3)) : null,
      children: [
        for (var i = 0; i < cells.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
            child: Text(
              cells[i],
              textAlign: i == 0 ? TextAlign.left : TextAlign.right,
              style: heading ? _bold : null,
            ),
          ),
      ],
    );
  }

  Widget _items() {
    final detailed = data.lines.any(
      (line) => line.qty != 1 || _text(line.unit) != null,
    );
    return Table(
      columnWidths: detailed
          ? const {
              0: FlexColumnWidth(3.5),
              1: FlexColumnWidth(2),
              2: FlexColumnWidth(2.3),
              3: FlexColumnWidth(2.7),
            }
          : const {0: FlexColumnWidth(2), 1: FlexColumnWidth()},
      children: [
        _row(['Item', if (detailed) ...['Qty', 'Rate'], 'Amount'], heading: true),
        for (final line in data.lines)
          _row([
            line.name,
            if (detailed) ...[_quantity(line), formatRupees(line.unitPricePaise)],
            formatRupees(line.lineTotalPaise),
          ]),
      ],
    );
  }

  Widget _amount(String label, int paise, {TextStyle? style}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Expanded(
            child: Text(formatRupees(paise), textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = _text(data.customerName);
    final phone = _text(data.customerPhone);
    final mode = _text(data.paymentModeLabel);
    final uri = data.status == 'active' && data.duePaise > 0
        ? buildUpiPaymentUri(
            upiId: data.upiId,
            payeeName: data.shopName,
            amountPaise: data.duePaise,
            transactionNote: 'Bill ${data.billNumber}',
          )
        : null;
    final asOf = DateFormat('d MMM yyyy', 'en_US').format(_local(data.asOfEpoch));
    return Container(
      width: width,
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontFamily: 'NotoSans',
          fontFamilyFallback: ['NotoSansDevanagari'],
          fontSize: 14,
          height: 1.5,
          color: Color(0xff172529),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (data.status == 'void')
              Container(
                color: _red,
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 12),
                child: const Text(
                  'VOID / CANCELLED BILL',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'NotoSans',
                    fontFamilyFallback: ['NotoSansDevanagari'],
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            if (data.logoBytes case final logo?)
              Center(child: Image.memory(logo, width: 64, height: 64)),
            Text(
              data.shopName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'NotoSans',
                fontFamilyFallback: ['NotoSansDevanagari'],
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (_text(data.address) case final address?)
              Text(address, textAlign: TextAlign.center),
            if (_text(data.ownerPhone) case final number?)
              Text('Phone: $number', textAlign: TextAlign.center),
            if (_text(data.gstin) case final gstin?)
              Text('GSTIN: $gstin', textAlign: TextAlign.center),
            const SizedBox(height: 4),
            const Text(
              'Cash Memo — Not a Tax Invoice',
              textAlign: TextAlign.center,
              style: _muted,
            ),
            _rule,
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text('Bill ${data.billNumber}', style: _bold),
                Text(billDateTime(data.createdAt), style: _muted),
              ],
            ),
            if (name != null || phone != null) ...[
              const SizedBox(height: 8),
              Text([?name, ?phone].join(' · ')),
              if (name != null && data.visitNumber != null && data.visitNumber! > 0)
                Text('Visit #${data.visitNumber}', style: _muted),
            ],
            const SizedBox(height: 12),
            _items(),
            _rule,
            if (data.discountPaise > 0) ...[
              _amount('Subtotal', data.subtotalPaise),
              _amount('Discount', -data.discountPaise),
            ],
            _amount('Total', data.totalPaise, style: _bold.copyWith(fontSize: 19)),
            if (data.paidPaise > 0)
              _amount(mode == null ? 'Paid' : 'Paid ($mode)', data.paidPaise),
            if (data.duePaise > 0)
              _amount('Balance Due', data.duePaise, style: _bold.copyWith(color: _red)),
            if (_text(data.note) case final note?) ...[
              _rule,
              Text('Note: $note'),
            ],
            if (uri != null) ...[
              _rule,
              Text('Pay ${formatRupees(data.duePaise)} by UPI', textAlign: TextAlign.center),
              Center(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(AppSpacing.compact),
                  child: QrImageView(
                    data: uri,
                    size: 156,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
              ),
              Text(data.upiId!, style: _bold, textAlign: TextAlign.center),
              Text('Balance as on $asOf', style: _muted, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}
