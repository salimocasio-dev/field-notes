import { type ReactElement, useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  addAddedWord,
  courseLanguage,
  makeAddedWord,
  supportsAddedWords,
  type Book,
  type Language,
} from "@coqui/contracts";
import { type CourseLanguage, NochePill, NocheScreen, typeClass, useReducedMotion } from "@coqui/ui";
import {
  ReadingVocabulary,
  keepReadingBook,
  type ReadingPlace,
  type ReadingStore,
  type ReadingText,
  makeReadingPlace,
  readingProgress,
  sortShelfByRecent,
} from "../reading.ts";
import { useLibraryServices } from "../services.ts";
import { StoryGenerator } from "../story-generator.ts";
import { LibraryVideoShelfData } from "../video-shelf.ts";
import { LibraryWording } from "../wording.ts";
import { LibraryRemoveSheetBody, WriteStorySheet } from "./LibraryShelfWidgets.tsx";
import { BooksShelf, ContinueReading, type ShelfBook, StoriesShelf } from "./LibraryShelves.tsx";
import { LibraryVideosShelf } from "./LibraryVideosShelf.tsx";
import "./library.css";

export interface ReadingHomeProps {
  readonly store: ReadingStore;
  readonly onOpenBook: (bookId: string) => void;
  readonly onOpenImport: () => void;
}

/**
 * The text of a course book the way `ReaderDocument.fromCourseBook` reads it: one paragraph per
 * page, made of that page's story clip texts. A clip id is never body text.
 */
function courseBookBody(book: Book, story: Readonly<Record<string, unknown>>): string {
  const clips = story["clips"];
  if (clips === null || typeof clips !== "object" || Array.isArray(clips)) return "";
  const byId = clips as Record<string, unknown>;
  const paragraphs: string[] = [];
  for (const page of book.pages) {
    const sentences: string[] = [];
    for (const clipId of page.clips) {
      const entry = byId[clipId];
      if (entry !== null && typeof entry === "object" && !Array.isArray(entry)) {
        const text = (entry as Record<string, unknown>)["text"];
        if (typeof text === "string" && text.trim().length > 0) sentences.push(text.trim());
      }
    }
    if (sentences.length > 0) paragraphs.push(sentences.join(" "));
  }
  return paragraphs.join("\n");
}

interface CourseShelfBook {
  readonly book: Book;
  readonly body: string;
}

export function ReadingHome({
  store,
  onOpenBook,
  onOpenImport,
}: ReadingHomeProps): ReactElement {
  const {
    courseCatalog,
    language: langObj,
    progressStore,
    appNavigator,
    clock,
    rng,
    wordDictionary,
    videoShelf,
  } = useLibraryServices();
  const course = courseLanguage(courseCatalog);
  const uiCourse = useMemo<CourseLanguage>(
    () => ({ lang: course.code, script: course.script }),
    [course.code, course.script],
  );

  const [storeVersion, setStoreVersion] = useState(0);
  const [savedTexts, setSavedTexts] = useState<readonly ReadingText[]>([]);
  const [courseBooks, setCourseBooks] = useState<readonly CourseShelfBook[]>([]);
  const [booksLoading, setBooksLoading] = useState(true);
  const [writeOpen, setWriteOpen] = useState(false);
  const [writingStory, setWritingStory] = useState(false);
  const [writeError, setWriteError] = useState<string | null>(null);
  const [freshStoryId, setFreshStoryId] = useState<string | null>(null);
  const [insertingStoryId, setInsertingStoryId] = useState<string | null>(null);
  const reducedMotion = useReducedMotion();
  const rootRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (reducedMotion && insertingStoryId !== null) {
      setInsertingStoryId(null);
    }
  }, [insertingStoryId, reducedMotion]);

  const [removeTarget, setRemoveTarget] = useState<ReadingText | null>(null);
  const [removing, setRemoving] = useState(false);
  const [removeError, setRemoveError] = useState<string | null>(null);

  const [videosData, setVideosData] = useState<LibraryVideoShelfData | null>(() =>
    videoShelf ? LibraryVideoShelfData.fromContract(videoShelf.shelf) : null,
  );

  useEffect(() => {
    const unsubscribeStore = store.changes.subscribe(() => {
      setStoreVersion((v) => v + 1);
    });
    const unsubscribeProgress = progressStore.changes.subscribe(() => {
      setStoreVersion((v) => v + 1);
    });
    const unsubscribeVideos = videoShelf
      ? videoShelf.changes.subscribe(() => {
          setVideosData(LibraryVideoShelfData.fromContract(videoShelf.shelf));
        })
      : undefined;
    return () => {
      unsubscribeStore();
      unsubscribeProgress();
      unsubscribeVideos?.();
    };
  }, [progressStore, store, videoShelf]);

  useEffect(() => {
    let active = true;
    void store.loadTexts().then((loaded) => {
      if (active) setSavedTexts(loaded);
    });
    return () => {
      active = false;
    };
  }, [store, storeVersion]);

  // The course books that can be read, in place order. A book that cannot be read is not shown.
  useEffect(() => {
    let active = true;
    const seen = new Set<string>();
    const storyIds: string[] = [];
    for (const place of courseCatalog.places) {
      for (const storyId of place.stories) {
        if (!seen.has(storyId)) {
          seen.add(storyId);
          storyIds.push(storyId);
        }
      }
    }
    void Promise.all(
      storyIds.map(async (id): Promise<CourseShelfBook | null> => {
        const book = await courseCatalog.book(id);
        if (book === null || !book.readable) return null;
        const story = await courseCatalog.story(id).catch(() => ({}));
        return { book, body: courseBookBody(book, story) };
      }),
    ).then((loaded) => {
      if (!active) return;
      setCourseBooks(loaded.filter((entry): entry is CourseShelfBook => entry !== null));
      setBooksLoading(false);
    });
    return () => {
      active = false;
    };
  }, [courseCatalog]);

  const placeOf = useCallback(
    (id: string): ReadingPlace => {
      if (storeVersion < 0) return makeReadingPlace();
      return store.place(id);
    },
    [store, storeVersion],
  );

  const placesById = useMemo(() => {
    const map = new Map<string, ReadingPlace>();
    for (const item of savedTexts) {
      map.set(item.id, placeOf(item.id));
    }
    for (const { book } of courseBooks) {
      map.set(book.id, placeOf(book.id));
    }
    return map;
  }, [courseBooks, placeOf, savedTexts]);

  const stories = useMemo(() => {
    const sorted = sortShelfByRecent(
      savedTexts.filter((item) => item.generated),
      (id) => placesById.get(id) ?? makeReadingPlace(),
    );
    if (freshStoryId === null) return sorted;
    const fresh = sorted.find((item) => item.id === freshStoryId);
    return fresh ? [fresh, ...sorted.filter((item) => item !== fresh)] : sorted;
  }, [freshStoryId, placesById, savedTexts]);

  const personalBooks = useMemo(
    () =>
      sortShelfByRecent(
        savedTexts.filter((item) => !item.generated),
        (id) => placesById.get(id) ?? makeReadingPlace(),
      ),
    [placesById, savedTexts],
  );

  const readCourseIds = useMemo(() => {
    const read = new Set<string>();
    if (storeVersion < 0) return read;
    for (const { book } of courseBooks) {
      if (progressStore.hasRead(book.id)) read.add(book.id);
    }
    return read;
  }, [courseBooks, progressStore, storeVersion]);

  const shelfBooks = useMemo<readonly ShelfBook[]>(
    () => [
      ...personalBooks.map((text) => ({
        id: text.id,
        title: text.title,
        removable: text,
        isRead: placesById.get(text.id)?.finished === true,
      })),
      ...courseBooks.map(({ book }) => ({
        id: book.id,
        title: book.title,
        removable: null,
        isRead: readCourseIds.has(book.id) || placesById.get(book.id)?.finished === true,
      })),
    ],
    [courseBooks, personalBooks, placesById, readCourseIds],
  );

  // A course book is a candidate once opened, like any other; its body is its own clip texts.
  const continueText = useMemo((): ReadingText | null => {
    const courseAsReading: ReadingText[] = courseBooks.map(({ book, body }) => ({
      id: book.id,
      title: book.title,
      body,
      generated: false,
    }));
    return keepReadingBook(
      [...savedTexts, ...courseAsReading],
      (id) => placesById.get(id) ?? makeReadingPlace(),
      (id) => readCourseIds.has(id),
    );
  }, [courseBooks, placesById, readCourseIds, savedTexts]);

  const continuePlace = continueText ? (placesById.get(continueText.id) ?? makeReadingPlace()) : null;
  const continueProgress = useMemo(() => {
    if (!continueText || !continuePlace) return null;
    const lang: Language = langObj;
    return readingProgress(continueText, continuePlace, lang);
  }, [continuePlace, continueText, langObj]);

  const vocabulary = useMemo(
    () =>
      storeVersion < 0
        ? new ReadingVocabulary([], langObj)
        : new ReadingVocabulary(progressStore.words, langObj),
    [langObj, progressStore.words, storeVersion],
  );

  const storyGenerator = useMemo(() => new StoryGenerator(), []);
  const previousStoryBodies = useMemo(
    () => new Set(stories.map((s) => s.body)),
    [stories],
  );

  const canWriteStory = useMemo(
    () =>
      storyGenerator.canWrite({
        vocabulary,
        due: progressStore.due("ear", clock.nowMs()),
        previous: previousStoryBodies,
      }),
    [clock, previousStoryBodies, progressStore, storyGenerator, vocabulary],
  );

  // A story just written is first on its shelf, and the shelf is back at its start.
  useEffect(() => {
    if (freshStoryId === null) return;
    const shelf = rootRef.current?.querySelector<HTMLElement>(
      '[data-testid="library-stories-shelf"] .library-shelf-scroll',
    );
    if (shelf) shelf.scrollLeft = 0;
  }, [freshStoryId]);

  const handleCreateStory = useCallback(
    async (rawWords: string): Promise<void> => {
      setWritingStory(true);
      setWriteError(null);
      try {
        const focus = rawWords
          .split(/[,;\n]+/u)
          .map((part) => part.trim())
          .filter((part) => part.length > 0);
        const draft = await storyGenerator.writeStory({
          vocabulary,
          focus,
          due: progressStore.due("ear", clock.nowMs()),
          previous: previousStoryBodies,
          rng,
        });
        if (!draft) {
          setWriteError(
            focus.length > 0
              ? LibraryWording.noStoryMatchFocused
              : LibraryWording.newStoryLocked,
          );
          return;
        }
        const saved = await store.add({
          now: clock.nowMs(),
          title: draft.title,
          body: draft.body,
          generated: true,
          isNew: true,
          format: LibraryWording.formatPasted,
        });
        if (supportsAddedWords(progressStore)) {
          for (const entry of focus) {
            const entries = await wordDictionary.lookup(entry);
            const definition = entries[0]?.meaning ?? "";
            addAddedWord(
              progressStore,
              makeAddedWord({
                word: entry,
                meaning: definition,
                sentence: null,
                source: "text",
                sourceTitle: saved.title,
                addedAt: clock.nowMs(),
              }),
            );
          }
        }
        // Stay on the shelf: the new story is its first.
        setStoreVersion((v) => v + 1);
        setFreshStoryId(saved.id);
        setInsertingStoryId(reducedMotion ? null : saved.id);
        setWriteOpen(false);
      } catch {
        setWriteError(LibraryWording.storyWriteFailed);
      } finally {
        setWritingStory(false);
      }
    },
    [
      clock,
      previousStoryBodies,
      progressStore,
      rng,
      store,
      storyGenerator,
      vocabulary,
      wordDictionary,
    ],
  );

  const handleConfirmRemove = useCallback(async (): Promise<void> => {
    if (!removeTarget) return;
    setRemoving(true);
    setRemoveError(null);
    try {
      await store.remove(removeTarget.id);
      // The store only announces reading places, so the shelves are asked to read again.
      setStoreVersion((v) => v + 1);
      setRemoveTarget(null);
    } catch {
      setRemoveError(LibraryWording.removeFailed);
    } finally {
      setRemoving(false);
    }
  }, [removeTarget, store]);

  const chapters = continueText?.chapters ?? null;
  const chapterCount = chapters !== null && chapters.length > 0 ? chapters.length : 1;
  const chapterNumber =
    chapterCount > 1
      ? Math.max(0, Math.min(continuePlace?.chapterIndex ?? 0, chapterCount - 1)) + 1
      : 1;
  const continueFraction =
    continueProgress === null || continuePlace === null
      ? 0
      : continueProgress.totalPages <= 1
        ? continuePlace.finished
          ? 1
          : continuePlace.openedAt > 0
            ? 0.5
            : 0
        : (continueProgress.page - 1) / continueProgress.totalPages;

  return (
    <NocheScreen>
      <div ref={rootRef} className="library-home library-root" data-testid="library-home">
        <header className="library-header">
          <div className="library-header-text">
            <span className={`library-header-eyebrow ${typeClass("label")}`}>
              {langObj.englishName}
            </span>
            <h1 className={`library-header-title ${typeClass("pageTitle")}`}>
              {LibraryWording.libraryTitle}
            </h1>
          </div>
          <NochePill label={LibraryWording.addYourOwnPill} onPress={onOpenImport} />
        </header>

        {continueText && continueProgress ? (
          <ContinueReading
            bookId={continueText.id}
            title={continueText.title}
            course={uiCourse}
            chapter={chapterNumber}
            chapterCount={chapterCount}
            progress={continueProgress}
            fraction={continueFraction}
            onOpen={() => {
              onOpenBook(continueText.id);
            }}
          />
        ) : null}

        <StoriesShelf
          hasKeepBook={continueText !== null}
          canWrite={canWriteStory}
          stories={stories}
          course={uiCourse}
          placesById={placesById}
          freshStoryId={reducedMotion ? null : insertingStoryId}
          onFreshStoryDone={() => {
            setInsertingStoryId(null);
          }}
          onOpenWrite={() => {
            setWriteError(null);
            setWriteOpen(true);
          }}
          onOpenBook={onOpenBook}
          onRequestRemove={(story) => {
            setRemoveError(null);
            setRemoveTarget(story);
          }}
        />

        <BooksShelf
          books={shelfBooks}
          loading={booksLoading}
          course={uiCourse}
          onOpenBook={onOpenBook}
          onRequestRemove={(book) => {
            setRemoveError(null);
            setRemoveTarget(book);
          }}
        />

        <LibraryVideosShelf
          videos={videosData}
          course={uiCourse}
          onOpenVideos={() => {
            appNavigator.go({ type: "videosRoute" });
          }}
          onOpenVideo={(card) => {
            appNavigator.go(card.route);
          }}
        />

        <WriteStorySheet
          open={writeOpen}
          writing={writingStory}
          error={writeError}
          onSubmit={(words) => {
            void handleCreateStory(words);
          }}
          onClose={() => {
            if (!writingStory) setWriteOpen(false);
          }}
        />

        <LibraryRemoveSheetBody
          open={removeTarget !== null}
          isStory={removeTarget?.generated === true}
          busy={removing}
          error={removeError}
          onConfirm={() => {
            void handleConfirmRemove();
          }}
          onClose={() => {
            if (!removing) setRemoveTarget(null);
          }}
        />
      </div>
    </NocheScreen>
  );
}
