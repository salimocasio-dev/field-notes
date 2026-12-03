/// What the Noche Words tab shows, computed from `Services.progress`,
/// `Services.course`, and `Services.clock` (story N4.4, issue #104).
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/src/text_rules.dart';
import 'package:feature_words/src/wording.dart';

/// Fallback maximum word mastery stage until request 87
/// (`LanguageProgressStore.stageMax`) lands in `coqui_contracts`.
const int defaultStageMax = 4;

const double _dayMs = 864e5;

/// The three skill tabs on the Words screen.
enum WordsSkill { listening, speaking, reading }

/// The five review return-window columns in the Words bar chart.
enum DueBucket { today, tomorrow, threeDays, thisWeek, later }

/// Counts of words landing in each of the five return-window columns.
class DueBuckets {
  const DueBuckets({
    this.today = 0,
    this.tomorrow = 0,
    this.threeDays = 0,
    this.thisWeek = 0,
    this.later = 0,
  });

  final int today;
  final int tomorrow;
  final int threeDays;
  final int thisWeek;
  final int later;

  int get total => today + tomorrow + threeDays + thisWeek + later;
}

/// One row in the soonest-first word list for the selected skill.
///
/// A scheduled Listening row that Repaso can't serve is [inStory]: it has no
/// [bucket], is not [isDueToday], reads "back in a story" and sorts after every
/// row with a Repaso date. [daysUntilDue] and [effectiveDue] keep their real
/// values.
class WordRowEntry {
  const WordRowEntry({
    required this.record,
    required this.skillRecord,
    required this.stage,
    required this.effectiveDue,
    required this.daysUntilDue,
    required this.bucket,
    required this.dueLine,
    required this.isDueToday,
    required this.isGood,
    this.inStory = false,
    this.isAdded = false,
  });

  final WordRecord record;
  final SkillRecord skillRecord;
  final int stage;
  final num effectiveDue;
  final int? daysUntilDue;
  final DueBucket? bucket;
  final String dueLine;

  /// True when the word is due now (not merely later today): its row due line
  /// highlights in [NocheColors.next].
  final bool isDueToday;
  final bool isGood;

  /// True for a scheduled Listening word that Repaso can't serve: it comes
  /// back in a story, not in Repaso.
  final bool inStory;

  /// True for a word the learner added: its Listening row reads "added by
  /// you" in front of when it comes back.
  final bool isAdded;
}

/// All derived data for a single skill tab on the Words screen.
class SkillWordsView {
  /// [dueToday] is the size of the chart's Today column, and [totalWords] is
  /// the sum of all five chart columns (`buckets.total`). In Listening they
  /// hold only the scheduled words Repaso can serve.
  const SkillWordsView({
    required this.dueToday,
    required this.totalWords,
    required this.buckets,
    required this.rows,
  });

  static const empty = SkillWordsView(
    dueToday: 0,
    totalWords: 0,
    buckets: DueBuckets(),
    rows: [],
  );

  final int dueToday;
  final int totalWords;
  final DueBuckets buckets;
  final List<WordRowEntry> rows;
}

/// Complete view model for the Noche Words screen.
class WordsView {
  const WordsView({
    required this.listening,
    required this.speaking,
    required this.reading,
    required this.tracksReading,
    required this.stageMax,
    required this.hasReviewDue,
    required this.hasReviewWords,
    required this.nextBackDays,
    required this.nextBackCount,
    required this.added,
  });

  final SkillWordsView listening;
  final SkillWordsView speaking;
  final SkillWordsView reading;

  /// True once the learner reaches A2 or above (`progress.levelResult['cefr']`).
  final bool tracksReading;

  /// Highest stage (`etapa`) for a word's [NocheStageBar]; a word there is good.
  final int stageMax;

  /// True when Repaso has at least one due-today word it can serve (due now or
  /// later on today's local calendar date, and not parked).
  final bool hasReviewDue;

  /// True when Repaso can serve at least one word he has met (ear stage above
  /// zero).
  final bool hasReviewWords;

  /// Days until the nearest return of a word Repaso can serve (`0` when it is
  /// later today), `null` when none of them is scheduled ahead.
  final int? nextBackDays;

  /// How many words Repaso can serve read the same "back ..." wording as
  /// [nextBackDays] (so 20 and 22 days both count under "back in 3 weeks").
  final int nextBackCount;

  /// Saved entries from "Add a word or goal" (`db.extra`).
  final List<String> added;

  SkillWordsView of(WordsSkill skill) => switch (skill) {
    WordsSkill.listening => listening,
    WordsSkill.speaking => speaking,
    WordsSkill.reading => reading,
  };

  /// What the button area says when nothing is due for Repaso (there is no
  /// Practice): "Nothing to review yet" before Repaso has a word,
  /// "`<N>` word(s) back later today" when today's words are parked until
  /// later today, "Done for today" when none returns ahead, else
  /// "Done for today · N back WHEN". About Repaso (ear), whatever skill tab
  /// is open.
  String get reviewDoneLine {
    if (!hasReviewWords) return WordsWording.nothingToReview;
    if (listening.dueToday > 0) {
      return WordsWording.backLaterToday(listening.dueToday);
    }
    final d = nextBackDays;
    if (d == null) return WordsWording.reviewDone;
    return WordsWording.reviewDoneNext(nextBackCount, whenBackLine(d));
  }
}

/// Whether reading progress tracking is open (A2 and above).
bool tracksReading(ProgressStore progress) {
  final band = progress.levelResult?['cefr'];
  return const ['A2', 'B1', 'B2', 'C1', 'C2'].contains(band);
}

/// Effective due timestamp for [skill] at [nowMs], honouring active parking
/// (`aparcada > nowMs`).
num effectiveDueMs(SkillRecord skill, int nowMs) {
  if (skill.aparcada > nowMs &&
      (skill.due == 0 || skill.due.isNaN || skill.aparcada > skill.due)) {
    return skill.aparcada;
  }
  return skill.due;
}

/// Whole days until [dueMs] from [nowMs], matching `comesBack`'s rounding:
/// `null` when unscheduled (`0` or `NaN`), `0` when due now, overdue, or later
/// on today's local calendar date, `>= 1` otherwise.
int? daysUntilDue(num dueMs, int nowMs) {
  if (dueMs == 0 || dueMs.isNaN) return null;
  if (dueMs <= nowMs) return 0;
  if (sameLocalDate(dueMs, nowMs)) return 0;
  return math.max(1, ((dueMs - nowMs) / _dayMs + 0.5).floor());
}

/// Maps [days] from [daysUntilDue] to one of the five Words chart columns.
DueBucket? dueBucketForDays(int? days) {
  if (days == null) return null;
  if (days <= 0) return DueBucket.today;
  if (days == 1) return DueBucket.tomorrow;
  if (days <= 3) return DueBucket.threeDays;
  if (days <= 7) return DueBucket.thisWeek;
  return DueBucket.later;
}

/// Convenience wrapper mapping [dueMs] directly to its [DueBucket] at [nowMs].
DueBucket? dueBucketFor(num dueMs, int nowMs) =>
    dueBucketForDays(daysUntilDue(dueMs, nowMs));

/// Formats a word row's due line:
/// - due today or overdue: `"back today"` (or `"good · back today"` at top stage)
/// - tomorrow: `"back tomorrow"`
/// - 2..13 days: `"back in <N> days"`
/// - 14+ days: `"back in <N> weeks"` (rounded to nearest week, >= 2)
/// - (a Listening word that comes back in a story is worded by the caller:
///   "back in a story", not by this function)
/// - top stage (`isGood`): prefixed with `"good · "` (or `"good"` if unscheduled)
String formatWordDueLine({required int? days, required bool isGood}) {
  if (days == null) return isGood ? WordsWording.good : '';
  final when = whenBackLine(days);
  return isGood ? WordsWording.goodDue(when) : when;
}

/// "back today", "back tomorrow", "back in N days" or "back in N weeks".
String whenBackLine(int days) {
  if (days <= 0) return WordsWording.backToday;
  if (days == 1) return WordsWording.backTomorrow;
  if (days < 14) return WordsWording.backInDays(days);
  return WordsWording.backInWeeks((days / 7 + 0.5).floor());
}

// app.html: pares().m (CU.items by `w`, the last one of a word wins, as Map.set does)
/// The review pair of each word that has one, on the exact word.
Map<String, ReviewPair> pairsByWord(CourseCatalog course) => {
  for (final p in course.pairs) p.word: p,
};

// app.html: jug (the stories he has played, in the course's order)
/// The ids of the stories he has played, in the course's order.
List<String> playedStories(Services s) => [
  for (final l in s.course.places)
    for (final c in l.stories)
      if (s.progress.played(c)) c,
];

/// What Repaso can serve and what the course knows, read once from
/// [repasoServing] (the one rule lives in `coqui_contracts`). With no games'
/// data the course serves the words that have a picture pair.
class ServingView {
  ServingView(CourseCatalog course, ProgressStore progress)
    : serving = repasoServing(course, progress),
      pairs = pairsByWord(course);

  final CourseServing? serving;
  final Map<String, ReviewPair> pairs;
  final Map<String, bool> _served = {};

  /// Whether Repaso can serve the word now.
  bool canServe(String w) => _served.putIfAbsent(
    w,
    () => serving != null ? serving!.canServe(w) : pairs.containsKey(w),
  );

  /// Whether the course has the word (games data, or a picture pair).
  bool courseKnows(String w) =>
      (serving?.isCourseWord(w) ?? false) || pairs.containsKey(w);
}

/// When the word comes back on Ear, as the word sheet and the add sheet say it:
/// the date ([comesBack]); "Comes back in a story" for a word Repaso can't
/// serve that is scheduled, or whose Ear has no date while the course knows
/// it; '' when there is nothing to say. An [added] word the course does not
/// know never claims a story: it has none.
String earReturnLine({
  required WordRecord? record,
  required bool serves,
  required bool courseKnows,
  required bool added,
  required int nowMs,
}) {
  final date = record == null
      ? ''
      : comesBack(effectiveDueMs(record.ear, nowMs), nowMs);
  if (!serves) {
    if (added && !courseKnows) return '';
    if (date.isNotEmpty || courseKnows) return WordsWording.comesBackInStory;
    return '';
  }
  if (date.isEmpty && courseKnows) return WordsWording.comesBackInStory;
  return date;
}

/// One skill's rows and chart. With [serves] (Listening), any scheduled word
/// that [serves] rejects is "in a story": in no chart column, not in
/// [SkillWordsView.totalWords], not orange, after the dated rows. Without it
/// (Speaking), every scheduled word counts.
SkillWordsView _buildSkillView({
  required List<WordRecord> allWords,
  required Skill skill,
  required int nowMs,
  required int stageMax,
  ServingView? view,
  Set<String> addedKeys = const {},
}) {
  final serves = view?.canServe;
  final indexed = <({int index, WordRowEntry entry})>[];
  var today = 0;
  var tomorrow = 0;
  var threeDays = 0;
  var thisWeek = 0;
  var later = 0;

  for (var i = 0; i < allWords.length; i++) {
    final record = allWords[i];
    final sr = record.of(skill);
    final tracked = skill == Skill.ear
        ? sr.etapa > 0
        : (sr.etapa > 0 || sr.n > 0);
    if (!tracked) continue;

    final effDue = effectiveDueMs(sr, nowMs);
    final days = daysUntilDue(effDue, nowMs);
    final servable = serves == null || serves(record.w);
    final inStory = !servable && days != null;
    final bucket = !servable ? null : dueBucketForDays(days);
    switch (bucket) {
      case DueBucket.today:
        today++;
      case DueBucket.tomorrow:
        tomorrow++;
      case DueBucket.threeDays:
        threeDays++;
      case DueBucket.thisWeek:
        thisWeek++;
      case DueBucket.later:
        later++;
      case null:
        break;
    }

    final isGood = sr.etapa >= stageMax;
    final isAdded = view != null && addedKeys.contains(addedWordKey(record.w));
    final String dueLine;
    if (isAdded) {
      // "added by you" stands where "good" would.
      dueLine = days == null
          ? WordsWording.addedByYou
          : !servable
          ? (view.courseKnows(record.w)
                ? WordsWording.addedByYouDue(WordsWording.backInStory)
                : WordsWording.addedByYou)
          : WordsWording.addedByYouDue(whenBackLine(days));
    } else {
      dueLine = inStory
          ? (isGood
                ? WordsWording.goodDue(WordsWording.backInStory)
                : WordsWording.backInStory)
          : formatWordDueLine(days: days, isGood: isGood);
    }

    indexed.add((
      index: i,
      entry: WordRowEntry(
        record: record,
        skillRecord: sr,
        stage: sr.etapa,
        effectiveDue: effDue,
        daysUntilDue: days,
        bucket: bucket,
        dueLine: dueLine,
        isDueToday: days == 0 && effDue <= nowMs && servable,
        isGood: isGood,
        inStory: inStory,
        isAdded: isAdded,
      ),
    ));
  }

  // Soonest first; unscheduled words (due == 0) and words that come back in a
  // story go after the words with a Repaso date; ties keep the store's order.
  indexed.sort((a, b) {
    final aHas = a.entry.daysUntilDue != null && !a.entry.inStory;
    final bHas = b.entry.daysUntilDue != null && !b.entry.inStory;
    if (aHas != bHas) return aHas ? -1 : 1;
    if (aHas && bHas) {
      final d = a.entry.effectiveDue.compareTo(b.entry.effectiveDue);
      if (d != 0) return d;
    }
    return a.index.compareTo(b.index);
  });

  final buckets = DueBuckets(
    today: today,
    tomorrow: tomorrow,
    threeDays: threeDays,
    thisWeek: thisWeek,
    later: later,
  );
  return SkillWordsView(
    dueToday: buckets.today,
    totalWords: buckets.total,
    buckets: buckets,
    rows: [for (final item in indexed) item.entry],
  );
}

/// Synchronously builds a [WordsView] from already-loaded [Services].
WordsView buildWordsViewSync(Services s, {int? stageMax}) {
  final progress = s.progress;
  final course = s.course;
  final nowMs = s.clock.nowMs();
  final resolvedStageMax = math.max(1, stageMax ?? defaultStageMax);
  final allWords = progress.words.toList(growable: false);

  // Repaso asks the words it can serve (page 15: a word with a picture pair, or
  // one a sentence he has heard can score; the one rule lives in coqui_contracts,
  // where the session asks it too).
  final view = ServingView(course, progress);
  bool serves(String w) => view.canServe(w);

  final listening = _buildSkillView(
    allWords: allWords,
    skill: Skill.ear,
    nowMs: nowMs,
    stageMax: resolvedStageMax,
    view: view,
    addedKeys: {for (final a in progress.addedWords) a.key},
  );
  final speaking = _buildSkillView(
    allWords: allWords,
    skill: Skill.mouth,
    nowMs: nowMs,
    stageMax: resolvedStageMax,
  );

  final hasReviewDue = listening.rows.any(
    (r) => r.bucket == DueBucket.today && !(r.skillRecord.aparcada > nowMs),
  );
  final hasReviewWords = listening.rows.any((r) => serves(r.record.w));

  // The nearest return among the words Repaso can serve, and how many read the
  // same wording as it ("back in 3 weeks" holds 20 and 22 days).
  final ahead = <int>[
    for (final r in listening.rows)
      if (r.bucket != null && r.daysUntilDue != null && r.effectiveDue > nowMs)
        r.daysUntilDue!,
  ];
  final int? nextBackDays = ahead.isEmpty ? null : ahead.reduce(math.min);
  final nextBackCount = nextBackDays == null
      ? 0
      : ahead
            .where((d) => whenBackLine(d) == whenBackLine(nextBackDays))
            .length;

  return WordsView(
    listening: listening,
    speaking: speaking,
    reading: SkillWordsView.empty,
    tracksReading: tracksReading(progress),
    stageMax: resolvedStageMax,
    hasReviewDue: hasReviewDue,
    hasReviewWords: hasReviewWords,
    nextBackDays: nextBackDays,
    nextBackCount: nextBackCount,
    added: progress.added,
  );
}

/// Loads the course catalog and computes the current [WordsView].
Future<WordsView> buildWordsView(Services s, {int? stageMax}) async {
  try {
    await s.course.load();
  } on Object {
    // Still render the learner's stored words even if course metadata fails to load.
  }
  return buildWordsViewSync(s, stageMax: stageMax);
}
