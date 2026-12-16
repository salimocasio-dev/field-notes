// Ports coqui_platform test/storage_info_test.dart, "storage spaces".
import { describe, expect, it } from 'vitest';
import { CoquiStorage, openNativeStorage, openWebStorage, type StringBackend } from '../src/index';
import { FakeNativeStorage, FakeStorage, pluginError } from './fakes';

// What the old app leaves in localStorage.
const old: Readonly<Record<string, string>> = {
  'coqui.palabras.v1': '{"palabras":{},"v":1}',
  'coqui.juego.ult': '{"la-lluvia:3":"b"}',
  'coqui.juego.mem': '{"nombre":"Ana"}',
  'coqui.leer.tam': '2',
  'coqui.hablaprueba': '{}',
};

const open = (initial = old): { raw: FakeStorage; storage: CoquiStorage } => {
  const raw = new FakeStorage(initial);
  return { raw, storage: openWebStorage(raw) };
};

describe('storage spaces', () => {
  it('the progress space has no prefix', async () => {
    const { raw, storage } = open();
    expect(storage.progress.read('coqui.palabras.v1')).toBe(old['coqui.palabras.v1']);
    await storage.progress.write('coqui.palabras.v1', '{"v":2}');
    expect(raw.data.get('coqui.palabras.v1')).toBe('{"v":2}');
  });

  it('a space is the prefix coqui.<name>.', async () => {
    const { raw, storage } = open();
    expect(storage.space('juego').read('ult')).toBe(old['coqui.juego.ult']);
    expect(storage.space('juego').read('mem')).toBe(old['coqui.juego.mem']);
    expect(storage.space('leer').read('tam')).toBe('2');
    await storage.space('leer').write('tam', '3');
    expect(raw.data.get('coqui.leer.tam')).toBe('3');
    await storage.space('library').write('x', 'y');
    expect(raw.data.get('coqui.library.x')).toBe('y');
  });

  it('nothing is deleted by use', async () => {
    const { raw, storage } = open();
    await storage.space('juego').write('ult', '{}');
    for (const key of Object.keys(old)) expect(raw.data.has(key)).toBe(true);
  });

  it('spaces do not see each other, and are cached', async () => {
    const { storage } = open({});
    await storage.space('a').write('k', '1');
    expect(storage.space('b').read('k')).toBeNull();
    expect(storage.progress.read('k')).toBeNull();
    expect(storage.space('a')).toBe(storage.space('a'));
  });

  it('the progress space lists every coqui. key in full, nothing else', () => {
    const { storage } = open({
      ...old,
      'flutter.x': '1',
      'other.site': '2',
      coquiX: '3',
      'coqui.hablaprueba.run': '4',
    });
    expect(storage.progress.keys().sort()).toEqual(
      [...Object.keys(old), 'coqui.hablaprueba.run'].sort(),
    );
  });

  it('a space lists its own keys, prefix stripped', () => {
    const { storage } = open();
    expect(storage.space('juego').keys().sort()).toEqual(['mem', 'ult']);
    expect(storage.space('leer').keys()).toEqual(['tam']);
    expect(storage.space('nada').keys()).toEqual([]);
  });

  it('keys follow writes and deletes, and the listing is a snapshot', async () => {
    const { storage } = open({});
    const space = storage.space('a');
    await space.write('one', '1');
    await space.write('two', '2');
    expect(space.keys().sort()).toEqual(['one', 'two']);
    for (const key of space.keys()) await space.delete(key);
    expect(space.keys()).toEqual([]);
  });

  it('delete removes only the targeted key', async () => {
    const { raw, storage } = open();
    await storage.space('leer').write('extra', '1');
    await storage.space('juego').write('extra', '2');
    await storage.space('leer').delete('extra');
    await storage.space('leer').delete('missing');
    expect(raw.data.has('coqui.leer.extra')).toBe(false);
    expect(storage.space('juego').read('extra')).toBe('2');
    expect(storage.space('leer').read('tam')).toBe('2');
  });

  it('a backend that cannot list makes keys() throw', () => {
    const backend: StringBackend = {
      read: () => null,
      write: () => Promise.resolve(),
      delete: () => Promise.resolve(),
      keys: () => {
        throw new Error('no listing');
      },
    };
    const storage = new CoquiStorage(backend);
    expect(() => storage.progress.keys()).toThrow('no listing');
    expect(() => storage.space('a').keys()).toThrow('no listing');
  });

  it('a space name is letters, digits, _ or -', () => {
    const { storage } = open({});
    for (const name of ['', 'a.b', 'a b', 'a\n']) {
      expect(() => storage.space(name)).toThrow(TypeError);
    }
    expect(() => storage.space('town_es-1')).not.toThrow();
  });

  it('a blocked or full localStorage reads null and does not fail writes', async () => {
    const raw = new FakeStorage({ 'coqui.a': '1' });
    const blocked = (): never => {
      throw new Error('SecurityError');
    };
    raw.getItem = blocked;
    raw.setItem = blocked;
    raw.removeItem = blocked;
    const storage = openWebStorage(raw);
    expect(storage.progress.read('coqui.a')).toBeNull();
    await expect(storage.progress.write('coqui.a', '2')).resolves.toBeUndefined();
    await expect(storage.progress.delete('coqui.a')).resolves.toBeUndefined();
  });
});

describe('native storage', () => {
  const seeded = (): FakeNativeStorage => {
    const plugin = new FakeNativeStorage();
    plugin.prefs.set('coqui.shared.v1', 'one');
    plugin.prefs.set('flutter.other', 'x');
    return plugin;
  };

  it('loads once, then reads synchronously and lists only coqui. keys', async () => {
    const plugin = seeded();
    const storage = await openNativeStorage(plugin);
    expect(storage.progress.read('coqui.shared.v1')).toBe('one');
    expect(storage.progress.keys()).toEqual(['coqui.shared.v1']);
    plugin.prefs.set('coqui.shared.v1', 'two');
    expect(storage.progress.read('coqui.shared.v1')).toBe('one');
    await storage.reload();
    expect(storage.progress.read('coqui.shared.v1')).toBe('two');
    expect(plugin.calls).toEqual(['prefsGetAll', 'prefsGetAll']);
  });

  it('changes the cache only after the native side succeeded', async () => {
    const plugin = seeded();
    const storage = await openNativeStorage(plugin);
    plugin.fail = (call) => (call.startsWith('prefs') ? pluginError('X') : null);
    await expect(storage.progress.write('coqui.shared.v1', 'new')).rejects.toThrow('X');
    await expect(storage.progress.delete('coqui.shared.v1')).rejects.toThrow('X');
    expect(storage.progress.read('coqui.shared.v1')).toBe('one');
    plugin.fail = () => null;
    await storage.space('juego').write('ult', 'u');
    expect(plugin.prefs.get('coqui.juego.ult')).toBe('u');
    expect(storage.space('juego').read('ult')).toBe('u');
    await storage.space('juego').delete('ult');
    expect(storage.space('juego').read('ult')).toBeNull();
    expect(plugin.prefs.has('coqui.juego.ult')).toBe(false);
  });

  it('keeps writes in call order', async () => {
    const plugin = seeded();
    const storage = await openNativeStorage(plugin);
    await Promise.all([
      storage.progress.write('coqui.a', '1'),
      storage.progress.write('coqui.a', '2'),
    ]);
    expect(storage.progress.read('coqui.a')).toBe('2');
    expect(plugin.prefs.get('coqui.a')).toBe('2');
  });

  it('refuses a key without the coqui. prefix', async () => {
    const plugin = seeded();
    const storage = await openNativeStorage(plugin);
    expect(() => storage.progress.read('flutter.other')).toThrow(TypeError);
    await expect(storage.progress.write('other', '1')).rejects.toThrow(TypeError);
    await expect(storage.progress.delete('flutter.other')).rejects.toThrow(TypeError);
    expect(plugin.prefs.get('flutter.other')).toBe('x');
  });
});

describe('what start over and a restore need from native storage', () => {
  it('flush waits for the writes before it', async () => {
    const plugin = new FakeNativeStorage();
    const storage = await openNativeStorage(plugin);
    await Promise.all([storage.progress.write('coqui.a', '1'), storage.flush()]);
    expect(plugin.calls).toEqual(['prefsGetAll', 'prefsSet coqui.a', 'prefsFlush']);
  });

  it('rawKeys lists every coqui. key, also those that are not readable text', async () => {
    const plugin = new FakeNativeStorage();
    plugin.prefs.set('coqui.a', '1');
    plugin.otherPrefs.set('coqui.count', 5);
    const storage = await openNativeStorage(plugin);
    expect(storage.progress.keys()).toEqual(['coqui.a']);
    await expect(storage.rawKeys()).resolves.toEqual(['coqui.a', 'coqui.count']);
    const web = openWebStorage(new FakeStorage({ 'coqui.b': '1', other: '2' }));
    await expect(web.rawKeys()).resolves.toEqual(['coqui.b']);
    await expect(web.flush()).resolves.toBeUndefined();
  });
});
