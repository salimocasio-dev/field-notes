import type { Language } from '@coqui/contracts';
import type { RepasoGame } from './repaso-serving.ts';

export const COQUI_LABELS = {
  appName: 'Coquí',
  library: 'Biblioteca',
  words: 'Palabras',
  map: 'Mapa',
  speak: 'Hablar',
  me: 'Yo',
  reviewTitle: '¿Cuál?',
  repasoMeaningTitle: '¿Qué significa?',
  repasoHearTitle: '¿Qué oyes?',
  repasoMatchTitle: 'Parejas',
  repasoSayTitle: 'Dilo',
  repasoBuildTitle: 'Arma la frase',
  review: 'Repaso',
} as const;

export const WORDS_WORDING = {
  screenTitle: COQUI_LABELS.words,
  screenTitleFor(lang: Language): string {
    return lang.tabNames.words || WORDS_WORDING.screenTitle;
  },
  addPillLabel: '+ Add a word',
  addSheetTitle: 'Add a word',

  wordFieldLabel(language: string): string {
    return `A word in ${language}`;
  },
  addToReview: `Add to ${COQUI_LABELS.review}`,
  addEmptyNote: `It goes straight into ${COQUI_LABELS.review} and comes back today.`,
  tagInCourse: 'In the course',
  tagNotInCourse: 'Not in the course',
  tagAlready: 'Already in your words',
  unknownNote: 'It goes in with no picture.',
  meaningLabel: 'Meaning (you can change it)',
  meaningHint: 'Type what it means',
  meaningDictionaryNote: 'From the dictionary. If it is wrong or missing, type your own.',
  needMeaning: 'It needs a meaning first.',
  nothingTwice: 'Nothing is added twice.',
  hearWord: 'Hear the word',
  stopWord: 'Stop the word',
  phoneVoice: "Phone's voice",
  hearWordPhoneVoice: "Hear the word in the phone's voice",
  seeWord(word: string): string {
    return `See ${word}`;
  },
  useTyped(typed: string): string {
    return `Use "${typed}" instead`;
  },
  courseBrings(options: {
    readonly meaning: boolean;
    readonly picture: boolean;
    readonly sound: boolean;
  }): string | null {
    const parts: string[] = [];
    if (options.meaning) parts.push('meaning');
    if (options.picture) parts.push('picture');
    if (options.sound) parts.push('sound');
    if (parts.length === 0) return null;
    const first = parts[0] ?? '';
    const last = parts[parts.length - 1] ?? '';
    const what =
      parts.length === 1 ? first : `${parts.slice(0, parts.length - 1).join(', ')} and ${last}`;
    const capitalized = `${what.charAt(0).toUpperCase()}${what.slice(1)}`;
    return `${capitalized} ${parts.length === 1 ? 'comes' : 'come'} from the course.`;
  },

  noticeInReviewTail: ` is in ${COQUI_LABELS.review}. It comes back today.`,
  noticeInWordsTail: ' is in your words.',
  noticeStoryTail: ' It comes back in the Town.',

  addedByYou: 'added by you',
  addedByYouDue(when: string): string {
    return `${WORDS_WORDING.addedByYou} · ${when}`;
  },

  dueTodaySingular: 'word comes\nback today',
  dueTodayPlural: 'words come\nback today',
  dueTodayLabel(count: number): string {
    return count === 1 ? WORDS_WORDING.dueTodaySingular : WORDS_WORDING.dueTodayPlural;
  },
  dueCardSemanticLabel(count: number): string {
    return `${String(count)} ${WORDS_WORDING.dueTodayLabel(count).replaceAll('\n', ' ')}, ${WORDS_WORDING.startReview}`;
  },
  speakingDueCardSemanticLabel(count: number): string {
    return `${String(count)} ${WORDS_WORDING.dueTodayLabel(count).replaceAll('\n', ' ')}, ${WORDS_WORDING.practiceSpeaking}`;
  },
  readingDueCardSemanticLabel(count: number): string {
    return `${String(count)} ${WORDS_WORDING.dueTodayLabel(count).replaceAll('\n', ' ')}, ${WORDS_WORDING.practiceReading}`;
  },

  chartHeading(totalWords: number): string {
    return totalWords === 1
      ? 'When your 1 word comes back'
      : `When your ${String(totalWords)} words come back`;
  },

  bucketToday: 'Today',
  bucketTomorrow: 'Tomorrow',
  bucketThreeDays: '3 days',
  bucketThisWeek: 'This week',
  bucketLater: 'Later',

  chartSemanticLabel(counts: {
    readonly today: number;
    readonly tomorrow: number;
    readonly threeDays: number;
    readonly thisWeek: number;
    readonly later: number;
  }): string {
    return (
      `Words coming back: ${String(counts.today)} today, ${String(counts.tomorrow)} tomorrow, ` +
      `${String(counts.threeDays)} in 3 days, ${String(counts.thisWeek)} this week, ${String(counts.later)} later`
    );
  },

  skillSwitchSemanticLabel: 'Skill',
  listening: 'Listening',
  speaking: 'Speaking',
  reading: 'Reading',

  stageDotsLegend(max: number): string {
    return `${String(max)} dots: how well you know it (${String(max)} = good).`;
  },
  stageBarLegend(max: number): string {
    return `Bar fills in ${String(max)} steps as you learn it (${String(max)} = good).`;
  },

  emptyListening: 'Play in the Town. Your words show up here.',
  emptySpeaking: 'Words you say in the Town and in calls show up here.',
  emptyReading: 'Words you read show up here.',

  startReview: 'Start review',
  practiceNow: 'Practice now',
  practiceSpeaking: 'Practice speaking',
  practiceReading: 'Practice reading',
  reviewDone: 'Done for today',
  nothingToReview: 'Nothing to review yet',
  speakingPracticePrompt: `Practice speaking in stories and ${COQUI_LABELS.speak}`,
  readingPracticePrompt: `Practice reading in ${COQUI_LABELS.library}`,
  reviewDoneNext(count: number, when: string): string {
    return `${WORDS_WORDING.reviewDone} · ${String(count)} ${when}`;
  },
  backLaterToday(count: number): string {
    return count === 1 ? '1 word back later today' : `${String(count)} words back later today`;
  },

  good: 'good',
  notSaidYetRow: 'not said yet',
  backToday: 'back today',
  backInStory: 'back in the Town',
  backTomorrow: 'back tomorrow',
  backInDays(days: number): string {
    return `back in ${String(days)} days`;
  },
  backInWeeks(weeks: number): string {
    return `back in ${String(weeks)} weeks`;
  },
  goodDue(when: string): string {
    return `${WORDS_WORDING.good} · ${when}`;
  },

  wordRowSemanticLabel(params: {
    readonly word: string;
    readonly dueLine: string;
    readonly stage: number;
    readonly stageMax: number;
  }): string {
    return params.dueLine === ''
      ? `${params.word}, Stage ${String(params.stage)} of ${String(params.stageMax)}`
      : `${params.word}, ${params.dueLine}, Stage ${String(params.stage)} of ${String(params.stageMax)}`;
  },

  ear: 'Ear',
  mouth: 'Mouth',
  heardIn: 'Heard in',
  comesBackToday: 'Comes back today',
  comesBackTomorrow: 'Comes back tomorrow',
  comesBackInStory: 'Comes back in the Town',
  comesBackInDays(days: number): string {
    return `Comes back in ${String(days)} day${days > 1 ? 's' : ''}`;
  },
  comesBackInWeeks(weeks: number): string {
    return `Comes back in ${String(weeks)} weeks`;
  },
  playLineSemantic(lineText: string): string {
    return `Play: ${lineText}`;
  },
  youAddedThis: 'You added this',
  typedToday: 'Typed in Words, today',
  typedYesterday: 'Typed in Words, yesterday',
  typedDaysAgo(days: number): string {
    return `Typed in Words, ${String(days)} days ago`;
  },
  keptFromVideo(title: string | null): string {
    return title === null ? 'Kept from a video' : `Kept from a video: ${title}`;
  },
  keptFromText(title: string | null): string {
    return title === null ? 'Kept from a text' : `Kept from a text: ${title}`;
  },
  noPictureYet: 'No picture yet',
  noPicture: 'No picture',
  means: 'Means',
  yourMeaning: 'Meaning (you can change it)',
  sheetMeaningNote: 'From the dictionary, or the one you typed.',
  notSaidYet: 'Not said yet',
  stageSemantic(skill: string, stage: number, max: number): string {
    return `${skill}: stage ${String(stage)} of ${String(max)}`;
  },
  itsSentence: 'Its sentence',
  appearsIn: 'Appears in',
  gamesNote:
    'After its first review it behaves like any word: get it and it comes ' +
    'back later, miss it and it comes back soon.',
  gameName(game: RepasoGame): string {
    switch (game) {
      case 'cual':
        return COQUI_LABELS.reviewTitle;
      case 'meaning':
        return COQUI_LABELS.repasoMeaningTitle;
      case 'hear':
        return COQUI_LABELS.repasoHearTitle;
      case 'match':
        return COQUI_LABELS.repasoMatchTitle;
      case 'say':
        return COQUI_LABELS.repasoSayTitle;
      case 'build':
        return COQUI_LABELS.repasoBuildTitle;
    }
  },
  removeFromReview: `Remove from ${COQUI_LABELS.review}`,
  removeQuestionPrefix: 'Remove ',
  removeQuestionSuffix: '?',
  removeQuestion(word: string): string {
    return `${WORDS_WORDING.removeQuestionPrefix}${word}${WORDS_WORDING.removeQuestionSuffix}`;
  },
  removeBodyOwn: `It leaves ${COQUI_LABELS.review} and your counts go down by one.`,
  removeBodyCourse:
    `If a story also taught you this word, it stays in your words. If not, ` +
    `it leaves ${COQUI_LABELS.review}.`,
  keepIt: 'Keep it',
  remove: 'Remove',
} as const;
