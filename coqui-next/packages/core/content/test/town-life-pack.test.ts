import { SPANISH, type FactDefinition, type Storylet, type StoryLine } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import { loadTownLifePack, TownPackLoader } from '../src/index';
import { memoryReader } from './repo';

const spanish = 'content/town/es';
const french = 'content/town/fr';
const ask = {
  id: 'ask', speakerId: 'player', clipId: 'model_ask', caption: '¿Dónde está el pan?', durationMs: 1000,
  utterance: { act: 'ask', factId: 'bread.location' }, onReply: 'answer',
} satisfies StoryLine;
const answer = {
  id: 'answer', speakerId: 'clerk', clipId: 'clerk_answer', caption: 'En el colmado.', durationMs: 1000,
  utterance: { act: 'tell', factId: 'bread.location', value: 'colmado' },
} satisfies StoryLine;
const storylet = {
  id: 'find_bread', kind: 'infoGap', roomIds: ['shop'], actorIds: ['clerk'],
  requires: [{ actorId: 'clerk', factId: 'bread.location', value: 'colmado' }],
  bucket: 'a', saliency: 50, graded: true, lines: [ask, answer],
} satisfies Storylet;

const prior = { actorIds: ['clerk'], value: 'colmado' };
const fact = {
  id: 'bread.location', exclusive: true, values: ['colmado', 'panaderia'], ttlDays: null, priors: [prior],
} satisfies FactDefinition;
const catalog = { version: 1, locale: 'es', storylets: [storylet] };
const dictionary = { version: 1, locale: 'es', facts: [fact] };
const clips = {
  model_ask: { path: 'audio/model.mp3', recordedVoice: 'verified' },
  clerk_answer: { path: 'audio/clerk.mp3', metadata: { recorded: true } },
};

const spanishManifest = {
  language: { ...SPANISH, code: 'es-PR' }, files: { audioManifest: 'audio_manifest.json' },
};

function baseFiles() {
  return {
    [`${spanish}/manifest.json`]: spanishManifest,
    [`${spanish}/places.json`]: { nodes: [], streets: [], buildings: [] },
    [`${spanish}/items.json`]: { items: [] },
    [`${spanish}/npcs.json`]: { npcs: [] },
    [`${spanish}/dialogue_rules.json`]: { rules: [] },
    [`${spanish}/numbers.json`]: { countWords: {}, digitWords: {} },
    [`${spanish}/audio_manifest.json`]: { schemaVersion: 1, clips },
  };
}

function lifeFiles(prefix = spanish, code = 'es') {
  return {
    [`${prefix}/town_life.json`]: { ...catalog, locale: code },
    [`${prefix}/fact_dictionary.json`]: { ...dictionary, locale: code },
  };
}

function enabledSpanishLifeFiles() {
  return { ...lifeFiles(), [`${spanish}/manifest.json`]: { ...spanishManifest, townLife: true } };
}

function load(files: Readonly<Record<string, unknown>> = {}, code = 'es', requested: string[] = []) {
  return new TownPackLoader(memoryReader({ ...baseFiles(), ...files }, requested)).load(code);
}

const withStorylet = (patch: Readonly<Record<string, unknown>>) => ({
  ...catalog, storylets: [{ ...storylet, ...patch }],
});
const withLine = (patch: Readonly<Record<string, unknown>>) => withStorylet({ lines: [{ ...ask, ...patch }, answer] });
const withFact = (patch: Readonly<Record<string, unknown>>) => ({ ...dictionary, facts: [{ ...fact, ...patch }] });

describe('optional Town life pack', () => {
  it.each([['es', 'es-PR'], ['fr', 'fr-FR'], ['ar', 'ar-XA']])(
    'keeps %s usable when both files are missing',
    async (code, language) => {
      const requested: string[] = [];
      const pack = await load(code === 'es' ? {} : {
        [`content/town/${code}/manifest.json`]: { extends: 'es', language: { code: language } },
      }, code, requested);
      expect(pack.language.code).toBe(language);
      expect(pack).not.toHaveProperty('life');
      expect(pack.audioReport).toEqual({ total: 2, recorded: 2, skippedIds: [] });
      expect(requested.filter((path) => /\/(town_life|fact_dictionary)\.json$/u.test(path))).toEqual([]);
    },
  );

  it('treats both files as optional in the standalone loader', async () => {
    const requested: string[] = [];
    await expect(loadTownLifePack(memoryReader({}, requested), 'es', 'es-PR')).resolves.toBeUndefined();
    expect(requested).toEqual([`${spanish}/town_life.json`, `${spanish}/fact_dictionary.json`]);
  });

  it('requires both paths for an explicitly enabled pack', async () => {
    await expect(load({ [`${spanish}/manifest.json`]: { ...spanishManifest, townLife: true } })).rejects.toThrow(
      `Town pack "es" enables townLife but is missing ${spanish}/town_life.json and ${spanish}/fact_dictionary.json`,
    );
  });

  it.each([null, 1, 'true'])('rejects a nonboolean manifest flag %j', async (townLife) => {
    const requested: string[] = [];
    await expect(load({ [`${spanish}/manifest.json`]: { ...spanishManifest, townLife } }, 'es', requested))
      .rejects.toThrow(`${spanish}/manifest.json.townLife must be a boolean`);
    expect(requested).toEqual([`${spanish}/manifest.json`]);
  });

  it('validates a parent manifest flag when the child omits it', async () => {
    await expect(load({
      [`${spanish}/manifest.json`]: { ...spanishManifest, townLife: [] },
      [`${french}/manifest.json`]: { extends: 'es', language: { code: 'fr-FR' } },
    }, 'fr')).rejects.toThrow(`${spanish}/manifest.json.townLife must be a boolean`);
  });

  it('loads and deeply freezes the pair through the pack and standalone loader', async () => {
    const files = {
      ...enabledSpanishLifeFiles(),
      [`${spanish}/audio_manifest.json`]: { schemaVersion: 1, languageCode: 'es-PR', dialect: 'es-PR', clips },
    };
    const requested: string[] = [];
    const pack = await load(files, 'es', requested);
    expect(pack.life).toEqual({ catalog, dictionary });
    expect(await loadTownLifePack(memoryReader(files), 'es', 'es-PR', { clips })).toEqual(pack.life);
    expect(requested.filter((path) => path.endsWith('audio_manifest.json'))).toEqual([
      `${spanish}/audio_manifest.json`,
    ]);
    const life = pack.life;
    if (life === undefined) throw new Error('Expected Town life content');
    for (const value of [
      pack, life, life.catalog, life.catalog.storylets, life.catalog.storylets[0],
      life.catalog.storylets[0]?.lines[0]?.utterance, life.dictionary, life.dictionary.facts[0],
      life.dictionary.facts[0]?.priors[0]?.actorIds,
    ]) {
      expect(value).toBeDefined();
      expect(Object.isFrozen(value)).toBe(true);
    }
  });

  it('rejects an unsafe pack code before reading any files', async () => {
    const requested: string[] = [];
    await expect(loadTownLifePack(memoryReader({}, requested), '../es', 'es-PR')).rejects.toThrow(/unsafe path segment/u);
    expect(requested).toEqual([]);
  });

  it.each([{}, { townLife: false }])(
    'ignores life files for a child manifest with %j even if the parent enables life',
    async (flag) => {
      const requested: string[] = [];
      const pack = await load({
        ...enabledSpanishLifeFiles(),
        ...lifeFiles(french, 'fr'),
        [`${french}/manifest.json`]: { extends: 'es', language: { code: 'fr-FR' }, ...flag },
      }, 'fr', requested);
      expect(pack).not.toHaveProperty('life');
      expect(requested.filter((path) => /\/(town_life|fact_dictionary)\.json$/u.test(path))).toEqual([]);
    },
  );

  it.each([
    ['town_life.json', catalog, 'fact_dictionary.json'],
    ['fact_dictionary.json', dictionary, 'town_life.json'],
  ] as const)('rejects a selected %s without its partner, even if the parent has one', async (present, data, missing) => {
    const requested: string[] = [];
    await expect(load({
      ...enabledSpanishLifeFiles(),
      [`${french}/manifest.json`]: { extends: 'es', language: { code: 'fr-FR' }, townLife: true },
      [`${french}/${present}`]: { ...data, locale: 'fr' },
    }, 'fr', requested)).rejects.toThrow(`missing file ${french}/${missing}`);
    expect(requested.filter((path) => /\/(town_life|fact_dictionary)\.json$/u.test(path))).toEqual([
      `${french}/town_life.json`, `${french}/fact_dictionary.json`,
    ]);
  });

  it.each(['town_life.json', 'fact_dictionary.json'])('reports invalid JSON in %s', async (file) => {
    const path = `${spanish}/${file}`;
    const read = memoryReader({ ...baseFiles(), ...enabledSpanishLifeFiles() });
    const loader = new TownPackLoader((requested) => requested === path ? Promise.resolve('{') : read(requested));
    await expect(loader.load('es')).rejects.toThrow(`${path} contains invalid JSON`);
  });

  it.each([
    ['town_life.json', { ...catalog, locale: 'es-PR' }, 'es-PR'],
    ['town_life.json', { ...catalog, locale: 'fr' }, 'fr'],
    ['fact_dictionary.json', { ...dictionary, locale: 'ar' }, 'ar'],
  ] as const)('rejects a %s with a different pack locale', async (file, data, locale) => {
    await expect(load({ ...enabledSpanishLifeFiles(), [`${spanish}/${file}`]: data })).rejects.toThrow(
      `${spanish}/${file}.locale "${locale}" must match selected Town pack "es"`,
    );
  });

  it.each([
    [null, 'town_life.json must be an object'],
    [{ ...catalog, version: '1' }, 'town_life.json.version must be 1'],
    [{ ...catalog, stray: true }, 'town_life.json has unknown keys: stray'],
    [{ ...catalog, storylets: {} }, 'town_life.json.storylets must be an array'],
    [withStorylet({ kind: 'quest' }), 'storylets[0].kind'],
    [withStorylet({ bucket: 'c' }), 'storylets[0].bucket'],
    [withStorylet({ graded: 'false' }), 'storylets[0].graded must be a boolean'],
    [withStorylet({ saliency: null }), 'storylets[0].saliency must be a number'],
    [withStorylet({ roomIds: ['  '] }), 'storylets[0].roomIds[0] must be nonempty'],
    [withStorylet({ requires: [{ actorId: 'clerk', value: 'colmado' }] }), 'requires[0].factId must be a string'],
    [withLine({ caption: '  ' }), 'lines[0].caption must be nonempty'],
    [withLine({ durationMs: '1000' }), 'lines[0].durationMs must be a number'],
    [withLine({ utterance: null }), 'lines[0].utterance must be an object'],
    [withLine({ utterance: { act: 'answer' } }), 'lines[0].utterance.act'],
    [withLine({ utterance: { ...ask.utterance, value: 'colmado' } }), 'lines[0].utterance has unknown keys: value'],
    [withLine({ utterance: { act: 'tell', factId: 'bread.location' } }), 'lines[0].utterance.value must be a string'],
    [withLine({ onReply: null }), 'lines[0].onReply must be a string'],
  ] as const)('rejects a malformed catalog at %s (%s)', async (data, message) => {
    await expect(load({ ...enabledSpanishLifeFiles(), [`${spanish}/town_life.json`]: data })).rejects.toThrow(message);
  });

  it.each([
    [{ ...dictionary, version: 2 }, 'fact_dictionary.json.version must be 1'],
    [{ ...dictionary, facts: null }, 'fact_dictionary.json.facts must be an array'],
    [withFact({ exclusive: null }), 'facts[0].exclusive must be a boolean'],
    [withFact({ ttlDays: undefined }), 'facts[0].ttlDays must be a number'],
    [withFact({ values: [null] }), 'facts[0].values[0] must be a string'],
    [withFact({ priors: [{ ...prior, extra: true }] }), 'priors[0] has unknown keys: extra'],
    [withFact({ priors: [{ ...prior, actorIds: 'clerk' }] }), 'priors[0].actorIds must be an array'],
  ] as const)('rejects a malformed dictionary at %s (%s)', async (data, message) => {
    await expect(load({ ...enabledSpanishLifeFiles(), [`${spanish}/fact_dictionary.json`]: data })).rejects.toThrow(message);
  });

  it('reports semantic violations from both contracts with the offending file path', async () => {
    await expect(load({ ...enabledSpanishLifeFiles(), [`${spanish}/fact_dictionary.json`]: withFact({ ttlDays: 0 }) }))
      .rejects.toThrow(`${spanish}/fact_dictionary.json: fact "bread.location" ttlDays must be null or a safe integer >= 1`);
    await expect(load({ ...enabledSpanishLifeFiles(), [`${spanish}/town_life.json`]: withLine({ onReply: 'missing' }) }))
      .rejects.toThrow(`${spanish}/town_life.json: storylet "find_bread": line "ask" replies to missing line "missing"`);
  });
});

describe('Town life audio', () => {
  it.each([
    ['ask', 'model_ask', {}, 'is missing from'],
    ['answer', 'clerk_answer', { model_ask: clips.model_ask }, 'is missing from'],
    ['ask', 'model_ask', { ...clips, model_ask: { path: clips.model_ask.path } }, 'needs positive recording evidence in'],
    ['ask', 'model_ask', { ...clips, model_ask: { ...clips.model_ask, recordedVoice: '  ' } }, 'needs positive recording evidence in'],
    ['ask', 'model_ask', { ...clips, model_ask: { ...clips.model_ask, metadata: { recorded: false } } }, 'needs positive recording evidence in'],
    ['ask', 'model_ask', { ...clips, model_ask: { ...clips.model_ask, metadata: { recorded: 'true' } } }, 'needs positive recording evidence in'],
    ['ask', 'model_ask', { ...clips, model_ask: { ...clips.model_ask, metadata: { recorded: null } } }, 'needs positive recording evidence in'],
  ] as const)('checks the selected recording for %s (%s) with entries %j', async (line, id, entries, reason) => {
    await expect(load({
      ...enabledSpanishLifeFiles(),
      [`${spanish}/audio_manifest.json`]: { schemaVersion: 1, clips: entries },
    })).rejects.toThrow(
      `${spanish}/town_life.json: storylet "find_bread" line "${line}" clip "${id}" ${reason} the selected audio manifest`,
    );
  });

  it.each(['languageCode', 'dialect'])('rejects conflicting declared audio %s only when life is enabled', async (key) => {
    const audio = { [`${spanish}/audio_manifest.json`]: { schemaVersion: 1, clips, [key]: 'fr-FR' } };
    await expect(load(audio)).resolves.not.toHaveProperty('life');
    await expect(load({ ...enabledSpanishLifeFiles(), ...audio })).rejects.toThrow(
      `selected audioManifest.${key} must match Town language "es-PR"`,
    );
  });

  it.each([
    [undefined, 'is missing from the selected audio manifest'],
    [{ metadata: { recorded: true } }, 'needs its own local audio path'],
    [{ path: 'audio/local.mp3' }, 'needs positive recording evidence'],
  ] as const)('rejects parent-only evidence with selected overlay %j', async (overlay, reason) => {
    await expect(load({
      ...lifeFiles(french, 'fr'),
      [`${french}/manifest.json`]: {
        extends: 'es', language: { code: 'fr-FR' }, files: { audioManifest: 'custom_audio.json' }, townLife: true,
      },
      [`${french}/custom_audio.json`]: {
        schemaVersion: 1, clips: { ...(overlay === undefined ? {} : { model_ask: overlay }), clerk_answer: clips.clerk_answer },
      },
    }, 'fr')).rejects.toThrow(`storylet "find_bread" line "ask" clip "model_ask" ${reason}`);
  });

  it('accepts a child catalog with its own recorded clips and declared audio locale', async () => {
    const pack = await load({
      ...lifeFiles(french, 'fr'),
      [`${french}/town_life.json`]: {
        ...withStorylet({ lines: [{ ...ask, caption: 'Où est le pain ?' }, { ...answer, caption: 'À l’épicerie.' }] }),
        locale: 'fr',
      },
      [`${french}/manifest.json`]: {
        extends: 'es', language: { code: 'fr-FR' }, files: { audioManifest: 'custom_audio.json' }, townLife: true,
      },
      [`${french}/custom_audio.json`]: { schemaVersion: 1, dialect: 'fr-FR', clips },
    }, 'fr');
    expect(pack.life?.catalog.locale).toBe('fr');
    expect(pack.audioManifest['model_ask']?.assetPath).toBe(`${french}/audio/model.mp3`);
  });

  it('does not use prototype properties as clips', async () => {
    const files = { ...enabledSpanishLifeFiles(), [`${spanish}/town_life.json`]: withLine({ clipId: 'constructor' }) };
    await expect(load(files)).rejects.toThrow('clip "constructor" is missing from the selected audio manifest');
  });

  it('requires a safe local audio path when called directly', async () => {
    const manifest = { clips: { ...clips, model_ask: { ...clips.model_ask, path: 'audio/../clip.mp3' } } };
    await expect(loadTownLifePack(memoryReader(lifeFiles()), 'es', 'es-PR', manifest))
      .rejects.toThrow('clip "model_ask".path has an unsafe path segment');
  });
});
