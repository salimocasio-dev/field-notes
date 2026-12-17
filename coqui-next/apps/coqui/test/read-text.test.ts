// @vitest-environment node
import { describe, expect, it, vi } from 'vitest';

import { holdingReadText } from '../src/start/read-text.ts';

const HELD = ['historia/audio/ready.json', 'historia/audio/marcas.json'];

describe('the reader that holds the build’s audio indexes', () => {
  it('fetches a listed index', async () => {
    const read = vi.fn((path: string) => Promise.resolve(`text of ${path}`));
    await expect(holdingReadText(read, HELD)('historia/audio/ready.json')).resolves.toBe(
      'text of historia/audio/ready.json',
    );
    expect(read).toHaveBeenCalledTimes(1);
  });

  it('refuses an unlisted dialect index at once, with no fetch', async () => {
    const read = vi.fn(() => Promise.resolve('x'));
    const held = holdingReadText(read, HELD);
    await expect(held('historia/audio/es/ready.json')).rejects.toThrow(/not in this build/u);
    await expect(held('historia/audio/es/marcas.json')).rejects.toThrow(Error);
    expect(read).not.toHaveBeenCalled();
  });

  it('fetches every other path as it is', async () => {
    const read = vi.fn((path: string) => Promise.resolve(path));
    const held = holdingReadText(read, HELD);
    for (const path of ['historia/datos/curso.json', 'historia/audio/es/x/ready.json.bak', 'historia/audio/clip.mp3']) {
      await expect(held(path)).resolves.toBe(path);
    }
    expect(read).toHaveBeenCalledTimes(3);
  });
});
