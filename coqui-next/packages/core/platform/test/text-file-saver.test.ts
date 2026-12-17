import { describe, expect, it } from 'vitest';
import {
  checkTextFileName,
  createNativeTextFileSaver,
  createWebTextFileSaver,
  textMimeEssence,
  type NativeBackupFilePlugin,
  type WebDownloadHost,
} from '../src/index';

type SaveTextPlugin = Pick<NativeBackupFilePlugin, 'saveText'>;

function recordingPlugin(location: string | null | undefined): {
  plugin: SaveTextPlugin;
  calls: { fileName: string; mimeType: string; text: string }[];
} {
  const calls: { fileName: string; mimeType: string; text: string }[] = [];
  return {
    calls,
    plugin: {
      saveText: (options) => {
        calls.push(options);
        return Promise.resolve(location === undefined ? {} : { location });
      },
    },
  };
}

const TSV = 'text/tab-separated-values;charset=utf-8';
const MD = 'text/markdown;charset=utf-8';

describe('native text file saver', () => {
  it.each([
    ['es-en.tsv', TSV, 'a\tb\n'],
    ['NOTICE.md', MD, '# Notice\n'],
  ])('sends the exact name and MIME type of %s', async (fileName, mimeType, text) => {
    const { plugin, calls } = recordingPlugin('file:///x');
    await createNativeTextFileSaver(plugin, () => 'android').save({ fileName, mimeType, text });
    expect(calls).toEqual([{ fileName, mimeType, text }]);
  });

  it('names the place for each phone', async () => {
    const file = { fileName: 'es-en.tsv', mimeType: TSV, text: 'x' };
    const ios = createNativeTextFileSaver(recordingPlugin('/Documents/es-en.tsv').plugin, () => 'ios');
    const android = createNativeTextFileSaver(recordingPlugin('content://x').plugin, () => 'android');
    await expect(ios.save(file)).resolves.toBe('the Files app');
    await expect(android.save(file)).resolves.toBe('the folder you picked');
  });

  it.each([[null], [undefined]])('resolves null on cancel (%s)', async (location) => {
    const saver = createNativeTextFileSaver(recordingPlugin(location).plugin, () => 'android');
    await expect(
      saver.save({ fileName: 'NOTICE.md', mimeType: MD, text: 'x' }),
    ).resolves.toBeNull();
  });

  it.each(['', '.hidden', 'a/b', 'a\\b', 'a\nb', 'a\u0000b', 'a\u007fb', `${'x'.repeat(256)}.tsv`])(
    'rejects the file name %j without calling the plugin',
    async (fileName) => {
      const { plugin, calls } = recordingPlugin('x');
      await expect(
        createNativeTextFileSaver(plugin).save({ fileName, mimeType: TSV, text: 'x' }),
      ).rejects.toThrow(TypeError);
      expect(calls).toEqual([]);
    },
  );

  it.each([
    'image/png',
    'application/pdf',
    'text/plain;charset=latin1',
    'text/plain; charset="iso-8859-1"',
    'text',
    'text/',
    '/plain',
    '"; x',
    '',
    'text/plain;',
    'text/plain;charset',
    'text/plain\n',
  ])('rejects the MIME type %j without calling the plugin', async (mimeType) => {
    const { plugin, calls } = recordingPlugin('x');
    await expect(
      createNativeTextFileSaver(plugin).save({ fileName: 'a.txt', mimeType, text: 'x' }),
    ).rejects.toThrow(TypeError);
    expect(calls).toEqual([]);
  });

  it('allows a name of 255 units', () => {
    expect(() => {
      checkTextFileName(`${'x'.repeat(251)}.tsv`);
    }).not.toThrow();
  });
});

describe('textMimeEssence', () => {
  it.each([
    ['text/tab-separated-values;charset=utf-8', 'text/tab-separated-values'],
    ['Text/Markdown ; Charset = "UTF-8"', 'text/markdown'],
    ['text/plain', 'text/plain'],
    ['text/plain; charset="utf\\-8"', 'text/plain'],
    ['application/json;charset=UTF-8', 'application/json'],
    ['text/csv; header=present; charset=utf-8', 'text/csv'],
  ])('%j is %s', (mimeType, essence) => {
    expect(textMimeEssence(mimeType)).toBe(essence);
  });
});

describe('web text file saver', () => {
  function host(): { host: WebDownloadHost; log: string[]; blobs: Blob[]; timers: [() => void, number][] } {
    const log: string[] = [];
    const blobs: Blob[] = [];
    const timers: [() => void, number][] = [];
    const anchor = {
      href: '',
      download: '',
      style: { display: '' },
      click: () => {
        log.push(`click ${anchor.download}`);
      },
      remove: () => {
        log.push('remove');
      },
    };
    return {
      log,
      blobs,
      timers,
      host: {
        document: {
          createElement: () => anchor,
          body: { append: () => log.push('append') },
        } as unknown as Document,
        URL: {
          createObjectURL: (blob) => {
            blobs.push(blob);
            return 'blob:7';
          },
          revokeObjectURL: (url) => log.push(`revoke ${url}`),
        },
        setTimeout: (handler, ms) => timers.push([handler, ms]),
      },
    };
  }

  it('downloads under the exact name and MIME type, and revokes after 60 s', async () => {
    const web = host();
    await expect(
      createWebTextFileSaver(web.host).save({ fileName: 'es-en.tsv', mimeType: TSV, text: 'ñ\t1' }),
    ).resolves.toBe('your downloads');
    expect(web.log).toEqual(['append', 'click es-en.tsv', 'remove']);
    expect(web.blobs[0]?.type).toBe(TSV);
    expect(await web.blobs[0]?.text()).toBe('ñ\t1');
    expect(web.timers[0]?.[1]).toBe(60_000);
    web.timers[0]?.[0]();
    expect(web.log.at(-1)).toBe('revoke blob:7');
  });

  it('rejects a bad name or MIME type before any download', async () => {
    const web = host();
    const saver = createWebTextFileSaver(web.host);
    await expect(saver.save({ fileName: '.x', mimeType: MD, text: 'x' })).rejects.toThrow(TypeError);
    await expect(
      saver.save({ fileName: 'a.png', mimeType: 'image/png', text: 'x' }),
    ).rejects.toThrow(TypeError);
    expect(web.log).toEqual([]);
  });
});
