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
/// [bucket], is not [isDueToday], reads "back in the Town" and sorts after every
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

  /// True for a scheduled Listening word that Repaso can't serve when
  /// [ServingView.returnsInStory] finds an unfinished course story: its row
  /// reads "back in the Town" while the underlying check is on course stories.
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
    this.parkedTodayCount = 0,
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
  final int parkedTodayCount;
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
    this.parkedTodayCount = 0,
    this.speakingParkedTodayCount = 0,
    this.speakingNextBackDays,
    this.speakingNextBackCount = 0,
  });

  final SkillWordsView listening;
  final SkillWordsView speaking;
  final SkillWordsView reading;

  /// True once the learner completes A1 (`progress.a1Done`).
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

  /// Saved goals in legacy storage (`db.extra`), kept untouched for goal packs.
  final List<String> added;

  /// Servable Listening words parked until later today.
  final int parkedTodayCount;

  /// Speaking words parked until later today.
  final int speakingParkedTodayCount;

  /// Days until the nearest return of a Speaking word scheduled ahead.
  final int? speakingNextBackDays;

  /// How many Speaking words share [speakingNextBackDays]'s wording.
  final int speakingNextBackCount;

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
    if (parkedTodayCount > 0) {
      return WordsWording.backLaterToday(parkedTodayCount);
    }
    final d = nextBackDays;
    if (d == null) return WordsWording.reviewDone;
    return WordsWording.reviewDoneNext(nextBackCount, whenBackLine(d));
  }

  /// Bottom status line for [skill] when Repaso has no review due.
  /// Speaking uses its own schedule and practice prompt so it never contradicts
  /// a non-zero Speaking due card with "Done for today".
  String reviewDoneLineFor(WordsSkill skill) {
    if (skill != WordsSkill.speaking) return reviewDoneLine;
    if (speaking.dueToday > 0) return WordsWording.speakingPracticePrompt;
    if (speaking.rows.isEmpty) return WordsWording.nothingToReview;
    if (speakingParkedTodayCount > 0) {
      return WordsWording.backLaterToday(speakingParkedTodayCount);
    }
    final d = speakingNextBackDays;
    if (d == null) return WordsWording.speakingPracticePrompt;
    return WordsWording.reviewDoneNext(speakingNextBackCount, whenBackLine(d));
  }
}

/// Whether reading progress tracking is open (A2 and above).
bool tracksReading(ProgressStore progress) => progress.a1Done;

/// Effective due timestamp for [skill] at [nowMs], honouring active parking
/// (`aparcada > nowMs`).
num effectiveDueMs(SkillRecord skill, int nowMs) {
  if (skill.aparcada > nowMs &&
      (skill.due == 0 || !skill.due.isFinite || skill.aparcada > skill.due)) {
    return skill.aparcada;
  }
  return skill.due;
}

/// Whole days until [dueMs] from [nowMs], matching `comesBack`'s rounding:
/// `null` when unscheduled (`0` or non-finite), `0` when due now, overdue, or
/// later on today's local calendar date, `>= 1` otherwise.
int? daysUntilDue(num dueMs, int nowMs) {
  if (dueMs == 0 || !dueMs.isFinite) return null;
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
/// - (a Listening word that comes back in the Town is worded by the caller:
///   "back in the Town", not by this function)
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
  ServingView(CourseCatalog course, this.progress)
    : serving = repasoServing(course, progress),
      pairs = pairsByWord(course);

  final RepasoServing? serving;
  final ProgressStore progress;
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

  /// Servable words due today on [Skill.ear] at [nowMs], matching
  /// [RepasoServing.dueToday] (and falling back to picture pairs when
  /// [serving] is null).
  List<String> dueToday(int nowMs) {
    if (serving != null) return serving!.dueToday(atMs: nowMs);
    final seen = <String>{};
    final out = <String>[];
    for (final w in progress.due(Skill.ear, at: nowMs)) {
      final key = addedWordKey(w);
      if (seen.add(key) && pairs.containsKey(w)) {
        out.add(w);
      }
    }
    final laterToday = <({WordRecord record, int index})>[];
    var index = 0;
    for (final r in progress.words) {
      final key = addedWordKey(r.w);
      final ear = r.ear;
      if (!seen.contains(key) &&
          ear.etapa > 0 &&
          ear.due != 0 &&
          ear.due.isFinite &&
          !(ear.aparcada > nowMs) &&
          ear.due > nowMs &&
          sameLocalDate(ear.due, nowMs) &&
          pairs.containsKey(r.w)) {
        laterToday.add((record: r, index: index));
      }
      index++;
    }
    laterToday.sort((a, b) {
      final cmp = a.record.ear.due.compareTo(b.record.ear.due);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });
    for (final item in laterToday) {
      final key = addedWordKey(item.record.w);
      if (seen.add(key)) {
        out.add(item.record.w);
      }
    }
    return out;
  }

  /// Number of servable words due today (`dueToday(nowMs).length`).
  int dueTodayCount(int nowMs) => serving != null
      ? serving!.dueTodayCount(atMs: nowMs)
      : dueToday(nowMs).length;

  /// Whether [w] is a course word referenced by at least one unfinished course
  /// story (the condition behind the user-facing `"back in the Town"` and
  /// `"Comes back in the Town"` wording).
  bool returnsInStory(String w) {
    if (serving == null) return false;
    final cw = serving!.courseWord(w);
    if (cw == null) return false;
    final stories = <String>{
      for (final k in cw.sentences)
        if (k >= 0 && k < serving!.data.sentences.length)
          serving!.data.sentences[k].story,
      for (final l in cw.say) l.story,
      for (final wh in cw.where)
        if (wh.sentence >= 0 && wh.sentence < serving!.data.sentences.length)
          serving!.data.sentences[wh.sentence].story,
      for (final pl in cw.pairLines)
        if (pl.story != null) pl.story!,
    };
    return stories.any((id) => !serving!.finished(id));
  }
}

/// When the word comes back on Ear, as the word sheet and the add sheet say it:
/// the date ([comesBack]), or "Comes back in the Town" only when
/// [returnsInStory] finds an unfinished course story; '' when there is nothing to say.
String earReturnLine({
  required WordRecord? record,
  required bool serves,
  required bool returnsInStory,
  required int nowMs,
}) {
  final date = record == null
      ? ''
      : comesBack(effectiveDueMs(record.ear, nowMs), nowMs);
  if (!serves) {
    return returnsInStory ? WordsWording.comesBackInStory : '';
  }
  if (date.isEmpty) {
    return returnsInStory ? WordsWording.comesBackInStory : '';
  }
  return date;
}

/// One skill's rows and chart. With [view] (Listening), any scheduled word
/// that `view.canServe` rejects counts in no chart column, not in
/// [SkillWordsView.totalWords], not orange, and sorts after dated rows (reading
/// "back in the Town" when `view.returnsInStory` is true). Without it (Speaking
/// and Reading), every scheduled word counts.
SkillWordsView _buildSkillView({
  required List<WordRecord> allWords,
  required ProgressStore progress,
  required Skill skill,
  required int nowMs,
  required int stageMax,
  ServingView? view,
  Set<String> addedKeys = const {},
  Set<String>? dueTodayKeys,
  int? dueTodayOverride,
}) {
  final serves = view?.canServe;
  final indexed = <({int index, bool hasDate, WordRowEntry entry})>[];
  final seenTodayKeys = <String>{};
  final seenParkedKeys = <String>{};
  var today = 0;
  var tomorrow = 0;
  var threeDays = 0;
  var thisWeek = 0;
  var later = 0;
  var parkedTodayCount = 0;

  for (var i = 0; i < allWords.length; i++) {
    final record = allWords[i];
    final SkillRecord sr;
    switch (skill) {
      case Skill.ear:
        sr = record.ear;
        if (sr.etapa <= 0) continue;
      case Skill.mouth:
        if (!progress.openForSpeaking(record.w)) continue;
        sr = record.mouth;
      case Skill.read:
        final readRecord = record.read;
        if (readRecord == null || readRecord.etapa <= 0) continue;
        sr = readRecord;
    }

    final effDue = effectiveDueMs(sr, nowMs);
    final days = daysUntilDue(effDue, nowMs);
    final key = addedWordKey(record.w);
    final isGood = sr.etapa >= stageMax;
    final isAdded = view != null && addedKeys.contains(key);

    final bool servable;
    final bool inStory;
    final bool parkedToday;
    final DueBucket? bucket;
    final bool isDueToday;
    final String dueLine;

    if (view != null) {
      servable = serves!(record.w);
      final returnsStory = !servable && view.returnsInStory(record.w);
      inStory = returnsStory;
      parkedToday = servable && days == 0 && sr.aparcada > nowMs;
      if (parkedToday && seenParkedKeys.add(key)) {
        parkedTodayCount++;
      }

      if (!servable || parkedToday) {
        bucket = null;
      } else {
        final rawBucket = dueBucketForDays(days);
        if (rawBucket == DueBucket.today) {
          if ((dueTodayKeys == null || dueTodayKeys.contains(key)) &&
              seenTodayKeys.add(key)) {
            bucket = DueBucket.today;
          } else {
            bucket = null;
          }
        } else {
          bucket = rawBucket;
        }
      }

      isDueToday =
          days == 0 && effDue <= nowMs && servable && !(sr.aparcada > nowMs);

      if (isAdded) {
        // "added by you" stands where "good" would.
        if (!servable) {
          dueLine = returnsStory
              ? WordsWording.addedByYouDue(WordsWording.backInStory)
              : WordsWording.addedByYou;
        } else if (days == null) {
          dueLine = WordsWording.addedByYou;
        } else {
          dueLine = WordsWording.addedByYouDue(whenBackLine(days));
        }
      } else if (!servable) {
        dueLine = returnsStory
            ? (isGood
                  ? WordsWording.goodDue(WordsWording.backInStory)
                  : WordsWording.backInStory)
            : (isGood ? WordsWording.good : '');
      } else {
        dueLine = formatWordDueLine(days: days, isGood: isGood);
      }
    } else {
      servable = true;
      inStory = false;
      parkedToday = days == 0 && sr.aparcada > nowMs;
      if (parkedToday) {
        bucket = null;
        if (seenParkedKeys.add(key)) {
          parkedTodayCount++;
        }
        isDueToday = false;
      } else {
        bucket = dueBucketForDays(days);
        isDueToday = days == 0 && effDue <= nowMs;
      }

      if (skill == Skill.mouth && days == null && sr.etapa == 0 && sr.n == 0) {
        dueLine = WordsWording.notSaidYetRow;
      } else {
        dueLine = formatWordDueLine(days: days, isGood: isGood);
      }
    }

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

    indexed.add((
      index: i,
      hasDate: days != null && servable,
      entry: WordRowEntry(
        record: record,
        skillRecord: sr,
        stage: sr.etapa,
        effectiveDue: effDue,
        daysUntilDue: days,
        bucket: bucket,
        dueLine: dueLine,
        isDueToday: isDueToday,
        isGood: isGood,
        inStory: inStory,
        isAdded: isAdded,
      ),
    ));
  }

  // Soonest first; unscheduled words and unservable words go after the words
  // with a Repaso/skill date; ties keep the store's order.
  indexed.sort((a, b) {
    if (a.hasDate != b.hasDate) return a.hasDate ? -1 : 1;
    if (a.hasDate && b.hasDate) {
      final d = a.entry.effectiveDue.compareTo(b.entry.effectiveDue);
      if (d != 0) return d;
    }
    return a.index.compareTo(b.index);
  });

  final buckets = DueBuckets(
    today: dueTodayOverride ?? today,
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
    parkedTodayCount: parkedTodayCount,
  );
}

({int? days, int count}) _nextBackFor(List<WordRowEntry> rows, int nowMs) {
  final ahead = <int>[
    for (final r in rows)
      if (r.bucket != null && r.daysUntilDue != null && r.effectiveDue > nowMs)
        r.daysUntilDue!,
  ];
  final int? nextDays = ahead.isEmpty ? null : ahead.reduce(math.min);
  final nextCount = nextDays == null
      ? 0
      : ahead.where((d) => whenBackLine(d) == whenBackLine(nextDays)).length;
  return (days: nextDays, count: nextCount);
}

/// Synchronously builds a [WordsView] from already-loaded [Services].
WordsView buildWordsViewSync(Services s, {int? stageMax}) {
  final progress = s.progress;
  final course = s.course;
  final nowMs = s.clock.nowMs();
  final resolvedStageMax = math.max(1, stageMax ?? progress.stageMax);
  final allWords = progress.words.toList(growable: false);

  // Repaso asks the words it can serve (page 15: a word with a picture pair, or
  // one a sentence he has heard can score; the one rule lives in coqui_contracts,
  // where the session asks it too).
  final view = ServingView(course, progress);
  bool serves(String w) => view.canServe(w);

  final listeningDueToday = view.dueToday(nowMs);
  final listeningDueCount = view.dueTodayCount(nowMs);
  final listeningDueKeys = {for (final w in listeningDueToday) addedWordKey(w)};

  final listening = _buildSkillView(
    allWords: allWords,
    progress: progress,
    skill: Skill.ear,
    nowMs: nowMs,
    stageMax: resolvedStageMax,
    view: view,
    addedKeys: {for (final a in progress.addedWords) a.key},
    dueTodayKeys: listeningDueKeys,
    dueTodayOverride: listeningDueCount,
  );
  final speaking = _buildSkillView(
    allWords: allWords,
    progress: progress,
    skill: Skill.mouth,
    nowMs: nowMs,
    stageMax: resolvedStageMax,
  );
  final tracks = tracksReading(progress);
  final reading = tracks
      ? _buildSkillView(
          allWords: allWords,
          progress: progress,
          skill: Skill.read,
          nowMs: nowMs,
          stageMax: resolvedStageMax,
        )
      : SkillWordsView.empty;

  final hasReviewDue = listeningDueCount > 0;
  final hasReviewWords = listening.rows.any((r) => serves(r.record.w));

  final listeningNext = _nextBackFor(listening.rows, nowMs);
  final speakingNext = _nextBackFor(speaking.rows, nowMs);

  return WordsView(
    listening: listening,
    speaking: speaking,
    reading: reading,
    tracksReading: tracks,
    stageMax: resolvedStageMax,
    hasReviewDue: hasReviewDue,
    hasReviewWords: hasReviewWords,
    nextBackDays: listeningNext.days,
    nextBackCount: listeningNext.count,
    added: progress.added,
    parkedTodayCount: listening.parkedTodayCount,
    speakingParkedTodayCount: speaking.parkedTodayCount,
    speakingNextBackDays: speakingNext.days,
    speakingNextBackCount: speakingNext.count,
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
