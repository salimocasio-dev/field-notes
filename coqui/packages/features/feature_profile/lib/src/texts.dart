/// The English lines of the Me tab and the welcome. Welcome, daily-goal, and
/// level-check copy describe the Town and the four-skill CEFR level check;
/// remaining legacy Me settings copy comes from historia/app.html (v=39).
/// Nothing here is Spanish; every place name on screen comes from the catalog.
library;

// ---- yo (app.html:471-480) ----

/// The tab's title is `CoquiLabels.me`.
const String yoMinutesADay = 'Minutes a day';
const String yoPlanSized =
    'Your daily goal. Minutes count for everything you do.';
const String yoSpeakInStories = 'Speak in stories';
const String yoSpeakInStoriesHelp =
    "Some of the coquí's lines become your turn: you say them and the app listens.";
const String yoSpeechNote =
    "Speaking in stories isn't available on this device right now.";
const String yoSpeechUnavailable = 'Unavailable on this device right now.';
const String yoLevelCheck = 'Level check';
const String yoLevelCheckHelp =
    'Four tests: reading, listening, writing and speaking, one at a time.';
const String yoLevelCheckNotDone = 'Finds your level from A1 to C1.';
const String yoLevelCheckInProgress = 'In progress.';
const String yoStart = 'Start';

String minutePillLabel(int minutes) => '$minutes min';

// ---- bienvenida (app.html:484-490) ----

const String welcomeTitle = 'Welcome to Coquí';
const String welcomeP1 =
    'You live in a small town where people talk to you every day. You start at home with your family, and more of town opens as your words grow.';
const String welcomeP2 =
    'Tap things around you and answer out loud. Your needs for the day guide what you do next.';
const String welcomeP3 = 'Words come back just before you would forget them.';
const String welcomeP4 = 'Tap any word on screen to see its meaning.';
const String welcomeLevelCheck = 'Level check';

/// Explains the four-skill CEFR level check in "How Coquí works"
/// (`docs/proyecto/noche/Noche-Nivel.dc.html`).
const String levelCheckText =
    'Four tests: reading, listening, writing and speaking, one at a time. Each starts easy and gets harder, then tells you your level from A1 to C1. You can do them on different days.';
const String welcomeBack = 'Back';
const String welcomeNext = 'Next';
const String welcomeDone = 'Done';
const String welcomeTimeTitle = 'How much time a day?';
const String welcomeTimeHelp =
    'Set your daily goal. Minutes count for everything you do, and you can change this anytime in Me.';
const String welcomeStartTitle = 'Where do you start?';
const String welcomeStartHelp =
    'Start from day one at home in town, or take the level check: four tests (reading, listening, writing and speaking), one at a time, to find your level from A1 to C1.';
const String welcomeNew = "I'm new to Spanish";
const String welcomeSome = 'I understand some Spanish';

// ---- new in order 25 ----

const String aboutContactHeading = 'Contact';
const String aboutContactBody =
    "Questions, feedback, or privacy requests? Use the support link on Coquí's store page or reply to your test invite.";
const String aboutPrivacyHeading = 'Privacy';
const String aboutPrivacyBody =
    'Your progress and settings stay on this device. Coquí does not run ads or track you. Speech recognition and live calls use your microphone only while you use them.';
const String aboutLicensesHeading = 'Licenses';

/// The About sheet's one line (the order's words).
const String aboutCredit =
    'Map and scene engine: Pixel Plays by Amir Mushich (MIT)';

/// The offline dictionary credit paragraph (Wiktionary, CC BY-SA 4.0).
const String aboutDictionaryCredit =
    'Word meanings: Wiktionary (en.wiktionary.org), by its contributors, under CC BY-SA 4.0 (creativecommons.org/licenses/by-sa/4.0). We shortened them. Extracted with wiktextract by Tatu Ylonen (kaikki.org). Which words, and their order: FrequencyWords by Hermit Dave, from OpenSubtitles, CC BY-SA 4.0. The dictionary file is free to copy under the same licence.';

/// The row at the foot of Yo that opens the About sheet.
const String aboutRow = 'About';

/// The one-time hint on an iPhone in the browser (the order's words).
const String installHint = 'To install: Share, then Add to Home Screen';

// ---- N4.7 Noche Me (docs/proyecto/noche/Noche-Yo.dc.html) ----

const String meTitle = 'Me';
const String meHowCoquiWorks = 'How Coquí works';
const String meMinutesStudied = 'minutes studied';
const String meAllLanguages = 'all languages';
const String meTodayLabel = 'Today';
const List<String> meWeekdayInitials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const String meListening = 'Listening';
const String meSpeaking = 'Speaking';
const String meReading = 'Reading';
const String meReadingNote = 'Open now. Counts from A2.';
const String meReadingOpenNote = 'Open now.';

String meStreakLabel(int streak, String dayWord) => '$streak $dayWord';

String meWeekChartLabel({
  required List<int> priorSix,
  required int today,
  required int goal,
}) =>
    'Minutes studied in the last 7 days: ${priorSix.join(', ')}, and $today so far today. Your goal is $goal min a day.';

String mePlaceProgressLabel({
  required String level,
  required int placeNumber,
  required int placeTotal,
}) => '$level · place $placeNumber of $placeTotal';

String languageSummaryLine({
  required String level,
  required int placeNumber,
  required int placeTotal,
  required int wordCount,
  required String wordUnit,
  String? placeName,
}) {
  final trimmedPlace = placeName?.trim();
  if (placeTotal > 0 && trimmedPlace != null && trimmedPlace.isNotEmpty) {
    return '${mePlaceProgressLabel(level: level, placeNumber: placeNumber, placeTotal: placeTotal)} · $trimmedPlace';
  }
  final wordsPart = '$wordCount $wordUnit';
  if (placeTotal <= 0) return '$level · $wordsPart';
  return '${mePlaceProgressLabel(level: level, placeNumber: placeNumber, placeTotal: placeTotal)} · $wordsPart';
}

String mePlaceDashesActiveLabel({
  required int done,
  required int currentNumber,
  required int toGo,
}) => 'Places: $done done, on place $currentNumber, $toGo to go';

String mePlaceDashesSummaryLabel({required int done, required int toGo}) =>
    'Places: $done done, $toGo to go';

String meTownPlaceDashesLabel({
  required int open,
  required int currentNumber,
  required int total,
  required int locked,
}) => 'Places: $open of $total open, on place $currentNumber, $locked locked';

String meSkillGoodLabel(int good, int total) => '$good of $total good';

String meSkillGoodSemanticLabel(int good, int total) =>
    '$good of $total words good';

String meLevelCheckPartialSuffix(int done, int total) =>
    '$done of $total skills done.';

String meLevelCheckDoneSuffix(String level) => 'Level: $level.';

String meBuildLabel(String build) => 'build $build';

// ---- N3.2 Plans (docs/proyecto/noche/Noche-Planes.dc.html) ----

const String plansTitle = 'Plans';
const String plansBackLabel = 'Back';
const String plansUnavailableTitle = "Plans aren't open yet";
const String plansUnavailableBody =
    'Everything in Coquí is open at no cost while we build it.';
