import { strict as assert } from 'node:assert';
import { describe, expect, it } from 'vitest';
import { isObject } from '../src/json.ts';
import type { JsonObject } from '../src/json.ts';
import { verifyTownCast } from '../src/town/cast.ts';
import { verifySpanish } from '../src/town/spanish.ts';
import type { AssetExists } from '../src/town/spanish-recordings.ts';
import { diskReader, loadPack } from '../src/town/verify.ts';
import type { ReadPackText } from '../src/town/verify.ts';
import { repo } from './helpers.ts';

const read = diskReader(repo);
const audioFile = 'audio_manifest.json';
const sofaId = 'a1_tap_sofa_mama';
const sofaPath = `content/town/es/audio/es-PR/${sofaId}.mp3`;

function object(value: unknown): JsonObject {
  assert(isObject(value), 'Expected an object in canonical Spanish fixture');
  return value;
}

function entry(raw: unknown, key: string, expected: string): JsonObject {
  assert(Array.isArray(raw), 'Expected a list in canonical Spanish fixture');
  return object(raw.find((item: unknown) => isObject(item) && item[key] === expected));
}

function mutate(file: string, update: (document: JsonObject) => void): ReadPackText {
  return async (path) => {
    const text = await read(path);
    if (path !== `content/town/es/${file}`) return text;
    const document = object(JSON.parse(text) as unknown);
    update(document);
    return JSON.stringify(document);
  };
}

async function verify(reader = read, hasAsset: AssetExists = () => Promise.resolve(true)): Promise<string> {
  const pack = await loadPack('es', reader);
  return verifySpanish(pack, reader, hasAsset);
}

describe('Spanish Town verification rejects content regressions offline', () => {
  it('rejects the reviewed quest sign change', async () => {
    const reader = mutate('signs.json', (document) => {
      document['quest_fh_front_enter'] = 'Sal de la casa.';
    });
    await expect(verify(reader)).rejects.toThrow('quest sign mismatch for quest_fh_front_enter');
  });

  it('rejects the reviewed sofa transcript mismatch', async () => {
    const reader = mutate(audioFile, (document) => {
      object(object(document['clips'])[sofaId])['text'] = 'la mesa';
    });
    await expect(verify(reader)).rejects.toThrow('item_sofa clip a1_tap_sofa_mama text "la mesa" does not match');
  });

  it('rejects the reviewed missing sofa MP3 even outside house V3/V4', async () => {
    const checked: string[] = [];
    await expect(verify(read, (path) => {
      checked.push(path);
      return Promise.resolve(path !== sofaPath);
    })).rejects.toThrow(`item_sofa forms.clipId ${sofaId} (${sofaPath})`);
    expect(checked).toContain(sofaPath);
  });

  it('preserves accents while stripping markup, punctuation, and a definite article', async () => {
    const changed = (text: string): ReadPackText => mutate(audioFile, (document) => {
      object(object(document['clips'])[sofaId])['text'] = text;
    });
    await expect(verify(changed(' ¡<em>EL</em> sofá! '))).resolves.toContain('VERIFIED TownPackLoader(es)');
    await expect(verify(changed('el sofa'))).rejects.toThrow('does not match lemma/synonyms/forms');
  });

  it('rejects an item clip that loses its recorded voice', async () => {
    const reader = mutate(audioFile, (document) => {
      object(object(document['clips'])[sofaId])['recordedVoice'] = ' ';
    });
    await expect(verify(reader)).rejects.toThrow(`item_sofa forms.clipId ${sofaId} missing non-empty recordedVoice`);
  });

  it('rejects a missing authored A1 sign clip', async () => {
    const reader = mutate(audioFile, (document) => {
      const clips = object(document['clips']);
      expect(clips['sign_family_front']).toBeDefined();
      delete clips['sign_family_front'];
    });
    await expect(verify(reader)).rejects.toThrow('missing sign clip sign_family_front');
  });

  it.each([['off_stage', 'uses string off_stage'], [undefined, 'missing raw night schedule']] as const)(
    'rejects the raw authored night schedule %j', async (night, message) => {
      const reader = mutate('npcs.json', (document) => {
        const schedule = object(entry(document['npcs'], 'id', 'mama')['roomSchedule']);
        schedule['night'] = night;
      });
      await expect(verify(reader)).rejects.toThrow(message);
    },
  );

  it('rejects an unlock word on a building required to be available in A1', async () => {
    const reader = mutate('town_layout.json', (document) => {
      entry(document['buildings'], 'id', 'grocery_store')['unlockWords'] = ['item_milk'];
    });
    await expect(verify(reader)).rejects.toThrow('A1 unlocked buildings');
  });

  it('rejects the generic ASR clip when used by a porch quest rule', async () => {
    const reader = mutate('dialogue_rules.json', (document) => {
      entry(document['rules'], 'id', 'rule_quest_fh_front_mama_juice_prank_catch_reclaim')['clipId'] = 'a1_asr_mama';
    });
    await expect(verify(reader)).rejects.toThrow('must not use ASR failure clip a1_asr_mama');
  });

  it('rejects a valid item ID when the pinned porch line does not prove that word', async () => {
    const reader = mutate('dialogue_rules.json', (document) => {
      const rule = entry(document['rules'], 'id', 'rule_quest_fh_front_mama_juice_prank_catch_reclaim');
      object(rule['criteria'])['provesWords'] = ['item_sofa'];
    });
    await expect(verify(reader)).rejects.toThrow('provesWords item_sofa does not appear in template');
  });

  it('rejects a drink pinned to the later porch stage', async () => {
    const reader = mutate('items.json', (document) => {
      const item = entry(document['items'], 'id', 'item_water');
      const current = item['tags'];
      assert(Array.isArray(current));
      current.push('stage:a1_4');
    });
    await expect(verify(reader)).rejects.toThrow('item_water must have stage:a1_1 and not stage:a1_4');
  });

  it('rejects losing the exact accent-preserving tómate quest entry', async () => {
    const reader = mutate('items.json', (document) => {
      const forms = object(entry(document['items'], 'id', 'verb_drink_take')['forms']);
      forms['imp_refl'] = '';
    });
    await expect(verify(reader)).rejects.toThrow('quest word "tómate" resolution');
  });
});

describe('Spanish cast voice swaps inherited from the Dart verifier', () => {
  it.each([['prebuilt', 'Aoede'], ['stored_custom', 'voice_newcompany123']])(
    'accepts a valid %s swap without changing clips', async (kind, voice) => {
      const pack = await loadPack('es', read);
      const reader = mutate('cast_voices.json', (document) => {
        const papa = entry(document['voices'], 'slotId', 'papa__es-PR');
        papa['voiceKind'] = kind;
        papa['voiceId'] = voice;
      });
      await expect(verifyTownCast(pack, reader)).resolves.toBeUndefined();
    },
  );

  it('rejects changing the existing vecina slot and using an invalid stored voice', async () => {
    const pack = await loadPack('es', read);
    await expect(verifyTownCast(pack, mutate('cast_voices.json', (document) => {
      entry(document['voices'], 'slotId', 'vecina__es-PR')['slotId'] = 'vecina__es-DO';
    }))).rejects.toThrow('invalid cast slotId');
    await expect(verifyTownCast(pack, mutate('cast_voices.json', (document) => {
      const mama = entry(document['voices'], 'slotId', 'mama__es-PR');
      mama['voiceKind'] = 'stored_custom';
      mama['voiceId'] = 'bad_id';
    }))).rejects.toThrow('invalid active voiceId');
  });
});
