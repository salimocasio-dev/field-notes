// Half-written files are recognised by exactly the names `writeAtomically` makes. The native
// patterns are read from their sources, so the three copies cannot drift unnoticed.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import {
  createNativeBookFileStore,
  createNativeRestoreJournal,
  createWebRestoreJournal,
} from '../src/index';
import { FakeIdb, FakeNativeStorage } from './fakes';

const PACKAGE = join(dirname(fileURLToPath(import.meta.url)), '..');
const source = (path: string): string => readFileSync(join(PACKAGE, path), 'utf8');

/** The regex in the line declaring `name`, with the source's string escapes undone. */
function pattern(path: string, name: string): RegExp {
  const found = new RegExp(`${name} = (?:Regex\\()?"(.*)"\\)?\\s*$`, 'm').exec(source(path));
  if (found?.[1] === undefined) throw new Error(`no ${name} in ${path}`);
  return new RegExp(found[1].replaceAll('\\\\', '\\'));
}

const KOTLIN = 'android/src/main/java/dev/salimocasio/coqui/platform/CoquiStoragePlugin.kt';
const SWIFT = 'ios/Sources/CoquiPlatform/CoquiStoragePlugin.swift';
const SWIFT_BACKUP = 'ios/Sources/CoquiPlatform/CoquiBackupFilePlugin.swift';

describe.each([
  ['Android', KOTLIN, 'BOOK_STAGING_NAME', 'JOURNAL_STAGING_NAME'],
  ['iOS', SWIFT, 'bookStagingPattern', 'journalStagingPattern'],
])('%s staging patterns', (_platform, path, book, journal) => {
  it('match what an interrupted write leaves', () => {
    expect(pattern(path, book).test('61.book.1765843200000-0.tmp')).toBe(true);
    expect(pattern(path, journal).test('coqui_restore_journal.json.1765843200000-12.tmp')).toBe(
      true,
    );
  });

  it.each([
    '61.book.manual.tmp',
    '61.book.1.tmp',
    '61.book.1-2.3.tmp',
    '61.book.1-2.tmp.bak',
    '61.book.-1.tmp',
  ])('leave the near match %s alone', (name) => {
    expect(pattern(path, book).test(name)).toBe(false);
  });

  it.each([
    'coqui_restore_journal.json.manual.tmp',
    'coqui_restore_journal.json.1.tmp',
    'coqui_restore_journal.json.1-2.tmp.bak',
  ])('leave the near match %s alone', (name) => {
    expect(pattern(path, journal).test(name)).toBe(false);
  });
});

describe('the book store', () => {
  it('never offers a near match for deletion', async () => {
    const plugin = new FakeNativeStorage();
    plugin.booksList = () =>
      Promise.resolve({
        fileNames: ['61.book.manual.tmp', '61.book.177-1.tmp'],
        stagingNames: ['61.book.manual.tmp', '61.book.177-1.tmp'],
      });
    expect(await createNativeBookFileStore(plugin).stagingNames()).toEqual(['61.book.177-1.tmp']);
  });
});

describe('iOS backup staging pattern', () => {
  it('matches only hidden temporary files emitted by writeAtomically', () => {
    const backup = pattern(SWIFT_BACKUP, 'backupStagingPattern');
    expect(backup.test('.coqui-progress-2026-12-08.json.1765843200000-1.tmp')).toBe(true);
    expect(backup.test('.a.1-1.tmp')).toBe(true);
    for (const kept of [
      'coqui-progress-2026-12-08.json',
      'coqui-progress-2026-12-08.json.1765843200000-1.tmp',
      '.DS_Store',
      '..1765843200000-1.tmp',
      '.1765843200000-1.tmp',
      '.coqui-progress.json.manual.tmp',
      '.coqui-progress.json.1.tmp',
      '.coqui-progress.json.1-2.tmp.bak',
      '.dir/coqui.json.1-1.tmp',
      '.dir\\coqui.json.1-1.tmp',
    ]) {
      expect(backup.test(kept)).toBe(false);
    }
  });
});

describe('restore journal staging names', () => {
  it('exists on the native journal and not on the web IndexedDB journal', async () => {
    const plugin = new FakeNativeStorage();
    plugin.supportFiles.set('coqui_restore_journal.json.177-1.tmp', 'staged');
    plugin.supportFiles.set('notes.txt', 'foreign');
    const native = createNativeRestoreJournal(plugin);
    expect(await native.stagingNames?.()).toEqual(['coqui_restore_journal.json.177-1.tmp']);
    expect('stagingNames' in createWebRestoreJournal(new FakeIdb().factory)).toBe(false);
  });
});
