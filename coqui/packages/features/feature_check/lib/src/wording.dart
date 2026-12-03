import 'package:coqui_contracts/coqui_contracts.dart';

/// Single source of truth for all English UI copy in `feature_check`.
///
/// Zero Spanish text and zero clip IDs live here or anywhere in `lib/`.
abstract final class CheckWording {
  // ── Shared & unavailable ──────────────────────────────────────────────────
  static const String levelCheckTitle = 'Level check';
  static const String testNotReady =
      'The level check is not ready for this course yet.';
  static const String back = 'Back';
  static const String gotIt = 'Got it';

  // ── Start screen ──────────────────────────────────────────────────────────
  static String startIntro(String languageName) =>
      'Four tests in $languageName, one for each skill. Each starts easy and '
      'gets harder, then tells you your level, from A1 to C1.';

  static const String theFourSkills = 'The four skills';

  static String skillName(CheckSkill skill) => switch (skill) {
    CheckSkill.reading => 'Reading',
    CheckSkill.listening => 'Listening',
    CheckSkill.writing => 'Writing',
    CheckSkill.speaking => 'Speaking',
  };

  static const String readingDefaultMeta = '5 tasks · up to 60 min';
  static const String listeningDefaultMeta = '6 tasks · up to 55 min';
  static const String writingDefaultMeta = '2 tasks · up to 50 min';
  static const String speakingDefaultMeta = '5 tasks · 15 to 20 min';

  static String defaultSkillMeta(CheckSkill skill) => switch (skill) {
    CheckSkill.reading => readingDefaultMeta,
    CheckSkill.listening => listeningDefaultMeta,
    CheckSkill.writing => writingDefaultMeta,
    CheckSkill.speaking => speakingDefaultMeta,
  };

  static String skillMeta(int tasks, int minutes) =>
      '$tasks tasks · up to $minutes min';

  static const String notStarted = 'Not started';
  static const String continueLabel = 'Continue';
  static const String done = 'Done';
  static const String retake = 'Retake';
  static const String comingSoon = 'Coming soon';

  static String inProgressMeta(
    int taskNumber,
    int totalTasks,
    int minutesLeft,
  ) => 'Task $taskNumber of $totalTasks · $minutesLeft min left';

  static String resumedBanner(String skillLower, int taskNumber) =>
      'Your $skillLower answers are kept. You continue at task $taskNumber.';

  static String someDoneBanner(int doneCount, int remainingCount) =>
      '${_numberWord(doneCount, capitalize: true)} ${_skillWord(doneCount)} '
      'done, ${_numberWord(remainingCount)} to go. '
      'Do the next one whenever you like.';

  static const String allDoneBanner =
      'All four skills are done. Your level is ready.';

  static const String startNote =
      'Do one skill at a time. They can be on different days. '
      'Nothing shows right or wrong along the way.';

  static String startWith(String skillLower) => 'Start with $skillLower';
  static String nextSkill(String skillLower) => 'Next: $skillLower';
  static String continueSkill(String skillLower) => 'Continue $skillLower';

  static const String seeYourLevel = 'See your level';
  static const String seeYourResults = 'See your results';

  static String skipNewToLanguage(String languageName) =>
      "I'm new to $languageName: skip this";

  static const String notNow = 'Not now';

  static String skillComingSoonTitle(String skillName) =>
      '$skillName is coming soon';

  static String skillComingSoonBody(String skillName) =>
      'The ${skillName.toLowerCase()} test is not ready yet. '
      'You can finish the available skills now and come back later.';

  // ── Task runner ───────────────────────────────────────────────────────────
  static const String leaveTheTest = 'Leave the test';
  static const String timeLeft = 'Time left';

  static String taskOf(int current, int total) => 'Task $current of $total';
  static String questionOf(int current, int total) =>
      'Question $current of $total';
  static String statementOf(int current, int total) =>
      'Statement $current of $total';
  static String gapOf(int current, int total) => 'Gap $current of $total';
  static String chooseCountOf(int count, int total) =>
      'Choose $count of $total';

  static const String exampleLabel = 'Example';
  static const String backOne = 'Back one';

  static String answeredOf(int answered, int total) =>
      '$answered of $total answered';

  static String chosenOf(int chosen, int total) => '$chosen of $total chosen';

  static const String next = 'Next';
  static const String finishTask = 'Finish task';
  static const String confirmFinishTitle = 'Finish this task?';

  static String confirmSomeAnswered(int answered, int total) =>
      "You answered $answered of $total. You can't come back to a task once "
      'it is finished.';

  static String confirmAllAnswered(int total) =>
      "All $total are answered. You can't come back to a task once "
      'it is finished.';

  static const String keepWorkingOnIt = 'Keep working on it';

  static String leaveSkillTitle(String skillLower) =>
      'Leave the $skillLower test?';

  static const String leaveSkillBody =
      'Your answers so far are kept. You come back to this same task. '
      'A task you already finished stays closed.';

  static const String keepGoing = 'Keep going';
  static const String leaveForNow = 'Leave for now';

  static String taskFinished(int taskNumber) => 'Task $taskNumber is finished.';

  static const String nextEyebrow = 'Next';

  static String startTask(int taskNumber) => 'Start task $taskNumber';

  static String cantComeBackToTask(int taskNumber) =>
      "You can't come back to task $taskNumber.";

  static String enoughSkillTitle(String skillLower) =>
      "That's enough $skillLower.";

  static String allSkillTitle(String skillLower) =>
      "That's all the $skillLower.";

  static const String stoppedEarlyBody =
      'The tasks get harder each time, and this is a good place to stop. '
      'You did what you can do today.';

  static const String finishedAllBody =
      'You went through every task, up to the hardest one.';

  static const String answersInWaitBody =
      'Your answers are in. Nothing shows right or wrong now. '
      'You see your level when all four skills are done.';

  static const String answersInAllDoneBody =
      'Your answers are in. Nothing shows right or wrong now. '
      'Your level is ready.';

  static const String backToLevelCheck = 'Back to the level check';

  // ── Listening sound test & player ─────────────────────────────────────────
  static const String soundTest = 'Sound test';
  static const String soundTestBody =
      'A voice is playing now. Turn the volume up until you hear it well. '
      'This part is not scored.';
  static const String sampleAudioPlaying = 'Sample audio playing';
  static const String sampleRepeats = 'The sample repeats until you start.';
  static const String soundTestBullet1 =
      'In the test, every recording plays twice by itself.';
  static const String soundTestBullet2 =
      "There is no replay button, and you can't go back to a finished task.";
  static const String soundTestBullet3 = 'Headphones help.';
  static const String canHearStart = 'I can hear it: start';
  static const String cantHearLeave = "I can't hear it: leave for now";

  static const String recordingStartsSoon = 'Recording starts in a moment';
  static const String firstPlay = 'First play';
  static const String playingSecondTimeSoon = 'Playing a second time soon';
  static const String secondPlay = 'Second play';
  static const String endOfRecording = 'End of recording';

  static const String playsTwiceNoReplay =
      'It plays twice by itself. There is no replay.';
  static const String playedTwiceFinishAnswers =
      'It played twice. Finish your answers.';
  static const String audioFailedTitle = "Recording couldn't play.";
  static const String audioFailedSub =
      'Check your connection and try again. Your plays are not used up.';
  static const String audioTryAgain = 'Try again';

  // ── Writing runner ────────────────────────────────────────────────────────
  static String taskLabel(int n) => 'Task $n';
  static const String taskSwitcherLabel = 'Tasks';
  static String promptChoiceLabel(int n) => 'Option $n';
  static const String chooseTheOtherOne = 'Choose the other one';
  static String yourAnswerIn(String languageName) =>
      'Your answer, in $languageName';
  static const String writeHereHint = 'Write here';
  static String wordCountRecommended(int words, int lo, int hi) =>
      '${words == 1 ? 'word' : 'words'} · $lo to $hi recommended';
  static const String accentsGroupLabel = 'Accents';
  static String typeCharacter(String c) => 'Type $c';
  static String goToTask(int n) => 'Go to task $n';
  static const String finishWriting = 'Finish writing';
  static const String confirmFinishWritingTitle = 'Finish the writing test?';
  static String writingTaskWordSummary(int taskNumber, int words) =>
      'Task $taskNumber: $words ${words == 1 ? 'word' : 'words'}.';
  static const String cantChangeTextsAfter =
      "You can't change your texts after this.";
  static const String keepWriting = 'Keep writing';
  static const String writingSavedWaitBody =
      'Your texts are saved. Nothing shows right or wrong now. '
      'You see your level when all four skills are done.';
  static const String writingSavedAllDoneBody =
      'Your texts are saved. Nothing shows right or wrong now. '
      'Your level is ready.';

  // ── Speaking runner ───────────────────────────────────────────────────────
  static const String checkingMicrophone = 'Checking microphone…';
  static const String micNeededTitle = 'Microphone needed for speaking';
  static const String micNeededBody =
      'Speaking needs a working microphone so the app can hear your answers. '
      'Reading, Listening, and Writing still work.';
  static const String checkMicAgain = 'Check microphone again';
  static const String speakingTestSubtitle = 'Sound and recording test';
  static const String speakingMicTestTitle = 'Sound and recording test';
  static const String speakingMicTestBodyListening =
      'Say a few words in any language. The app checks that your microphone '
      'hears you.';
  static const String speakingMicTestBodyHeard =
      'The app heard your voice. If everything is clear, start.';
  static const String speakingMicTestBodyNothing =
      'Nothing was heard yet. Check your microphone and try recording again.';
  static const String speakingTestStatusListening = 'Listening…';
  static const String speakingTestStatusHeard = 'The app heard you.';
  static const String speakingTestStatusNothing =
      'Nothing heard yet. Try again.';
  static const String notScored = 'Not scored.';
  static const String speakingTestBullet1 =
      'You hear each question. Some can be heard once more.';
  static const String speakingTestBullet2 =
      'The app records every answer and shows the time left.';
  static const String speakingTestBullet3 =
      'You can end a recording early with Finish.';
  static const String finishRecording = 'Finish recording';
  static const String startSpeaking = 'Start speaking';
  static const String recordTestAgain = 'Record the test again';
  static const String startRecording = 'Start recording';
  static const String listenToQuestion = 'Listen to the question';
  static const String endOfQuestion = 'End of question';
  static const String spokenNotWrittenHelp =
      'The question is spoken, not written.';
  static const String answerOrHearOnceMore =
      'Answer now, or hear it once more.';
  static const String heardTwiceAnswerReady =
      'You heard it twice. Answer when you are ready.';
  static const String answerNow = 'Answer now';
  static const String hearOnceMore = 'Hear it once more';
  static const String heardTwice = 'Heard twice';
  static const String recordingYourAnswer = 'Recording your answer';
  static String timeRemainingShort(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final mm = safe ~/ 60;
    final ss = safe % 60;
    return '$mm:${ss.toString().padLeft(2, '0')} left';
  }

  static const String nothingHeardTryAgain =
      'Nothing heard yet. Try speaking again.';
  static const String trySpeakingAgain = 'Try speaking again';
  static const String finishAnswer = 'Finish';
  static String answerQuestionNumber(int n) => 'Answer question $n.';
  static const String speakingSavedWaitBody =
      'Your answers are saved. Nothing shows right or wrong now. '
      'You see your level when all four skills are done.';
  static const String speakingSavedAllDoneBody =
      'Your answers are saved. Nothing shows right or wrong now. '
      'Your level is ready.';

  // ── Result screen ─────────────────────────────────────────────────────────
  static const String yourLevel = 'Your level';
  static const String whereYouStart = 'Where you start';
  static const String whereYouAre = 'Where you are';
  static const String whyLabel = 'Why';
  static const String yourFourSkills = 'Your four skills';
  static const String fourSkillsSubtitle =
      'Each skill has its own level on the European scale (CEFR), '
      'from 250 points.';
  static const String notFinishedYet = 'Not finished yet';

  static String pointsOfMax(num points) => '${points.round()} of 250 points';

  static String upFrom(String level) => 'Up from $level';

  static String keptAfterLower(
    String thisLevel,
    num thisPoints,
    String keptLevel,
  ) =>
      'This time: $thisLevel, ${thisPoints.round()} points. '
      'You keep your $keptLevel from before.';

  static String notRetakenKept(String level) =>
      'Not taken again. You keep $level.';

  static String partialSkillsNotice(int done) =>
      '$done of 4 skills finished. Finish all four skills to see where you '
      'start.';

  static const String takeASkillAgain = 'Take a skill again';

  static String startInStage(String code) => 'Start in $code';
  static const String keepLearning = 'Keep learning';
  static const String backToSkills = 'Back to skills';

  static String levelBadge(CheckLevel level) =>
      level == CheckLevel.belowA1 ? '<A1' : level.stageCode;

  static String levelDisplay(CheckLevel level) =>
      level == CheckLevel.belowA1 ? 'Below A1' : level.stageCode;

  static const List<String> scaleHeaders = [
    'Below A1',
    'A1',
    'A2',
    'B1',
    'B2',
    'C1',
  ];

  static String stageTitle(CheckLevel stage) => switch (stage) {
    CheckLevel.c1 || CheckLevel.c2 => 'The C1/C2 stage',
    _ => 'The ${stage.stageCode} stage',
  };

  static String stageLifeLine(CheckLevel stage) => switch (stage) {
    CheckLevel.belowA1 || CheckLevel.a1 => 'You are a kid, living with Mamá.',
    CheckLevel.a2 => 'You grow up and move into your own place.',
    CheckLevel.b1 => 'You get a job.',
    CheckLevel.b2 => 'A promotion, a wedding and a home.',
    CheckLevel.c1 ||
    CheckLevel.c2 => 'You live your whole life in the language.',
  };

  static String skillDescriptor(CheckSkill skill, CheckLevel level) => switch ((
    level,
    skill,
  )) {
    (CheckLevel.belowA1, CheckSkill.reading) => 'Not at A1 yet in reading.',
    (CheckLevel.belowA1, CheckSkill.listening) => 'Not at A1 yet in listening.',
    (CheckLevel.belowA1, CheckSkill.writing) => 'Not at A1 yet in writing.',
    (CheckLevel.belowA1, CheckSkill.speaking) => 'Not at A1 yet in speaking.',
    (CheckLevel.a1, CheckSkill.reading) =>
      'You read very short, simple texts line by line.',
    (CheckLevel.a1, CheckSkill.listening) =>
      'You understand slow, careful speech with pauses.',
    (CheckLevel.a1, CheckSkill.writing) =>
      'You write personal details in single sentences.',
    (CheckLevel.a1, CheckSkill.speaking) =>
      'You ask and answer everyday questions in simple phrases.',
    (CheckLevel.a2, CheckSkill.reading) =>
      'You read short texts on daily or work matters.',
    (CheckLevel.a2, CheckSkill.listening) =>
      'You understand phrases on family, shopping, home and work when '
          'they are clear and slow.',
    (CheckLevel.a2, CheckSkill.writing) =>
      'You write notes and short messages.',
    (CheckLevel.a2, CheckSkill.speaking) =>
      'You manage simple everyday exchanges and describe people and '
          'daily life.',
    (CheckLevel.b1, CheckSkill.reading) =>
      'You read plain texts on real facts.',
    (CheckLevel.b1, CheckSkill.listening) =>
      'You follow the main ideas of clear standard speech.',
    (CheckLevel.b1, CheckSkill.writing) =>
      'You write personal letters with simple linked text.',
    (CheckLevel.b1, CheckSkill.speaking) =>
      'You handle most travel situations, explain a problem, and talk '
          'about films, books and music.',
    (CheckLevel.b2, CheckSkill.reading) =>
      'You read articles and reports on current issues and follow clear '
          'arguments.',
    (CheckLevel.b2, CheckSkill.listening) =>
      'You follow extended speech and complex lines of argument on '
          'familiar topics.',
    (CheckLevel.b2, CheckSkill.writing) =>
      'You write clear, detailed texts weighing points for and against '
          'an idea.',
    (CheckLevel.b2, CheckSkill.speaking) =>
      'You interact fluently and defend your viewpoint in discussions.',
    (CheckLevel.c1 || CheckLevel.c2, CheckSkill.reading) =>
      'You understand long, demanding texts and pick up subtle shades '
          'of meaning.',
    (CheckLevel.c1 || CheckLevel.c2, CheckSkill.listening) =>
      'You follow extended speech even when ideas are only implied.',
    (CheckLevel.c1 || CheckLevel.c2, CheckSkill.writing) =>
      'You write well-structured, detailed texts on complex subjects.',
    (CheckLevel.c1 || CheckLevel.c2, CheckSkill.speaking) =>
      'You express yourself fluently and spontaneously with little '
          'searching for words.',
  };

  static String resultIntro({
    required int doneCount,
    required bool isRetake,
    required int retakenCount,
    required int improvedCount,
    required CheckLevel? lowest,
    required CheckLevel? highest,
    required CheckLevel? readingLevel,
    required CheckLevel? speakingLevel,
  }) {
    if (doneCount < CheckSkill.values.length) {
      return '$doneCount of 4 skills finished. Each skill has its own level '
          'on the European scale (CEFR).';
    }
    if (isRetake) {
      final retakenLabel =
          '${_numberWord(retakenCount)} ${_skillWord(retakenCount)}';
      if (improvedCount == 0) {
        return 'You took $retakenLabel again. Nothing went down.';
      }
      final upLabel = _numberWord(improvedCount, capitalize: true);
      return 'You took $retakenLabel again. $upLabel went up. '
          'Nothing went down.';
    }
    if (highest == CheckLevel.belowA1) {
      return 'You are at the very beginning. That is a fine place to start.';
    }
    if (lowest != null && lowest == highest) {
      return 'You are at the same level in all four skills.';
    }
    if (readingLevel != null &&
        speakingLevel != null &&
        readingLevel.index > speakingLevel.index) {
      return 'You read more than you can say yet. That is common.';
    }
    return 'Your four skills are at different levels. That is common.';
  }

  static String resultWhy({
    required CheckLevel lowest,
    required CheckLevel highest,
    required List<CheckSkill> skillsAtLowest,
    required bool isRetake,
    required bool stageChanged,
  }) {
    final lowLabel = levelDisplay(lowest);
    if (lowest == CheckLevel.belowA1) {
      return 'Not every skill is at A1 yet, so you start at the first stage, '
          'from the first words.';
    }
    if (isRetake && !stageChanged) {
      final reason = skillsAtLowest.length == 1
          ? ', because ${skillName(skillsAtLowest.first).toLowerCase()} is at $lowLabel'
          : '';
      return '$lowLabel is still the highest level you have in all four '
          'skills$reason. Your stage does not change.';
    }
    if (lowest == highest) {
      return 'All four skills reached $lowLabel. You start in the stage '
          'after it.';
    }
    return '$lowLabel is the highest level you reached in all four skills. '
        'You start in the stage after it.';
  }

  static String? knownWordsNote(
    CheckLevel lowest,
    List<CheckSkill> strongerSkills,
  ) {
    if (lowest == CheckLevel.belowA1 || strongerSkills.isEmpty) return null;
    final names = [for (final s in strongerSkills) skillName(s).toLowerCase()];
    final joined = switch (names.length) {
      1 => names.first,
      2 => '${names[0]} and ${names[1]}',
      _ => '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}',
    };
    final target = names.length > 1 ? 'those skills' : 'that skill';
    return 'Words you already understand in $joined start as known in $target.';
  }

  static String _numberWord(int n, {bool capitalize = false}) {
    final word = switch (n) {
      0 => 'zero',
      1 => 'one',
      2 => 'two',
      3 => 'three',
      4 => 'four',
      _ => '$n',
    };
    if (!capitalize || word.isEmpty) return word;
    return word[0].toUpperCase() + word.substring(1);
  }

  static String _skillWord(int n) => n == 1 ? 'skill' : 'skills';
}
