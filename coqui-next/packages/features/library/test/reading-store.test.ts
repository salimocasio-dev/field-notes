import { describe, expect, it, vi } from "vitest";
import {
  type BookFileStore,
  type KeyValueStore,
  type ProgressStore,
  SPANISH,
  type WordRecord,
  makeSkillRecord,
} from "@coqui/contracts";
import { FakeKeyValueStore } from "@coqui/testing";
import {
  PERSONAL_BOOK_PREFIX,
  ReadingStorageFullError,
  ReadingStore,
  ReadingVocabulary,
  keepReadingBook,
  makeReadingPlace,
  meetsReadingCoverage,
  readingCoverage,
  readingProgress,
  sortShelfByRecent,
  tracksReading,
} from "../src/index.ts";

function makeWordRecord(w: string, stage: number): WordRecord {
  return {
    w,
    oida: stage > 0 ? 1 : 0,
    primera: 0,
    ear: makeSkillRecord({ etapa: stage, bien: stage }),
    mouth: makeSkillRecord(),
    read: makeSkillRecord(),
  };
}

class MemoryBookFileStore implements BookFileStore {
  readonly files = new Map<string, string>();
  failWrite = false;
  failDelete = false;

  readBook(id: string): Promise<string | null> {
    return Promise.resolve(this.files.get(id) ?? null);
  }

  writeBook(id: string, payload: string): Promise<void> {
    if (this.failWrite) return Promise.reject(new Error("disk full"));
    this.files.set(id, payload);
    return Promise.resolve();
  }

  deleteBook(id: string): Promise<void> {
    if (this.failDelete) return Promise.reject(new Error("delete failed"));
    this.files.delete(id);
    return Promise.resolve();
  }
}

class LimitedKeyValueStore implements KeyValueStore {
  private readonly inner = new Map<string, string>();
  maxWrites = Number.POSITIVE_INFINITY;
  failKey: string | null = null;
  private writeCount = 0;

  read(key: string): string | null {
    return this.inner.get(key) ?? null;
  }

  write(key: string, value: string): Promise<void> {
    if (this.failKey === key || this.writeCount >= this.maxWrites) {
      return Promise.reject(new Error("quota exceeded"));
    }
    this.writeCount += 1;
    this.inner.set(key, value);
    return Promise.resolve();
  }
}

describe("ReadingStore & reading coverage", () => {
  it("persists single-copy chaptered and unchaptered books via BookFileStore without duplicating body in KV", async () => {
    const kv = new FakeKeyValueStore();
    const files = new MemoryBookFileStore();
    const store = new ReadingStore(kv, files);

    const added = await store.add({
      now: 1000,
      title: "Mi Libro",
      body: "Capítulo Uno.\n\nCapítulo Dos.",
      chapters: [
        { title: "Uno", paragraphs: ["Capítulo Uno."] },
        { title: "Dos", paragraphs: ["Capítulo Dos."] },
      ],
      generated: false,
      isNew: true,
      format: "EPUB",
      byteSize: 256,
    });

    expect(added.id.startsWith(PERSONAL_BOOK_PREFIX)).toBe(true);
    expect(files.files.has(added.id)).toBe(true);
    const rawTexts = kv.read("texts");
    expect(rawTexts).not.toBeNull();
    expect(rawTexts).not.toContain("Capítulo Uno.");
    expect(rawTexts).toContain('"bodyFile":true');
    expect(rawTexts).toContain('"chaptersFile":true');

    const loaded = await store.loadText(added.id);
    expect(loaded?.title).toBe("Mi Libro");
    expect(loaded?.chapters).toHaveLength(2);
    expect(loaded?.body).toContain("Capítulo Dos.");
  });

  it("rolls back BookFileStore payloads when KV texts index write fails on storage full", async () => {
    const kv = new LimitedKeyValueStore();
    kv.failKey = "texts";
    const files = new MemoryBookFileStore();
    const store = new ReadingStore(kv, files);

    await expect(
      store.add({
        now: 2000,
        title: "Overflow",
        body: "Hola mundo.",
        generated: false,
      }),
    ).rejects.toBeInstanceOf(ReadingStorageFullError);

    expect(files.files.size).toBe(0);
    expect(kv.read("texts")).toBeNull();
  });

  it("restores KV texts index and rethrows when bookFiles.deleteBook fails", async () => {
    const kv = new FakeKeyValueStore();
    const files = new MemoryBookFileStore();
    const store = new ReadingStore(kv, files);

    const added = await store.add({
      now: 3000,
      title: "Protected Delete",
      body: "Texto guardado.",
      generated: false,
    });
    const beforeTexts = kv.read("texts");

    files.failDelete = true;
    await expect(store.remove(added.id)).rejects.toThrow("delete failed");
    expect(kv.read("texts")).toBe(beforeTexts);
    expect(files.files.has(added.id)).toBe(true);
  });

  it("updates optimistic place immediately, emits change notifications, and restarts finished book on markOpened", async () => {
    const kv = new FakeKeyValueStore();
    const store = new ReadingStore(kv);
    const seenIds: string[] = [];
    const unsubscribe = store.changes.subscribe((id) => {
      seenIds.push(id);
    });

    const added = await store.add({
      now: 4000,
      title: "Un Cuento",
      body: "Uno.\nDos.\nTres.",
      generated: true,
      isNew: true,
    });

    const placePromise = store.savePlace(
      added.id,
      makeReadingPlace({
        page: 2,
        totalPages: 3,
        chapterIndex: 0,
        paragraphIndex: 1,
        charOffset: 10,
        openedAt: 4100,
        finished: true,
        words: new Set(["uno"]),
      }),
    );

    // Optimistic state available before async flush resolves
    expect(store.place(added.id).finished).toBe(true);
    expect(store.place(added.id).page).toBe(2);
    expect(seenIds).toContain(added.id);
    await placePromise;

    await store.markOpened(added.id, 4500);
    const reopened = store.place(added.id);
    expect(reopened.page).toBe(0);
    expect(reopened.finished).toBe(true);
    expect(reopened.openedAt).toBe(4500);
    expect((await store.loadText(added.id))?.isNew).toBe(false);
    unsubscribe();
  });

  it("evaluates tracksReading, unique-word coverage, readingProgress, sortShelfByRecent, and keepReadingBook", () => {
    const a2Progress = { levelResult: { cefr: "A2" } } as unknown as ProgressStore;
    const a1Progress = { levelResult: { cefr: "A1" } } as unknown as ProgressStore;
    expect(tracksReading(a2Progress)).toBe(true);
    expect(tracksReading(a1Progress)).toBe(false);

    const vocab = new ReadingVocabulary(
      [
        makeWordRecord("el", 3),
        makeWordRecord("perro", 3),
        makeWordRecord("corre", 3),
        makeWordRecord("rápido", 3),
        makeWordRecord("por", 3),
        makeWordRecord("la", 3),
        makeWordRecord("calle", 3),
        makeWordRecord("grande", 3),
        makeWordRecord("y", 3),
        makeWordRecord("verde", 3),
      ],
      SPANISH,
    );
    const covOk = readingCoverage(
      "El perro corre rápido por la calle grande y verde hoy.",
      vocab,
    );
    expect(covOk.unknown.size).toBe(1);
    expect(meetsReadingCoverage(covOk)).toBe(true);

    const t1 = { id: "b1", title: "One", body: "Uno.\nDos.\nTres.\nCuatro.", generated: false };
    const t2 = { id: "b2", title: "Two", body: "Uno.\nDos.", generated: false };
    const tGen = { id: "s1", title: "Story", body: "Uno.", generated: true };

    const places = new Map([
      ["b1", makeReadingPlace({ page: 1, openedAt: 10, finished: true })],
      ["b2", makeReadingPlace({ page: 1, totalPages: 4, openedAt: 20, finished: false })],
      ["s1", makeReadingPlace({ page: 0, openedAt: 30, finished: false })],
    ]);

    const sorted = sortShelfByRecent([t1, t2], (id) => places.get(id) ?? makeReadingPlace());
    expect(sorted.map((item) => item.id)).toEqual(["b2", "b1"]);

    const next = keepReadingBook(
      [tGen, t1, t2],
      (id) => places.get(id) ?? makeReadingPlace(),
      vi.fn(() => false),
    );
    expect(next?.id).toBe("b2");

    const progress = readingProgress(t1, places.get("b2") ?? makeReadingPlace(), SPANISH);
    expect(progress.page).toBe(2);
    expect(progress.totalPages).toBe(4);
    expect(progress.minutesLeft).toBeGreaterThanOrEqual(1);
  });
});
