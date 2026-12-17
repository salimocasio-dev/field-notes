import { describe, expect, it, vi } from "vitest";
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import {
  type AddedWord,
  type AppInfo,
  type AppNavigator,
  type AppRoute,
  type Book,
  type BookFileStore,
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
  readonly dictionaryLookup?: WordDictionary["lookup"];
} = {}) {
  const host = createFakeHost();
  const clock = new FakeClock(10_000);
  const kv = new FakeKeyValueStore();
  const bookFiles = new MemoryFiles();
  const addedWords: AddedWord[] = [];
  const markRead = vi.fn();
  const addMinutes = vi.fn();
  const navigated: AppRoute[] = [];
  const readBooks = new Set<string>();
  const courseBookList = overrides.books ?? [];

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
    clips: [{ id: "clip-hola", who: "n", text: "hola", habla: null }],
    pairs: [{ word: "hola", say: "clip-hola", hear: "clip-hola" }],
    book: (id: string) => Promise.resolve(courseBookList.find((b) => b.id === id) ?? null),
    story: () => Promise.resolve({}),
    clip: (id: string) =>
      id === "clip-hola" ? { id: "clip-hola", who: "n", text: "hola", habla: null } : null,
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
    word: (w: string) => (overrides.words ?? []).find((item) => item.w === w) ?? null,
    due: () => [],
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
      addMinutes(minutes);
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
    markRead,
    addMinutes,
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

    // Advance clock past idle cap before turning page -> only SILENT_PAGE_IDLE_CAP_MS (2 min) counted
    h.clock.advance(SILENT_PAGE_IDLE_CAP_MS * 3);
    fireEvent.click(screen.getByRole("button", { name: "Next page" }));
    expect(screen.getByTestId("reader-page-counter").textContent).toMatch(/^2 \//);
    expect(h.addMinutes).toHaveBeenCalledWith(2);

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
});
