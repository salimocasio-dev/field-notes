import {
  type CourseCatalog,
  type ProgressStore,
  addAddedWord,
  addedWordKey,
  isAddedWord,
  makeAddedWord,
  supportsAddedWords,
} from "@coqui/contracts";
import { type RepasoServing, type RepasoWord, repasoServing } from "./contracts.ts";
import type { ReaderParagraph } from "./reading.ts";

export type ReaderKeepState = "notKept" | "inRepaso" | "inRepasoToday";

const SENTENCE_BOUNDARY_RE = /([.!?؟…][\p{Pe}\p{Pf}"'»”’]*)\s+/gu;
const SENTENCE_OPENING_PREFIX_RE = /^[\s¿¡\p{Ps}\p{Pi}"'«“‘(]*$/u;

export interface ExtractedReaderSentence {
  readonly sentence: string;
  readonly opensSentence: boolean;
}

export function extractReaderSentence(
  paragraph: ReaderParagraph,
  charOffset: number,
): ExtractedReaderSentence {
  const ranges = paragraph.sentenceRanges;
  if (ranges.length === 0) {
    return { sentence: "", opensSentence: true };
  }

  let chosen = ranges[0];
  let matched = false;
  for (const r of ranges) {
    if (charOffset >= r.start && charOffset < r.end) {
      chosen = r;
      matched = true;
      break;
    }
  }
  if (!matched) {
    let bestDistance = 1 << 30;
    for (const r of ranges) {
      const distance =
        charOffset < r.start
          ? r.start - charOffset
          : charOffset > r.end
            ? charOffset - r.end
            : 0;
      if (distance < bestDistance) {
        bestDistance = distance;
        chosen = r;
      }
    }
  }

  if (chosen === undefined) {
    return { sentence: "", opensSentence: true };
  }

  const rawText = chosen.sentence.text;
  if (rawText.trim().length === 0) {
    return { sentence: "", opensSentence: true };
  }

  const localOffset = Math.max(0, Math.min(rawText.length, charOffset - chosen.start));
  const spans: { readonly start: number; readonly end: number; readonly nextStart: number }[] = [];
  let cursor = 0;
  SENTENCE_BOUNDARY_RE.lastIndex = 0;
  for (const match of rawText.matchAll(SENTENCE_BOUNDARY_RE)) {
    const group1 = match[1] ?? "";
    const end = match.index + group1.length;
    const nextStart = match.index + match[0].length;
    spans.push({ start: cursor, end, nextStart });
    cursor = nextStart;
  }
  spans.push({ start: cursor, end: rawText.length, nextStart: rawText.length });

  let target = spans[spans.length - 1];
  for (const span of spans) {
    if (localOffset >= span.start && localOffset < span.nextStart) {
      target = span;
      break;
    }
  }
  if (target === undefined) {
    return { sentence: "", opensSentence: true };
  }

  const slice = rawText.slice(target.start, target.end);
  const trimmed = slice.trim();
  const leadingTrim = slice.indexOf(trimmed);
  const contentStart = leadingTrim >= 0 ? target.start + leadingTrim : target.start;
  const prefixEnd = Math.max(contentStart, Math.min(target.end, localOffset));
  const before = rawText.slice(contentStart, prefixEnd);

  return {
    sentence: trimmed,
    opensSentence: SENTENCE_OPENING_PREFIX_RE.test(before),
  };
}

function filled(text: string | null | undefined): string | null {
  const trimmed = text?.trim() ?? "";
  return trimmed.length === 0 ? null : trimmed;
}

function withoutSentenceCapital(word: string): string {
  if (word.length === 0) return word;
  const firstCode = word.codePointAt(0);
  if (firstCode === undefined) return word;
  const firstLen = firstCode > 0xffff ? 2 : 1;
  const rest = word.slice(firstLen);
  if (rest !== rest.toLowerCase()) return word;
  return `${word.slice(0, firstLen).toLowerCase()}${rest}`;
}

export interface KeepWordInput {
  readonly word: string;
  readonly meaning?: string | null | undefined;
  readonly sentence: string | null;
  readonly opensSentence: boolean;
  readonly sourceTitle?: string | null | undefined;
  readonly typedMeaning?: string | null | undefined;
}

export class ReaderWordKeeper {
  constructor(
    private readonly progress: ProgressStore,
    private readonly course: CourseCatalog,
    private readonly nowMs: () => number,
  ) {}

  get canKeep(): boolean {
    return supportsAddedWords(this.progress);
  }

  stateOf(word: string): ReaderKeepState {
    const serving = repasoServing(this.course, this.progress);
    if (!isAddedWord(this.progress, word) && !this.reviews(serving, word)) {
      return "notKept";
    }
    const now = this.nowMs();
    const today =
      serving !== null
        ? serving.isDueToday(word, now)
        : this.progress
            .due("ear", now)
            .some((w) => addedWordKey(w) === addedWordKey(word));
    return today ? "inRepasoToday" : "inRepaso";
  }

  private reviews(serving: RepasoServing | null, word: string): boolean {
    const cw = serving?.courseWord(word) ?? null;
    if (serving === null || cw === null) return false;
    const record = this.progress.word(cw.word);
    return record !== null && record.ear.etapa > 0 && serving.canServe(word);
  }

  needsMeaning(word: string, meaning?: string | null): boolean {
    return this.knownMeaning(meaning, this.courseWord(word)) === null;
  }

  keep(input: KeepWordInput): boolean {
    if (
      input.word.trim().length === 0 ||
      !this.canKeep ||
      this.stateOf(input.word) !== "notKept"
    ) {
      return false;
    }
    const cw = this.courseWord(input.word);
    const resolvedMeaning =
      this.knownMeaning(input.meaning, cw) ?? filled(input.typedMeaning);
    if (resolvedMeaning === null) return false;

    addAddedWord(
      this.progress,
      makeAddedWord({
        word:
          cw?.word ??
          (input.opensSentence ? withoutSentenceCapital(input.word) : input.word),
        meaning: resolvedMeaning,
        sentence: input.sentence,
        source: "text",
        sourceTitle: input.sourceTitle ?? null,
        addedAt: this.nowMs(),
      }),
    );
    return true;
  }

  private courseWord(word: string): RepasoWord | null {
    return repasoServing(this.course, this.progress)?.courseWord(word) ?? null;
  }

  private knownMeaning(
    meaning: string | null | undefined,
    cw: RepasoWord | null,
  ): string | null {
    return filled(cw?.meaning) ?? filled(meaning);
  }
}
