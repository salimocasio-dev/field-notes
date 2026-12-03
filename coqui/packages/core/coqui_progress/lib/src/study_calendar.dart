import 'package:coqui_progress/src/js.dart';

/// Projects instants into the device calendar or an explicit fixed UTC offset.
class StudyCalendar {
  const StudyCalendar([this.utcOffset]);

  final Duration? utcOffset;

  DateTime dateAt(int instantMs) => switch (utcOffset) {
    final offset? => DateTime.fromMillisecondsSinceEpoch(
      instantMs + offset.inMilliseconds,
      isUtc: true,
    ),
    null => DateTime.fromMillisecondsSinceEpoch(instantMs),
  };

  String dayKey(int instantMs) => civilDayKey(dateAt(instantMs));

  int nextMorning(int instantMs) {
    final day = dateAt(instantMs);
    final offset = utcOffset;
    if (offset == null) {
      return DateTime(
        day.year,
        day.month,
        day.day + 1,
        4,
      ).millisecondsSinceEpoch;
    }
    return DateTime.utc(
          day.year,
          day.month,
          day.day + 1,
          4,
        ).millisecondsSinceEpoch -
        offset.inMilliseconds;
  }
}

/// Formats the calendar fields of an already projected date.
String civilDayKey(DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year.toString().padLeft(4, '0')}-${two(day.month)}-${two(day.day)}';
}

/// Steps between date labels without depending on elapsed hours or DST.
DateTime shiftCivilDay(DateTime day, int days) =>
    DateTime.utc(day.year, day.month, day.day + days);

/// Counts consecutive active dates ending today, or yesterday before today's
/// first activity.
int countStreak(
  Map<String, dynamic> activity,
  DateTime today, {
  bool includeYesterday = true,
}) {
  var day = today;
  if (includeYesterday && !jsTruthy(activity[civilDayKey(day)])) {
    day = shiftCivilDay(day, -1);
  }
  var count = 0;
  while (jsTruthy(activity[civilDayKey(day)])) {
    count++;
    day = shiftCivilDay(day, -1);
  }
  return count;
}
