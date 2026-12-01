import 'package:coqui_contracts/coqui_contracts.dart';

/// Maximum slump level where the player passes out and wakes up at home.
const int kMaxSlumpLevel = 6;

/// Default number of cleared needs that counts as a normal daily session.
const int kDefaultNormalDailyNeedTarget = 4;

/// Maps numeric [level] (`0`..[kMaxSlumpLevel]) to qualitative [SlumpTier].
SlumpTier slumpTierForLevel(int level) {
  if (level <= 0) return SlumpTier.none;
  if (level <= 2) return SlumpTier.mild;
  if (level < kMaxSlumpLevel) return SlumpTier.heavy;
  return SlumpTier.passedOut;
}

/// Minimum new words met in a single real day to activate binge-day immunity.
int bingeNewWordThreshold(int normalDailyNeedTarget) =>
    normalDailyNeedTarget * 2 < 8 ? 8 : normalDailyNeedTarget * 2;

/// Outcome of rolling the slump state machine across one or more real UTC days.
final class SlumpRolloverResult {
  const SlumpRolloverResult({
    required this.slumpLevel,
    required this.passedOut,
    required this.newWordsMetYesterday,
    required this.bingeSurplus,
  });

  final int slumpLevel;
  final bool passedOut;
  final int newWordsMetYesterday;
  final int bingeSurplus;
}

/// Evaluates slump escalation and binge-day immunity across [daysElapsed] real
/// UTC days.
SlumpRolloverResult evaluateRealDayRollover({
  required int currentSlumpLevel,
  required int daysElapsed,
  required bool hadActiveNeedsOnPreviousDay,
  required bool Function(int dayOffset) hasActiveNeedsOnSkippedDay,
  required int needsClearedPreviousDay,
  required int normalDailyNeedTarget,
  required int newWordsMetPreviousDay,
  required int newWordsMetDayBefore,
  required int bingeSurplus,
  required bool slumpDecreasedPreviousDay,
}) {
  var level = currentSlumpLevel.clamp(0, kMaxSlumpLevel);
  if (daysElapsed <= 0) {
    return SlumpRolloverResult(
      slumpLevel: level,
      passedOut: false,
      newWordsMetYesterday: newWordsMetDayBefore,
      bingeSurplus: bingeSurplus < 0 ? 0 : bingeSurplus,
    );
  }

  final threshold = bingeNewWordThreshold(normalDailyNeedTarget);
  final prevWasBinge = newWordsMetPreviousDay >= threshold;
  final immunityWasActive =
      newWordsMetDayBefore >= threshold || bingeSurplus > 0;

  var passedOut = false;
  var nextBingeSurplus = bingeSurplus < 0 ? 0 : bingeSurplus;

  if (prevWasBinge) {
    final excess = newWordsMetPreviousDay - normalDailyNeedTarget;
    if (excess > 0) {
      nextBingeSurplus += excess;
    }
  } else if (hadActiveNeedsOnPreviousDay) {
    final metNormalTarget = needsClearedPreviousDay >= normalDailyNeedTarget;
    if (metNormalTarget && (immunityWasActive || slumpDecreasedPreviousDay)) {
      if (nextBingeSurplus > 0) {
        nextBingeSurplus = (nextBingeSurplus - needsClearedPreviousDay).clamp(
          0,
          nextBingeSurplus,
        );
      }
    } else {
      final next = (level + 1).clamp(0, kMaxSlumpLevel);
      if (next == kMaxSlumpLevel && level < kMaxSlumpLevel) {
        passedOut = true;
      }
      level = next;
      nextBingeSurplus = 0;
    }
  } else {
    if (nextBingeSurplus > 0) {
      nextBingeSurplus = 0;
    }
  }

  for (var offset = 1; offset < daysElapsed; offset++) {
    if (level >= kMaxSlumpLevel && nextBingeSurplus == 0) {
      break;
    }
    if (hasActiveNeedsOnSkippedDay(offset)) {
      final next = (level + 1).clamp(0, kMaxSlumpLevel);
      if (next == kMaxSlumpLevel && level < kMaxSlumpLevel) {
        passedOut = true;
      }
      level = next;
      nextBingeSurplus = 0;
    }
  }

  final nextNewWordsMetYesterday = daysElapsed == 1
      ? newWordsMetPreviousDay
      : 0;

  return SlumpRolloverResult(
    slumpLevel: level,
    passedOut: passedOut,
    newWordsMetYesterday: nextNewWordsMetYesterday,
    bingeSurplus: nextBingeSurplus,
  );
}

/// Steps slump level down by 1 upon clearing a need.
int recoverSlumpOnNeedCleared(int currentSlumpLevel) =>
    (currentSlumpLevel - 1).clamp(0, kMaxSlumpLevel);
