/// Screen wording for `feature_review`.
///
/// Screens in `feature_review/lib/` and tests in `feature_review/test/` both
/// read from this file so copy lives in one place. English only: Spanish comes
/// from the catalog.
library;

/// Single source of truth for review and level-check English wording.
abstract final class ReviewStrings {
  // cual.js: cualArranca
  static const startHint = 'Listen, then touch the picture that fits.';
  static const nothingToReview = 'Nothing to review yet.';
  static const nothingToReviewSub =
      'Play a story on the map to meet your first words.';
  static const extraPracticeNotice =
      'No words are due today. This is extra practice.';
  static String sessionMeta(int count, int minutes, {bool practice = false}) {
    final m = minutes < 1 ? 1 : minutes;
    final base = '$count word${count == 1 ? '' : 's'} · about $m min';
    return practice ? 'Extra practice · $base' : base;
  }

  // cual.js: cualFin
  static const doneTitle = 'Done';
  static const movingUp = 'moving up';
  static const comingBackSoon = 'coming back soon';
  static const right = 'right';
  static const missed = 'missed';
  static const movingUpHeading = 'Moving up';
  static const movingUpSub = "You'll see these less often";
  static const comingBackHeading = 'Coming back soon';
  static const comingBackSub = "You'll see these again soon";
  static const rightHeading = 'Right';
  static const missedHeading = 'Missed';
  static String backToWords(String wordsTabName) => 'Back to $wordsTabName';
  // nivel.js
  static const levelTitle = 'Level check';
  static const levelDoneTitle = 'Level check done';
  static const levelStart = 'You start at the beginning.';
  static const levelRetakeKept = 'Your earlier progress stays.';
  static const toTheMap = 'To the map';
  static String levelStoriesUnderstood(int count) =>
      'You already understand the first $count ${count == 1 ? 'story' : 'stories'}.';
  static String levelScore(int right, int total) => '$right of $total right';
  static const levelScoreLabel = 'Score';
  static const levelLevelLabel = 'Level';
  static const levelStartPlaceLabel = 'Starting place';
  static const levelCurrentPlaceLabel = 'Current place';
  static const levelCompletedThroughLabel = 'Completed through';
}

/// The page's own English lines (menus and labels; nothing in a game is English but these).
abstract final class RepasoStrings {
  static const unavailable = 'Review is unavailable right now.';
  static const startHint =
      'Listen, then answer. Each word comes back in a new sentence.';
  static const startHintPlain = 'Listen, then answer.';
  static const doneTitle = 'Done';
  static const next = 'Next';
  static const cantSpeak = "Can't speak now";
  static const nothingHeard = 'Nothing heard';
  static const listening = 'Listening…';
  static const tryAgain = 'Try again';
  static const sayTargetWord = 'Word to say';
  static const gotItFirst = 'Got it the first time';

  // words he added
  static const youAdded = 'You added this';
  static const inThisReview = 'IN THIS REVIEW';
  static String andMore(int n) => 'and $n more word${n == 1 ? '' : 's'}';
  static String moreDue(int total, int cap) =>
      '$total words are due today. One review takes up to $cap.';
  static const sayWordInstruction = 'Listen. Say the word back.';
  static const nothingYet = 'Nothing to review yet';
  static const nothingYetSub =
      'Play the first story on the map, or add a word of your own. '
      'Your words show up here.';
  static const addWord = 'Add a word';
  static const addWordNote =
      'A word you add goes straight into Repaso and comes back today.';

  /// When a word of the end screen comes back.
  static String back(int days) => 'back ${whenBack(days)}';
  static String heard(String what) => 'Heard: $what';

  /// The end screen's headline: how many of the session's scored words he got right the first time.
  static String rightFirst(int n, int of) =>
      '$n of $of words right the first time';
  static String inARow(int n) => '$n in a row';

  /// Relative return phrasing matching `feature_words`'s `comesBack` rounding.
  static String whenBack(int days) {
    if (days <= 0) return 'later today';
    if (days == 1) return 'tomorrow';
    if (days < 14) return 'in $days days';
    return 'in ${(days / 7 + 0.5).floor()} weeks';
  }

  /// Dynamic subtitle for the missed-words group on the Done screen.
  static String missedComingBack(List<int> daysList, {required int count}) {
    if (daysList.isEmpty) return '';
    final sorted = [...daysList]..sort();
    final labels = <String>[];
    for (final d in sorted) {
      final label = whenBack(d);
      if (!labels.contains(label)) labels.add(label);
    }
    final when = switch (labels.length) {
      1 => labels.single,
      2 => '${labels[0]} and ${labels[1]}',
      _ =>
        '${labels.sublist(0, labels.length - 1).join(', ')}, and ${labels.last}',
    };
    final pronoun = count == 1 ? 'this' : 'these';
    return "You'll see $pronoun again $when";
  }
}
