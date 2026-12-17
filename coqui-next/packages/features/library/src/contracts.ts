import {
  type CourseCatalog,
  type KeyValueStore,
  type Language,
  type ProgressStore,
  type Subscribable,
  type WebPageFetcher,
  addedWordKey,
  courseLanguage,
  deduplicateAddedWords,
  normalizeForLanguage,
  addedWordsOf,
} from "@coqui/contracts";
import type { DocumentImportWorkerClient } from "./worker/document-import-client.ts";

// ---------------------------------------------------------------------------
// Pending contracts from @coqui/contracts (requested in 1597)
// ---------------------------------------------------------------------------

export type VideoShelfKind = "video" | "playlist";

export interface VideoShelfCard {
  readonly id: string;
  readonly kind: VideoShelfKind;
  readonly title?: string;
  readonly thumbnailVideoId?: string | null;
  readonly openVideoId?: string | null;
  readonly playlistId?: string | null;
  readonly durationSeconds?: number | null;
  readonly watchedSeconds?: number | null;
  readonly totalMinutes?: number | null;
  readonly watchedMinutes?: number | null;
  readonly videoCount?: number | null;
  readonly watchedCount?: number | null;
  readonly cefrLevel?: string | null;
  readonly accent?: string | null;
  readonly suggested?: boolean;
}

export interface VideoShelfData {
  readonly cards: readonly VideoShelfCard[];
  readonly hasSaved: boolean;
}

export interface VideoShelfSource {
  readonly shelf: VideoShelfData;
  readonly changes: Subscribable<void>;
}

const YOUTUBE_VIDEO_ID_RE = /^[A-Za-z0-9_-]{11}$/;

export function isYouTubeVideoId(id: string): boolean {
  return YOUTUBE_VIDEO_ID_RE.test(id);
}

export type RepasoScoring = "cual" | "que_oyes" | "none";

export interface RepasoSentence {
  readonly clip: string;
  readonly story: string;
  readonly text: string;
  readonly tokens: readonly string[];
  readonly forbidden: readonly string[];
  readonly picture?: string | null;
  readonly forHearing: boolean;
  readonly forBuilding: boolean;
}

export interface RepasoPairLine {
  readonly clip: string;
  readonly text: string;
  readonly story?: string | null;
}

export interface RepasoWhere {
  readonly sentence: number;
  readonly others: readonly string[];
}

export interface RepasoSay {
  readonly clip: string;
  readonly story: string;
  readonly text: string;
  readonly forms: readonly string[];
  readonly before: string;
  readonly picture?: string | null;
}

export interface RepasoWord {
  readonly word: string;
  readonly place: string;
  readonly scoring: RepasoScoring;
  readonly solo?: string | null;
  readonly meaning?: string | null;
  readonly apart?: readonly string[];
  readonly meaningApart?: readonly string[];
  readonly pairLines?: readonly RepasoPairLine[];
  readonly sentences?: readonly number[];
  readonly where?: readonly RepasoWhere[];
  readonly say?: readonly RepasoSay[];
}

export interface RepasoData {
  readonly sentences: readonly RepasoSentence[];
  readonly words: readonly RepasoWord[];
  word?(w: string): RepasoWord | null;
}

export interface RepasoCatalog {
  readonly repaso: RepasoData | null;
}

export function supportsRepasoCatalog(
  course: CourseCatalog,
): course is CourseCatalog & RepasoCatalog {
  return typeof course === "object" && "repaso" in course;
}

export function repasoStoryFinished(progress: ProgressStore, id: string): boolean {
  const story = progress.story(id);
  if (story !== null) {
    const presumed = story.presunto !== null && story.presunto !== 0 ? 1 : 0;
    if (story.n > presumed) return true;
  }
  const oidos = progress.raw["oidos"];
  if (oidos !== null && typeof oidos === "object" && !Array.isArray(oidos)) {
    const val: unknown = Reflect.get(oidos, id);
    if (typeof val === "number" && val > 0) return true;
  }
  return false;
}

function sameLocalDate(aMs: number, bMs: number): boolean {
  if (!Number.isFinite(aMs) || !Number.isFinite(bMs)) return false;
  const a = new Date(Math.trunc(aMs));
  const b = new Date(Math.trunc(bMs));
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

function isEarDueLaterToday(
  ear: { etapa: number; due: number; aparcada: number },
  nowMs: number,
): boolean {
  return (
    ear.etapa > 0 &&
    ear.due !== 0 &&
    Number.isFinite(ear.due) &&
    !(ear.aparcada > nowMs) &&
    ear.due > nowMs &&
    sameLocalDate(ear.due, nowMs)
  );
}

export class RepasoServing {
  private readonly courseByExact = new Map<string, RepasoWord>();
  private readonly courseByKey = new Map<string, RepasoWord>();
  private readonly addedByKey = new Map<string, ReturnType<typeof addedWordsOf>[number]>();
  private readonly pairWords = new Set<string>();
  private readonly finishedCache = new Map<string, boolean>();
  private readonly language: Language;

  constructor(
    readonly data: RepasoData,
    readonly progress: ProgressStore,
    pairs: Iterable<{ readonly word: string }>,
    language?: Language,
  ) {
    this.language = language ?? courseLanguage({} as CourseCatalog);
    for (const pair of pairs) {
      this.pairWords.add(pair.word);
    }
    for (const word of data.words) {
      this.courseByExact.set(word.word, word);
      const key = addedWordKey(word.word);
      if (!this.courseByKey.has(key)) {
        this.courseByKey.set(key, word);
      }
    }
    for (const added of deduplicateAddedWords(addedWordsOf(progress))) {
      this.addedByKey.set(addedWordKey(added.word), added);
    }
  }

  courseWord(text: string): RepasoWord | null {
    if (typeof this.data.word === "function") {
      const exact = this.data.word(text);
      if (exact !== null) return exact;
    } else {
      const exact = this.courseByExact.get(text);
      if (exact !== undefined) return exact;
    }
    return this.courseByKey.get(addedWordKey(text)) ?? null;
  }

  finished(story: string | null | undefined): boolean {
    if (story === null || story === undefined) return true;
    const cached = this.finishedCache.get(story);
    if (cached !== undefined) return cached;
    const value = repasoStoryFinished(this.progress, story);
    this.finishedCache.set(story, value);
    return value;
  }

  private tokensOf(text: string): string[] {
    return normalizeForLanguage(this.language, text)
      .trim()
      .split(" ")
      .filter((t) => t.length > 0);
  }

  private metWords(): RepasoWord[] {
    const out: RepasoWord[] = [];
    for (const w of this.data.words) {
      if (
        this.progress.word(w.word) !== null ||
        this.addedByKey.has(addedWordKey(w.word))
      ) {
        out.push(w);
      }
    }
    return out;
  }

  private meaningFairPair(a: RepasoWord, b: RepasoWord): boolean {
    if (a.word === b.word) return false;
    if ((a.apart ?? []).includes(b.word) || (b.apart ?? []).includes(a.word)) return false;
    if (
      (a.meaningApart ?? []).includes(b.word) ||
      (b.meaningApart ?? []).includes(a.word)
    ) {
      return false;
    }
    const ma = a.meaning?.trim().toLowerCase() ?? "";
    const mb = b.meaning?.trim().toLowerCase() ?? "";
    if (ma === "" || mb === "" || ma === mb) return false;
    return true;
  }

  private hasMutuallyFairPair(choices: readonly RepasoWord[]): boolean {
    for (let i = 0; i < choices.length; i += 1) {
      const a = choices[i];
      if (a === undefined) continue;
      for (let j = i + 1; j < choices.length; j += 1) {
        const b = choices[j];
        if (b !== undefined && this.meaningFairPair(a, b)) return true;
      }
    }
    return false;
  }

  private canServeMeaning(w: RepasoWord, met: readonly RepasoWord[], allowAllFallback: boolean): boolean {
    const solo = w.solo?.trim() ?? "";
    if (solo === "") return false;
    const key = w.meaning?.trim().toLowerCase() ?? "";
    if (key === "" || w.word.trim().toLowerCase() === key) return false;
    const fromMet = met.filter((m) => this.meaningFairPair(w, m));
    if (this.hasMutuallyFairPair(fromMet)) return true;
    if (!allowAllFallback) return false;
    const allChoices = this.data.words.filter((m) => this.meaningFairPair(w, m));
    return this.hasMutuallyFairPair(allChoices);
  }

  private hearable(w: RepasoWord, s: RepasoSentence, met: readonly RepasoWord[]): boolean {
    if (!s.forHearing || !this.finished(s.story)) return false;
    const inSentence = new Set<string>([
      ...this.tokensOf(s.text),
      ...s.tokens.flatMap((t) => this.tokensOf(t)),
    ]);
    const banned = new Set<string>([
      w.word,
      ...(w.apart ?? []),
      ...s.forbidden,
      ...s.forbidden.flatMap((x) => this.courseWord(x)?.apart ?? []),
    ]);
    let wrongCount = 0;
    for (const m of met) {
      if (banned.has(m.word)) continue;
      if ((m.apart ?? []).includes(w.word)) continue;
      if (this.tokensOf(m.word).some((t) => inSentence.has(t))) continue;
      wrongCount += 1;
      if (wrongCount >= 2) return true;
    }
    return false;
  }

  canServe(text: string): boolean {
    const cw = this.courseWord(text);
    if (cw !== null) {
      if (
        this.pairWords.has(cw.word) &&
        (cw.pairLines ?? []).some((l) => this.finished(l.story))
      ) {
        return true;
      }
      const met = this.metWords();
      for (const k of cw.sentences ?? []) {
        const sentence = this.data.sentences[k];
        if (sentence !== undefined && this.hearable(cw, sentence, met)) {
          return true;
        }
      }
      const isAdded = this.addedByKey.has(addedWordKey(cw.word));
      return this.canServeMeaning(cw, met, isAdded);
    }
    const aw = this.addedByKey.get(addedWordKey(text));
    if (aw === undefined) return false;
    return true;
  }

  isDueToday(word: string, atMs?: number): boolean {
    if (!this.canServe(word)) return false;
    const targetKey = addedWordKey(word);
    for (const w of this.progress.due("ear", atMs ?? null)) {
      if (addedWordKey(w) === targetKey) return true;
    }
    if (atMs !== undefined) {
      for (const r of this.progress.words) {
        if (addedWordKey(r.w) === targetKey && isEarDueLaterToday(r.ear, atMs)) {
          return true;
        }
      }
    }
    return false;
  }
}

export function repasoServing(
  course: CourseCatalog,
  progress: ProgressStore,
): RepasoServing | null {
  if (!supportsRepasoCatalog(course) || course.repaso === null) return null;
  return new RepasoServing(course.repaso, progress, course.pairs, courseLanguage(course));
}

// ---------------------------------------------------------------------------
// Importer / Share / OCR seams
// ---------------------------------------------------------------------------

export interface PickedImportFile {
  readonly name: string;
  readonly bytes: Uint8Array;
}

export interface ImportFilePicker {
  pick(options: { readonly allowedExtensions: readonly string[] }): Promise<PickedImportFile | null>;
}

export interface ScannedPageReader {
  readPages(
    pdf: Uint8Array,
    pageIndexes: readonly number[],
    onPage?: (done: number, total: number) => void,
  ): Promise<readonly string[]>;
}

export class WebPageBlockedError extends Error {
  override readonly name = "WebPageBlockedError";
  constructor(message = "Blocked by platform cross-origin rules") {
    super(message);
  }
}

export function isWebPageBlockedError(err: unknown): boolean {
  if (err instanceof WebPageBlockedError) return true;
  if (err instanceof Error && err.name === "WebPageBlockedError") return true;
  return false;
}

export type SharedImport =
  | {
      readonly type: "text";
      readonly text: string;
      readonly subject?: string | null;
    }
  | {
      readonly type: "file";
      readonly file: PickedImportFile;
    };

export interface ShareInbox {
  readonly hasPending: boolean;
  takePending(): readonly SharedImport[];
  readonly arrived: Subscribable<void>;
}

export interface LibraryExtraServices {
  readonly storageSpace?: (name: string) => KeyValueStore;
  readonly bibliotecaStorage?: KeyValueStore;
  readonly leerStorage?: KeyValueStore;
  readonly webPageFetcher?: WebPageFetcher | null;
  readonly videoShelf?: VideoShelfSource | null;
  readonly scannedPageReader?: ScannedPageReader | null;
  readonly filePicker?: ImportFilePicker | null;
  readonly shareInbox?: ShareInbox | null;
  readonly documentParser?: DocumentImportWorkerClient | null;
}
