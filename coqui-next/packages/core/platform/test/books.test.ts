// Ports coqui_platform test/book_ids_test.dart, and checks both book stores.
import { BOOK_DB_NAME, BOOK_DB_STORE, BookStorageFullError } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  bookFileName,
  bookIdFromFileName,
  checkBookId,
  createNativeBookFileStore,
  createNativeRestoreJournal,
  createWebBookFileStore,
  createWebRestoreJournal,
  MAX_BOOK_ID_BYTES,
} from '../src/index';
import { FakeIdb, FakeNativeStorage, pluginError } from './fakes';

const safe = /^[0-9a-f]+\.book$/;

describe('book ids', () => {
  it('an empty id throws', () => {
    expect(() => {
      checkBookId('');
    }).toThrow(TypeError);
    expect(() => bookFileName('')).toThrow(TypeError);
  });

  it('awkward ids make safe names', () => {
    for (const id of [
      '/',
      '\\',
      '..',
      '.',
      '../../etc/passwd',
      'a/b\\c',
      'nul\u0000char',
      'with spaces',
      'canción-niño-año',
      '📚',
      'biblioteca-1733000000000-ab12',
    ]) {
      expect(bookFileName(id)).toMatch(safe);
    }
  });

  it('distinct ids make distinct names, also lower-cased', () => {
    const ids = ['a', 'a=', 'a==', 'A', 'a.', '.a', 'a/', 'ñ', 'n', 'Abc', 'abc', 'ABC', 'aBc'];
    expect(new Set(ids.map((id) => bookFileName(id).toLowerCase())).size).toBe(ids.length);
  });

  it('100 bytes is the longest id', () => {
    expect(MAX_BOOK_ID_BYTES).toBe(100);
    expect(bookFileName('x'.repeat(100))).toMatch(safe);
    expect(() => bookFileName('x'.repeat(101))).toThrow(TypeError);
    expect(bookFileName('ñ'.repeat(50))).toMatch(safe);
    expect(() => bookFileName('ñ'.repeat(51))).toThrow(TypeError);
  });

  it('bookIdFromFileName is the inverse of bookFileName', () => {
    // A leading U+FEFF is part of the id, not a byte order mark to drop.
    expect(bookFileName('\uFEFFa')).toBe('efbbbf61.book');
    for (const id of ['a', '\uFEFFa', 'la-lluvia', 'canción-niño', '📚', 'x'.repeat(100)]) {
      expect(bookIdFromFileName(bookFileName(id))).toBe(id);
    }
    expect(bookFileName('a')).toBe('61.book');
  });

  it('anything else is null', () => {
    const a = bookFileName('a');
    for (const name of [
      `${a}.1-2.tmp`,
      `${a}.123.tmp`,
      '61.BOOK',
      'AB.book',
      '6C.book',
      '616.book',
      'zz.book',
      'ff.book',
      '.book',
      '61.txt',
      '61',
      '',
      'hello.book',
      `${'61'.repeat(101)}.book`,
    ]) {
      expect(bookIdFromFileName(name), name).toBeNull();
    }
  });
});

describe('web book store', () => {
  it('writes, reads, lists and deletes in coqui_books v1, store books, key = id', async () => {
    const idb = new FakeIdb();
    const store = createWebBookFileStore(idb.factory);
    expect(await store.readBook('a')).toBeNull();
    await store.writeBook('a', 'body a');
    await store.writeBook('ñ', 'body ñ');
    expect(idb.versions.get(BOOK_DB_NAME)).toBe(1);
    expect(idb.store(BOOK_DB_NAME, BOOK_DB_STORE).get('a')).toBe('body a');
    expect(await store.readBook('ñ')).toBe('body ñ');
    expect([...(await store.bookIds())].sort()).toEqual(['a', 'ñ']);
    await store.deleteBook('a');
    await store.deleteBook('missing');
    expect(await store.bookIds()).toEqual(['ñ']);
    expect(idb.opens).toBe(1);
  });

  it('a full quota is BookStorageFullError and keeps the earlier body', async () => {
    const idb = new FakeIdb();
    const store = createWebBookFileStore(idb.factory);
    await store.writeBook('a', 'old');
    idb.abortNextWrite = 'QuotaExceededError';
    await expect(store.writeBook('a', 'new')).rejects.toBeInstanceOf(BookStorageFullError);
    idb.abortNextWrite = 'UnknownError';
    await expect(store.writeBook('a', 'new')).rejects.toThrow('UnknownError');
    expect(await store.readBook('a')).toBe('old');
  });

  it('refuses bad ids and a stored value that is not text', async () => {
    const idb = new FakeIdb();
    const store = createWebBookFileStore(idb.factory);
    await expect(store.writeBook('', 'x')).rejects.toThrow(TypeError);
    await expect(store.readBook('x'.repeat(101))).rejects.toThrow(TypeError);
    await expect(store.deleteBook('')).rejects.toThrow(TypeError);
    await store.writeBook('a', 'x');
    idb.store(BOOK_DB_NAME, BOOK_DB_STORE).set('a', 5);
    await expect(store.readBook('a')).rejects.toThrow('not text');
  });

  it('a database that cannot be opened is tried again', async () => {
    const idb = new FakeIdb();
    let broken = true;
    const factory = {
      open: (name: string, version: number) => {
        if (broken) throw new Error('nope');
        return idb.factory.open(name, version);
      },
    } as unknown as IDBFactory;
    const store = createWebBookFileStore(factory);
    await expect(store.bookIds()).rejects.toThrow('could not be opened');
    broken = false;
    await expect(store.bookIds()).resolves.toEqual([]);
  });

  it('the restore journal is its own database', async () => {
    const idb = new FakeIdb();
    const journal = createWebRestoreJournal(idb.factory);
    expect(await journal.read()).toBeNull();
    await journal.write('record');
    expect(await journal.read()).toBe('record');
    expect([...idb.databases.keys()]).toEqual(['coqui_restore_journal']);
    await journal.clear();
    expect(await journal.read()).toBeNull();
  });
});

describe('native book store', () => {
  it('sends hex file names and ignores foreign files when listing', async () => {
    const plugin = new FakeNativeStorage();
    const store = createNativeBookFileStore(plugin);
    await store.writeBook('a', 'body');
    expect([...plugin.files.keys()]).toEqual(['61.book']);
    expect(await store.readBook('a')).toBe('body');
    expect(await store.readBook('b')).toBeNull();
    plugin.files.set('61.book.1-2.tmp', 'half');
    plugin.files.set('notes.txt', 'x');
    expect(await store.bookIds()).toEqual(['a']);
    await store.deleteBook('a');
    expect(await store.readBook('a')).toBeNull();
  });

  it('STORAGE_FULL is BookStorageFullError; other errors pass through', async () => {
    const plugin = new FakeNativeStorage();
    const store = createNativeBookFileStore(plugin);
    plugin.fail = () => pluginError('STORAGE_FULL', 'no space');
    await expect(store.writeBook('a', 'x')).rejects.toBeInstanceOf(BookStorageFullError);
    plugin.fail = () => pluginError('IO', 'broken');
    await expect(store.writeBook('a', 'x')).rejects.toThrow('broken');
    await expect(store.writeBook('', 'x')).rejects.toThrow(TypeError);
  });

  it('the restore journal goes through the plugin', async () => {
    const plugin = new FakeNativeStorage();
    const journal = createNativeRestoreJournal(plugin);
    expect(await journal.read()).toBeNull();
    await journal.write('record');
    expect(await journal.read()).toBe('record');
    await journal.clear();
    expect(plugin.journal).toBeNull();
  });
});
