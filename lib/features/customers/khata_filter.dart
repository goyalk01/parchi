enum KhataFilter { all, owesMoney, inactive30 }

final _nonDigit = RegExp(r'\D');

const _thirtyDaysSeconds = 30 * 86400;

class KhataRow {
  const KhataRow({
    required this.customerId,
    required this.displayName,
    this.phone,
    required this.visitCount,
    this.lastVisitAt,
    required this.totalBilledPaise,
    required this.totalPaidPaise,
    required this.pendingPaise,
  });

  final int customerId;
  final String displayName;
  final String? phone;
  final int visitCount;
  final int? lastVisitAt;
  final int totalBilledPaise;
  final int totalPaidPaise;
  final int pendingPaise;
}

List<KhataRow> applyKhataFilter({
  required List<KhataRow> rows,
  required KhataFilter filter,
  required String query,
  required int nowEpoch,
}) {
  final trimmed = query.trim();
  final lowerQuery = trimmed.toLowerCase();
  final digitQuery = trimmed.replaceAll(_nonDigit, '');
  final inactiveCutoff = nowEpoch - _thirtyDaysSeconds;

  return [
    for (final row in rows)
      if (_matchesFilter(row, filter, inactiveCutoff) &&
          _matchesQuery(row, trimmed, lowerQuery, digitQuery))
        row,
  ];
}

bool _matchesFilter(KhataRow row, KhataFilter filter, int inactiveCutoff) {
  return switch (filter) {
    KhataFilter.all => true,
    KhataFilter.owesMoney => row.pendingPaise > 0,
    KhataFilter.inactive30 =>
      row.lastVisitAt != null && row.lastVisitAt! < inactiveCutoff,
  };
}

bool _matchesQuery(
  KhataRow row,
  String trimmed,
  String lowerQuery,
  String digitQuery,
) {
  if (trimmed.isEmpty) return true;
  if (row.displayName.toLowerCase().contains(lowerQuery)) return true;
  if (digitQuery.isEmpty) return false;
  final phoneDigits = (row.phone ?? '').replaceAll(_nonDigit, '');
  return phoneDigits.contains(digitQuery);
}
