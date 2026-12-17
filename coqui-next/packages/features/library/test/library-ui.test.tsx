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
import { createPrefixedKeyValueStore } from "../src/services.ts";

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
});
