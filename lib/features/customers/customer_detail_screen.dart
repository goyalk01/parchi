// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/app_database.dart';
import '../../db/ledger_types.dart';
import '../../domain/fifo_allocation.dart';
import '../../domain/money.dart';
import '../../providers/app_providers.dart';
import '../../services/receipt_data.dart';
import '../bills/bill_detail_screen.dart';
import '../receipts/receipt_widget.dart';
import '../shared/app_spacing.dart';
import '../shared/form_sheet.dart';
import '../shared/payment_labels.dart';
import 'balance_label.dart';
import 'customer_form_sheet.dart';
import 'receive_payment_sheet.dart';
import 'whatsapp_reminder.dart';

enum _PaymentMenuAction { voidPayment }

class CustomerDetailScreen extends ConsumerStatefulWidget {
  const CustomerDetailScreen({super.key, required this.customerId});

  final int customerId;

  @override
  ConsumerState<CustomerDetailScreen> createState() =>
      _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends ConsumerState<CustomerDetailScreen> {
  AppDatabase? _db;
  Stream<CustomerRecord?>? _customerStream;
  Stream<int>? _pendingStream;
  Stream<List<BillFifoInput>>? _fifoBillsStream;
  Stream<int>? _lumpSumStream;
  Stream<List<CustomerPaymentRow>>? _paymentsStream;
  bool _sendingReminder = false;
  bool _voidingPayment = false;

  void _ensureStreams(AppDatabase db) {
    if (identical(_db, db)) return;
    _db = db;
    _customerStream = db.watchCustomerById(widget.customerId);
    _pendingStream = db.customerPending(widget.customerId).watchSingle();
    _fifoBillsStream = db.customerBillsForFifo(widget.customerId).watch().map(
      (rows) => [
        for (final row in rows)
          BillFifoInput(
            row.billId,
            row.billNumber,
            row.createdAt,
            row.totalPaise,
            row.directPaidPaise,
          ),
      ],
    );
    _lumpSumStream = db.customerLumpSumPaid(widget.customerId).watchSingle();
    _paymentsStream = db.watchCustomerPayments(widget.customerId);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _editCustomer(CustomerRecord customer) async {
    await showFormSheet<int>(
      context,
      CustomerFormSheet(existing: customer),
    );
  }

  Future<void> _receivePayment({
    required CustomerRecord customer,
    required int pendingPaise,
    required ShopProfileView shop,
  }) async {
    final displayName = customer.name ?? customer.phone ?? '';
    await showFormSheet<bool>(
      context,
      ReceivePaymentSheet(
        customerId: customer.id,
        customerName: displayName,
        pendingPaise: pendingPaise,
        shopName: shop.shopName,
        upiId: shop.upiId,
      ),
    );
  }

  Future<void> _sendReminder({
    required CustomerRecord customer,
    required int pendingPaise,
    required ShopProfileView shop,
  }) async {
    if (_sendingReminder) return;
    setState(() => _sendingReminder = true);
    try {
      await sendWhatsAppReminder(
        shopName: shop.shopName,
        pendingPaise: pendingPaise,
        customerName: customer.name,
        customerPhone: customer.phone,
        upiId: shop.upiId,
      );
    } catch (_) {
      if (mounted) _showMessage('Could not open WhatsApp or share sheet.');
    } finally {
      if (mounted) setState(() => _sendingReminder = false);
    }
  }

  Future<void> _openBill(int billId) async {
    final duplicate = await Navigator.push<ReceiptData>(
      context,
      MaterialPageRoute(builder: (_) => BillDetailScreen(billId: billId)),
    );
    if (!mounted || duplicate == null) return;
    Navigator.pop(context, duplicate);
  }

  Future<void> _confirmVoidPayment(CustomerPaymentRow payment) async {
    if (_voidingPayment || payment.status != 'active' || payment.billId != null) {
      return;
    }
    final amount = formatRupees(payment.amountPaise);
    final mode = paymentModeLabel(payment.mode);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Void payment?'),
        content: Text(
          'Void $amount ($mode)? This keeps it in history as voided and '
          'updates the balance. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Void payment'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _voidingPayment = true);
    try {
      final voided = await ref
          .read(appDatabaseProvider)
          .voidKhataPayment(payment.paymentId);
      if (!mounted) return;
      _showMessage(voided ? 'Payment voided.' : 'Payment was already voided.');
    } catch (_) {
      if (mounted) _showMessage('Could not void the payment. Try again.');
    } finally {
      if (mounted) setState(() => _voidingPayment = false);
    }
  }

  String _paymentKindLabel(CustomerPaymentRow payment) {
    if (payment.billId != null) {
      return 'On ${payment.billNumber ?? '#${payment.billId}'}';
    }
    if (payment.sourceBillId != null) {
      return 'Advance from ${payment.sourceBillNumber ?? '#${payment.sourceBillId}'}';
    }
    return 'Khata payment';
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    _ensureStreams(db);
    final shop = ref.watch(shopProfileProvider).value;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return StreamBuilder<CustomerRecord?>(
      stream: _customerStream,
      builder: (context, customerSnapshot) {
        if (customerSnapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Customer')),
            body: const Center(child: Text('Could not load this customer.')),
          );
        }
        if (customerSnapshot.connectionState == ConnectionState.waiting &&
            !customerSnapshot.hasData) {
          return Scaffold(
            appBar: AppBar(title: const Text('Customer')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final customer = customerSnapshot.data;
        if (customer == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Customer')),
            body: const Center(child: Text('Customer not found.')),
          );
        }

        final displayName = customer.name ?? customer.phone ?? 'Customer';
        final phone = customer.name != null ? customer.phone : null;
        final notes = customer.notes;

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: Text(displayName),
              actions: [
                IconButton(
                  tooltip: 'Edit customer',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _editCustomer(customer),
                ),
              ],
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StreamBuilder<int>(
                  stream: _pendingStream,
                  builder: (context, pendingSnapshot) {
                    final pendingPaise = pendingSnapshot.data;
                    final kind = pendingPaise == null
                        ? null
                        : balanceKind(pendingPaise);
                    final balanceColor = switch (kind) {
                      BalanceKind.owes => colors.error,
                      BalanceKind.advance => colors.tertiary,
                      BalanceKind.settled || null => colors.onSurfaceVariant,
                    };
                    final balanceIcon = switch (kind) {
                      BalanceKind.owes => Icons.arrow_upward,
                      BalanceKind.advance => Icons.arrow_downward,
                      BalanceKind.settled || null => Icons.check_circle_outline,
                    };
                    return Padding(
                      padding: const EdgeInsets.all(AppSpacing.field),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpacing.compact,
                        children: [
                          if (phone != null) Text(phone),
                          if (notes != null)
                            Text(
                              notes,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          if (pendingPaise != null)
                            Row(
                              spacing: AppSpacing.compact,
                              children: [
                                Icon(balanceIcon, color: balanceColor),
                                Expanded(
                                  child: Text(
                                    balanceText(pendingPaise),
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(color: balanceColor),
                                  ),
                                ),
                              ],
                            ),
                          Wrap(
                            spacing: AppSpacing.compact,
                            runSpacing: AppSpacing.compact,
                            children: [
                              FilledButton.icon(
                                onPressed: shop == null || pendingPaise == null
                                    ? null
                                    : () => _receivePayment(
                                          customer: customer,
                                          pendingPaise: pendingPaise,
                                          shop: shop,
                                        ),
                                icon: const Icon(Icons.payments_outlined),
                                label: const Text('Receive Payment'),
                              ),
                              if (pendingPaise != null && pendingPaise > 0)
                                OutlinedButton.icon(
                                  onPressed: shop == null || _sendingReminder
                                      ? null
                                      : () => _sendReminder(
                                            customer: customer,
                                            pendingPaise: pendingPaise,
                                            shop: shop,
                                          ),
                                  icon: const Icon(Icons.chat_outlined),
                                  label: const Text('WhatsApp Reminder'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const TabBar(
                  tabs: [
                    Tab(text: 'Bills'),
                    Tab(text: 'Payments'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _BillsTabView(
                        fifoBillsStream: _fifoBillsStream,
                        lumpSumStream: _lumpSumStream,
                        onOpenBill: _openBill,
                      ),
                      _PaymentsTabView(
                        paymentsStream: _paymentsStream,
                        kindLabel: _paymentKindLabel,
                        busy: _voidingPayment,
                        onVoidPayment: _confirmVoidPayment,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BillsTabView extends StatelessWidget {
  const _BillsTabView({
    required this.fifoBillsStream,
    required this.lumpSumStream,
    required this.onOpenBill,
  });

  final Stream<List<BillFifoInput>>? fifoBillsStream;
  final Stream<int>? lumpSumStream;
  final ValueChanged<int> onOpenBill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return StreamBuilder<List<BillFifoInput>>(
      stream: fifoBillsStream,
      builder: (context, billsSnapshot) {
        if (billsSnapshot.hasError) {
          return const Center(child: Text('Could not load bills.'));
        }
        final activeBills = billsSnapshot.data;
        if (activeBills == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return StreamBuilder<int>(
          stream: lumpSumStream,
          builder: (context, lumpSnapshot) {
            if (lumpSnapshot.hasError) {
              return const Center(child: Text('Could not load payments.'));
            }
            final lumpSum = lumpSnapshot.data;
            if (lumpSum == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final summary = computeCustomerFifo(
              activeBills: activeBills,
              lumpSumPaidPaise: lumpSum,
            );
            if (summary.billsNewestFirst.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.page),
                  child: Text('No active bills for this customer yet.'),
                ),
              );
            }
            return ListView.separated(
              itemCount: summary.billsNewestFirst.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = summary.billsNewestFirst[index];
                final badgeColor = switch (entry.badge) {
                  BillPaymentBadge.paid => colors.tertiary,
                  BillPaymentBadge.partial => colors.secondary,
                  BillPaymentBadge.unpaid => colors.error,
                };
                final badgeIcon = switch (entry.badge) {
                  BillPaymentBadge.paid => Icons.check_circle_outline,
                  BillPaymentBadge.partial => Icons.timelapse,
                  BillPaymentBadge.unpaid => Icons.schedule,
                };
                final badgeText = switch (entry.badge) {
                  BillPaymentBadge.paid => 'Paid',
                  BillPaymentBadge.partial => 'Partial',
                  BillPaymentBadge.unpaid => 'Unpaid',
                };
                return ListTile(
                  title: Text(entry.bill.billNumber),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(billDateTime(entry.bill.createdAt)),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.compact,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: AppSpacing.compact,
                            children: [
                              Icon(badgeIcon, color: badgeColor),
                              Text(
                                badgeText,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: badgeColor,
                                ),
                              ),
                            ],
                          ),
                          if (entry.remainingDuePaise > 0)
                            Text(
                              'Due ${formatRupees(entry.remainingDuePaise)}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.error,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  trailing: Text(
                    formatRupees(entry.bill.totalPaise),
                    style: theme.textTheme.titleMedium,
                  ),
                  onTap: () => onOpenBill(entry.bill.billId),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _PaymentsTabView extends StatelessWidget {
  const _PaymentsTabView({
    required this.paymentsStream,
    required this.kindLabel,
    required this.busy,
    required this.onVoidPayment,
  });

  final Stream<List<CustomerPaymentRow>>? paymentsStream;
  final String Function(CustomerPaymentRow payment) kindLabel;
  final bool busy;
  final ValueChanged<CustomerPaymentRow> onVoidPayment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return StreamBuilder<List<CustomerPaymentRow>>(
      stream: paymentsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Could not load payments.'));
        }
        final payments = snapshot.data;
        if (payments == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (payments.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.page),
              child: Text('No payments recorded for this customer yet.'),
            ),
          );
        }
        return ListView.separated(
          itemCount: payments.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final payment = payments[index];
            final isVoid = payment.status == 'void';
            final canVoid = !isVoid && payment.billId == null;
            final note = payment.note;
            final mutedColor = colors.onSurfaceVariant;
            final amountStyle = theme.textTheme.titleMedium?.copyWith(
              color: isVoid ? mutedColor : null,
              decoration: isVoid ? TextDecoration.lineThrough : null,
            );
            final details = [
              paymentModeLabel(payment.mode),
              kindLabel(payment),
              if (isVoid) 'Voided',
            ].join(' · ');

            return ListTile(
              title: Text(formatRupees(payment.amountPaise), style: amountStyle),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    details,
                    style: isVoid
                        ? theme.textTheme.bodyMedium?.copyWith(color: mutedColor)
                        : null,
                  ),
                  Text(
                    billDateTime(payment.paidAt),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: mutedColor,
                    ),
                  ),
                  if (note != null)
                    Text(
                      note,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: mutedColor,
                      ),
                    ),
                ],
              ),
              trailing: canVoid
                  ? PopupMenuButton<_PaymentMenuAction>(
                      enabled: !busy,
                      onSelected: (action) {
                        switch (action) {
                          case _PaymentMenuAction.voidPayment:
                            onVoidPayment(payment);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: _PaymentMenuAction.voidPayment,
                          child: Text('Void payment'),
                        ),
                      ],
                    )
                  : null,
              onLongPress: canVoid && !busy
                  ? () => onVoidPayment(payment)
                  : null,
            );
          },
        );
      },
    );
  }
}
