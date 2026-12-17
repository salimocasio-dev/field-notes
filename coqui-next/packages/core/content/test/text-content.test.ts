import { describe, expect, it } from 'vitest';
import { supportsRepasoCatalog, supportsWordPictureCatalog, WORD_PICTURE_INDEX_PATH, WordPictureIndex } from '@coqui/contracts';
import { ContentCatalog, OfflineDictionary, resolveTestedWord, SplitStoryLoader, StageExamLoader } from '../src/index';
import { memoryReader, repoJson } from './repo';

const game = { format: 'coqui.game.v1', id: 'story', items: [{ say: 'line' }] };
const lines = {
  format: 'coqui.lines.v1', id: 'story', lang: 'es', title: 'La casa',
  item_words: ['casa'], palabras: { local: 'casa', empty: '', dropped: '-', newEmpty: '' },
  clips: { line: { who: 'narr', text: 'La casa.', habla: 'casa' } },
};
const overlay = { format: 'coqui.lines.v1', id: 'story', extends: 'es', lang: 'es-PR' };

describe('split story safety and inheritance', () => {
  it('merges story and word overlays in order with null clip deletion and tracks changed clip text', async () => {
    const loader = new SplitStoryLoader(memoryReader({
      'content/games/story.json': game,
      'content/lines/es/story.json': lines,
      'content/lines/es-PR/story.json': {
        ...overlay, title: 'La casa de aquí', palabras: { local: 'hogar' },
        clips: { line: { text: 'El hogar.', habla: null }, second: { who: 'narr', text: 'Segunda.' } },
      },
      'content/lines/es/words.json': { format: 'coqui.words.v1', lang: 'es', words: { local: 'sitio', empty: 'vacío', old: 'viejo' } },
      'content/lines/es-PR/words.json': { format: 'coqui.words.v1', lang: 'es-PR', extends: 'es', words: { old: 'antiguo' } },
      'content/lines/es-PR-local/words.json': { format: 'coqui.words.v1', lang: 'es-PR-local', extends: 'es-PR' },
    }));
    const table = await loader.loadWords('es-PR-local');
    const { story, clipTextOwners, languageChain } = await loader.load('story', 'es-PR-local', table);
    expect(languageChain).toEqual(['es', 'es-PR', 'es-PR-local']);
    expect(story['title']).toBe('La casa de aquí');
    expect(story['items']).toEqual([{ say: 'line', w: 'casa' }]);
    expect(story['clips']).toEqual({ line: { who: 'narr', text: 'El hogar.' }, second: { who: 'narr', text: 'Segunda.' } });
    expect(clipTextOwners.get('line')).toBe(1);
    expect(clipTextOwners.get('second')).toBe(1);
    expect(story['palabras']).toEqual({ local: 'hogar', empty: 'vacío', old: 'antiguo', dropped: '-', newEmpty: '' });
    expect(resolveTestedWord('empty', lines.palabras, table.words)).toBe('vacío');
    expect(resolveTestedWord('dropped', lines.palabras, table.words)).toBe('-');
    expect(resolveTestedWord('unknown', lines.palabras, table.words)).toBe('unknown');
  });

  it('supports explicit story inheritance when the locale has no words file', async () => {
    const loader = new SplitStoryLoader(memoryReader({
      'content/games/story.json': game,
      'content/lines/es/story.json': lines,
      'content/lines/es-PR/story.json': { ...overlay, clips: { line: { who: 'other' } } },
    }));
    const found = await loader.load('story', 'es-PR');
    expect(found.story['clips']).toEqual({ line: { who: 'other', text: 'La casa.', habla: 'casa' } });
    expect(found.clipTextOwners.get('line')).toBe(0);
  });

  it.each(['../casa', 'casa/../../x', 'casa\\x', '%2e%2e', 'casa\n', 'words'])(
    'rejects unsafe or reserved story ID %j before reading anything',
    async (id) => {
      const paths: string[] = [];
      const read = memoryReader({}, paths);
      await expect(new SplitStoryLoader(read).load(id, 'es')).rejects.toThrow(/unsafe|reserved/iu);
      const catalog = new ContentCatalog(read);
      await expect(catalog.story(id)).rejects.toThrow(/unsafe|reserved/iu);
      await expect(catalog.book(id)).resolves.toBeNull();
      expect(paths).toEqual([]);
    },
  );

  it('rejects unsafe extends, cyclic extends, mismatched IDs and translated-line absence', async () => {
    const loader = new SplitStoryLoader(memoryReader({
      'content/games/story.json': game,
      'content/lines/es/story.json': { ...lines, extends: '../fr' },
      'content/lines/es-PR/story.json': { ...overlay, id: 'other' },
      'content/lines/aa/words.json': { format: 'coqui.words.v1', lang: 'aa', extends: 'bb' },
      'content/lines/bb/words.json': { format: 'coqui.words.v1', lang: 'bb', extends: 'aa' },
    }));
    await expect(loader.load('story', 'es')).rejects.toThrow(/unsafe/u);
    await expect(loader.load('story', 'es-PR')).rejects.toThrow(/mismatched story ID/u);
    await expect(loader.load('story', 'fr')).rejects.toThrow(/lines\/fr/u);
    await expect(loader.loadWords('aa')).rejects.toThrow(/circular/iu);
  });

  it('does not play an inherited recording against text rewritten by a dialect', async () => {
    const spanish = await repoJson<{ idioma?: object }>('historia/datos/curso.json');
    const town = await repoJson<{ language: object }>('content/town/es/manifest.json');
    const read = memoryReader({
      'historia/datos/curso.json': { ...spanish, idioma: town.language, cual: [], cuentos: {}, lugares: [] },
      'historia/datos/nivel.json': [],
      'historia/datos/llamadas.json': {},
      'historia/datos/fijos.json': { clips: {} },
      'historia/audio/ready.json': { clips: ['line', 'other'] },
      'historia/audio/marcas.json': { line: [0, 100], other: [0, 200] },
      'content/lines/es-PR/words.json': { format: 'coqui.words.v1', lang: 'es-PR', extends: 'es' },
      'content/lines/es/words.json': { format: 'coqui.words.v1', lang: 'es', words: {} },
      'content/games/story.json': game,
      'content/lines/es/story.json': { ...lines, clips: { ...lines.clips, other: { who: 'narr', text: 'Ya.' } } },
      'content/lines/es-PR/story.json': { ...overlay, clips: { line: { text: 'El hogar.' } } },
    });
    const catalog = new ContentCatalog(read);
    await catalog.story('story');
    expect(catalog.clip('line')).toBeNull();
    expect(catalog.clip('other')?.url).toBe('audio/other.mp3?v=0');
  });

  it('retries a failed course initialization and shares the successful retry', async () => {
    const files = memoryReader({
      'historia/datos/curso.json': { lugares: [], cuentos: {} },
      'historia/datos/nivel.json': [],
      'historia/datos/llamadas.json': {},
      'historia/datos/fijos.json': { clips: {} },
      'historia/audio/marcas.json': {},
    });
    let requests = 0;
    const catalog = new ContentCatalog((path) => {
      if (path.endsWith('/curso.json') && ++requests === 1) return Promise.reject(new Error('temporary'));
      return files(path);
    });
    await expect(catalog.load()).rejects.toThrow('temporary');
    expect(catalog.loaded).toBe(false);
    await Promise.all([catalog.load(), catalog.load()]);
    expect(requests).toBe(2);
    expect(catalog.loaded).toBe(true);
  });
});

describe('optional catalog data', () => {
  const repasoPath = 'historia/datos/repaso.json';
  const picturesPath = `historia/${WORD_PICTURE_INDEX_PATH}`;
  const required = {
    'historia/datos/curso.json': { lugares: [], cuentos: {} },
    'historia/datos/nivel.json': [],
    'historia/datos/llamadas.json': {},
    'historia/datos/fijos.json': { clips: {} },
    'historia/audio/marcas.json': {},
  };
  const valid = {
    [repasoPath]: { v: 1, frases: [], palabras: [{ w: 'casa', lugar: 'casa' }], extra: true },
    [picturesPath]: {
      v: 1, palabras: [{ w: 'casa', lugar: 'casa', picturable: true, img: 'word_assets/casa.png' }], extra: true,
    },
  };

  it('provides typed defaults before loading or when both optional files are missing', async () => {
    const paths: string[] = [];
    const catalog = new ContentCatalog(memoryReader(required, paths));
    expect(catalog.repaso).toBeNull();
    expect(catalog.wordPictureIndex).toBe(WordPictureIndex.empty);
    expect(paths).toEqual([]);
    await catalog.load();
    expect(catalog.loaded).toBe(true);
    expect(supportsRepasoCatalog(catalog)).toBe(true);
    expect(supportsWordPictureCatalog(catalog)).toBe(true);
    expect(catalog.repaso).toBeNull();
    expect(catalog.wordPictureIndex).toBe(WordPictureIndex.empty);
    expect(Object.hasOwn(WordPictureIndex.empty, 'palabras')).toBe(false);
  });

  describe.each([repasoPath, picturesPath])('fallback for %s', (badPath) => {
    it.each(['read rejection', 'invalid syntax', 'invalid schema'])('keeps the other file on %s', async (failure) => {
      const read = memoryReader({ ...required, ...valid });
      const catalog = new ContentCatalog((path) => {
        if (path !== badPath) return read(path);
        if (failure === 'read rejection') return Promise.reject(new Error('File unavailable'));
        return Promise.resolve(failure === 'invalid syntax' ? '{' : '{"v":1,"frases":[],"palabras":{}}');
      });
      await catalog.load();
      expect(catalog.loaded).toBe(true);
      if (badPath === repasoPath) {
        expect(catalog.repaso).toBeNull();
        expect(catalog.wordPictureIndex.entryFor('casa')?.image).toBe('word_assets/casa.png');
        expect(Object.hasOwn(catalog.wordPictureIndex, 'extra')).toBe(false);
      } else {
        expect(catalog.wordPictureIndex).toBe(WordPictureIndex.empty);
        expect(catalog.repaso?.word('casa')?.word).toBe('casa');
        expect(Object.keys(catalog.repaso ?? {})).not.toContain('extra');
      }
    });
  });
});

describe('dictionary failure and ranking', () => {
  it('performs one lazy read on concurrent warm/lookup and swallows failed reads', async () => {
    let reads = 0;
    const dictionary = OfflineDictionary.load(() => {
      reads++;
      return Promise.reject(new Error('file unavailable'));
    });
    expect(reads).toBe(0);
    await expect(Promise.all([dictionary.lookup('casa'), dictionary.warm(), dictionary.lookup('otro')]))
      .resolves.toEqual([[], undefined, []]);
    expect(await dictionary.lookup('casa')).toEqual([]);
    expect(reads).toBe(1);
  });

  it('prefers exact spelling and then the first normalized spelling with at most two unique meanings', async () => {
    const dictionary = OfflineDictionary.parse('L\tsi\tif\r\nL\tsí\tyes\rL\tdar\tto give\nF\tsí\tsi|dar');
    expect(await dictionary.lookup('¿SI?')).toEqual([{ headword: 'si', meaning: 'if' }]);
    expect(await dictionary.lookup('sî')).toEqual([{ headword: 'si', meaning: 'if' }]);
    expect(await dictionary.lookup('sí')).toEqual([
      { headword: 'sí', meaning: 'yes' },
      { headword: 'si', meaning: 'if' },
    ]);
  });

  it.each([
    'L\tcasa\thouse\nF\tcasas\tmissing',
    'L\tcasa\thouse\nL\tcasa\thome',
    `L\tcasa\t${'a'.repeat(81)}`,
    'L\tcasa\thouse\nF\tcasas\tcasa|casa|casa',
  ])('treats the whole TSV as empty after an invalid entry', async (tsv) => {
    expect(await OfflineDictionary.parse(tsv).lookup('casa')).toEqual([]);
  });
});

describe('stage exam validation', () => {
  const stem = 'content/check/es/stage_exam_a1_form1';

  it('rejects unsafe exam paths before calling the reader', async () => {
    const paths: string[] = [];
    const loader = new StageExamLoader(memoryReader({}, paths));
    await expect(loader.load('es', 'a1', '../form1')).rejects.toThrow(/unsafe/u);
    expect(paths).toEqual([]);
  });

  it.each([
    ['clip', (form: string, scripts: string) => [form.replaceAll('dele_es_a1_f1_l1_q1', 'missing_clip'), scripts], /missing exam clip/iu],
    ['task', (form: string, scripts: string) => [form, scripts.replaceAll('"taskId": "listening_t1"', '"taskId": "listening_t2"')], /invalid task link/iu],
    ['picture', (form: string, scripts: string) => [form.replace('word_assets/', '../word_assets/'), scripts], /unsafe/iu],
    ['passage', (form: string, scripts: string) => [form.replace('"passageId": "r1_p1"', '"passageId": "missing"'), scripts], /unknown passage/iu],
    ['test', (form: string, scripts: string) => [form, scripts.replace('dele_es_a1_form1', 'siele_es_form1')], /does not match/iu],
  ] as const)('rejects an invalid %s link in the real exam', async (_name, mutate, diagnostic) => {
    const form = JSON.stringify(await repoJson(`${stem}.json`), null, 2);
    const scripts = JSON.stringify(await repoJson(`${stem}_scripts.json`), null, 2);
    const [badForm, badScripts] = mutate(form, scripts);
    const files = new Map([
      [`${stem}.json`, badForm], [`${stem}_scripts.json`, badScripts],
    ]);
    const loader = new StageExamLoader((path) => {
      const data = files.get(path);
      return data === undefined ? Promise.reject(new Error('missing')) : Promise.resolve(data);
    });
    await expect(loader.load('es')).rejects.toThrow(diagnostic);
  });
});
