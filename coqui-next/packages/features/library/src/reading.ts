import {
  type BookFileStore,
  type KeyValueStore,
  type Language,
  type ProgressStore,
  SPANISH,
  type Subscribable,
  type WordRecord,
  deleteKey,
  languageTokens,
  normalizeForLanguage,
  supportsDelete,
} from "@coqui/contracts";

export const READING_PAGE_SIZE = 3;
export const DEFAULT_STAGE_MAX = 4;
export const MAX_STORY_NEW_WORDS = 3;
export const PERSONAL_BOOK_PREFIX = "biblioteca-";

export function readingWords(text: string, language: Language = SPANISH): string[] {
  if (language.script === "Latn") {
    return languageTokens(language, text).map((token) => token.text.toLowerCase());
  }
  const out: string[] = [];
  for (const token of languageTokens(language, text)) {
    const normalized = normalizeForLanguage(language, token.text).trim();
    if (normalized.length > 0) out.push(normalized);
  }
  return out;
}

export function readingKey(text: string, language: Language = SPANISH): string {
  return readingWords(text, language).join(" ");
}

export function readingExactKey(text: string, language: Language = SPANISH): string {
  return languageTokens(language, text)
    .map((token) => token.text.toLowerCase())
    .join(" ");
}

const LINE_BREAK_RE = /\r\n?|\n|(?<=[.!?؟…])[^\S\r\n]+/;

export function readingLines(body: string): string[] {
  const out: string[] = [];
  for (const line of body.split(LINE_BREAK_RE)) {
    const trimmed = line.trim();
    if (trimmed.length > 0) out.push(trimmed);
  }
  return out;
}

export interface ReaderSentence {
  readonly id: string;
  readonly text: string;
  readonly clipId?: string | null | undefined;
}

export interface ReaderSentenceRange {
  readonly sentence: ReaderSentence;
  readonly start: number;
  readonly end: number;
}

export class ReaderParagraph {
  readonly sentences: readonly ReaderSentence[];

  constructor(sentences: readonly ReaderSentence[]) {
    this.sentences = sentences;
  }

  get text(): string {
    return this.sentences.map((s) => s.text).join(" ");
  }

  get sentenceRanges(): readonly ReaderSentenceRange[] {
    const ranges: ReaderSentenceRange[] = [];
    let offset = 0;
    for (let i = 0; i < this.sentences.length; i += 1) {
      if (i > 0) offset += 1;
      const sentence = this.sentences[i];
      if (sentence === undefined) continue;
      const end = offset + sentence.text.length;
      ranges.push({ sentence, start: offset, end });
      offset = end;
    }
    return ranges;
  }
}

export function paragraphText(paragraph: ReaderParagraph): string {
  return paragraph.text;
}

export function sentenceRanges(paragraph: ReaderParagraph): readonly ReaderSentenceRange[] {
  return paragraph.sentenceRanges;
}

export interface ReadingChapter {
  readonly label?: string | null | undefined;
  readonly title: string;
  readonly paragraphs: readonly string[];
}

export function readingChapterToJson(chapter: ReadingChapter): Record<string, unknown> {
  return {
    ...(chapter.label !== undefined && chapter.label !== null && chapter.label !== ""
      ? { label: chapter.label }
      : {}),
    title: chapter.title,
    paragraphs: [...chapter.paragraphs],
  };
}

export function readingChapterFromJson(value: unknown): ReadingChapter | null {
  if (value === null || typeof value !== "object" || Array.isArray(value)) return null;
  const record = value as Record<string, unknown>;
  const title = record["title"];
  const rawParagraphs = record["paragraphs"];
  if (typeof title !== "string" || !Array.isArray(rawParagraphs)) return null;
  const rawLabel = record["label"];
  const paragraphs = rawParagraphs.filter((item): item is string => typeof item === "string");
  return {
    label: typeof rawLabel === "string" && rawLabel.length > 0 ? rawLabel : null,
    title,
    paragraphs,
  };
}

export function joinChapterParagraphs(chapters: readonly ReadingChapter[]): string {
  const all: string[] = [];
  for (const chapter of chapters) {
    for (const p of chapter.paragraphs) {
      all.push(p);
    }
  }
  return all.join("\n\n");
}

export class ReadingStorageFullError extends Error {
  override readonly name = "ReadingStorageFullError";
  constructor(message = "Reading storage is full.") {
    super(message);
  }
}

export interface ReadingText {
  readonly id: string;
  readonly title: string;
  readonly body: string;
  readonly generated: boolean;
  readonly isNew?: boolean | undefined;
  readonly author?: string | null | undefined;
  readonly chapters?: readonly ReadingChapter[] | null | undefined;
  readonly format?: string | null | undefined;
  readonly byteSize?: number | null | undefined;
  readonly importedAt?: number | null | undefined;
  readonly estimatedPages?: number | null | undefined;
  readonly skippedScannedPages?: number | null | undefined;
}

export function readingTextToJson(text: ReadingText): Record<string, unknown> {
  return {
    id: text.id,
    title: text.title,
    ...(text.author !== undefined && text.author !== null && text.author !== ""
      ? { author: text.author }
      : {}),
    body: text.body,
    generated: text.generated,
    ...(text.isNew === true ? { isNew: true } : {}),
    ...(text.chapters !== undefined && text.chapters !== null
      ? { chapters: text.chapters.map(readingChapterToJson) }
      : {}),
    ...(text.format !== undefined && text.format !== null && text.format !== ""
      ? { format: text.format }
      : {}),
    ...(text.byteSize !== undefined && text.byteSize !== null ? { byteSize: text.byteSize } : {}),
    ...(text.importedAt !== undefined && text.importedAt !== null
      ? { importedAt: text.importedAt }
      : {}),
    ...(text.estimatedPages !== undefined && text.estimatedPages !== null
      ? { estimatedPages: text.estimatedPages }
      : {}),
    ...(text.skippedScannedPages !== undefined &&
    text.skippedScannedPages !== null &&
    text.skippedScannedPages > 0
      ? { skippedScannedPages: text.skippedScannedPages }
      : {}),
  };
}

export function readingTextFromJson(
  value: unknown,
  options: {
    readBody?: ((key: string) => string | null) | undefined;
    bodyOverride?: string | null | undefined;
    chaptersOverride?: readonly ReadingChapter[] | null | undefined;
  } = {},
): ReadingText | null {
  if (value === null || typeof value !== "object" || Array.isArray(value)) return null;
  const record = value as Record<string, unknown>;
  const id = record["id"];
  const title = record["title"];
  const generated = record["generated"];
  if (
    typeof id !== "string" ||
    !id.startsWith(PERSONAL_BOOK_PREFIX) ||
    typeof title !== "string" ||
    typeof generated !== "boolean"
  ) {
    return null;
  }

  let parsedChapters: readonly ReadingChapter[] | null = options.chaptersOverride ?? null;
  if (parsedChapters === null) {
    const rawChaptersKey = record["chaptersKey"];
    if (
      typeof rawChaptersKey === "string" &&
      rawChaptersKey.length > 0 &&
      options.readBody !== undefined
    ) {
      const encodedChapters = options.readBody(rawChaptersKey);
      if (encodedChapters !== null && encodedChapters.length > 0) {
        try {
          const decoded: unknown = JSON.parse(encodedChapters);
          if (Array.isArray(decoded)) {
            parsedChapters = decoded
              .map(readingChapterFromJson)
              .filter((c): c is ReadingChapter => c !== null);
          }
        } catch {
          parsedChapters = null;
        }
      }
    }
  }
  if (parsedChapters === null) {
    const rawChapters = record["chapters"];
    if (Array.isArray(rawChapters)) {
      parsedChapters = rawChapters
        .map(readingChapterFromJson)
        .filter((c): c is ReadingChapter => c !== null);
    }
  }

  let body: string | null = options.bodyOverride ?? null;
  if (body === null) {
    const rawBodyKey = record["bodyKey"];
    if (
      typeof rawBodyKey === "string" &&
      rawBodyKey.length > 0 &&
      options.readBody !== undefined
    ) {
      body = options.readBody(rawBodyKey);
    }
  }
  if (body === null) {
    const rawBody = record["body"];
    if (typeof rawBody === "string") body = rawBody;
  }
  if (
    body === null &&
    parsedChapters !== null &&
    record["bodyFile"] !== true &&
    record["chaptersFile"] !== true
  ) {
    body = joinChapterParagraphs(parsedChapters);
  }
  if (body === null) return null;

  const rawAuthor = record["author"];
  const author =
    typeof rawAuthor === "string" && rawAuthor.trim().length > 0 ? rawAuthor.trim() : null;
  const rawFormat = record["format"];
  const format = typeof rawFormat === "string" && rawFormat.length > 0 ? rawFormat : null;
  const rawByteSize = record["byteSize"];
  const byteSize =
    typeof rawByteSize === "number" && Number.isInteger(rawByteSize) && rawByteSize >= 0
      ? rawByteSize
      : null;
  const rawImportedAt = record["importedAt"];
  const importedAt =
    typeof rawImportedAt === "number" && Number.isInteger(rawImportedAt) && rawImportedAt >= 0
      ? rawImportedAt
      : null;
  const rawEstimatedPages = record["estimatedPages"];
  const estimatedPages =
    typeof rawEstimatedPages === "number" &&
    Number.isInteger(rawEstimatedPages) &&
    rawEstimatedPages > 0
      ? rawEstimatedPages
      : null;
  const rawSkipped = record["skippedScannedPages"];
  const skippedScannedPages =
    typeof rawSkipped === "number" && Number.isInteger(rawSkipped) && rawSkipped > 0
      ? rawSkipped
      : null;

  return {
    id,
    title,
    body,
    generated,
    isNew: record["isNew"] === true,
    author,
    chapters: parsedChapters,
    format,
    byteSize,
    importedAt,
    estimatedPages,
    skippedScannedPages,
  };
}

export interface ReadingPlace {
  readonly page: number;
  readonly words: ReadonlySet<string>;
  readonly openedAt: number;
  readonly finished: boolean;
  readonly totalPages?: number | null | undefined;
  readonly chapterIndex?: number | null | undefined;
  readonly paragraphIndex?: number | null | undefined;
  readonly charOffset?: number | null | undefined;
  /** What the saved anchor is: a chapter heading or body text. Missing (older places) means text. */
  readonly anchorKind?: "heading" | "text" | null | undefined;
  /** Saved from the end card (the learner finished this read). Missing in older places. */
  readonly atEnd?: boolean | null | undefined;
}

/**
 * A finished book opens at the beginning only when it was left on the end card. An earlier completion
 * (the finished badge) with a re-read in progress restores that place on any width. Places saved before
 * `atEnd` existed fall back to the last-page rule.
 */
export function opensAtBeginning(place: ReadingPlace): boolean {
  if (!place.finished) return false;
  if (place.atEnd !== undefined && place.atEnd !== null) return place.atEnd;
  return (
    place.totalPages !== undefined && place.totalPages !== null && place.page >= place.totalPages - 1
  );
}

export function makeReadingPlace(fields: Partial<ReadingPlace> = {}): ReadingPlace {
  return {
    page: fields.page ?? 0,
    words: fields.words ?? new Set<string>(),
    openedAt: fields.openedAt ?? 0,
    finished: fields.finished ?? false,
    totalPages: fields.totalPages ?? null,
    chapterIndex: fields.chapterIndex ?? null,
    paragraphIndex: fields.paragraphIndex ?? null,
    charOffset: fields.charOffset ?? null,
    anchorKind: fields.anchorKind ?? null,
    atEnd: fields.atEnd ?? null,
  };
}

interface CachedBookPayload {
  readonly body: string;
  readonly chapters: readonly ReadingChapter[] | null;
}

export interface AddReadingTextInput {
  readonly now: number;
  readonly title: string;
  readonly body: string;
  readonly generated: boolean;
  readonly isNew?: boolean | undefined;
  readonly author?: string | null | undefined;
  readonly chapters?: readonly ReadingChapter[] | null | undefined;
  readonly format?: string | null | undefined;
  readonly byteSize?: number | null | undefined;
  readonly importedAt?: number | null | undefined;
  readonly estimatedPages?: number | null | undefined;
  readonly skippedScannedPages?: number | null | undefined;
}

export class ReadingStore {
  static readonly space = "biblioteca";

  private static readonly bookFileCache = new WeakMap<
    BookFileStore,
    Map<string, CachedBookPayload>
  >();
  private static readonly writeQueues = new WeakMap<KeyValueStore, Promise<void>>();
  private static readonly unsavedPlaces = new WeakMap<KeyValueStore, Map<string, ReadingPlace>>();
  private static readonly changeListeners = new WeakMap<
    KeyValueStore,
    Set<(id: string) => void>
  >();

  readonly storage: KeyValueStore;
  readonly bookFiles: BookFileStore | null;

  constructor(storage: KeyValueStore, bookFiles: BookFileStore | null = null) {
    this.storage = storage;
    this.bookFiles = bookFiles;
  }

  static bodyKeyFor(id: string): string {
    return `body:${id}`;
  }

  static chaptersKeyFor(id: string): string {
    return `chapters:${id}`;
  }

  readonly changes: Subscribable<string> = {
    subscribe: (listener) => {
      let listeners = ReadingStore.changeListeners.get(this.storage);
      if (listeners === undefined) {
        listeners = new Set();
        ReadingStore.changeListeners.set(this.storage, listeners);
      }
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
  };

  private emitChange(id: string): void {
    const listeners = ReadingStore.changeListeners.get(this.storage);
    if (listeners === undefined) return;
    for (const listener of [...listeners]) {
      listener(id);
    }
  }

  private cachedBook(id: string): CachedBookPayload | null {
    if (this.bookFiles === null) return null;
    return ReadingStore.bookFileCache.get(this.bookFiles)?.get(id) ?? null;
  }

  private cacheBook(
    id: string,
    body: string,
    chapters: readonly ReadingChapter[] | null,
  ): void {
    if (this.bookFiles === null) return;
    let cache = ReadingStore.bookFileCache.get(this.bookFiles);
    if (cache === undefined) {
      cache = new Map();
      ReadingStore.bookFileCache.set(this.bookFiles, cache);
    }
    cache.set(id, { body, chapters });
  }

  private evictCachedBook(id: string): void {
    if (this.bookFiles === null) return;
    ReadingStore.bookFileCache.get(this.bookFiles)?.delete(id);
  }

  private static decodeBookFilePayload(
    raw: string,
    chaptersFile: boolean,
  ): CachedBookPayload | null {
    if (!chaptersFile) {
      return { body: raw, chapters: null };
    }
    let decoded: unknown;
    try {
      decoded = JSON.parse(raw);
    } catch {
      return null;
    }
    if (decoded === null || typeof decoded !== "object" || Array.isArray(decoded)) {
      return null;
    }
    const record = decoded as Record<string, unknown>;
    const rawChapters = record["chapters"];
    if (!Array.isArray(rawChapters)) return null;
    const chapters = rawChapters
      .map(readingChapterFromJson)
      .filter((c): c is ReadingChapter => c !== null);
    const rawBody = record["body"];
    const body = typeof rawBody === "string" ? rawBody : joinChapterParagraphs(chapters);
    return { body, chapters };
  }

  private async bestEffortDeleteBookFile(id: string): Promise<void> {
    if (this.bookFiles === null) return;
    try {
      await this.bookFiles.deleteBook(id);
    } catch {
      // Best-effort cleanup after a failed write or removal.
    }
  }

  private readJson(key: string): unknown {
    const text = this.storage.read(key);
    if (text === null) return null;
    try {
      return JSON.parse(text);
    } catch {
      return null;
    }
  }

  private indexEntry(
    item: ReadingText,
    options: { bodyInFile: boolean; chaptersInFile: boolean },
  ): Record<string, unknown> {
    const bodyKey = ReadingStore.bodyKeyFor(item.id);
    const hasSeparateBody =
      !options.bodyInFile && !options.chaptersInFile && this.storage.read(bodyKey) !== null;
    const chaptersKey = ReadingStore.chaptersKeyFor(item.id);
    const storedChapters = !options.chaptersInFile ? this.storage.read(chaptersKey) : null;
    const hasSeparateChapters =
      !options.chaptersInFile &&
      item.chapters !== undefined &&
      item.chapters !== null &&
      item.chapters.length > 0 &&
      storedChapters !== null &&
      storedChapters.length > 0;

    const entry: Record<string, unknown> = {
      id: item.id,
      title: item.title,
    };
    if (item.author !== undefined && item.author !== null && item.author !== "") {
      entry["author"] = item.author;
    }
    if (options.chaptersInFile) {
      entry["bodyFile"] = true;
      entry["chaptersFile"] = true;
    } else if (options.bodyInFile) {
      entry["bodyFile"] = true;
    } else if (hasSeparateBody) {
      entry["bodyKey"] = bodyKey;
    } else if (!hasSeparateChapters) {
      entry["body"] = item.body;
    }
    entry["generated"] = item.generated;
    if (item.isNew === true) {
      entry["isNew"] = true;
    }
    if (!options.chaptersInFile) {
      if (hasSeparateChapters) {
        entry["chaptersKey"] = chaptersKey;
      } else if (item.chapters !== undefined && item.chapters !== null) {
        entry["chapters"] = item.chapters.map(readingChapterToJson);
      }
    }
    if (item.format !== undefined && item.format !== null && item.format !== "") {
      entry["format"] = item.format;
    }
    if (item.byteSize !== undefined && item.byteSize !== null) {
      entry["byteSize"] = item.byteSize;
    }
    if (item.importedAt !== undefined && item.importedAt !== null) {
      entry["importedAt"] = item.importedAt;
    }
    if (item.estimatedPages !== undefined && item.estimatedPages !== null) {
      entry["estimatedPages"] = item.estimatedPages;
    }
    if (
      item.skippedScannedPages !== undefined &&
      item.skippedScannedPages !== null &&
      item.skippedScannedPages > 0
    ) {
      entry["skippedScannedPages"] = item.skippedScannedPages;
    }
    return entry;
  }

  private async bestEffortDelete(key: string): Promise<void> {
    if (supportsDelete(this.storage)) {
      try {
        await deleteKey(this.storage, key);
      } catch {
        // Best-effort cleanup after a failed write.
      }
    }
    if (this.storage.read(key) !== null) {
      try {
        await this.storage.write(key, "");
      } catch {
        // Best-effort cleanup after a failed write.
      }
    }
  }

  private parseSyncEntry(entry: unknown): ReadingText | null {
    let cached: CachedBookPayload | null = null;
    if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
      const rec = entry as Record<string, unknown>;
      const id = rec["id"];
      if (
        typeof id === "string" &&
        (rec["bodyFile"] === true || rec["chaptersFile"] === true)
      ) {
        cached = this.cachedBook(id);
      }
    }
    return readingTextFromJson(entry, {
      readBody: (key) => this.storage.read(key),
      bodyOverride: cached?.body,
      chaptersOverride: cached?.chapters,
    });
  }

  hasBookEntries(): boolean {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return false;
    for (const entry of saved) {
      if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
        const rec = entry as Record<string, unknown>;
        if (
          rec["generated"] === false &&
          typeof rec["id"] === "string" &&
          rec["id"].startsWith(PERSONAL_BOOK_PREFIX)
        ) {
          return true;
        }
      }
    }
    return false;
  }

  texts(): ReadingText[] {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return [];
    const out: ReadingText[] = [];
    for (const entry of saved) {
      const parsed = this.parseSyncEntry(entry);
      if (parsed !== null) out.push(parsed);
    }
    return out;
  }

  text(id: string): ReadingText | null {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return null;
    for (const entry of saved) {
      if (
        entry !== null &&
        typeof entry === "object" &&
        !Array.isArray(entry) &&
        (entry as Record<string, unknown>)["id"] === id
      ) {
        return this.parseSyncEntry(entry);
      }
    }
    return null;
  }

  async loadText(id: string): Promise<ReadingText | null> {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return null;
    for (const entry of saved) {
      if (entry === null || typeof entry !== "object" || Array.isArray(entry)) continue;
      const rec = entry as Record<string, unknown>;
      if (rec["id"] !== id) continue;
      const isFileBacked = rec["bodyFile"] === true || rec["chaptersFile"] === true;
      if (isFileBacked && this.bookFiles !== null) {
        const fileContent = await this.bookFiles.readBook(id);
        if (fileContent !== null) {
          const payload = ReadingStore.decodeBookFilePayload(
            fileContent,
            rec["chaptersFile"] === true,
          );
          if (payload !== null) {
            this.cacheBook(id, payload.body, payload.chapters);
            return readingTextFromJson(entry, {
              readBody: (key) => this.storage.read(key),
              bodyOverride: payload.body,
              chaptersOverride: payload.chapters,
            });
          }
        }
        this.evictCachedBook(id);
      }
      return readingTextFromJson(entry, {
        readBody: (key) => this.storage.read(key),
      });
    }
    return null;
  }

  async loadTexts(): Promise<ReadingText[]> {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return [];
    const out: ReadingText[] = [];
    for (const entry of saved) {
      let parsed: ReadingText | null = null;
      if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
        const rec = entry as Record<string, unknown>;
        const id = rec["id"];
        const isFileBacked = rec["bodyFile"] === true || rec["chaptersFile"] === true;
        if (typeof id === "string" && isFileBacked && this.bookFiles !== null) {
          const cached = this.cachedBook(id);
          if (cached !== null) {
            parsed = readingTextFromJson(entry, {
              readBody: (key) => this.storage.read(key),
              bodyOverride: cached.body,
              chaptersOverride: cached.chapters,
            });
          } else {
            let fileContent: string | null;
            try {
              fileContent = await this.bookFiles.readBook(id);
            } catch {
              continue;
            }
            if (fileContent !== null) {
              const payload = ReadingStore.decodeBookFilePayload(
                fileContent,
                rec["chaptersFile"] === true,
              );
              if (payload !== null) {
                this.cacheBook(id, payload.body, payload.chapters);
                parsed = readingTextFromJson(entry, {
                  readBody: (key) => this.storage.read(key),
                  bodyOverride: payload.body,
                  chaptersOverride: payload.chapters,
                });
              } else {
                this.evictCachedBook(id);
                parsed = readingTextFromJson(entry, {
                  readBody: (key) => this.storage.read(key),
                });
              }
            } else {
              this.evictCachedBook(id);
              parsed = readingTextFromJson(entry, {
                readBody: (key) => this.storage.read(key),
              });
            }
          }
        } else {
          parsed = readingTextFromJson(entry, {
            readBody: (key) => this.storage.read(key),
          });
        }
      }
      if (parsed !== null) out.push(parsed);
    }
    return out;
  }

  private enqueue<T>(fn: () => Promise<T>): Promise<T> {
    const prev = ReadingStore.writeQueues.get(this.storage) ?? Promise.resolve();
    const next = prev.catch(() => undefined).then(fn);
    ReadingStore.writeQueues.set(
      this.storage,
      next.then(
        () => undefined,
        () => undefined,
      ),
    );
    return next;
  }

  add(input: AddReadingTextInput): Promise<ReadingText> {
    return this.enqueue(() => this.addSerialized(input));
  }

  private async addSerialized(input: AddReadingTextInput): Promise<ReadingText> {
    const rawSaved = this.readJson("texts");
    const existingEntries: unknown[] = Array.isArray(rawSaved) ? rawSaved : [];
    const existingIds = new Set<string>();
    for (const entry of existingEntries) {
      if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
        const id = (entry as Record<string, unknown>)["id"];
        if (typeof id === "string") existingIds.add(id);
      }
    }

    let suffix = existingEntries.length;
    let id = `${PERSONAL_BOOK_PREFIX}${String(input.now)}-${String(suffix)}`;
    while (existingIds.has(id)) {
      suffix += 1;
      id = `${PERSONAL_BOOK_PREFIX}${String(input.now)}-${String(suffix)}`;
    }

    const files = this.bookFiles;
    const bodyKey = ReadingStore.bodyKeyFor(id);
    const chaptersKey = ReadingStore.chaptersKeyFor(id);
    const chapters = input.chapters ?? null;
    const hasChapters = chapters !== null && chapters.length > 0;
    const bodyMatchesJoined = hasChapters && input.body === joinChapterParagraphs(chapters);
    const wroteSeparateBody = files === null && !bodyMatchesJoined;

    if (files !== null) {
      const filePayload = hasChapters
        ? JSON.stringify({
            v: 1,
            chapters: chapters.map(readingChapterToJson),
            ...(bodyMatchesJoined ? {} : { body: input.body }),
          })
        : input.body;
      await files.writeBook(id, filePayload);
    } else {
      if (hasChapters) {
        const encodedChapters = JSON.stringify(chapters.map(readingChapterToJson));
        try {
          await this.storage.write(chaptersKey, encodedChapters);
        } catch {
          await this.bestEffortDelete(chaptersKey);
          throw new ReadingStorageFullError();
        }
        if (this.storage.read(chaptersKey) !== encodedChapters) {
          await this.bestEffortDelete(chaptersKey);
          throw new ReadingStorageFullError();
        }
      }
      if (wroteSeparateBody) {
        try {
          await this.storage.write(bodyKey, input.body);
        } catch {
          await this.bestEffortDelete(bodyKey);
          if (hasChapters) await this.bestEffortDelete(chaptersKey);
          throw new ReadingStorageFullError();
        }
        if (this.storage.read(bodyKey) !== input.body) {
          await this.bestEffortDelete(bodyKey);
          if (hasChapters) await this.bestEffortDelete(chaptersKey);
          throw new ReadingStorageFullError();
        }
      }
    }

    const cleanupStoredPayloads = async (): Promise<void> => {
      if (files !== null) {
        await this.bestEffortDeleteBookFile(id);
      } else {
        if (wroteSeparateBody) await this.bestEffortDelete(bodyKey);
        if (hasChapters) await this.bestEffortDelete(chaptersKey);
      }
    };

    const trimmedAuthor = input.author?.trim() ?? "";
    const resolvedAuthor = trimmedAuthor.length > 0 ? trimmedAuthor : null;
    const resolvedSkipped =
      input.skippedScannedPages !== undefined &&
      input.skippedScannedPages !== null &&
      input.skippedScannedPages > 0
        ? input.skippedScannedPages
        : null;

    const text: ReadingText = {
      id,
      title: input.title,
      body: input.body,
      generated: input.generated,
      isNew: input.isNew ?? false,
      author: resolvedAuthor,
      chapters,
      format: input.format ?? null,
      byteSize: input.byteSize ?? null,
      importedAt: input.importedAt ?? null,
      estimatedPages: input.estimatedPages ?? null,
      skippedScannedPages: resolvedSkipped,
    };

    const encoded = JSON.stringify([
      this.indexEntry(text, {
        bodyInFile: files !== null,
        chaptersInFile: files !== null && hasChapters,
      }),
      ...existingEntries,
    ]);
    try {
      await this.storage.write("texts", encoded);
    } catch {
      await cleanupStoredPayloads();
      throw new ReadingStorageFullError();
    }
    if (this.storage.read("texts") !== encoded) {
      await cleanupStoredPayloads();
      throw new ReadingStorageFullError();
    }

    if (files !== null) {
      this.cacheBook(id, input.body, hasChapters ? chapters : null);
    }
    return text;
  }

  remove(id: string): Promise<boolean> {
    return this.enqueue(() => this.removeSerialized(id));
  }

  private async removeSerialized(id: string): Promise<boolean> {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return false;
    const kept = saved.filter(
      (entry) =>
        !(
          entry !== null &&
          typeof entry === "object" &&
          !Array.isArray(entry) &&
          (entry as Record<string, unknown>)["id"] === id
        ),
    );
    if (kept.length === saved.length) return false;
    const originalTexts = this.storage.read("texts");
    const encoded = JSON.stringify(kept);
    try {
      await this.storage.write("texts", encoded);
    } catch {
      throw new ReadingStorageFullError();
    }
    if (this.storage.read("texts") !== encoded) {
      throw new ReadingStorageFullError();
    }
    if (this.bookFiles !== null) {
      try {
        await this.bookFiles.deleteBook(id);
      } catch (err: unknown) {
        if (originalTexts !== null) {
          try {
            await this.storage.write("texts", originalTexts);
          } catch {
            // Best-effort restore of index if file deletion fails.
          }
        }
        throw err;
      }
      this.evictCachedBook(id);
    }
    for (const key of [ReadingStore.bodyKeyFor(id), ReadingStore.chaptersKeyFor(id), `place:${id}`]) {
      if (this.storage.read(key) !== null) {
        await this.bestEffortDelete(key);
      }
    }
    return true;
  }

  clearNew(id: string): Promise<void> {
    return this.enqueue(() => this.clearNewSerialized(id));
  }

  private async clearNewSerialized(id: string): Promise<void> {
    const saved = this.readJson("texts");
    if (!Array.isArray(saved)) return;
    let changed = false;
    const updated: unknown[] = [];
    for (const entry of saved) {
      if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
        const rec = entry as Record<string, unknown>;
        if (rec["id"] === id && rec["isNew"] === true) {
          const copy = { ...rec };
          delete copy["isNew"];
          updated.push(copy);
          changed = true;
          continue;
        }
      }
      updated.push(entry);
    }
    if (!changed) return;
    await this.storage.write("texts", JSON.stringify(updated));
  }

  place(id: string): ReadingPlace {
    const unsaved = ReadingStore.unsavedPlaces.get(this.storage)?.get(id);
    if (unsaved !== undefined) return unsaved;
    const saved = this.readJson(`place:${id}`);
    if (saved !== null && typeof saved === "object" && !Array.isArray(saved)) {
      const rec = saved as Record<string, unknown>;
      const page = rec["page"];
      const words = rec["words"];
      if (typeof page === "number" && Number.isInteger(page) && Array.isArray(words)) {
        const rawOpened = rec["openedAt"];
        const openedAt =
          typeof rawOpened === "number" && Number.isInteger(rawOpened) ? rawOpened : 0;
        const finished = rec["finished"] === true;
        const rawTotal = rec["totalPages"];
        const totalPages =
          typeof rawTotal === "number" && Number.isInteger(rawTotal) && rawTotal > 0
            ? rawTotal
            : null;
        const rawChapter = rec["chapterIndex"];
        const chapterIndex =
          typeof rawChapter === "number" && Number.isInteger(rawChapter) && rawChapter >= 0
            ? rawChapter
            : null;
        const rawParagraph = rec["paragraphIndex"];
        const paragraphIndex =
          typeof rawParagraph === "number" &&
          Number.isInteger(rawParagraph) &&
          rawParagraph >= 0
            ? rawParagraph
            : null;
        const rawCharOffset = rec["charOffset"];
        const charOffset =
          typeof rawCharOffset === "number" &&
          Number.isInteger(rawCharOffset) &&
          rawCharOffset >= 0
            ? rawCharOffset
            : null;
        const rawKind = rec["anchorKind"];
        const anchorKind = rawKind === "heading" || rawKind === "text" ? rawKind : null;
        const rawAtEnd = rec["atEnd"];
        const atEnd = typeof rawAtEnd === "boolean" ? rawAtEnd : null;
        return {
          page,
          words: new Set(words.filter((w): w is string => typeof w === "string")),
          openedAt,
          finished,
          totalPages,
          chapterIndex,
          paragraphIndex,
          charOffset,
          anchorKind,
          atEnd,
        };
      }
    }
    return makeReadingPlace();
  }

  savePlace(id: string, place: ReadingPlace): Promise<void> {
    let unsaved = ReadingStore.unsavedPlaces.get(this.storage);
    if (unsaved === undefined) {
      unsaved = new Map();
      ReadingStore.unsavedPlaces.set(this.storage, unsaved);
    }
    unsaved.set(id, place);
    this.emitChange(id);

    const payload: Record<string, unknown> = {
      page: place.page,
      words: [...place.words],
    };
    if (place.openedAt > 0) payload["openedAt"] = place.openedAt;
    if (place.finished) payload["finished"] = true;
    if (place.totalPages !== undefined && place.totalPages !== null) {
      payload["totalPages"] = place.totalPages;
    }
    if (place.chapterIndex !== undefined && place.chapterIndex !== null) {
      payload["chapterIndex"] = place.chapterIndex;
    }
    if (place.paragraphIndex !== undefined && place.paragraphIndex !== null) {
      payload["paragraphIndex"] = place.paragraphIndex;
    }
    if (place.charOffset !== undefined && place.charOffset !== null) {
      payload["charOffset"] = place.charOffset;
    }
    if (place.anchorKind !== undefined && place.anchorKind !== null) {
      payload["anchorKind"] = place.anchorKind;
    }
    if (place.atEnd !== undefined && place.atEnd !== null) {
      payload["atEnd"] = place.atEnd;
    }
    const encoded = JSON.stringify(payload);

    return this.enqueue(async () => {
      try {
        await this.storage.write(`place:${id}`, encoded);
        if (unsaved.get(id) === place) {
          unsaved.delete(id);
        }
      } catch (err: unknown) {
        if (unsaved.get(id) === place) {
          unsaved.delete(id);
        }
        this.emitChange(id);
        throw err;
      }
    });
  }

  async markOpened(id: string, now: number): Promise<void> {
    const existing = this.place(id);
    const restartFromBeginning = opensAtBeginning(existing);
    await this.savePlace(id, {
      page: restartFromBeginning ? 0 : existing.page,
      words: existing.words,
      openedAt: now,
      finished: existing.finished,
      totalPages: existing.totalPages ?? null,
      chapterIndex: restartFromBeginning ? null : (existing.chapterIndex ?? null),
      paragraphIndex: restartFromBeginning ? null : (existing.paragraphIndex ?? null),
      charOffset: restartFromBeginning ? null : (existing.charOffset ?? null),
      anchorKind: restartFromBeginning ? null : (existing.anchorKind ?? null),
      atEnd: restartFromBeginning ? false : (existing.atEnd ?? null),
    });
    await this.clearNew(id);
  }
}

export class ReadingVocabulary {
  static readonly knownStage = 3;

  readonly language: Language;
  private readonly stages = new Map<string, number>();
  private readonly phrases = new Map<string, string[][]>();

  constructor(records: Iterable<WordRecord>, language: Language = SPANISH) {
    this.language = language;
    for (const record of records) {
      const words = readingWords(record.w, this.language);
      if (words.length === 0) continue;
      const key = words.join(" ");
      const stage = record.ear.etapa;
      if (stage > (this.stages.get(key) ?? 0)) {
        this.stages.set(key, stage);
      }
      if (stage >= ReadingVocabulary.knownStage && words.length > 1) {
        const first = words[0];
        if (first !== undefined) {
          let list = this.phrases.get(first);
          if (list === undefined) {
            list = [];
            this.phrases.set(first, list);
          }
          list.push(words);
        }
      }
    }
    for (const list of this.phrases.values()) {
      list.sort((a, b) => b.length - a.length);
    }
  }

  stage(key: string): number {
    return this.stages.get(key) ?? 0;
  }

  private matches(words: readonly string[], start: number, phrase: readonly string[]): boolean {
    if (start + phrase.length > words.length) return false;
    for (let i = 0; i < phrase.length; i += 1) {
      if (words[start + i] !== phrase[i]) return false;
    }
    return true;
  }

  unknownCounts(words: readonly string[]): Map<string, number> {
    return this.classifyWords(words).unknown;
  }

  classifyWords(words: readonly string[]): {
    readonly known: Set<string>;
    readonly unknown: Map<string, number>;
  } {
    const known = new Set<string>();
    const unknown = new Map<string, number>();
    let i = 0;
    while (i < words.length) {
      const word = words[i];
      if (word === undefined) break;
      const candidates = this.phrases.get(word);
      const phrase = candidates?.find((p) => this.matches(words, i, p));
      if (phrase !== undefined) {
        known.add(phrase.join(" "));
        i += phrase.length;
        continue;
      }
      if (this.stage(word) >= ReadingVocabulary.knownStage) {
        known.add(word);
      } else {
        unknown.set(word, (unknown.get(word) ?? 0) + 1);
      }
      i += 1;
    }
    return { known, unknown };
  }
}

export interface ReadingCoverage {
  readonly known: number;
  readonly unknown: ReadonlyMap<string, number>;
}

export function readingCoverageTotal(coverage: ReadingCoverage): number {
  return coverage.known + coverage.unknown.size;
}

export function readingCoverage(body: string, vocabulary: ReadingVocabulary): ReadingCoverage {
  const known = new Set<string>();
  const unknown = new Map<string, number>();
  for (const line of readingLines(body)) {
    const words = readingWords(line, vocabulary.language);
    const result = vocabulary.classifyWords(words);
    for (const k of result.known) known.add(k);
    for (const [word, count] of result.unknown) {
      unknown.set(word, (unknown.get(word) ?? 0) + count);
    }
  }
  return { known: known.size, unknown };
}

export function meetsReadingCoverage(coverage: ReadingCoverage): boolean {
  if (coverage.known < 0) return false;
  const total = readingCoverageTotal(coverage);
  if (total <= 0) return false;
  const unknownCount = coverage.unknown.size;
  if (unknownCount === 0) return true;
  if (unknownCount * 100 <= total * 2) return true;
  return unknownCount <= MAX_STORY_NEW_WORDS && unknownCount * 100 <= total * 10;
}

const READING_BANDS = new Set(["A2", "B1", "B2", "C1", "C2"]);

export function tracksReading(progress: ProgressStore): boolean {
  const band = progress.levelResult?.["cefr"];
  return typeof band === "string" && READING_BANDS.has(band);
}

export function readingProgress(
  text: ReadingText,
  place: ReadingPlace,
  language: Language = SPANISH,
): { readonly page: number; readonly totalPages: number; readonly minutesLeft: number } {
  const savedTotal = place.totalPages ?? null;
  if (savedTotal !== null && savedTotal > 0) {
    const clampedIndex = Math.max(0, Math.min(place.page, savedTotal - 1));
    const totalWords = readingWords(text.body, language).length;
    const remainingWords =
      totalWords <= 0 ? 0 : Math.ceil((totalWords * (savedTotal - clampedIndex)) / savedTotal);
    const minutesLeft = remainingWords <= 0 ? 1 : Math.floor((remainingWords + 119) / 120);
    return {
      page: clampedIndex + 1,
      totalPages: savedTotal,
      minutesLeft,
    };
  }
  const lines = readingLines(text.body);
  const totalPages =
    lines.length === 0 ? 1 : Math.floor((lines.length + READING_PAGE_SIZE - 1) / READING_PAGE_SIZE);
  const clampedIndex = Math.max(0, Math.min(place.page, totalPages - 1));
  let remainingWords = 0;
  for (const line of lines.slice(clampedIndex * READING_PAGE_SIZE)) {
    remainingWords += readingWords(line, language).length;
  }
  const minutesLeft = remainingWords <= 0 ? 1 : Math.floor((remainingWords + 119) / 120);
  return {
    page: clampedIndex + 1,
    totalPages,
    minutesLeft,
  };
}

export function sortShelfByRecent(
  texts: readonly ReadingText[],
  placeOf: (id: string) => ReadingPlace,
): ReadingText[] {
  const indexed = texts.map((text, index) => ({
    index,
    text,
    openedAt: placeOf(text.id).openedAt,
  }));
  indexed.sort((a, b) => {
    if (b.openedAt !== a.openedAt) return b.openedAt - a.openedAt;
    return a.index - b.index;
  });
  return indexed.map((item) => item.text);
}

export function keepReadingBook(
  texts: readonly ReadingText[],
  placeOf: (id: string) => ReadingPlace,
  hasRead: (id: string) => boolean,
): ReadingText | null {
  for (const text of sortShelfByRecent(texts, placeOf)) {
    if (text.generated) continue;
    const place = placeOf(text.id);
    if (place.openedAt > 0) {
      if (!place.finished) return text;
    } else if (place.page > 0 && !place.finished && !hasRead(text.id)) {
      return text;
    }
  }
  return null;
}

export function keepReadingEyebrow(chapter = 1, chapterCount = 1): string {
  return chapterCount > 1 ? `Keep reading · Chapter ${String(chapter)}` : "Keep reading";
}
