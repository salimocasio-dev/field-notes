import type { Rng, TownDialogueRule } from '@coqui/contracts';
import { own } from './read-text';
import type { LoadedTownPack, TownAudioEntry } from './town-pack';

export interface RecordedTownLine {
  readonly rule: TownDialogueRule;
  readonly text: string;
  readonly audio: TownAudioEntry;
}

const PET_NAME = /(?<![\p{L}\p{M}\p{N}_])(?:mi\s+amor|nen[ea]|mi\s+vida|cariño|corazón)(?![\p{L}\p{M}\p{N}_])/iu;
// The Spanish pack teaches novio/novia for the fiancé item.
const DATING = /(?<![\p{L}\p{M}\p{N}_])(?:salir\s+con\s+alguien|prometid[oa])(?![\p{L}\p{M}\p{N}_])/iu;
const BABY = /(?<![\p{L}\p{M}\p{N}_])bebés?(?![\p{L}\p{M}\p{N}_])/giu;
const BABY_CONTEXT = /(?<![\p{L}\p{M}\p{N}_])(?:el|al|un|mi|tu|su|nuestro|este|ese|aquel|los|unos|mis|tus|sus)\s+$/iu;

/** The repertoire filter applies after rendering, before any audio can play. */
export function isAllowedTownLine(text: string, languageCode: string): boolean {
  const nfc = text.normalize('NFC');
  if (PET_NAME.test(nfc)) return false;
  if (languageCode.toLowerCase().split('-')[0] !== 'es') return true;
  if (DATING.test(nfc)) return false;
  // "Bebé" as a vocative is a pet name. References such as "el bebé" name a child.
  for (const match of nfc.matchAll(BABY)) {
    if (!BABY_CONTEXT.test(nfc.slice(0, match.index))) return false;
  }
  return true;
}

/** Resolves slots from the selected item's forms and keeps the spoken text verbatim. */
export function recordedTownLine(pack: LoadedTownPack, rule: TownDialogueRule, itemId?: string): RecordedTownLine | null {
  if (rule.clipId === null || !pack.recordedClipIds.has(rule.clipId) ||
    rule.criteria['petName'] === true || rule.criteria['dating'] === true) return null;
  const audio = own(pack.audioManifest, rule.clipId);
  if (audio === undefined || audio.metadata['recorded'] !== true || audio.text === null) return null;
  const boundItem = rule.criteria['itemId'];
  if (typeof boundItem === 'string' && itemId !== undefined && boundItem !== itemId) return null;
  const selectedItem = typeof boundItem === 'string' ? boundItem : itemId;
  const item = selectedItem === undefined ? undefined : own(pack.items, selectedItem);
  const text = rule.template.replace(/\{item:([A-Za-z]+)\}/gu, (slot: string, form: string) =>
    (item === undefined ? undefined : own(item.forms, form)) ?? slot,
  );
  if (/[{}]/u.test(text) || text.trim() === '' || text !== audio.text || !isAllowedTownLine(text, pack.language.code)) {
    return null;
  }
  return { rule, text, audio };
}

export function normalizeTownLine(text: string): string {
  return text.normalize('NFC').trim().replace(/[\s\p{White_Space}]+/gu, ' ').toLowerCase();
}

interface PickOptions {
  readonly teaching?: boolean;
  readonly itemId?: string;
}

export class TownLineDeck {
  readonly #pack: LoadedTownPack;
  readonly #rng: Rng;
  readonly #decks = new Map<string, string[]>();
  readonly #lastUsed = new Map<string, number>();
  readonly #recent: string[] = [];
  #tick = 0;

  constructor(pack: LoadedTownPack, rng: Rng) {
    this.#pack = pack;
    this.#rng = rng;
  }

  get lastSpokenNormalized(): string | null {
    return this.#recent.at(-1) ?? null;
  }

  get recentNormalizedLines(): readonly string[] {
    return [...this.#recent];
  }

  /** Advances cooldowns when the host processes an interaction that speaks no line. */
  advanceTick(): void {
    this.#tick++;
  }

  /** Records speech selected elsewhere so duplicate prevention also covers other speech paths. */
  recordSpoken(text: string, ruleId?: string): void {
    const normalized = normalizeTownLine(text);
    if (normalized !== '') {
      this.#recent.push(normalized);
      if (this.#recent.length > 12) this.#recent.shift();
    }
    this.advanceTick();
    if (ruleId !== undefined) this.#lastUsed.set(ruleId, this.#tick);
  }

  pick(pool: string, rules: readonly TownDialogueRule[], options: PickOptions = {}): RecordedTownLine | null {
    const variants = new Map<string, RecordedTownLine[]>();
    for (const rule of rules) {
      const line = recordedTownLine(this.#pack, rule, options.itemId);
      if (line === null) continue;
      const key = normalizeTownLine(line.text);
      const aliases = variants.get(key);
      if (aliases === undefined) variants.set(key, [line]);
      else aliases.push(line);
    }

    const lastSpoken = this.lastSpokenNormalized;
    if (variants.size === 0 || (variants.size === 1 && lastSpoken !== null && variants.has(lastSpoken))) {
      return null;
    }
    let deck = this.#decks.get(pool);
    // A scene change can remove every remaining card. Speech from another
    // source can also have just used the final card. Keep a partial cycle
    // if any remaining alternative still belongs to the pool, even on cooldown.
    if (!deck?.some((key) => key !== lastSpoken && variants.has(key))) {
      deck = [...variants.keys()];
      this.#shuffle(deck);
      this.#decks.set(pool, deck);
    }
    const recent = new Set(this.#recent.slice(-3));
    let fallback: { readonly index: number; readonly line: RecordedTownLine } | undefined;
    for (const [index, key] of deck.entries()) {
      if (key === lastSpoken) continue;
      const line = variants.get(key)?.find(({ rule }) => {
        const last = this.#lastUsed.get(rule.id);
        return last === undefined || this.#tick - last >= rule.cooldownTicks;
      });
      if (line === undefined) continue;
      if (options.teaching === true || !recent.has(key)) return this.#take(deck, index, line);
      fallback ??= { index, line };
    }
    return fallback === undefined ? null : this.#take(deck, fallback.index, fallback.line);
  }

  #take(deck: string[], index: number, line: RecordedTownLine): RecordedTownLine {
    deck.splice(index, 1);
    this.recordSpoken(line.text, line.rule.id);
    return line;
  }

  #shuffle(deck: string[]): void {
    for (let i = deck.length - 1; i > 0; i--) {
      const draw = this.#rng.next();
      if (!Number.isFinite(draw) || draw < 0 || draw >= 1) throw new RangeError('Rng must return a value in [0, 1)');
      const j = Math.floor(draw * (i + 1));
      const first = deck[i];
      const second = deck[j];
      if (first !== undefined && second !== undefined) {
        deck[i] = second;
        deck[j] = first;
      }
    }
  }
}
