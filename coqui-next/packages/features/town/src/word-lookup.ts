import {
  normalizeForLanguage,
  recordedClipIds,
  type DictionaryMeaning,
  type Language,
  type TownItem,
  type TownPack,
  type WordDictionary,
} from '@coqui/contracts';
import type { CaptionWord } from '@coqui/ui';
import { FAMILY_HOUSE_ROOMS } from '@coqui/world';
import { TOWN_WORDING } from './wording.ts';

const FAMILY_HOUSE_ROOM_SET = new Set<string>(Object.values(FAMILY_HOUSE_ROOMS));

export interface TownCaptionToken {
  readonly displayText: string;
  readonly lookupText: string;
  readonly syllableParts: readonly string[];
}

const EDGE_PUNCTUATION_RE = /^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$/gu;
const WHITESPACE_RE = /\s+/;
const EM_DASH_RUN_RE = /\s*—\s*/g;
const FAMILY_SPEAKER_IDS = new Set(['mama', 'abuela', 'papa', 'hermana']);
const NPC_FAMILY_ITEM_IDS: Readonly<Record<string, string>> = {
  mama: 'item_mom',
  papa: 'item_dad',
  abuela: 'item_grandmother',
  abuelo: 'item_grandparent',
  hermana: 'item_sister',
  hermano: 'item_brother',
};

const packCache = new WeakMap<TownPack, TownWordLookup>();

export function stripSurroundingPunctuation(raw: string): string {
  return raw.trim().replace(EDGE_PUNCTUATION_RE, '').trim();
}

export function collapseSyllableToken(raw: string): string {
  return raw.replace(EM_DASH_RUN_RE, '');
}

export function normalizeExactLower(raw: string): string {
  const trimmed = raw.trim();
  if (trimmed === '') return '';
  const tokens: string[] = [];
  for (const part of trimmed.split(WHITESPACE_RE)) {
    const stripped = stripSurroundingPunctuation(part);
    if (stripped !== '') {
      tokens.push(stripped.toLowerCase());
    }
  }
  return tokens.join(' ');
}

export function normalizeFolded(language: Language, raw: string): string {
  try {
    const norm = normalizeForLanguage(language, raw).trim();
    if (norm === '') return '';
    return stripSurroundingPunctuation(norm).replace(WHITESPACE_RE, ' ');
  } catch {
    return normalizeExactLower(raw);
  }
}

export function normalizedDisplayWord(rawWord: string): string {
  const collapsed = rawWord.includes('—') ? collapseSyllableToken(rawWord) : rawWord;
  const stripped = stripSurroundingPunctuation(collapsed);
  return stripped !== '' ? stripped : collapsed.trim();
}

export function dictionaryForPack(
  pack: TownPack,
  dictionary: WordDictionary | null | undefined,
): WordDictionary | null {
  if (dictionary == null) return null;
  const dictBase = dictionary.languageCode.toLowerCase().split('-')[0];
  const packBase = pack.language.code.toLowerCase().split('-')[0];
  if (dictBase !== undefined && dictBase !== '' && dictBase === packBase) {
    return dictionary;
  }
  return null;
}

export function formatDictionaryGloss(meanings: readonly DictionaryMeaning[]): string | null {
  const seenHeadwords = new Set<string>();
  const parts: string[] = [];
  for (const entry of meanings) {
    const headword = entry.headword.trim();
    const meaning = entry.meaning.trim();
    if (headword === '' || meaning === '') continue;
    const dedupeKey = headword.toLowerCase();
    if (seenHeadwords.has(dedupeKey)) continue;
    seenHeadwords.add(dedupeKey);
    parts.push(TOWN_WORDING.wordMeaningGloss(headword, meaning));
    if (parts.length === 2) break;
  }
  if (parts.length === 0) return null;
  return TOWN_WORDING.joinWordMeaningGlosses(parts);
}

function itemMeaning(item: TownItem): string | null {
  const trimmed = item.meaning?.trim();
  return trimmed !== undefined && trimmed !== '' ? trimmed : null;
}

export class TownWordLookup {
  readonly language: Language;
  readonly #exactLower: ReadonlyMap<string, TownItem>;
  readonly #folded: ReadonlyMap<string, TownItem>;
  readonly #spacelessExact: ReadonlyMap<string, TownItem>;
  readonly #spacelessFolded: ReadonlyMap<string, TownItem>;

  private constructor(
    language: Language,
    exactLower: ReadonlyMap<string, TownItem>,
    folded: ReadonlyMap<string, TownItem>,
    spacelessExact: ReadonlyMap<string, TownItem>,
    spacelessFolded: ReadonlyMap<string, TownItem>,
  ) {
    this.language = language;
    this.#exactLower = exactLower;
    this.#folded = folded;
    this.#spacelessExact = spacelessExact;
    this.#spacelessFolded = spacelessFolded;
  }

  static forPack(pack: TownPack): TownWordLookup {
    const cached = packCache.get(pack);
    if (cached !== undefined) return cached;

    const exactLower = new Map<string, TownItem>();
    const folded = new Map<string, TownItem>();
    const spacelessExact = new Map<string, TownItem>();
    const spacelessFolded = new Map<string, TownItem>();

    const putIn = (map: Map<string, TownItem>, key: string, item: TownItem): void => {
      if (key === '') return;
      const existing = map.get(key);
      if (existing === undefined) {
        map.set(key, item);
        return;
      }
      if (itemMeaning(existing) === null && itemMeaning(item) !== null) {
        map.set(key, item);
      }
    };

    const put = (rawKey: string, item: TownItem): void => {
      const exact = normalizeExactLower(rawKey);
      putIn(exactLower, exact, item);
      if (exact.includes(' ')) {
        putIn(spacelessExact, exact.replaceAll(' ', ''), item);
      }
      const fold = normalizeFolded(pack.language, rawKey);
      putIn(folded, fold, item);
      if (fold.includes(' ')) {
        putIn(spacelessFolded, fold.replaceAll(' ', ''), item);
      }
    };

    for (const item of Object.values(pack.items)) {
      put(item.lemma, item);
      for (const [key, value] of Object.entries(item.forms)) {
        if (key === 'gender' || key === 'article' || key === 'clipId') continue;
        put(value, item);
      }
      for (const syn of item.synonyms) {
        put(syn, item);
      }
    }

    for (const [npcId, itemId] of Object.entries(NPC_FAMILY_ITEM_IDS)) {
      const npc = pack.npcs[npcId];
      const item = pack.items[itemId];
      if (npc === undefined || item === undefined) continue;
      const shortName = npc.name.split(' (')[0]?.trim() ?? '';
      if (shortName !== '') put(shortName, item);
    }

    const built = new TownWordLookup(
      pack.language,
      exactLower,
      folded,
      spacelessExact,
      spacelessFolded,
    );
    packCache.set(pack, built);
    return built;
  }

  lookupKey(rawKey: string): TownItem | null {
    const collapsed = rawKey.includes('—') ? collapseSyllableToken(rawKey) : rawKey;
    const exactKey = normalizeExactLower(collapsed);
    if (exactKey !== '') {
      const exactHit = this.#exactLower.get(exactKey);
      if (exactHit !== undefined) return exactHit;
    }
    const foldedKey = normalizeFolded(this.language, collapsed);
    if (foldedKey !== '') {
      const foldedHit = this.#folded.get(foldedKey);
      if (foldedHit !== undefined) return foldedHit;
    }
    if (exactKey !== '') {
      const spacelessHit = this.#spacelessExact.get(exactKey.replaceAll(' ', ''));
      if (spacelessHit !== undefined) return spacelessHit;
    }
    if (foldedKey !== '') {
      const spacelessFoldedHit = this.#spacelessFolded.get(foldedKey.replaceAll(' ', ''));
      if (spacelessFoldedHit !== undefined) return spacelessFoldedHit;
    }
    return null;
  }

  tokenize(text: string): readonly TownCaptionToken[] {
    return tokenizeCaption(text, this);
  }

  lookupWord(
    rawWord: string,
    fullSubtitle?: string,
    wordIndex?: number,
  ): TownItem | null {
    const direct = this.lookupKey(rawWord);
    if (direct !== null && itemMeaning(direct) !== null) {
      return direct;
    }
    if (fullSubtitle !== undefined && wordIndex !== undefined) {
      const words = this.tokenize(fullSubtitle);
      if (wordIndex >= 0 && wordIndex < words.length) {
        const current = words[wordIndex];
        const next = words[wordIndex + 1];
        const prev = wordIndex > 0 ? words[wordIndex - 1] : undefined;
        const candidates: string[] = [];
        if (current !== undefined && next !== undefined) {
          candidates.push(`${current.lookupText} ${next.lookupText}`);
        }
        if (prev !== undefined && current !== undefined) {
          candidates.push(`${prev.lookupText} ${current.lookupText}`);
        }
        for (const pair of candidates) {
          const pairItem = this.lookupKey(pair);
          if (pairItem !== null && itemMeaning(pairItem) !== null) {
            return pairItem;
          }
        }
      }
    }
    return direct;
  }
}

export function tokenizeCaption(
  text: string,
  lookup?: TownWordLookup,
): readonly TownCaptionToken[] {
  const rawParts = text
    .trim()
    .split(WHITESPACE_RE)
    .filter((word) => word !== '');
  if (rawParts.length === 0) return [];

  const grouped: string[] = [];
  let i = 0;
  while (i < rawParts.length) {
    let current = rawParts[i] ?? '';
    while (i + 2 < rawParts.length && rawParts[i + 1] === '—') {
      const nextPart = rawParts[i + 2] ?? '';
      current = `${current} — ${nextPart}`;
      i += 2;
    }
    const previous = grouped.at(-1);
    if (current.includes('—') && previous !== undefined && !previous.includes('—')) {
      const prevClean = stripSurroundingPunctuation(previous);
      if (prevClean !== '' && prevClean.length <= 4 && lookup !== undefined) {
        const joined = `${collapseSyllableToken(previous)} ${collapseSyllableToken(current)}`;
        if (lookup.lookupKey(joined) !== null) {
          grouped[grouped.length - 1] = `${previous} ${current}`;
          i += 1;
          continue;
        }
      }
    }
    grouped.push(current);
    i += 1;
  }

  return grouped.map((displayText) => {
    const hasSyllableBreak = displayText.includes('—');
    return {
      displayText,
      lookupText: hasSyllableBreak ? collapseSyllableToken(displayText) : displayText,
      syllableParts: hasSyllableBreak
        ? displayText.split(EM_DASH_RUN_RE).filter((part) => part !== '')
        : [displayText],
    };
  });
}

export function isVocativeUse(
  rawWord: string,
  fullSubtitle: string | null | undefined,
  wordIndex?: number,
  lookup?: TownWordLookup,
): boolean {
  let trimmedRaw = rawWord.trim();
  if (trimmedRaw === '') return false;
  const hasSubtitle = fullSubtitle != null && fullSubtitle.trim() !== '';
  let tokens: readonly TownCaptionToken[] | undefined;
  let resolvedTokenIndex = wordIndex;

  if (hasSubtitle && wordIndex !== undefined) {
    tokens = lookup !== undefined ? lookup.tokenize(fullSubtitle) : tokenizeCaption(fullSubtitle);
    const normTarget = normalizeExactLower(trimmedRaw);
    const candidate = tokens[wordIndex];
    if (candidate !== undefined && normalizeExactLower(candidate.displayText) === normTarget) {
      trimmedRaw = candidate.displayText.trim();
    } else {
      const splitWords = fullSubtitle
        .trim()
        .split(WHITESPACE_RE)
        .filter((w) => w !== '');
      const splitCandidate = splitWords[wordIndex];
      if (splitCandidate !== undefined && normalizeExactLower(splitCandidate) === normTarget) {
        trimmedRaw = splitCandidate.trim();
        const foundIndex = tokens.findIndex((t) => t.displayText.trim() === trimmedRaw);
        resolvedTokenIndex = foundIndex >= 0 ? foundIndex : undefined;
      }
    }
  }

  const stripped = stripSurroundingPunctuation(trimmedRaw);
  if (stripped === '') return false;

  const isStandaloneExclamation = trimmedRaw.startsWith('¡') && trimmedRaw.endsWith('!');
  if (!hasSubtitle) return isStandaloneExclamation;

  if (isStandaloneExclamation) {
    const isInitial =
      resolvedTokenIndex !== undefined
        ? resolvedTokenIndex === 0
        : fullSubtitle.trimStart().startsWith(trimmedRaw);
    if (isInitial) return true;
  }

  const firstChar = stripped.charAt(0);
  const startsLowercase =
    firstChar === firstChar.toLowerCase() && firstChar !== firstChar.toUpperCase();
  const endsSentence =
    trimmedRaw.endsWith('.') || trimmedRaw.endsWith('!') || trimmedRaw.endsWith('?');
  if (!startsLowercase || !endsSentence) return false;

  if (resolvedTokenIndex !== undefined) {
    const resolvedTokens =
      tokens ?? (lookup !== undefined ? lookup.tokenize(fullSubtitle) : tokenizeCaption(fullSubtitle));
    if (resolvedTokenIndex > 0 && resolvedTokenIndex < resolvedTokens.length) {
      const prevToken = resolvedTokens[resolvedTokenIndex - 1];
      return prevToken !== undefined && prevToken.displayText.trimEnd().endsWith(',');
    }
    return false;
  }

  return fullSubtitle.includes(`, ${trimmedRaw}`);
}

export function prVocativeMeaningOverride(options: {
  readonly pack: TownPack;
  readonly item: TownItem;
  readonly rawWord: string;
  readonly roomId?: string | null;
  readonly speakerId?: string | null;
  readonly fullSubtitle?: string | null;
  readonly wordIndex?: number;
  readonly lookup?: TownWordLookup;
}): string | null {
  const { pack, item, rawWord, roomId, speakerId, fullSubtitle, wordIndex, lookup } = options;
  if (!pack.language.code.toLowerCase().startsWith('es')) return null;
  if (item.id !== 'item_dad' && item.id !== 'item_mom') return null;
  if (roomId == null || !FAMILY_HOUSE_ROOM_SET.has(roomId)) return null;
  if (speakerId == null || !FAMILY_SPEAKER_IDS.has(speakerId)) return null;
  if (normalizeExactLower(rawWord) !== normalizeExactLower(item.lemma)) return null;
  if (!isVocativeUse(rawWord, fullSubtitle, wordIndex, lookup ?? TownWordLookup.forPack(pack))) {
    return null;
  }
  return item.id === 'item_dad'
    ? TOWN_WORDING.prVocativePapaMeaning
    : TOWN_WORDING.prVocativeMamaMeaning;
}

export interface CaptionWordsOptions {
  readonly pack: TownPack;
  readonly dictionary?: WordDictionary | null;
  readonly roomId?: string | null;
  readonly speakerId?: string | null;
}

export function buildPackCaptionWords(
  text: string,
  options: Omit<CaptionWordsOptions, 'dictionary'>,
): readonly CaptionWord[] {
  const { pack, roomId = null, speakerId = null } = options;
  const lookup = TownWordLookup.forPack(pack);
  const tokens = lookup.tokenize(text);
  return tokens.map((token, index): CaptionWord => {
    const item = lookup.lookupWord(token.lookupText, text, index);
    if (item === null) return { text: token.displayText };
    const baseMeaning = itemMeaning(item);
    if (baseMeaning === null) return { text: token.displayText };
    const meaning =
      prVocativeMeaningOverride({
        pack,
        item,
        rawWord: token.displayText,
        roomId,
        speakerId,
        fullSubtitle: text,
        wordIndex: index,
        lookup,
      }) ?? baseMeaning;
    return {
      text: token.displayText,
      meaning,
    };
  });
}

export async function buildCaptionWords(
  text: string,
  options: CaptionWordsOptions,
): Promise<readonly CaptionWord[]> {
  const { pack, dictionary, roomId = null, speakerId = null } = options;
  const lookup = TownWordLookup.forPack(pack);
  const tokens = lookup.tokenize(text);
  const packWords = buildPackCaptionWords(text, { pack, roomId, speakerId });
  const activeDictionary = dictionaryForPack(pack, dictionary);
  if (activeDictionary === null) return packWords;

  return Promise.all(
    packWords.map(async (word, index): Promise<CaptionWord> => {
      if (word.meaning !== undefined) return word;
      const token = tokens[index];
      if (token === undefined) return word;
      const query = normalizedDisplayWord(token.lookupText);
      if (query === '') return word;
      const meanings = await activeDictionary.lookup(query);
      const gloss = formatDictionaryGloss(meanings);
      return gloss !== null ? { text: word.text, meaning: gloss } : word;
    }),
  );
}

export function resolveWordClipId(
  pack: TownPack,
  rawWord: string,
  fullSubtitle?: string,
  wordIndex?: number,
): string | null {
  const lookup = TownWordLookup.forPack(pack);
  const item = lookup.lookupWord(rawWord, fullSubtitle, wordIndex);
  if (item === null) return null;
  const clipId = item.forms['clipId']?.trim();
  if (clipId === undefined || clipId === '') return null;
  const recorded = recordedClipIds(pack);
  if (recorded !== null && !recorded.has(clipId)) return null;
  return clipId;
}
