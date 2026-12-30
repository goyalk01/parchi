import '../../domain/money.dart';

enum BalanceKind { owes, advance, settled }

BalanceKind balanceKind(int pendingPaise) {
  if (pendingPaise > 0) return BalanceKind.owes;
  if (pendingPaise < 0) return BalanceKind.advance;
  return BalanceKind.settled;
}

String balanceText(int pendingPaise) => switch (balanceKind(pendingPaise)) {
  BalanceKind.owes => 'Udhaar ${formatRupees(pendingPaise)}',
  BalanceKind.advance => 'Advance ${formatRupees(-pendingPaise)}',
  BalanceKind.settled => 'Settled',
};
