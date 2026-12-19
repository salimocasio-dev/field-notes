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
  type CourseLanguage,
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
import {
  type ReaderAnchor,
  type ReaderPosition,
  anchorForPage,
  type PageCounter,
  counterFor,
  firstPageOfChapter,
  layoutIsValid,
  openPosition,
  pageForReaderAnchor,
  playClipPosition,
  reflowPosition,
  shownSliceTexts,
  savedFieldsOf,
  turnPosition,
} from "../reader-anchor.ts";
import type { PageMeasurer } from "../reader-measured-pack.ts";
import {
  type ReaderPage,
  paginateDocument,
} from "../reader-pagination.ts";
import { extractReaderSentence, ReaderWordKeeper } from "../reader-word-keeper.ts";
import {
  type ReaderParagraph,
  type ReaderSentence,
  type ReadingPlace,
  opensAtBeginning,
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
import { ReaderTexts } from "../wording.ts";
import {
  areReaderFontsReady,
  createDomMeasurer,
  domHasNoLayout,
  probeMeasurer,
  type ReaderFontState,
  waitForReaderFonts,
} from "./reader-dom-measurer.ts";
import { ReaderFinPage, ReaderFooter, ReaderTopBar } from "./ReaderChrome.tsx";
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
  const settingsRef = useRef(settings);
  settingsRef.current = settings;
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [chaptersOpen, setChaptersOpen] = useState(false);
  const [pageTurn, setPageTurn] = useState<{ readonly id: number; readonly side: "start" | "end" }>({
    id: 0,
    side: "end",
  });
  const bumpPageTurn = useCallback((side: "start" | "end"): void => {
    setPageTurn((prev) => ({ id: prev.id + 1, side }));
  }, []);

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
  // Where there is no layout engine at all (jsdom) the estimate is the layout. Anywhere else a zero
  // size stage or a measurer that fails is "not valid yet", never "unavailable".
  const [layoutless] = useState<boolean>(() => domHasNoLayout());
  const [measurer, setMeasurer] = useState<PageMeasurer | null>(null);
  const [fontsTick, setFontsTick] = useState(0);
  const [fontState, setFontState] = useState<ReaderFontState>(
    () => (layoutless || areReaderFontsReady(settings.font, langObj.script) ? "loaded" : "loading"),
  );
  const stageHasSize = stageSize.width > 0 && stageSize.height > 0;
  // (Re)built on every size change, so a stage that was hidden or a measurer that threw is retried as
  // soon as the stage resizes.
  useLayoutEffect(() => {
    const host = readerRef.current;
    if (host === null || layoutless) return;
    let made: ReturnType<typeof createDomMeasurer> | null = null;
    try {
      made = createDomMeasurer(host, (font) => fontTypeClass(font), uiCourse);
      setMeasurer(made.measurer);
    } catch {
      made = null;
      setMeasurer(null);
    }
    return () => {
      made?.dispose();
    };
  }, [layoutless, stageSize.height, stageSize.width, uiCourse]);
  useEffect(() => {
    if (layoutless) {
      setFontState("loaded");
      return;
    }
    const fonts = typeof document !== "undefined" && "fonts" in document ? document.fonts : null;
    if (fonts == null) {
      setFontState("loaded");
      return;
    }
    let active = true;
    if (areReaderFontsReady(settings.font, langObj.script)) {
      setFontState("loaded");
    } else {
      setFontState("loading");
      void waitForReaderFonts(settings.font, langObj.script).then((result) => {
        if (!active) return;
        setFontState((prev) => (prev === "loaded" ? "loaded" : result));
        setFontsTick((tick) => tick + 1);
      });
    }
    const onLoadingDone = (): void => {
      if (!active) return;
      if (areReaderFontsReady(settings.font, langObj.script)) {
        setFontState("loaded");
        setFontsTick((tick) => tick + 1);
      }
    };
    fonts.addEventListener("loadingdone", onLoadingDone);
    return () => {
      active = false;
      fonts.removeEventListener("loadingdone", onLoadingDone);
    };
  }, [langObj.script, layoutless, settings.font]);

  const prevStageForFontsRef = useRef<{ readonly width: number; readonly height: number } | null>(null);
  useEffect(() => {
    const prev = prevStageForFontsRef.current;
    prevStageForFontsRef.current = stageSize;
    if (prev === null) return;
    if (prev.width === stageSize.width && prev.height === stageSize.height) return;
    if (layoutless || fontState !== "failed") return;
    let active = true;
    if (areReaderFontsReady(settings.font, langObj.script)) {
      setFontState("loaded");
      setFontsTick((tick) => tick + 1);
      return;
    }
    void waitForReaderFonts(settings.font, langObj.script).then((result) => {
      if (!active || result !== "loaded") return;
      setFontState("loaded");
      setFontsTick((tick) => tick + 1);
    });
    return () => {
      active = false;
    };
  }, [fontState, langObj.script, layoutless, settings.font, stageSize]);
  const measured = stageHasSize;
  const contentWidth = measured
    ? Math.max(40, stageSize.width - 2 * READER_SIDE_PADDING)
    : READER_FALLBACK_WIDTH;
  const contentHeight = measured ? stageSize.height : READER_FALLBACK_HEIGHT;

  // The layout is valid once the stage has a size, the measurer works, and fonts have settled
  // (loaded or failed). Word crediting stays gated until web fonts are actually `"loaded"`.
  const fontsSettled = layoutless || fontState !== "loading";
  const layoutKey = fontsTick;
  const built = useMemo<{ readonly pages: readonly ReaderPage[]; readonly valid: boolean }>(() => {
    if (layoutKey < 0) return { pages: [], valid: false };
    const estimate = (): readonly ReaderPage[] =>
      paginateDocument({ doc, contentWidth, contentHeight, settings, language: langObj });
    const stage = { stageWidth: stageSize.width, stageHeight: stageSize.height };
    if (layoutless) return { pages: estimate(), valid: true };
    const works = measurer !== null && probeMeasurer(measurer);
    if (!measured || measurer === null || !works) {
      return {
        pages: estimate(),
        valid: layoutIsValid({
          layoutless,
          ...stage,
          measurerWorks: works,
          builtMeasured: false,
          fontsReady: fontsSettled,
        }),
      };
    }
    try {
      return {
        pages: paginateDocument({ doc, contentWidth, contentHeight, settings, language: langObj, measurer }),
        valid: layoutIsValid({
          layoutless,
          ...stage,
          measurerWorks: works,
          builtMeasured: true,
          fontsReady: fontsSettled,
        }),
      };
    } catch {
      return { pages: estimate(), valid: false };
    }
    // `fontsTick` re-lays the pages out when the web fonts arrive.
  }, [contentHeight, contentWidth, doc, fontsSettled, layoutKey, langObj, layoutless, measured, measurer, settings, stageSize.height, stageSize.width]);
  const pages = built.pages;
  const layoutValid = built.valid;
  const layoutValidRef = useRef(layoutValid);
  layoutValidRef.current = layoutValid;
  const canCreditWords = layoutValid && (layoutless || fontState === "loaded");
  const canCreditWordsRef = useRef(canCreditWords);
  canCreditWordsRef.current = canCreditWords;
  const creditedAfterLoadRef = useRef(false);

  const initialPlace = useMemo(() => store.place(doc.id), [doc.id, store]);
  const restartFromBeginning = opensAtBeginning(initialPlace);

  // Until the layout is valid this is only the first page; the real open is `openPosition`.
  const [initialAnchor] = useState<ReaderAnchor>(() => anchorForPage(pages, 0));
  const [pageIndex, setPageIndex] = useState<number>(() => pageForReaderAnchor(pages, initialAnchor));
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
  const tappedWordElementRef = useRef<HTMLElement | null>(null);
  const [tappedMeaning, setTappedMeaning] = useState<string | null>(null);
  const [keepTick, setKeepTick] = useState(0);

  const [listening, setListening] = useState(false);
  const [activeSentence, setActiveSentence] = useState<string | null>(null);
  const listeningRef = useRef(false);
  const playbackSeqRef = useRef(0);
  /** The sentence being read or read last, for "sentence again". Cleared when the learner turns the page. */
  const lastSentenceIdRef = useRef<string | null>(null);
  const wordPlaySeqRef = useRef(0);

  /** The one reading anchor: only learner navigation, playback moving to a clip, or a lit sentence moves it. */
  const anchorRef = useRef<ReaderAnchor>(initialAnchor);
  /** The sentence being read, or still lit after reading stopped; it outranks the anchor on reflow. */
  const litSentenceIdRef = useRef<string | null>(null);
  const applyPosition = useCallback((position: ReaderPosition): void => {
    anchorRef.current = position.anchor;
    litSentenceIdRef.current = position.litSentenceId;
    pageIndexRef.current = position.pageIndex;
    setPageIndex(position.pageIndex);
  }, []);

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
      // Nothing is saved or credited from the estimate layout.
      if (!layoutValidRef.current) return;
      const clampedPage = Math.max(0, Math.min(nextPage, Math.max(0, pages.length - 1)));
      const existing = store.place(doc.id);
      const trackWords = tracksReading(progressStore);
      if (canCreditWordsRef.current && !showFinRef.current && finishedOverride !== true) {
        creditedAfterLoadRef.current = true;
        if (trackWords) {
          for (const sliceText of shownSliceTexts(doc, pages, clampedPage, layoutValidRef.current)) {
            for (const word of readingWords(sliceText, langObj)) {
              metWordsRef.current.add(word);
            }
          }
        }
      }
      const words = trackWords ? new Set(metWordsRef.current) : new Set<string>();
      const nextFinished = finishedOverride ?? (finishedRef.current || existing.finished);
      if (nextFinished) finishedRef.current = true;
      // The saved place always comes from the one anchor (the chapter start for a heading page).
      const where = savedFieldsOf(anchorRef.current);
      const place: ReadingPlace = makeReadingPlace({
        page: clampedPage,
        totalPages: Math.max(1, pages.length),
        chapterIndex: where.chapterIndex,
        paragraphIndex: where.paragraphIndex,
        charOffset: where.charOffset,
        anchorKind: anchorRef.current.kind,
        atEnd: finishedOverride === true,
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
  // The counter shows the last valid "n / N" while the layout is not valid; never n > N.
  const counterRef = useRef<PageCounter>({ count: pages.length, index: pageIndex });
  counterRef.current = counterFor(layoutValid, counterRef.current, pages.length, pageIndex);

  useEffect(() => {
    if (!layoutless && fontState !== "loaded") {
      creditedAfterLoadRef.current = false;
    }
  }, [fontState, layoutless]);

  const prevPagesRef = useRef<readonly ReaderPage[] | null>(null);
  useEffect(() => {
    if (!layoutValid) return;
    const first = prevPagesRef.current === null;
    const needsLoadCredit = canCreditWords && !creditedAfterLoadRef.current && !showFinRef.current;
    if (!first && prevPagesRef.current === pages && !needsLoadCredit) return;
    prevPagesRef.current = pages;
    const change = first
      ? {
          position: openPosition(doc, pages, restartFromBeginning ? null : initialPlace),
          anchorChanged: true,
        }
      : reflowPosition(doc, pages, {
          anchor: anchorRef.current,
          pageIndex: pageIndexRef.current,
          litSentenceId: litSentenceIdRef.current,
        });
    applyPosition(change.position);
    // The first ready layout saves the place for the page actually shown (the open). After that, a
    // pure reflow that left the anchor where it was saves nothing unless fonts just finished loading.
    if (!showFinRef.current && (first || change.anchorChanged || needsLoadCredit)) {
      if (canCreditWords) creditedAfterLoadRef.current = true;
      persistPlace(change.position.pageIndex);
    }
  }, [applyPosition, canCreditWords, doc, initialPlace, layoutValid, pages, persistPlace, restartFromBeginning]);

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
    litSentenceIdRef.current = null;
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
      void playAtRate(clipPlayer, wordMatch.clip, { rate: settingsRef.current.speed })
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
      tappedWordElementRef.current = element;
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
      // An estimate layout is read-only: no page turn, no Fin, no completion.
      if (!layoutValidRef.current) return;
      if (listeningRef.current) {
        stopListening();
      }
      flushSilentReadingTime();
      tappedWordElementRef.current = null;
      setTappedWord(null);
      lastSentenceIdRef.current = null;
      litSentenceIdRef.current = null;
      if (next >= pages.length) {
        showFinRef.current = true;
        finishedRef.current = true;
        setShowFin(true);
        bumpPageTurn("end");
        persistPlace(Math.max(0, pages.length - 1), true);
        progressStore.markRead(doc.id);
        return;
      }
      const prevPage = pageIndexRef.current;
      const clamped = Math.max(0, next);
      if (clamped !== prevPage) {
        pageCreditedMsRef.current = 0;
        bumpPageTurn(clamped > prevPage ? "end" : "start");
      }
      showFinRef.current = false;
      setShowFin(false);
      const turned = turnPosition(pages, {
        anchor: anchorRef.current,
        pageIndex: prevPage,
        litSentenceId: litSentenceIdRef.current,
      }, clamped);
      applyPosition(turned.position);
      persistPlace(turned.position.pageIndex);
      beginSilentReadingTime();
    },
    [
      applyPosition,
      beginSilentReadingTime,
      bumpPageTurn,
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
    if (showFinRef.current || !layoutValidRef.current) return;
    goToPage(pageIndex + 1);
  }, [goToPage, pageIndex]);

  const turnBackward = useCallback((): void => {
    if (!layoutValidRef.current) return;
    if (showFinRef.current) {
      const target = pageIndexRef.current;
      showFinRef.current = false;
      setShowFin(false);
      setTappedWord(null);
      tappedWordElementRef.current = null;
      bumpPageTurn("start");
      persistPlace(target);
      beginSilentReadingTime();
    } else if (pageIndex > 0) {
      goToPage(pageIndex - 1);
    }
  }, [beginSilentReadingTime, bumpPageTurn, goToPage, pageIndex, persistPlace]);

  const closeSettings = useCallback((): void => {
    setSettingsOpen(false);
    readerRef.current?.querySelector<HTMLElement>('[data-testid="reader-aa-button"]')?.focus();
  }, []);

  const handleKeyDown = useCallback(
    (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        if (settingsOpen) {
          event.preventDefault();
          closeSettings();
          return;
        }
        if (tappedWord !== null && !chaptersOpen) {
          event.preventDefault();
          const el = tappedWordElementRef.current;
          tappedWordElementRef.current = null;
          setTappedWord(null);
          if (el !== null && el.isConnected) el.focus();
          return;
        }
      }
      if (settingsOpen || chaptersOpen) return;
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
    [chaptersOpen, closeSettings, isRtl, settingsOpen, tappedWord, turnBackward, turnForward],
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
      tappedWordElementRef.current = null;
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

        // The active sentence outranks the anchor: its location in the layout as it is now.
        // While the layout is not valid the audio goes on, but the page and anchor wait for validity:
        // the lit sentence is remembered and resolved when the layout is valid again.
        if (!layoutValidRef.current) {
          litSentenceIdRef.current = sentenceId;
        }
        const started = !layoutValidRef.current ? null : playClipPosition(doc, pagesRef.current, {
          anchor: anchorRef.current,
          pageIndex: pageIndexRef.current,
          litSentenceId: litSentenceIdRef.current,
        }, sentenceId);
        if (started !== null) {
          const prevPage = pageIndexRef.current;
          if (started.position.pageIndex !== prevPage) {
            pageCreditedMsRef.current = 0;
            bumpPageTurn(started.position.pageIndex > prevPage ? "end" : "start");
          }
          applyPosition(started.position);
          if (started.anchorChanged) persistPlaceRef.current(started.position.pageIndex);
        }

        lastSentenceIdRef.current = item.sentence.id;
        setActiveSentence(item.sentence.text);
        const missing = await clipPlayer.preload([clipId]).catch(() => [] as readonly string[]);
        if (!isStillListening()) break;
        if (missing.includes(clipId)) continue;

        let played = false;
        try {
          played = await playAtRate(clipPlayer, clipId, { rate: settingsRef.current.speed });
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
        // The last sentence stays lit (and keeps its page on reflow) until the learner turns the page.
        beginSilentReadingTime();
      }
    }
  }, [
    beginSilentReadingTime,
    bumpPageTurn,
    clipPlayer,
    courseCatalog,
    applyPosition,
    doc,
    flushSilentReadingTime,
    progressStore,
    recordedSentences,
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

  const hasMultipleChapters = doc.chapters.length > 1;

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
          showChapters={hasMultipleChapters}
          onClose={handleClose}
          onOpenSettings={() => {
            if (settingsOpen) {
              closeSettings();
            } else {
              tappedWordElementRef.current = null;
              setTappedWord(null);
              setSettingsOpen(true);
            }
          }}
          onOpenChapters={() => {
            tappedWordElementRef.current = null;
            setTappedWord(null);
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
          <div className="library-reader-page">
            <div
              key={pageTurn.id}
              className="library-reader-turn"
              data-turn={pageTurn.id > 0 ? pageTurn.side : "none"}
              data-turn-id={String(pageTurn.id)}
            >
              {showFin ? (
                <ReaderFinPage
                  course={uiCourse}
                  title={doc.title}
                  onReadAgain={() => {
                    stopListening();
                    showFinRef.current = false;
                    setShowFin(false);
                    tappedWordElementRef.current = null;
                    setTappedWord(null);
                    pageCreditedMsRef.current = 0;
                    bumpPageTurn("start");
                    const restart = turnPosition(pages, {
                      anchor: anchorRef.current,
                      pageIndex: pageIndexRef.current,
                      litSentenceId: null,
                    }, 0);
                    applyPosition(restart.position);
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
                  litSentence={settings.lightUpSentence ? activeSentence : null}
                  selected={selectedSite}
                  onTapWord={handleTapWord}
                />
              ) : null}
            </div>
          </div>

          {tappedWord ? (
            <ReaderWordBubble
              word={tappedWord.word}
              meaning={tappedMeaning}
              course={uiCourse}
              isRtl={isRtl}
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
          pageCount={counterRef.current.count}
          pageIndex={counterRef.current.index}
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
          isRtl={isRtl}
          canListen={canListen}
          onChange={(next) => {
            setSettings(next);
            void saveReaderSettings(leerStorage, next).catch(() => undefined);
          }}
          onClose={closeSettings}
        />

        <NocheSheet
          open={chaptersOpen && hasMultipleChapters}
          title={ReaderTexts.chaptersTitle}
          closeLabel={ReaderTexts.close}
          onClose={() => {
            setChaptersOpen(false);
          }}
        >
          <div className="library-stack-gap">
            {doc.chapters.map((chapter, chapterIndex) => {
              const targetPage = firstPageOfChapter(pages, chapterIndex);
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
