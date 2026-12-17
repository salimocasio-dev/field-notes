import type { VoiceTestContent } from '@coqui/feature-speaking';

// voice_test_data.dart: the voice test's content, read from `historia/datos/prueba-voz.json`: its
// lines and the Spanish words around them.

export const VOICE_TEST_PATH = 'historia/datos/prueba-voz.json';

const LABEL_NAMES = [
  'listening',
  'processing',
  'unavailable',
  'again',
  'mic',
  'next',
  'progress',
] as const;

const isRow = (value: unknown): value is Readonly<Record<string, unknown>> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

function text(value: unknown, what: string): string {
  if (typeof value !== 'string') throw new TypeError(`prueba-voz.json: ${what}`);
  return value;
}

/** The file's text as the voice test's content. Throws when it is not in the file's shape. */
export function parseVoiceTest(source: string): VoiceTestContent {
  const root: unknown = JSON.parse(source);
  if (!isRow(root) || !Array.isArray(root['lines']) || !isRow(root['labels'])) {
    throw new TypeError('prueba-voz.json: lines and labels');
  }
  const { labels } = root;
  const lines = (root['lines'] as unknown[]).map((line, i) => {
    if (!isRow(line) || !Array.isArray(line['g'])) throw new TypeError(`prueba-voz.json: line ${String(i)}`);
    const targets = (line['g'] as unknown[]).map((target, j) => {
      if (!Array.isArray(target) || !Array.isArray(target[1])) {
        throw new TypeError(`prueba-voz.json: line ${String(i)} target ${String(j)}`);
      }
      const forms = (target[1] as unknown[]).map((form) => text(form, 'a form'));
      return { word: text(target[0], 'a word'), forms };
    });
    const hint = line['h'];
    return {
      text: text(line['t'], `line ${String(i)} text`),
      ...(typeof hint === 'string' ? { hint } : {}),
      targets,
    };
  });
  const read = (name: (typeof LABEL_NAMES)[number]): string => text(labels[name], `labels.${name}`);
  return {
    lines,
    labels: {
      listening: read('listening'),
      processing: read('processing'),
      unavailable: read('unavailable'),
      again: read('again'),
      mic: read('mic'),
      next: read('next'),
      progress: read('progress'),
    },
  };
}
