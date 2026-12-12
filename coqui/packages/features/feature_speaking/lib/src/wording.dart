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

  static const planCardTitle = 'Live calls are in Course + Calls';
  static const seePlans = 'See plans';
  static String callPartner(String partnerName) => 'Call $partnerName';
  static String callingPartner(String partnerName) => 'Calling $partnerName';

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

  static String backToSpeak(String speakTabName) => 'Back to $speakTabName';

  static String voiceTestInstruction(String languageName) =>
      'Tap the mic and say each $languageName line.';

  static String voiceTestResult(int right, int total) =>
      'Heard right: $right of $total';

  static const emptyHeard = '—';
}
