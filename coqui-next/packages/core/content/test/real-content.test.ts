import { createHash } from 'node:crypto';
import { readdir, stat } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';
import {
  RepasoData, repasoDataOf, supportsRepasoCatalog, supportsWordPictureCatalog,
  WORD_PICTURE_INDEX_PATH, WordPictureIndex, wordPictureIndexOf,
} from '@coqui/contracts';
import {
  ContentCatalog, OfflineDictionary, recordedTownLine, SPANISH_DICTIONARY_NOTICE_PATH,
  SPANISH_DICTIONARY_PATH, SplitStoryLoader, StageExamLoader, TownPackLoader,
} from '../src/index';
import { readRepo, repoJson, root } from './repo';

describe('canonical course files', () => {
  it('loads each of the 70 shared games with its actual Spanish lines', async () => {
    const loader = new SplitStoryLoader(readRepo);
    const words = await loader.loadWords('es');
    const games = (await readdir(new URL('content/games/', root))).filter((name) => name.endsWith('.json'));
    expect(games).toHaveLength(70);
    const rawWords = await repoJson<{ words: Record<string, string> }>('content/lines/es/words.json');
    expect(words.words).toEqual(rawWords.words);
    for (const file of games) {
      const id = file.slice(0, -5);
      const raw = await repoJson<{ id: string; title: string; clips: Record<string, { text: string }> }>(`content/lines/es/${file}`);
      const { story } = await loader.load(id, 'es', words);
      expect(story['id']).toBe(id);
      expect(story['title']).toBe(raw.title);
      expect(story['clips']).toEqual(raw.clips);
      expect(Object.values(raw.clips).every((clip) => typeof clip.text === 'string' && clip.text.trim() !== '')).toBe(true);
    }
    await expect(loader.load('la-lluvia', 'fr')).rejects.toThrow(/lines\/fr/u);
    await expect(loader.load('la-lluvia', 'ar')).rejects.toThrow(/lines\/ar/u);
  });

  it('reads review data eagerly and caches books and played stories on demand', async () => {
    const paths: string[] = [];
    const catalog = new ContentCatalog((path) => {
      paths.push(path);
      return readRepo(path);
    });
    expect(catalog.places).toEqual([]);
    expect(catalog.meta('la-lluvia')).toBeNull();
    await Promise.all([catalog.load(), catalog.load()]);
    expect(paths.filter((path) => path === 'historia/datos/curso.json')).toHaveLength(1);
    expect(paths).not.toContain('content/games/la-lluvia.json');
    expect(paths).not.toContain('historia/libros/la-lluvia.json');
    expect(catalog.places).toHaveLength(10);
    expect(catalog.levelItems).toHaveLength(52);
    expect(catalog.pairs.length).toBeGreaterThan(120);
    expect(catalog.meta('la-lluvia')?.title).toBe('La lluvia');
    expect(catalog.callFor('casa')).toEqual(catalog.callsFor('casa')[0]);
    const { repaso, wordPictureIndex } = catalog;
    expect(supportsRepasoCatalog(catalog)).toBe(true);
    expect(supportsWordPictureCatalog(catalog)).toBe(true);
    expect(repaso).toBeInstanceOf(RepasoData);
    expect(repaso?.sentences).toHaveLength(632);
    expect(repaso?.words).toHaveLength(167);
    expect(repaso?.word('casa')).toMatchObject({ meaning: 'house' });
    expect(wordPictureIndex).toBeInstanceOf(WordPictureIndex);
    expect(wordPictureIndex.length).toBe(167);
    expect(wordPictureIndex.entryFor('casa')).toMatchObject({ image: 'word_assets/casa.png' });
    expect(repasoDataOf(catalog)).toBe(repaso);
    expect(wordPictureIndexOf(catalog)).toBe(wordPictureIndex);
    await catalog.load();
    expect(catalog.repaso).toBe(repaso);
    expect(catalog.wordPictureIndex).toBe(wordPictureIndex);
    expect(paths.filter((path) => path === 'historia/datos/repaso.json')).toHaveLength(1);
    expect(paths.filter((path) => path === `historia/${WORD_PICTURE_INDEX_PATH}`)).toHaveLength(1);
    expect(catalog.clip(catalog.fixedClip('story_your_turn'))?.text).toBeTruthy();
    const [first, second, book, again] = await Promise.all([
      catalog.story('la-lluvia'), catalog.story('la-lluvia'), catalog.book('la-lluvia'), catalog.book('la-lluvia'),
    ]);
    expect(first).toBe(second);
    expect(book).toBe(again);
    expect(book?.pages.length).toBeGreaterThan(0);
    expect(paths.filter((path) => path === 'content/games/la-lluvia.json')).toHaveLength(1);
    expect(paths.filter((path) => path === 'historia/libros/la-lluvia.json')).toHaveLength(1);
    const lines = await catalog.linesWith('lluvia', ['la-lluvia']);
    expect(lines.length).toBeGreaterThan(0);
    for (const line of lines) expect(catalog.clip(line.clipId)?.text).toBe(line.text);
  });

  it('exposes frozen legacy fields through direct reads and the Review enumeration path', async () => {
    const catalog = new ContentCatalog(readRepo);
    await catalog.load();
    const { repaso, wordPictureIndex } = catalog;
    if (repaso === null) throw new Error('Canonical Repaso data is missing');
    for (const [parsed, path, keys] of [
      [repaso, 'historia/datos/repaso.json', ['v', 'frases', 'palabras']],
      [wordPictureIndex, `historia/${WORD_PICTURE_INDEX_PATH}`, ['v', 'palabras']],
    ] as const) {
      const legacy: Readonly<Record<string, unknown>> = Object.fromEntries(Object.entries(parsed));
      const source = await repoJson<Readonly<Record<string, unknown>>>(path);
      for (const key of keys) {
        const value = legacy[key];
        expect(value).toEqual(source[key]);
        expect(Object.getOwnPropertyDescriptor(parsed, key)).toEqual({
          value, enumerable: true, writable: false, configurable: false,
        });
        if (key === 'v') continue;
        expect(value).toBeInstanceOf(Array);
        expect(value).toHaveLength(key === 'frases' ? 632 : 167);
        expect(Object.isFrozen(value)).toBe(true);
        const first: unknown = Array.isArray(value) ? value[0] : undefined;
        expect(first).toBeTypeOf('object');
        expect(Object.isFrozen(first)).toBe(true);
      }
    }
    const sentences = Object.getOwnPropertyDescriptor(repaso, 'frases')?.value as
      readonly { tokens: readonly unknown[] }[] | undefined;
    expect(sentences?.[0]?.tokens).toContain('casa');
    expect(Object.isFrozen(sentences?.[0]?.tokens)).toBe(true);
  });

  it('uses the verbatim dictionary and attribution files and preserves exact-form precedence', async () => {
    for (const [path, hash] of [
      [SPANISH_DICTIONARY_PATH, '1831130940f9907741462b7634116857d16f3aa80f17433891a35edb5af27298'],
      [SPANISH_DICTIONARY_NOTICE_PATH, '2222124703312ffd7b339cf2ad055fff8c9128df659eeff308877b9986c4939b'],
    ] as const) {
      expect(createHash('sha256').update(await readRepo(path)).digest('hex')).toBe(hash);
    }
    const dictionary = OfflineDictionary.load(readRepo);
    expect(await dictionary.lookup('¡FUI!')).toEqual([
      { headword: 'ser', meaning: 'to be (identity or description); to exist' },
      { headword: 'ir', meaning: 'to go' },
    ]);
    expect((await dictionary.lookup('él'))[0]?.headword).toBe('él');
    expect((await dictionary.lookup('el'))[0]?.headword).toBe('el');
    expect(await dictionary.lookup('xyzzyxyz')).toEqual([]);
  });
});

describe('canonical Town packs', () => {
  it('verifies all 2,789 Spanish manifest entries against disk and all 1,918 recorded dialogue rules', async () => {
    const pack = await new TownPackLoader(readRepo).load('es');
    expect(pack.language.code).toBe('es-PR');
    expect(Object.keys(pack.items)).toHaveLength(923);
    expect(Object.keys(pack.npcs)).toHaveLength(26);
    expect(Object.keys(pack.rooms)).toHaveLength(25);
    expect(Object.keys(pack.signs)).toHaveLength(42);
    expect(Object.keys(pack.countWords)).toHaveLength(5);
    expect(Object.keys(pack.digitWords)).toHaveLength(30);
    expect(pack.layout.streets).toHaveLength(19);
    expect(pack.houseTurns?.slots).toHaveLength(14);
    expect(pack.dialogueRules).toHaveLength(2185);
    expect(pack.audioReport.total).toBe(2789);
    expect(pack.audioReport.recorded).toBe(2419);
    expect(pack.audioReport.skippedIds).toHaveLength(370);
    const disk = new Set(await readdir(new URL('content/town/es/audio/es-PR/', root)));
    expect(disk.size).toBe(2419);
    for (const entry of Object.values(pack.audioManifest)) {
      const filename = entry.path.split('/').at(-1) ?? '';
      expect(disk.has(filename)).toBe(pack.recordedClipIds.has(entry.clipId));
    }
    let literal = 0;
    let rendered = 0;
    for (const rule of pack.dialogueRules) {
      const selected = recordedTownLine(pack, rule);
      if (rule.clipId !== null && pack.recordedClipIds.has(rule.clipId)) {
        expect(selected?.text, rule.id).toBe(pack.audioManifest[rule.clipId]?.text);
        if (rule.template.includes('{')) rendered++;
        else literal++;
      } else {
        expect(selected, rule.id).toBeNull();
      }
    }
    expect(literal).toBe(1894);
    expect(rendered).toBe(24);
  });

  it.each([['fr', 'fr-FR', 'ltr'], ['ar', 'ar-XA', 'rtl']])(
    'loads %s with its own data and does not play any of its 56 unrecorded clips',
    async (code, language, direction) => {
      const pack = await new TownPackLoader(readRepo).load(code);
      expect(pack.language.code).toBe(language);
      expect(pack.language.direction).toBe(direction);
      expect(pack.layout.buildings).toHaveLength(2);
      expect(Object.keys(pack.items)).toHaveLength(18);
      expect(Object.keys(pack.rooms)).toHaveLength(2);
      expect(Object.keys(pack.npcs)).toHaveLength(1);
      expect(pack.houseTurns).toBeNull();
      expect(pack.audioReport.total).toBe(56);
      expect(pack.audioReport.skippedIds).toHaveLength(56);
      expect(pack.recordedClipIds.size).toBe(0);
      for (const rule of pack.dialogueRules) expect(recordedTownLine(pack, rule)).toBeNull();
    },
  );
});

describe('canonical DELE exam', () => {
  it('preserves all four papers and 17 unpublished scripts losslessly and validates their links', async () => {
    const paths: string[] = [];
    const loader = new StageExamLoader((path) => {
      paths.push(path);
      return readRepo(path);
    });
    const exam = await loader.load('es');
    const stem = 'content/check/es/stage_exam_a1_form1';
    const raw = await repoJson<{
      papers: { skill: string; tasks: { items: { isExample?: boolean; points?: number }[] }[] }[];
    }>(`${stem}.json`);
    expect(exam.test).toEqual(raw);
    expect(exam.scripts).toEqual(await repoJson(`${stem}_scripts.json`));
    expect(raw.papers.map((paper) => [paper.skill, paper.tasks.length])).toEqual([
      ['reading', 4], ['listening', 4], ['writing', 2], ['speaking', 3],
    ]);
    const scored = raw.papers.slice(0, 2).map((paper) =>
      paper.tasks.flatMap((task) => task.items).filter((item) => !item.isExample && (item.points ?? 1) > 0).length,
    );
    expect(scored).toEqual([25, 25]);
    expect(Object.keys(exam.clips)).toHaveLength(17);
    expect(exam.requiredClipIds).toHaveLength(17);
    expect(exam.missingRecordedClipIds).toEqual(exam.requiredClipIds);
    expect(exam.audioManifest).toBeNull();
    expect(exam.soundTestClipId).toBe('dele_es_a1_sound_test');
    expect(paths).not.toContain('content/check/es/audio_manifest.json');
    expect(Object.values(exam.clips).every((clip) => !clip.recorded && clip.audioPath === null)).toBe(true);
    expect(Object.keys(exam.picturePaths).length).toBeGreaterThan(0);
    for (const path of Object.values(exam.picturePaths)) expect((await stat(new URL(path, root))).isFile()).toBe(true);
  });
});
