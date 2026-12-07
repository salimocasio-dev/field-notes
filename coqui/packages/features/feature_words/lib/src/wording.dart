/// All screen wording for `feature_words`.
///
/// Screens in `feature_words/lib/` and tests in `feature_words/test/` both read
/// from this file so changing a phrase is a single-line edit.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show CoquiLabels;

/// Single source of truth for all user-visible and semantic wording in
/// `feature_words`.
abstract final class WordsWording {
  // Header & add-word pill / sheet.
  static const String screenTitle = CoquiLabels.words;
  static String screenTitleFor(Language lang) =>
      lang.tabNames['words'] ?? screenTitle;
  static const String addPillLabel = '+ Add a word';
  static const String addSheetTitle = 'Add a word';

  // Add sheet: a word.
  static String wordFieldLabel(String language) => 'A word in $language';
  static const String addToReview = 'Add to ${CoquiLabels.review}';
  static const String addEmptyNote =
      'It goes straight into ${CoquiLabels.review} and comes back today.';
  static const String tagInCourse = 'In the course';
  static const String tagNotInCourse = 'Not in the course';
  static const String tagAlready = 'Already in your words';
  static const String unknownNote = 'It goes in with no picture.';
  static const String meaningLabel = 'Meaning (you can change it)';
  static const String meaningHint = 'Type what it means';
  static const String meaningDictionaryNote =
      'From the dictionary. If it is wrong or missing, type your own.';
  static const String needMeaning = 'It needs a meaning first.';
  static const String nothingTwice = 'Nothing is added twice.';
  static const String hearWord = 'Hear the word';
  static const String stopWord = 'Stop the word';
  static const String phoneVoice = "Phone's voice";
  static const String hearWordPhoneVoice = "Hear the word in the phone's voice";
  static String seeWord(String word) => 'See $word';
  static String useTyped(String typed) => 'Use "$typed" instead';

  /// What the course brings, said only for what it has: [meaning], [picture],
  /// [sound]. Null when it brings none.
  static String? courseBrings({
    required bool meaning,
    required bool picture,
    required bool sound,
  }) {
    final parts = [
      if (meaning) 'meaning',
      if (picture) 'picture',
      if (sound) 'sound',
    ];
    if (parts.isEmpty) return null;
    final what = parts.length == 1
        ? parts.first
        : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
    return '${what[0].toUpperCase()}${what.substring(1)} '
        '${parts.length == 1 ? 'comes' : 'come'} from the course.';
  }

  // After adding: the notice over the list.
  static const String noticeInReviewTail =
      ' is in ${CoquiLabels.review}. It comes back today.';
  static const String noticeInWordsTail = ' is in your words.';
  static const String noticeStoryTail = ' It comes back in the Town.';

  // Added words in the list.
  static const String addedByYou = 'added by you';
  static String addedByYouDue(String when) => '$addedByYou · $when';

  // Due-today card & return bar chart.
  static const String dueTodaySingular = 'word comes\nback today';
  static const String dueTodayPlural = 'words come\nback today';
  static String dueTodayLabel(int count) =>
      count == 1 ? dueTodaySingular : dueTodayPlural;
  static String dueCardSemanticLabel(int count) =>
      '$count ${dueTodayLabel(count).replaceAll('\n', ' ')}, $startReview';

  static String chartHeading(int totalWords) => totalWords == 1
      ? 'When your 1 word comes back'
      : 'When your $totalWords words come back';

  static const String bucketToday = 'Today';
  static const String bucketTomorrow = 'Tomorrow';
  static const String bucketThreeDays = '3 days';
  static const String bucketThisWeek = 'This week';
  static const String bucketLater = 'Later';

  static String chartSemanticLabel({
    required int today,
    required int tomorrow,
    required int threeDays,
    required int thisWeek,
    required int later,
  }) =>
      'Words coming back: $today today, $tomorrow tomorrow, '
      '$threeDays in 3 days, $thisWeek this week, $later later';

  // Skill segmented switch & empty states.
  static const String skillSwitchSemanticLabel = 'Skill';
  static const String listening = 'Listening';
  static const String speaking = 'Speaking';
  static const String reading = 'Reading';

  static String stageDotsLegend(int max) =>
      '$max dots: how well you know it ($max = good).';
  static String stageBarLegend(int max) =>
      'Bar fills in $max steps as you learn it ($max = good).';

  static const String emptyListening =
      'Play in the Town. Your words show up here.';
  static const String emptySpeaking =
      'Words you say in the Town and in calls show up here.';
  static const String emptyReading = 'Words you read show up here.';

  // Review action: the Start review button when Repaso has words due; when
  // nothing is due there is no button, only the done line (no Practice).
  static const String startReview = 'Start review';
  static const String reviewDone = 'Done for today';
  static const String nothingToReview = 'Nothing to review yet';
  static const String speakingPracticePrompt =
      'Practice speaking in stories and ${CoquiLabels.speak}';
  static String reviewDoneNext(int count, String when) =>
      '$reviewDone · $count $when';
  static String backLaterToday(int count) =>
      count == 1 ? '1 word back later today' : '$count words back later today';

  // Word row due line & semantics.
  static const String good = 'good';
  static const String notSaidYetRow = 'not said yet';
  static const String backToday = 'back today';
  static const String backInStory = 'back in the Town';
  static const String backTomorrow = 'back tomorrow';
  static String backInDays(int days) => 'back in $days days';
  static String backInWeeks(int weeks) => 'back in $weeks weeks';
  static String goodDue(String when) => '$good · $when';

  static String wordRowSemanticLabel({
    required String word,
    required String dueLine,
    required int stage,
    required int stageMax,
  }) => dueLine.isEmpty
      ? '$word, Stage $stage of $stageMax'
      : '$word, $dueLine, Stage $stage of $stageMax';

  // Word sheet.
  static const String ear = 'Ear';
  static const String mouth = 'Mouth';
  static const String heardIn = 'Heard in';
  static const String comesBackToday = 'Comes back today';
  static const String comesBackTomorrow = 'Comes back tomorrow';
  static const String comesBackInStory = 'Comes back in the Town';
  static String comesBackInDays(int days) =>
      'Comes back in $days day${days > 1 ? 's' : ''}';
  static String comesBackInWeeks(int weeks) => 'Comes back in $weeks weeks';
  static String playLineSemantic(String lineText) => 'Play: $lineText';
  static const String youAddedThis = 'You added this';
  static const String typedToday = 'Typed in Words, today';
  static const String typedYesterday = 'Typed in Words, yesterday';
  static String typedDaysAgo(int days) => 'Typed in Words, $days days ago';
  static String keptFromVideo(String? title) =>
      title == null ? 'Kept from a video' : 'Kept from a video: $title';
  static String keptFromText(String? title) =>
      title == null ? 'Kept from a text' : 'Kept from a text: $title';
  static const String noPictureYet = 'No picture yet';
  static const String noPicture = 'No picture';
  static const String means = 'Means';
  static const String yourMeaning = meaningLabel;
  static const String sheetMeaningNote =
      'From the dictionary, or the one you typed.';
  static const String notSaidYet = 'Not said yet';
  static String stageSemantic(String skill, int stage, int max) =>
      '$skill: stage $stage of $max';
  static const String itsSentence = 'Its sentence';
  static const String appearsIn = 'Appears in';
  static const String gamesNote =
      'After its first review it behaves like any word: get it and it comes '
      'back later, miss it and it comes back soon.';
  static String gameName(RepasoGame game) => switch (game) {
    RepasoGame.cual => CoquiLabels.reviewTitle,
    RepasoGame.meaning => CoquiLabels.repasoMeaningTitle,
    RepasoGame.hear => CoquiLabels.repasoHearTitle,
    RepasoGame.match => CoquiLabels.repasoMatchTitle,
    RepasoGame.say => CoquiLabels.repasoSayTitle,
    RepasoGame.build => CoquiLabels.repasoBuildTitle,
  };
  static const String removeFromReview = 'Remove from ${CoquiLabels.review}';
  static String removeQuestion(String word) => 'Remove $word?';
  static const String removeBodyOwn =
      'It leaves ${CoquiLabels.review} and your counts go down by one.';
  static const String removeBodyCourse =
      'If a story also taught you this word, it stays in your words. If not, '
      'it leaves ${CoquiLabels.review}.';
  static const String keepIt = 'Keep it';
  static const String remove = 'Remove';
}
