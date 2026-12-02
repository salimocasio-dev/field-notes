/// Milliseconds in one UTC calendar day (86,400,000 ms).
const int kUtcDayMs = 86400000;

final RegExp _utcDayKeyPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Formats [epochMs] as an ISO-8601 UTC calendar day key (`YYYY-MM-DD`).
String utcDayKey(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true);
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Parses a `YYYY-MM-DD` UTC calendar day key into `DateTime.utc(y, m, d)`.
///
/// Throws a [FormatException] if [dayKey] is malformed or represents an invalid
/// calendar date.
DateTime parseUtcDayKey(String dayKey) {
  final match = _utcDayKeyPattern.firstMatch(dayKey);
  if (match == null) {
    throw FormatException('Invalid UTC day key: "$dayKey"', dayKey);
  }
  final y = int.parse(match.group(1)!);
  final m = int.parse(match.group(2)!);
  final d = int.parse(match.group(3)!);
  final dt = DateTime.utc(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) {
    throw FormatException('Invalid UTC calendar date: "$dayKey"', dayKey);
  }
  return dt;
}

/// Returns the final millisecond (`23:59:59.999 UTC`) of [dayKey].
int utcDayEndMs(String dayKey) =>
    parseUtcDayKey(dayKey).millisecondsSinceEpoch + kUtcDayMs - 1;

/// Returns whole UTC calendar days elapsed from [earlierDayKey] to
/// [laterDayKey].
int daysBetweenUtcKeys(String earlierDayKey, String laterDayKey) =>
    parseUtcDayKey(laterDayKey)
        .difference(parseUtcDayKey(earlierDayKey))
        .inDays;

/// Shifts [dayKey] by [days] UTC calendar days and returns the new day key.
String addUtcDays(String dayKey, int days) {
  final base = parseUtcDayKey(dayKey);
  return utcDayKey(base.millisecondsSinceEpoch + days * kUtcDayMs);
}
