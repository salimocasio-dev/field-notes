import {
  type Book,
  type CourseCatalog,
  type KeyValueStore,
  type Language,
  type ProgressStore,
  type WordDictionary,
  type WordRecord,
  type WordToken,
  addedWordKey,
  addedWordsOf,
  courseLanguage,
  findAddedWord,
  normalizeForLanguage,
} from "@coqui/contracts";
import { nocheColors } from "@coqui/ui";
import { supportsRepasoCatalog } from "./contracts.ts";
import {
  DEFAULT_STAGE_MAX,
  ReaderParagraph,
  type ReaderSentence,
  type ReadingText,
  readingExactKey,
} from "./reading.ts";

export type ReaderPageTheme = "night" | "sepia" | "day";
export type ReaderFont = "literata" | "atkinson" | "lexend";
export type ReaderLineSpacing = "tight" | "normal" | "loose";

export const READER_LINE_SPACING_MULTIPLIER: Readonly<Record<ReaderLineSpacing, number>> = {
  tight: 0.88,
  normal: 1.0,
  loose: 1.15,
};

export interface ReaderPalette {
  readonly ground: string;
  readonly body: string;
  readonly heading: string;
  readonly label: string;
  readonly rule: string;
  readonly lit: string;
  readonly litText: string;
  readonly track: string;
  readonly chromeIcon: string;
  readonly bubbleFill: string;
  readonly bubbleText: string;
}

export const READER_PALETTES: Readonly<Record<ReaderPageTheme, ReaderPalette>> = {
  night: {
    ground: nocheColors.lessonGround,
    body: nocheColors.nightText,
    heading: nocheColors.text,
    label: nocheColors.lessonLabel,
    rule: nocheColors.lessonBorder,
    lit: nocheColors.litSentence,
    litText: nocheColors.text,
    track: nocheColors.lessonLine,
    chromeIcon: nocheColors.nightText,
    bubbleFill: nocheColors.text,
    bubbleText: nocheColors.lessonGround,
  },
  sepia: {
    ground: nocheColors.sepiaPage,
    body: nocheColors.sepiaText,
    heading: nocheColors.sepiaText,
    label: nocheColors.sepiaLabel,
    rule: nocheColors.sepiaRule,
    lit: nocheColors.sepiaLit,
    litText: nocheColors.sepiaText,
    track: nocheColors.sepiaRule,
    chromeIcon: nocheColors.sepiaText,
    bubbleFill: nocheColors.sepiaText,
    bubbleText: nocheColors.sepiaPage,
  },
  day: {
    ground: nocheColors.dayPage,
    body: nocheColors.dayText,
    heading: nocheColors.dayText,
    label: nocheColors.dayLabel,
    rule: nocheColors.dayRule,
    lit: nocheColors.dayLit,
    litText: nocheColors.dayText,
    track: nocheColors.dayRule,
    chromeIcon: nocheColors.dayText,
    bubbleFill: nocheColors.dayText,
    bubbleText: nocheColors.dayPage,
  },
};

export function paletteForTheme(theme: ReaderPageTheme): ReaderPalette {
  return READER_PALETTES[theme];
}

const SIZE_STEPS: readonly (readonly [number, number])[] = [
  [15, 25],
  [16, 26],
  [17, 28],
  [19, 31],
  [21, 34],
  [23, 38],
  [26, 42],
];

export const READER_SPEED_VALUES: readonly number[] = [0.75, 0.9, 1.0];

export interface ReaderSettingsInput {
  readonly step?: number;
  readonly page?: ReaderPageTheme;
  readonly font?: ReaderFont;
  readonly spacing?: ReaderLineSpacing;
  readonly underlineWords?: boolean;
  readonly lightUpSentence?: boolean;
  readonly speed?: number;
}

export class ReaderSettings {
  static readonly lexendAvailable = true;

  readonly step: number;
  readonly page: ReaderPageTheme;
  readonly font: ReaderFont;
  readonly spacing: ReaderLineSpacing;
  readonly underlineWords: boolean;
  readonly lightUpSentence: boolean;
  readonly speed: number;

  constructor(input: ReaderSettingsInput = {}) {
    const rawStep = input.step ?? 4;
    this.step = Math.max(1, Math.min(7, Math.round(rawStep)));
    this.page = input.page ?? "night";
    this.font = input.font ?? "literata";
    this.spacing = input.spacing ?? "normal";
    this.underlineWords = input.underlineWords ?? true;
    this.lightUpSentence = input.lightUpSentence ?? true;
    this.speed = input.speed ?? 0.9;
  }

  get bodyFontSize(): number {
    const entry = SIZE_STEPS[Math.max(0, Math.min(6, this.step - 1))];
    return entry?.[0] ?? 19;
  }

  get bodyLineHeight(): number {
    const entry = SIZE_STEPS[Math.max(0, Math.min(6, this.step - 1))];
    const baseLine = entry?.[1] ?? 31;
    return baseLine * READER_LINE_SPACING_MULTIPLIER[this.spacing];
  }

  get dropCapFontSize(): number {
    return 60 * (this.bodyFontSize / 19);
  }

  get dropCapLineHeight(): number {
    return 52 * (this.bodyFontSize / 19);
  }

  get speedLabel(): string {
    if (Math.abs(this.speed - 0.75) < 0.01) return "0.75×";
    if (Math.abs(this.speed - 0.9) < 0.01) return "0.9×";
    return "1×";
  }

  get palette(): ReaderPalette {
    return paletteForTheme(this.page);
  }

  get effectiveFont(): ReaderFont {
    return this.font;
  }

  copyWith(changes: ReaderSettingsInput): ReaderSettings {
    const patch: { -readonly [K in keyof ReaderSettingsInput]: ReaderSettingsInput[K] } = {
      step: changes.step ?? this.step,
      page: changes.page ?? this.page,
      spacing: changes.spacing ?? this.spacing,
      underlineWords: changes.underlineWords ?? this.underlineWords,
      lightUpSentence: changes.lightUpSentence ?? this.lightUpSentence,
      speed: changes.speed ?? this.speed,
    };
    const key = "font" as const;
    patch[key] = changes.font ?? this.font;
    return new ReaderSettings(patch);
  }

  withFont(nextFont: ReaderFont): ReaderSettings {
    const patch: { -readonly [K in keyof ReaderSettingsInput]: ReaderSettingsInput[K] } = {};
    const key = "font" as const;
    patch[key] = nextFont;
    return this.copyWith(patch);
  }

  cycleSpeed(): ReaderSettings {
    if (Math.abs(this.speed - 0.75) < 0.01) return this.copyWith({ speed: 0.9 });
    if (Math.abs(this.speed - 0.9) < 0.01) return this.copyWith({ speed: 1.0 });
    return this.copyWith({ speed: 0.75 });
  }

  samePaginationAs(other: ReaderSettings): boolean {
    return (
      this.step === other.step &&
      this.effectiveFont === other.effectiveFont &&
      this.spacing === other.spacing
    );
  }

  equals(other: ReaderSettings): boolean {
    return (
      this.step === other.step &&
      this.page === other.page &&
      this.font === other.font &&
      this.spacing === other.spacing &&
      this.underlineWords === other.underlineWords &&
      this.lightUpSentence === other.lightUpSentence &&
      this.speed === other.speed
    );
  }

  toJson(): Record<string, unknown> {
    const json: Record<string, unknown> = {
      step: this.step,
      page: this.page,
      spacing: this.spacing,
      underlineWords: this.underlineWords,
      lightUpSentence: this.lightUpSentence,
      speed: this.speed,
    };
    json["font"] = this.font;
    return json;
  }

  static fromJson(value: unknown): ReaderSettings {
    if (value === null || typeof value !== "object" || Array.isArray(value)) {
      return new ReaderSettings();
    }
    const rec = value as Record<string, unknown>;
    const rawStep = rec["step"];
    const step =
      typeof rawStep === "number" && Number.isFinite(rawStep)
        ? Math.max(1, Math.min(7, Math.round(rawStep)))
        : 4;
    const rawPage = rec["page"];
    const page: ReaderPageTheme =
      rawPage === "night" || rawPage === "sepia" || rawPage === "day" ? rawPage : "night";
    const rawFont = rec["font"];
    const font: ReaderFont =
      rawFont === "literata" || rawFont === "atkinson" || rawFont === "lexend"
        ? rawFont
        : "literata";
    const rawSpacing = rec["spacing"];
    const spacing: ReaderLineSpacing =
      rawSpacing === "tight" || rawSpacing === "normal" || rawSpacing === "loose"
        ? rawSpacing
        : "normal";
    const underlineWords =
      typeof rec["underlineWords"] === "boolean" ? rec["underlineWords"] : true;
    const lightUpSentence =
      typeof rec["lightUpSentence"] === "boolean" ? rec["lightUpSentence"] : true;
    const rawSpeed = rec["speed"];
    let speed = 0.9;
    if (typeof rawSpeed === "number" && Number.isFinite(rawSpeed)) {
      if (Math.abs(rawSpeed - 0.75) < 0.05) speed = 0.75;
      else if (Math.abs(rawSpeed - 1.0) < 0.05) speed = 1.0;
    }
    return new ReaderSettings({
      step,
      page,
      font,
      spacing,
      underlineWords,
      lightUpSentence,
      speed,
    });
  }

  static loadFrom(storage: KeyValueStore): ReaderSettings {
    return loadReaderSettings(storage);
  }

  saveTo(storage: KeyValueStore): Promise<void> {
    return saveReaderSettings(storage, this);
  }
}

export function loadReaderSettings(storage: KeyValueStore): ReaderSettings {
  const raw = storage.read("settings");
  if (raw !== null) {
    try {
      return ReaderSettings.fromJson(JSON.parse(raw));
    } catch {
      return new ReaderSettings();
    }
  }
  if (storage.read("tam") === "24") {
    return new ReaderSettings({ step: 6 });
  }
  return new ReaderSettings();
}

export function saveReaderSettings(
  storage: KeyValueStore,
  settings: ReaderSettings,
): Promise<void> {
  return storage.write("settings", JSON.stringify(settings.toJson()));
}

export interface ReaderChapterDoc {
  readonly label?: string | null | undefined;
  readonly title: string;
  readonly paragraphs: readonly ReaderParagraph[];
}

export class ReaderDocument {
  readonly id: string;
  readonly title: string;
  readonly chapters: readonly ReaderChapterDoc[];
  readonly hasAudio: boolean;

  constructor(
    id: string,
    title: string,
    chapters: readonly ReaderChapterDoc[],
    hasAudio: boolean,
  ) {
    this.id = id;
    this.title = title;
    this.chapters = chapters;
    this.hasAudio = hasAudio;
  }

  private static personalParagraphs(rawParagraphs: readonly string[]): ReaderParagraph[] {
    const out: ReaderParagraph[] = [];
    for (const raw of rawParagraphs) {
      const trimmed = raw.trim();
      if (trimmed.length === 0) continue;
      out.push(
        new ReaderParagraph([
          { id: `p${String(out.length)}_s0`, text: trimmed, clipId: null },
        ]),
      );
    }
    return out;
  }

  static fromPersonal(saved: ReadingText): ReaderDocument {
    const rawChapters = saved.chapters ?? null;
    if (rawChapters !== null && rawChapters.length > 0) {
      const docs: ReaderChapterDoc[] = [];
      for (const chapter of rawChapters) {
        const paragraphs = ReaderDocument.personalParagraphs(chapter.paragraphs);
        if (paragraphs.length === 0 && chapter.title.trim().length === 0) continue;
        docs.push({
          label: chapter.label ?? null,
          title: chapter.title,
          paragraphs,
        });
      }
      return new ReaderDocument(saved.id, saved.title, docs, false);
    }

    const normalizedBody = saved.body.trim();
    let parts: string[];
    if (normalizedBody.length === 0) {
      parts = [];
    } else if (/\r?\n\s*\r?\n/.test(normalizedBody)) {
      parts = normalizedBody.split(/\r?\n\s*\r?\n/);
    } else if (normalizedBody.includes("\n")) {
      parts = normalizedBody.split(/\r?\n/);
    } else {
      parts = [normalizedBody];
    }

    return new ReaderDocument(
      saved.id,
      saved.title,
      [
        {
          label: null,
          title: saved.title,
          paragraphs: ReaderDocument.personalParagraphs(parts),
        },
      ],
      false,
    );
  }

  static fromCourseBook(
    book: Book,
    story: Readonly<Record<string, unknown>>,
    course: CourseCatalog,
  ): ReaderDocument {
    const storyClips = story["clips"];
    const paragraphs: ReaderParagraph[] = [];
    if (storyClips !== null && typeof storyClips === "object" && !Array.isArray(storyClips)) {
      const clipsMap = storyClips as Record<string, unknown>;
      for (const page of book.pages) {
        const sentences: ReaderSentence[] = [];
        for (const clipId of page.clips) {
          const entry = clipsMap[clipId];
          if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
            const rawText = (entry as Record<string, unknown>)["text"];
            if (typeof rawText === "string" && rawText.trim().length > 0) {
              sentences.push({
                id: clipId,
                text: rawText.trim(),
                clipId: course.clip(clipId) !== null ? clipId : null,
              });
            }
          }
        }
        if (sentences.length > 0) {
          paragraphs.push(new ReaderParagraph(sentences));
        }
      }
    }
    const hasAudio = paragraphs.some((p) => p.sentences.some((s) => s.clipId != null));
    return new ReaderDocument(
      book.id,
      book.title,
      [{ label: null, title: book.title, paragraphs }],
      hasAudio,
    );
  }
}

export type WordMarkKind = "neverHeard" | "learning" | "known" | "none";

interface PhraseStageEntry {
  readonly words: readonly string[];
  readonly stage: number;
}

const DIGITS_ONLY_RE = /^[\p{N}]+$/u;

function sameWordList(a: readonly string[], b: readonly string[]): boolean {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i += 1) {
    if (a[i] !== b[i]) return false;
  }
  return true;
}

export class ReaderEarIndex {
  readonly language: Language;
  readonly stageMax: number;
  private readonly stages = new Map<string, number>();
  private readonly phrasesByFirstWord = new Map<string, PhraseStageEntry[]>();
  private maxPhraseLength = 1;

  constructor(
    records: Iterable<WordRecord>,
    language: Language,
    options: {
      readonly stageMax?: number | undefined;
      readonly addedWords?: Iterable<{ readonly word: string }> | undefined;
    } = {},
  ) {
    this.language = language;
    this.stageMax = options.stageMax ?? DEFAULT_STAGE_MAX;

    for (const record of records) {
      const key = normalizeForLanguage(language, record.w).trim();
      if (key.length === 0) continue;
      let stage = Math.max(
        record.ear.etapa,
        Math.max(record.mouth.etapa, record.read?.etapa ?? 0),
      );
      if (
        stage === 0 &&
        (record.oida > 0 ||
          record.ear.bien > 0 ||
          record.mouth.bien > 0 ||
          (record.read?.bien ?? 0) > 0)
      ) {
        stage = 1;
      }
      this.recordStage(key, stage);
    }

    for (const added of options.addedWords ?? []) {
      const key = normalizeForLanguage(language, added.word).trim();
      if (key.length === 0) continue;
      this.recordStage(key, 1);
    }
  }

  private recordStage(normalizedKey: string, stage: number): void {
    const prev = this.stages.get(normalizedKey) ?? 0;
    if (stage > prev) {
      this.stages.set(normalizedKey, stage);
    }
    if (stage <= 0) return;
    const words = normalizedKey.split(" ");
    if (words.length > 1) {
      const first = words[0];
      if (first === undefined) return;
      let list = this.phrasesByFirstWord.get(first);
      if (list === undefined) {
        list = [];
        this.phrasesByFirstWord.set(first, list);
      }
      const existingIdx = list.findIndex((p) => sameWordList(p.words, words));
      if (existingIdx >= 0) {
        const existing = list[existingIdx];
        if (existing !== undefined && stage > existing.stage) {
          list[existingIdx] = { words, stage };
        }
      } else {
        list.push({ words, stage });
      }
      if (words.length > this.maxPhraseLength) {
        this.maxPhraseLength = words.length;
      }
    }
  }

  stageOf(rawWord: string): number {
    const key = normalizeForLanguage(this.language, rawWord).trim();
    if (key.length === 0) return 0;
    return this.stages.get(key) ?? 0;
  }

  private kindForStage(stage: number): WordMarkKind {
    if (stage <= 0) return "neverHeard";
    if (stage < this.stageMax) return "learning";
    return "known";
  }

  markFor(rawWord: string): WordMarkKind {
    const key = normalizeForLanguage(this.language, rawWord).trim();
    if (key.length === 0 || DIGITS_ONLY_RE.test(key)) return "none";
    return this.kindForStage(this.stages.get(key) ?? 0);
  }

  markForTokenAt(fullTokens: readonly WordToken[], index: number): WordMarkKind {
    const token = fullTokens[index];
    if (token === undefined) return "none";
    const key = normalizeForLanguage(this.language, token.text).trim();
    if (key.length === 0 || DIGITS_ONLY_RE.test(key)) return "none";

    let bestStage = this.stages.get(key) ?? 0;
    if (this.phrasesByFirstWord.size > 0) {
      const normCache = new Map<number, string>([[index, key]]);
      const normAt = (i: number): string => {
        const cached = normCache.get(i);
        if (cached !== undefined) return cached;
        const tok = fullTokens[i];
        const value = tok === undefined ? "" : normalizeForLanguage(this.language, tok.text).trim();
        normCache.set(i, value);
        return value;
      };

      const minStart = Math.max(0, index - this.maxPhraseLength + 1);
      for (let start = minStart; start <= index; start += 1) {
        const candidates = this.phrasesByFirstWord.get(normAt(start));
        if (candidates === undefined) continue;
        for (const phrase of candidates) {
          if (start + phrase.words.length <= index || start + phrase.words.length > fullTokens.length) {
            continue;
          }
          let matches = true;
          for (let k = 1; k < phrase.words.length; k += 1) {
            if (normAt(start + k) !== phrase.words[k]) {
              matches = false;
              break;
            }
          }
          if (matches && phrase.stage > bestStage) {
            bestStage = phrase.stage;
          }
        }
      }
    }
    return this.kindForStage(bestStage);
  }
}

const EDGE_NON_WORD_RE = /^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$/gu;

export class ReaderWordMeanings {
  private readonly language: Language;
  private readonly progressStore: ProgressStore | null;
  private readonly wordDictionary: WordDictionary | null;
  private readonly exact = new Map<string, string>();
  private readonly normalized = new Map<string, string>();

  constructor(
    course: CourseCatalog,
    options: {
      readonly progress?: ProgressStore | null | undefined;
      readonly dictionary?: WordDictionary | null | undefined;
    } = {},
  ) {
    this.language = courseLanguage(course);
    this.progressStore = options.progress ?? null;
    this.wordDictionary = options.dictionary ?? null;

    const review = supportsRepasoCatalog(course) ? course.repaso : null;
    const useNormalized = this.language.script !== "Latn";
    for (const word of review?.words ?? []) {
      const meaning = word.meaning?.trim() ?? "";
      if (meaning.length === 0) continue;
      const exactKey = readingExactKey(word.word, this.language);
      if (exactKey.length > 0 && !this.exact.has(exactKey)) {
        this.exact.set(exactKey, meaning);
      }
      if (useNormalized) {
        const normKey = normalizeForLanguage(this.language, word.word).trim();
        if (normKey.length > 0 && !this.normalized.has(normKey)) {
          this.normalized.set(normKey, meaning);
        }
      }
    }
  }

  get hasDictionary(): boolean {
    return (
      this.wordDictionary !== null && this.wordDictionary.languageCode === this.language.code
    );
  }

  meaningOf(rawWord: string): string | null {
    const exactKey = readingExactKey(rawWord, this.language);
    if (exactKey.length > 0) {
      const exact = this.exact.get(exactKey);
      if (exact !== undefined) return exact;
    }
    if (this.language.script === "Latn") return null;
    const normKey = normalizeForLanguage(this.language, rawWord).trim();
    if (normKey.length === 0) return null;
    return this.normalized.get(normKey) ?? null;
  }

  syncMeaningOf(rawWord: string): string | null {
    const courseMeaning = this.meaningOf(rawWord);
    if (courseMeaning !== null) return courseMeaning;
    const progress = this.progressStore;
    if (progress === null) return null;
    const direct = findAddedWord(progress, rawWord)?.meaning?.trim() ?? "";
    if (direct.length > 0) return direct;
    const exactKey = readingExactKey(rawWord, this.language);
    if (exactKey.length > 0 && exactKey !== rawWord) {
      const byKey = findAddedWord(progress, exactKey)?.meaning?.trim() ?? "";
      if (byKey.length > 0) return byKey;
    }
    return null;
  }

  async lookupMeaning(rawWord: string): Promise<string | null> {
    const sync = this.syncMeaningOf(rawWord);
    if (sync !== null) return sync;
    if (!this.hasDictionary || this.wordDictionary === null) return null;
    let results;
    try {
      results = await this.wordDictionary.lookup(rawWord);
    } catch {
      return null;
    }
    const cleaned = rawWord.replace(EDGE_NON_WORD_RE, "");
    const typedKey = addedWordKey(cleaned.length === 0 ? rawWord : cleaned);
    const parts: string[] = [];
    for (const m of results) {
      const meaning = m.meaning.trim();
      if (meaning.length === 0) continue;
      const headword = m.headword.trim();
      if (headword.length === 0 || addedWordKey(headword) === typedKey) {
        parts.push(meaning);
      } else {
        parts.push(`${headword}: ${meaning}`);
      }
    }
    return parts.length === 0 ? null : parts.join(" / ");
  }

  addedWords(): ReturnType<typeof addedWordsOf> {
    return this.progressStore === null ? [] : addedWordsOf(this.progressStore);
  }
}
