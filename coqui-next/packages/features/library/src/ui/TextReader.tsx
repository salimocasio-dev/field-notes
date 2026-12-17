import {
  type CSSProperties,
  type MouseEvent as ReactMouseEvent,
  type PointerEvent as ReactPointerEvent,
  type ReactElement,
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import {
  addLearningMinutes,
  addedWordsOf,
  courseLanguage,
  playAtRate,
  stageMax,
} from "@coqui/contracts";
import {
  CourseText,
  type CourseLanguage,
  NocheNextButton,
  NocheOutlineButton,
  NocheScreen,
  NocheSheet,
  typeClass,
} from "@coqui/ui";
import {
  type ReaderDocument,
  ReaderEarIndex,
  type ReaderFont,
  type ReaderSettings,
  ReaderWordMeanings,
  loadReaderSettings,
  saveReaderSettings,
} from "../reader-model.ts";
import type { PageMeasurer } from "../reader-measured-pack.ts";
import {
  type ReaderPage,
  pageForAnchor,
  paginateDocument,
} from "../reader-pagination.ts";
import { extractReaderSentence, ReaderWordKeeper } from "../reader-word-keeper.ts";
import {
  type ReaderParagraph,
  type ReaderSentence,
  type ReadingPlace,
  type ReadingStore,
  makeReadingPlace,
  readingKey,
  readingWords,
  tracksReading,
} from "../reading.ts";
import {
  ReaderWordResolver,
  ReadingAudio,
  recordedReaderSentences,
} from "../reading-audio.ts";
import { useLibraryServices } from "../services.ts";
import { LibraryWording, ReaderTexts } from "../wording.ts";
import { createDomMeasurer } from "./reader-dom-measurer.ts";
import { ReaderFooter, ReaderTopBar } from "./ReaderChrome.tsx";
import { type TappedWordSite, ReaderPageView } from "./ReaderPage.tsx";
import { ReaderSettingsSheet } from "./ReaderSettingsSheet.tsx";
import { ReaderWordBubble } from "./ReaderWordBubble.tsx";
import "./library.css";
import "./reader.css";

export const SILENT_PAGE_IDLE_CAP_MS = 120_000;
/** Used until the page area is measured (and where nothing can be measured). */
const READER_FALLBACK_WIDTH = 560;
const READER_FALLBACK_HEIGHT = 620;
/** `text_reader.dart`: 28 px at each side of the page. */
const READER_SIDE_PADDING = 28;
/** A tap on the outer fifth of the page turns it. */
const TAP_ZONE_FRACTION = 0.2;
/** Flutter's minimum swipe velocity, in px per second. */
const SWIPE_MIN_VELOCITY = 150;
const SWIPE_MIN_DISTANCE = 24;

export interface TextReaderProps {
  readonly document: ReaderDocument;
  readonly store: ReadingStore;
  readonly isCourseBook?: boolean;
  readonly onClose: () => void;
}

function fontTypeClass(font: ReaderFont): string {
  switch (font) {
    case "atkinson":
      return typeClass("bookBodyAtkinson");
    case "lexend":
      return typeClass("bookBodyLexend");
    case "literata":
      return typeClass("bookBody");
  }
}

function ReaderFinView({
  course,
  title,
  onReadAgain,
  onBackToLibrary,
}: {
  readonly course: CourseLanguage;
  readonly title: string;
  readonly onReadAgain: () => void;
  readonly onBackToLibrary: () => void;
}): ReactElement {
  return (
    <section className="library-fin-screen" data-testid="reader-fin-screen">
      <CourseText course={course} type="bookTitle" as="h2">
        {LibraryWording.readerFin}
      </CourseText>
      <CourseText course={course} type="cardTitle" as="p">
        {title}
      </CourseText>
      <p className={`library-muted-note ${typeClass("body")}`}>
        {LibraryWording.finSubtitle}
      </p>
      <div className="library-row-gap">
        <NocheOutlineButton label={LibraryWording.readAgain} onPress={onReadAgain} />
        <NocheNextButton label={LibraryWording.backToLibrary} onPress={onBackToLibrary} />
      </div>
    </section>
  );
}

export function TextReader({
  document: doc,
  store,
  onClose,
}: TextReaderProps): ReactElement {
  const {
    courseCatalog,
    language: langObj,
    progressStore,
    wordDictionary,
    clipPlayer,
    clock,
    haptics,
    leerStorage,
  } = useLibraryServices();
  const course = courseLanguage(courseCatalog);
  const uiCourse = useMemo<CourseLanguage>(
    () => ({ lang: course.code, script: course.script }),
    [course.code, course.script],
  );

  const [settings, setSettings] = useState<ReaderSettings>(() =>
    loadReaderSettings(leerStorage),
  );
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [chaptersOpen, setChaptersOpen] = useState(false);

  const stageRef = useRef<HTMLDivElement | null>(null);
  const [stageSize, setStageSize] = useState<{ readonly width: number; readonly height: number }>({
    width: 0,
    height: 0,
  });
  useLayoutEffect(() => {
    const element = stageRef.current;
    if (element === null) return;
    const measure = (): void => {
      const width = Math.round(element.clientWidth);
      const height = Math.round(element.clientHeight);
      setStageSize((prev) =>
        prev.width === width && prev.height === height ? prev : { width, height },
      );
    };
    measure();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => {
      observer.disconnect();
    };
  }, []);
  // The page measures its own text in a hidden element (the browser's TextPainter) once it has a size
  // and its fonts. Where nothing can be measured the pager estimates, as before.
  const readerRef = useRef<HTMLDivElement | null>(null);
  const [measurer, setMeasurer] = useState<PageMeasurer | null>(null);
  const [fontsTick, setFontsTick] = useState(0);
  useLayoutEffect(() => {
    const host = readerRef.current;
    if (host === null) return;
    const made = createDomMeasurer(host, (font) => fontTypeClass(font));
    setMeasurer(made === null ? null : made.measurer);
    return () => {
      made?.dispose();
    };
  }, []);
  useEffect(() => {
    if (typeof document === "undefined" || !("fonts" in document)) return;
    let active = true;
    const bump = (): void => {
      if (active) setFontsTick((tick) => tick + 1);
    };
    void document.fonts.ready.then(bump);
    document.fonts.addEventListener("loadingdone", bump);
    return () => {
      active = false;
      document.fonts.removeEventListener("loadingdone", bump);
    };
  }, []);
  const measured = stageSize.width > 0 && stageSize.height > 0;
  const contentWidth = measured
    ? Math.max(40, stageSize.width - 2 * READER_SIDE_PADDING)
    : READER_FALLBACK_WIDTH;
  const contentHeight = measured ? stageSize.height : READER_FALLBACK_HEIGHT;

  const layoutKey = fontsTick;
  const pages = useMemo<readonly ReaderPage[]>(
    () =>
      layoutKey < 0
        ? []
        : paginateDocument({
        doc,
        contentWidth,
        contentHeight,
        settings,
        language: langObj,
        measurer: measurer ?? undefined,
      }),
    // `fontsTick` re-lays the pages out when the web fonts arrive.
    [contentHeight, contentWidth, doc, layoutKey, langObj, measurer, settings],
  );

  const initialPlace = useMemo(() => store.place(doc.id), [doc.id, store]);
  const restartFromBeginning =
    initialPlace.finished &&
    initialPlace.totalPages !== undefined &&
    initialPlace.totalPages !== null &&
    initialPlace.page >= initialPlace.totalPages - 1;

  const [pageIndex, setPageIndex] = useState<number>(() => {
    if (restartFromBeginning) return 0;
    if (
      initialPlace.chapterIndex !== undefined &&
      initialPlace.chapterIndex !== null &&
      initialPlace.paragraphIndex !== undefined &&
      initialPlace.paragraphIndex !== null &&
      initialPlace.charOffset !== undefined &&
      initialPlace.charOffset !== null
    ) {
      return pageForAnchor(pages, {
        chapterIndex: initialPlace.chapterIndex,
        paragraphIndex: initialPlace.paragraphIndex,
        charOffset: initialPlace.charOffset,
      });
    }
    return Math.max(0, Math.min(initialPlace.page, Math.max(0, pages.length - 1)));
  });
  const pageIndexRef = useRef(pageIndex);
  pageIndexRef.current = pageIndex;

  const [showFin, setShowFin] = useState(false);
  const showFinRef = useRef(false);
  const finishedRef = useRef(initialPlace.finished);
  const metWordsRef = useRef<Set<string>>(new Set(initialPlace.words));

  const [tappedWord, setTappedWord] = useState<{
    readonly word: string;
    readonly key: string;
    readonly sentence: string;
    readonly opensSentence: boolean;
    readonly site: TappedWordSite;
    readonly anchor: { readonly left: number; readonly top: number; readonly width: number; readonly height: number };
  } | null>(null);
  const [tappedMeaning, setTappedMeaning] = useState<string | null>(null);
  const [keepTick, setKeepTick] = useState(0);

  const [listening, setListening] = useState(false);
  const [activeSentence, setActiveSentence] = useState<string | null>(null);
  const listeningRef = useRef(false);
  const playbackSeqRef = useRef(0);
  /** The sentence being read or read last, for "sentence again". Cleared when the learner turns the page. */
  const lastSentenceIdRef = useRef<string | null>(null);
  const wordPlaySeqRef = useRef(0);

  const currentAnchorRef = useRef(
    (() => {
      if (
        !restartFromBeginning &&
        initialPlace.chapterIndex !== undefined &&
        initialPlace.chapterIndex !== null &&
        initialPlace.paragraphIndex !== undefined &&
        initialPlace.paragraphIndex !== null &&
        initialPlace.charOffset !== undefined &&
        initialPlace.charOffset !== null
      ) {
        return {
          chapterIndex: initialPlace.chapterIndex,
          paragraphIndex: initialPlace.paragraphIndex,
          charOffset: initialPlace.charOffset,
        };
      }
      const firstSlice = pages[pageIndex]?.slices[0];
      return {
        chapterIndex: firstSlice?.chapterIndex ?? 0,
        paragraphIndex: firstSlice?.paragraphIndex ?? 0,
        charOffset: firstSlice?.charStart ?? 0,
      };
    })(),
  );

  const silentStartedAtRef = useRef<number | null>(null);
  const pageCreditedMsRef = useRef<number>(0);
  const closingRef = useRef(false);
  const appHiddenRef = useRef(
    typeof document !== "undefined" && document.visibilityState === "hidden",
  );
  const pagesLengthRef = useRef(pages.length);
  pagesLengthRef.current = pages.length;
  const clipPlayerRef = useRef(clipPlayer);
  clipPlayerRef.current = clipPlayer;

  const flushSilentReadingTime = useCallback((): void => {
    const startedAt = silentStartedAtRef.current;
    if (startedAt === null) return;
    silentStartedAtRef.current = null;
    const elapsed = Math.max(0, clock.nowMs() - startedAt);
    const remainingBudget = Math.max(
      0,
      SILENT_PAGE_IDLE_CAP_MS - pageCreditedMsRef.current,
    );
    const creditedMs = Math.min(elapsed, remainingBudget);
    if (creditedMs > 0) {
      pageCreditedMsRef.current += creditedMs;
      addLearningMinutes(progressStore, creditedMs / 60_000);
    }
  }, [clock, progressStore]);

  const beginSilentReadingTime = useCallback((): void => {
    if (
      pagesLengthRef.current === 0 ||
      showFinRef.current ||
      listeningRef.current ||
      closingRef.current ||
      appHiddenRef.current ||
      silentStartedAtRef.current !== null
    ) {
      return;
    }
    silentStartedAtRef.current = clock.nowMs();
  }, [clock]);

  const persistPlace = useCallback(
    (nextPage: number, finishedOverride?: boolean): void => {
      const clampedPage = Math.max(0, Math.min(nextPage, Math.max(0, pages.length - 1)));
      const anchorPage = pages[clampedPage];
      const firstSlice = anchorPage?.slices[0];
      const existing = store.place(doc.id);
      const trackWords = tracksReading(progressStore);
      if (trackWords && anchorPage !== undefined) {
        const chapter = doc.chapters[anchorPage.chapterIndex];
        if (chapter !== undefined) {
          for (const slice of anchorPage.slices) {
            const paragraph = chapter.paragraphs[slice.paragraphIndex];
            if (paragraph === undefined) continue;
            const sliceText = paragraph.text.slice(slice.charStart, slice.charEnd);
            for (const word of readingWords(sliceText, langObj)) {
              metWordsRef.current.add(word);
            }
          }
        }
      }
      const words = trackWords ? new Set(metWordsRef.current) : new Set<string>();
      const nextFinished = finishedOverride ?? (finishedRef.current || existing.finished);
      if (nextFinished) finishedRef.current = true;
      // One reading anchor: while it sits on this page it is saved as it is, so a reflow never
      // moves the saved place. Otherwise (the end card, a page not yet anchored) the page start.
      const anchor = currentAnchorRef.current;
      const anchored = pageForAnchor(pages, anchor) === clampedPage;
      const place: ReadingPlace = makeReadingPlace({
        page: clampedPage,
        totalPages: Math.max(1, pages.length),
        chapterIndex: anchored ? anchor.chapterIndex : (anchorPage?.chapterIndex ?? firstSlice?.chapterIndex ?? 0),
        paragraphIndex: anchored ? anchor.paragraphIndex : (firstSlice?.paragraphIndex ?? 0),
        charOffset: anchored ? anchor.charOffset : (firstSlice?.charStart ?? 0),
        openedAt: clock.nowMs(),
        finished: nextFinished,
        words,
      });
      void store.savePlace(doc.id, place).catch(() => undefined);
    },
    [clock, doc.chapters, doc.id, langObj, pages, progressStore, store],
  );

  const clockRef = useRef(clock);
  clockRef.current = clock;
  const persistPlaceRef = useRef(persistPlace);
  persistPlaceRef.current = persistPlace;

  useEffect(() => {
    void store.markOpened(doc.id, clockRef.current.nowMs()).catch(() => undefined);
    persistPlaceRef.current(pageIndexRef.current);
  }, [doc.id, store]);

  useEffect(() => {
    closingRef.current = false;
    beginSilentReadingTime();
    return () => {
      if (!closingRef.current) {
        closingRef.current = true;
        playbackSeqRef.current += 1;
        wordPlaySeqRef.current += 1;
        listeningRef.current = false;
        void clipPlayerRef.current.stop().catch(() => undefined);
        flushSilentReadingTime();
      }
    };
  }, [beginSilentReadingTime, flushSilentReadingTime]);

  const currentPage = pages[Math.min(pageIndex, Math.max(0, pages.length - 1))];

  const prevPagesRef = useRef(pages);
  useEffect(() => {
    if (prevPagesRef.current === pages) return;
    prevPagesRef.current = pages;
    const nextIdx = pageForAnchor(pages, currentAnchorRef.current);
    pageIndexRef.current = nextIdx;
    setPageIndex((prev) => (prev === nextIdx ? prev : nextIdx));
    // The anchor is only moved by the learner (or by playback reaching another page), never here.
    if (showFinRef.current) {
      persistPlace(Math.max(0, pages.length - 1), true);
    } else {
      persistPlace(nextIdx);
    }
  }, [pages, persistPlace]);

  const earIndex = useMemo(() => {
    return new ReaderEarIndex(progressStore.words, langObj, {
      stageMax: keepTick < 0 ? 0 : stageMax(progressStore),
      addedWords: addedWordsOf(progressStore),
    });
  }, [keepTick, langObj, progressStore]);

  const wordMeanings = useMemo(
    () =>
      new ReaderWordMeanings(courseCatalog, {
        progress: progressStore,
        dictionary: wordDictionary,
      }),
    [courseCatalog, progressStore, wordDictionary],
  );

  const readingAudio = useMemo(() => new ReadingAudio(courseCatalog), [courseCatalog]);
  const wordResolver = useMemo(
    () => new ReaderWordResolver(courseCatalog, progressStore, readingAudio),
    [courseCatalog, progressStore, readingAudio],
  );

  const wordKeeper = useMemo(
    () => new ReaderWordKeeper(progressStore, courseCatalog, () => clock.nowMs()),
    [clock, courseCatalog, progressStore],
  );

  const allLines = useMemo<readonly ReaderSentence[]>(() => {
    const out: ReaderSentence[] = [];
    for (const chapter of doc.chapters) {
      for (const paragraph of chapter.paragraphs) {
        for (const sentence of paragraph.sentences) {
          if (sentence.clipId !== undefined && sentence.clipId !== null) {
            out.push(sentence);
          }
        }
      }
    }
    return out;
  }, [doc.chapters]);

  const recordedSentences = useMemo(
    () => recordedReaderSentences(doc, pages),
    [doc, pages],
  );
  // Playback reads the latest layout when each clip starts, never the one it began with.
  const pagesRef = useRef(pages);
  pagesRef.current = pages;
  const recordedSentencesRef = useRef(recordedSentences);
  recordedSentencesRef.current = recordedSentences;

  useEffect(() => {
    let active = true;
    if (!tappedWord) {
      setTappedMeaning(null);
      return;
    }
    setTappedMeaning(wordMeanings.syncMeaningOf(tappedWord.word));
    void wordMeanings
      .lookupMeaning(tappedWord.word)
      .then((resolved) => {
        if (active) setTappedMeaning(resolved);
      })
      .catch(() => undefined);
    return () => {
      active = false;
    };
  }, [tappedWord, wordMeanings]);

  const stopListening = useCallback((): void => {
    playbackSeqRef.current += 1;
    wordPlaySeqRef.current += 1;
    listeningRef.current = false;
    setListening(false);
    setActiveSentence(null);
    void clipPlayer.stop().catch(() => undefined);
    beginSilentReadingTime();
  }, [beginSilentReadingTime, clipPlayer]);

  useEffect(() => {
    if (typeof document === "undefined") return;
    const handleVisibilityChange = (): void => {
      if (document.visibilityState === "hidden") {
        appHiddenRef.current = true;
        stopListening();
        flushSilentReadingTime();
      } else {
        appHiddenRef.current = false;
        beginSilentReadingTime();
      }
    };
    const handlePageHide = (): void => {
      appHiddenRef.current = true;
      stopListening();
      flushSilentReadingTime();
    };
    document.addEventListener("visibilitychange", handleVisibilityChange);
    window.addEventListener("pagehide", handlePageHide);
    return () => {
      document.removeEventListener("visibilitychange", handleVisibilityChange);
      window.removeEventListener("pagehide", handlePageHide);
    };
  }, [beginSilentReadingTime, flushSilentReadingTime, stopListening]);

  const handleClose = useCallback((): void => {
    if (closingRef.current) return;
    closingRef.current = true;
    stopListening();
    flushSilentReadingTime();
    onClose();
  }, [flushSilentReadingTime, onClose, stopListening]);

  const playWordClipWithCredit = useCallback(
    (wordMatch: { readonly clip: string; readonly word: string }): void => {
      if (listeningRef.current) {
        stopListening();
      }
      flushSilentReadingTime();
      const seq = ++wordPlaySeqRef.current;
      void playAtRate(clipPlayer, wordMatch.clip, { rate: settings.speed })
        .then((played) => {
          if (closingRef.current || seq !== wordPlaySeqRef.current) return;
          if (played && !clipPlayer.muted) {
            progressStore.heard(wordMatch.word);
            const clip = courseCatalog.clip(wordMatch.clip);
            if (
              clip !== null &&
              typeof clip.startMs === "number" &&
              typeof clip.endMs === "number" &&
              clip.endMs > clip.startMs
            ) {
              addLearningMinutes(progressStore, (clip.endMs - clip.startMs) / 60_000);
            }
          }
        })
        .catch(() => {
          // Audio errors do not block reading.
        })
        .finally(() => {
          if (!closingRef.current && seq === wordPlaySeqRef.current) {
            beginSilentReadingTime();
          }
        });
    },
    [
      beginSilentReadingTime,
      clipPlayer,
      courseCatalog,
      flushSilentReadingTime,
      progressStore,
      settings.speed,
      stopListening,
    ],
  );

  const handleTapWord = useCallback(
    (word: string, paragraph: ReaderParagraph, site: TappedWordSite, element: HTMLElement) => {
      const key = readingKey(word, langObj);
      if (!key) return;
      const extracted = extractReaderSentence(paragraph, site.offset);
      const stage = stageRef.current?.getBoundingClientRect();
      const box = element.getBoundingClientRect();
      setTappedWord({
        word,
        key,
        sentence: extracted.sentence,
        opensSentence: extracted.opensSentence,
        site,
        anchor: {
          left: box.left - (stage?.left ?? 0),
          top: box.top - (stage?.top ?? 0),
          width: box.width,
          height: box.height,
        },
      });
      const wordMatch = readingAudio.word(word);
      if (wordMatch) {
        playWordClipWithCredit(wordMatch);
      }
      haptics.tick();
    },
    [haptics, langObj, pageIndex, playWordClipWithCredit, readingAudio],
  );

  const goToPage = useCallback(
    (next: number) => {
      if (listeningRef.current) {
        stopListening();
      }
      flushSilentReadingTime();
      setTappedWord(null);
      lastSentenceIdRef.current = null;
      if (next >= pages.length) {
        showFinRef.current = true;
        finishedRef.current = true;
        setShowFin(true);
        persistPlace(Math.max(0, pages.length - 1), true);
        progressStore.markRead(doc.id);
        return;
      }
      const clamped = Math.max(0, next);
      if (clamped !== pageIndexRef.current) {
        pageCreditedMsRef.current = 0;
      }
      showFinRef.current = false;
      setShowFin(false);
      const firstSlice = pages[clamped]?.slices[0];
      if (firstSlice) {
        currentAnchorRef.current = {
          chapterIndex: firstSlice.chapterIndex,
          paragraphIndex: firstSlice.paragraphIndex,
          charOffset: firstSlice.charStart,
        };
      }
      pageIndexRef.current = clamped;
      setPageIndex(clamped);
      persistPlace(clamped);
      beginSilentReadingTime();
    },
    [
      beginSilentReadingTime,
      doc.id,
      flushSilentReadingTime,
      pages,
      persistPlace,
      progressStore,
      stopListening,
    ],
  );

  const isRtl = langObj.direction === "rtl";

  const turnForward = useCallback((): void => {
    if (showFinRef.current) return;
    goToPage(pageIndex + 1);
  }, [goToPage, pageIndex]);

  const turnBackward = useCallback((): void => {
    if (showFinRef.current) {
      showFinRef.current = false;
      setShowFin(false);
      setTappedWord(null);
      persistPlace(pageIndex);
      beginSilentReadingTime();
    } else if (pageIndex > 0) {
      goToPage(pageIndex - 1);
    }
  }, [beginSilentReadingTime, goToPage, pageIndex, persistPlace]);

  const handleKeyDown = useCallback(
    (event: KeyboardEvent) => {
      const target = event.target;
      if (
        target instanceof HTMLInputElement ||
        target instanceof HTMLTextAreaElement
      ) {
        return;
      }
      if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return;
      event.preventDefault();
      const forward = (event.key === "ArrowRight") !== isRtl;
      if (forward) turnForward();
      else turnBackward();
    },
    [isRtl, turnBackward, turnForward],
  );

  useEffect(() => {
    window.addEventListener("keydown", handleKeyDown);
    return () => {
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [handleKeyDown]);

  // Swipe and edge taps on the page (Flutter `_handleBodyTapUp`, velocity at least 150).
  const swipeRef = useRef<{ x: number; y: number; t: number } | null>(null);
  const swipedRef = useRef(false);
  const handleStagePointerDown = (event: ReactPointerEvent<HTMLDivElement>): void => {
    swipeRef.current = { x: event.clientX, y: event.clientY, t: event.timeStamp };
    swipedRef.current = false;
  };
  const handleStagePointerUp = (event: ReactPointerEvent<HTMLDivElement>): void => {
    const start = swipeRef.current;
    swipeRef.current = null;
    if (start === null) return;
    const dx = event.clientX - start.x;
    const dy = event.clientY - start.y;
    const seconds = Math.max(0.001, (event.timeStamp - start.t) / 1000);
    if (
      Math.abs(dx) >= SWIPE_MIN_DISTANCE &&
      Math.abs(dx) > Math.abs(dy) &&
      Math.abs(dx) / seconds >= SWIPE_MIN_VELOCITY
    ) {
      swipedRef.current = true;
      // A swipe to the left reads forward in a left-to-right book.
      const forward = (dx < 0) !== isRtl;
      if (forward) turnForward();
      else turnBackward();
    }
  };
  const handleStageClick = (event: ReactMouseEvent<HTMLDivElement>): void => {
    if (swipedRef.current) {
      swipedRef.current = false;
      return;
    }
    const target = event.target;
    if (target instanceof Element && target.closest("button, input, a") !== null) return;
    if (tappedWord !== null) {
      setTappedWord(null);
      return;
    }
    if (showFinRef.current) return;
    const rect = event.currentTarget.getBoundingClientRect();
    if (rect.width <= 0) return;
    const fraction = (event.clientX - rect.left) / rect.width;
    if (fraction < TAP_ZONE_FRACTION) {
      if (isRtl) turnForward();
      else turnBackward();
    } else if (fraction > 1 - TAP_ZONE_FRACTION) {
      if (isRtl) turnBackward();
      else turnForward();
    }
  };

  const startListening = useCallback(async (only?: { readonly sentenceId: string }): Promise<void> => {
    if (recordedSentences.length === 0 || showFinRef.current || closingRef.current) return;
    wordPlaySeqRef.current += 1;
    flushSilentReadingTime();
    listeningRef.current = true;
    setListening(true);
    const playbackId = ++playbackSeqRef.current;
    const isStillListening = (): boolean =>
      listeningRef.current &&
      !closingRef.current &&
      !appHiddenRef.current &&
      playbackSeqRef.current === playbackId;

    const firstIdx =
      only === undefined
        ? recordedSentences.findIndex((entry) => entry.lastPage >= pageIndexRef.current)
        : recordedSentences.findIndex((entry) => entry.sentence.id === only.sentenceId);
    const startIdx = firstIdx >= 0 ? firstIdx : 0;

    try {
      await clipPlayer.unlock().catch(() => undefined);
      if (!isStillListening()) return;
      await clipPlayer.stop().catch(() => undefined);
      if (!isStillListening()) return;

      // Sentence ids survive a reflow; their pages do not. Fix the order now, resolve pages per clip.
      const order = recordedSentences
        .slice(startIdx, only === undefined ? undefined : startIdx + 1)
        .map((entry) => entry.sentence.id);
      for (const sentenceId of order) {
        if (!isStillListening()) break;
        const item = recordedSentencesRef.current.find((entry) => entry.sentence.id === sentenceId);
        if (!item) continue;
        const clipId = item.sentence.clipId;
        if (clipId === undefined || clipId === null || clipId.length === 0) continue;

        const livePages = pagesRef.current;
        if (pageIndexRef.current < item.firstPage || pageIndexRef.current > item.lastPage) {
          const nextPage = Math.max(0, Math.min(item.firstPage, Math.max(0, livePages.length - 1)));
          const slice = livePages[nextPage]?.slices[0];
          if (slice) {
            // The anchor becomes the start of the clip (or of its first slice on this page).
            const paragraph = doc.chapters[slice.chapterIndex]?.paragraphs[slice.paragraphIndex];
            const range = paragraph?.sentenceRanges.find((r) => r.sentence.id === sentenceId);
            currentAnchorRef.current = {
              chapterIndex: slice.chapterIndex,
              paragraphIndex: slice.paragraphIndex,
              charOffset: Math.max(slice.charStart, range?.start ?? 0),
            };
          }
          pageCreditedMsRef.current = 0;
          pageIndexRef.current = nextPage;
          setPageIndex(nextPage);
          persistPlaceRef.current(nextPage);
        }

        lastSentenceIdRef.current = item.sentence.id;
        setActiveSentence(settings.lightUpSentence ? item.sentence.text : null);
        const missing = await clipPlayer.preload([clipId]).catch(() => [] as readonly string[]);
        if (!isStillListening()) break;
        if (missing.includes(clipId)) continue;

        let played = false;
        try {
          played = await playAtRate(clipPlayer, clipId, { rate: settings.speed });
        } catch {
          played = false;
        }
        if (!isStillListening()) break;
        if (played && !clipPlayer.muted) {
          wordResolver.creditSentenceWords(item.sentence);
          const clip = courseCatalog.clip(clipId);
          if (
            clip !== null &&
            typeof clip.startMs === "number" &&
            typeof clip.endMs === "number" &&
            clip.endMs > clip.startMs
          ) {
            addLearningMinutes(progressStore, (clip.endMs - clip.startMs) / 60_000);
          }
        }
      }
    } finally {
      if (playbackSeqRef.current === playbackId) {
        listeningRef.current = false;
        setListening(false);
        setActiveSentence(null);
        beginSilentReadingTime();
      }
    }
  }, [
    beginSilentReadingTime,
    clipPlayer,
    courseCatalog,
    doc.chapters,
    flushSilentReadingTime,
    progressStore,
    recordedSentences,
    settings.lightUpSentence,
    settings.speed,
    wordResolver,
  ]);

  const tappedWordAudio = useMemo(() => {
    if (!tappedWord) return null;
    return readingAudio.word(tappedWord.word);
  }, [readingAudio, tappedWord]);

  const tappedKeepState = useMemo(() => {
    if (keepTick < 0 || !tappedWord) return null;
    return wordKeeper.stateOf(tappedWord.word);
  }, [keepTick, tappedWord, wordKeeper]);

  const readerStyle: CSSProperties & {
    "--library-reader-font-size": string;
    "--library-reader-line-height": string;
  } = {
    "--library-reader-font-size": `${String(settings.bodyFontSize)}px`,
    "--library-reader-line-height": `${String(settings.bodyLineHeight)}px`,
  };

  const fontClass = fontTypeClass(settings.font);
  const themeClass = `library-reader--${settings.page}`;
  const canListen = doc.hasAudio && allLines.length > 0;
  const bubbleContainer = useMemo(
    () => ({ width: stageSize.width, height: stageSize.height }),
    [stageSize.height, stageSize.width],
  );
  const selectedSite = tappedWord?.site ?? null;

  const repeatSentence = (): void => {
    if (recordedSentences.length === 0 || showFinRef.current) return;
    // Only the current or last sentence, then stop. With none yet, the page's first recorded one.
    const wanted = lastSentenceIdRef.current;
    const known = wanted !== null && recordedSentences.some((entry) => entry.sentence.id === wanted);
    const target = known
      ? wanted
      : (recordedSentences.find((entry) => entry.lastPage >= pageIndexRef.current)?.sentence.id ??
        recordedSentences[0]?.sentence.id);
    if (target === undefined) return;
    if (listeningRef.current) stopListening();
    void startListening({ sentenceId: target });
  };

  return (
    <NocheScreen>
      <div
        ref={readerRef}
        className={`library-reader library-root ${themeClass}`}
        data-testid={`book:${doc.id}`}
        dir={isRtl ? "rtl" : "ltr"}
        style={readerStyle}
      >
        <ReaderTopBar
          title={doc.title}
          settingsOpen={settingsOpen}
          onClose={handleClose}
          onOpenSettings={() => {
            setSettingsOpen(true);
          }}
          onOpenChapters={() => {
            setChaptersOpen(true);
          }}
        />

        <div
          ref={stageRef}
          className="library-reader-stage"
          onPointerDown={handleStagePointerDown}
          onPointerUp={handleStagePointerUp}
          onClick={handleStageClick}
        >
          <main className="library-reader-page">
            {showFin ? (
              <ReaderFinView
                course={uiCourse}
                title={doc.title}
                onReadAgain={() => {
                  stopListening();
                  showFinRef.current = false;
                  setShowFin(false);
                  setTappedWord(null);
                  pageCreditedMsRef.current = 0;
                  const firstSlice = pages[0]?.slices[0];
                  currentAnchorRef.current = {
                    chapterIndex: firstSlice?.chapterIndex ?? 0,
                    paragraphIndex: firstSlice?.paragraphIndex ?? 0,
                    charOffset: firstSlice?.charStart ?? 0,
                  };
                  pageIndexRef.current = 0;
                  setPageIndex(0);
                  persistPlace(0);
                  beginSilentReadingTime();
                }}
                onBackToLibrary={handleClose}
              />
            ) : currentPage !== undefined ? (
              <ReaderPageView
                document={doc}
                page={currentPage}
                settings={settings}
                language={langObj}
                course={uiCourse}
                earIndex={earIndex}
                fontClass={fontClass}
                litSentence={activeSentence}
                selected={selectedSite}
                onTapWord={handleTapWord}
              />
            ) : null}
          </main>

          {tappedWord ? (
            <ReaderWordBubble
              word={tappedWord.word}
              meaning={tappedMeaning}
              course={uiCourse}
              hasAudio={tappedWordAudio !== null}
              canKeep={wordKeeper.canKeep}
              needsMeaning={wordKeeper.needsMeaning(tappedWord.word, tappedMeaning)}
              keepState={tappedKeepState}
              anchor={tappedWord.anchor}
              container={bubbleContainer}
              onPlayWord={() => {
                if (tappedWordAudio) {
                  playWordClipWithCredit(tappedWordAudio);
                }
              }}
              onKeepWord={(meaningText) => {
                wordKeeper.keep({
                  word: tappedWord.word,
                  meaning: tappedMeaning,
                  typedMeaning: meaningText,
                  sourceTitle: doc.title,
                  sentence: tappedWord.sentence,
                  opensSentence: tappedWord.opensSentence,
                });
                setKeepTick((v) => v + 1);
              }}
            />
          ) : null}
        </div>

        <ReaderFooter
          hasAudio={canListen}
          pageCount={pages.length}
          pageIndex={pageIndex}
          minutesLeft={currentPage?.minutesLeftInChapter ?? 0}
          showingFin={showFin}
          playing={listening}
          speedLabel={settings.speedLabel}
          onTurnBackward={turnBackward}
          onTurnForward={turnForward}
          onRepeatSentence={repeatSentence}
          onToggleListen={() => {
            if (listening) {
              stopListening();
            } else {
              void startListening();
            }
          }}
          onCycleSpeed={() => {
            const next = settings.cycleSpeed();
            setSettings(next);
            void saveReaderSettings(leerStorage, next).catch(() => undefined);
          }}
        />

        <ReaderSettingsSheet
          open={settingsOpen}
          settings={settings}
          canListen={canListen}
          onChange={(next) => {
            setSettings(next);
            void saveReaderSettings(leerStorage, next).catch(() => undefined);
          }}
          onClose={() => {
            setSettingsOpen(false);
          }}
        />

        <NocheSheet
          open={chaptersOpen}
          title={ReaderTexts.chaptersTitle}
          closeLabel={ReaderTexts.close}
          onClose={() => {
            setChaptersOpen(false);
          }}
        >
          <div className="library-stack-gap">
            {doc.chapters.map((chapter, chapterIndex) => {
              const targetPage = pageForAnchor(pages, {
                chapterIndex,
                paragraphIndex: 0,
                charOffset: 0,
              });
              return (
                <NocheOutlineButton
                  key={`${String(chapterIndex)}:${chapter.title}`}
                  label={chapter.title || ReaderTexts.untitledChapter(chapterIndex + 1)}
                  expand
                  onPress={() => {
                    setChaptersOpen(false);
                    goToPage(targetPage);
                  }}
                />
              );
            })}
          </div>
        </NocheSheet>
      </div>
    </NocheScreen>
  );
}
