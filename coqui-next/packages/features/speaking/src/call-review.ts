import {
  makeCallBrief,
  SPANISH,
  type CallBrief,
  type CourseCatalog,
  type Language,
  type ProgressStore,
} from '@coqui/contracts';
import type { CallPlan } from './call-plan.ts';
import { DANNY_RATE_LIMITS } from './call-policy.ts';
import { getRepasoVocabularySource, ReplyFit } from './reply-fit.ts';

/** Grades due ear words heard during a call (`call_review.dart`: `CallReview`). */
export class CallReview {
  readonly #progress: ProgressStore;
  readonly #fit: ReplyFit;
  readonly #graded = new Set<string>();
  readonly #helped = new Set<string>();
  #line = '';

  constructor(progress: ProgressStore, course: CourseCatalog, due: Iterable<string>) {
    this.#progress = progress;
    this.#fit = new ReplyFit(course, due);
  }

  get helped(): readonly string[] {
    return [...this.#helped];
  }

  prompt(line: string): void {
    this.#line = line;
  }

  answer(options: { readonly help: boolean; readonly reply?: string }): void {
    const words = options.help
      ? this.#fit.heard(this.#line)
      : this.#fit.answeredWords(this.#line, options.reply ?? '');
    this.#line = '';
    for (const word of words) {
      if (this.#graded.has(word)) continue;
      this.#graded.add(word);
      if (options.help) this.#helped.add(word);
      this.#progress.answer(word, 'ear', { ok: !options.help });
    }
  }
}

export interface CallVocabulary {
  readonly open: readonly string[];
  readonly heard: readonly string[];
  readonly review: readonly string[];
}

/**
 * Selects canonical open/heard word lists (capped at 80) and the due review preview
 * (`call_review.dart`: `callVocabulary`).
 */
export function callVocabulary(
  course: CourseCatalog,
  plan: CallPlan,
  placeWords: readonly string[],
): CallVocabulary {
  const repaso = getRepasoVocabularySource(course);
  const placeSet = new Set(placeWords);
  const canonical = (word: string): boolean =>
    placeSet.has(word) || (repaso?.hasWord(word) ?? false);

  const heard = new Set<string>();
  for (const word of plan.ear) {
    if (!plan.mouth.has(word) && canonical(word)) {
      heard.add(word);
    }
  }

  const open = new Set<string>();
  for (const word of plan.mouth) {
    if (canonical(word)) open.add(word);
  }
  for (const word of placeWords) {
    if (plan.speaking.has(word) && !heard.has(word)) {
      open.add(word);
    }
  }

  if (open.size === 0 && heard.size === 0) {
    for (const word of placeWords) open.add(word);
  }

  const spoken = [...open].slice(0, DANNY_RATE_LIMITS.maxWordsPerList);
  const listening = [...heard].slice(0, DANNY_RATE_LIMITS.maxWordsPerList);
  const sent = new Set<string>([...spoken, ...listening]);

  return {
    open: spoken,
    heard: listening,
    review: plan.review.filter((word) => sent.has(word)),
  };
}

/**
 * Shapes the partner job prompt for a call (`call_review.dart`: `conversationBrief`).
 */
export function conversationBrief(source: CallBrief, language: Language): CallBrief {
  const greeting =
    language.code === SPANISH.code && source.placeId === 'casa' && source.isMain;
  const task = greeting
    ? 'Greet your partner, ask how they are and offer a drink.'
    : source.job;
  return makeCallBrief({
    id: source.id,
    placeId: source.placeId,
    agentId: source.agentId,
    title: source.title,
    jobEn: source.jobEn,
    photo: source.photo,
    isMain: source.isMain,
    minutes: source.minutes,
    opening: source.opening,
    job:
      `${task} Start with the first review words. Use listening words in questions. ` +
      'Repeat slowly after silence. Continue until the learner says goodbye or the end signal arrives.',
  });
}
