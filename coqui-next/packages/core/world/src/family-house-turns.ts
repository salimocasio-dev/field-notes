import {
  normalizeConfidence, normalizeForLanguage, slotForStep, topGuess,
  type HouseTurns, type SpeechResult, type TownPack,
} from '@coqui/contracts';
import type { FamilyHouseStep } from './family-house-steps';
import type { HouseChoice } from './family-house-table';

export const HOUSE_NOW_YOU = 'q00_runtime_ahora_tu';

export type HouseSpeechMatch =
  | { readonly kind: 'choice'; readonly option: HouseChoice; readonly itemId: string | null }
  | { readonly kind: 'plain'; readonly itemId: string | null }
  | { readonly kind: 'redirect'; readonly beat: string }
  | { readonly kind: 'miss' | 'unusable' };

function forms(pack: TownPack, itemId: string): readonly string[] {
  const item = pack.items[itemId];
  if (item === undefined) return [];
  const values = [item.lemma, ...item.synonyms, ...Object.entries(item.forms).flatMap(
    ([key, value]) => ['gender', 'article', 'clipId'].includes(key) ? [] : [value],
  )];
  return [...new Set(values.map((value) => normalizeForLanguage(pack.language, value).trim()))]
    .filter(Boolean).sort((left, right) => right.length - left.length);
}

const contains = (text: string, phrase: string): boolean => phrase !== '' && text.includes(` ${phrase} `);

// family_house_turns.dart: matchPlain, matchElige. Only the recognizer's top result counts.
export function matchHouseSpeech(
  pack: TownPack, turns: HouseTurns, step: FamilyHouseStep, result: SpeechResult, minConfidence: number,
): HouseSpeechMatch {
  const transcript = topGuess(result);
  const confidence = normalizeConfidence(result.confidence);
  if (result.error !== null || transcript === null || !/\p{L}/u.test(transcript) ||
      (confidence !== null && confidence < minConfidence)) return { kind: 'unusable' };
  const normalize = (phrase: string): string => normalizeForLanguage(pack.language, phrase).trim();
  const text = ` ${normalize(transcript)} `;
  const matches = (itemId: string, value = text): boolean => forms(pack, itemId).some((form) => contains(value, form));
  if (step === 'q0SayMami') {
    const name = normalize(pack.npcs['mama']?.name.split('(')[0] ?? '');
    return matches('item_mom') || contains(text, name)
      ? { kind: 'plain', itemId: null } : { kind: 'miss' };
  }
  const slot = slotForStep(turns, step);
  if (slot === null) return { kind: 'unusable' };
  if (slot.shape === 'elige') {
    const yes = slot.options.find((option) => option.id === 'yes');
    const no = slot.options.find((option) => option.id === 'no');
    if (yes === undefined || no === undefined) return { kind: 'unusable' };
    const yesPhrases = yes.phrases.map(normalize).filter(Boolean).sort((a, b) => b.length - a.length);
    let yesText = text;
    for (const phrase of yesPhrases) {
      for (const negator of forms(pack, no.coreItemId)) {
        const pattern = ` ${negator} ${phrase} `;
        while (yesText.includes(pattern)) yesText = yesText.replaceAll(pattern, ` ${negator} `);
      }
    }
    const yesCore = matches(yes.coreItemId, yesText);
    const noCore = matches(no.coreItemId);
    const pickedYes = yesCore || yesPhrases.some((phrase) => contains(yesText, phrase));
    const pickedNo = noCore || no.phrases.some((phrase) => contains(text, normalize(phrase)));
    if (pickedYes === pickedNo) return { kind: 'miss' };
    return pickedYes
      ? { kind: 'choice', option: 'yes', itemId: yesCore ? yes.coreItemId : null }
      : { kind: 'choice', option: 'no', itemId: noCore ? no.coreItemId : null };
  }
  const plain = slot.options[0];
  if (plain !== undefined && matches(plain.coreItemId)) return { kind: 'plain', itemId: plain.coreItemId };
  if (slot.passPhrases.some((phrase) => contains(text, normalize(phrase)))) return { kind: 'plain', itemId: null };
  const redirect = slot.redirects.find((entry) => entry.phrases.some((phrase) => contains(text, normalize(phrase))));
  return redirect === undefined ? { kind: 'miss' } : { kind: 'redirect', beat: redirect.replayLineKey };
}
