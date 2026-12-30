import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/features/customers/khata_filter.dart';

void main() {
  const nowEpoch = 1705000000;
  const cutoff = nowEpoch - 30 * 86400;

  final rows = [
    const KhataRow(
      customerId: 1,
      displayName: 'Ramesh Sharma',
      phone: '9876543210',
      visitCount: 3,
      lastVisitAt: cutoff - 1,
      totalBilledPaise: 50000,
      totalPaidPaise: 20000,
      pendingPaise: 30000,
    ),
    const KhataRow(
      customerId: 2,
      displayName: 'Asha Devi',
      phone: '9123456789',
      visitCount: 2,
      lastVisitAt: cutoff,
      totalBilledPaise: 40000,
      totalPaidPaise: 30000,
      pendingPaise: 10000,
    ),
    const KhataRow(
      customerId: 3,
      displayName: 'Suresh',
      phone: '9988776655',
      visitCount: 1,
      lastVisitAt: cutoff - 86400,
      totalBilledPaise: 10000,
      totalPaidPaise: 15000,
      pendingPaise: -5000,
    ),
    const KhataRow(
      customerId: 4,
      displayName: 'New Customer',
      phone: null,
      visitCount: 0,
      lastVisitAt: null,
      totalBilledPaise: 0,
      totalPaidPaise: 0,
      pendingPaise: 0,
    ),
  ];

  test('all filter returns rows in original order', () {
    final result = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.all,
      query: '  ',
      nowEpoch: nowEpoch,
    );
    expect(result.map((row) => row.customerId), [1, 2, 3, 4]);
  });

  test('owesMoney filter keeps only positive pending balances in order', () {
    final result = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.owesMoney,
      query: '',
      nowEpoch: nowEpoch,
    );
    expect(result.map((row) => row.customerId), [1, 2]);
  });

  test('inactive30 uses strict boundary and excludes customers with no bills', () {
    final result = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.inactive30,
      query: '',
      nowEpoch: nowEpoch,
    );
    expect(result.map((row) => row.customerId), [1, 3]);
  });

  test('query matches displayName case-insensitively and phone digits', () {
    final byName = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.all,
      query: ' SHARM ',
      nowEpoch: nowEpoch,
    );
    expect(byName.map((row) => row.customerId), [1]);

    final byDigits = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.all,
      query: '234 56',
      nowEpoch: nowEpoch,
    );
    expect(byDigits.map((row) => row.customerId), [2]);

    final byNonDigits = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.all,
      query: '---',
      nowEpoch: nowEpoch,
    );
    expect(byNonDigits, isEmpty);
  });

  test('combines filter and search while preserving input order', () {
    final result = applyKhataFilter(
      rows: rows,
      filter: KhataFilter.owesMoney,
      query: 'sh',
      nowEpoch: nowEpoch,
    );
    expect(result.map((row) => row.customerId), [1, 2]);
  });
}
