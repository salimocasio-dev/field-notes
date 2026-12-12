/// English UI and semantic wording for the Speak tab.
library;

/// Static English UI labels and semantic strings for the Speak tab.
abstract final class SpeakWording {
  static String minutesLeft(int minutes) => '$minutes min left';
  static const comingBack = 'Coming back soon';
  static const wordsYouCanSay = 'words you can say';
  static String countOf(int count, int target) => '$count of $target';
  static String opensAt(int count) =>
      'You can call once you can say $count words.';
  static String afterUnlock(String name) =>
      'Then you can talk with $name, any time.';
  static const town = 'Play in the Town';
  static const speaking = 'Speaking words';
  static const listening = 'Listening words';
  static const review = 'Up for review';
  static const nextReview = 'Up for review in your next call';
  static String words(int n) => n == 1 ? 'word' : 'words';
  static String goTo(String title) => 'Go to $title';
  static String noMinutes(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return 'No minutes left. More on ${months[date.month % 12]} 1.';
  }

  static const screenTitle = 'Speak';
  static const wordsYouCanUse = 'Words you can use';
  static const placeTabListLabel = 'Place';

  static String wordsReadyToSay(int count) =>
      count == 1 ? '1 word ready to say' : '$count words ready to say';

  static String wordsButtonSemantic(int count) =>
      '${wordsReadyToSay(count)}. $wordsTitle';

  static const wordsTitle = 'Words open for speaking';
  static const wordsNone =
      'None yet. A word opens once your ear has held it for a few days.';

  static String lockedPlaceLabel(String placeName) =>
      '$placeName, not reached yet';

  static const afterPrefix = 'After ';

  static String afterPlace(String placeName) => '$afterPrefix$placeName';

  static String nextCallEyebrow(String partnerName, int minutes) =>
      'Next call with $partnerName · $minutes min';

  static String doneCallEyebrow(String partnerName, int minutes) =>
      'Call with $partnerName · $minutes min · done';

  static const planTag = 'Course + Calls';
  static const planCardTitle = 'Live calls are in Course + Calls';

  static String planCardBody(String partnerName) =>
      '$partnerName talks with you using the words you know. '
      'On your plan you still say lines back inside every story.';

  static const seePlans = 'See plans';

  static String callPartner(String partnerName) => 'Call $partnerName';

  static String callingPartner(String partnerName) => 'Calling $partnerName';

  static String callDiscSemantic(String partnerName, String callTitle) =>
      '${callPartner(partnerName)}: $callTitle';

  static String otherCallSemantic(String callTitle, String metaLine) =>
      '$callTitle, $metaLine';

  static String lockedOtherCallSemantic(String callTitle, String metaLine) =>
      '$callTitle, locked: $metaLine';

  static String lockedCallSemantic(String callTitle, String reason) =>
      '$callTitle, locked: $reason';

  static String minutesOnly(int minutes) => '$minutes min';

  static String cardMetaDone(int minutes) => '$minutes min · done';

  static String cardMetaOpen(int minutes) => '$minutes min · open';

  static String cardMetaAfterStory(int minutes, int storyNumber) =>
      '$minutes min · after story $storyNumber';

  static String cardMetaComingSoon(int minutes) => '$minutes min · coming soon';

  static String cardMetaLater(int minutes) => '$minutes min · later';

  static String opensAfterStory(int storyNumber) =>
      'Opens after story $storyNumber';

  static String opensWhenYouFinish(String placeName) =>
      'Opens when you finish $placeName';

  static String callOpensWhenYouFinish(String callTitle, String placeName) =>
      '$callTitle opens when you finish $placeName.';

  static String callOpensAfterStoryTitled(
    String callTitle,
    int storyNumber,
    String storyTitle,
    String placeName,
  ) => '$callTitle opens after story $storyNumber ($storyTitle) in $placeName.';

  static String callOpensAfterStoryInPlace(
    String callTitle,
    int storyNumber,
    String placeName,
  ) => '$callTitle opens after story $storyNumber in $placeName.';

  static String callComingSoon(String callTitle) =>
      '$callTitle is coming soon.';

  static String comingSoonPlace(String placeName) => 'Coming soon · $placeName';

  static String callsLaterFor(String partnerName) =>
      'Calls with $partnerName open later.';

  /// Call-token refusal 429 `daily_limit_reached`: the day's calls are used up. Calm, no number, no upsell.
  static String callsDoneToday(String partnerName) =>
      "You've done your calls with $partnerName for today. Come back tomorrow.";

  /// Call-token refusal 503 `service_busy`: the call service has no room right now.
  static String partnerBusy(String partnerName) =>
      '$partnerName is busy right now. Try again later.';

  /// Call-token refusal 401 `auth_required` / `auth_invalid`: the credential is missing or no longer good.
  static String callsNotOpenForYou(String partnerName) =>
      "Calls with $partnerName aren't open for you right now.";

  static String durationLine(int minutes) => 'About $minutes min';

  static const callLastMinuteNote = 'About a minute left.';

  static String backToSpeak(String speakTabName) => 'Back to $speakTabName';

  static String voiceTestInstruction(String languageName) =>
      'Tap the mic and say each $languageName line.';

  static String voiceTestResult(int right, int total) =>
      'Heard right: $right of $total';

  static const emptyHeard = '—';
}
