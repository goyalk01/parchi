import 'package:flutter_test/flutter_test.dart';
import 'package:shopbill/domain/query_helpers.dart';

void main() {
  test('escapes LIKE wildcards and backslashes and trims the prefix', () {
    expect(escapeLikePrefix(r'a%b_c\d'), r'a\%b\_c\\d');
    expect(escapeLikePrefix(' sug '), 'sug');
  });

  test('local day range ignores the time of day', () {
    final midnight = DateTime(2026, 3, 8);
    final noon = DateTime(2026, 3, 8, 12, 30);
    expect(localDayEpochRange(noon), localDayEpochRange(midnight));
    expect(
      localDayEpochRange(noon),
      (
        start: midnight.millisecondsSinceEpoch ~/ 1000,
        end: DateTime(2026, 3, 9).millisecondsSinceEpoch ~/ 1000,
      ),
    );
  });

  test('local day range rolls over into the next year', () {
    expect(
      localDayEpochRange(DateTime(2026, 12, 31, 23, 59)),
      (
        start: DateTime(2026, 12, 31).millisecondsSinceEpoch ~/ 1000,
        end: DateTime(2027, 1, 1).millisecondsSinceEpoch ~/ 1000,
      ),
    );
  });
}
