import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_database.dart';
import '../domain/checkout_payment_plan.dart';
import '../domain/money.dart';
import '../features/billing/billing_draft.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

class ShopProfileView {
  const ShopProfileView({required this.shopName});

  final String shopName;
}

final shopProfileProvider = StreamProvider<ShopProfileView?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.shopProfile)..where((shop) => shop.id.equals(1));
  return query.watchSingleOrNull().map(
    (shop) => shop == null ? null : ShopProfileView(shopName: shop.shopName),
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

  void reset() => state = const BillingDraft();
}
