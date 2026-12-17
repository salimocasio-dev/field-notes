import { REVIEW_KIND_KEY, REVIEW_LAST_KEY, type KeyValueStore } from '@coqui/contracts';
import { fields } from './data';

export class ReviewMemory {
  readonly lastAsked = new Map<string, string>();
  readonly nextKind: number;
  #writes = Promise.resolve();
  readonly #lastKey: string;
  readonly #kindKey: string;

  constructor(private readonly storage?: KeyValueStore, languageCode?: string) {
    const suffix = languageCode ? `.${languageCode}` : '';
    this.#lastKey = REVIEW_LAST_KEY + suffix;
    this.#kindKey = REVIEW_KIND_KEY + suffix;
    try {
      const saved: unknown = JSON.parse(storage?.read(this.#lastKey) ?? '{}');
      for (const [word, clip] of Object.entries(fields(saved) ?? {})) {
        if (typeof clip === 'string') this.lastAsked.set(word, clip);
      }
    } catch {
      // Unreadable review preferences may be replaced by the next answered item.
    }
    try {
      this.nextKind = Number(storage?.read(this.#kindKey) ?? 0);
    } catch {
      this.nextKind = 0;
    }
  }

  remember(word: string, clip: string): void {
    this.lastAsked.set(word, clip);
    this.#write(this.#lastKey, JSON.stringify(Object.fromEntries(this.lastAsked)));
  }

  rotate(kind: number): void {
    this.#write(this.#kindKey, String(kind));
  }

  #write(key: string, value: string): void {
    if (this.storage) {
      this.#writes = this.#writes.then(() => this.storage?.write(key, value)).catch(() => undefined);
    }
  }
}
