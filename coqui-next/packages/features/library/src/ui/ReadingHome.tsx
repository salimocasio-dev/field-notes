import { type ReactElement, useCallback, useEffect, useMemo, useState } from "react";
import {
  addAddedWord,
  courseLanguage,
  makeAddedWord,
  supportsAddedWords,
  type Book,
  type Language,
} from "@coqui/contracts";
import {
  CourseText,
  type CourseLanguage,
  NocheIcon,
  NocheNextButton,
  NochePill,
  NocheScreen,
  NocheTextButton,
  typeClass,
} from "@coqui/ui";
import {
  ReadingVocabulary,
  keepReadingBook,
  keepReadingEyebrow,
  type ReadingPlace,
  type ReadingStore,
  type ReadingText,
  makeReadingPlace,
  readingProgress,
  sortShelfByRecent,
} from "../reading.ts";
import { useLibraryServices } from "../services.ts";
import { StoryGenerator } from "../story-generator.ts";
import {
  type LibraryVideoCard,
  LibraryVideoShelfData,
} from "../video-shelf.ts";
import { LibraryWording } from "../wording.ts";
import {
  BookCoverCard,
  LibraryRemoveSheetBody,
  ShelfPlank,
  WriteStorySheet,
} from "./LibraryShelfWidgets.tsx";
import "./library.css";

export interface ReadingHomeProps {
  readonly store: ReadingStore;
  readonly onOpenBook: (bookId: string) => void;
  readonly onOpenImport: () => void;
}

function estimateCourseBookPages(book: Book): number {
  return Math.max(1, book.pages.length);
}

function estimatePersonalPages(text: ReadingText): number {
  if (text.estimatedPages !== undefined && text.estimatedPages !== null && text.estimatedPages > 0) {
    return text.estimatedPages;
  }
  const words = text.body.trim().split(/\s+/u).filter((w) => w.length > 0).length;
  return Math.max(1, Math.ceil(words / 180));
}

function ContinueReadingCard({
  course,
  title,
  eyebrow,
  pageInfo,
  onOpen,
}: {
  readonly course: CourseLanguage;
  readonly title: string;
  readonly eyebrow: string;
  readonly pageInfo: { readonly page: number; readonly totalPages: number; readonly minutesLeft: number };
  readonly onOpen: () => void;
}): ReactElement {
  const ratio =
    pageInfo.totalPages > 0
      ? Math.max(0.05, Math.min(1, pageInfo.page / pageInfo.totalPages))
      : 0.05;
  return (
    <section className="library-continue-card" aria-label={LibraryWording.continueReading}>
      <div className="library-continue-header">
        <div className="library-stack-gap">
          <span className={`library-eyebrow ${typeClass("labelStrong")}`}>{eyebrow}</span>
          <CourseText course={course} type="cardTitle" as="h2">
            {title}
          </CourseText>
        </div>
        <NocheNextButton
          label={LibraryWording.continueReading}
          small
          onPress={onOpen}
        />
      </div>
      <div className="library-progress-track" aria-hidden="true">
        <div
          className="library-progress-fill"
          style={{ width: `${String(Math.round(ratio * 100))}%` }}
        />
      </div>
      <span className={`library-muted-note ${typeClass("label")}`}>
        {LibraryWording.keepReadingPageProgress(pageInfo)}
      </span>
    </section>
  );
}

function EmptyLibraryCard({ onAdd }: { readonly onAdd: () => void }): ReactElement {
  return (
    <section className="library-empty-card">
      <h2 className={typeClass("cardTitle")}>{LibraryWording.emptyLibraryTitle}</h2>
      <p className={`library-muted-note ${typeClass("bodySmall")}`}>
        {LibraryWording.emptyLibraryBody}
      </p>
      <div>
        <NocheNextButton label={LibraryWording.addYourOwnPill} small onPress={onAdd} />
      </div>
    </section>
  );
}

function BooksShelfSection({
  title,
  course,
  personalBooks,
  courseBooks,
  placesById,
  readCourseIds,
  unlockedCourseIds,
  onOpenBook,
  onRequestRemove,
}: {
  readonly title: string;
  readonly course: CourseLanguage;
  readonly personalBooks: readonly ReadingText[];
  readonly courseBooks: readonly Book[];
  readonly placesById: ReadonlyMap<string, ReadingPlace>;
  readonly readCourseIds: ReadonlySet<string>;
  readonly unlockedCourseIds: ReadonlySet<string>;
  readonly onOpenBook: (id: string) => void;
  readonly onRequestRemove: (book: ReadingText) => void;
}): ReactElement {
  return (
    <section className="library-shelf" aria-label={title}>
      <div className="library-shelf-header">
        <h2 className={typeClass("cardTitle")}>{title}</h2>
      </div>
      {personalBooks.length === 0 && courseBooks.length === 0 ? (
        <p className={`library-muted-note ${typeClass("bodySmall")}`}>
          {LibraryWording.emptyShelfBooks}
        </p>
      ) : (
        <div className="library-shelf-row">
          {personalBooks.map((text) => {
            const place = placesById.get(text.id);
            const isRead = place?.finished === true;
            const pages = estimatePersonalPages(text);
            return (
              <BookCoverCard
                key={text.id}
                id={text.id}
                title={text.title}
                course={course}
                subtitle={LibraryWording.pageCountLabel(pages)}
                read={isRead}
                isNew={text.isNew === true}
                onOpen={() => {
                  onOpenBook(text.id);
                }}
                onRequestRemove={() => {
                  onRequestRemove(text);
                }}
              />
            );
          })}

          {courseBooks.map((book) => {
            const place = placesById.get(book.id);
            const isRead = readCourseIds.has(book.id) || place?.finished === true;
            const locked = !unlockedCourseIds.has(book.id);
            const pages = estimateCourseBookPages(book);
            return (
              <BookCoverCard
                key={book.id}
                id={book.id}
                title={book.title}
                course={course}
                subtitle={LibraryWording.pageCountLabel(pages)}
                read={isRead}
                locked={locked}
                onOpen={() => {
                  if (!locked) onOpenBook(book.id);
                }}
              />
            );
          })}
        </div>
      )}
      <ShelfPlank />
    </section>
  );
}

function StoriesShelfSection({
  canWrite,
  stories,
  course,
  placesById,
  onOpenWrite,
  onOpenBook,
  onRequestRemove,
}: {
  readonly canWrite: boolean;
  readonly stories: readonly ReadingText[];
  readonly course: CourseLanguage;
  readonly placesById: ReadonlyMap<string, ReadingPlace>;
  readonly onOpenWrite: () => void;
  readonly onOpenBook: (id: string) => void;
  readonly onRequestRemove: (story: ReadingText) => void;
}): ReactElement {
  return (
    <section className="library-shelf" aria-label={LibraryWording.storiesSection}>
      <div className="library-shelf-header">
        <h2 className={typeClass("cardTitle")}>{LibraryWording.storiesSection}</h2>
      </div>
      <div className="library-shelf-row">
        <div className="library-book-slot">
          <button
            type="button"
            className={`library-book-cover library-book-cover--write ${
              canWrite ? "" : "library-book-cover--locked"
            }`}
            data-testid="library-write-story"
            disabled={!canWrite}
            onClick={onOpenWrite}
          >
            <span className="library-book-badges">
              <NocheIcon icon={canWrite ? "plus" : "lock"} size={18} />
            </span>
            <span className="library-book-meta">
              <span className={typeClass("cardTitle")}>{LibraryWording.writeMyStory}</span>
              <span className={`library-muted-note ${typeClass("label")}`}>
                {canWrite ? LibraryWording.newStoryOpen : LibraryWording.newStoryLocked}
              </span>
            </span>
          </button>
        </div>

        {stories.map((story) => {
          const place = placesById.get(story.id);
          const pages = estimatePersonalPages(story);
          return (
            <BookCoverCard
              key={story.id}
              id={story.id}
              title={story.title}
              course={course}
              subtitle={LibraryWording.pageCountLabel(pages)}
              read={place?.finished === true}
              isNew={story.isNew === true}
              onOpen={() => {
                onOpenBook(story.id);
              }}
              onRequestRemove={() => {
                onRequestRemove(story);
              }}
            />
          );
        })}
      </div>
      <ShelfPlank />
    </section>
  );
}

function VideosShelfSection({
  videos,
  onOpenVideos,
  onOpenVideo,
}: {
  readonly videos: LibraryVideoShelfData | null;
  readonly onOpenVideos: () => void;
  readonly onOpenVideo: (card: LibraryVideoCard) => void;
}): ReactElement {
  const cards = videos?.visibleCards ?? [];
  return (
    <section className="library-shelf" aria-label={LibraryWording.videosSection}>
      <div className="library-shelf-header">
        <h2 className={typeClass("cardTitle")}>{LibraryWording.videosSection}</h2>
        <NocheTextButton
          label={LibraryWording.allVideos}
          onPress={onOpenVideos}
        />
      </div>

      {cards.length > 0 ? (
        <div className="library-shelf-row">
          {cards.map((card) => {
            const thumb = card.thumbnailUrl;
            const meta =
              card.kind === "playlist"
                ? card.suggested
                  ? LibraryWording.suggestedPlaylistMeta({
                      cefrLevel: card.cefrLevel,
                      accent: card.accent,
                    })
                  : LibraryWording.savedPlaylistMeta({
                      watchedCount: card.watchedCount,
                      videoCount: card.videoCount,
                    })
                : LibraryWording.videoMeta({
                    watchedMinutes: card.effectiveWatchedMinutes,
                    totalMinutes: card.effectiveTotalMinutes,
                  });
            return (
              <button
                key={card.id}
                type="button"
                className="library-video-card"
                onClick={() => {
                  onOpenVideo(card);
                }}
              >
                {thumb ? (
                  <img
                    className="library-video-thumb"
                    src={thumb}
                    alt={card.hasTitle ? card.title : LibraryWording.videoThumbnailSemantic}
                    loading="lazy"
                  />
                ) : null}
                <span className={typeClass("rowTitle")}>
                  {card.hasTitle
                    ? card.title
                    : card.kind === "playlist"
                      ? LibraryWording.savedPlaylistFallbackTitle
                      : LibraryWording.savedVideoFallbackTitle}
                </span>
                <span className={`library-muted-note ${typeClass("label")}`}>{meta}</span>
              </button>
            );
          })}
        </div>
      ) : (
        <button
          type="button"
          className="library-empty-card"
          data-testid="library-videos-entry"
          onClick={onOpenVideos}
        >
          <span className="library-row-gap">
            <NocheIcon icon="videoPlay" size={18} />
            <span className={typeClass("rowTitle")}>{LibraryWording.videosSection}</span>
          </span>
          <span className={`library-muted-note ${typeClass("bodySmall")}`}>
            {LibraryWording.videosEmptyPrompt}
          </span>
        </button>
      )}
    </section>
  );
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
  const [courseBooks, setCourseBooks] = useState<readonly Book[]>([]);
  const [writeOpen, setWriteOpen] = useState(false);
  const [writingStory, setWritingStory] = useState(false);
  const [writeError, setWriteError] = useState<string | null>(null);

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
    void Promise.all(storyIds.map((id) => courseCatalog.book(id))).then((loaded) => {
      if (!active) return;
      setCourseBooks(loaded.filter((b): b is Book => b !== null));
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
    for (const book of courseBooks) {
      map.set(book.id, placeOf(book.id));
    }
    return map;
  }, [courseBooks, placeOf, savedTexts]);

  const stories = useMemo(
    () =>
      sortShelfByRecent(
        savedTexts.filter((item) => item.generated),
        (id) => placesById.get(id) ?? makeReadingPlace(),
      ),
    [placesById, savedTexts],
  );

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
    for (const book of courseBooks) {
      if (progressStore.hasRead(book.id)) read.add(book.id);
    }
    return read;
  }, [courseBooks, progressStore, storeVersion]);

  const unlockedCourseIds = useMemo(() => {
    const unlocked = new Set<string>();
    if (storeVersion < 0) return unlocked;
    for (const book of courseBooks) {
      if (book.readable || progressStore.played(book.id)) unlocked.add(book.id);
    }
    return unlocked;
  }, [courseBooks, progressStore, storeVersion]);

  const continueText = useMemo((): ReadingText | null => {
    const unlockedCourseAsReading: ReadingText[] = courseBooks
      .filter((b: Book) => unlockedCourseIds.has(b.id))
      .map((b: Book) => ({
        id: b.id,
        title: b.title,
        body: b.pages.map((p) => p.clips.join(" ")).join("\n"),
        generated: false,
      }));
    const candidates: readonly ReadingText[] = [...savedTexts, ...unlockedCourseAsReading];
    return keepReadingBook(
      candidates,
      (id) => placesById.get(id) ?? makeReadingPlace(),
      (id) => readCourseIds.has(id),
    );
  }, [courseBooks, placesById, readCourseIds, savedTexts, unlockedCourseIds]);

  const continuePlace = useMemo(
    () => (continueText ? (placesById.get(continueText.id) ?? makeReadingPlace()) : null),
    [continueText, placesById],
  );

  const continueProgressInfo = useMemo(() => {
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
        setWriteOpen(false);
        onOpenBook(saved.id);
      } catch {
        setWriteError(LibraryWording.storyWriteFailed);
      } finally {
        setWritingStory(false);
      }
    },
    [
      clock,
      onOpenBook,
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
      setRemoveTarget(null);
    } catch {
      setRemoveError(LibraryWording.removeFailed);
    } finally {
      setRemoving(false);
    }
  }, [removeTarget, store]);

  return (
    <NocheScreen>
      <div className="library-home" data-testid="library-home">
        <header className="library-header">
          <h1 className={typeClass("pageTitle")}>{LibraryWording.libraryTitle}</h1>
          <NochePill
            label={LibraryWording.addYourOwnPill}
            leading={<NocheIcon icon="plus" size={16} />}
            onPress={onOpenImport}
          />
        </header>

        {continueText && continueProgressInfo ? (
          <ContinueReadingCard
            course={uiCourse}
            title={continueText.title}
            eyebrow={keepReadingEyebrow()}
            pageInfo={continueProgressInfo}
            onOpen={() => {
              onOpenBook(continueText.id);
            }}
          />
        ) : personalBooks.length === 0 && stories.length === 0 && courseBooks.length === 0 ? (
          <EmptyLibraryCard onAdd={onOpenImport} />
        ) : null}

        <StoriesShelfSection
          canWrite={canWriteStory}
          stories={stories}
          course={uiCourse}
          placesById={placesById}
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

        <BooksShelfSection
          title={LibraryWording.booksSection}
          course={uiCourse}
          personalBooks={personalBooks}
          courseBooks={courseBooks}
          placesById={placesById}
          readCourseIds={readCourseIds}
          unlockedCourseIds={unlockedCourseIds}
          onOpenBook={onOpenBook}
          onRequestRemove={(book) => {
            setRemoveError(null);
            setRemoveTarget(book);
          }}
        />

        <VideosShelfSection
          videos={videosData}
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
