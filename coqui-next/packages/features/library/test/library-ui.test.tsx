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
import {
  ImportScreen,
  type LibraryExtraServices,
  LibraryScreen,
  ReaderDocument,
  ReadingHome,
  ReadingStore,
  SILENT_PAGE_IDLE_CAP_MS,
  TextReader,
  createInProcessIsolatedDocumentParser,
} from "../src/index.ts";
import type * as DomMeasurerModule from "../src/ui/reader-dom-measurer.ts";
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
    language: SPANISH,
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
    language: SPANISH,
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
    fireEvent.click(screen.getByRole("button", { name: "A+" }));
    fireEvent.click(screen.getAllByRole("button", { name: "Close" })[1] as HTMLElement);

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

    // Change font size step from 4 -> 7 via A+ three times
    fireEvent.click(screen.getByRole("button", { name: "Text and page" }));
    const largerBtn = screen.getByRole("button", { name: "A+" });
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
  });
});
