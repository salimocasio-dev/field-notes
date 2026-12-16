// coqui_platform books/book_ids.dart. The web and phone stores share these rules.

/** The longest book id, in UTF-8 bytes. Its hex name is then at most 200 characters. */
export const MAX_BOOK_ID_BYTES = 100;

const EXTENSION = '.book';

// book_ids.dart: checkBookId
/** Throws `TypeError` when `id` is empty or longer than `MAX_BOOK_ID_BYTES` in UTF-8. */
export function checkBookId(id: string): void {
  if (id === '') throw new TypeError('a book id must not be empty');
  if (new TextEncoder().encode(id).length > MAX_BOOK_ID_BYTES) {
    throw new TypeError(`book id longer than ${String(MAX_BOOK_ID_BYTES)} bytes in UTF-8`);
  }
}

// book_ids.dart: bookFileName
/**
 * The lower-case hex of the id's UTF-8 bytes plus `.book`: no path characters, injective,
 * and distinct on case-insensitive file systems.
 */
export function bookFileName(id: string): string {
  checkBookId(id);
  const hex = Array.from(new TextEncoder().encode(id), (byte) =>
    byte.toString(16).padStart(2, '0'),
  ).join('');
  return `${hex}${EXTENSION}`;
}

// book_ids.dart: bookIdFromFileName
/** The id whose `bookFileName` is exactly `name`, or null. */
export function bookIdFromFileName(name: string): string | null {
  if (!name.endsWith(EXTENSION)) return null;
  const hex = name.slice(0, -EXTENSION.length);
  if (hex.length % 2 !== 0 || !/^[0-9a-f]+$/.test(hex)) return null;
  const bytes = new Uint8Array(hex.length / 2);
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  try {
    // `ignoreBOM` keeps a leading U+FEFF: without it such a book is written but never listed.
    const id = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes);
    return bookFileName(id) === name ? id : null;
  } catch {
    return null;
  }
}
