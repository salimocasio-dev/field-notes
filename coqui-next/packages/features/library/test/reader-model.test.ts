import { describe, expect, it, vi } from "vitest";
import {
  type AddedWord,
  type CourseCatalog,
  type ProgressStore,
  SPANISH,
  type WordDictionary,
  type WordRecord,
  languageTokens,
  makeSkillRecord,
} from "@coqui/contracts";
import { FakeKeyValueStore } from "@coqui/testing";
import {
  ReaderDocument,
  ReaderEarIndex,
  ReaderParagraph,
  ReaderSettings,
  ReaderWordKeeper,
  ReaderWordMeanings,
  ReadingAudio,
  extractReaderSentence,
  loadReaderSettings,
  saveReaderSettings,
} from "../src/index.ts";

function makeWord(w: string, stage: number): WordRecord {
  return {
    w,
    oida: stage > 0 ? 1 : 0,
    primera: 0,
    ear: makeSkillRecord({ etapa: stage, bien: stage }),
    mouth: makeSkillRecord(),
    read: makeSkillRecord(),
  };
}

describe("ReaderSettings, ReaderEarIndex, ReaderWordMeanings, ReadingAudio & ReaderWordKeeper", () => {
  it("loads legacy tam=24 fallback and persists ReaderSettings", async () => {
    const kv = new FakeKeyValueStore();
    await kv.write("tam", "24");
    expect(loadReaderSettings(kv).step).toBe(6);

    const updated = new ReaderSettings({
      step: 5,
      page: "sepia",
      font: "lexend",
      spacing: "loose",
      speed: 0.75,
    });
    await saveReaderSettings(kv, updated);
    const reloaded = loadReaderSettings(kv);
    expect(reloaded.equals(updated)).toBe(true);
    expect(reloaded.cycleSpeed().speed).toBe(0.9);
  });

  it("matches single words and multi-word phrases in ReaderEarIndex and builds ReaderDocument", () => {
    const ear = new ReaderEarIndex(
      [makeWord("por supuesto", 4), makeWord("café", 2)],
      SPANISH,
      { stageMax: 4 },
    );
    const tokens = languageTokens(SPANISH, "Sí, por supuesto, un café nuevo.");
    expect(ear.markForTokenAt(tokens, 0)).toBe("neverHeard");
    expect(ear.markForTokenAt(tokens, 1)).toBe("known");
    expect(ear.markForTokenAt(tokens, 2)).toBe("known");
    expect(ear.markForTokenAt(tokens, 4)).toBe("learning");

    const doc = ReaderDocument.fromPersonal({
      id: "biblioteca-1",
      title: "Prueba",
      body: "Hola mundo.\n\nSegundo párrafo.",
      generated: false,
    });
    expect(doc.chapters[0]?.paragraphs).toHaveLength(2);
  });

  it("resolves meanings in precedence order (course -> added words -> offline dictionary) and keeps word with source 'text'", async () => {
    const addedWords: ReturnType<typeof Array.from>[] = [];
    const addedList: AddedWord[] = [];

    const mockCourse = {
      language: SPANISH,
      clips: [{ id: "clip-cafe", text: "café" }],
      pairs: [{ word: "café", say: "clip-cafe", hear: "clip-cafe" }],
      books: [],
      clip: (id: string) => (id === "clip-cafe" ? { id: "clip-cafe", text: "café" } : null),
      story: () => null,
      repaso: {
        words: [
          { word: "café", meaning: "coffee", solo: "clip-cafe" },
          { word: "ventana", meaning: "window", solo: null },
        ],
        sentences: [],
      },
    } as unknown as CourseCatalog;

    const mockProgress = {
      words: [],
      addedWords: addedList,
      word: () => null,
      due: () => [],
      addedWord: (word: string) =>
        addedList.find((item) => item.word.toLowerCase() === word.toLowerCase()) ?? null,
      addAddedWord: vi.fn((entry: AddedWord): AddedWord => {
        addedList.push(entry);
        return entry;
      }),
      editAddedWord: () => null,
      removeAddedWord: () => false,
      hasRead: () => false,
    } as unknown as ProgressStore;

    const mockDictionary: WordDictionary = {
      languageCode: "es",
      lookup: (word: string) =>
        Promise.resolve(
          word.toLowerCase() === "árbol"
            ? [{ headword: "árbol", meaning: "tree", pos: "noun" }]
            : [],
        ),
    };

    const meanings = new ReaderWordMeanings(mockCourse, {
      progress: mockProgress,
      dictionary: mockDictionary,
    });
    expect(await meanings.lookupMeaning("café")).toBe("coffee");
    expect(await meanings.lookupMeaning("árbol")).toBe("tree");

    const audio = new ReadingAudio(mockCourse);
    expect(audio.word("café")?.clip).toBe("clip-cafe");
    // Sentence should not leak as a word clip
    expect(audio.word("El café está listo")).toBeNull();

    const para = new ReaderParagraph([
      { id: "s1", text: "Árbol alto. Otro texto.", clipId: null },
    ]);
    const extracted = extractReaderSentence(para, 0);
    expect(extracted.opensSentence).toBe(true);
    expect(extracted.sentence).toBe("Árbol alto.");

    const keeper = new ReaderWordKeeper(mockProgress, mockCourse, () => 12345);
    expect(keeper.canKeep).toBe(true);
    expect(keeper.stateOf("Árbol")).toBe("notKept");
    expect(keeper.needsMeaning("Árbol")).toBe(true);

    const saved = keeper.keep({
      word: "Árbol",
      meaning: "tree",
      sentence: extracted.sentence,
      opensSentence: extracted.opensSentence,
      sourceTitle: "Mi Libro",
    });
    expect(saved).toBe(true);
    expect(addedWords.length).toBe(0);
    expect(addedList[0]).toMatchObject({
      word: "árbol",
      meaning: "tree",
      source: "text",
      sourceTitle: "Mi Libro",
    });
    expect(keeper.stateOf("árbol")).toBe("inRepaso");
  });
});
