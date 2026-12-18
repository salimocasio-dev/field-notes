import type { CheckLevel, CheckSkill } from '@coqui/progress';

// One source of truth for every English word on the check screens. It is the wording of the Flutter
// `CheckWording` and `ExamWording`; the quiz content itself comes from the loaded check forms.

const numberWords = ['zero', 'one', 'two', 'three', 'four'] as const;
function numberWord(count: number, capital = false): string {
  const word = numberWords[count] ?? String(count);
  return capital ? word.charAt(0).toUpperCase() + word.slice(1) : word;
}
function skillWord(count: number): string {
  return count === 1 ? 'skill' : 'skills';
}
function plural(count: number, one: string): string {
  return count === 1 ? `${String(count)} ${one}` : `${String(count)} ${one}s`;
}
function countName(count: number): string {
  return ['', 'One', 'Two', 'Three', 'Four'][count] ?? String(count);
}

export const skillNames: Readonly<Record<CheckSkill, string>> = {
  reading: 'Reading', listening: 'Listening', writing: 'Writing', speaking: 'Speaking',
};
export const defaultSkillMeta: Readonly<Record<CheckSkill, string>> = {
  reading: '5 tasks · up to 60 min', listening: '6 tasks · up to 55 min',
  writing: '2 tasks · up to 50 min', speaking: '5 tasks · 15 to 20 min',
};
export function levelName(level: CheckLevel): string {
  return level === 'belowA1' ? 'Below A1' : level.toUpperCase();
}
export function levelBadge(level: CheckLevel): string {
  return level === 'belowA1' ? '<A1' : level.toUpperCase();
}
export const scaleHeaders = ['Below A1', 'A1', 'A2', 'B1', 'B2', 'C1'] as const;

/** The stage that opens after passing the exam of `stage`, or null for the last stage. */
export function nextStageCode(stage: CheckLevel): string | null {
  const order: readonly CheckLevel[] = ['belowA1', 'a1', 'a2', 'b1', 'b2', 'c1', 'c2'];
  if (stage === 'belowA1' || stage === 'c2') return null;
  const next = order[order.indexOf(stage) + 1];
  return next === undefined ? null : next.toUpperCase();
}

const descriptors: Readonly<Record<string, Readonly<Record<CheckSkill, string>>>> = {
  belowA1: {
    reading: 'Not at A1 yet in reading.', listening: 'Not at A1 yet in listening.',
    writing: 'Not at A1 yet in writing.', speaking: 'Not at A1 yet in speaking.',
  },
  a1: {
    reading: 'You read very short, simple texts line by line.',
    listening: 'You understand slow, careful speech with pauses.',
    writing: 'You write personal details in single sentences.',
    speaking: 'You ask and answer everyday questions in simple phrases.',
  },
  a2: {
    reading: 'You read short texts on daily or work matters.',
    listening: 'You understand phrases on family, shopping, home and work when they are clear and slow.',
    writing: 'You write notes and short messages.',
    speaking: 'You manage simple everyday exchanges and describe people and daily life.',
  },
  b1: {
    reading: 'You read plain texts on real facts.',
    listening: 'You follow the main ideas of clear standard speech.',
    writing: 'You write personal letters with simple linked text.',
    speaking: 'You handle most travel situations, explain a problem, and talk about films, books and music.',
  },
  b2: {
    reading: 'You read articles and reports on current issues and follow clear arguments.',
    listening: 'You follow extended speech and complex lines of argument on familiar topics.',
    writing: 'You write clear, detailed texts weighing points for and against an idea.',
    speaking: 'You interact fluently and defend your viewpoint in discussions.',
  },
  c1: {
    reading: 'You understand long, demanding texts and pick up subtle shades of meaning.',
    listening: 'You follow extended speech even when ideas are only implied.',
    writing: 'You write well-structured, detailed texts on complex subjects.',
    speaking: 'You express yourself fluently and spontaneously with little searching for words.',
  },
};
export function skillDescriptor(skill: CheckSkill, level: CheckLevel): string {
  return descriptors[level === 'c2' ? 'c1' : level]?.[skill] ?? '';
}

export const copy = {
  // Shared and unavailable
  levelCheckTitle: 'Level check',
  testNotReady: 'The level check is not ready for this course yet.',
  back: 'Back',
  gotIt: 'Got it',

  // Start screen
  startIntro: (language: string) => `Four tests in ${language}, one for each skill. Each starts easy and ` +
    'gets harder, then tells you your level, from A1 to C1.',
  theFourSkills: 'The four skills',
  skillMeta: (tasks: number, minutes: number) => `${String(tasks)} tasks · up to ${String(minutes)} min`,
  notStarted: 'Not started',
  continueLabel: 'Continue',
  done: 'Done',
  retake: 'Retake',
  comingSoon: 'Coming soon',
  inProgressMeta: (task: number, total: number, minutes: number) =>
    `Task ${String(task)} of ${String(total)} · ${String(minutes)} min left`,
  resumedBanner: (skillLower: string, task: number) =>
    `Your ${skillLower} answers are kept. You continue at task ${String(task)}.`,
  someDoneBanner: (done: number, remaining: number) =>
    `${numberWord(done, true)} ${skillWord(done)} done, ${numberWord(remaining)} to go. Do the next one whenever you like.`,
  allDoneBanner: 'All four skills are done. Your level is ready.',
  startNote: 'Do one skill at a time. They can be on different days. Nothing shows right or wrong along the way.',
  startWith: (skillLower: string) => `Start with ${skillLower}`,
  nextSkill: (skillLower: string) => `Next: ${skillLower}`,
  continueSkill: (skillLower: string) => `Continue ${skillLower}`,
  seeYourLevel: 'See your level',
  seeYourResults: 'See your results',
  skipNewToLanguage: (language: string) => `I'm new to ${language}: skip this`,
  notNow: 'Not now',
  skillComingSoonTitle: (name: string) => `${name} is coming soon`,
  skillComingSoonBody: (name: string) => `The ${name.toLowerCase()} test is not ready yet. ` +
    'You can finish the available skills now and come back later.',

  // Task runner
  leaveTheTest: 'Leave the test',
  timeLeft: 'Time left',
  taskOf: (current: number, total: number) => `Task ${String(current)} of ${String(total)}`,
  questionOf: (current: number, total: number) => `Question ${String(current)} of ${String(total)}`,
  statementOf: (current: number, total: number) => `Statement ${String(current)} of ${String(total)}`,
  gapOf: (current: number, total: number) => `Gap ${String(current)} of ${String(total)}`,
  answerChoicesLabel: 'Answer choices',
  chooseCountOf: (count: number, total: number) => `Choose ${String(count)} of ${String(total)}`,
  exampleLabel: 'Example',
  backOne: 'Back one',
  answeredOf: (answered: number, total: number) => `${String(answered)} of ${String(total)} answered`,
  chosenOf: (chosen: number, total: number) => `${String(chosen)} of ${String(total)} chosen`,
  next: 'Next',
  finishTask: 'Finish task',
  confirmFinishTitle: 'Finish this task?',
  confirmSomeAnswered: (answered: number, total: number) =>
    `You answered ${String(answered)} of ${String(total)}. You can't come back to a task once it is finished.`,
  confirmAllAnswered: (total: number) =>
    `All ${String(total)} are answered. You can't come back to a task once it is finished.`,
  keepWorkingOnIt: 'Keep working on it',
  leaveSkillTitle: (skillLower: string) => `Leave the ${skillLower} test?`,
  leaveSkillBody: 'Your answers so far are kept. You come back to this same task. A task you already finished stays closed.',
  keepGoing: 'Keep going',
  leaveForNow: 'Leave for now',
  taskFinished: (task: number) => `Task ${String(task)} is finished.`,
  nextEyebrow: 'Next',
  startTask: (task: number) => `Start task ${String(task)}`,
  cantComeBackToTask: (task: number) => `You can't come back to task ${String(task)}.`,
  enoughSkillTitle: (skillLower: string) => `That's enough ${skillLower}.`,
  allSkillTitle: (skillLower: string) => `That's all the ${skillLower}.`,
  timedOut: 'Time is up. Your answers have been saved.',
  stoppedEarlyBody: 'The tasks get harder each time, and this is a good place to stop. You did what you can do today.',
  finishedAllBody: 'You went through every task, up to the hardest one.',
  answersInWaitBody: 'Your answers are in. Nothing shows right or wrong now. You see your level when all four skills are done.',
  answersInAllDoneBody: 'Your answers are in. Nothing shows right or wrong now. Your level is ready.',
  backToLevelCheck: 'Back to the level check',

  // Listening sound test and player
  soundTest: 'Sound test',
  soundTestBody: 'A voice is playing now. Turn the volume up until you hear it well. This part is not scored.',
  sampleAudioPlaying: 'Sample audio playing',
  sampleRepeats: 'The sample repeats until you start.',
  soundTestBullets: [
    'In the test, every recording plays twice by itself.',
    "There is no replay button, and you can't go back to a finished task.",
    'Headphones help.',
  ],
  canHearStart: 'I can hear it: start',
  cantHearLeave: "I can't hear it: leave for now",
  recordingStartsSoon: 'Recording starts in a moment',
  firstPlay: 'First play',
  playingSecondTimeSoon: 'Playing a second time soon',
  secondPlay: 'Second play',
  endOfRecording: 'End of recording',
  playsTwiceNoReplay: 'It plays twice by itself. There is no replay.',
  playedTwiceFinishAnswers: 'It played twice. Finish your answers.',
  audioFailedTitle: "Recording couldn't play.",
  audioFailedSub: 'Check your connection and try again. Your plays are not used up.',
  audioTryAgain: 'Try again',

  // Writing runner
  taskLabel: (n: number) => `Task ${String(n)}`,
  taskSwitcherLabel: 'Tasks',
  promptChoiceLabel: (n: number) => `Option ${String(n)}`,
  selectedPromptChoice: (n: number) => `Option ${String(n)} selected`,
  chooseTheOtherOne: 'Choose the other one',
  yourAnswerIn: (language: string) => `Your answer, in ${language}`,
  writeHereHint: 'Write here',
  wordCountRecommended: (words: number, low: number, high: number) =>
    `${words === 1 ? 'word' : 'words'} · ${String(low)} to ${String(high)} recommended`,
  accentsGroupLabel: 'Accents',
  typeCharacter: (character: string) => `Type ${character}`,
  goToTask: (n: number) => `Go to task ${String(n)}`,
  finishWriting: 'Finish writing',
  confirmFinishWritingTitle: 'Finish the writing test?',
  writingTaskWordSummary: (task: number, words: number) =>
    `Task ${String(task)}: ${String(words)} ${words === 1 ? 'word' : 'words'}.`,
  cantChangeTextsAfter: "You can't change your texts after this.",
  keepWriting: 'Keep writing',
  writingSavedWaitBody: 'Your texts are saved. Nothing shows right or wrong now. You see your level when all four skills are done.',
  writingSavedAllDoneBody: 'Your texts are saved. Nothing shows right or wrong now. Your level is ready.',

  // Speaking runner
  checkingMicrophone: 'Checking microphone…',
  micNeededTitle: 'Microphone needed for speaking',
  micNeededBody: 'Speaking needs a working microphone so the app can hear your answers. Reading, Listening, and Writing still work.',
  checkMicAgain: 'Check microphone again',
  speakingTestSubtitle: 'Sound and recording test',
  speakingMicTestTitle: 'Sound and recording test',
  speakingMicTestBodyPlaying: 'Listen to the test clip, then say a few words to check your microphone.',
  speakingTestStatusPlaying: 'Playing test audio…',
  speakingMicTestBodyListening: 'Say a few words in any language. The app checks that your microphone hears you.',
  speakingMicTestBodyHeard: 'The app heard your voice. If everything is clear, start.',
  speakingMicTestBodyNothing: 'Nothing was heard yet. Check your microphone and try recording again.',
  speakingTestStatusListening: 'Listening…',
  speakingTestStatusHeard: 'The app heard you.',
  speakingTestStatusNothing: 'Nothing heard yet. Try again.',
  notScored: 'Not scored.',
  speakingTestBullets: [
    'You hear each question. Some can be heard once more.',
    'The app records every answer and shows the time left.',
    'You can end a recording early with Finish.',
  ],
  finishRecording: 'Finish recording',
  startSpeaking: 'Start speaking',
  recordTestAgain: 'Record the test again',
  startRecording: 'Start recording',
  listenToQuestion: 'Listen to the question',
  endOfQuestion: 'End of question',
  spokenNotWrittenHelp: 'The question is spoken, not written.',
  answerOrHearOnceMore: 'Answer now, or hear it once more.',
  heardTwiceAnswerReady: 'You heard it twice. Answer when you are ready.',
  answerNow: 'Answer now',
  hearOnceMore: 'Hear it once more',
  heardTwice: 'Heard twice',
  recordingYourAnswer: 'Recording your answer',
  timeRemainingShort: (seconds: number) => {
    const safe = Math.max(0, Math.ceil(seconds));
    return `${String(Math.floor(safe / 60))}:${String(safe % 60).padStart(2, '0')} left`;
  },
  nothingHeardTryAgain: 'Nothing heard yet. Try speaking again.',
  trySpeakingAgain: 'Try speaking again',
  finishAnswer: 'Finish',
  answerQuestionNumber: (n: number) => `Answer question ${String(n)}.`,
  speakingSavedWaitBody: 'Your answers are saved. Nothing shows right or wrong now. You see your level when all four skills are done.',
  speakingSavedAllDoneBody: 'Your answers are saved. Nothing shows right or wrong now. Your level is ready.',
  continueSpeaking: 'Continue',

  // Result screen
  yourLevel: 'Your level',
  whereYouStart: 'Where you start',
  whereYouAre: 'Where you are',
  whyLabel: 'Why',
  yourFourSkills: 'Your four skills',
  fourSkillsSubtitle: 'Each skill has its own level on the European scale (CEFR), out of 250 points.',
  notFinishedYet: 'Not finished yet',
  pointsOfMax: (points: number) => `${String(Math.round(points))} of 250 points`,
  upFrom: (level: string) => `Up from ${level}`,
  keptAfterLower: (thisLevel: string, points: number, keptLevel: string) =>
    `This time: ${thisLevel}, ${String(Math.round(points))} points. You keep your ${keptLevel} from before.`,
  notRetakenKept: (level: string) => `Not taken again. You keep ${level}.`,
  partialSkillsNotice: (done: number) =>
    `${String(done)} of 4 skills finished. Finish all four skills to see where you start.`,
  takeASkillAgain: 'Take a skill again',
  startInStage: (code: string) => `Start in ${code}`,
  keepLearning: 'Keep learning',
  backToSkills: 'Back to skills',
  stageTitle: (stage: CheckLevel) => stage === 'c1' || stage === 'c2' ? 'The C1/C2 stage' : `The ${stage.toUpperCase()} stage`,
  stageLifeLine: (stage: CheckLevel): string => ({
    belowA1: 'You are a kid, living with Mamá.', a1: 'You are a kid, living with Mamá.',
    a2: 'You grow up and move into your own place.', b1: 'You get a job.',
    b2: 'A promotion, a wedding and a home.', c1: 'You live your whole life in the language.',
    c2: 'You live your whole life in the language.',
  })[stage],
  knownWordsNote: 'Some words start as known by ear based on your listening result. They’ll come back for a listening check.',
  resultIntro: (input: {
    readonly doneCount: number; readonly isRetake: boolean; readonly retakenCount: number; readonly improvedCount: number;
    readonly lowest: CheckLevel | undefined; readonly highest: CheckLevel | undefined;
    readonly readingRank: number | undefined; readonly speakingRank: number | undefined;
  }): string => {
    if (input.doneCount < 4) {
      return `${String(input.doneCount)} of 4 skills finished. Each skill has its own level on the European scale (CEFR).`;
    }
    if (input.isRetake) {
      const label = `${numberWord(input.retakenCount)} ${skillWord(input.retakenCount)}`;
      if (input.improvedCount === 0) return `You took ${label} again. Nothing went down.`;
      return `You took ${label} again. ${numberWord(input.improvedCount, true)} went up. Nothing went down.`;
    }
    if (input.highest === 'belowA1') return 'You are at the very beginning. That is a fine place to start.';
    if (input.lowest !== undefined && input.lowest === input.highest) return 'You are at the same level in all four skills.';
    if (input.readingRank !== undefined && input.speakingRank !== undefined && input.readingRank > input.speakingRank) {
      return 'You read more than you can say yet. That is common.';
    }
    return 'Your four skills are at different levels. That is common.';
  },
  resultWhy: (input: {
    readonly lowest: CheckLevel; readonly highest: CheckLevel; readonly skillsAtLowest: readonly CheckSkill[];
    readonly isRetake: boolean; readonly stageChanged: boolean;
  }): string => {
    const low = levelName(input.lowest);
    if (input.lowest === 'belowA1') return 'Not every skill is at A1 yet, so you start at the first stage.';
    if (input.isRetake && !input.stageChanged) {
      const only = input.skillsAtLowest.length === 1 && input.skillsAtLowest[0] !== undefined
        ? `, because ${skillNames[input.skillsAtLowest[0]].toLowerCase()} is at ${low}` : '';
      return `${low} is still the highest level you have in all four skills${only}. Your stage does not change.`;
    }
    if (input.lowest === input.highest) return `All four skills reached ${low}. You start in the stage after it.`;
    return `${low} is the highest level you reached in all four skills. You start in the stage after it.`;
  },
  // Shown only when the study store cannot save.
  storageError: 'Some answers could not be saved. Keep this screen open and try again.',
} as const;

export const examCopy = {
  title: (code: string) => `${code} exam`,
  notReady: (code: string) => `The ${code} exam is not ready for this course yet.`,
  backToExamPage: 'Back to the exam page',
  finishPaper: 'Finish paper',
  nextTask: 'Next task',
  number: (n: number) => Number.isInteger(n) ? String(n) : n.toFixed(1),

  nowChip: (code: string) => `Now · ${code}`,
  opensChip: (code: string) => `Opens · ${code}`,
  lifeLine: (stage: CheckLevel, next = false): string | null => {
    if (stage === 'a1') return next ? 'Your own place' : 'A kid, with Mamá';
    if (stage === 'a2') return next ? 'A job' : 'Your own place';
    if (stage === 'b1') return next ? 'Promotion, wedding, home' : 'A job';
    return null;
  },
  headline: (stage: CheckLevel): string => {
    if (stage === 'a1') return 'Pass it and move into your own place.';
    if (stage === 'a2') return 'Pass it and start your job.';
    if (stage === 'b1') return 'Pass it and go on to a promotion, a wedding and a home.';
    const next = nextStageCode(stage);
    return next === null ? 'Pass it to finish this stage.' : `Pass it and open ${next}.`;
  },
  papersLabel: (papers: number, points: number) => `${countName(papers)} papers · ${String(points)} points each`,
  groupTitle: (n: number, points: number) => `Group ${String(n)} · ${String(points)} points`,
  tasksAndQuestions: (tasks: number, questions: number) => `${plural(tasks, 'task')} · ${plural(questions, 'question')}`,
  tasksOnly: (tasks: number) => plural(tasks, 'task'),
  minutes: (n: number) => `${String(n)} min`,
  plusToPrepare: (n: number) => `+ ${String(n)} to prepare`,
  finished: 'Finished',
  timeIsUpShort: 'Time is up',
  minutesLeft: (n: number) => `${String(n)} min left`,
  passRule: (pass: number, max: number) => `To pass, you need ${String(pass)} of the ${String(max)} points in each group, ` +
    'in the same sitting. A strong group does not make up for a weak one.',
  restLine: 'You can rest between papers. Once a paper starts, its clock does not stop.',
  startPaper: (name: string) => `Start: ${name}`,
  continuePaper: (name: string) => `Continue: ${name}`,
  notOpenYet: 'Not open yet',
  retakeIn: (days: number) => days <= 1 ? 'You can take it again tomorrow.' : `You can take it again in ${String(days)} days.`,
  seeLastResult: 'See your last result',
  seeYourResult: 'See your result',
  orderLine: (names: readonly string[]) => `Order: ${names.join(', ')}.`,

  skillUpper: (stage: CheckLevel, name: string) => `${stage.toUpperCase()} EXAM · ${name.toUpperCase()}`,
  exampleLabel: 'Example · already answered · not scored',
  exampleLetter: (letter: string) => `${letter} is used in the example.`,
  pictureLabel: (letter: string) => `Picture ${letter}`,
  pictureNotLoaded: 'Picture not loaded',
  nextTaskTitle: 'Go to the next task?',
  cantReturnToTask: (answered: number, total: number) =>
    `You answered ${String(answered)} of ${String(total)}. You can't come back to this task.`,
  finishTitle: (name: string) => `Finish ${name}?`,
  finishBody: (answered: number, total: number) =>
    `You answered ${String(answered)} of ${String(total)}. You can't change your answers after this.`,
  leaveTitle: 'Leave the exam?',
  leaveBody: "Your answers are kept, but this paper's clock keeps running. When it ends, the paper ends with what you answered.",
  leave: 'Leave',
  wordCount: (n: number) => n === 1 ? '1 word' : `${String(n)} words`,
  wordRange: (low: number, high: number) => low === high ? `${String(low)} words` : `${String(low)} to ${String(high)} words`,

  micNeededTitle: 'Microphone needed',
  micNeededBody: 'Speaking needs a working microphone. Your other three papers are kept.',
  prepareTitle: (numbers: readonly number[]) => {
    const list = taskList(numbers);
    return list === '' ? 'Prepare' : `Prepare ${list}`;
  },
  prepIntro: (minutes: number, prepared: readonly number[], not: readonly number[]) => {
    const base = `You have ${String(minutes)} minutes to prepare ${taskList(prepared)}. You can take notes.`;
    if (not.length === 0) return base;
    const list = taskList(not);
    return `${base} ${list.charAt(0).toUpperCase()}${list.slice(1)} is not prepared.`;
  },
  taskUpTo: (task: number, minutes: number) => `Task ${String(task)} · up to ${String(minutes)} min`,
  yourNotes: 'Your notes',
  chooseFirst: (count: number, task: number) => `Choose ${countName(count).toLowerCase()} options for task ${String(task)} first.`,
  listeningToYou: 'Listening to you',
  examinerSpeaking: 'The examiner is speaking',
  elapsedOf: (elapsed: string, limit: string) => `${elapsed} · up to ${limit}`,
  nothingHeardYet: 'Nothing heard yet. Keep talking.',
  recordingDidNotPlay: "The recording didn't play, so read the questions here.",
  questionsAreHeard: 'The questions are only heard. There is nothing to read.',

  paperFinished: (name: string) => `${name} is finished.`,
  timeIsUp: 'Time is up.',
  timeIsUpBody: (minutes: number, name: string) => `The ${String(minutes)} minutes for ${name} are over. What you answered counts.`,
  answeredQuestions: (answered: number, total: number) => `You answered ${String(answered)} of ${String(total)} questions.`,
  nothingShowsYet: 'Nothing shows right or wrong until the whole exam is finished.',
  nextPaper: (name: string) => `Next paper: ${name}`,
  restAndGoOn: 'Rest, and go on later',

  passedLabel: (code: string) => `${code} exam · passed`,
  youPassed: (code: string) => `You passed the ${code} exam.`,
  openedLine: (stage: CheckLevel): string => {
    const next = nextStageCode(stage);
    const what = stage === 'a1' ? ' Time to move into your own place.' : stage === 'a2' ? ' Time to start your job.'
      : stage === 'b1' ? ' Time to go on to a promotion, a wedding and a home.' : '';
    return next === null ? 'Well done.' : `${next} is open.${what}`;
  },
  startStage: (code: string) => `Start ${code}`,
  seeYourPoints: 'See your points',
  yourPoints: 'Your points',
  bothPassed: (line: number) => `Both groups are at ${String(line)} or more, so you passed.`,
  notYet: 'Not yet',
  groupSkills: (a: string, b: string) => `${a} + ${b}`,
  groupLabel: (n: number, skills: string) => `Group ${String(n)} · ${skills}`,
  shortLead: (group: string, points: number, max: number, line: number, short: number) =>
    `${group} got ${examNumber(points)} of ${String(max)}. The line is ${String(line)}, so you are ` +
    `${examNumber(short)} ${short === 1 ? 'point' : 'points'} short.`,
  otherPassed: (group: string) => `${group} passed, but both groups must pass in the same sitting.`,
  sumOf: (points: string, max: number) => `${points} of ${String(max)}`,
  theLineIs: (line: number) => `the line is ${String(line)}`,
  passedOver: (n: string) => `Passed, ${n} over`,
  passedOnTheLine: 'Passed, right on the line',
  pointsUnder: (n: number) => `${examNumber(n)} ${n === 1 ? 'point' : 'points'} under`,
  practiseTitle: 'Practise before you try again',
  practiseLabel: (name: string, points: number, max: number) => `${name}: ${examNumber(points)} of ${String(max)}`,
  practiseLine: (skill: CheckSkill): string => ({
    reading: 'Read stories and books in the Library', listening: 'Listen to stories and videos in the Library',
    writing: 'Build sentences in Repaso', speaking: 'Talk out loud in Speak',
  })[skill],
  retakeLine: (retakeAtMs: number | null, nowMs: number) => retakeAtMs === null || nowMs >= retakeAtMs
    ? 'You can take it again now.'
    : examCopy.retakeIn(Math.ceil((retakeAtMs - nowMs) / 86400000)),
  ofMax: (max: number) => `of ${String(max)}`,
};

function examNumber(n: number): string {
  return Number.isInteger(n) ? String(n) : n.toFixed(1);
}
function taskList(numbers: readonly number[]): string {
  if (numbers.length === 0) return '';
  if (numbers.length === 1) return `task ${String(numbers[0])}`;
  return `tasks ${numbers.slice(0, -1).join(', ')} and ${String(numbers[numbers.length - 1])}`;
}

export function timeText(ms: number): string {
  const seconds = Math.ceil(Math.max(0, ms) / 1000);
  return `${String(Math.floor(seconds / 60))}:${String(seconds % 60).padStart(2, '0')}`;
}

const accentKeys: Readonly<Record<string, readonly string[]>> = {
  es: ['á', 'é', 'í', 'ó', 'ú', 'ü', 'ñ', '¿', '¡'],
  fr: ['é', 'è', 'ê', 'ë', 'à', 'â', 'ç', 'ù', 'û', 'ô', 'î', 'ï', 'œ'],
};
export function accents(language: string): readonly string[] {
  return accentKeys[language.toLowerCase().split(/[-_]/u)[0] ?? ''] ?? [];
}
