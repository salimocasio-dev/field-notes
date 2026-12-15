/// Pure data model and calculations for the Noche Me screen
/// (`docs/proyecto/noche/Noche-Yo.dc.html`, story N4.7 / issue #107).
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/js.dart';
import 'package:feature_profile/src/languages_data.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/town_place_progress.dart';
import 'package:feature_profile/src/welcome.dart';

/// Default minutes-a-day goal when `ajustes.min` is missing or non-positive.
const int defaultGoalMinutes = 30;

/// Number of days plotted in the Me minutes bar chart.
const int meChartDays = 7;

const Set<String> _a2AndUp = {'A2', 'B1', 'B2', 'C1', 'C2'};

const List<String> _cefrOrder = <String>['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

String _higherCefr(String a, String b) {
  final rankA = _cefrOrder.indexOf(a.trim().toUpperCase());
  final rankB = _cefrOrder.indexOf(b.trim().toUpperCase());
  if (rankA < 0 && rankB < 0) return a;
  if (rankA < 0) return b;
  if (rankB < 0) return a;
  return rankB > rankA ? b : a;
}

/// Computes the help text for the Me Level check row from [progress] and
/// [resolvedLevel].
String levelCheckHelpText(
  ProgressStore progress, {
  required String resolvedLevel,
}) {
  final placement = progress.checkPlacementStage;
  if (placement != null) {
    return '$yoLevelCheckHelp ${meLevelCheckDoneSuffix(_higherCefr(resolvedLevel, placement.stageCode))}';
  }
  final results = progress.skillCheckResults;
  if (results.isNotEmpty) {
    return '$yoLevelCheckHelp ${meLevelCheckPartialSuffix(results.length, CheckSkill.values.length)}';
  }
  final hasInProgress = CheckSkill.values.any((skill) {
    final p = progress.skillCheckInProgress(skill);
    return p != null && p.testId.trim().isNotEmpty;
  });
  if (hasInProgress) {
    return '$yoLevelCheckHelp $yoLevelCheckInProgress';
  }
  final rawHistorias = progress.levelResult?['historias'];
  if (rawHistorias is num && rawHistorias.isFinite) {
    return '$yoLevelCheckHelp ${meLevelCheckDoneSuffix(resolvedLevel)}';
  }
  return '$yoLevelCheckHelp $yoLevelCheckNotDone';
}

/// Calendar date label (`YYYY-MM-DD`) formatted directly from [day]'s year,
/// month, and day fields, matching `coqui_progress`'s `civilDayKey`.
String civilIsoDay(DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${day.year.toString().padLeft(4, '0')}-${two(day.month)}-${two(day.day)}';
}

/// Reads daily study minutes for the calendar date labeled by [day] from
/// [progress].
///
/// Normalizes [day] to `DateTime.utc(day.year, day.month, day.day)` so both
/// `progress.minutesOn` (via `LanguageProgress` / `LanguageProgressStore`)
/// and the `progress.raw['minutosDia'][YYYY-MM-DD]` fallback query the exact
/// same calendar date label regardless of whether [day] is local or UTC.
/// Returns the store value when finite and positive, falling back to
/// `progress.raw['minutosDia']` when `minutesOn` returns `<= 0` or
/// non-finite, and `0` otherwise.
double readMinutesOn(ProgressStore progress, DateTime day) {
  final label = DateTime.utc(day.year, day.month, day.day);
  final fromStore = progress.minutesOn(label);
  if (fromStore.isFinite && fromStore > 0) {
    return fromStore;
  }
  final byDay = progress.raw['minutosDia'];
  if (byDay is! Map) return 0;
  final value = byDay[civilIsoDay(label)];
  if (value is num && value.isFinite && value > 0) {
    return value.toDouble();
  }
  return 0;
}

/// English single-letter weekday initial for [DateTime.weekday] (`1` = Mon .. `7` = Sun).
String weekdayInitial(int weekday) {
  if (weekday < DateTime.monday || weekday > DateTime.sunday) return '';
  return meWeekdayInitials[weekday - DateTime.monday];
}

/// Resolves the learner's CEFR level label (`override` or `progress.cefrLevel`).
String resolveLevel(ProgressStore progress, [String? override]) {
  if (override != null && override.isNotEmpty) return override;
  return progress.cefrLevel;
}

/// Whether reading counts toward word mastery at [level] (A2 and above).
bool tracksReadingForLevel(String level) => _a2AndUp.contains(level);

/// Resolves the positive daily goal in minutes from `ajustes.min`.
int resolveGoalMinutes(Object? rawMin) {
  if (rawMin is num && rawMin.isFinite && rawMin > 0) {
    return math.max(1, jsRound(rawMin));
  }
  return defaultGoalMinutes;
}

/// One column in the 7-day minutes bar chart.
class MeDayBar {
  const MeDayBar({
    required this.day,
    required this.label,
    required this.minutes,
    required this.roundedMinutes,
    required this.isToday,
  });

  /// Calendar date label (`DateTime.utc(year, month, day)`) for this bar's
  /// local calendar date.
  final DateTime day;
  final String label;
  final double minutes;
  final int roundedMinutes;
  final bool isToday;
}

/// Immutable snapshot rendered by `YoScreen` (N4.7 Me).
class MeViewData {
  const MeViewData({
    required this.totalMinutes,
    required this.streak,
    required this.goalMinutes,
    required this.selectedMinutePill,
    required this.weekBars,
    required this.weekChartSemanticLabel,
    required this.language,
    required this.level,
    required this.tracksReading,
    required this.currentPlace,
    required this.placeTotal,
    required this.placeDashes,
    required this.placeDashesSemanticLabel,
    required this.totalWords,
    required this.listeningGood,
    required this.speakingGood,
    required this.stageMax,
    required this.levelCheckHelp,
  });

  final int totalMinutes;
  final int streak;
  final int goalMinutes;

  /// The selected option in [minutePills], or `null` when the stored setting is
  /// not one of `[15, 30, 60, 120]`.
  final int? selectedMinutePill;
  final List<MeDayBar> weekBars;
  final String weekChartSemanticLabel;
  final Language language;
  final String level;
  final bool tracksReading;
  final Place? currentPlace;
  final int placeTotal;
  final List<NocheDashState> placeDashes;
  final String placeDashesSemanticLabel;
  final int totalWords;
  final int listeningGood;
  final int speakingGood;
  final int stageMax;
  final String levelCheckHelp;

  double get listeningFraction =>
      totalWords <= 0 ? 0 : (listeningGood / totalWords).clamp(0.0, 1.0);

  double get speakingFraction =>
      totalWords <= 0 ? 0 : (speakingGood / totalWords).clamp(0.0, 1.0);

  String get streakLabel => meStreakLabel(streak, plural(streak, 'day'));
}

bool _isPlaceDone(ProgressStore progress, Place place) =>
    place.stories.isNotEmpty && place.stories.every(progress.played);

DateTime _localDateAt(int instantMs, Duration? utcOffset) =>
    switch (utcOffset) {
      final offset? => DateTime.fromMillisecondsSinceEpoch(
        instantMs + offset.inMilliseconds,
        isUtc: true,
      ),
      null => DateTime.fromMillisecondsSinceEpoch(instantMs),
    };

/// Computes [MeViewData] from [services] and optional overrides.
///
/// Reads daily minutes and `stageMax` from `services.progress` (via
/// `LanguageProgress` / `LanguageProgressStore`) unless overridden by the
/// optional parameters.
///
/// The 7-day rolling window uses the learner's local calendar dates from
/// `services.clock.nowMs()` (or an explicit [utcOffset] when supplied, matching
/// `coqui_progress`'s `StudyCalendar`). Dates step by calendar year, month,
/// and day in UTC-midnight form (`DateTime.utc(year, month, day)`) so DST
/// transitions never skip or duplicate a day, and those same calendar labels
/// are passed to `minutesOn` and the `minutosDia` fallback.
MeViewData buildMeViewData({
  required Services services,
  double Function(DateTime day)? minutesOn,
  int? stageMax,
  String? level,
  Duration? utcOffset,
}) {
  final progress = services.progress;
  final course = services.course;
  final resolvedStageMax = math.max(1, stageMax ?? progress.stageMax);
  final totalMinutes = math.max(0, jsRound(progress.minutes));
  final streak = math.max(0, progress.streak);

  final rawMin = progress.setting('min');
  final goalMinutes = resolveGoalMinutes(rawMin);
  final pillIndex = minutePillIndex(rawMin);
  final selectedMinutePill = pillIndex >= 0 ? minutePills[pillIndex] : null;

  final nowLocal = _localDateAt(services.clock.nowMs(), utcOffset);
  final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
  final readDay = minutesOn ?? (day) => readMinutesOn(progress, day);

  final weekBars = <MeDayBar>[];
  for (var offset = meChartDays - 1; offset >= 0; offset--) {
    final day = DateTime.utc(today.year, today.month, today.day - offset);
    final rawValue = readDay(day);
    final safeMinutes = rawValue.isFinite && rawValue > 0 ? rawValue : 0.0;
    final isToday = offset == 0;
    weekBars.add(
      MeDayBar(
        day: day,
        label: isToday ? meTodayLabel : weekdayInitial(day.weekday),
        minutes: safeMinutes,
        roundedMinutes: jsRound(safeMinutes),
        isToday: isToday,
      ),
    );
  }

  final priorSix = [
    for (var i = 0; i < weekBars.length - 1; i++) weekBars[i].roundedMinutes,
  ];
  final weekChartSemanticLabel = meWeekChartLabel(
    priorSix: priorSix,
    today: weekBars.last.roundedMinutes,
    goal: goalMinutes,
  );

  final resolvedLevel = resolveLevel(progress, level);

  // Single source of truth for both the header place and the place dashes.
  final townPlaces = resolveTownPlaceProgress(
    townPack: services.townPack,
    townEngine: services.townEngine,
    progress: progress,
    resolvedLevel: resolvedLevel,
    courseLanguageCode: course.language.code,
  );

  final Place? currentPlace;
  final int placeTotal;
  final List<NocheDashState> placeDashes;
  final String placeDashesSemanticLabel;

  if (townPlaces != null) {
    currentPlace = townPlaces.currentPlace;
    placeTotal = townPlaces.placeTotal;
    placeDashes = townPlaces.placeDashes;
    placeDashesSemanticLabel = townPlaces.placeDashesSemanticLabel;
  } else {
    final places = course.places;
    final activeIndex = places.isEmpty
        ? -1
        : currentPlaceIndex(progress, places);
    currentPlace = activeIndex >= 0 ? places[activeIndex] : null;
    final hasActivePlace =
        currentPlace != null &&
        currentPlace.stories.isNotEmpty &&
        !_isPlaceDone(progress, currentPlace);

    final fallbackDashes = <NocheDashState>[];
    var doneCount = 0;
    var toGoCount = 0;
    for (var i = 0; i < places.length; i++) {
      final place = places[i];
      final NocheDashState state;
      if (hasActivePlace && i == activeIndex) {
        state = NocheDashState.current;
      } else if (_isPlaceDone(progress, place)) {
        state = NocheDashState.done;
        doneCount++;
      } else {
        state = NocheDashState.notYet;
        toGoCount++;
      }
      fallbackDashes.add(state);
    }

    placeTotal = places.length;
    placeDashes = fallbackDashes;
    placeDashesSemanticLabel = hasActivePlace
        ? mePlaceDashesActiveLabel(
            done: doneCount,
            currentNumber: currentPlace.n,
            toGo: toGoCount,
          )
        : mePlaceDashesSummaryLabel(done: doneCount, toGo: toGoCount);
  }

  final words = progress.words.where(isCountedWord).toList(growable: false);
  final listeningGood = words
      .where((w) => w.ear.etapa >= resolvedStageMax)
      .length;
  final speakingGood = words
      .where((w) => w.mouth.etapa >= resolvedStageMax)
      .length;

  return MeViewData(
    totalMinutes: totalMinutes,
    streak: streak,
    goalMinutes: goalMinutes,
    selectedMinutePill: selectedMinutePill,
    weekBars: weekBars,
    weekChartSemanticLabel: weekChartSemanticLabel,
    language: course.language,
    level: resolvedLevel,
    tracksReading: tracksReadingForLevel(resolvedLevel),
    currentPlace: currentPlace,
    placeTotal: placeTotal,
    placeDashes: placeDashes,
    placeDashesSemanticLabel: placeDashesSemanticLabel,
    totalWords: words.length,
    listeningGood: listeningGood,
    speakingGood: speakingGood,
    stageMax: resolvedStageMax,
    levelCheckHelp: levelCheckHelpText(progress, resolvedLevel: resolvedLevel),
  );
}
