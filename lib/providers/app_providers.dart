import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_database.dart';
import '../db/ledger_types.dart';
import '../domain/checkout_payment_plan.dart';
import '../domain/money.dart';
import '../features/billing/billing_draft.dart';
import '../services/receipt_data.dart';
import '../services/receipt_image_service.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final nowEpochProvider = Provider<int Function()>((ref) {
  return () => DateTime.now().millisecondsSinceEpoch ~/ 1000;
});

final receiptImageServiceProvider = Provider<ReceiptImageService>(
  (ref) => CachedReceiptImageService(),
);

// The last inserted ID survives process death and device clock changes.
final lastBillIdProvider = StreamProvider<int?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.bills)
    ..orderBy([(bill) => OrderingTerm.desc(bill.id)])
    ..limit(1);
  return query.watchSingleOrNull().map((bill) => bill?.id);
}, retry: (_, _) => null);

class ShopProfileView {
  const ShopProfileView({required this.shopName, this.upiId});

  final String shopName;
  final String? upiId;
}

final shopProfileProvider = StreamProvider<ShopProfileView?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.shopProfile)..where((shop) => shop.id.equals(1));
  return query.watchSingleOrNull().map(
    (shop) => shop == null
        ? null
        : ShopProfileView(shopName: shop.shopName, upiId: shop.upiId),
  );
}, retry: (_, _) => null);

final billingDraftProvider = NotifierProvider<BillingDraftNotifier, BillingDraft>(
  BillingDraftNotifier.new,
);

class BillingDraftNotifier extends Notifier<BillingDraft> {
  @override
  BillingDraft build() => const BillingDraft();

  void addLine(DraftLine line) => state = state.addLine(line);

  void removeLineAt(int index) => state = state.removeLineAt(index);

  void setLineQty(int index, double qty) => state = state.setLineQty(index, qty);

  void setLineUnit(int index, String? unit) =>
      state = state.setLineUnit(index, unit);

  void markLineSavedToCatalog(int index, int catalogItemId) =>
      state = state.markLineSavedToCatalog(index, catalogItemId);

  void setCustomer(int? id) => state = state.setCustomer(id);

  void setDiscount(DiscountType type, int value) =>
      state = state.setDiscount(type, value);

  void setNote(String? note) => state = state.setNote(note);

  void setSelection(PaymentSelection selection, {PaymentMode? partPayMode}) =>
      state = state.setSelection(selection, partPayMode: partPayMode);

  void setCustomTendered(int? paise) => state = state.setCustomTendered(paise);

  void setKeepExcessAsAdvance(bool keep) =>
      state = state.setKeepExcessAsAdvance(keep);

  void switchShortCashToPartPay() => state = state.switchShortCashToPartPay();

  void duplicate(ReceiptData bill) {
    state = BillingDraft(
      customerId: bill.customerId,
      discountType: DiscountType.flat,
      discountValue: bill.discountPaise,
      note: bill.note,
      lines: List<DraftLine>.unmodifiable([
        for (final line in bill.lines)
          DraftLine(
            name: line.name,
            unitPricePaise: line.unitPricePaise,
            qty: line.qty,
            unit: line.unit,
            catalogItemId: line.catalogItemId,
          ),
      ]),
    );
  }

  Future<CreatedBillResult> saveBill({
    String? shopNameOverride,
    String? ownerPhoneOverride,
  }) async {
    final draft = state;
    final result = await ref.read(appDatabaseProvider).createBillWithPayments(
      nowEpoch: ref.read(nowEpochProvider)(),
      items: [for (final line in draft.lines) line.toBillItemInput()],
      plan: draft.plan,
      customerId: draft.customerId,
      discountPaise: draft.discountPaise,
      note: draft.note,
      shopNameOverride: shopNameOverride,
      ownerPhoneOverride: ownerPhoneOverride,
    );
    if (ref.mounted && identical(state, draft)) reset();
    return result;
  }

  void reset() => state = const BillingDraft();
}
