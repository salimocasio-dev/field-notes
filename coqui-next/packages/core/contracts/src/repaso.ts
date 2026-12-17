// repaso.dart: Repaso as games, the data (what the app reads from `historia/datos/repaso.json`),
// its parser, and the two rules the data needs (a finished story, a sentence's words).
// The serving rules are in repaso-serving.ts. Dart's `FormatException`, casts and
// `ArgumentError` are `TypeError` here.
import type { CourseCatalog } from './course';
import {
  jsonInt,
  jsonMap,
  jsonStrings,
  optionalString,
  requireArray,
  requireRecord,
  requireString,
} from './json';
import { SPANISH, normalizeForLanguage, type Language } from './language';
import type { ProgressStore } from './progress-store';

// repaso.dart: RepasoGame
export const REPASO_GAMES = [
  /** ¿Cuál? picks the matching picture. */
  'cual',
  /** ¿Qué significa? picks the English meaning. */
  'meaning',
  /** ¿Qué oyes? picks the spoken word tile. */
  'hear',
  /** ¿Dónde? and match: pair words or pictures. */
  'match',
  /** Dilo: speak the line. */
  'say',
  /** Arma la frase: build the sentence from tiles. */
  'build',
] as const;
/** The individual Repaso game modes that can be offered for a word. */
export type RepasoGame = (typeof REPASO_GAMES)[number];

// repaso.dart: RepasoGame.needsMeaning
/** Whether the game requires a non-empty English meaning. */
export function needsMeaningRepasoGame(game: RepasoGame): boolean {
  return game === 'meaning';
}

// repaso.dart: RepasoGame.isScored
/** Whether the game scores the ear skill in Repaso. */
export function isScoredRepasoGame(game: RepasoGame): boolean {
  return game === 'cual' || game === 'meaning' || game === 'hear';
}

// repaso.dart: RepasoScoring
/**
 * How a word's Ear is scored (`puntua`): by ¿Cuál? and ¿Qué oyes?, by ¿Qué oyes? only, or
 * by no game. A word with a picture pair is `cual` in the file.
 */
export type RepasoScoring = 'cual' | 'queOyes' | 'none';

// repaso.dart: _scoring
function parseScoring(value: unknown): RepasoScoring {
  if (value === 'cual') return 'cual';
  if (value === 'que_oyes') return 'queOyes';
  return 'none';
}

// repaso.dart: RepasoSentence
/**
 * A recorded sentence ("frases" of the file). `tokens`: its words, lower case, no
 * punctuation, the speaker tag left out. `forbidden` (`prohibidas`): the tracked words
 * that are in it. `picture` (`img`): its book picture when the readers judged that it
 * shows the sentence. `forHearing` (`oyes`): usable for ¿Qué oyes?; `forBuilding`
 * (`arma`): usable for Arma la frase.
 */
export interface RepasoSentence {
  readonly clip: string;
  readonly story: string;
  readonly text: string;
  readonly tokens: readonly string[];
  readonly forbidden: readonly string[];
  readonly picture: string | null;
  readonly forHearing: boolean;
  readonly forBuilding: boolean;
}

// repaso.dart: RepasoSentence.fromJson
export function parseRepasoSentence(json: unknown): RepasoSentence {
  const j = requireRecord(json, 'RepasoSentence');
  return Object.freeze({
    clip: requireString(j['clip'], 'RepasoSentence.clip'),
    story: requireString(j['cuento'], 'RepasoSentence.cuento'),
    text: requireString(j['text'], 'RepasoSentence.text'),
    tokens: Object.freeze(jsonStrings(j['tokens'])),
    forbidden: Object.freeze(jsonStrings(j['prohibidas'])),
    picture: optionalString(j['img'], 'RepasoSentence.img'),
    forHearing: j['oyes'] === true,
    forBuilding: j['arma'] === true,
  });
}

// repaso.dart: RepasoPairLine
/**
 * One sentence of a word's ¿Cuál? (`cual`): the word's picture pair with this sentence.
 * `story` is null for the pair's own sentence (always there).
 */
export interface RepasoPairLine {
  readonly clip: string;
  readonly text: string;
  readonly story: string | null;
}

// repaso.dart: RepasoPairLine.fromJson
export function parseRepasoPairLine(json: unknown): RepasoPairLine {
  const j = requireRecord(json, 'RepasoPairLine');
  return Object.freeze({
    clip: requireString(j['clip'], 'RepasoPairLine.clip'),
    text: requireString(j['text'], 'RepasoPairLine.text'),
    story: optionalString(j['cuento'], 'RepasoPairLine.cuento'),
  });
}

// repaso.dart: RepasoWhere
/**
 * A ¿Dónde? item (`donde`): the sentence (by its place in `RepasoData.sentences`; its
 * picture is the right picture) and the fair wrong pictures of the same story
 * (`others`, `otras`), farthest first.
 */
export interface RepasoWhere {
  readonly sentence: number;
  readonly others: readonly string[];
}

// repaso.dart: RepasoWhere.fromJson
export function parseRepasoWhere(json: unknown): RepasoWhere {
  const j = requireRecord(json, 'RepasoWhere');
  return Object.freeze({
    sentence: jsonInt(j['frase']),
    others: Object.freeze(jsonStrings(j['otras'])),
  });
}

// repaso.dart: RepasoSay
/**
 * A Dilo line (`dilo`): the line he says (`clip`, `text`, recorded in `story`), the forms
 * that count as heard right (`forms`, `formas`), the clip that comes just before it in
 * its story (`before`, `antes`) and the line's book picture when the readers judged it
 * to show it.
 */
export interface RepasoSay {
  readonly clip: string;
  readonly story: string;
  readonly text: string;
  readonly forms: readonly string[];
  readonly before: string;
  readonly picture: string | null;
}

// repaso.dart: RepasoSay.fromJson
export function parseRepasoSay(json: unknown): RepasoSay {
  const j = requireRecord(json, 'RepasoSay');
  return Object.freeze({
    clip: requireString(j['clip'], 'RepasoSay.clip'),
    story: requireString(j['cuento'], 'RepasoSay.cuento'),
    text: requireString(j['text'], 'RepasoSay.text'),
    forms: Object.freeze(jsonStrings(j['formas'])),
    before: requireString(j['antes'], 'RepasoSay.antes'),
    picture: optionalString(j['img'], 'RepasoSay.img'),
  });
}

// repaso.dart: RepasoWord
/**
 * One tracked word (`palabras`): `word` (`w`), its `place` (`lugar`, a place id), how it is
 * scored (`puntua`), the clip of the word said alone (`solo`), its English meaning
 * (`en`), the other words never shown beside it (`apart`, `no_juntas`), the other words
 * never offered beside it as a meaning choice (`meaningApart`, `no_juntas_en`), its
 * ¿Cuál? sentences (`pairLines`, `cual`), its sentences for ¿Qué oyes? and Arma la
 * frase in their fixed order (`sentences`, `frases`: places in `RepasoData.sentences`),
 * its ¿Dónde? items (`where`, `donde`) and its Dilo lines (`say`, `dilo`).
 */
export interface RepasoWord {
  readonly word: string;
  readonly place: string;
  readonly scoring: RepasoScoring;
  readonly solo: string | null;
  readonly meaning: string | null;
  readonly apart: readonly string[];
  readonly meaningApart: readonly string[];
  readonly pairLines: readonly RepasoPairLine[];
  readonly sentences: readonly number[];
  readonly where: readonly RepasoWhere[];
  readonly say: readonly RepasoSay[];
}

function listOf(value: unknown, what: string): readonly unknown[] {
  return value === null || value === undefined ? [] : requireArray(value, what);
}

// repaso.dart: RepasoWord.fromJson
export function parseRepasoWord(json: unknown): RepasoWord {
  const j = requireRecord(json, 'RepasoWord');
  return Object.freeze({
    word: requireString(j['w'], 'RepasoWord.w'),
    place: requireString(j['lugar'], 'RepasoWord.lugar'),
    scoring: parseScoring(j['puntua']),
    solo: optionalString(j['solo'], 'RepasoWord.solo'),
    meaning: optionalString(j['en'], 'RepasoWord.en'),
    apart: Object.freeze(jsonStrings(j['no_juntas'])),
    meaningApart: Object.freeze(jsonStrings(j['no_juntas_en'])),
    pairLines: Object.freeze(
      listOf(j['cual'], 'RepasoWord.cual').map((x) => parseRepasoPairLine(jsonMap(x))),
    ),
    sentences: Object.freeze(listOf(j['frases'], 'RepasoWord.frases').map((x) => jsonInt(x))),
    where: Object.freeze(
      listOf(j['donde'], 'RepasoWord.donde').map((x) => parseRepasoWhere(jsonMap(x))),
    ),
    say: Object.freeze(listOf(j['dilo'], 'RepasoWord.dilo').map((x) => parseRepasoSay(jsonMap(x)))),
  });
}

// repaso.dart: RepasoData
/** The whole file. `parseRepasoData` builds it. */
export class RepasoData {
  /** The version of the file this reads (`v`). */
  static readonly version = 1;

  readonly sentences: readonly RepasoSentence[];
  readonly words: readonly RepasoWord[];
  private readonly byWord: ReadonlyMap<string, RepasoWord>;

  constructor(sentences: readonly RepasoSentence[], words: readonly RepasoWord[]) {
    this.sentences = Object.freeze([...sentences]);
    this.words = Object.freeze([...words]);
    this.byWord = new Map(this.words.map((entry) => [entry.word, entry]));
  }

  /** The word's entry, by its exact text; null when the file has none. */
  word(text: string): RepasoWord | null {
    return this.byWord.get(text) ?? null;
  }
}

// repaso.dart: RepasoData.fromJson
/**
 * Throws `TypeError` on a file it cannot read as this (a wrong version, a word naming a
 * sentence that is not there).
 */
export function parseRepasoData(json: unknown): RepasoData {
  const j = requireRecord(json, 'RepasoData');
  if (j['v'] !== RepasoData.version) {
    throw new TypeError(`repaso.json: version ${String(j['v'])}, not ${String(RepasoData.version)}`);
  }
  const sentences = requireArray(j['frases'], 'RepasoData.frases').map((x) =>
    parseRepasoSentence(jsonMap(x)),
  );
  const words = requireArray(j['palabras'], 'RepasoData.palabras').map((x) =>
    parseRepasoWord(jsonMap(x)),
  );
  for (const w of words) {
    const refs = [...w.sentences, ...w.where.map((d) => d.sentence)];
    for (const k of refs) {
      if (k < 0 || k >= sentences.length) {
        throw new TypeError(`repaso.json: ${w.word} names sentence ${String(k)} of ${String(sentences.length)}`);
      }
    }
  }
  return new RepasoData(sentences, words);
}

// repaso.dart: RepasoCatalog
/**
 * What a course catalog that has read `datos/repaso.json` also gives. Not a member of
 * `CourseCatalog`. `repaso` is the file, read by `load()`; null when it is missing or
 * cannot be read.
 */
export interface RepasoCatalog {
  readonly repaso: RepasoData | null;
}

// repaso.dart: `course is RepasoCatalog`
/** True only when `repaso` is a `RepasoData` or null; a raw JSON `repaso` is not supported here (see `repasoDataOf`). */
export function supportsRepasoCatalog(
  course: CourseCatalog,
): course is CourseCatalog & RepasoCatalog {
  if (!('repaso' in course)) return false;
  const value = (course as { readonly repaso: unknown }).repaso;
  return value === null || value instanceof RepasoData;
}

// repaso.dart: repasoStoryFinished
/**
 * Whether he has finished the story `id`: played it to its end (a story the level check
 * only presumed does not count until he plays it), or, a picture story, heard it to its end.
 */
export function repasoStoryFinished(progress: ProgressStore, id: string): boolean {
  const story = progress.story(id);
  if (story !== null) {
    const presumed = story.presunto !== null && story.presunto !== 0 ? 1 : 0;
    if (story.n > presumed) return true;
  }
  const oidos = progress.raw['oidos'];
  if (typeof oidos === 'object' && oidos !== null && !Array.isArray(oidos)) {
    const value = (oidos as Readonly<Record<string, unknown>>)[id];
    if (typeof value === 'number' && value > 0) return true;
  }
  return false;
}

// repaso.dart: repasoTokens
/** The words of `s`, lower case, accents and signs gone (`language.normalize`, split). */
export function repasoTokens(s: string, language: Language = SPANISH): string[] {
  return normalizeForLanguage(language, s)
    .trim()
    .split(' ')
    .filter((token) => token.length > 0);
}
