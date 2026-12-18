import { normalizeForLanguage, SPANISH, type Language } from '@coqui/contracts';

const DART_SPACE = /[\s\u0085]/;

/** Dart `String.trim` matching `@coqui/contracts` `text.ts`. */
export function dartTrim(value: string): string {
  let start = 0;
  let end = value.length;
  while (start < end && DART_SPACE.test(value.charAt(start))) start += 1;
  while (end > start && DART_SPACE.test(value.charAt(end - 1))) end -= 1;
  return value.slice(start, end);
}

/**
 * Does the normalised `text` hold `word` (or phrase) on word boundaries?
 * `text` is already normalized (one space each side); `word` is normalized here.
 */
export function dice(text: string, word: string, language: Language = SPANISH): boolean {
  const normalizedWord = normalizeForLanguage(language, word);
  return dartTrim(normalizedWord) !== '' && text.includes(normalizedWord);
}

/** A goodbye, from either side: `text` holds one of `goodbyeWords`. */
export function isGoodbye(
  text: string,
  goodbyeWords: Iterable<string>,
  language: Language = SPANISH,
): boolean {
  const normalized = normalizeForLanguage(language, text);
  for (const word of goodbyeWords) {
    if (dice(normalized, word, language)) return true;
  }
  return false;
}

/** Call seconds as `mm:ss` (`call_text.dart`: `mmss`). */
export function mmss(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const mins = String(Math.floor(s / 60)).padStart(2, '0');
  const secs = String(s % 60).padStart(2, '0');
  return `${mins}:${secs}`;
}

/** English call labels and internal protocol tokens (`call_text.dart`: `CallTexts`). */
export const CALL_TEXTS = Object.freeze({
  startCall: 'Start call',
  callAgain: 'Call again',
  closeCall: 'Close call',
  calling: 'Calling…',
  yourTurn: 'Your turn',
  oneMoment: 'One moment',
  help: 'Help',
  done: 'Call done',
  micOff: 'The microphone is off. Allow it in your browser to call.',
  notStarted: 'The call did not start. Check your connection and try again.',
  handshakeTimedOut: 'The call took too long to connect. Check your connection and try again.',
  noCallWords: 'This call has no words ready yet.',
  libraryFailed: 'The voice part did not load. Check your connection and try again.',
  helpNoteFor: (partnerName: string): string => `${partnerName} will say it again, slowly.`,
  callsLaterFor: (partnerName: string): string => `Calls with ${partnerName} open later.`,
  callPartner: (partnerName: string): string => `Call ${partnerName}`,
  /** Protocol token sent to the partner when the learner taps Help (not learner text). */
  sendHelp: '(ayuda)',
  /** Protocol token sent to the partner to end the call (not learner text). */
  sendEnd: '(fin)',
  durationLine: (minutes: number): string => `About ${String(minutes)} min`,
  summary: (minutes: number, words: number): string =>
    `${String(minutes)} min · ${String(words)} word${words === 1 ? '' : 's'} said`,
  chip: (word: string): string => word.replace(/[<>&]/g, ''),
} as const);
