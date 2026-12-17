import {
  normalizeForLanguage, parseBook, parseCallBrief, parseLevelItem, parsePlace, parseRepasoData,
  parseReviewPair, parseStoryMeta, parseWordPictureIndex, SPANISH, WORD_PICTURE_INDEX_PATH,
  WordPictureIndex, type Book, type CallBrief, type CallsCatalog, type ClipInfo, type CourseCatalog,
  type HeardLine, type Language, type LanguageCatalog, type LevelItem, type MinAppCatalog,
  type Place, type RepasoCatalog, type RepasoData, type ReviewPair, type StoryMeta,
  type WordPictureCatalog, type WordTableCatalog,
} from '@coqui/contracts';
import {
  freezeJson, isObject, isSafeSegment, list, nonempty, object, own, parseLanguage, readJson,
  readOptionalJson, segment, string, strings, stringMap, type Fields, type ReadText,
} from './read-text';
import { isSafeSplitStoryId, resolveTestedWord, SplitStoryLoader, type SplitStory, type SplitWordTable } from './split-story';

interface Line {
  readonly who: string;
  readonly text: string;
  readonly habla: string | null;
  readonly dialects?: readonly string[];
  readonly allowBare?: boolean;
}

interface Recording {
  readonly startMs: number;
  readonly endMs: number;
  readonly url: string;
}

interface CourseAudio {
  readonly ready: boolean;
  readonly recordings: ReadonlyMap<string, Recording>;
}

interface CatalogState {
  readonly language: Language;
  readonly wordTable: SplitWordTable;
  readonly minApp: number | null;
  readonly places: readonly Place[];
  readonly metas: ReadonlyMap<string, StoryMeta>;
  readonly pairs: readonly ReviewPair[];
  readonly pairExact: ReadonlyMap<string, ReviewPair>;
  readonly pairNormalized: ReadonlyMap<string, ReviewPair>;
  readonly levelItems: readonly LevelItem[];
  readonly calls: ReadonlyMap<string, readonly CallBrief[]>;
  readonly fixed: Readonly<Record<string, string>>;
  readonly goodbye: readonly string[];
  readonly written: ReadonlyMap<string, Line>;
  readonly alone: ReadonlyMap<string, Line>;
  readonly audio: CourseAudio;
  readonly repaso: RepasoData | null;
  readonly wordPictureIndex: WordPictureIndex;
}

function minApp(value: unknown, path: string): number | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new TypeError(`${path}.minApp must be a non-negative integer`);
  }
  return value;
}

function parseCalls(data: unknown, language: Language): ReadonlyMap<string, readonly CallBrief[]> {
  const places = object(data, 'datos/llamadas.json');
  const seen = new Set<string>();
  return new Map(Object.entries(places).map(([place, entry]) => {
    const multi = Array.isArray(entry);
    const rows = multi ? list(entry, `calls.${place}`) : [entry];
    const calls = rows.map((value, index) => {
      const path = `calls.${place}[${String(index)}]`;
      const raw = object(value, path);
      if (multi) {
        const minutes = raw['minutos'];
        if (typeof minutes !== 'number' || !Number.isSafeInteger(minutes) || minutes <= 0) {
          throw new TypeError(`${path}.minutos must be a positive integer`);
        }
        if (raw['id'] != null) nonempty(raw['id'], `${path}.id`);
      }
      const strings = [raw['agentId'], raw['agentid']].map((value) => value == null ? '' : string(value, `${path}.agentId`));
      const agent = strings.find((id) => id.trim() !== '') ?? language.callAgentId;
      const call = parseCallBrief(place, raw, agent);
      if (seen.has(call.id)) throw new TypeError(`Duplicate call ID ${call.id}`);
      if (!multi && !call.isMain) throw new TypeError(`${path} must be the main call`);
      seen.add(call.id);
      return Object.freeze(call);
    });
    if (calls.filter((call) => call.isMain).length > 1) throw new TypeError(`Multiple main calls for ${place}`);
    return [place, Object.freeze(calls)] as const;
  }));
}

function clipKey(id: string): boolean {
  const parts = id.split('/');
  return parts.length <= 2 && parts.every(isSafeSegment);
}

function collectLines(value: unknown, split?: SplitStory): ReadonlyMap<string, Line> {
  const lines = new Map<string, Line>();
  if (!isObject(value)) return lines;
  for (const [id, clip] of Object.entries(value)) {
    if (!clipKey(id) || !isObject(clip)) continue;
    const owner = split?.clipTextOwners.get(id);
    lines.set(id, {
      who: typeof clip['who'] === 'string' ? clip['who'] : '',
      text: typeof clip['text'] === 'string' ? clip['text'] : '',
      habla: typeof clip['habla'] === 'string' ? clip['habla'] : null,
      ...(split === undefined || owner === undefined ? {} : {
        dialects: split.languageChain.slice(owner).reverse(),
        allowBare: owner === 0,
      }),
    });
  }
  return lines;
}

function recordings(ready: unknown, marks: unknown, dialect?: string): Map<string, Recording> {
  const clips = new Map<string, Recording>();
  if (ready === undefined) return clips;
  const readyObject = object(ready, 'audio ready');
  const timings = object(marks ?? {}, 'audio marks');
  const rawVersion = readyObject['v'];
  const version = typeof rawVersion === 'string' || typeof rawVersion === 'number' ? rawVersion || '0' : '0';
  const scope = dialect === undefined ? '' : `${dialect}/`;
  for (const rawId of strings(readyObject['clips'] ?? [], 'audio ready clips')) {
    if (!clipKey(rawId)) continue;
    const id = scope !== '' && rawId.startsWith(scope) ? rawId.slice(scope.length) : rawId;
    if (scope !== '' && !isSafeSegment(id)) continue;
    const time = own(timings, rawId) ?? own(timings, id) ?? own(timings, `${scope}${id}`);
    if (!Array.isArray(time)) continue;
    const [start, end] = time as readonly unknown[];
    if (typeof start !== 'number' || typeof end !== 'number' || !Number.isFinite(start) || !Number.isFinite(end)) continue;
    clips.set(`${scope}${id}`, {
      startMs: Math.trunc(start), endMs: Math.trunc(end),
      url: `audio/${scope}${id}.mp3?v=${encodeURIComponent(version)}`,
    });
  }
  return clips;
}

export class ContentCatalog implements CourseCatalog, LanguageCatalog, MinAppCatalog, CallsCatalog,
  WordTableCatalog, RepasoCatalog, WordPictureCatalog {
  readonly #read: ReadText;
  readonly #split: SplitStoryLoader;
  readonly #stories = new Map<string, Promise<Fields>>();
  readonly #books = new Map<string, Promise<Book | null>>();
  readonly #lines = new Map<string, Line>();
  readonly #heard = new Map<string, readonly { id: string; text: string; normalized: string }[]>();
  #initialization: Promise<void> | undefined;
  #state: CatalogState | undefined;

  constructor(readText: ReadText) {
    this.#read = readText;
    this.#split = new SplitStoryLoader(readText);
  }

  get loaded(): boolean { return this.#state !== undefined; }
  get language(): Language { return this.#state?.language ?? SPANISH; }
  get minApp(): number | null { return this.#state?.minApp ?? null; }
  get places(): readonly Place[] { return this.#state?.places ?? []; }
  get pairs(): readonly ReviewPair[] { return this.#state?.pairs ?? []; }
  get levelItems(): readonly LevelItem[] { return this.#state?.levelItems ?? []; }
  get goodbyeWords(): readonly string[] { return this.#state?.goodbye ?? []; }
  get wordTable(): Readonly<Record<string, string>> { return this.#state?.wordTable.words ?? {}; }
  get languageInheritanceChain(): readonly string[] { return this.#state?.wordTable.languageChain ?? []; }
  get repaso(): RepasoData | null { return this.#state?.repaso ?? null; }
  get wordPictureIndex(): WordPictureIndex { return this.#state?.wordPictureIndex ?? WordPictureIndex.empty; }

  load(): Promise<void> {
    this.#initialization ??= this.#load().catch((error: unknown) => {
      this.#initialization = undefined;
      throw error;
    });
    return this.#initialization;
  }

  async #load(): Promise<void> {
    const course = object(await this.#json('datos/curso.json'), 'datos/curso.json');
    const language = course['idioma'] == null ? SPANISH : parseLanguage(course['idioma'], 'curso.idioma');
    const minimum = minApp(course['minApp'], 'curso');
    const places = freezeJson(list(course['lugares'], 'curso.lugares').map(parsePlace));
    const metas = new Map(Object.entries(object(course['cuentos'], 'curso.cuentos')).map(([id, value]) => {
      if (!isSafeSplitStoryId(id)) throw new TypeError('Unsafe or reserved course story ID');
      const meta = object(value, `curso.cuentos.${id}`);
      minApp(meta['minApp'], `curso.cuentos.${id}`);
      return [id, Object.freeze(parseStoryMeta(id, meta))];
    }));
    const table = await this.#split.loadWords(language.code);
    const sets = strings(course['cual'] ?? [], 'curso.cual');
    const [level, calls, fixedValue, audio, repaso, wordPictureIndex, alone, ...reviews] = await Promise.all([
      this.#json('datos/nivel.json'),
      this.#json('datos/llamadas.json'),
      this.#json('datos/fijos.json'),
      this.#audio(table.languageChain),
      this.#optionalParsed('datos/repaso.json', parseRepasoData, ['v', 'frases', 'palabras']),
      this.#optionalParsed(WORD_PICTURE_INDEX_PATH, parseWordPictureIndex, ['v', 'palabras']),
      this.#readStory('palabras-solas', language, table).catch(() => null),
      ...sets.map((id) => this.#readStory(id, language, table)),
    ]);
    const fixed = object(fixedValue, 'datos/fijos.json');
    const pairs = freezeJson(reviews.flatMap(({ story }) => {
      const scene = string(story['scene'], 'review scene');
      return list(story['items'], 'review items').map((entry) => parseReviewPair(entry, scene));
    }));
    const pairNormalized = new Map<string, ReviewPair>();
    for (const pair of pairs) {
      const key = normalizeForLanguage(language, pair.word);
      if (!pairNormalized.has(key)) pairNormalized.set(key, pair);
    }
    const state: CatalogState = {
      language, wordTable: table, minApp: minimum, places, metas, pairs, pairNormalized,
      pairExact: new Map(pairs.map((pair) => [pair.word, pair])),
      levelItems: freezeJson(list(level, 'datos/nivel.json').map(parseLevelItem)),
      calls: parseCalls(calls, language), fixed: stringMap(fixed['clips'], 'fijos.clips'),
      goodbye: Object.freeze(strings(fixed['despedidas'] ?? [], 'fijos.despedidas')),
      written: collectLines(fixed['lineas']), alone: alone?.lines ?? new Map(), audio, repaso,
      wordPictureIndex: wordPictureIndex ?? WordPictureIndex.empty,
    };
    for (const [index, review] of reviews.entries()) {
      this.#rememberLines(review.lines);
      const id = sets[index];
      if (id !== undefined) this.#stories.set(id, Promise.resolve(review.story));
    }
    this.#state = state;
  }

  meta(id: string): StoryMeta | null {
    return this.#state?.metas.get(id) ?? null;
  }

  story(id: string): Promise<Fields> {
    if (!isSafeSplitStoryId(id)) return Promise.reject(new TypeError('Unsafe or reserved story ID'));
    const existing = this.#stories.get(id);
    if (existing !== undefined) return existing;
    if (this.#state === undefined) return this.load().then(() => this.story(id));
    const reading = this.#readStory(id, this.#state.language, this.#state.wordTable)
      .then(({ story, lines }) => {
        this.#rememberLines(lines);
        return story;
      }).catch((error: unknown) => {
        this.#stories.delete(id);
        throw error;
      });
    this.#stories.set(id, reading);
    return reading;
  }

  book(id: string): Promise<Book | null> {
    if (!isSafeSplitStoryId(id)) return Promise.resolve(null);
    const existing = this.#books.get(id);
    if (existing !== undefined) return existing;
    const read = this.#json(`libros/${id}.json`).then((value) => {
      const book = parseBook(value);
      if (book.id !== id) throw new TypeError(`Mismatched book ID: ${id}`);
      return freezeJson(book);
    }).catch(() => null);
    this.#books.set(id, read);
    return read;
  }

  pairFor(word: string): ReviewPair | null {
    return this.#state?.pairExact.get(word) ??
      this.#state?.pairNormalized.get(normalizeForLanguage(this.language, word)) ?? null;
  }

  callsFor(placeId: string): readonly CallBrief[] {
    return this.#state?.calls.get(placeId) ?? [];
  }

  callFor(placeId: string): CallBrief | null {
    const calls = this.callsFor(placeId);
    return calls.find((call) => call.isMain) ?? calls[0] ?? null;
  }

  fixedClip(role: string): string {
    const id = own(this.#state?.fixed ?? {}, role);
    if (id === undefined) throw new TypeError(`Unknown fixed clip role: ${role}`);
    return id;
  }

  resolveWord(testedId: string, storyPalabras: Fields | null = null): string {
    return resolveTestedWord(testedId, storyPalabras, this.wordTable);
  }

  clip(id: string): ClipInfo | null {
    const state = this.#state;
    if (state === undefined || !clipKey(id)) return null;
    const line = this.#lines.get(id) ?? state.alone.get(id) ?? state.written.get(id);
    const { recordings: recorded } = state.audio;
    let audio: Recording | undefined;
    if (!id.includes('/')) {
      for (const dialect of line?.dialects ?? [...this.languageInheritanceChain].reverse()) {
        audio = recorded.get(`${dialect}/${id}`);
        if (audio !== undefined) break;
      }
    }
    if (audio === undefined && line?.allowBare !== false) audio = recorded.get(id);
    if (audio === undefined) return null;
    return { id, who: line?.who ?? '', text: line?.text ?? '', habla: line?.habla ?? null, ...audio };
  }

  async linesWith(word: string, storyIds: Iterable<string>, max = 5): Promise<readonly HeardLine[]> {
    const played = new Set(storyIds);
    const search = normalizeForLanguage(this.language, word);
    const groups: HeardLine[][] = [];
    for (const id of this.places.flatMap((place) => place.stories)) {
      if (!played.has(id)) continue;
      let story: Fields;
      try { story = await this.story(id); } catch { continue; }
      const matches = this.#storyLines(id, story).filter((line) =>
        line.normalized.includes(search) && (this.#state?.audio.ready === false || this.clip(line.id) !== null),
      );
      groups.push(matches.map((line) => ({
        storyId: id, storyTitle: this.meta(id)?.title ?? '', clipId: line.id, text: line.text,
      })));
    }
    const heard: HeardLine[] = [];
    const seen = new Set<string>();
    for (let round = 0; heard.length < max && groups.some((group) => round < group.length); round++) {
      for (const group of groups) {
        const line = group[round];
        if (line === undefined) continue;
        const key = normalizeForLanguage(this.language, line.text);
        if (seen.has(key)) continue;
        seen.add(key);
        heard.push(line);
        if (heard.length >= max) break;
      }
    }
    return heard;
  }

  #storyLines(id: string, story: Fields) {
    const existing = this.#heard.get(id);
    if (existing !== undefined) return existing;
    const clips = collectLines(story['clips']);
    const order = new Set([...strings(story['leer'] ?? [], 'story.leer'), ...clips.keys()]);
    const lines = [];
    for (const clipId of order) {
      const text = clips.get(clipId)?.text;
      if (text) lines.push({ id: clipId, text, normalized: normalizeForLanguage(this.language, text) });
    }
    this.#heard.set(id, lines);
    return lines;
  }

  async #readStory(id: string, language: Language, table: SplitWordTable) {
    segment(id, 'story ID');
    const split = await this.#split.loadIfGameExists(id, language.code, table);
    if (split !== null) return { story: split.story, lines: collectLines(split.story['clips'], split) };
    if (language.code !== 'es') throw new TypeError(`Missing story ${id} for ${language.code}`);
    const path = `cuentos/${id}.json`;
    const story = freezeJson(object(await this.#json(path), path));
    if (story['id'] !== id) throw new TypeError(`${path} has mismatched story ID`);
    return { story, lines: collectLines(story['clips']) };
  }

  #rememberLines(lines: ReadonlyMap<string, Line>): void {
    for (const [id, line] of lines) {
      if (!this.#lines.has(id)) this.#lines.set(id, line);
    }
  }

  async #audio(chain: readonly string[]): Promise<CourseAudio> {
    const [ready, marks, ...layers] = await Promise.all([
      this.#optionalObject('audio/ready.json'),
      this.#json('audio/marcas.json'),
      ...chain.map(async (dialect) => {
        const [ready, marks] = await Promise.all([
          readOptionalJson(this.#read, `historia/audio/${dialect}/ready.json`),
          readOptionalJson(this.#read, `historia/audio/${dialect}/marcas.json`),
        ]);
        return { ready: ready !== undefined, recordings: recordings(ready, marks, dialect) };
      }),
    ]);
    return {
      ready: ready !== null || layers.some((layer) => layer.ready),
      recordings: new Map([
        ...recordings(ready ?? undefined, marks),
        ...layers.flatMap((layer) => [...layer.recordings]),
      ]),
    };
  }

  #json(path: string): Promise<unknown> {
    return readJson(this.#read, `historia/${path}`);
  }

  async #optionalObject(path: string): Promise<Fields | null> {
    try { return freezeJson(object(await this.#json(path), path)); } catch { return null; }
  }

  async #optionalParsed<T extends object>(
    path: string, parse: (raw: unknown) => T, legacyKeys: readonly string[],
  ): Promise<T | null> {
    const raw = await this.#optionalObject(path);
    if (raw === null) return null;
    try {
      const parsed = parse(raw);
      // Temporary bridge while features migrate to the shared parsers. Review copies
      // the frozen JSON fields with Object.entries, so those fields must be enumerable.
      Object.defineProperties(parsed, Object.fromEntries(legacyKeys.map((key) => [
        key, { value: raw[key], enumerable: true, writable: false, configurable: false },
      ])));
      return parsed;
    } catch {
      return null;
    }
  }
}
