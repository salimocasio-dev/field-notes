/// Projects instants into the device's local calendar or an explicit fixed UTC
/// offset, and provides civil-day (`YYYY-MM-DD`) utilities.
class TownCalendar {
  /// Creates a calendar projecting instants into the device local calendar
  /// when [utcOffset] is `null`, or at the fixed [utcOffset] when non-null.
  const TownCalendar([this.utcOffset]);

  /// Fixed offset from UTC, or `null` to use the device's local calendar.
  final Duration? utcOffset;

  static final RegExp _dayKeyPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Projects [epochMs] onto a [DateTime] whose `year`, `month`, `day`,
  /// `hour`, `minute`, and `second` match the target calendar.
  DateTime dateAt(int epochMs) => switch (utcOffset) {
    final offset? => DateTime.fromMillisecondsSinceEpoch(
      epochMs + offset.inMilliseconds,
      isUtc: true,
    ),
    null => DateTime.fromMillisecondsSinceEpoch(epochMs),
  };

  /// Formats [epochMs] as a civil day key (`YYYY-MM-DD`) in this calendar.
  String dayKey(int epochMs) => formatCivilDay(dateAt(epochMs));

  /// Returns the final millisecond (`23:59:59.999`) of [dayKey] in this
  /// calendar.
  int dayEndMs(String dayKey) {
    final dt = parseDayKey(dayKey);
    return switch (utcOffset) {
      final offset? =>
        DateTime.utc(dt.year, dt.month, dt.day + 1).millisecondsSinceEpoch -
            offset.inMilliseconds -
            1,
      null =>
        DateTime(dt.year, dt.month, dt.day + 1).millisecondsSinceEpoch - 1,
    };
  }

  /// Formats the calendar fields of [day] as `YYYY-MM-DD`.
  static String formatCivilDay(DateTime day) {
    final y = day.year.toString().padLeft(4, '0');
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Parses a `YYYY-MM-DD` civil day key into `DateTime.utc(y, m, d)`.
  ///
  /// Throws a [FormatException] if [dayKey] is malformed or represents an
  /// invalid calendar date.
  static DateTime parseDayKey(String dayKey) {
    final match = _dayKeyPattern.firstMatch(dayKey);
    if (match == null) {
      throw FormatException('Invalid day key: "$dayKey"', dayKey);
    }
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    final d = int.parse(match.group(3)!);
    final dt = DateTime.utc(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) {
      throw FormatException('Invalid calendar date: "$dayKey"', dayKey);
    }
    return dt;
  }

  /// Returns whole civil calendar days elapsed from [earlierDayKey] to
  /// [laterDayKey].
  static int daysBetween(String earlierDayKey, String laterDayKey) =>
      parseDayKey(laterDayKey).difference(parseDayKey(earlierDayKey)).inDays;

  /// Shifts [dayKey] by [days] civil calendar days and returns the new day key.
  static String addDays(String dayKey, int days) {
    final base = parseDayKey(dayKey);
    return formatCivilDay(DateTime.utc(base.year, base.month, base.day + days));
  }
}
