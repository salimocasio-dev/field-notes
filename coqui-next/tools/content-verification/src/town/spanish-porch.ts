import { strict as assert } from 'node:assert';
import type { LoadedTownPack } from '@coqui/content';
import { trim } from '../json.ts';
import { wordForms } from './spanish-vocabulary.ts';

const questSigns = {
  quest_fh_front_call_abuela: 'Llama a Abuela.',
  quest_fh_front_thirsty: 'Todos tienen sed.',
  quest_fh_front_plants: 'Las matas tienen sed.',
  quest_fh_front_juice_prank: 'Tómate el jugo de Mamá.',
  quest_fh_front_shutter_prank: 'Cierra la ventana. ¡Adiós, Abuela!',
  quest_fh_front_enter: 'Entra a la casa.',
};
const heldSigns = { town_held_drink: 'Tomar', town_held_put_down: 'Soltar' };

const porchRules = {
  rule_quest_fh_front_call_abuela_knock_unheard: ['a1_abuela_context_02', '¡Qué rico huele la comida!'],
  rule_quest_fh_front_mama_juice_prank_catch_reclaim: ['a1_mama_ask_juice_v2', '¿Me das el jugo?'],
  rule_quest_fh_front_mama_juice_prank_spots_moustache: ['a1_mama_repeat_tap_01', '¡Te gustó mucho!'],
  rule_quest_fh_front_shutter_prank_first_slam_abuela: ['a1_word_verb_wait', 'espera'],
  rule_quest_fh_front_shutter_prank_first_slam_mama: ['a1_mama_poke_16', 'Con calma, sin prisa.'],
  rule_quest_fh_front_idle_beckon: ['a1_mama_come_12', 'Por aquí, ven.'],
} as const;

const introRules = {
  rule_a1_mama_intro_table_v1: ['a1_mama_intro_table_v1', '¡Mira! La mesa.'],
  rule_a1_mama_intro_table_v2: ['a1_mama_intro_table_v2', 'Aquí está la mesa.'],
} as const;

function words(text: string): string[] {
  const stripped = trim(text.toLowerCase().replace(/[¿¡?!.,:;"'()«»…—–-]+/g, ' '));
  return stripped === '' ? [] : stripped.split(/\s+/);
}

function containsSequence(haystack: readonly string[], needle: readonly string[]): boolean {
  return needle.length > 0 && haystack.some((_, start) => needle.every((word, offset) => word === haystack[start + offset]));
}

export function verifySpanishPorch(pack: LoadedTownPack): void {
  for (const [key, expected] of Object.entries(questSigns)) {
    assert.equal(pack.signs[key], expected, `quest sign mismatch for ${key}`);
  }
  for (const [key, expected] of Object.entries(heldSigns)) {
    assert.equal(pack.signs[key], expected, `held sign mismatch for ${key}`);
  }

  const porch = pack.dialogueRules.filter(({ criteria: c }) => c['event'] === 'quest' && c['room'] === 'family_house_front');
  assert.equal(porch.length, 49, 'front porch quest rule count');
  const provedByRule = new Map<string, string[]>();
  for (const { id, criteria, clipId } of porch) {
    assert(criteria['building'] === 'family_house' && criteria['level'] === 'a1', `${id} porch quest scope`);
    const proved = criteria['provesWords'];
    assert(Array.isArray(proved), `${id} missing porch quest provesWords`);
    const itemIds = proved.map((word: unknown) => {
      assert(typeof word === 'string' && Object.hasOwn(pack.items, word), `${id} unknown provesWords item`);
      return word;
    });
    provedByRule.set(id, itemIds);

    assert(clipId !== null, `${id} missing porch quest clip`);
    assert(clipId !== 'a1_asr_abuela' && clipId !== 'a1_asr_mama' && !clipId.startsWith('a1_mama_asr_'),
      `${id} must not use ASR failure clip ${clipId}`);
    const clip = pack.audioManifest[clipId];
    assert(clip?.metadata['wave'] === 1, `${id} clip ${clipId} must be Wave 1`);
    assert.equal(clip.speakerId, criteria['speaker'], `${id} clip speaker mismatch`);
    assert(trim(clip.recordedVoice ?? '') !== '', `${id} clip ${clipId} missing recordedVoice`);
  }

  const allById = new Map(pack.dialogueRules.map((rule) => [rule.id, rule]));
  for (const [id, [clipId, template]] of Object.entries({ ...porchRules, ...introRules })) {
    const rule = allById.get(id);
    assert(rule, `missing Porch rule ${id}`);
    assert.deepEqual([rule.clipId, rule.template], [clipId, template], `${id} clip/template mismatch`);
    if (!Object.hasOwn(porchRules, id)) continue;

    const templateWords = words(template);
    const proved = rule.criteria['provesWords'];
    assert(Array.isArray(proved), `${id} missing provesWords`);
    for (const wordId of proved as unknown[]) {
      const item = typeof wordId === 'string' ? pack.items[wordId] : undefined;
      assert(item, `${id} unknown provesWords item`);
      assert([item.lemma, ...item.synonyms, ...wordForms(item)].some((form) =>
        containsSequence(templateWords, words(form)),
      ), `${id} provesWords ${item.id} does not appear in template "${template}"`);
    }
  }

  const abuela = pack.npcs['abuela'];
  assert(abuela?.level === 'a1' && abuela.homeBuildingId === 'family_house', 'abuela NPC must be at A1 in family_house');
  const callAbuela = porch.filter(({ criteria }) => criteria['quest'] === 'call_abuela');
  assert(callAbuela.some(({ criteria }) => criteria['speaker'] === 'abuela'), 'call_abuela must have a beat spoken by abuela');
  const proved = new Set(callAbuela.flatMap(({ id }) => provedByRule.get(id) ?? []));
  assert(proved.has('item_grandparent') && proved.has('item_grandmother'),
    'call_abuela provesWords must cover item_grandparent and item_grandmother');
}
