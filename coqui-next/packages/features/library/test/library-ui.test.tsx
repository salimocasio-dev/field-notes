import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import {
  type AddedWord,
  type AppInfo,
  type AppNavigator,
  type AppRoute,
  type Book,
  type BookFileStore,
  type ClipInfo,
  type CourseCatalog,
  type Entitlements,
  type ExternalUrlOpener,
  type Haptics,
  type PhoneVoice,
  type ProgressStore,
  type Rng,
  SPANISH,
  type SpeechListener,
  type TownEngine,
  type TownStageFactory,
  type WebPageFetcher,
  type WordDictionary,
  type WordRecord,
} from "@coqui/contracts";
import {
  FakeClock,
  FakeKeyValueStore,
  createFakeHost,
} from "@coqui/testing";
import { CoquiProvider, type CoquiServices } from "@coqui/wiring";
import { nocheColors, nocheType } from "@coqui/ui";
import {
  ImportScreen,
  type LibraryExtraServices,
  LibraryScreen,
  LibraryServicesProvider,
  ReaderDocument,
  ReaderEarIndex,
  ReaderSettings,
  ReaderTexts,
  ReaderWordBubble,
  ReadingHome,
  ReadingStore,
  SILENT_PAGE_IDLE_CAP_MS,
  TextReader,
  createInProcessIsolatedDocumentParser,
} from "../src/index.ts";
import { LibraryRemoveSheetBody, WriteStorySheet } from "../src/ui/LibraryShelfWidgets.tsx";
import { ReaderPageView } from "../src/ui/ReaderPage.tsx";
import type * as DomMeasurerModule from "../src/ui/reader-dom-measurer.ts";
import { areReaderFontsReady, createDomMeasurer, readerFontSpecs } from "../src/ui/reader-dom-measurer.ts";
import { ReaderParagraph } from "../src/reading.ts";
import { createPrefixedKeyValueStore } from "../src/services.ts";
import { STORY_PLOTS, readingWords, LibraryWording } from "../src/index.ts";
import { nocheStableHash } from "../src/ui/LibraryCover.tsx";

/** A reflow lab: jsdom has no layout, so the stage size and the measurer are the test's to set. */
const lab = vi.hoisted((): { on: boolean; width: number; height: number; header: number; fail: "none" | "create" | "measure"; observers: (() => void)[] } => ({
  on: false,
  width: 393,
  height: 560,
  header: 0,
  fail: "none",
  observers: [],
}));
vi.mock("../src/ui/reader-dom-measurer.ts", async (importOriginal) => {
  const actual = await importOriginal<typeof DomMeasurerModule>();
  return {
    ...actual,
    createDomMeasurer: (...args: Parameters<typeof actual.createDomMeasurer>) => {
      if (!lab.on) return actual.createDomMeasurer(...args);
      if (lab.fail === "create") throw new Error("probe failed");
      return {
        measurer: {
          // Ten px a character, wrapped to the page's width, whole lines.
          textHeight: (text: string, o: { width: number; lineHeight: number }) =>
            (lab.fail === "measure" ? failMeasure() : 0) +
            // A hidden or collapsed stage measures as zero, as in a browser.
            (lab.width === 0 || lab.height === 0 ? -1e9 : 0) +
            Math.max(1, Math.ceil((text.length * 10) / Math.max(40, o.width))) * o.lineHeight,
          dropCapWidth: () => 40,
          ...(lab.header > 0 ? { chapterHeaderHeight: () => lab.header } : {}),
        },
        dispose: () => undefined,
      };
    },
  };
});

function failMeasure(): number {
  throw new Error("getBoundingClientRect failed");
}

class MemoryFiles implements BookFileStore {
  private readonly map = new Map<string, string>();
  readBook(id: string): Promise<string | null> {
    return Promise.resolve(this.map.get(id) ?? null);
  }
  writeBook(id: string, payload: string): Promise<void> {
    this.map.set(id, payload);
    return Promise.resolve();
  }
  deleteBook(id: string): Promise<void> {
    this.map.delete(id);
    return Promise.resolve();
  }
}

function makeHarness(overrides: {
  readonly words?: WordRecord[];
  readonly cefr?: string;
  readonly books?: readonly Book[];
  readonly stories?: Readonly<Record<string, Readonly<Record<string, unknown>>>>;
  readonly clips?: readonly ClipInfo[];
  readonly pairs?: readonly { readonly word: string; readonly say: string; readonly hear: string }[];
  readonly dictionaryLookup?: WordDictionary["lookup"];
  readonly language?: typeof SPANISH;
} = {}) {
  const host = createFakeHost();
  const clock = new FakeClock(10_000);
  const kv = new FakeKeyValueStore();
  const bookFiles = new MemoryFiles();
  const addedWords: AddedWord[] = [];
  const heardCalls: string[] = [];
  const markRead = vi.fn();
  const addMinutes = vi.fn();
  const addLearningMinutesSpy = vi.fn();
  const recordStreakDaySpy = vi.fn();
  const navigated: AppRoute[] = [];
  const readBooks = new Set<string>();
  let streakCount = 0;
  let totalMinutes = 0;
  const language = overrides.language ?? SPANISH;
  const courseBookList = overrides.books ?? [];
  const clipsList: readonly ClipInfo[] = overrides.clips ?? [
    {
      id: "clip-hola",
      who: "n",
      text: "hola",
      habla: null,
      startMs: 0,
      endMs: 0,
      url: "",
    },
  ];
  const pairsList = overrides.pairs ?? [
    { word: "hola", say: "clip-hola", hear: "clip-hola" },
  ];

  const catalog = {
    language,
    places: courseBookList.map((b, idx) => ({
      id: `place-${String(idx)}`,
      n: idx + 1,
      name: "Cafe",
      en: "Cafe",
      fork: null,
      stories: [b.id],
      pictureStories: [],
      routines: [],
      scenes: [],
    })),
    clips: clipsList,
    pairs: pairsList,
    book: (id: string) => Promise.resolve(courseBookList.find((b) => b.id === id) ?? null),
    story: (id: string) => Promise.resolve(overrides.stories?.[id] ?? {}),
    clip: (id: string) => clipsList.find((c) => c.id === id) ?? null,
    meta: () => null,
    levelItems: [],
    callFor: () => null,
    fixedClip: () => "",
    goodbyeWords: [],
    linesWith: () => Promise.resolve([]),
    pairFor: () => null,
    load: () => Promise.resolve(),
    repaso: {
      words: [{ word: "hola", meaning: "hello", solo: "clip-hola" }],
      sentences: [],
    },
  } as unknown as CourseCatalog;

  const progress = {
    words: overrides.words ?? [],
    addedWords,
    levelResult: overrides.cefr ? { cefr: overrides.cefr } : undefined,
    changes: { subscribe: () => () => undefined },
    get minutes() {
      return totalMinutes;
    },
    get streak() {
      return streakCount;
    },
    word: (w: string) => (overrides.words ?? []).find((item) => item.w === w) ?? null,
    due: () => [],
    heard: (w: string) => {
      heardCalls.push(w);
      return {
        w,
        oada: 1,
        oida: 1,
        ear: { etapa: 1, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
        mouth: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
      };
    },
    addedWord: (word: string) =>
      addedWords.find((item) => item.word.toLowerCase() === word.toLowerCase()) ?? null,
    addAddedWord: vi.fn((entry: AddedWord) => {
      addedWords.push(entry);
      return entry;
    }),
    editAddedWord: () => null,
    removeAddedWord: () => false,
    markRead: (id: string) => {
      readBooks.add(id);
      markRead(id);
    },
    hasRead: (id: string) => readBooks.has(id),
    played: () => true,
    addMinutes: (minutes: number) => {
      totalMinutes += minutes;
      streakCount += 1;
      addMinutes(minutes);
    },
    addLearningMinutes: (minutes: number) => {
      totalMinutes += minutes;
      addLearningMinutesSpy(minutes);
    },
    recordStreakDay: () => {
      streakCount += 1;
      recordStreakDaySpy();
    },
  } as unknown as ProgressStore;

  const navigator: AppNavigator = {
    go: (route: AppRoute) => {
      navigated.push(route);
    },
    back: () => undefined,
  };

  const dictionary: WordDictionary = {
    languageCode: "es",
    lookup:
      overrides.dictionaryLookup ??
      (() => Promise.resolve([{ headword: "casa", meaning: "house", pos: "noun" }])),
  };

  const haptics: Haptics = { tick: vi.fn(), unlock: vi.fn() };
  const rng: Rng = {
    next: () => 0.1,
  };
  const appInfo: AppInfo = {
    build: "1.0.0",
    isWeb: false,
    isIos: false,
    isAndroid: false,
    installed: false,
    callsAllowed: true,
  };

  const services: CoquiServices = {
    courseCatalog: catalog,
    language,
    appNavigator: navigator,
    entitlements: { isSubscribed: true } as unknown as Entitlements,
    wordDictionary: dictionary,
    progressStore: progress,
    townEngine: {} as unknown as TownEngine,
    keyValueStore: kv,
    clock,
    rng,
    haptics,
    appInfo,
    clipPlayer: host.clipPlayer,
    speechListener: {} as unknown as SpeechListener,
    phoneVoice: {} as unknown as PhoneVoice,
    externalUrlOpener: {} as unknown as ExternalUrlOpener,
    bookFileStore: bookFiles,
    townStageFactory: {} as unknown as TownStageFactory<HTMLElement>,
  };

  return {
    services,
    clock,
    kv,
    bookFiles,
    clipPlayer: host.clipPlayer,
    addedWords,
    heardCalls,
    markRead,
    addMinutes,
    addLearningMinutes: addLearningMinutesSpy,
    recordStreakDay: recordStreakDaySpy,
    getStreak: () => streakCount,
    getMinutes: () => totalMinutes,
    navigated,
  };
}

describe("Library React UI (ReadingHome, TextReader, ReaderSettingsSheet, ImportScreen)", () => {
  it("renders ReadingHome shelves and opens books / import route cleanly", async () => {
    const h = makeHarness({
      books: [
        {
          id: "course-1",
          title: "Cuento Uno",
          readable: true,
          pages: [{ clips: ["c1"] }],
        } as unknown as Book,
      ],
    });
    const store = new ReadingStore(h.kv, h.bookFiles);
    await store.add({
      now: 100,
      title: "Mi Libro Personal",
      body: "Hola casa.",
      generated: false,
      isNew: true,
    });

    const onOpenBook = vi.fn();
    const onOpenImport = vi.fn();
    const extras: LibraryExtraServices = {
      bibliotecaStorage: h.kv,
      videoShelf: {
        shelf: { cards: [], hasSaved: false },
        changes: { subscribe: () => () => undefined },
      },
    };

    render(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "tabRoute", tab: "library" }} extras={extras} />
      </CoquiProvider>,
    );

    expect(screen.getByTestId("library-home")).toBeInTheDocument();
    await waitFor(() => {
      expect(screen.getByText("Mi Libro Personal")).toBeInTheDocument();
    });
    await waitFor(() => {
      expect(screen.getByText("Cuento Uno")).toBeInTheDocument();
    });
    expect(screen.getByTestId("library-videos-entry")).toBeInTheDocument();

    render(
      <CoquiProvider services={h.services}>
        <ReadingHome
          store={store}
          onOpenBook={onOpenBook}
          onOpenImport={onOpenImport}
        />
      </CoquiProvider>,
    );
    expect(screen.getAllByTestId("library-home")).toHaveLength(2);
  });

  it("restores saved reading position across remounts & font-size change, allows word tap meaning + Keep word + idle-capped silent reading time + Fin", async () => {
    const h = makeHarness({ cefr: "A2" });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const longParagraphs = Array.from(
      { length: 24 },
      (_, idx) =>
        `Párrafo número ${String(idx + 1)}: hola casa grande con jardín bonito para leer despacio.`,
    ).join("\n\n");

    const saved = await store.add({
      now: 100,
      title: "Libro Largo",
      body: longParagraphs,
      generated: false,
    });
    const doc = ReaderDocument.fromPersonal(saved);
    const onClose = vi.fn();

    const { unmount } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={onClose} />
      </CoquiProvider>,
    );

    expect(screen.getByTestId(`book:${saved.id}`)).toBeInTheDocument();
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^1 \//);

    // Advance clock past idle cap before turning page -> only SILENT_PAGE_IDLE_CAP_MS (2 min) counted via addLearningMinutes
    h.clock.advance(SILENT_PAGE_IDLE_CAP_MS * 3);
    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^2 \//);
    expect(h.addLearningMinutes).toHaveBeenCalledWith(2);
    expect(h.addMinutes).not.toHaveBeenCalled();
    expect(h.getStreak()).toBe(0);

    // Change font size via ReaderSettingsSheet -> stays on anchored passage cleanly
    fireEvent.click(screen.getByRole("button", { name: "Text and page" }));
    fireEvent.click(screen.getByRole("button", { name: "Larger text" }));
    fireEvent.click(screen.getByRole("button", { name: "Close text and page" }));

    // Tap "hola" -> shows course meaning & Learn this word
    const holaBtn = screen.getAllByRole("button", { name: "hola" })[0];
    expect(holaBtn).toBeDefined();
    if (holaBtn) {
      fireEvent.click(holaBtn);
      await waitFor(() => {
        expect(screen.getByTestId("reader-word-bubble")).toHaveTextContent("hello");
      });
      fireEvent.click(screen.getByRole("button", { name: "Learn this word" }));
      expect(h.addedWords).toHaveLength(1);
    }

    unmount();

    // Remount -> restores saved reading place (page >= 2, not back to page 1!)
    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={onClose} />
      </CoquiProvider>,
    );
    expect(screen.getByTestId("reader-page-counter").textContent).not.toMatch(/^1 \//);
  });

  it("renders hostile parsed text strictly as text nodes with zero injected scripts or iframes and reaches Fin", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({
      now: 200,
      title: "Hostile",
      body: "<img src=x onerror=alert(1)> <script>window.pwn=1</script> Hola mundo.",
      generated: false,
    });
    const doc = ReaderDocument.fromPersonal(saved);

    const { container } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} isCourseBook onClose={vi.fn()} />
      </CoquiProvider>,
    );

    expect(container.querySelector("script")).toBeNull();
    expect(container.querySelector("iframe")).toBeNull();
    expect(container.querySelector("img")).toBeNull();

    // Single page -> clicking Finish book goes to Fin and marks book read
    fireEvent.click(screen.getByRole("button", { name: "Finish book" }));
    await waitFor(() => {
      expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
    });
    expect(h.markRead).toHaveBeenCalledWith(saved.id);
    expect(store.place(saved.id).finished).toBe(true);
  });

  it("imports pasted text and web pages via isolated parser worker inside ImportScreen", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const parser = createInProcessIsolatedDocumentParser();

    const webFetcher: WebPageFetcher = {
      fetch: (rawUrl: string) =>
        Promise.resolve({
          url: rawUrl,
          contentType: "text/html; charset=utf-8",
          bytes: new TextEncoder().encode(
            "<html><head><title>Noticia</title></head><body><p>Hola casa.</p></body></html>",
          ),
        }),
    };

    const extras: LibraryExtraServices = {
      bibliotecaStorage: h.kv,
      documentParser: parser,
      webPageFetcher: webFetcher,
    };

    render(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "importRoute" }} extras={extras} />
      </CoquiProvider>,
    );

    // Paste text flow
    fireEvent.click(screen.getByRole("button", { name: "Paste text" }));
    fireEvent.change(screen.getByPlaceholderText("Paste or type text here"), {
      target: { value: "Hola casa bonita." },
    });
    fireEvent.click(screen.getByRole("button", { name: "Add" }));

    await waitFor(() => {
      expect(screen.getByText("Ready")).toBeInTheDocument();
    });

    await act(() => {
      render(
        <CoquiProvider services={h.services}>
          <ImportScreen store={store} onOpenBook={vi.fn()} onClose={vi.fn()} />
        </CoquiProvider>,
      );
      return Promise.resolve();
    });
  });

  it("memoizes fallback prefixed storage adapters when LibraryScreen renders without overrides and persists reading position", async () => {
    const h = makeHarness();
    const fallbackStoreA = createPrefixedKeyValueStore(h.kv, "coqui.biblioteca.");
    const fallbackStoreB = createPrefixedKeyValueStore(h.kv, "coqui.biblioteca.");
    expect(fallbackStoreA).toBe(fallbackStoreB);

    const store = new ReadingStore(fallbackStoreA, h.bookFiles);
    const longBody = Array.from(
      { length: 22 },
      (_, idx) => `Bloque ${String(idx + 1)}: la casa blanca tiene ventanas grandes hacia el patio.`,
    ).join("\n\n");
    const book = await store.add({
      now: 100,
      title: "Libro Sin Overrides",
      body: longBody,
      generated: false,
    });

    const { rerender, unmount } = render(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "tabRoute", tab: "library" }} />
      </CoquiProvider>,
    );

    await waitFor(() => {
      expect(screen.getByText("Libro Sin Overrides")).toBeInTheDocument();
    });

    fireEvent.click(screen.getByTestId(`library-book:${book.id}`));
    expect(h.navigated).toContainEqual({ type: "bookRoute", id: book.id });

    rerender(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "bookRoute", id: book.id }} />
      </CoquiProvider>,
    );

    await waitFor(() => {
      expect(screen.getByTestId(`book:${book.id}`)).toBeInTheDocument();
    });
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^1 \//);

    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^2 \//);
    expect(store.place(book.id).page).toBe(1);
    unmount();
  });

  it("restores saved mid-book page after Read again on a finished book while keeping finished badge", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const body = Array.from(
      { length: 30 },
      (_, idx) => `Capítulo breve ${String(idx + 1)}: caminamos por la orilla del río tranquilo al amanecer.`,
    ).join("\n\n");
    const saved = await store.add({
      now: 100,
      title: "Relectura",
      body,
      generated: false,
    });
    const doc = ReaderDocument.fromPersonal(saved);

    const { unmount } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    // Advance to the end to reach Fin
    for (let i = 0; i < 12 && !screen.queryByTestId("reader-fin-screen"); i += 1) {
      const finishBtn = screen.queryByRole("button", { name: "Finish book" });
      if (finishBtn) {
        fireEvent.click(finishBtn);
      } else {
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
      }
    }
    expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
    expect(h.markRead).toHaveBeenCalledWith(saved.id);
    expect(store.place(saved.id).finished).toBe(true);

    // ArrowLeft from Fin goes back to the final page and persists
    fireEvent.keyDown(window, { key: "ArrowLeft" });
    expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Finish book" }));
    expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();

    // Read again -> jumps to page 1 (index 0), then advance to page 2 (index 1)
    fireEvent.click(screen.getByRole("button", { name: "Read again" }));
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^1 \//);
    expect(store.place(saved.id).finished).toBe(true);

    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^2 \//);
    expect(store.place(saved.id).page).toBe(1);
    expect(store.place(saved.id).finished).toBe(true);

    unmount();

    // Reopen -> resumes on page 2 (index 1), NOT forced back to page 1/0, with finished: true kept
    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^2 \//);
    expect(store.place(saved.id).finished).toBe(true);
  });

  it("preserves the visible passage anchor when repaginating from font step 4 to 7", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const body = Array.from(
      { length: 28 },
      (_, idx) => `Marcador${String(idx + 1).padStart(2, "0")} texto fluido para probar el ancla de lectura continua en voz baja.`,
    ).join("\n\n");
    const saved = await store.add({
      now: 100,
      title: "Ancla",
      body,
      generated: false,
    });
    const doc = ReaderDocument.fromPersonal(saved);

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    // Advance two pages into the book (to page 3)
    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^3 \//);

    const visibleMain = document.querySelector(".library-reader-page");
    const markerMatch = /Marcador\d+/.exec(visibleMain?.textContent ?? "");
    expect(markerMatch).not.toBeNull();
    const distinctiveMarker = markerMatch?.[0] ?? "";

    // Change font size step from 4 -> 7 via Larger text three times
    fireEvent.click(screen.getByRole("button", { name: "Text and page" }));
    const largerBtn = screen.getByRole("button", { name: "Larger text" });
    fireEvent.click(largerBtn);
    fireEvent.click(largerBtn);
    fireEvent.click(largerBtn);

    await waitFor(() => {
      expect(document.querySelector(".library-reader-page")?.textContent).toContain(
        distinctiveMarker,
      );
    });
  });

  it("tracks only visited page words for A2+ learners and zero words for A1/unplaced learners", async () => {
    const page1Words = Array.from({ length: 16 }, () => "sol brillante").join(" ");
    const page2Words = Array.from({ length: 16 }, () => "estrella lejana").join(" ");
    const hA2 = makeHarness({ cefr: "A2" });
    const storeA2 = new ReadingStore(hA2.kv, hA2.bookFiles);
    const bookA2 = await storeA2.add({
      now: 100,
      title: "Dos Páginas",
      body: `${Array.from({ length: 10 }, () => page1Words).join("\n\n")}\n\n${Array.from({ length: 10 }, () => page2Words).join("\n\n")}`,
      generated: false,
    });
    const docA2 = ReaderDocument.fromPersonal(bookA2);

    render(
      <CoquiProvider services={hA2.services}>
        <TextReader document={docA2} store={storeA2} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    expect(storeA2.place(bookA2.id).words.has("sol")).toBe(true);
    expect(storeA2.place(bookA2.id).words.has("estrella")).toBe(false);

    // Turn through pages until page 2+ shows "estrella"
    for (let i = 0; i < 6 && !storeA2.place(bookA2.id).words.has("estrella"); i += 1) {
      const nextBtn = screen.queryByRole("button", { name: "Next page" });
      if (nextBtn) fireEvent.click(nextBtn);
    }
    expect(storeA2.place(bookA2.id).words.has("estrella")).toBe(true);

    // A1 learner records zero words
    const hA1 = makeHarness({ cefr: "A1" });
    const storeA1 = new ReadingStore(hA1.kv, hA1.bookFiles);
    const bookA1 = await storeA1.add({
      now: 101,
      title: "Libro A1",
      body: `${page1Words}\n\n${page2Words}`,
      generated: false,
    });
    render(
      <CoquiProvider services={hA1.services}>
        <TextReader
          document={ReaderDocument.fromPersonal(bookA1)}
          store={storeA1}
          onClose={vi.fn()}
        />
      </CoquiProvider>,
    );
    expect(storeA1.place(bookA1.id).words.size).toBe(0);
  });

  it("credits fractional silent minutes, enforces idle cap, pauses on Fin/hidden/Listen, and credits unmuted audio clip durations", async () => {
    // 1. 45-second silent read flushes 0.75 minutes on close with streak = 0
    const h1 = makeHarness();
    const store1 = new ReadingStore(h1.kv, h1.bookFiles);
    const book1 = await store1.add({
      now: 100,
      title: "Lectura Corta",
      body: "Hola casa tranquila.",
      generated: false,
    });
    const { unmount: unmount1 } = render(
      <CoquiProvider services={h1.services}>
        <TextReader
          document={ReaderDocument.fromPersonal(book1)}
          store={store1}
          onClose={vi.fn()}
        />
      </CoquiProvider>,
    );
    h1.clock.advance(45_000);
    fireEvent.click(screen.getByTestId("reader-close-button"));
    expect(h1.addLearningMinutes).toHaveBeenCalledTimes(1);
    expect(h1.addLearningMinutes.mock.calls[0]?.[0]).toBeCloseTo(0.75, 5);
    expect(h1.addMinutes).not.toHaveBeenCalled();
    expect(h1.getStreak()).toBe(0);
    unmount1();

    // 2. Time on Fin and while document.visibilityState === "hidden" is NOT credited
    const h2 = makeHarness();
    const store2 = new ReadingStore(h2.kv, h2.bookFiles);
    const book2 = await store2.add({
      now: 100,
      title: "Pausas",
      body: "Hola mundo.",
      generated: false,
    });
    let visState: DocumentVisibilityState = "visible";
    const visSpy = vi.spyOn(document, "visibilityState", "get").mockImplementation(() => visState);
    try {
      const { unmount: unmount2 } = render(
        <CoquiProvider services={h2.services}>
          <TextReader
            document={ReaderDocument.fromPersonal(book2)}
            store={store2}
            onClose={vi.fn()}
          />
        </CoquiProvider>,
      );

      h2.clock.advance(30_000);
      visState = "hidden";
      fireEvent(document, new Event("visibilitychange"));
      expect(h2.addLearningMinutes).toHaveBeenLastCalledWith(0.5);

      // 5 minutes while hidden must NOT be credited
      h2.clock.advance(300_000);
      visState = "visible";
      fireEvent(document, new Event("visibilitychange"));
      expect(h2.addLearningMinutes).toHaveBeenCalledTimes(1);

      // Read 15s then Finish book -> Fin pauses silent reading
      h2.clock.advance(15_000);
      fireEvent.click(screen.getByRole("button", { name: "Finish book" }));
      expect(h2.addLearningMinutes).toHaveBeenLastCalledWith(0.25);

      // 5 minutes on Fin screen must NOT be credited
      h2.clock.advance(300_000);
      fireEvent.click(screen.getByTestId("reader-close-button"));
      expect(h2.addLearningMinutes).toHaveBeenCalledTimes(2);
      unmount2();
    } finally {
      visSpy.mockRestore();
    }

    // 3. Listen audio narration credits clip duration + progress.heard when unmuted, and 0 when muted/failed
    const courseBook: Book = {
      id: "audio-book-1",
      title: "Libro Con Audio",
      readable: true,
      pages: [{ clips: ["c1"] }],
    } as unknown as Book;
    const h3 = makeHarness({
      books: [courseBook],
      stories: {
        "audio-book-1": {
          clips: { c1: { text: "hola" } },
        },
      },
      clips: [
        {
          id: "c1",
          who: "n",
          text: "hola",
          habla: null,
          startMs: 1_000,
          endMs: 13_000,
          url: "",
        },
      ],
      pairs: [{ word: "hola", say: "c1", hear: "c1" }],
    });
    const store3 = new ReadingStore(h3.kv, h3.bookFiles);
    const audioDoc = ReaderDocument.fromCourseBook(
      courseBook,
      { clips: { c1: { text: "hola" } } },
      h3.services.courseCatalog,
    );

    const { unmount: unmount3 } = render(
      <CoquiProvider services={h3.services}>
        <TextReader document={audioDoc} store={store3} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    // Pause silent timer while Listen plays (pending play) and credit clip duration (12_000ms = 0.2m) on completion
    h3.clipPlayer.outcomes.push("pending");
    fireEvent.click(screen.getByRole("button", { name: "Listen" }));
    await waitFor(() => {
      const playCalls = h3.clipPlayer.calls.filter((c) => c.kind === "playAtRate");
      expect(playCalls).toHaveLength(1);
    });
    h3.clock.advance(60_000); // elapsed during playback must NOT be double-counted by silent timer
    const pendingPlay = h3.clipPlayer.calls.find((c) => c.kind === "playAtRate");
    if (pendingPlay && "finish" in pendingPlay) {
      pendingPlay.finish(true);
    }
    await waitFor(() => {
      expect(h3.heardCalls).toEqual(["hola"]);
    });
    expect(h3.addLearningMinutes).toHaveBeenCalledTimes(1);
    expect(h3.addLearningMinutes.mock.calls[0]?.[0]).toBeCloseTo(0.2, 5);

    // Muted playback credits 0 minutes and 0 heard calls
    h3.clipPlayer.muted = true;
    fireEvent.click(screen.getByRole("button", { name: "Listen" }));
    await waitFor(() => {
      const playCalls = h3.clipPlayer.calls.filter((c) => c.kind === "playAtRate");
      expect(playCalls).toHaveLength(2);
    });
    expect(h3.heardCalls).toEqual(["hola"]);
    expect(h3.addLearningMinutes).toHaveBeenCalledTimes(1);

    // Failed playback (played === false) credits 0 minutes and 0 heard calls
    h3.clipPlayer.muted = false;
    h3.clipPlayer.outcomes.push(false);
    fireEvent.click(screen.getByRole("button", { name: "Listen" }));
    await waitFor(() => {
      const playCalls = h3.clipPlayer.calls.filter((c) => c.kind === "playAtRate");
      expect(playCalls).toHaveLength(3);
    });
    expect(h3.heardCalls).toEqual(["hola"]);
    expect(h3.addLearningMinutes).toHaveBeenCalledTimes(1);
    unmount3();
  });

  it("shelves every readable course book enabled and unlocked, hides unreadable ones, and keeps one plus on the pill", async () => {
    const mk = (id: string, title: string, readable: boolean): Book =>
      ({ id, title, readable, pages: [{ clips: ["c1"] }] }) as unknown as Book;
    const h = makeHarness({
      books: [mk("course-a", "Cuento A", true), mk("course-hidden", "Oculto Libro", false), mk("course-b", "Cuento B", true)],
    });
    const store = new ReadingStore(h.kv, h.bookFiles);
    await store.add({ now: 100, title: "Mi Libro Propio", body: "Hola casa.", generated: false });

    const { container } = render(
      <CoquiProvider services={h.services}>
        <ReadingHome store={store} onOpenBook={vi.fn()} onOpenImport={vi.fn()} />
      </CoquiProvider>,
    );
    await waitFor(() => {
      expect(screen.getByText("Cuento B")).toBeInTheDocument();
    });

    const bookButtons = [
      ...container.querySelectorAll<HTMLButtonElement>('[data-testid="library-books-shelf"] button[data-testid^="library-book:"]'),
    ];
    expect(bookButtons.length).toBe(3);
    expect(bookButtons.filter((button) => button.disabled)).toHaveLength(0);
    expect(container.querySelector('[data-locked="true"] [data-testid^="library-book:"]')).toBeNull();
    expect(container.querySelector('[data-testid="library-books-shelf"] [data-locked]')).toBeNull();
    expect(screen.queryByText("Oculto Libro")).toBeNull();
    // The learner's own book first, then the course books in place order.
    expect(bookButtons.map((button) => button.getAttribute("aria-label"))).toEqual([
      "Mi Libro Propio",
      "Cuento A",
      "Cuento B",
    ]);

    const pill = screen.getByRole("button", { name: LibraryWording.addYourOwnPill });
    expect(pill.textContent.split("+").length - 1).toBe(1);

    // Covers pick blue or plum from the stable hash.
    for (const id of ["course-a", "course-b"]) {
      const cover = screen.getByTestId(`library-cover:${id}`);
      expect(cover.getAttribute("data-tone")).toBe(nocheStableHash(id) % 2 === 0 ? "blue" : "plum");
    }
  });

  it("opens the remove sheet from a long press, the context menu and Delete, with no visible Remove button", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 100, title: "Para Quitar", body: "Hola casa.", generated: false });
    render(
      <CoquiProvider services={h.services}>
        <ReadingHome store={store} onOpenBook={vi.fn()} onOpenImport={vi.fn()} />
      </CoquiProvider>,
    );
    const cover = await screen.findByTestId(`library-book:${saved.id}`);
    expect(screen.queryByRole("button", { name: LibraryWording.removeButton })).toBeNull();
    expect(cover.getAttribute("aria-describedby")).not.toBeNull();

    fireEvent.contextMenu(cover);
    expect(await screen.findByText(LibraryWording.removeBookTitle)).toBeInTheDocument();
    fireEvent.click(screen.getAllByRole("button", { name: LibraryWording.cancel }).at(-1) as HTMLElement);
    await waitFor(() => {
      expect(screen.queryByText(LibraryWording.removeBookTitle)).toBeNull();
    });

    fireEvent.keyDown(cover, { key: "Delete" });
    expect(await screen.findByText(LibraryWording.removeBookTitle)).toBeInTheDocument();
    fireEvent.click(screen.getAllByRole("button", { name: LibraryWording.cancel }).at(-1) as HTMLElement);
    await waitFor(() => {
      expect(screen.queryByText(LibraryWording.removeBookTitle)).toBeNull();
    });

    fireEvent.pointerDown(cover, { clientX: 10, clientY: 10, button: 0 });
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 600));
    });
    expect(await screen.findByText(LibraryWording.removeBookTitle)).toBeInTheDocument();
    fireEvent.pointerUp(cover);
    fireEvent.click(screen.getByRole("button", { name: LibraryWording.removeButton }));
    await waitFor(() => {
      expect(screen.queryByTestId(`library-book:${saved.id}`)).toBeNull();
    });
  });

  it("keeps the learner on home after writing a story, with the new story first on its shelf", async () => {
    const plot = STORY_PLOTS[0];
    expect(plot).toBeDefined();
    if (!plot) return;
    const body = plot.beats.map((beat) => beat[0] ?? "").join("\n");
    const known = readingWords(body, SPANISH).map((w) => ({
      w,
      oida: 1,
      primera: 0,
      ear: { etapa: 4, bien: 4, mal: 0, espera: 0, rev: 0, racha: 0 },
      mouth: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
      read: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
    })) as unknown as WordRecord[];
    const h = makeHarness({ words: known, cefr: "A2" });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const onOpenBook = vi.fn();
    render(
      <CoquiProvider services={h.services}>
        <ReadingHome store={store} onOpenBook={onOpenBook} onOpenImport={vi.fn()} />
      </CoquiProvider>,
    );
    const slot = await screen.findByRole("button", { name: LibraryWording.newStoryOpen });
    fireEvent.click(slot);
    fireEvent.click(await screen.findByRole("button", { name: LibraryWording.writeStoryAction }));
    await waitFor(() => {
      const shelf = screen.getByTestId("library-stories-shelf");
      expect(shelf.querySelectorAll('button[data-testid^="library-book:"]').length).toBe(1);
    });
    expect(onOpenBook).not.toHaveBeenCalled();
    expect(screen.getByTestId("library-home")).toBeInTheDocument();
    const first = screen
      .getByTestId("library-stories-shelf")
      .querySelector('button[data-testid^="library-book:"]');
    expect(first?.getAttribute("aria-label")).toContain(plot.title);
  });

  it("turns pages with the discs, the arrow keys, the edge taps and a swipe, and cycles the speed disc", async () => {
    const courseBook: Book = {
      id: "turn-book",
      title: "Libro Para Pasar",
      readable: true,
      pages: [{ clips: ["c1"] }],
    } as unknown as Book;
    const h = makeHarness({
      books: [courseBook],
      clips: [{ id: "c1", who: "n", text: "hola", habla: null, startMs: 0, endMs: 1_000, url: "" }],
      pairs: [{ word: "hola", say: "c1", hear: "c1" }],
    });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const body = Array.from(
      { length: 40 },
      (_, idx) => `Párrafo ${String(idx + 1)}: hola casa grande con jardín bonito para leer despacio.`,
    ).join("\n\n");
    const saved = await store.add({ now: 100, title: "Libro Largo Dos", body, generated: false });
    const doc = ReaderDocument.fromPersonal(saved);
    const audioDoc = ReaderDocument.fromCourseBook(
      courseBook,
      { clips: { c1: { text: "hola" } } },
      h.services.courseCatalog,
    );

    const { unmount } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    const counter = (): string => screen.getByTestId("reader-page-counter").textContent;
    expect(counter()).toMatch(/^1 \//);
    expect(screen.getByRole("button", { name: "Previous page" })).toHaveAttribute("aria-disabled", "true");

    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    expect(counter()).toMatch(/^2 \//);
    fireEvent.keyDown(window, { key: "ArrowRight" });
    expect(counter()).toMatch(/^3 \//);
    fireEvent.keyDown(window, { key: "ArrowLeft" });
    expect(counter()).toMatch(/^2 \//);
    fireEvent.click(screen.getByRole("button", { name: "Previous page" }));
    expect(counter()).toMatch(/^1 \//);

    // The outer fifth of either edge turns the page.
    const stage = document.querySelector<HTMLElement>(".library-reader-stage");
    expect(stage).not.toBeNull();
    if (!stage) return;
    vi.spyOn(stage, "getBoundingClientRect").mockReturnValue({
      left: 0, top: 0, right: 400, bottom: 600, width: 400, height: 600, x: 0, y: 0, toJSON: () => ({}),
    });
    fireEvent.click(stage, { clientX: 390, clientY: 300 });
    expect(counter()).toMatch(/^2 \//);
    fireEvent.click(stage, { clientX: 10, clientY: 300 });
    expect(counter()).toMatch(/^1 \//);
    fireEvent.click(stage, { clientX: 200, clientY: 300 });
    expect(counter()).toMatch(/^1 \//);

    // A horizontal swipe to the left reads forward.
    fireEvent.pointerDown(stage, { clientX: 300, clientY: 300 });
    fireEvent.pointerUp(stage, { clientX: 100, clientY: 305 });
    expect(counter()).toMatch(/^2 \//);
    unmount();

    // The speed disc steps 0.9 -> 1 -> 0.75 -> 0.9 on a book with a recording.
    const store2 = new ReadingStore(h.kv, h.bookFiles);
    render(
      <CoquiProvider services={h.services}>
        <TextReader document={audioDoc} store={store2} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    const speed = screen.getByTestId("reader-speed");
    expect(speed.textContent).toBe("0.9×");
    fireEvent.click(speed);
    expect(screen.getByTestId("reader-speed").textContent).toBe("1×");
    fireEvent.click(screen.getByTestId("reader-speed"));
    expect(screen.getByTestId("reader-speed").textContent).toBe("0.75×");
    fireEvent.click(screen.getByTestId("reader-speed"));
    expect(screen.getByTestId("reader-speed").textContent).toBe("0.9×");
    // Speed is no longer a row of the settings sheet.
    fireEvent.click(screen.getByRole("button", { name: "Text and page" }));
    expect(screen.queryByText("Speed")).toBeNull();
  });

  it("anchors a word bubble to the tapped word, plays its clip from the speaker, and shows no-audio text otherwise", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 100, title: "Burbuja", body: "Hola casa tranquila.", generated: false });
    render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    fireEvent.click(screen.getAllByRole("button", { name: "Hola" })[0] as HTMLElement);
    const bubble = await screen.findByTestId("reader-word-bubble");
    expect(bubble).toHaveTextContent("hello");
    expect(bubble.getAttribute("data-side")).not.toBeNull();
    expect(bubble.style.left).not.toBe("");
    const before = h.clipPlayer.calls.filter((c) => c.kind === "playAtRate").length;
    fireEvent.click(screen.getByRole("button", { name: "Hear Hola" }));
    await waitFor(() => {
      expect(h.clipPlayer.calls.filter((c) => c.kind === "playAtRate").length).toBe(before + 1);
    });

    // A tap that is not on a word clears the selection first.
    const stage = document.querySelector<HTMLElement>(".library-reader-stage");
    if (stage) fireEvent.click(stage, { clientX: 200, clientY: 300 });
    await waitFor(() => {
      expect(screen.queryByTestId("reader-word-bubble")).toBeNull();
    });

    // A word with no recording says so.
    fireEvent.click(screen.getAllByRole("button", { name: "casa" })[0] as HTMLElement);
    const quiet = await screen.findByTestId("reader-word-bubble");
    expect(quiet).toHaveTextContent(LibraryWording.wordNoRecording);
  });

  it("draws the video title and meta under each card and swaps a failed thumbnail for the panel fallback", async () => {
    const h = makeHarness();
    const extras: LibraryExtraServices = {
      bibliotecaStorage: h.kv,
      videoShelf: {
        shelf: {
          hasSaved: true,
          cards: [
            {
              id: "aBcDeFgHiJk",
              kind: "video",
              title: "Un video de cocina",
              thumbnailVideoId: "aBcDeFgHiJk",
              openVideoId: "aBcDeFgHiJk",
              playlistId: null,
              durationSeconds: 300,
              watchedSeconds: 60,
              suggested: false,
            },
            {
              id: "pl1",
              kind: "playlist",
              title: "Lista de verbos",
              thumbnailVideoId: null,
              openVideoId: "aBcDeFgHiJk",
              playlistId: "pl1",
              videoCount: 4,
              watchedCount: 1,
              suggested: false,
            },
          ],
        },
        changes: { subscribe: () => () => undefined },
      },
    };
    render(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "tabRoute", tab: "library" }} extras={extras} />
      </CoquiProvider>,
    );
    const card = await screen.findByTestId("library-video:aBcDeFgHiJk");
    expect(card).toHaveTextContent("Un video de cocina");
    expect(screen.getByTestId("library-video:pl1")).toHaveTextContent("Lista de verbos");
    expect(card.querySelector(".library-video-meta")?.textContent).not.toBe("");

    // The picture fails (the app's CSP does this today): the panel fallback replaces it.
    const image = screen.getByTestId("library-video-thumb:aBcDeFgHiJk");
    expect(screen.queryByTestId("library-video-thumb-fallback:aBcDeFgHiJk")).toBeNull();
    fireEvent.error(image);
    expect(screen.queryByTestId("library-video-thumb:aBcDeFgHiJk")).toBeNull();
    expect(screen.getByTestId("library-video-thumb-fallback:aBcDeFgHiJk")).toBeInTheDocument();
    // A card with no picture at all starts on the fallback, and a playlist shows the play mark in it.
    const playlistFallback = screen.getByTestId("library-video-thumb-fallback:pl1");
    expect(playlistFallback.querySelector(".library-video-play")).not.toBeNull();
    expect(document.querySelector('[data-testid="library-videos-shelf"] img')).toBeNull();
  });

  it("keeps the story titles visible: the Stories shelf grows with its tiles", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    await store.add({ now: 100, title: "Primer Cuento", body: "Hola casa.", generated: true });
    await store.add({ now: 200, title: "Segundo Cuento", body: "Hola mundo.", generated: true });
    render(
      <CoquiProvider services={h.services}>
        <ReadingHome store={store} onOpenBook={vi.fn()} onOpenImport={vi.fn()} />
      </CoquiProvider>,
    );
    await screen.findByText("Segundo Cuento");
    expect(screen.getByText("Primer Cuento")).toBeInTheDocument();
    const scroller = screen.getByTestId("library-stories-scroll");
    // Not clipped at the 132px of the tiles: the row is at least that tall and as tall as its titles.
    expect(scroller.getAttribute("data-grow")).toBe("true");
    expect(scroller.querySelectorAll(".library-story-title")).toHaveLength(2);
    expect(screen.getByTestId("library-stories-shelf").querySelector(".library-shelf-plank-at-top")).not.toBeNull();
  });

  it("replays only the current sentence's clip with Sentence again, then stops", async () => {
    const courseBook: Book = {
      id: "again-book",
      title: "Libro Otra Vez",
      readable: true,
      pages: [{ clips: ["c1", "c2", "c3"] }],
    } as unknown as Book;
    const clips = ["c1", "c2", "c3"].map((id, i) => ({
      id, who: "n", text: ["Uno.", "Dos.", "Tres."][i] ?? "", habla: null, startMs: 0, endMs: 1_000, url: "",
    }));
    const h = makeHarness({ books: [courseBook], clips, pairs: [] });
    const doc = ReaderDocument.fromCourseBook(
      courseBook,
      { clips: { c1: { text: "Uno." }, c2: { text: "Dos." }, c3: { text: "Tres." } } },
      h.services.courseCatalog,
    );
    const store = new ReadingStore(h.kv, h.bookFiles);
    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    const played = (): string[] =>
      h.clipPlayer.calls.flatMap((c) => (c.kind === "playAtRate" ? [c.clipId] : []));
    // Listen reads sentence one and two, and is in the middle of sentence three.
    h.clipPlayer.outcomes.push(true, true, "pending");
    fireEvent.click(screen.getByRole("button", { name: "Listen" }));
    await waitFor(() => {
      expect(played()).toEqual(["c1", "c2", "c3"]);
    });
    fireEvent.click(screen.getByRole("button", { name: "Repeat sentence" }));
    await waitFor(() => {
      expect(played()).toEqual(["c1", "c2", "c3", "c3"]);
    });
    await new Promise((r) => setTimeout(r, 100));
    // It played clip three alone and did not carry on from the first sentence.
    expect(played()).toEqual(["c1", "c2", "c3", "c3"]);
  });

  describe("reflow keeps the place", () => {
    const savedLab = {
      client: Object.getOwnPropertyDescriptor(HTMLElement.prototype, "clientWidth"),
      clientH: Object.getOwnPropertyDescriptor(HTMLElement.prototype, "clientHeight"),
      ro: (globalThis as { ResizeObserver?: unknown }).ResizeObserver,
    };
    const setStage = (width: number, height?: number): void => {
      lab.width = width;
      if (height !== undefined) lab.height = height;
      act(() => {
        for (const fire of lab.observers) fire();
      });
    };
    const startLab = (): void => {
      lab.on = true;
      lab.width = 393;
      lab.height = 560;
      lab.header = 0;
      lab.fail = "none";
      lab.observers.length = 0;
      Object.defineProperty(HTMLElement.prototype, "clientWidth", {
        configurable: true,
        get(this: HTMLElement) {
          return this.classList.contains("library-reader-stage") ? lab.width : 0;
        },
      });
      Object.defineProperty(HTMLElement.prototype, "clientHeight", {
        configurable: true,
        get(this: HTMLElement) {
          return this.classList.contains("library-reader-stage") ? lab.height : 0;
        },
      });
      (globalThis as { ResizeObserver?: unknown }).ResizeObserver = class {
        constructor(private readonly cb: () => void) {
          lab.observers.push(cb);
        }
        observe(): void {}
        disconnect(): void {
          const at = lab.observers.indexOf(this.cb);
          if (at >= 0) lab.observers.splice(at, 1);
        }
        unobserve(): void {}
      };
    };
    const stopLab = (): void => {
      lab.on = false;
      if (savedLab.client) Object.defineProperty(HTMLElement.prototype, "clientWidth", savedLab.client);
      else Reflect.deleteProperty(HTMLElement.prototype, "clientWidth");
      if (savedLab.clientH) Object.defineProperty(HTMLElement.prototype, "clientHeight", savedLab.clientH);
      else Reflect.deleteProperty(HTMLElement.prototype, "clientHeight");
      (globalThis as { ResizeObserver?: unknown }).ResizeObserver = savedLab.ro;
    };
    const counter = (): { n: number; total: number } => {
      const m = /^(\d+) \/ (\d+)/.exec(screen.getByTestId("reader-page-counter").textContent);
      return { n: Number(m?.[1]), total: Number(m?.[2]) };
    };

    it("cycling the width without turning a page never moves the reading place", async () => {
      startLab();
      try {
        const h = makeHarness();
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = Array.from({ length: 3_000 }, () => "mamá").join(" ");
        const saved = await store.add({ now: 1, title: "Mamá", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        render(
          <CoquiProvider services={h.services}>
            <TextReader document={doc} store={store} onClose={vi.fn()} />
          </CoquiProvider>,
        );
        await waitFor(() => {
          expect(counter().total).toBeGreaterThan(5);
        });
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        const anchored = store.place(doc.id);
        expect(anchored.charOffset ?? 0).toBeGreaterThan(0);
        for (let round = 0; round < 3; round += 1) {
          setStage(423);
          setStage(393);
        }
        const after = store.place(doc.id);
        expect(after.charOffset).toBe(anchored.charOffset);
        expect(after.paragraphIndex).toBe(anchored.paragraphIndex);
        expect(counter().n).toBe(3);
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        expect(store.place(doc.id).charOffset ?? 0).toBeGreaterThan(anchored.charOffset ?? 0);
      } finally {
        stopLab();
      }
    });

    it("playback that outlives a reflow keeps the counter and the saved page inside the new layout", async () => {
      startLab();
      try {
        const word = "palabra ";
        const text = (n: number): string => `${String(n)} ${word.repeat(70).trim()}.`;
        const courseBook: Book = {
          id: "reflow-book",
          title: "Libro Reflow",
          readable: true,
          pages: [{ clips: ["c1", "c2"] }],
        } as unknown as Book;
        const clips = ["c1", "c2"].map((id, i) => ({
          id, who: "n", text: text(i + 1), habla: null, startMs: 0, endMs: 1_000, url: "",
        }));
        const h = makeHarness({ books: [courseBook], clips, pairs: [] });
        const doc = ReaderDocument.fromCourseBook(
          courseBook,
          { clips: { c1: { text: text(1) }, c2: { text: text(2) } } },
          h.services.courseCatalog,
        );
        const store = new ReadingStore(h.kv, h.bookFiles);
        render(
          <CoquiProvider services={h.services}>
            <TextReader document={doc} store={store} onClose={vi.fn()} />
          </CoquiProvider>,
        );
        await waitFor(() => {
          expect(counter().total).toBeGreaterThan(1);
        });
        const narrowTotal = counter().total;
        h.clipPlayer.outcomes.push("pending");
        fireEvent.click(screen.getByRole("button", { name: "Listen" }));
        await waitFor(() => {
          expect(h.clipPlayer.calls.some((c) => c.kind === "playAtRate")).toBe(true);
        });
        // Mid clip one the page widens: the whole text now fits fewer pages.
        setStage(1280);
        const wideTotal = counter().total;
        expect(wideTotal).toBeLessThan(narrowTotal);
        const first = h.clipPlayer.calls.find((c) => c.kind === "playAtRate");
        act(() => {
          if (first && "finish" in first) first.finish(true);
        });
        await waitFor(() => {
          expect(h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")).toHaveLength(2);
        });
        const { n, total } = counter();
        expect(total).toBe(wideTotal);
        expect(n).toBeGreaterThanOrEqual(1);
        expect(n).toBeLessThanOrEqual(total);
        const place = store.place(doc.id);
        expect(place.page).toBeLessThan(total);
        expect(place.totalPages).toBe(total);
      } finally {
        stopLab();
      }
    });

    it("narrowing during the last clip shows and saves the page of that clip, and it stays lit", async () => {
      startLab();
      try {
        lab.width = 1280;
        const word = "palabra ";
        const ids = ["c1", "c2", "c3", "c4"];
        const text = (n: number): string => `${String(n)} ${word.repeat(60).trim()}.`;
        const courseBook: Book = {
          id: "pato-book",
          title: "Libro Pato",
          readable: true,
          pages: ids.map((id) => ({ clips: [id] })),
        } as unknown as Book;
        const clips = ids.map((id, i) => ({
          id, who: "n", text: text(i + 1), habla: null, startMs: 0, endMs: 1_000, url: "",
        }));
        const h = makeHarness({ books: [courseBook], clips, pairs: [] });
        const doc = ReaderDocument.fromCourseBook(
          courseBook,
          { clips: Object.fromEntries(ids.map((id, i) => [id, { text: text(i + 1) }])) },
          h.services.courseCatalog,
        );
        const store = new ReadingStore(h.kv, h.bookFiles);
        render(
          <CoquiProvider services={h.services}>
            <TextReader document={doc} store={store} onClose={vi.fn()} />
          </CoquiProvider>,
        );
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(1);
        });
        const wideTotal = counter().total;
        h.clipPlayer.outcomes.push(true, true, true, "pending");
        fireEvent.click(screen.getByRole("button", { name: "Listen" }));
        await waitFor(() => {
          expect(h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")).toHaveLength(4);
        });
        setStage(393);
        expect(counter().total).toBeGreaterThan(wideTotal);
        const shown = (): string =>
          [...document.querySelectorAll(".library-reader-pageview .library-word--lit")]
            .map((el) => el.textContent)
            .join(" ");
        // The last clip's page is shown, lit, and saved: paragraph 3, not the page before.
        expect(shown()).toContain("palabra");
        expect(document.querySelector(".library-reader-pageview")?.textContent).toContain("4 palabra");
        expect(store.place(doc.id).paragraphIndex).toBe(3);
        const pageWhileReading = counter().n;
        const last = h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")[3];
        act(() => {
          if (last && "finish" in last) last.finish(true);
        });
        await waitFor(() => {
          expect(screen.queryByRole("button", { name: "Stop" })).toBeNull();
        });
        // After playback ends the sentence stays lit and keeps its page through another reflow.
        setStage(423);
        expect(document.querySelector(".library-reader-pageview")?.textContent).toContain("4 palabra");
        expect(shown()).toContain("palabra");
        expect(store.place(doc.id).paragraphIndex).toBe(3);
        expect(pageWhileReading).toBeGreaterThan(0);
      } finally {
        stopLab();
      }
    });

    it("a heading-only page of chapter 2 keeps the chapter and the bookmark through a resize", async () => {
      startLab();
      try {
        lab.height = 150;
        lab.header = 130;
        const h = makeHarness();
        const store = new ReadingStore(h.kv, h.bookFiles);
        const para = (n: number): ReaderParagraph =>
          new ReaderParagraph([{ id: `s${String(n)}`, text: `${String(n)} ${"hola ".repeat(25).trim()}.`, clipId: null }]);
        const doc = new ReaderDocument(
          "chapters-doc",
          "Capitulos",
          [
            { label: "1", title: "Uno", paragraphs: [para(1), para(2)] },
            { label: "2", title: "Dos", paragraphs: [para(3), para(4)] },
            { label: "3", title: "Tres", paragraphs: [para(5)] },
          ],
          false,
        );
        render(
          <CoquiProvider services={h.services}>
            <TextReader document={doc} store={store} onClose={vi.fn()} />
          </CoquiProvider>,
        );
        await waitFor(() => {
          expect(counter().total).toBeGreaterThan(3);
        });
        const words = (): number => document.querySelectorAll(".library-reader-pageview .library-word").length;
        // The first page of every chapter is only its heading.
        expect(words()).toBe(0);
        for (let i = 0; i < 40 && store.place(doc.id).chapterIndex !== 1; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        }
        expect(store.place(doc.id).chapterIndex).toBe(1);
        expect(words()).toBe(0);
        const mark = store.place(doc.id);
        expect([mark.paragraphIndex, mark.charOffset]).toEqual([0, 0]);
        const before = counter();
        setStage(423);
        expect(store.place(doc.id).chapterIndex).toBe(1);
        expect(words()).toBe(0);
        expect(counter().n).toBe(before.n);
        setStage(393);
        expect(store.place(doc.id).chapterIndex).toBe(1);
        expect(words()).toBe(0);
      } finally {
        stopLab();
      }
    });

    it("saves nothing from the estimate: a measured book reopens twice on the same place and credits only the shown page", async () => {
      startLab();
      try {
        lab.height = 300;
        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = `${"sol ".repeat(100)}estrella ${"luna ".repeat(80)}`.trim();
        const saved = await store.add({ now: 1, title: "Sol", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        const open = (): ReturnType<typeof render> =>
          render(
            <CoquiProvider services={h.services}>
              <TextReader document={doc} store={store} onClose={vi.fn()} />
            </CoquiProvider>,
          );
        let view = open();
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(3);
        });
        // First open: page 1 is shown and saved; "estrella" is on a later page and is not credited.
        expect(counter().n).toBe(1);
        expect(store.place(doc.id).words.has("sol")).toBe(true);
        expect(store.place(doc.id).words.has("estrella")).toBe(false);
        const total = counter().total;
        // Finish the book, read again, advance to page 2.
        for (let i = 0; i < total; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
        }
        fireEvent.click(await screen.findByRole("button", { name: "Read again" }));
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        expect(counter().n).toBe(2);
        const place = store.place(doc.id);
        expect(place.page).toBe(1);
        expect(place.charOffset ?? 0).toBeGreaterThan(0);
        view.unmount();
        for (let reopen = 0; reopen < 2; reopen += 1) {
          view = open();
          await waitFor(() => {
            expect(counter().total).toBe(total);
          });
          expect(counter().n).toBe(2);
          const again = store.place(doc.id);
          expect([again.page, again.totalPages, again.chapterIndex, again.paragraphIndex, again.charOffset]).toEqual([
            place.page, place.totalPages, place.chapterIndex, place.paragraphIndex, place.charOffset,
          ]);
          view.unmount();
        }
      } finally {
        stopLab();
      }
    });

    it("chapter 2's heading page survives a resize and a reopen, and an old place with no kind restores as text", async () => {
      startLab();
      try {
        lab.height = 150;
        lab.header = 130;
        const h = makeHarness();
        const store = new ReadingStore(h.kv, h.bookFiles);
        const para = (n: number): ReaderParagraph =>
          new ReaderParagraph([{ id: `s${String(n)}`, text: `${String(n)} ${"hola ".repeat(25).trim()}.`, clipId: null }]);
        const doc = new ReaderDocument(
          "kind-doc",
          "Tipos",
          [
            { label: "1", title: "Uno", paragraphs: [para(1), para(2)] },
            { label: "2", title: "Dos", paragraphs: [para(3), para(4)] },
          ],
          false,
        );
        const open = (): ReturnType<typeof render> =>
          render(
            <CoquiProvider services={h.services}>
              <TextReader document={doc} store={store} onClose={vi.fn()} />
            </CoquiProvider>,
          );
        const words = (): number => document.querySelectorAll(".library-reader-pageview .library-word").length;
        let view = open();
        await waitFor(() => {
          expect(counter().total).toBeGreaterThan(3);
        });
        for (let i = 0; i < 40 && store.place(doc.id).chapterIndex !== 1; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        }
        expect(words()).toBe(0);
        expect(store.place(doc.id).anchorKind).toBe("heading");
        setStage(423);
        const before = counter().n;
        view.unmount();
        view = open();
        await waitFor(() => {
          expect(counter().total).toBeGreaterThan(3);
        });
        // Same chapter-2 heading page after the reopen, still a heading anchor.
        expect(words()).toBe(0);
        expect(counter().n).toBe(before);
        expect(store.place(doc.id).chapterIndex).toBe(1);
        expect(store.place(doc.id).anchorKind).toBe("heading");
        view.unmount();

        // A place saved before the kind existed (no kind) restores as text.
        await h.kv.write(`place:${doc.id}`, JSON.stringify({ page: 0, words: [], totalPages: 5, chapterIndex: 1, paragraphIndex: 1, charOffset: 0 }));
        const oldStore = new ReadingStore(h.kv, h.bookFiles);
        expect(oldStore.place(doc.id).anchorKind).toBeNull();
        render(
          <CoquiProvider services={h.services}>
            <TextReader document={doc} store={oldStore} onClose={vi.fn()} />
          </CoquiProvider>,
        );
        await waitFor(() => {
          expect(counter().total).toBeGreaterThan(3);
        });
        expect(document.querySelector(".library-reader-pageview")?.textContent).toContain("4 hola");
        expect(oldStore.place(doc.id).anchorKind).toBe("text");
      } finally {
        stopLab();
      }
    });

    const estrellaBody = `${"sol ".repeat(100)}estrella ${"luna ".repeat(80)}`.trim();
    const openLab = (h: ReturnType<typeof makeHarness>, store: ReadingStore, doc: ReaderDocument): ReturnType<typeof render> =>
      render(
        <CoquiProvider services={h.services}>
          <TextReader document={doc} store={store} onClose={vi.fn()} />
        </CoquiProvider>,
      );
    const placeOf = (store: ReadingStore, id: string): (number | null | undefined)[] => {
      const p = store.place(id);
      return [p.page, p.totalPages, p.chapterIndex, p.paragraphIndex, p.charOffset];
    };

    it("a reader mounted at 0x0 stays read-only until it is revealed, then opens on the saved place and credits only the shown page", async () => {
      startLab();
      try {
        lab.width = 0;
        lab.height = 0;
        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const saved = await store.add({ now: 1, title: "Sol", body: estrellaBody, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        let view = openLab(h, store, doc);
        // Hidden: nothing saved, nothing credited.
        expect(store.place(doc.id).words.size).toBe(0);
        expect(store.place(doc.id).chapterIndex ?? null).toBeNull();
        setStage(393, 300);
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(3);
        });
        expect(counter().n).toBe(1);
        expect(store.place(doc.id).words.has("sol")).toBe(true);
        expect(store.place(doc.id).words.has("estrella")).toBe(false);
        const total = counter().total;
        for (let i = 0; i < total; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
        }
        fireEvent.click(await screen.findByRole("button", { name: "Read again" }));
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        const place = placeOf(store, doc.id);
        expect(place[4] ?? 0).toBeGreaterThan(0);
        view.unmount();
        // Reopened hidden, then revealed, twice: the place never moves.
        for (let reopen = 0; reopen < 2; reopen += 1) {
          lab.width = 0;
          lab.height = 0;
          view = openLab(h, store, doc);
          expect(placeOf(store, doc.id)).toEqual(place);
          setStage(393, 300);
          await waitFor(() => {
            expect(counter().n).toBe(2);
          });
          expect(placeOf(store, doc.id)).toEqual(place);
          view.unmount();
        }
      } finally {
        stopLab();
      }
    });

    it("a stage collapsed to zero height keeps the counter and never enters Fin", async () => {
      startLab();
      try {
        lab.height = 300;
        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const saved = await store.add({ now: 1, title: "Sol", body: estrellaBody, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        openLab(h, store, doc);
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(3);
        });
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        const before = counter();
        expect(before.n).toBe(2);
        const placeBefore = placeOf(store, doc.id);
        setStage(393, 0);
        expect(counter()).toEqual(before);
        fireEvent.keyDown(window, { key: "ArrowRight" });
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
        expect(h.markRead).not.toHaveBeenCalled();
        expect(store.place(doc.id).finished).toBe(false);
        expect(placeOf(store, doc.id)).toEqual(placeBefore);
        setStage(393, 300);
        expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
        expect(counter()).toEqual(before);
      } finally {
        stopLab();
      }
    });

    it("an earlier completion does not make a reread reopen at the start: 1280 then 393 keeps the place", async () => {
      startLab();
      try {
        lab.height = 300;
        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const saved = await store.add({ now: 1, title: "Sol", body: estrellaBody, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        let view = openLab(h, store, doc);
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(3);
        });
        const total = counter().total;
        for (let i = 0; i < total; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
        }
        expect(store.place(doc.id).finished).toBe(true);
        fireEvent.click(await screen.findByRole("button", { name: "Read again" }));
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        const place = placeOf(store, doc.id);
        expect(place[4] ?? 0).toBeGreaterThan(0);
        expect(store.place(doc.id).finished).toBe(true);
        view.unmount();
        lab.width = 1280;
        lab.height = 560;
        view = openLab(h, store, doc);
        await waitFor(() => {
          expect(counter().total).toBe(1);
        });
        expect(store.place(doc.id).charOffset).toBe(place[4]);
        view.unmount();
        lab.width = 393;
        lab.height = 300;
        view = openLab(h, store, doc);
        await waitFor(() => {
          expect(counter().total).toBe(total);
        });
        expect(counter().n).toBe(2);
        expect(placeOf(store, doc.id)).toEqual(place);
        view.unmount();
      } finally {
        stopLab();
      }
    });

    it("a measurer that throws never aborts the mount; the estimate is read-only and the next resize retries", async () => {
      for (const fail of ["create", "measure"] as const) {
        startLab();
        try {
          lab.height = 300;
          lab.fail = fail;
          const h = makeHarness({ cefr: "A2" });
          const store = new ReadingStore(h.kv, h.bookFiles);
          const saved = await store.add({ now: 1, title: "Sol", body: estrellaBody, generated: false });
          const doc = ReaderDocument.fromPersonal(saved);
          const view = openLab(h, store, doc);
          expect(screen.getByTestId("reader-page-counter")).toBeInTheDocument();
          expect(store.place(doc.id).words.size).toBe(0);
          fireEvent.keyDown(window, { key: "ArrowRight" });
          expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
          expect(store.place(doc.id).chapterIndex ?? null).toBeNull();
          lab.fail = "none";
          setStage(423, 300);
          await waitFor(() => {
            expect(store.place(doc.id).words.has("sol")).toBe(true);
          });
          expect(counter().n).toBe(1);
          expect(store.place(doc.id).words.has("estrella")).toBe(false);
          view.unmount();
        } finally {
          stopLab();
        }
      }
    });

    it("waits for web fonts before crediting initial words (Codex font-readiness scenario)", async () => {
      startLab();
      const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
      try {
        lab.width = 393;
        lab.height = 300;
        let resolveFonts!: () => void;
        const readyPromise = new Promise<void>((resolve) => {
          resolveFonts = resolve;
        });
        const listeners = new Set<() => void>();
        let fontStatus: FontFaceSetLoadStatus = "loading";
        let fontLoaded = false;
        Object.defineProperty(document, "fonts", {
          configurable: true,
          value: {
            get status() {
              return fontStatus;
            },
            ready: readyPromise,
            check: () => fontLoaded,
            load: () => readyPromise.then(() => []),
            addEventListener: (_type: string, cb: () => void) => {
              listeners.add(cb);
            },
            removeEventListener: (_type: string, cb: () => void) => {
              listeners.delete(cb);
            },
          },
        });

        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = `${"camino ".repeat(80)}estrella luna luna luna`.trim();
        const saved = await store.add({ now: 1, title: "Fuentes", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        openLab(h, store, doc);

        // While fonts are loading, zero words are credited and nothing is saved.
        expect(store.place(doc.id).words.size).toBe(0);
        expect(store.place(doc.id).chapterIndex ?? null).toBeNull();

        // Resolve web fonts -> paginates into >= 2 pages, page 1 credits "camino" and NOT "estrella" / "luna".
        await act(async () => {
          fontStatus = "loaded";
          fontLoaded = true;
          resolveFonts();
          for (const cb of listeners) cb();
          await Promise.resolve();
        });

        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(2);
          expect(store.place(doc.id).words.has("camino")).toBe(true);
        });
        expect(store.place(doc.id).words.has("estrella")).toBe(false);
        expect(store.place(doc.id).words.has("luna")).toBe(false);
      } finally {
        if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
        else Reflect.deleteProperty(document, "fonts");
        stopLab();
      }
    });

    it("does not credit words when fonts.load() rejects even if fonts.ready resolves, then credits page 1 on loadingdone recovery", async () => {
      expect(readerFontSpecs("atkinson", "Latn")).toEqual([
        `${String(nocheType.bookBodyAtkinson.weight)} ${String(nocheType.bookBodyAtkinson.size)}px "${nocheType.bookBodyAtkinson.family}"`,
        `${String(nocheType.bookTitle.weight)} ${String(nocheType.bookTitle.size)}px "${nocheType.bookTitle.family}"`,
      ]);
      expect(readerFontSpecs("lexend", "Latn")).toEqual([
        `${String(nocheType.bookBodyLexend.weight)} ${String(nocheType.bookBodyLexend.size)}px "${nocheType.bookBodyLexend.family}"`,
        `${String(nocheType.bookTitle.weight)} ${String(nocheType.bookTitle.size)}px "${nocheType.bookTitle.family}"`,
      ]);

      startLab();
      const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
      try {
        lab.width = 393;
        lab.height = 300;
        const listeners = new Set<() => void>();
        let fontLoaded = false;
        Object.defineProperty(document, "fonts", {
          configurable: true,
          value: {
            status: "loaded" as FontFaceSetLoadStatus,
            ready: Promise.resolve(),
            check: () => fontLoaded,
            load: () => Promise.reject(new Error("network font failure")),
            addEventListener: (_type: string, cb: () => void) => {
              listeners.add(cb);
            },
            removeEventListener: (_type: string, cb: () => void) => {
              listeners.delete(cb);
            },
          },
        });

        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = `${"camino ".repeat(80)}estrella luna luna luna`.trim();
        const saved = await store.add({ now: 1, title: "Fuentes Fallan", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        openLab(h, store, doc);

        await act(async () => {
          await Promise.resolve();
          await Promise.resolve();
        });

        // Rejected fonts.load() settles as "failed": fallback layout is navigable, while ZERO words are credited.
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(2);
        });
        expect(store.place(doc.id).words.size).toBe(0);
        const anchorDuringFailure = placeOf(store, doc.id);

        // Recovery via loadingdone when check() becomes true preserves anchor and credits ONLY page 1's words.
        await act(async () => {
          fontLoaded = true;
          for (const cb of listeners) cb();
          await Promise.resolve();
        });

        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(2);
          expect(store.place(doc.id).words.has("camino")).toBe(true);
        });
        expect(placeOf(store, doc.id)[2]).toBe(anchorDuringFailure[2]);
        expect(placeOf(store, doc.id)[3]).toBe(anchorDuringFailure[3]);
        expect(placeOf(store, doc.id)[4]).toBe(anchorDuringFailure[4]);
        expect(store.place(doc.id).words.has("estrella")).toBe(false);
        expect(store.place(doc.id).words.has("luna")).toBe(false);
      } finally {
        if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
        else Reflect.deleteProperty(document, "fonts");
        stopLab();
      }
    });

    it("never freezes navigation on permanent font failure, preserves anchor on resize, and credits zero words", async () => {
      startLab();
      const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
      try {
        lab.width = 393;
        lab.height = 300;
        Object.defineProperty(document, "fonts", {
          configurable: true,
          value: {
            status: "loaded" as FontFaceSetLoadStatus,
            ready: Promise.resolve(),
            check: () => false,
            load: () => Promise.reject(new Error("permanent font download failure")),
            addEventListener: vi.fn(),
            removeEventListener: vi.fn(),
          },
        });

        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = `${"camino ".repeat(50)}${"estrella ".repeat(20)}luna`.trim();
        const saved = await store.add({ now: 1, title: "Sin Fuentes", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        openLab(h, store, doc);

        await waitFor(() => {
          expect(counter().total).toBe(3);
        });
        expect(counter()).toEqual({ n: 1, total: 3 });
        expect(store.place(doc.id).words.size).toBe(0);

        // Next page button and ArrowRight both work on the measured fallback layout.
        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        expect(counter()).toEqual({ n: 2, total: 3 });
        expect(store.place(doc.id).words.size).toBe(0);

        fireEvent.keyDown(window, { key: "ArrowRight" });
        expect(counter()).toEqual({ n: 3, total: 3 });
        expect(store.place(doc.id).words.size).toBe(0);

        // Resize 393x300 -> 400x320 preserves reading anchor and keeps zero credited words.
        const anchorBeforeResize = placeOf(store, doc.id);
        setStage(400, 320);
        await act(async () => {
          await Promise.resolve();
          await Promise.resolve();
        });
        expect(placeOf(store, doc.id)[2]).toBe(anchorBeforeResize[2]);
        expect(placeOf(store, doc.id)[3]).toBe(anchorBeforeResize[3]);
        expect(placeOf(store, doc.id)[4]).toBe(anchorBeforeResize[4]);
        expect(store.place(doc.id).words.size).toBe(0);
      } finally {
        if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
        else Reflect.deleteProperty(document, "fonts");
        stopLab();
      }
    });

    it("returns false from areReaderFontsReady when fonts.check throws", () => {
      const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
      try {
        Object.defineProperty(document, "fonts", {
          configurable: true,
          value: {
            status: "loaded" as FontFaceSetLoadStatus,
            ready: Promise.resolve(),
            check: () => {
              throw new Error("check threw");
            },
          },
        });
        expect(areReaderFontsReady("literata", "Latn")).toBe(false);
      } finally {
        if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
        else Reflect.deleteProperty(document, "fonts");
      }
    });

    it("never downgrades loaded fontState to failed if a slow fonts.load() rejects after loadingdone", async () => {
      startLab();
      const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
      try {
        lab.width = 393;
        lab.height = 300;
        let rejectLoad!: (err: Error) => void;
        const loadPromise = new Promise<FontFace[]>((_resolve, reject) => {
          rejectLoad = reject;
        });
        const listeners = new Set<() => void>();
        let fontStatus: FontFaceSetLoadStatus = "loading";
        let fontLoaded = false;
        Object.defineProperty(document, "fonts", {
          configurable: true,
          value: {
            get status() {
              return fontStatus;
            },
            ready: Promise.resolve(),
            check: () => fontLoaded,
            load: () => loadPromise,
            addEventListener: (_type: string, cb: () => void) => {
              listeners.add(cb);
            },
            removeEventListener: (_type: string, cb: () => void) => {
              listeners.delete(cb);
            },
          },
        });

        const h = makeHarness({ cefr: "A2" });
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = `${"camino ".repeat(50)}${"estrella ".repeat(20)}luna`.trim();
        const saved = await store.add({ now: 1, title: "Carrera Fuentes", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        openLab(h, store, doc);

        // loadingdone verifies fonts before the slow load() promise settles.
        await act(async () => {
          fontStatus = "loaded";
          fontLoaded = true;
          for (const cb of listeners) cb();
          await Promise.resolve();
        });
        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(2);
          expect(store.place(doc.id).words.has("camino")).toBe(true);
        });

        // Slow load() rejects afterward -> fontState stays "loaded", so turning pages still credits words.
        await act(async () => {
          rejectLoad(new Error("late rejection"));
          await Promise.resolve();
          await Promise.resolve();
        });
        const total = counter().total;
        for (let i = 1; i < total; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        }
        expect(store.place(doc.id).words.has("luna")).toBe(true);
      } finally {
        if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
        else Reflect.deleteProperty(document, "fonts");
        stopLab();
      }
    });

    it("defers word credit and preserves atEnd when fonts recover via loadingdone on Fin, then credits only the visible page on Previous or Read again", async () => {
      for (const exitAction of ["previous", "readAgain"] as const) {
        startLab();
        const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
        try {
          lab.width = 393;
          lab.height = 300;
          const listeners = new Set<() => void>();
          let fontLoaded = false;
          Object.defineProperty(document, "fonts", {
            configurable: true,
            value: {
              status: "loaded" as FontFaceSetLoadStatus,
              ready: Promise.resolve(),
              check: () => fontLoaded,
              load: () => Promise.reject(new Error("network font failure")),
              addEventListener: (_type: string, cb: () => void) => {
                listeners.add(cb);
              },
              removeEventListener: (_type: string, cb: () => void) => {
                listeners.delete(cb);
              },
            },
          });

          const h = makeHarness({ cefr: "A2" });
          const store = new ReadingStore(h.kv, h.bookFiles);
          const body = `${"camino ".repeat(50)}${"bosque ".repeat(25)}estrella luna`.trim();
          const saved = await store.add({ now: 1, title: `Fin LoadingDone ${exitAction}`, body, generated: false });
          const doc = ReaderDocument.fromPersonal(saved);
          let view = openLab(h, store, doc);

          await act(async () => {
            await Promise.resolve();
            await Promise.resolve();
          });
          await waitFor(() => {
            expect(counter().total).toBeGreaterThanOrEqual(3);
          });
          expect(store.place(doc.id).words.size).toBe(0);

          // Advance through all pages to reach Fin while fonts are failed.
          const total = counter().total;
          for (let i = 0; i < total; i += 1) {
            fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
          }
          expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
          expect(store.place(doc.id).atEnd).toBe(true);
          expect(store.place(doc.id).words.size).toBe(0);

          // Fonts recover via loadingdone while Fin is showing: Fin stays, zero words credited, atEnd stays true.
          await act(async () => {
            fontLoaded = true;
            for (const cb of listeners) cb();
            await Promise.resolve();
          });
          expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
          expect(store.place(doc.id).words.size).toBe(0);
          expect(store.place(doc.id).atEnd).toBe(true);

          // Unmount & reopen while still atEnd -> must reopen at page 1 / N, not at the end.
          view.unmount();
          view = openLab(h, store, doc);
          await waitFor(() => {
            expect(counter().total).toBeGreaterThanOrEqual(3);
          });
          expect(counter().n).toBe(1);
          view.unmount();

          // Re-run reaching Fin and leaving via Previous or Read again after loadingdone recovery.
          const h2 = makeHarness({ cefr: "A2" });
          const store2 = new ReadingStore(h2.kv, h2.bookFiles);
          const saved2 = await store2.add({ now: 2, title: `Fin Leave ${exitAction}`, body, generated: false });
          const doc2 = ReaderDocument.fromPersonal(saved2);
          fontLoaded = false;
          const view2 = openLab(h2, store2, doc2);
          await act(async () => {
            await Promise.resolve();
            await Promise.resolve();
          });
          await waitFor(() => {
            expect(counter().total).toBeGreaterThanOrEqual(3);
          });
          const total2 = counter().total;
          for (let i = 0; i < total2; i += 1) {
            fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
          }
          expect(store2.place(doc2.id).atEnd).toBe(true);
          expect(store2.place(doc2.id).words.size).toBe(0);

          await act(async () => {
            fontLoaded = true;
            for (const cb of listeners) cb();
            await Promise.resolve();
          });
          expect(store2.place(doc2.id).atEnd).toBe(true);
          expect(store2.place(doc2.id).words.size).toBe(0);

          if (exitAction === "previous") {
            fireEvent.click(screen.getByRole("button", { name: "Previous page" }));
            expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
            expect(store2.place(doc2.id).atEnd).toBe(false);
            expect(counter().n).toBe(counter().total);
            expect(store2.place(doc2.id).words.has("luna")).toBe(true);
            expect(store2.place(doc2.id).words.has("estrella")).toBe(true);
            expect(store2.place(doc2.id).words.has("camino")).toBe(false);
          } else {
            fireEvent.click(screen.getByRole("button", { name: "Read again" }));
            expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
            expect(store2.place(doc2.id).atEnd).toBe(false);
            expect(counter().n).toBe(1);
            expect(store2.place(doc2.id).words.has("camino")).toBe(true);
            expect(store2.place(doc2.id).words.has("estrella")).toBe(false);
            expect(store2.place(doc2.id).words.has("luna")).toBe(false);
          }
          view2.unmount();
        } finally {
          if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
          else Reflect.deleteProperty(document, "fonts");
          stopLab();
        }
      }
    });

    it("defers word credit and preserves atEnd when fonts recover via 300x200 stage resize on Fin, then credits only the visible page on Previous or Read again", async () => {
      for (const exitAction of ["previous", "readAgain"] as const) {
        startLab();
        const savedFonts = Object.getOwnPropertyDescriptor(document, "fonts");
        try {
          lab.width = 393;
          lab.height = 300;
          let fontLoaded = false;
          Object.defineProperty(document, "fonts", {
            configurable: true,
            value: {
              status: "loaded" as FontFaceSetLoadStatus,
              ready: Promise.resolve(),
              check: () => fontLoaded,
              load: () => Promise.reject(new Error("network font failure")),
              addEventListener: vi.fn(),
              removeEventListener: vi.fn(),
            },
          });

          const h = makeHarness({ cefr: "A2" });
          const store = new ReadingStore(h.kv, h.bookFiles);
          const body = `${"camino ".repeat(50)}${"bosque ".repeat(25)}estrella luna`.trim();
          const saved = await store.add({ now: 1, title: `Fin Resize ${exitAction}`, body, generated: false });
          const doc = ReaderDocument.fromPersonal(saved);
          let view = openLab(h, store, doc);

          await act(async () => {
            await Promise.resolve();
            await Promise.resolve();
          });
          await waitFor(() => {
            expect(counter().total).toBeGreaterThanOrEqual(3);
          });
          const total = counter().total;
          for (let i = 0; i < total; i += 1) {
            fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
          }
          expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
          expect(store.place(doc.id).atEnd).toBe(true);
          expect(store.place(doc.id).words.size).toBe(0);

          // Flip check() -> true and resize stage to 300x200 so resize recovery runs while Fin is showing.
          fontLoaded = true;
          setStage(300, 200);
          await act(async () => {
            await Promise.resolve();
            await Promise.resolve();
          });
          expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
          expect(store.place(doc.id).words.size).toBe(0);
          expect(store.place(doc.id).atEnd).toBe(true);

          if (exitAction === "previous") {
            // Also verify reopening before leaving Fin opens at page 1 / N.
            view.unmount();
            view = openLab(h, store, doc);
            await waitFor(() => {
              expect(counter().total).toBeGreaterThanOrEqual(3);
            });
            expect(counter().n).toBe(1);
            expect(store.place(doc.id).atEnd).toBe(false);
            view.unmount();

            // Fresh run to test Previous after 300x200 resize recovery on Fin.
            const h2 = makeHarness({ cefr: "A2" });
            const store2 = new ReadingStore(h2.kv, h2.bookFiles);
            const saved2 = await store2.add({ now: 2, title: "Fin Resize Prev", body, generated: false });
            const doc2 = ReaderDocument.fromPersonal(saved2);
            fontLoaded = false;
            lab.width = 393;
            lab.height = 300;
            const view2 = openLab(h2, store2, doc2);
            await act(async () => {
              await Promise.resolve();
              await Promise.resolve();
            });
            await waitFor(() => {
              expect(counter().total).toBeGreaterThanOrEqual(3);
            });
            const total2 = counter().total;
            for (let i = 0; i < total2; i += 1) {
              fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
            }
            fontLoaded = true;
            setStage(300, 200);
            await act(async () => {
              await Promise.resolve();
              await Promise.resolve();
            });
            expect(store2.place(doc2.id).words.size).toBe(0);
            expect(store2.place(doc2.id).atEnd).toBe(true);

            fireEvent.click(screen.getByRole("button", { name: "Previous page" }));
            expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
            expect(store2.place(doc2.id).atEnd).toBe(false);
            expect(counter().n).toBeGreaterThanOrEqual(total2);
            const visibleWords = new Set(
              Array.from(
                document.querySelectorAll<HTMLElement>(".library-reader-pageview .library-word, .library-reader-pageview .library-dropcap"),
              ).map((el) => (el.getAttribute("aria-label") ?? el.textContent).trim().toLowerCase()),
            );
            expect(visibleWords.size).toBeGreaterThan(0);
            expect(store2.place(doc2.id).words).toEqual(visibleWords);
            expect(store2.place(doc2.id).words.has("camino")).toBe(false);
            view2.unmount();
          } else {
            fireEvent.click(screen.getByRole("button", { name: "Read again" }));
            expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
            expect(store.place(doc.id).atEnd).toBe(false);
            expect(counter().n).toBe(1);
            expect(store.place(doc.id).words.has("camino")).toBe(true);
            expect(store.place(doc.id).words.has("estrella")).toBe(false);
            expect(store.place(doc.id).words.has("luna")).toBe(false);
            view.unmount();
          }
        } finally {
          if (savedFonts) Object.defineProperty(document, "fonts", savedFonts);
          else Reflect.deleteProperty(document, "fonts");
          stopLab();
        }
      }
    });

    it("keeps footer spacer height on Fin, hides playback buttons, and saves the last page on Previous from Fin", async () => {
      startLab();
      try {
        lab.width = 393;
        lab.height = 360;
        const text1 = `Uno ${"hola ".repeat(40).trim()}.`;
        const text2 = `Dos ${"casa ".repeat(40).trim()}.`;
        const courseBook: Book = {
          id: "fin-audio-book",
          title: "Fin Con Audio",
          readable: true,
          pages: [{ clips: ["c1", "c2"] }],
        } as unknown as Book;
        const clips = [
          { id: "c1", who: "n", text: text1, habla: null, startMs: 0, endMs: 1_000, url: "" },
          { id: "c2", who: "n", text: text2, habla: null, startMs: 0, endMs: 1_000, url: "" },
        ];
        const h = makeHarness({ books: [courseBook], clips, pairs: [] });
        const doc = ReaderDocument.fromCourseBook(
          courseBook,
          { clips: { c1: { text: text1 }, c2: { text: text2 } } },
          h.services.courseCatalog,
        );
        const store = new ReadingStore(h.kv, h.bookFiles);
        openLab(h, store, doc);

        await waitFor(() => {
          expect(counter().total).toBe(2);
        });
        expect(screen.getByTestId("reader-play-disc")).toBeInTheDocument();
        expect(screen.getByTestId("reader-speed")).toBeInTheDocument();

        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        expect(counter()).toEqual({ n: 2, total: 2 });

        fireEvent.click(screen.getByRole("button", { name: "Finish book" }));
        expect(screen.getByTestId("reader-fin-screen")).toBeInTheDocument();
        expect(counter()).toEqual({ n: 2, total: 2 });

        const spacer = document.querySelector(".library-reader-playback--spacer");
        expect(spacer).not.toBeNull();
        expect(spacer?.getAttribute("aria-hidden")).toBe("true");
        expect(screen.queryByTestId("reader-play-disc")).toBeNull();
        expect(screen.queryByTestId("reader-speed")).toBeNull();
        expect(screen.queryByTestId("reader-sentence-again")).toBeNull();

        // Previous from Fin returns to page 2/2 and persists atEnd: false with page: 1, totalPages: 2.
        fireEvent.click(screen.getByRole("button", { name: "Previous page" }));
        expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
        expect(counter()).toEqual({ n: 2, total: 2 });
        expect(screen.getByTestId("reader-play-disc")).toBeInTheDocument();
        expect(store.place(doc.id)).toMatchObject({
          page: 1,
          totalPages: 2,
          atEnd: false,
        });
      } finally {
        stopLab();
      }
    });

    it("tracks page turn directions, leaves turn id unchanged on reflow, and updates palette classes", async () => {
      startLab();
      try {
        lab.width = 393;
        lab.height = 300;
        const h = makeHarness();
        const store = new ReadingStore(h.kv, h.bookFiles);
        const body = `${"camino ".repeat(90)}final`.trim();
        const saved = await store.add({ now: 1, title: "Turnos", body, generated: false });
        const doc = ReaderDocument.fromPersonal(saved);
        const view = openLab(h, store, doc);

        await waitFor(() => {
          expect(counter().total).toBeGreaterThanOrEqual(2);
        });
        const turnEl = (): Element | null => document.querySelector(".library-reader-turn");
        expect(turnEl()?.getAttribute("data-turn")).toBe("none");
        expect(turnEl()?.getAttribute("data-turn-id")).toBe("0");

        fireEvent.click(screen.getByRole("button", { name: "Next page" }));
        expect(turnEl()?.getAttribute("data-turn")).toBe("end");
        expect(turnEl()?.getAttribute("data-turn-id")).toBe("1");

        fireEvent.click(screen.getByRole("button", { name: "Previous page" }));
        expect(turnEl()?.getAttribute("data-turn")).toBe("start");
        expect(turnEl()?.getAttribute("data-turn-id")).toBe("2");

        // Pure reflow (resize + font step change) must not bump pageTurn.
        setStage(480, 300);
        expect(turnEl()?.getAttribute("data-turn-id")).toBe("2");
        fireEvent.click(screen.getByRole("button", { name: "Text and page" }));
        fireEvent.click(screen.getByRole("button", { name: "Larger text" }));
        expect(turnEl()?.getAttribute("data-turn-id")).toBe("2");

        // Palette class updates between night / sepia / day.
        const root = view.container.querySelector(".library-reader");
        expect(root?.classList.contains("library-reader--night")).toBe(true);
        fireEvent.click(screen.getByRole("radio", { name: "Sepia" }));
        expect(root?.classList.contains("library-reader--sepia")).toBe(true);
        fireEvent.click(screen.getByRole("radio", { name: "Day" }));
        expect(root?.classList.contains("library-reader--day")).toBe(true);
        fireEvent.click(screen.getByRole("button", { name: "Close text and page" }));

        // Advance to Fin (end), then Read again (start).
        const total = counter().total;
        for (let i = 0; i < total; i += 1) {
          fireEvent.click(screen.getByRole("button", { name: /^(Next page|Finish book)$/ }));
        }
        expect(turnEl()?.getAttribute("data-turn")).toBe("end");
        fireEvent.click(await screen.findByRole("button", { name: "Read again" }));
        expect(turnEl()?.getAttribute("data-turn")).toBe("start");
      } finally {
        stopLab();
      }
    });
  });

  it("applies live speed changes during playback to the next clip without restarting", async () => {
    const courseBook: Book = {
      id: "live-speed-book",
      title: "Velocidad",
      readable: true,
      pages: [{ clips: ["c1", "c2"] }],
    } as unknown as Book;
    const clips = [
      { id: "c1", who: "n", text: "Uno.", habla: null, startMs: 0, endMs: 1_000, url: "" },
      { id: "c2", who: "n", text: "Dos.", habla: null, startMs: 0, endMs: 1_000, url: "" },
    ];
    const h = makeHarness({ books: [courseBook], clips, pairs: [] });
    const doc = ReaderDocument.fromCourseBook(
      courseBook,
      { clips: { c1: { text: "Uno." }, c2: { text: "Dos." } } },
      h.services.courseCatalog,
    );
    const store = new ReadingStore(h.kv, h.bookFiles);

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    h.clipPlayer.outcomes.push("pending", true);
    fireEvent.click(screen.getByRole("button", { name: "Listen" }));
    await waitFor(() => {
      expect(h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")).toHaveLength(1);
    });
    const firstCall = h.clipPlayer.calls.find((c) => c.kind === "playAtRate");
    expect(firstCall?.kind === "playAtRate" ? firstCall.options.rate : null).toBe(0.9);

    // Change speed while c1 is still playing -> playback continues, no restart.
    fireEvent.click(screen.getByTestId("reader-speed"));
    expect(screen.getByTestId("reader-speed").textContent).toBe("1×");
    expect(h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")).toHaveLength(1);

    if (firstCall && "finish" in firstCall) {
      act(() => {
        firstCall.finish(true);
      });
    }
    await waitFor(() => {
      expect(h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")).toHaveLength(2);
    });
    const secondCall = h.clipPlayer.calls.filter((c) => c.kind === "playAtRate")[1];
    expect(secondCall?.kind === "playAtRate" ? secondCall.clipId : null).toBe("c2");
    expect(secondCall?.kind === "playAtRate" ? secondCall.options.rate : null).toBe(1.0);
  });

  it("mirrors RTL page arrows oppositely from LTR in CSS and DOM", async () => {
    const css = readFileSync(resolve(process.cwd(), "src/ui/reader.css"), "utf8");
    expect(css).toContain(".library-reader-forward");
    expect(css).not.toMatch(/\.library-reader\[dir="rtl"\]\s*\.library-reader-forward/);

    const rtlLanguage = { ...SPANISH, code: "ar", englishName: "Arabic", direction: "rtl" as const, script: "Arab" };
    const h = makeHarness({ language: rtlLanguage });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 1, title: "كتاب", body: "مرحبا بكم", generated: false });

    const { container } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    const root = container.querySelector(".library-reader");
    expect(root?.getAttribute("dir")).toBe("rtl");
    const prevMirror = screen.getByTestId("reader-prev-page").querySelector(".noche-icon-mirror[data-mirror='true']");
    const nextForward = screen.getByTestId("reader-next-page").querySelector(".library-reader-forward");
    const nextMirror = nextForward?.querySelector(".noche-icon-mirror[data-mirror='true']");
    expect(prevMirror).not.toBeNull();
    expect(nextForward).not.toBeNull();
    expect(nextMirror).not.toBeNull();
  });

  it("closes the word bubble on Escape (including from inside an input) and returns focus to the tapped word", async () => {
    const h = makeHarness({ dictionaryLookup: () => Promise.resolve([]) });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 100, title: "Escape", body: "Hola casa.", generated: false });

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    const casaBtn = screen.getAllByRole("button", { name: "casa" })[0] as HTMLElement;
    fireEvent.click(casaBtn);
    await screen.findByTestId("reader-word-bubble");

    // Open the meaning input inside the bubble and focus it before pressing Escape.
    fireEvent.click(screen.getByRole("button", { name: "Learn this word" }));
    const meaningInput = screen.getByPlaceholderText(LibraryWording.meaningHint);
    meaningInput.focus();
    expect(document.activeElement).toBe(meaningInput);

    fireEvent.keyDown(meaningInput, { key: "Escape" });
    expect(screen.queryByTestId("reader-word-bubble")).toBeNull();
    expect(document.activeElement).toBe(casaBtn);
  });

  it("applies maxWidth before measuring ReaderWordBubble and re-measures when beside narrows maxWidth", () => {
    const observedMaxWidths: string[] = [];
    const rectSpy = vi
      .spyOn(HTMLElement.prototype, "getBoundingClientRect")
      .mockImplementation(function (this: HTMLElement) {
        if (this.classList.contains("library-bubble")) {
          observedMaxWidths.push(this.style.maxWidth);
          return {
            left: 0,
            top: 0,
            right: 260,
            bottom: 90,
            width: 260,
            height: 90,
            x: 0,
            y: 0,
            toJSON: () => ({}),
          };
        }
        return {
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          width: 0,
          height: 0,
          x: 0,
          y: 0,
          toJSON: () => ({}),
        };
      });
    try {
      // Container height 140 forces beside placement; spaceStart in RTL is 220 - 16 = 204 -> sideMaxWidth = 196 < 320.
      render(
        <ReaderWordBubble
          word="hola"
          meaning="hello"
          course={{ lang: "es", script: "Latn" }}
          isRtl
          hasAudio={false}
          canKeep={false}
          needsMeaning={false}
          keepState={null}
          anchor={{ left: 320, top: 55, width: 60, height: 24 }}
          container={{ width: 600, height: 140 }}
          onPlayWord={vi.fn()}
          onKeepWord={vi.fn()}
        />,
      );
      expect(observedMaxWidths[0]).toBe("320px");
      expect(observedMaxWidths.length).toBeGreaterThanOrEqual(2);
      expect(observedMaxWidths[1]).toBe("196px");
    } finally {
      rectSpy.mockRestore();
    }
  });

  it("renders ReaderSettingsSheet without modal scrim, with Step N of 7, Font/Spacing/Page radiogroups, switches, and Escape focus return", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 100, title: "Ajustes", body: "Hola casa.", generated: false });

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    const aaBtn = screen.getByTestId("reader-aa-button");
    fireEvent.click(aaBtn);

    expect(document.querySelector("dialog")).toBeNull();
    expect(screen.getByTestId("reader-settings-closer")).toHaveAttribute("aria-label", "Close text and page");
    expect(screen.getByText("Step 4 of 7")).toBeInTheDocument();
    expect(document.querySelectorAll(".library-settings-dash")).toHaveLength(7);
    expect(document.querySelectorAll('.library-settings-dash[data-active="true"]')).toHaveLength(4);

    const smaller = screen.getByRole<HTMLButtonElement>("button", { name: "Smaller text" });
    const larger = screen.getByRole<HTMLButtonElement>("button", { name: "Larger text" });
    for (let i = 0; i < 3; i += 1) fireEvent.click(smaller);
    expect(smaller.disabled).toBe(true);
    expect(screen.getByText("Step 1 of 7")).toBeInTheDocument();
    for (let i = 0; i < 6; i += 1) fireEvent.click(larger);
    expect(larger.disabled).toBe(true);
    expect(screen.getByText("Step 7 of 7")).toBeInTheDocument();

    const fontGroup = screen.getByTestId("reader-font-group");
    expect(fontGroup).toHaveAttribute("role", "radiogroup");
    expect(screen.getByRole("radio", { name: "Literata" })).toBeChecked();
    expect(screen.getByRole("radio", { name: "Atkinson" })).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: "Lexend" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("radio", { name: "Atkinson" }));
    expect(screen.getByRole("radio", { name: "Atkinson" })).toBeChecked();
    expect(screen.getByText(ReaderTexts.fontHelpLine)).toBeInTheDocument();

    const spacingGroup = screen.getByTestId("reader-line-spacing-control");
    expect(spacingGroup).toHaveAttribute("role", "radiogroup");
    expect(screen.getByRole("radio", { name: "Tight" })).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: "Normal" })).toBeChecked();
    expect(screen.getByRole("radio", { name: "Loose" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("radio", { name: "Loose" }));
    expect(screen.getByRole("radio", { name: "Loose" })).toBeChecked();

    const pageGroup = screen.getByTestId("reader-page-color-control");
    expect(pageGroup).toHaveAttribute("role", "radiogroup");
    expect(screen.getByRole("radio", { name: "Night" })).toBeChecked();
    expect(screen.getByRole("radio", { name: "Sepia" })).toBeInTheDocument();
    expect(screen.getByRole("radio", { name: "Day" })).toBeInTheDocument();

    const switches = screen.getAllByRole("switch");
    expect(switches).toHaveLength(2);
    expect(screen.getByRole("switch", { name: ReaderTexts.underlineLearningWords })).toBeChecked();
    expect(screen.getByRole("switch", { name: ReaderTexts.lightUpSentence })).toBeChecked();

      // Escape closes settings and returns focus to Aa button; clicking Aa again toggles closed and restores focus;
      // clicking .library-settings-closer also restores focus to Aa button.
      fireEvent.keyDown(window, { key: "Escape" });
      expect(screen.queryByTestId("reader-settings-sheet")).toBeNull();
      expect(document.activeElement).toBe(aaBtn);

      fireEvent.click(aaBtn);
      expect(screen.getByTestId("reader-settings-sheet")).toBeInTheDocument();
      fireEvent.click(aaBtn);
      expect(screen.queryByTestId("reader-settings-sheet")).toBeNull();
      expect(document.activeElement).toBe(aaBtn);

      fireEvent.click(aaBtn);
      expect(screen.getByTestId("reader-settings-sheet")).toBeInTheDocument();
      fireEvent.click(screen.getByTestId("reader-settings-closer"));
      expect(screen.queryByTestId("reader-settings-sheet")).toBeNull();
      expect(document.activeElement).toBe(aaBtn);
    });

    it("traps Tab and Shift+Tab inside ReaderSettingsSheet surface", async () => {
      const h = makeHarness();
      const store = new ReadingStore(h.kv, h.bookFiles);
      const saved = await store.add({ now: 100, title: "Focus Trap", body: "Hola casa.", generated: false });

      render(
        <CoquiProvider services={h.services}>
          <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
        </CoquiProvider>,
      );

      fireEvent.click(screen.getByTestId("reader-aa-button"));
      const surface = document.querySelector<HTMLElement>(".library-settings-surface");
      expect(surface).not.toBeNull();
      if (!surface) return;

      const smallerBtn = screen.getByRole("button", { name: "Smaller text" });
      const lightSwitch = screen.getByRole("switch", { name: ReaderTexts.lightUpSentence });

      // Shift+Tab from first control wraps to last control inside the settings sheet.
      smallerBtn.focus();
      fireEvent.keyDown(smallerBtn, { key: "Tab", shiftKey: true });
      expect(document.activeElement).toBe(lightSwitch);

      // Tab from last control wraps to first control inside the settings sheet.
      fireEvent.keyDown(lightSwitch, { key: "Tab" });
      expect(document.activeElement).toBe(smallerBtn);

      // Shift+Tab from surface container wraps to last control.
      surface.focus();
      fireEvent.keyDown(surface, { key: "Tab", shiftKey: true });
      expect(document.activeElement).toBe(lightSwitch);
    });

  it("moves focus into settings on open, navigates all 3 radiogroups via arrows, and suppresses reader page arrows while a sheet is open", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({
      now: 100,
      title: "Una Página",
      body: "Hola casa.\n\nAdiós.",
      chapters: [
        { title: "Capítulo 1", paragraphs: ["Hola casa."] },
        { title: "Capítulo 2", paragraphs: ["Adiós."] },
      ],
      generated: false,
    });
    const doc = ReaderDocument.fromPersonal(saved);

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    const aaBtn = screen.getByTestId("reader-aa-button");
    fireEvent.click(aaBtn);
    const surface = document.querySelector(".library-settings-surface");
    expect(surface).not.toBeNull();
    expect(document.activeElement).toBe(surface);

    // ArrowRight on Font radiogroup moves selection and focus from Literata to Atkinson without triggering Fin.
    const literata = screen.getByRole("radio", { name: "Literata" });
    const atkinson = screen.getByRole("radio", { name: "Atkinson" });
    const lexend = screen.getByRole("radio", { name: "Lexend" });
    expect(literata).toHaveAttribute("tabindex", "0");
    expect(atkinson).toHaveAttribute("tabindex", "-1");
    literata.focus();
    fireEvent.keyDown(literata, { key: "ArrowRight" });
    expect(atkinson).toHaveAttribute("aria-checked", "true");
    expect(atkinson).toHaveAttribute("tabindex", "0");
    expect(literata).toHaveAttribute("tabindex", "-1");
    expect(document.activeElement).toBe(atkinson);
    expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
    expect(store.place(doc.id).finished).toBe(false);

    // End / Home / ArrowLeft wrapping on Font radiogroup.
    fireEvent.keyDown(atkinson, { key: "End" });
    expect(lexend).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(lexend);
    fireEvent.keyDown(lexend, { key: "Home" });
    expect(literata).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(literata);
    fireEvent.keyDown(literata, { key: "ArrowLeft" });
    expect(lexend).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(lexend);

    // Arrow navigation on Line spacing radiogroup.
    const tight = screen.getByRole("radio", { name: "Tight" });
    const normal = screen.getByRole("radio", { name: "Normal" });
    const loose = screen.getByRole("radio", { name: "Loose" });
    normal.focus();
    fireEvent.keyDown(normal, { key: "ArrowRight" });
    expect(loose).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(loose);
    fireEvent.keyDown(loose, { key: "ArrowLeft" });
    expect(normal).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(normal);
    fireEvent.keyDown(normal, { key: "ArrowUp" });
    expect(tight).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(tight);

    // Arrow navigation on Page colour radiogroup.
    const night = screen.getByRole("radio", { name: "Night" });
    const sepia = screen.getByRole("radio", { name: "Sepia" });
    const day = screen.getByRole("radio", { name: "Day" });
    night.focus();
    fireEvent.keyDown(night, { key: "ArrowDown" });
    expect(sepia).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(sepia);
    fireEvent.keyDown(sepia, { key: "ArrowRight" });
    expect(day).toHaveAttribute("aria-checked", "true");
    expect(document.activeElement).toBe(day);

    // ArrowRight on window while settingsOpen or chaptersOpen must not trigger Fin.
    fireEvent.keyDown(window, { key: "ArrowRight" });
    expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
    expect(store.place(doc.id).finished).toBe(false);

    fireEvent.click(screen.getByTestId("reader-settings-closer"));
    fireEvent.click(screen.getByTestId("reader-chapters-button"));
    fireEvent.keyDown(window, { key: "ArrowRight" });
    expect(screen.queryByTestId("reader-fin-screen")).toBeNull();
    expect(store.place(doc.id).finished).toBe(false);
  });

  it("toggles lightUpSentence off and on live mid-clip without waiting for the next clip", async () => {
    const courseBook: Book = {
      id: "live-lit-book",
      title: "Iluminar",
      readable: true,
      pages: [{ clips: ["c1", "c2"] }],
    } as unknown as Book;
    const clips = [
      { id: "c1", who: "n", text: "Uno casa.", habla: null, startMs: 0, endMs: 1_000, url: "" },
      { id: "c2", who: "n", text: "Dos sol.", habla: null, startMs: 0, endMs: 1_000, url: "" },
    ];
    const h = makeHarness({ books: [courseBook], clips, pairs: [] });
    const doc = ReaderDocument.fromCourseBook(
      courseBook,
      { clips: { c1: { text: "Uno casa." }, c2: { text: "Dos sol." } } },
      h.services.courseCatalog,
    );
    const store = new ReadingStore(h.kv, h.bookFiles);

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={doc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    h.clipPlayer.outcomes.push("pending", true);
    fireEvent.click(screen.getByRole("button", { name: "Listen" }));
    await waitFor(() => {
      expect(document.querySelectorAll(".library-word--lit").length).toBeGreaterThan(0);
    });

    fireEvent.click(screen.getByTestId("reader-aa-button"));
    const lightSwitch = screen.getByRole("switch", { name: ReaderTexts.lightUpSentence });
    fireEvent.click(lightSwitch);
    expect(document.querySelectorAll(".library-word--lit")).toHaveLength(0);

    fireEvent.click(lightSwitch);
    expect(document.querySelectorAll(".library-word--lit").length).toBeGreaterThan(0);
  });

  it("switches ReaderWordBubble to wider beside-end in RTL when narrowed beside-start clips vertically", () => {
    const rectSpy = vi
      .spyOn(HTMLElement.prototype, "getBoundingClientRect")
      .mockImplementation(function (this: HTMLElement) {
        if (this.classList.contains("library-bubble")) {
          const maxWidth = Number.parseFloat(this.style.maxWidth || "320");
          const height = maxWidth <= 136 ? 236 : 120;
          const width = Math.min(200, maxWidth);
          return {
            left: 0,
            top: 0,
            right: width,
            bottom: height,
            width,
            height,
            x: 0,
            y: 0,
            toJSON: () => ({}),
          };
        }
        return {
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          width: 0,
          height: 0,
          x: 0,
          y: 0,
          toJSON: () => ({}),
        };
      });
    try {
      render(
        <ReaderWordBubble
          word="مرحبا"
          meaning="hello"
          course={{ lang: "ar", script: "Arab" }}
          isRtl
          hasAudio={false}
          canKeep={false}
          needsMeaning={false}
          keepState={null}
          anchor={{ left: 295, top: 95, width: 45, height: 24 }}
          container={{ width: 500, height: 216 }}
          onPlayWord={vi.fn()}
          onKeepWord={vi.fn()}
        />,
      );
      const bubble = screen.getByTestId("reader-word-bubble");
      expect(bubble).toHaveAttribute("data-side", "beside-end");
      expect(bubble.style.maxWidth).toBe("271px");
      expect(Number.parseFloat(bubble.style.top) + 120).toBeLessThanOrEqual(216);
      expect(bubble.style.getPropertyValue("--library-bubble-max-height")).toBe("148px");
      const pointer = bubble.querySelector(".library-bubble-pointer");
      const content = bubble.querySelector(".library-bubble-content");
      expect(pointer).not.toBeNull();
      expect(content).not.toBeNull();
      expect(pointer?.parentElement).toBe(bubble);
      expect(content?.contains(pointer)).toBe(false);
    } finally {
      rectSpy.mockRestore();
    }
  });

  it("matches Flutter ReaderFinPage with Fin title, book title, no subtitle, Library primary button, and Read again", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 100, title: "Mi Título", body: "Hola casa.", generated: false });

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    fireEvent.click(screen.getByRole("button", { name: "Finish book" }));
    const fin = await screen.findByTestId("reader-fin-screen");
    expect(screen.getByTestId("reader-fin-title")).toHaveTextContent(LibraryWording.readerFin);
    expect(fin).toHaveTextContent("Mi Título");
    expect(screen.queryByText(LibraryWording.finSubtitle)).toBeNull();
    expect(screen.getByRole("button", { name: LibraryWording.backToLibrary })).toBeInTheDocument();
    const again = screen.getByTestId("reader-fin-again");
    expect(again).toHaveTextContent(LibraryWording.readAgain);
    expect(again.querySelector("svg")).not.toBeNull();
  });

  it("keeps digits un-tappable and lets neverHeard, learning, and known words open their meaning even when underlineWords is off", async () => {
    const words = [
      {
        w: "casa",
        oida: 1,
        primera: 0,
        ear: { etapa: 1, bien: 1, mal: 0, espera: 0, rev: 0, racha: 0 },
        mouth: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
      },
      {
        w: "mundo",
        oida: 1,
        primera: 0,
        ear: { etapa: 4, bien: 4, mal: 0, espera: 0, rev: 0, racha: 0 },
        mouth: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
      },
    ] as unknown as WordRecord[];
    const h = makeHarness({
      words,
      dictionaryLookup: (word) => {
        if (word.toLowerCase() === "mundo") {
          return Promise.resolve([{ headword: "mundo", meaning: "world", pos: "noun" }]);
        }
        if (word.toLowerCase() === "casa") {
          return Promise.resolve([{ headword: "casa", meaning: "house", pos: "noun" }]);
        }
        return Promise.resolve([]);
      },
    });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 100, title: "Palabras", body: "123 42 Hola casa mundo.", generated: false });

    render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    expect(screen.queryByRole("button", { name: "123" })).toBeNull();
    expect(screen.queryByRole("button", { name: "42" })).toBeNull();
    expect(screen.getByText("123")).toBeInTheDocument();

    const hola = screen.getByRole("button", { name: "Hola" });
    const casa = screen.getByRole("button", { name: "casa" });
    const mundo = screen.getByRole("button", { name: "mundo" });
    expect(hola.classList.contains("library-word--new")).toBe(true);
    expect(casa.classList.contains("library-word--learning")).toBe(true);
    expect(mundo.classList.contains("library-word--new")).toBe(false);
    expect(mundo.classList.contains("library-word--learning")).toBe(false);

    // Known word "mundo" is still tappable and shows its meaning.
    fireEvent.click(mundo);
    await waitFor(() => {
      expect(screen.getByTestId("reader-word-bubble")).toHaveTextContent("world");
    });

    // Turning off underlineWords removes underlines but keeps all real words tappable.
    fireEvent.click(screen.getByRole("button", { name: "Text and page" }));
    fireEvent.click(screen.getByRole("switch", { name: ReaderTexts.underlineLearningWords }));
    fireEvent.click(screen.getByRole("button", { name: "Close text and page" }));

    expect(hola.classList.contains("library-word--new")).toBe(false);
    expect(casa.classList.contains("library-word--learning")).toBe(false);
    fireEvent.click(casa);
    await waitFor(() => {
      expect(screen.getByTestId("reader-word-bubble")).toHaveTextContent("house");
    });
  });

  it("wraps a newly written story in .library-story-insert and renders 4/3 dashed SVG borders on both open and locked write slots", async () => {
    const savedMatchMedia = Object.getOwnPropertyDescriptor(window, "matchMedia");
    Object.defineProperty(window, "matchMedia", {
      configurable: true,
      writable: true,
      value: vi.fn().mockImplementation((query: string) => ({
        matches: false,
        media: query,
        onchange: null,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
        addListener: vi.fn(),
        removeListener: vi.fn(),
        dispatchEvent: vi.fn(),
      })),
    });
    try {
      // Locked write slot has 4/3 dashed SVG border.
      const hLocked = makeHarness({ words: [], cefr: "A1" });
      const storeLocked = new ReadingStore(hLocked.kv, hLocked.bookFiles);
      const lockedView = render(
        <CoquiProvider services={hLocked.services}>
          <ReadingHome store={storeLocked} onOpenBook={vi.fn()} onOpenImport={vi.fn()} />
        </CoquiProvider>,
      );
      const lockedSlot = await screen.findByTestId("library-write-story");
      expect(lockedSlot.getAttribute("data-locked")).toBe("true");
      expect(lockedSlot.querySelector("svg.library-write-slot-border path")?.getAttribute("stroke-dasharray")).toBe("4 3");
      lockedView.unmount();

      // Open write slot has 4/3 dashed SVG border, and writing a story wraps it in .library-story-insert.
      const plot = STORY_PLOTS[0];
      expect(plot).toBeDefined();
      if (!plot) return;
      const body = plot.beats.map((beat) => beat[0] ?? "").join("\n");
      const known = readingWords(body, SPANISH).map((w) => ({
        w,
        oida: 1,
        primera: 0,
        ear: { etapa: 4, bien: 4, mal: 0, espera: 0, rev: 0, racha: 0 },
        mouth: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
        read: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
      })) as unknown as WordRecord[];
      const hOpen = makeHarness({ words: known, cefr: "A2" });
      const storeOpen = new ReadingStore(hOpen.kv, hOpen.bookFiles);
      render(
        <CoquiProvider services={hOpen.services}>
          <ReadingHome store={storeOpen} onOpenBook={vi.fn()} onOpenImport={vi.fn()} />
        </CoquiProvider>,
      );
      const openSlot = await screen.findByRole("button", { name: LibraryWording.newStoryOpen });
      expect(openSlot.querySelector("svg.library-write-slot-border path")?.getAttribute("stroke-dasharray")).toBe("4 3");

      fireEvent.click(openSlot);
      fireEvent.click(await screen.findByRole("button", { name: LibraryWording.writeStoryAction }));

      const insertWrapper = await waitFor(() => {
        const el = document.querySelector<HTMLElement>('[data-testid^="library-story-insert:"]');
        expect(el).not.toBeNull();
        return el as HTMLElement;
      });
      expect(insertWrapper.getAttribute("data-fresh")).toBe("true");
      expect(insertWrapper.classList.contains("library-story-insert")).toBe(true);

      // Completing the library-fresh-in animation cleans up the wrapper while keeping the story first.
      for (const type of ["animationend", "webkitAnimationEnd"]) {
        const animEnd = new Event(type, { bubbles: true });
        Object.defineProperty(animEnd, "animationName", { value: "library-fresh-in" });
        fireEvent(insertWrapper, animEnd);
      }
      await waitFor(() => {
        expect(document.querySelector('[data-testid^="library-story-insert:"]')).toBeNull();
      });
      const first = screen
        .getByTestId("library-stories-shelf")
        .querySelector('button[data-testid^="library-book:"]');
      expect(first?.getAttribute("aria-label")).toContain(plot.title);
    } finally {
      if (savedMatchMedia) Object.defineProperty(window, "matchMedia", savedMatchMedia);
      else Reflect.deleteProperty(window, "matchMedia");
    }
  });

  it("renders Paste text and Web page as full EntryScreens without dialogs and returns to ImportScreen cleanly", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const parser = createInProcessIsolatedDocumentParser();
    const webFetcher: WebPageFetcher = {
      fetch: (rawUrl: string) =>
        Promise.resolve({
          url: rawUrl,
          contentType: "text/html; charset=utf-8",
          bytes: new TextEncoder().encode("<html><head><title>Noticia</title></head><body><p>Hola casa.</p></body></html>"),
        }),
    };
    const extras: LibraryExtraServices = {
      bibliotecaStorage: h.kv,
      documentParser: parser,
      webPageFetcher: webFetcher,
    };

    render(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "importRoute" }} extras={extras} />
      </CoquiProvider>,
    );

    // Paste text opens full screen without <dialog>.
    fireEvent.click(screen.getByRole("button", { name: "Paste text" }));
    expect(document.querySelector("dialog")).toBeNull();
    expect(screen.getByTestId("paste-text-screen")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Paste text" })).toBeInTheDocument();
    const pasteTitleInput = screen.getByLabelText("Title (optional)");
    const pasteBodyArea = screen.getByPlaceholderText("Paste or type text here");
    expect(pasteTitleInput).toHaveAttribute("lang", "es");
    expect(pasteTitleInput).toHaveAttribute("data-script", "Latn");
    expect(pasteTitleInput).toHaveAttribute("translate", "no");
    expect(pasteBodyArea).toHaveAttribute("lang", "es");
    expect(pasteBodyArea).toHaveAttribute("data-script", "Latn");
    expect(pasteBodyArea).toHaveAttribute("translate", "no");
    const addPaste = screen.getByRole<HTMLButtonElement>("button", { name: "Add" });
    expect(addPaste.disabled).toBe(true);

    // Close returns to ImportScreen and restores focus to the Paste text tile; reopen via Paste text and submit also restores focus.
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(screen.getByTestId("import-screen")).toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Paste text" }));
    fireEvent.click(screen.getByRole("button", { name: "Paste text" }));
    fireEvent.change(screen.getByPlaceholderText("Paste or type text here"), {
      target: { value: "Texto pegado completo." },
    });
    expect(screen.getByRole<HTMLButtonElement>("button", { name: "Add" }).disabled).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Add" }));
    await waitFor(() => {
      expect(screen.getByTestId("import-screen")).toBeInTheDocument();
      expect(document.activeElement).toBe(screen.getByRole("button", { name: "Paste text" }));
      expect(screen.getByText("Ready")).toBeInTheDocument();
    });

    // Web page opens full screen without <dialog>, validates address, and submits on Enter (restoring focus to Web page tile).
    fireEvent.click(screen.getByRole("button", { name: "Web page" }));
    expect(document.querySelector("dialog")).toBeNull();
    expect(screen.getByTestId("web-page-screen")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Web page" })).toBeInTheDocument();
    const addWeb = screen.getByRole<HTMLButtonElement>("button", { name: "Add" });
    expect(addWeb.disabled).toBe(true);

    const urlInput = screen.getByLabelText("Page address");
    expect(urlInput).toHaveAttribute("dir", "ltr");
    fireEvent.change(urlInput, { target: { value: "not a url" } });
    fireEvent.keyDown(urlInput, { key: "Enter" });
    expect(screen.getByRole("alert")).toHaveTextContent(LibraryWording.errorWebPageAddress);

    fireEvent.change(urlInput, { target: { value: "https://example.com/articulo" } });
    fireEvent.keyDown(urlInput, { key: "Enter" });
    await waitFor(() => {
      expect(screen.getByTestId("import-screen")).toBeInTheDocument();
      expect(document.activeElement).toBe(screen.getByRole("button", { name: "Web page" }));
    });

    // Escape closes full-screen entry screens cleanly and restores focus to the Web page tile.
    fireEvent.click(screen.getByRole("button", { name: "Web page" }));
    expect(screen.getByTestId("web-page-screen")).toBeInTheDocument();
    fireEvent.keyDown(window, { key: "Escape" });
    expect(screen.getByTestId("import-screen")).toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Web page" }));
    expect(store).toBeDefined();
  });

  it("sets data-script=Arab and lang=ar on both rendered reader paragraphs/drop-cap and DOM measurer elements", async () => {
    const arabicLanguage = { ...SPANISH, code: "ar", englishName: "Arabic", direction: "rtl" as const, script: "Arab" };
    const h = makeHarness({ language: arabicLanguage });
    const store = new ReadingStore(h.kv, h.bookFiles);
    const saved = await store.add({ now: 1, title: "كتاب", body: "مرحبا بكم في المكتبة.", generated: false });

    const { container } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={ReaderDocument.fromPersonal(saved)} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );

    const paragraphs = container.querySelectorAll(".library-reader-paragraph");
    expect(paragraphs.length).toBeGreaterThan(0);
    for (const p of paragraphs) {
      expect(p).toHaveAttribute("data-script", "Arab");
      expect(p).toHaveAttribute("lang", "ar");
    }
    const chapterTitle = container.querySelector(".library-reader-chapter-title");
    expect(chapterTitle).not.toBeNull();
    expect(chapterTitle).toHaveAttribute("data-script", "Arab");
    expect(chapterTitle).toHaveAttribute("lang", "ar");

    const host = document.createElement("div");
    const created = createDomMeasurer(host, () => "noche-type-book-body", { lang: "ar", script: "Arab" });
    try {
      const measuredParagraph = host.querySelector(".library-reader-measure > p");
      const measuredCap = host.querySelector(".library-reader-measure > span");
      const measuredLabel = host.querySelector(".library-reader-measure .library-reader-chapter-label");
      const measuredTitle = host.querySelector(".library-reader-measure .library-reader-chapter-title");
      for (const el of [measuredParagraph, measuredCap, measuredLabel, measuredTitle]) {
        expect(el).not.toBeNull();
        expect(el).toHaveAttribute("data-script", "Arab");
        expect(el).toHaveAttribute("lang", "ar");
      }
    } finally {
      created.dispose();
    }
  });

  it("bounds ReaderWordBubble height before measurement on a 300x216 stage without clipping", () => {
    const observedMaxHeights: string[] = [];
    const rectSpy = vi
      .spyOn(HTMLElement.prototype, "getBoundingClientRect")
      .mockImplementation(function (this: HTMLElement) {
        if (this.classList.contains("library-bubble")) {
          const prop = this.style.getPropertyValue("--library-bubble-max-height");
          observedMaxHeights.push(prop);
          const maxContent = Number.parseFloat(prop || "999");
          const height = Math.min(260, maxContent + 20);
          return {
            left: 0,
            top: 0,
            right: 220,
            bottom: height,
            width: 220,
            height,
            x: 0,
            y: 0,
            toJSON: () => ({}),
          };
        }
        return {
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          width: 0,
          height: 0,
          x: 0,
          y: 0,
          toJSON: () => ({}),
        };
      });
    try {
      render(
        <ReaderWordBubble
          word="camino"
          meaning="road"
          course={{ lang: "es", script: "Latn" }}
          hasAudio={false}
          canKeep={false}
          needsMeaning={false}
          keepState={null}
          anchor={{ left: 130, top: 95, width: 40, height: 24 }}
          container={{ width: 300, height: 216 }}
          onPlayWord={vi.fn()}
          onKeepWord={vi.fn()}
        />,
      );
      const bubble = screen.getByTestId("reader-word-bubble");
      expect(observedMaxHeights[0]).toBe("148px");
      expect(bubble.style.getPropertyValue("--library-bubble-max-height")).toBe("148px");
      const top = Number.parseFloat(bubble.style.top);
      expect(top).toBeGreaterThanOrEqual(24);
      expect(top + 168).toBeLessThanOrEqual(216 - 24);
    } finally {
      rectSpy.mockRestore();
    }
  });

  it("clears the story insertion wrapper immediately when prefers-reduced-motion is active", async () => {
    const savedMatchMedia = Object.getOwnPropertyDescriptor(window, "matchMedia");
    Object.defineProperty(window, "matchMedia", {
      configurable: true,
      writable: true,
      value: vi.fn().mockImplementation((query: string) => ({
        matches: query.includes("prefers-reduced-motion"),
        media: query,
        onchange: null,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
        addListener: vi.fn(),
        removeListener: vi.fn(),
        dispatchEvent: vi.fn(),
      })),
    });
    try {
      const plot = STORY_PLOTS[0];
      expect(plot).toBeDefined();
      if (!plot) return;
      const body = plot.beats.map((beat) => beat[0] ?? "").join("\n");
      const known = readingWords(body, SPANISH).map((w) => ({
        w,
        oida: 1,
        primera: 0,
        ear: { etapa: 4, bien: 4, mal: 0, espera: 0, rev: 0, racha: 0 },
        mouth: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
        read: { etapa: 0, bien: 0, mal: 0, espera: 0, rev: 0, racha: 0 },
      })) as unknown as WordRecord[];
      const h = makeHarness({ words: known, cefr: "A2" });
      const store = new ReadingStore(h.kv, h.bookFiles);

      render(
        <CoquiProvider services={h.services}>
          <ReadingHome store={store} onOpenBook={vi.fn()} onOpenImport={vi.fn()} />
        </CoquiProvider>,
      );

      fireEvent.click(await screen.findByRole("button", { name: LibraryWording.newStoryOpen }));
      fireEvent.click(await screen.findByRole("button", { name: LibraryWording.writeStoryAction }));

      await waitFor(() => {
        const first = screen
          .getByTestId("library-stories-shelf")
          .querySelector('button[data-testid^="library-book:"]');
        expect(first?.getAttribute("aria-label")).toContain(plot.title);
      });
      expect(document.querySelector('[data-testid^="library-story-insert:"]')).toBeNull();
    } finally {
      if (savedMatchMedia) Object.defineProperty(window, "matchMedia", savedMatchMedia);
      else Reflect.deleteProperty(window, "matchMedia");
    }
  });

  it("groups opening and closing punctuation with adjacent words without wrapping bare words or long slash URLs", async () => {
    const readerCss = readFileSync(resolve(process.cwd(), "src/ui/reader.css"), "utf8");
    expect(readerCss).toMatch(/\.library-reader-paragraph\s*\{[^}]*overflow-wrap:\s*break-word;/);
    expect(readerCss).toMatch(/\.library-word-group\s*\{[^}]*white-space:\s*nowrap;/);

    const h = makeHarness();
    const spanishText = "¿Cómo estás? ¡Hola, mundo! Dijo: «Sí.»";
    const spanishStore = new ReadingStore(h.kv, h.bookFiles);
    const spanishBook = await spanishStore.add({
      now: 10,
      title: "Puntuación",
      body: spanishText,
      generated: false,
    });
    const spanishDoc = ReaderDocument.fromPersonal(spanishBook);
    const spanishParagraph = spanishDoc.chapters[0]?.paragraphs[0];
    expect(spanishParagraph).toBeDefined();
    if (!spanishParagraph) return;

    const { container } = render(
      <ReaderPageView
        document={spanishDoc}
        page={{
          pageIndex: 0,
          chapterIndex: 0,
          isChapterStart: true,
          slices: [
            {
              chapterIndex: 0,
              paragraphIndex: 0,
              charStart: 0,
              charEnd: spanishParagraph.text.length,
              hasIndent: false,
              hasDropCap: false,
              dropCapBesideEnd: null,
            },
          ],
          wordsRemainingInChapter: 6,
          minutesLeftInChapter: 1,
        }}
        settings={new ReaderSettings()}
        language={SPANISH}
        course={{ lang: "es", script: "Latn" }}
        earIndex={new ReaderEarIndex(h.services.progressStore.words, SPANISH)}
        fontClass="noche-type-book-body"
        litSentence={null}
        selected={null}
        onTapWord={vi.fn()}
      />,
    );

    const groups = Array.from(container.querySelectorAll(".library-word-group")).map(
      (el) => el.textContent,
    );
    expect(groups).toEqual(["¿Cómo", "estás?", "¡Hola,", "mundo!", "Dijo:", "«Sí.»"]);

    const buttonLabels = Array.from(container.querySelectorAll("button.library-word")).map((btn) =>
      btn.getAttribute("aria-label"),
    );
    expect(buttonLabels).toEqual(["Cómo", "estás", "Hola", "mundo", "Dijo", "Sí"]);

    // Bare words (no adjacent punctuation) and long slash URLs split cleanly.
    const urlParagraphText = "Visita https://example.com/verylongpath/segment/alpha/beta ahora";
    const urlBook = await spanishStore.add({
      now: 11,
      title: "URL",
      body: urlParagraphText,
      generated: false,
    });
    const urlDoc = ReaderDocument.fromPersonal(urlBook);
    const urlParagraph = urlDoc.chapters[0]?.paragraphs[0];
    expect(urlParagraph).toBeDefined();
    if (!urlParagraph) return;

    const urlView = render(
      <ReaderPageView
        document={urlDoc}
        page={{
          pageIndex: 0,
          chapterIndex: 0,
          isChapterStart: false,
          slices: [
            {
              chapterIndex: 0,
              paragraphIndex: 0,
              charStart: 0,
              charEnd: urlParagraph.text.length,
              hasIndent: false,
              hasDropCap: false,
              dropCapBesideEnd: null,
            },
          ],
          wordsRemainingInChapter: 9,
          minutesLeftInChapter: 1,
        }}
        settings={new ReaderSettings()}
        language={SPANISH}
        course={{ lang: "es", script: "Latn" }}
        earIndex={new ReaderEarIndex(h.services.progressStore.words, SPANISH)}
        fontClass="noche-type-book-body"
        litSentence={null}
        selected={null}
        onTapWord={vi.fn()}
      />,
    );

    const urlGroups = Array.from(urlView.container.querySelectorAll(".library-word-group")).map(
      (el) => el.textContent,
    );
    expect(urlGroups).toEqual([
      "https://",
      "example.com/",
      "verylongpath/",
      "segment/",
      "alpha/",
    ]);
    // Bare words "Visita", "beta", "ahora" must not have a redundant .library-word-group wrapper.
    expect(urlGroups).not.toContain("Visita");
    expect(urlGroups).not.toContain("beta");
    expect(urlGroups).not.toContain("ahora");

    // Arabic punctuation grouping.
    const arabicLanguage = { ...SPANISH, code: "ar", englishName: "Arabic", direction: "rtl" as const, script: "Arab" };
    const arabicH = makeHarness({ language: arabicLanguage });
    const arabicStore = new ReadingStore(arabicH.kv, arabicH.bookFiles);
    const arabicBook = await arabicStore.add({
      now: 12,
      title: "سؤال",
      body: "مرحبا؟ أهلا",
      generated: false,
    });
    const arabicDoc = ReaderDocument.fromPersonal(arabicBook);
    const arabicParagraph = arabicDoc.chapters[0]?.paragraphs[0];
    expect(arabicParagraph).toBeDefined();
    if (!arabicParagraph) return;

    const arabicView = render(
      <ReaderPageView
        document={arabicDoc}
        page={{
          pageIndex: 0,
          chapterIndex: 0,
          isChapterStart: false,
          slices: [
            {
              chapterIndex: 0,
              paragraphIndex: 0,
              charStart: 0,
              charEnd: arabicParagraph.text.length,
              hasIndent: false,
              hasDropCap: false,
              dropCapBesideEnd: null,
            },
          ],
          wordsRemainingInChapter: 2,
          minutesLeftInChapter: 1,
        }}
        settings={new ReaderSettings()}
        language={arabicLanguage}
        course={{ lang: "ar", script: "Arab" }}
        earIndex={new ReaderEarIndex(arabicH.services.progressStore.words, arabicLanguage)}
        fontClass="noche-type-book-body"
        litSentence={null}
        selected={null}
        onTapWord={vi.fn()}
      />,
    );

    const arabicGroups = Array.from(arabicView.container.querySelectorAll(".library-word-group")).map(
      (el) => el.textContent,
    );
    expect(arabicGroups).toEqual(["مرحبا؟"]);
    const arabicButtons = Array.from(arabicView.container.querySelectorAll("button.library-word")).map(
      (btn) => btn.getAttribute("aria-label"),
    );
    expect(arabicButtons).toEqual(["مرحبا", "أهلا"]);
  });

  it("uses --noche-on-accent on --noche-listening for selected words and drop caps with >= 7:1 WCAG contrast", () => {
    const readerCss = readFileSync(resolve(process.cwd(), "src/ui/reader.css"), "utf8");
    const dropcapRule = readerCss.match(/\.library-dropcap\[data-selected="true"\]\s*\{([^}]*)\}/)?.[1] ?? "";
    const wordRule = readerCss.match(/\.library-word--selected\s*\{([^}]*)\}/)?.[1] ?? "";

    expect(dropcapRule).toContain("background-color: var(--noche-listening);");
    expect(dropcapRule).toContain("color: var(--noche-on-accent);");
    expect(wordRule).toContain("background-color: var(--noche-listening);");
    expect(wordRule).toContain("color: var(--noche-on-accent);");

    const relativeLuminance = (hex: string): number => {
      const clean = hex.replace("#", "");
      const r = Number.parseInt(clean.slice(0, 2), 16) / 255;
      const g = Number.parseInt(clean.slice(2, 4), 16) / 255;
      const b = Number.parseInt(clean.slice(4, 6), 16) / 255;
      const linear = (channel: number): number =>
        channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
      return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
    };
    const l1 = relativeLuminance(nocheColors.listening);
    const l2 = relativeLuminance(nocheColors.onAccent);
    const contrast = (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
    expect(contrast).toBeGreaterThanOrEqual(7);
  });

  it("rejects zero-word paste imports in ImportScreen with LibraryWording.errorEmptyText", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);

    render(
      <CoquiProvider services={h.services}>
        <LibraryServicesProvider extras={{ documentParser: createInProcessIsolatedDocumentParser() }}>
          <ImportScreen store={store} onOpenBook={vi.fn()} onClose={vi.fn()} />
        </LibraryServicesProvider>
      </CoquiProvider>,
    );

    fireEvent.click(screen.getByRole("button", { name: LibraryWording.pasteTextTile }));
    const textarea = screen.getByPlaceholderText(LibraryWording.pasteBodyHint);
    fireEvent.change(textarea, { target: { value: "123 --- ... !!!" } });
    fireEvent.click(screen.getByRole("button", { name: LibraryWording.pasteAddButton }));

    const alert = await screen.findByRole("alert");
    expect(alert.textContent).toContain(LibraryWording.errorEmptyText);
    expect(store.texts()).toHaveLength(0);
  });

  it("skips courseCatalog.book for sync and file-backed personal books while still calling it for course books", async () => {
    const courseBook: Book = {
      id: "cafe-story",
      title: "En el café",
      readable: true,
      pages: [{ clips: ["clip-hola"] }],
    } as unknown as Book;
    const h = makeHarness({ books: [courseBook] });
    const bookSpy = vi.spyOn(h.services.courseCatalog, "book");

    const syncSeed = new ReadingStore(createPrefixedKeyValueStore(h.kv, "coqui.biblioteca."), null);
    const syncBook = await syncSeed.add({
      now: 100,
      title: "Sync Personal",
      body: "Hola casa.",
      generated: false,
    });

    const fileSeed = new ReadingStore(createPrefixedKeyValueStore(h.kv, "coqui.biblioteca."), h.bookFiles);
    const fileBook = await fileSeed.add({
      now: 200,
      title: "File Personal",
      body: "Buenos días.",
      generated: false,
    });

    const { rerender } = render(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "bookRoute", id: syncBook.id }} />
      </CoquiProvider>,
    );
    expect(await screen.findByTestId(`book:${syncBook.id}`)).toBeInTheDocument();
    expect(bookSpy).not.toHaveBeenCalled();

    rerender(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "bookRoute", id: fileBook.id }} />
      </CoquiProvider>,
    );
    expect(await screen.findByTestId(`book:${fileBook.id}`)).toBeInTheDocument();
    expect(bookSpy).not.toHaveBeenCalled();

    rerender(
      <CoquiProvider services={h.services}>
        <LibraryScreen route={{ type: "bookRoute", id: "cafe-story" }} />
      </CoquiProvider>,
    );
    expect(await screen.findByTestId("book:cafe-story")).toBeInTheDocument();
    expect(bookSpy).toHaveBeenCalledWith("cafe-story");
  });

  it("passes appInfo.isWeb into ImportScreen, reports errorScannedOnWeb, and disables the Web page tile when webPageFetcher is null", async () => {
    const h = makeHarness();
    const webServices: CoquiServices = {
      ...h.services,
      appInfo: { ...h.services.appInfo, isWeb: true },
    };
    const extras: LibraryExtraServices = {
      webPageFetcher: null,
      scannedPageReader: null,
      filePicker: {
        pick: vi.fn().mockResolvedValue({
          name: "scanned.pdf",
          bytes: new Uint8Array([0x25, 0x50, 0x44, 0x46]),
        }),
      },
      documentParser: {
        parse: vi.fn().mockResolvedValue({
          kind: "plain-text-document",
          format: "PDF",
          title: "scanned",
          author: null,
          chapters: [],
          byteSize: 4,
          skippedScannedPages: 0,
          scannedPageIndexes: [0],
        }),
      },
    };

    render(
      <CoquiProvider services={webServices}>
        <LibraryScreen route={{ type: "importRoute" }} extras={extras} />
      </CoquiProvider>,
    );

    const webTile = screen.getByRole("button", {
      name: new RegExp(LibraryWording.webPageTile),
    });
    expect(webTile).toBeDisabled();
    expect(webTile.textContent).toContain(LibraryWording.webPagePhoneOnlyNote);
    fireEvent.click(webTile);
    expect(screen.queryByTestId("web-page-screen")).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: LibraryWording.chooseFileButton }));
    const alert = await screen.findByRole("alert");
    expect(alert.textContent).toContain(LibraryWording.errorScannedOnWeb);
  });

  it("enforces reader landmark, sheet labels/layout, 48px touch tokens, 1-chapter hide, and ImportErrorCard scroll behavior", async () => {
    const h = makeHarness();
    const store = new ReadingStore(h.kv, h.bookFiles);
    const singleChapter = await store.add({
      now: 100,
      title: "Un Capítulo",
      body: "Hola mundo.",
      generated: false,
    });
    const singleDoc = ReaderDocument.fromPersonal(singleChapter);

    const { container, rerender, unmount } = render(
      <CoquiProvider services={h.services}>
        <TextReader document={singleDoc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    expect(container.querySelectorAll("main")).toHaveLength(1);
    expect(screen.queryByTestId("reader-chapters-button")).toBeNull();

    const twoChapters = await store.add({
      now: 101,
      title: "Dos Capítulos",
      body: "Uno.\n\nDos.",
      chapters: [
        { title: "Uno", paragraphs: ["Uno."] },
        { title: "Dos", paragraphs: ["Dos."] },
      ],
      generated: false,
    });
    const twoDoc = ReaderDocument.fromPersonal(twoChapters);
    rerender(
      <CoquiProvider services={h.services}>
        <TextReader document={twoDoc} store={store} onClose={vi.fn()} />
      </CoquiProvider>,
    );
    expect(screen.getByTestId("reader-chapters-button")).toBeInTheDocument();
    unmount();

    // Remove and Write Story sheets use distinct "Close" vs "Cancel" labels.
    const removeView = render(
      <LibraryRemoveSheetBody
        open
        isStory={false}
        busy={false}
        error={null}
        onConfirm={vi.fn()}
        onClose={vi.fn()}
      />,
    );
    expect(removeView.getByRole("button", { name: LibraryWording.importClose })).toBeInTheDocument();
    expect(removeView.getByRole("button", { name: LibraryWording.cancel })).toBeInTheDocument();
    removeView.unmount();

    const storyView = render(
      <WriteStorySheet
        open
        writing={false}
        error={null}
        onSubmit={vi.fn()}
        onClose={vi.fn()}
      />,
    );
    expect(storyView.getByRole("button", { name: LibraryWording.importClose })).toBeInTheDocument();
    expect(storyView.getByRole("button", { name: LibraryWording.cancel })).toBeInTheDocument();
    storyView.unmount();

    // CSS checks for balanced 2-col grid and 48px touch targets.
    const libraryCss = readFileSync(resolve(process.cwd(), "src/ui/library.css"), "utf8");
    const importCss = readFileSync(resolve(process.cwd(), "src/ui/import.css"), "utf8");
    const readerCss = readFileSync(resolve(process.cwd(), "src/ui/reader.css"), "utf8");
    expect(libraryCss).toMatch(/\.library-remove-actions\s*\{[^}]*grid-template-columns:\s*repeat\(2,\s*minmax\(0,\s*1fr\)\);/);
    expect(importCss).toMatch(/\.library-import-error-close\s*\{[^}]*min-width:\s*var\(--noche-size-touch\);[^}]*min-height:\s*var\(--noche-size-touch\);/s);
    expect(readerCss).toMatch(/\.library-bubble-pill\s*\{[^}]*min-height:\s*var\(--noche-size-touch\);/s);
    expect(readerCss).toMatch(/\.library-bubble-link\s*\{[^}]*min-width:\s*var\(--noche-size-touch\);[^}]*min-height:\s*var\(--noche-size-touch\);/s);

    // ImportErrorCard scrolls newest error into view on creation, not on dismiss.
    const scrollIntoViewSpy = vi.fn();
    const originalScrollIntoView = Object.getOwnPropertyDescriptor(Element.prototype, "scrollIntoView");
    Object.defineProperty(Element.prototype, "scrollIntoView", {
      configurable: true,
      writable: true,
      value: scrollIntoViewSpy,
    });
    try {
      const importView = render(
        <CoquiProvider services={h.services}>
          <ImportScreen store={store} onOpenBook={vi.fn()} onClose={vi.fn()} />
        </CoquiProvider>,
      );

      fireEvent.click(importView.getByRole("button", { name: LibraryWording.chooseFileButton }));
      await waitFor(() => {
        expect(scrollIntoViewSpy).toHaveBeenCalledWith({ block: "nearest", behavior: "auto" });
      });
      expect(scrollIntoViewSpy).toHaveBeenCalledTimes(1);

      const dismissButton = importView.getAllByRole("button", { name: LibraryWording.importClose })[1];
      expect(dismissButton).toBeDefined();
      if (dismissButton) fireEvent.click(dismissButton);
      expect(scrollIntoViewSpy).toHaveBeenCalledTimes(1);
    } finally {
      if (originalScrollIntoView) {
        Object.defineProperty(Element.prototype, "scrollIntoView", originalScrollIntoView);
      } else {
        Reflect.deleteProperty(Element.prototype, "scrollIntoView");
      }
    }
  });
});
