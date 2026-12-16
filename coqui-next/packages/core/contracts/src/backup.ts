import type { BookFileStore } from './book-store';
import { hasMethods, UnsupportedCapabilityError } from './capability';
import type { KeyValueStore } from './platform';
import type { CalendarDate } from './time';

// progress_backup.dart: backupFileName (Dart: String backupFileName(DateTime made))
/** `coqui-progress-YYYY-MM-DD.json` for the learner's own day. */
export function backupFileName(made: CalendarDate): string {
  const year = String(made.year).padStart(4, '0');
  const month = String(made.month).padStart(2, '0');
  const day = String(made.day).padStart(2, '0');
  return `coqui-progress-${year}-${month}-${day}.json`;
}

// progress_backup.dart: ListableKeyValueStore
export interface ListableKeyValueStore {
  /** Every key with a value, as `read` takes it. A new collection each call. */
  keys(): Iterable<string>;
}

export function supportsKeyListing(
  store: KeyValueStore,
): store is KeyValueStore & ListableKeyValueStore {
  return hasMethods(store, 'keys');
}

// progress_backup.dart: KeyValueStoreKeys.keys
/** Throws when unsupported: an empty list would make a backup that left everything out. */
export function listKeys(store: KeyValueStore): Iterable<string> {
  if (supportsKeyListing(store)) return store.keys();
  throw new UnsupportedCapabilityError('This store does not implement ListableKeyValueStore.');
}

// progress_backup.dart: ListableBookFileStore
export interface ListableBookFileStore {
  bookIds(): Promise<readonly string[]>;
}

export function supportsBookIdListing(
  store: BookFileStore,
): store is BookFileStore & ListableBookFileStore {
  return hasMethods(store, 'bookIds');
}

// progress_backup.dart: BookFileStoreIds.bookIds
export function listBookIds(store: BookFileStore): Promise<readonly string[]> {
  if (supportsBookIdListing(store)) return store.bookIds();
  return Promise.reject(
    new UnsupportedCapabilityError('This store does not implement ListableBookFileStore.'),
  );
}

// progress_backup.dart: BackupFileSaver
export interface BackupFileSaver {
  /** Resolves where the file went, or null when the learner cancels. */
  save(fileName: string, text: string): Promise<string | null>;
}

// progress_backup.dart: BackupFileReason
export const BACKUP_FILE_REASONS = [
  'notBackup',
  'newerVersion',
  'damaged',
  'writeFailed',
] as const;
export type BackupFileReason = (typeof BACKUP_FILE_REASONS)[number];

// progress_backup.dart: BackupFileException
/** A backup file was refused or could not be opened. Nothing was changed. */
export class BackupFileError extends Error {
  override readonly name = 'BackupFileError';

  constructor(
    readonly reason: BackupFileReason,
    /** For logs; never shown to the learner. */
    readonly detail: string | null = null,
  ) {
    super(detail === null ? reason : `${reason} (${detail})`);
  }
}

// progress_backup.dart: BackupSummary
/** What a backup file holds, shown before the learner replaces their progress. */
export interface BackupSummary {
  /** Dart: `DateTime made`; epoch milliseconds. */
  readonly made: number;
  readonly build: string;
  /** Word count per language code that has a word file. */
  readonly wordsByLanguage: Readonly<Record<string, number>>;
  readonly streakDays: number;
  readonly totalMinutes: number;
  readonly bookCount: number;
  readonly savedVideoCount: number;
}

// progress_backup.dart: ProgressBackup
/** The one backup file of everything the learner made, and "start over". */
export interface ProgressBackup {
  /** The file's text. Rejects rather than leave a key or book out. */
  makeFile(): Promise<string>;
  /** Checks a file without writing; throws `BackupFileError`. */
  inspect(text: string): BackupSummary;
  /** Replaces all progress with the file, all or nothing. */
  restore(text: string): Promise<void>;
  /** Deletes every `coqui.` key and every book. */
  eraseAll(): Promise<void>;
}
