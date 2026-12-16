import {
  checkKeys, freezeJson, isSafeSegment, list, object, own, readJson, readOptionalJson,
  segment, string, strings, stringMap, type Fields, type ReadText,
} from './read-text';

const GAME_KEYS = 'format id tipo scene next goal note stake dots bien callado cam beats final leer items'.split(' ');
const LINE_TEXT = ['title', 'place', 'nota'];
const LINE_LISTS = ['focus_words', 'back_again', 'also_heard', 'item_words'];
const LINE_MAPS = ['names', 'palabras'];
const LINE_KEYS = ['format', 'id', 'lang', 'extends', 'clips', ...LINE_TEXT, ...LINE_LISTS, ...LINE_MAPS];
const STORY_KEYS = 'id title place scene tipo next nota goal stake note dots bien callado cam focus_words back_again also_heard names palabras clips beats final leer items'.split(' ');
const MAX_DEPTH = 8;
const EMPTY_WORDS: Readonly<Record<string, string>> = Object.freeze({});

export function isSafeSplitStoryId(id: unknown): id is string {
  return isSafeSegment(id) && id !== 'words';
}

function storyId(id: unknown, path: string): string {
  if (!isSafeSplitStoryId(id)) throw new TypeError(`${path} has an unsafe or reserved story ID`);
  return id;
}

function parentLanguage(data: Fields, lang: string, path: string): string | null {
  const value = data['extends'];
  if (value === undefined || value === null) return null;
  const parent = segment(value, `${path}.extends`);
  if (parent === lang) throw new TypeError(`${path} has circular extends`);
  return parent;
}

function requireFormat(data: Fields, format: string, path: string): void {
  if (data['format'] !== format) throw new TypeError(`${path} must use ${format}`);
}

export interface WordTableLayer {
  readonly lang: string;
  readonly extendsLang: string | null;
  readonly words: Readonly<Record<string, string>>;
}

export function parseWordTableFile(value: unknown, path = 'words', lang?: string): WordTableLayer {
  const data = object(value, path);
  requireFormat(data, 'coqui.words.v1', path);
  checkKeys(data, ['format', 'lang', 'extends', 'words'], path);
  const actual = segment(data['lang'], `${path}.lang`);
  if (lang !== undefined && actual !== lang) throw new TypeError(`${path} has mismatched language`);
  const parent = parentLanguage(data, actual, path);
  const words = parent !== null && !Object.hasOwn(data, 'words')
    ? EMPTY_WORDS
    : stringMap(data['words'], `${path}.words`);
  return { lang: actual, extendsLang: parent, words };
}

export function parseWordTable(value: unknown, path = 'words', lang?: string): Readonly<Record<string, string>> {
  return parseWordTableFile(value, path, lang).words;
}

export function resolveTestedWord(id: string, storyWords: Fields | null = null, words = EMPTY_WORDS): string {
  const local = storyWords === null ? undefined : own(storyWords, id);
  if (typeof local === 'string' && local !== '') return local;
  return own(words, id) || id;
}

interface LineLayer {
  readonly id: string;
  readonly lang: string;
  readonly extendsLang: string | null;
  readonly data: Fields;
  readonly path: string;
}

function parseLines(value: unknown, path: string, id?: string, lang?: string): LineLayer {
  const data = object(value, path);
  requireFormat(data, 'coqui.lines.v1', path);
  checkKeys(data, LINE_KEYS, path);
  const actualId = storyId(data['id'], `${path}.id`);
  const actualLang = segment(data['lang'], `${path}.lang`);
  if (id !== undefined && actualId !== id) throw new TypeError(`${path} has mismatched story ID`);
  if (lang !== undefined && actualLang !== lang) throw new TypeError(`${path} has mismatched language`);
  return { id: actualId, lang: actualLang, extendsLang: parentLanguage(data, actualLang, path), data, path };
}

function requireCompleteLines(layer: LineLayer): void {
  string(layer.data['title'], `${layer.path}.title`);
  object(layer.data['clips'], `${layer.path}.clips`);
}

function mergeLayers(base: LineLayer, overlay: LineLayer): Fields {
  requireCompleteLines(base);
  const out: Record<string, unknown> = { ...base.data, lang: overlay.lang };
  delete out['extends'];
  const { data, path } = overlay;
  for (const key of LINE_TEXT) {
    if (Object.hasOwn(data, key)) out[key] = string(data[key], `${path}.${key}`);
  }
  for (const key of LINE_LISTS) {
    if (Object.hasOwn(data, key)) out[key] = strings(data[key], `${path}.${key}`);
  }
  for (const key of LINE_MAPS) {
    if (!Object.hasOwn(data, key)) continue;
    out[key] = {
      ...stringMap(own(base.data, key) ?? {}, `${base.path}.${key}`),
      ...stringMap(data[key], `${path}.${key}`),
    };
  }
  if (Object.hasOwn(data, 'clips')) {
    const clips = new Map(Object.entries(object(base.data['clips'], `${base.path}.clips`)));
    for (const [id, value] of Object.entries(object(data['clips'], `${path}.clips`))) {
      const existing = clips.get(id);
      const fields = new Map(Object.entries(object(existing ?? {}, `${base.path}.clips.${id}`)));
      for (const [key, field] of Object.entries(object(value, `${path}.clips.${id}`))) {
        if (field === null) fields.delete(key);
        else fields.set(key, field);
      }
      clips.set(id, Object.fromEntries(fields));
    }
    out['clips'] = Object.fromEntries(clips);
  }
  return out;
}

export function mergeSplitLines(base: unknown, overlay: unknown): Fields {
  const source = parseLines(base, 'base lines');
  return mergeLayers(source, parseLines(overlay, 'overlay lines', source.id));
}

export function joinSplitStory(
  gameValue: unknown,
  linesValue: unknown,
  { gamePath = 'game', linesPath = 'lines', expectedLang, wordTable = EMPTY_WORDS }: {
    readonly gamePath?: string;
    readonly linesPath?: string;
    readonly expectedLang?: string;
    readonly wordTable?: Readonly<Record<string, string>>;
  } = {},
): Fields {
  const game = object(gameValue, gamePath);
  requireFormat(game, 'coqui.game.v1', gamePath);
  checkKeys(game, GAME_KEYS, gamePath);
  const id = storyId(game['id'], `${gamePath}.id`);
  const layer = parseLines(linesValue, linesPath, id, expectedLang);
  requireCompleteLines(layer);
  const lines = layer.data;
  const fields = new Map<string, unknown>();
  for (const key of STORY_KEYS) {
    if (Object.hasOwn(game, key)) fields.set(key, game[key]);
    else if (Object.hasOwn(lines, key)) fields.set(key, lines[key]);
  }

  const hasItems = Object.hasOwn(game, 'items');
  if (hasItems !== Object.hasOwn(lines, 'item_words')) {
    throw new TypeError(`${linesPath}: items and item_words must appear together`);
  }
  if (hasItems) {
    const items = list(game['items'], `${gamePath}.items`);
    const words = strings(lines['item_words'], `${linesPath}.item_words`);
    if (items.length !== words.length) throw new TypeError(`${linesPath}: item_words length mismatch`);
    fields.set('items', items.map((value, i) => {
      const item = object(value, `${gamePath}.items[${String(i)}]`);
      if (Object.hasOwn(item, 'w')) throw new TypeError(`${gamePath}: split items cannot contain w`);
      return { w: words[i], ...item };
    }));
  }
  if (Object.keys(wordTable).length > 0) {
    const words = new Map(Object.entries(wordTable));
    for (const [key, value] of Object.entries(object(lines['palabras'] ?? {}, `${linesPath}.palabras`))) {
      if (typeof value === 'string' && (value !== '' || !words.has(key))) words.set(key, value);
    }
    fields.set('palabras', Object.fromEntries(words));
  }
  return Object.fromEntries(fields);
}

export interface SplitWordTable {
  readonly words: Readonly<Record<string, string>>;
  /** Base language first, requested language last. */
  readonly languageChain: readonly string[];
}

export interface SplitStory {
  readonly story: Fields;
  /** Index of the layer that last changed the clip's spoken text. */
  readonly clipTextOwners: ReadonlyMap<string, number>;
  readonly languageChain: readonly string[];
}

function visit(chain: Set<string>, lang: string): void {
  if (chain.has(lang)) throw new TypeError(`Circular extends involving ${lang}`);
  if (chain.size >= MAX_DEPTH) throw new TypeError(`Extends depth exceeds ${String(MAX_DEPTH)}`);
  chain.add(lang);
}

export class SplitStoryLoader {
  readonly #read: ReadText;

  constructor(readText: ReadText) {
    this.#read = readText;
  }

  async loadWords(lang: string): Promise<SplitWordTable> {
    segment(lang, 'language');
    const chain = new Set<string>();
    const layers: WordTableLayer[] = [];
    let next: string | null = lang;
    while (next !== null) {
      visit(chain, next);
      const path: string = `content/lines/${next}/words.json`;
      const value = layers.length === 0 ? await readOptionalJson(this.#read, path) : await readJson(this.#read, path);
      if (value === undefined) break;
      const layer = parseWordTableFile(value, path, next);
      layers.unshift(layer);
      next = layer.extendsLang;
    }
    return {
      words: Object.freeze(Object.fromEntries(layers.flatMap((layer) => Object.entries(layer.words)))),
      languageChain: Object.freeze([...chain].reverse()),
    };
  }

  async load(id: string, lang: string, wordTable?: SplitWordTable): Promise<SplitStory> {
    const loaded = await this.loadIfGameExists(id, lang, wordTable);
    if (loaded === null) throw new TypeError(`Missing content/games/${id}.json`);
    return loaded;
  }

  /** Returns null only when the shared game could not be read. A missing translation is an error. */
  async loadIfGameExists(id: string, lang: string, wordTable?: SplitWordTable): Promise<SplitStory | null> {
    storyId(id, 'story');
    segment(lang, 'language');
    const gamePath = `content/games/${id}.json`;
    const gameValue = await readOptionalJson(this.#read, gamePath);
    if (gameValue === undefined) return null;
    const game = object(gameValue, gamePath);
    if (game['id'] !== id) throw new TypeError(`${gamePath} has mismatched story ID`);
    const table = wordTable ?? await this.loadWords(lang);
    const chain = table.languageChain;
    if (chain.length === 0 || chain.at(-1) !== lang || chain.length > MAX_DEPTH) {
      throw new TypeError('Invalid word table language chain');
    }
    const visited = new Set<string>();
    for (const code of chain) visit(visited, segment(code, 'language chain'));
    const root = chain[0] ?? lang;
    const layers = [await this.#readLines(id, root)];
    let parent = layers[0]?.extendsLang ?? null;
    while (parent !== null) {
      visit(visited, parent);
      const layer = await this.#readLines(id, parent);
      layers.unshift(layer);
      parent = layer.extendsLang;
    }
    let merged = layers[0];
    if (merged === undefined) throw new TypeError('Missing base story lines');
    const languageChain = layers.map((layer) => layer.lang);
    const owners = new Map<string, number>();
    const update = (layer: LineLayer, index: number) => {
      const before = object(merged?.data['clips'] ?? {}, 'story clips');
      for (const [key, value] of Object.entries(object(layer.data['clips'] ?? {}, `${layer.path}.clips`))) {
        const fields = object(value, `${layer.path}.clips.${key}`);
        const previous = own(before, key);
        if (!owners.has(key) || (Object.hasOwn(fields, 'text') &&
          fields['text'] !== (previous === undefined ? undefined : object(previous, 'story clip')['text']))) {
          owners.set(key, index);
        }
      }
    };
    update(merged, 0);
    for (const layer of layers.slice(1)) {
      update(layer, languageChain.indexOf(layer.lang));
      merged = { ...layer, data: mergeLayers(merged, layer) };
    }
    for (const [index, code] of chain.entries()) {
      if (index === 0) continue;
      languageChain.push(code);
      const path = `content/lines/${code}/${id}.json`;
      const value = await readOptionalJson(this.#read, path);
      if (value === undefined) continue;
      const layer = parseLines(value, path, id, code);
      if (layer.extendsLang !== null && layer.extendsLang !== chain[index - 1]) {
        throw new TypeError(`${path} has mismatched extends`);
      }
      update(layer, languageChain.length - 1);
      merged = { ...layer, data: mergeLayers(merged, layer) };
    }
    const story = joinSplitStory(game, merged.data, {
      expectedLang: merged.lang, wordTable: table.words, gamePath, linesPath: merged.path,
    });
    return { story: freezeJson(story), clipTextOwners: owners, languageChain: Object.freeze(languageChain) };
  }

  async #readLines(id: string, lang: string): Promise<LineLayer> {
    const path = `content/lines/${lang}/${id}.json`;
    return parseLines(await readJson(this.#read, path), path, id, lang);
  }
}
