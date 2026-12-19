import type { ReviewItem } from './items';

export const wording = {
  title: 'Review',
  unavailable: 'Review is unavailable right now.',
  close: 'Close review',
  preparing: 'Getting review ready…',
  start: 'Start review',
  nothingYet: 'Nothing to review yet',
  nothingYetSub: 'Play in the Town, or add a word of your own. Your words show up here.',
  nothingToReview: 'Nothing to review yet.',
  nothingToReviewSub: 'Play in the Town to meet your first words.',
  practice: 'No words are due today. This is extra practice.',
  hint: 'Listen, then answer.',
  alternateHint: 'Listen, then answer. Each word comes back in a new sentence.',
  added: 'You added this',
  inThisReview: 'IN THIS REVIEW',
  listening: 'Listening…',
  sayTargetWord: 'Word to say',
  touchHere: 'Touch here',
  incorrect: 'Incorrect',
  correct: 'Correct',
  done: 'Done',
  next: 'Next',
  cantSpeak: "Can't speak now",
  nothingHeard: 'Nothing heard',
  tryAgain: 'Try again',
  replay: 'Replay prompt',
  playing: 'Playing prompt',
  progress: 'Review progress',
  mute: 'Mute sound',
  unmute: 'Unmute sound',
  addWord: 'Add a word',
  addWordNote: 'A word you add goes straight into Repaso and comes back today.',
  comingBack: 'Coming back soon',
  comingBackSub: "You'll see these again soon",
  missed: 'Missed',
  right: 'Right',
  gotItFirst: 'Got it the first time',
  movingUpSub: "You'll see these less often",
} as const;

const instructions: Record<ReviewItem['kind'], string> = {
  cual: 'Listen. Touch the picture that fits.',
  hear: 'Listen. Touch the word you heard.',
  meaning: 'Listen. Touch what it means.',
  build: "Listen. Touch the words in the order you hear. Two don't belong.",
  match: 'Touch a sound, then its word.',
  where: 'Listen. Touch the picture that fits.',
  say: 'Listen. Say the sentence back.',
};
const sayWordInstruction = 'Listen. Say the word back.';

/** Every line the instruction row can show: the row is as high as the tallest, so nothing under it moves. */
export const allInstructions: readonly string[] = [...new Set([...Object.values(instructions), sayWordInstruction])];

export function backToWords(tabName: string): string {
  return `Back to ${tabName}`;
}

export function andMore(count: number): string {
  return `and ${String(count)} more word${count === 1 ? '' : 's'}`;
}

export function moreDue(total: number, cap: number): string {
  return `${String(total)} words are due today. One review takes up to ${String(cap)}.`;
}

export function inARow(count: number): string {
  return `${String(count)} in a row`;
}

export function heardLine(what: string): string {
  return `Heard: ${what}`;
}

export function instruction(item: ReviewItem): string {
  return item.kind === 'say' && item.wordAlone ? sayWordInstruction : instructions[item.kind];
}

export function sessionMeta(count: number, minutes: number, practice: boolean): string {
  const base = `${String(count)} ${count === 1 ? 'word' : 'words'} · about ${String(minutes)} min`;
  return practice ? `Extra practice · ${base}` : base;
}

export function wordsRight(count: number, total: number): string {
  return `${String(count)} of ${String(total)} words right the first time`;
}

export function whenBack(days: number): string {
  if (days <= 0) return 'later today';
  if (days === 1) return 'tomorrow';
  if (days < 14) return `in ${String(days)} days`;
  return `in ${String(Math.round(days / 7))} weeks`;
}

export function missedSubtitle(days: readonly (number | null)[], practice: boolean): string {
  if (days.some((day) => day === null)) return practice ? '' : wording.comingBackSub;
  const labels = [...new Set(days.flatMap((day) => day === null ? [] : [day]).sort((a, b) => a - b).map(whenBack))];
  const when = new Intl.ListFormat('en').format(labels);
  return `You'll see ${days.length === 1 ? 'this' : 'these'} again ${when}`;
}
