import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/checkout_payment_plan.dart';
import 'ledger_types.dart';

part 'app_database.g.dart';

@DriftDatabase(include: {'schema.drift'})
class AppDatabase extends _$AppDatabase {
  /// Pass an in-memory executor in tests: AppDatabase(NativeDatabase.memory()).
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'shopbill'));

  /// Keep at 1 while you test with fake data on your own phone.
  /// From the first REAL bill on your dad's phone, every schema change needs a
  /// numbered migration in onUpgrade (plan section 7.8).
  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async => m.createAll(), // tables, indexes and triggers from schema.drift
        beforeOpen: (details) async {
          // Must run on EVERY launch, outside any transaction.
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA journal_mode = WAL;');
        },
      );

  Future<CreatedBillResult> createBillWithPayments({
    required int nowEpoch,
    required List<BillItemInput> items,
    required CheckoutPaymentPlan plan,
    int? customerId,
    int discountPaise = 0,
    String? note,
    String? shopNameOverride,
    String? ownerPhoneOverride,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('A bill must have at least one item.');
    }

    final lines = <({BillItemInput item, String name, int lineTotalPaise})>[];
    int subtotalPaise = 0;
    for (final item in items) {
      final name = item.name.trim();
      if (name.isEmpty) throw ArgumentError('Item name must not be blank.');
      if (!item.qty.isFinite || item.qty <= 0) {
        throw ArgumentError.value(
          item.qty,
          'qty',
          'Must be finite and positive',
        );
      }
      if (item.unitPricePaise < 0) {
        throw ArgumentError.value(
          item.unitPricePaise,
          'unitPricePaise',
          'Must be non-negative',
        );
      }

      final lineTotalPaise = item.lineTotalPaise;
      subtotalPaise += lineTotalPaise;
      lines.add((item: item, name: name, lineTotalPaise: lineTotalPaise));
    }

    final discount = discountPaise.clamp(0, subtotalPaise).toInt();
    final totalPaise = subtotalPaise - discount;
    if (plan.billTotalPaise != totalPaise ||
        plan.billPaymentPaise + plan.udhaarPaise != totalPaise) {
      throw StateError('Checkout payment plan does not match the bill total.');
    }
    if (customerId == null && plan.udhaarPaise > 0) {
      throw StateError('Add a customer name or phone to save udhaar.');
    }
    if (customerId == null && plan.advancePaise > 0) {
      throw StateError('Walk-in bills cannot store an advance balance.');
    }

    final Value<int?> customer = customerId == null
        ? const Value.absent()
        : Value(customerId);
    return transaction(() async {
      final shop = await (select(shopProfile)..where((s) => s.id.equals(1)))
          .getSingleOrNull();
      if (shop == null) throw StateError('Shop profile is missing.');

      final sequence = shop.lastBillSeq + 1;
      final billNumber = '${shop.billPrefix}$sequence';
      await (update(shopProfile)..where((s) => s.id.equals(1))).write(
        ShopProfileCompanion(
          lastBillSeq: Value(sequence),
          updatedAt: Value(nowEpoch),
        ),
      );

      final billId = await into(bills).insert(
        BillsCompanion.insert(
          billNumber: billNumber,
          customerId: customer,
          subtotalPaise: subtotalPaise,
          discountPaise: Value(discount),
          totalPaise: totalPaise,
          note: _optionalText(note),
          shopNameOverride: _optionalText(shopNameOverride),
          ownerPhoneOverride: _optionalText(ownerPhoneOverride),
          createdAt: nowEpoch,
        ),
      );

      await batch(
        (b) => b.insertAll(billItems, [
          for (final line in lines)
            BillItemsCompanion.insert(
              billId: billId,
              catalogItemId: line.item.catalogItemId == null
                  ? const Value.absent()
                  : Value(line.item.catalogItemId),
              itemName: line.name,
              qty: Value(line.item.qty),
              unit: line.item.unit == null
                  ? const Value.absent()
                  : Value(line.item.unit),
              unitPricePaise: line.item.unitPricePaise,
              lineTotalPaise: line.lineTotalPaise,
            ),
        ]),
      );

      if (plan.billPaymentPaise > 0) {
        await into(payments).insert(
          PaymentsCompanion.insert(
            billId: Value(billId),
            customerId: customer,
            amountPaise: plan.billPaymentPaise,
            mode: Value(plan.mode.name),
            paidAt: nowEpoch,
          ),
        );
      }
      if (plan.advancePaise > 0) {
        await into(payments).insert(
          PaymentsCompanion.insert(
            sourceBillId: Value(billId),
            customerId: customer,
            amountPaise: plan.advancePaise,
            mode: Value(plan.mode.name),
            note: Value('Advance from $billNumber'),
            paidAt: nowEpoch,
          ),
        );
      }

      return CreatedBillResult(billId, billNumber, totalPaise);
    });
  }

  Future<VoidPreview> getVoidPreview(int billId) {
    return transaction(() async {
      final bill = await (select(bills)..where((b) => b.id.equals(billId)))
          .getSingleOrNull();
      if (bill == null) throw StateError('Bill $billId does not exist.');

      final billPayments = await _sumActivePayments(
        billId,
        linkedAdvance: false,
      );
      final linkedAdvance = await _sumActivePayments(
        billId,
        linkedAdvance: true,
      );
      return VoidPreview(
        bill.billNumber,
        bill.status == 'void',
        billPayments,
        linkedAdvance,
      );
    });
  }

  Future<int> _sumActivePayments(
    int billId, {
    required bool linkedAdvance,
  }) async {
    final billColumn = linkedAdvance ? 'source_bill_id' : 'bill_id';
    final row = await customSelect(
      'SELECT COALESCE(SUM(amount_paise), 0) AS total FROM payments '
      'WHERE $billColumn = ? AND status = ?',
      variables: [Variable<int>(billId), const Variable<String>('active')],
      readsFrom: {payments},
    ).getSingle();
    return row.read<int>('total');
  }

  Future<bool> voidBill(int billId, {bool alsoVoidAdvance = false}) {
    return transaction(() async {
      final changed = await (update(bills)
            ..where((b) => b.id.equals(billId) & b.status.equals('active')))
          .write(const BillsCompanion(status: Value('void')));
      if (changed == 0) return false;

      await (update(payments)
            ..where((p) => p.billId.equals(billId) & p.status.equals('active')))
          .write(const PaymentsCompanion(status: Value('void')));
      if (alsoVoidAdvance) {
        await (update(payments)..where(
              (p) => p.sourceBillId.equals(billId) & p.status.equals('active'),
            ))
            .write(const PaymentsCompanion(status: Value('void')));
      }
      return true;
    });
  }

  Future<int> recordKhataPayment({
    required int customerId,
    required int amountPaise,
    required PaymentMode mode,
    required int nowEpoch,
    String? note,
  }) async {
    if (amountPaise <= 0) {
      throw ArgumentError.value(amountPaise, 'amountPaise', 'Must be positive');
    }

    return into(payments).insert(
      PaymentsCompanion.insert(
        customerId: Value(customerId),
        amountPaise: amountPaise,
        mode: Value(mode.name),
        paidAt: nowEpoch,
        note: _optionalText(note),
      ),
    );
  }

  Future<bool> voidKhataPayment(int paymentId) async {
    final changed = await (update(payments)..where(
          (p) => p.id.equals(paymentId) &
              p.status.equals('active') &
              p.billId.isNull(),
        ))
        .write(const PaymentsCompanion(status: Value('void')));
    return changed > 0;
  }
}

Value<String?> _optionalText(String? text) {
  if (text == null || text.trim().isEmpty) return const Value.absent();
  return Value(text);
}
