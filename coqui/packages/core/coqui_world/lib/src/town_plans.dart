import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_unlocks.dart';
import 'package:coqui_world/src/utc_day.dart';

/// Scheduling cadence for a Town intention/plan.
enum TownPlanKind { laterToday, tomorrow, recurring }

/// Compares two Town schedule points `(day, timeBlock)`.
int compareTownSchedule(
  int dayA,
  TownTimeBlock blockA,
  int dayB,
  TownTimeBlock blockB,
) => dayA != dayB ? dayA.compareTo(dayB) : blockA.index.compareTo(blockB.index);

/// Resolves the target `(townDay, timeBlock)` for a newly scheduled Town plan.
({int townDay, TownTimeBlock timeBlock}) resolveScheduledSlot({
  required int currentTownDay,
  required TownTimeBlock currentTimeBlock,
  TownPlanKind? kind,
  int? townDay,
  TownTimeBlock? timeBlock,
}) {
  if (townDay != null && timeBlock != null) {
    if (townDay < 1) {
      throw ArgumentError.value(
        townDay,
        'townDay',
        'Scheduled townDay must be >= 1.',
      );
    }
    return (townDay: townDay, timeBlock: timeBlock);
  }

  final ({int townDay, TownTimeBlock timeBlock}) resolved = switch (kind) {
    TownPlanKind.laterToday =>
      currentTimeBlock != TownTimeBlock.night
          ? (
              townDay: townDay ?? currentTownDay,
              timeBlock:
                  timeBlock ?? TownTimeBlock.values[currentTimeBlock.index + 1],
            )
          : (
              townDay: townDay ?? (currentTownDay + 1),
              timeBlock: timeBlock ?? TownTimeBlock.morning,
            ),
    TownPlanKind.tomorrow => (
      townDay: townDay ?? (currentTownDay + 1),
      timeBlock: timeBlock ?? TownTimeBlock.morning,
    ),
    TownPlanKind.recurring => (
      townDay: townDay ?? (currentTownDay + 1),
      timeBlock: timeBlock ?? currentTimeBlock,
    ),
    null => (
      townDay: townDay ?? currentTownDay,
      timeBlock: timeBlock ?? currentTimeBlock,
    ),
  };

  if (resolved.townDay < 1) {
    throw ArgumentError.value(
      resolved.townDay,
      'townDay',
      'Scheduled townDay must be >= 1.',
    );
  }
  return resolved;
}

/// Returns whether resolving a plan for [wordId] at real-clock [nowMs] may
/// grade `Skill.ear` in [progress].
///
/// Plans resolve in-world on every Town day, but only grade [progress] when the
/// word is actually due on the real UTC clock right now and has not already
/// been graded for a plan (or ear check) on the current real UTC day.
bool canGradePlanWordOnRealClock({
  required TownPack pack,
  required ProgressStore progress,
  required String wordId,
  required int nowMs,
  required Set<String> gradedPlanWordsToday,
}) {
  final key = canonicalProgressKey(progress, pack, wordId);
  final todayUtc = utcDayKey(nowMs);

  if (gradedPlanWordsToday.contains(key) ||
      gradedPlanWordsToday.contains(wordId)) {
    return false;
  }
  final record = progress.word(key);
  if (record != null &&
      record.ear.ultima > 0 &&
      utcDayKey(record.ear.ultima) == todayUtc) {
    return false;
  }

  final earDue = progress.due(Skill.ear, at: nowMs);
  final item = pack.items[wordId];
  final keys = item == null ? [wordId] : itemWordKeys(item);
  return keys.any(earDue.contains);
}
