import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/checkout_payment_plan.dart';
import '../domain/fifo_allocation.dart';
import 'ledger_types.dart';

part 'app_database.g.dart';

@DriftDatabase(include: {'schema.drift'})
class AppDatabase extends _$AppDatabase {
  /// Pass an in-memory executor in tests: AppDatabase(NativeDatabase.memory()).
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'shopbill'));

  Future<void>? _closing;

  @override
  Future<void> close() => _closing ??= super.close();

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

  Stream<ShopProfileView?> watchShopProfile() {
    final query = select(shopProfile)..where((shop) => shop.id.equals(1));
    return query.watchSingleOrNull().map(
      (shop) => shop == null
          ? null
          : ShopProfileView(
              shopName: shop.shopName,
              billPrefix: shop.billPrefix,
              ownerName: shop.ownerName,
              ownerPhone: shop.ownerPhone,
              address: shop.address,
              upiId: shop.upiId,
              gstin: shop.gstin,
              logoBytes: shop.logoBytes,
            ),
    );
  }

  Future<void> updateShopProfile({
    required String shopName,
    String? ownerName,
    String? ownerPhone,
    String? address,
    String? upiId,
    String? gstin,
    Uint8List? logoBytes,
    bool clearLogo = false,
    required String billPrefix,
    required int nowEpoch,
  }) async {
    final name = shopName.trim();
    if (name.isEmpty) throw ArgumentError('Enter a shop name.');
    final prefixError = billPrefixError(billPrefix);
    if (prefixError != null) throw ArgumentError(prefixError);
    if (logoBytes != null && logoBytes.lengthInBytes > 65536) {
      throw ArgumentError('The shop logo must be at most 64 KB.');
    }

    final changed = await (update(shopProfile)..where((s) => s.id.equals(1)))
        .write(
          ShopProfileCompanion(
            shopName: Value(name),
            ownerName: Value(_trimToNull(ownerName)),
            ownerPhone: Value(_trimToNull(ownerPhone)),
            address: Value(_trimToNull(address)),
            upiId: Value(_trimToNull(upiId)),
            gstin: Value(_trimToNull(gstin)),
            billPrefix: Value(billPrefix.trim()),
            logoBytes: clearLogo
                ? const Value(null)
                : Value.absentIfNull(logoBytes),
            updatedAt: Value(nowEpoch),
          ),
        );
    if (changed == 0) throw StateError('Shop profile is missing.');
  }

  Stream<List<CatalogEntry>> watchCatalogItems({bool includeInactive = false}) {
    final query = select(catalogItems);
    if (!includeInactive) query.where((item) => item.isActive.equals(1));
    return query.watch().map((rows) {
      final entries = [
        for (final row in rows)
          CatalogEntry(
            id: row.id,
            name: row.name,
            pricePaise: row.defaultPricePaise,
            unit: row.unit,
            active: row.isActive == 1,
          ),
      ];
      entries.sort((a, b) {
        final order = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
      return entries;
    });
  }

  Future<int> addCatalogItem({
    required String name,
    required int pricePaise,
    String? unit,
    required int nowEpoch,
  }) async {
    final itemName = _validateCatalogItem(name, pricePaise);
    return transaction(() async {
      await _checkCatalogName(itemName);
      return into(catalogItems).insert(
        CatalogItemsCompanion.insert(
          name: itemName,
          defaultPricePaise: pricePaise,
          unit: Value(_trimToNull(unit)),
          isActive: const Value(1),
          createdAt: nowEpoch,
        ),
      );
    });
  }

  Future<void> updateCatalogItem({
    required int id,
    required String name,
    required int pricePaise,
    String? unit,
  }) async {
    final itemName = _validateCatalogItem(name, pricePaise);
    await transaction(() async {
      await _checkCatalogName(itemName, exceptId: id);
      final changed = await (update(catalogItems)..where((c) => c.id.equals(id)))
          .write(
            CatalogItemsCompanion(
              name: Value(itemName),
              defaultPricePaise: Value(pricePaise),
              unit: Value(_trimToNull(unit)),
            ),
          );
      if (changed == 0) throw StateError('Catalog item is missing.');
    });
  }

  Future<void> setCatalogItemActive(int id, bool active) {
    return transaction(() async {
      final row = await (select(catalogItems)..where((c) => c.id.equals(id)))
          .getSingleOrNull();
      if (row == null) throw StateError('Catalog item is missing.');
      if (active) await _checkCatalogName(row.name, exceptId: id);
      await (update(catalogItems)..where((c) => c.id.equals(id))).write(
        CatalogItemsCompanion(isActive: Value(active ? 1 : 0)),
      );
    });
  }

  Future<void> _checkCatalogName(String name, {int? exceptId}) async {
    final query = select(catalogItems)..where((item) => item.isActive.equals(1));
    final foldedName = name.toLowerCase();
    final activeItems = await query.get();
    if (activeItems.any(
      (item) => item.id != exceptId && item.name.toLowerCase() == foldedName,
    )) {
      throw StateError('An item with this name already exists.');
    }
  }

  Stream<int> watchActiveBillCount() => customSelect(
    "SELECT COUNT(*) AS count FROM bills WHERE status = 'active'",
    readsFrom: {bills},
  ).watchSingle().map((row) => row.read<int>('count'));

  Future<DatabaseSummary> readDatabaseSummary() =>
      _databaseSummary().getSingle();

  Stream<DatabaseSummary> watchDatabaseSummary() =>
      _databaseSummary().watchSingle();

  Selectable<DatabaseSummary> _databaseSummary() => customSelect(
    '''
      SELECT (SELECT COUNT(*) FROM bills WHERE status = 'active') AS active_bills,
             (SELECT COUNT(*) FROM bills) AS bills,
             (SELECT COUNT(*) FROM customers) AS customers,
             sqlite_version() AS version
    ''',
    readsFrom: {bills, customers},
  ).map(
    (row) => (
      activeBillCount: row.read<int>('active_bills'),
      billCount: row.read<int>('bills'),
      customerCount: row.read<int>('customers'),
      sqliteVersion: row.read<String>('version'),
    ),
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

      var sequence = shop.lastBillSeq + 1;
      var billNumber = '${shop.billPrefix}$sequence';
      // A changed prefix can produce a number used by a previous prefix.
      while (await (select(bills)..where((b) => b.billNumber.equals(billNumber)))
              .getSingleOrNull() != null) {
        sequence++;
        billNumber = '${shop.billPrefix}$sequence';
      }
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

  Stream<List<CustomerPaymentRow>> watchCustomerPayments(int customerId) {
    return customSelect(
      '''
        SELECT p.id,
               p.amount_paise,
               p.mode,
               p.status,
               p.note,
               p.paid_at,
               p.bill_id,
               p.source_bill_id,
               b.bill_number AS bill_number,
               sb.bill_number AS source_bill_number
        FROM payments p
        LEFT JOIN bills b ON b.id = p.bill_id
        LEFT JOIN bills sb ON sb.id = p.source_bill_id
        WHERE p.customer_id = ?
        ORDER BY p.paid_at DESC, p.id DESC
      ''',
      variables: [Variable<int>(customerId)],
      readsFrom: {payments, bills},
    ).watch().map(
      (rows) => [
        for (final row in rows)
          CustomerPaymentRow(
            paymentId: row.read<int>('id'),
            amountPaise: row.read<int>('amount_paise'),
            mode: row.read<String>('mode'),
            status: row.read<String>('status'),
            note: row.readNullable<String>('note'),
            paidAt: row.read<int>('paid_at'),
            billId: row.readNullable<int>('bill_id'),
            sourceBillId: row.readNullable<int>('source_bill_id'),
            billNumber: row.readNullable<String>('bill_number'),
            sourceBillNumber: row.readNullable<String>('source_bill_number'),
          ),
      ],
    );
  }

  Stream<CustomerRecord?> watchCustomerById(int customerId) {
    final query = select(customers)..where((c) => c.id.equals(customerId));
    return query.watchSingleOrNull().map(
      (row) => row == null
          ? null
          : (
              id: row.id,
              name: row.name,
              phone: row.phone,
              notes: row.notes,
              createdAt: row.createdAt,
            ),
    );
  }

  Future<String?> findCustomerDisplayNameByPhone(
    String normalizedPhone, {
    int? excludeCustomerId,
  }) async {
    final row = await (select(customers)
          ..where((c) => c.phone.equals(normalizedPhone)))
        .getSingleOrNull();
    if (row == null || row.id == excludeCustomerId) return null;
    return row.name ?? row.phone;
  }

  Future<void> updateCustomer({
    required int id,
    String? name,
    String? phone,
    String? notes,
  }) async {
    final changed = await (update(customers)..where((c) => c.id.equals(id)))
        .write(
          CustomersCompanion(
            name: Value(_trimToNull(name)),
            phone: Value(_trimToNull(phone)),
            notes: Value(_trimToNull(notes)),
          ),
        );
    if (changed == 0) throw StateError('Customer $id does not exist.');
  }

  Future<Map<int, BillFifoStatus>> computeFifoStatusesForCustomer(
    int customerId,
  ) async {
    final rows = await customerBillsForFifo(customerId).get();
    final lumpSum = await customerLumpSumPaid(customerId).getSingle();
    final summary = computeCustomerFifo(
      activeBills: [
        for (final row in rows)
          BillFifoInput(
            row.billId,
            row.billNumber,
            row.createdAt,
            row.totalPaise,
            row.directPaidPaise,
          ),
      ],
      lumpSumPaidPaise: lumpSum,
    );
    return {
      for (final status in summary.billsNewestFirst) status.bill.billId: status,
    };
  }

  Future<Map<int, BillFifoStatus>> computeFifoStatusesForCustomers(
    Iterable<int> customerIds,
  ) async {
    final uniqueIds = customerIds.toSet();
    final merged = <int, BillFifoStatus>{};
    for (final customerId in uniqueIds) {
      merged.addAll(await computeFifoStatusesForCustomer(customerId));
    }
    return merged;
  }

  Future<DailyReportSummary> getDailyReportSummary(int dayStart, int dayEnd) {
    return transaction(() => _readDailyReportSummary(dayStart, dayEnd));
  }

  Stream<DailyReportSummary> watchDailyReportSummary(int dayStart, int dayEnd) {
    return dailySummary(dayStart, dayEnd).watchSingle().asyncMap(
      (_) => getDailyReportSummary(dayStart, dayEnd),
    );
  }

  Future<DailyReportSummary> _readDailyReportSummary(
    int dayStart,
    int dayEnd,
  ) async {
    final base = await dailySummary(dayStart, dayEnd).getSingle();
    final periodBills = await customSelect(
      '''
        SELECT b.id,
               b.customer_id,
               b.total_paise,
               COALESCE((SELECT SUM(p.amount_paise) FROM payments p
                         WHERE p.bill_id = b.id
                           AND p.status = 'active'
                           AND p.paid_at < ?), 0) AS direct_paid_paise
        FROM bills b
        WHERE b.status = 'active'
          AND b.created_at >= ?
          AND b.created_at < ?
      ''',
      variables: [
        Variable<int>(dayEnd),
        Variable<int>(dayStart),
        Variable<int>(dayEnd),
      ],
      readsFrom: {bills, payments},
    ).get();

    var newUdhaarPaise = 0;
    final customerIds = <int>{};
    for (final row in periodBills) {
      final customerId = row.readNullable<int>('customer_id');
      if (customerId == null) {
        final remaining =
            row.read<int>('total_paise') - row.read<int>('direct_paid_paise');
        if (remaining > 0) newUdhaarPaise += remaining;
      } else {
        customerIds.add(customerId);
      }
    }

    for (final customerId in customerIds) {
      final customerBills = await customSelect(
        '''
          SELECT b.id AS bill_id,
                 b.bill_number,
                 b.created_at,
                 b.total_paise,
                 COALESCE((SELECT SUM(p.amount_paise) FROM payments p
                           WHERE p.bill_id = b.id
                             AND p.status = 'active'
                             AND p.paid_at < ?), 0) AS direct_paid_paise
          FROM bills b
          WHERE b.customer_id = ?
            AND b.status = 'active'
            AND b.created_at < ?
          ORDER BY b.created_at ASC, b.id ASC
        ''',
        variables: [
          Variable<int>(dayEnd),
          Variable<int>(customerId),
          Variable<int>(dayEnd),
        ],
        readsFrom: {bills, payments},
      ).get();

      final lumpSumRow = await customSelect(
        '''
          SELECT COALESCE(SUM(amount_paise), 0) AS total_paise
          FROM payments
          WHERE customer_id = ?
            AND bill_id IS NULL
            AND status = 'active'
            AND paid_at < ?
        ''',
        variables: [Variable<int>(customerId), Variable<int>(dayEnd)],
        readsFrom: {payments},
      ).getSingle();

      final fifo = computeCustomerFifo(
        activeBills: [
          for (final row in customerBills)
            BillFifoInput(
              row.read<int>('bill_id'),
              row.read<String>('bill_number'),
              row.read<int>('created_at'),
              row.read<int>('total_paise'),
              row.read<int>('direct_paid_paise'),
            ),
        ],
        lumpSumPaidPaise: lumpSumRow.read<int>('total_paise'),
      );
      for (final status in fifo.billsNewestFirst) {
        if (status.bill.createdAt >= dayStart &&
            status.bill.createdAt < dayEnd) {
          newUdhaarPaise += status.remainingDuePaise;
        }
      }
    }

    return DailyReportSummary(
      billCount: base.billCount,
      totalSalesPaise: base.totalSalesPaise,
      cashCollectedPaise: base.cashCollectedPaise,
      upiCollectedPaise: base.upiCollectedPaise,
      bankCollectedPaise: base.bankCollectedPaise,
      otherCollectedPaise: base.otherCollectedPaise,
      totalCollectedPaise: base.totalCollectedPaise,
      newUdhaarPaise: newUdhaarPaise,
    );
  }
}

Value<String?> _optionalText(String? text) {
  if (text == null || text.trim().isEmpty) return const Value.absent();
  return Value(text);
}

String? _trimToNull(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String _validateCatalogItem(String name, int pricePaise) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) throw ArgumentError('Enter an item name.');
  if (pricePaise < 0) throw ArgumentError('Enter a non-negative price.');
  return trimmed;
}
