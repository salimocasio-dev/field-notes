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
  static String heard(String what) => 'Heard: $what';

  /// The end screen's headline: how many of the session's scored words he got right the first time.
  static String rightFirst(int n, int of) =>
      '$n of $of words right the first time';
  static String inARow(int n) => '$n in a row';
}
