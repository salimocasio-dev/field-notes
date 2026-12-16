import type { BackupFileReason } from './backup';
import { isRecord, own } from './json';
import { BACKUP_FORMAT, BACKUP_VERSION, isBackupKey } from './storage-keys';

// app/lib/src/progress_backup.dart: AppProgressBackup.makeFile
/** The version 1 backup file, exactly as `makeFile` writes it. */
export interface ProgressBackupFileV1 {
  readonly format: typeof BACKUP_FORMAT;
  readonly version: typeof BACKUP_VERSION;
  /** ISO 8601 local time with offset: `YYYY-MM-DDTHH:MM:SS+HH:MM`. */
  readonly made: string;
  /** The build that made the file, such as `412` or `dev`. */
  readonly build: string;
  /** Every backup key with its text exactly as saved. */
  readonly keys: Readonly<Record<string, string>>;
  /** Every book body by id. */
  readonly books: Readonly<Record<string, string>>;
}

// The grammar Dart's DateTime.tryParse accepts (dart:core).
const DART_DATE_TIME =
  /^[+-]?\d{4,6}-?\d\d-?\d\d(?:[ T]\d\d(?::?\d\d(?::?\d\d(?:[.,]\d+)?)?)?(?: ?[zZ]| ?[-+]\d\d(?::?\d\d)?)?)?$/;

function stringValues(
  value: unknown,
  accepts: (key: string) => boolean,
): Readonly<Record<string, string>> | null {
  if (!isRecord(value)) return null;
  const entries: [string, string][] = [];
  for (const [key, entry] of Object.entries(value)) {
    if (!accepts(key) || typeof entry !== 'string') return null;
    entries.push([key, entry]);
  }
  return Object.fromEntries(entries);
}

// app/lib/src/progress_backup.dart: AppProgressBackup.inspect (structural checks only)
/**
 * Checks the shape of an already decoded backup file and returns it typed, or the
 * reason the Dart codec gives for that failure. The contents of the word, shared and
 * Town files are not checked here.
 */
export function parseProgressBackupEnvelope(
  json: unknown,
): ProgressBackupFileV1 | BackupFileReason {
  if (!isRecord(json) || own(json, 'format') !== BACKUP_FORMAT) return 'notBackup';
  const version = own(json, 'version');
  if (typeof version !== 'number' || !Number.isInteger(version) || version < 1) return 'damaged';
  if (version > BACKUP_VERSION) return 'newerVersion';
  const made = own(json, 'made');
  if (typeof made !== 'string' || !DART_DATE_TIME.test(made)) return 'damaged';
  const build = own(json, 'build');
  if (typeof build !== 'string') return 'damaged';
  const keys = stringValues(own(json, 'keys'), isBackupKey);
  if (keys === null) return 'damaged';
  const books = stringValues(own(json, 'books'), (id) => id !== '');
  if (books === null) return 'damaged';
  return { format: BACKUP_FORMAT, version: BACKUP_VERSION, made, build, keys, books };
}
