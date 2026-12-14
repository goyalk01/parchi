String escapeLikePrefix(String input) => input
    .trim()
    .replaceAll('\\', r'\\')
    .replaceAll('%', r'\%')
    .replaceAll('_', r'\_');

({int start, int end}) localDayEpochRange(DateTime localDate) {
  final start = DateTime(localDate.year, localDate.month, localDate.day);
  final end = DateTime(localDate.year, localDate.month, localDate.day + 1);
  return (
    start: start.millisecondsSinceEpoch ~/ 1000,
    end: end.millisecondsSinceEpoch ~/ 1000,
  );
}
