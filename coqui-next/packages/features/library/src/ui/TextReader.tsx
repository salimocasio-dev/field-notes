import {
  type CSSProperties,
  type ReactElement,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import {
  type Language,
  type WordToken,
  addLearningMinutes,
  addedWordsOf,
  courseLanguage,
  languageTokens,
  playAtRate,
  stageMax,
} from "@coqui/contracts";
import {
  CourseText,
  type CourseLanguage,
  NocheIcon,
  NocheIconButton,
  NocheNextButton,
  NocheOutlineButton,
  NochePill,
  NocheScreen,
  NocheSheet,
  typeClass,
} from "@coqui/ui";
import {
  READER_LINE_SPACING_MULTIPLIER,
  type ReaderDocument,
  ReaderEarIndex,
  type ReaderFont,
  type ReaderSettings,
  ReaderWordMeanings,
  type WordMarkKind,
  loadReaderSettings,
  saveReaderSettings,
} from "../reader-model.ts";
import {
  type PageParagraphSlice,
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
  tracksReading,
} from "../reading.ts";
import { ReadingAudio } from "../reading-audio.ts";
import { useLibraryServices } from "../services.ts";
import { LibraryWording, ReaderTexts } from "../wording.ts";
import { ReaderSettingsSheet } from "./ReaderSettingsSheet.tsx";
import { WordMeaningBubble } from "./WordMeaningBubble.tsx";
import "./library.css";

export const SILENT_PAGE_IDLE_CAP_MS = 120_000;
const READER_LAYOUT_WIDTH = 560;
const READER_LAYOUT_HEIGHT = 620;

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

interface TextSegment {
  readonly text: string;
  readonly isWord: boolean;
  readonly startOffset: number;
  readonly tokenIndex: number;
}

function segmentSliceWords(
  sliceText: string,
  language: Language,
): { readonly segments: readonly TextSegment[]; readonly wordTokens: readonly WordToken[] } {
  const spans = languageTokens(language, sliceText);
  if (spans.length === 0) {
    return {
      segments: [{ text: sliceText, isWord: false, startOffset: 0, tokenIndex: -1 }],
      wordTokens: [],
    };
  }
  const segments: TextSegment[] = [];
  const wordTokens: WordToken[] = [];
  let cursor = 0;
  for (let i = 0; i < spans.length; i += 1) {
    const span = spans[i];
    if (span === undefined) continue;
    if (span.start > cursor) {
      segments.push({
        text: sliceText.slice(cursor, span.start),
        isWord: false,
        startOffset: cursor,
        tokenIndex: -1,
      });
    }
    const wordIdx = wordTokens.length;
    wordTokens.push(span);
    segments.push({
      text: span.text,
      isWord: true,
      startOffset: span.start,
      tokenIndex: wordIdx,
    });
    cursor = span.end;
  }
  if (cursor < sliceText.length) {
    segments.push({
      text: sliceText.slice(cursor),
      isWord: false,
      startOffset: cursor,
      tokenIndex: -1,
    });
  }
  return { segments, wordTokens };
}

function wordButtonClass(
  mark: WordMarkKind,
  underlineWords: boolean,
  isSelected: boolean,
): string {
  const classes = ["library-word-button"];
  if (underlineWords && mark === "learning") {
    classes.push("library-word-button--seen");
  } else if (underlineWords && mark === "neverHeard") {
    classes.push("library-word-button--new");
  }
  if (isSelected) {
    classes.push("library-word-button--tapped");
  }
  return classes.join(" ");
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

function ReaderSliceParagraph({
  slice,
  paragraph,
  chapterHeading,
  fontClass,
  course,
  language,
  earIndex,
  underlineWords,
  selectedKey,
  litSentence,
  onTapWord,
}: {
  readonly slice: PageParagraphSlice;
  readonly paragraph: ReaderParagraph;
  readonly chapterHeading: string | null;
  readonly fontClass: string;
  readonly course: CourseLanguage;
  readonly language: Language;
  readonly earIndex: ReaderEarIndex;
  readonly underlineWords: boolean;
  readonly selectedKey: string | null;
  readonly litSentence: string | null;
  readonly onTapWord: (
    word: string,
    paragraph: ReaderParagraph,
    charOffset: number,
  ) => void;
}): ReactElement {
  const sliceText = paragraph.text.slice(slice.charStart, slice.charEnd);
  const { segments, wordTokens } = useMemo(
    () => segmentSliceWords(sliceText, language),
    [language, sliceText],
  );
  const marks = useMemo(
    () => wordTokens.map((_, idx) => earIndex.markForTokenAt(wordTokens, idx)),
    [earIndex, wordTokens],
  );

  const sentenceLit =
    litSentence !== null && litSentence.length > 0 && sliceText.includes(litSentence);

  return (
    <div className="library-stack-gap">
      {chapterHeading ? (
        <CourseText
          course={course}
          type="bookTitle"
          as="h2"
          className="library-reader-chapter-head"
        >
          {chapterHeading}
        </CourseText>
      ) : null}
      <p
        className={`library-reader-paragraph ${fontClass} ${
          sentenceLit ? "library-reader-sentence--lit" : ""
        }`}
        translate="no"
      >
        {segments.map((seg, index) => {
          if (!seg.isWord) {
            return <span key={index}>{seg.text}</span>;
          }
          const mark = marks[seg.tokenIndex] ?? "none";
          const absoluteOffset = slice.charStart + seg.startOffset;
          const tapKey = `${String(slice.chapterIndex)}:${String(slice.paragraphIndex)}:${String(absoluteOffset)}`;
          const isSelected = selectedKey === tapKey;
          return (
            <button
              key={tapKey}
              type="button"
              className={wordButtonClass(mark, underlineWords, isSelected)}
              onClick={() => {
                onTapWord(seg.text, paragraph, absoluteOffset);
              }}
            >
              {seg.text}
            </button>
          );
        })}
      </p>
    </div>
  );
}

export function TextReader({
  document: doc,
  store,
  isCourseBook = false,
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

  const pages = useMemo<readonly ReaderPage[]>(
    () =>
      paginateDocument({
        doc,
        contentWidth: READER_LAYOUT_WIDTH,
        contentHeight: READER_LAYOUT_HEIGHT,
        settings,
        language: langObj,
      }),
    [doc, langObj, settings],
  );

  const initialPlace = useMemo(() => store.place(doc.id), [doc.id, store]);

  const [pageIndex, setPageIndex] = useState<number>(() => {
    if (initialPlace.finished) return 0;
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
  const [showFin, setShowFin] = useState(false);

  const [tappedWord, setTappedWord] = useState<{
    readonly word: string;
    readonly key: string;
    readonly sentence: string;
    readonly opensSentence: boolean;
  } | null>(null);
  const [tappedMeaning, setTappedMeaning] = useState<string | null>(null);
  const [keepTick, setKeepTick] = useState(0);

  const [listening, setListening] = useState(false);
  const [activeSentence, setActiveSentence] = useState<string | null>(null);
  const listeningRef = useRef(false);

  const currentAnchorRef = useRef({
    chapterIndex: initialPlace.chapterIndex ?? 0,
    paragraphIndex: initialPlace.paragraphIndex ?? 0,
    charOffset: initialPlace.charOffset ?? 0,
  });
  const dwellStartRef = useRef<number>(clock.nowMs());
  const carriedMsRef = useRef<number>(0);

  const flushSilentReadingTime = useCallback((): void => {
    const nowMs = clock.nowMs();
    const delta = Math.max(0, Math.min(SILENT_PAGE_IDLE_CAP_MS, nowMs - dwellStartRef.current));
    dwellStartRef.current = nowMs;
    const totalMs = carriedMsRef.current + delta;
    const wholeMinutes = Math.floor(totalMs / 60_000);
    carriedMsRef.current = totalMs - wholeMinutes * 60_000;
    if (wholeMinutes > 0) {
      addLearningMinutes(progressStore, wholeMinutes);
    }
  }, [clock, progressStore]);

  useEffect(() => {
    void store.markOpened(doc.id, clock.nowMs());
  }, [clock, doc.id, store]);

  useEffect(() => {
    return () => {
      listeningRef.current = false;
      void clipPlayer.stop();
      flushSilentReadingTime();
    };
  }, [clipPlayer, flushSilentReadingTime]);

  const currentPage = pages[Math.min(pageIndex, Math.max(0, pages.length - 1))];

  useEffect(() => {
    const firstSlice = currentPage?.slices[0];
    if (firstSlice) {
      currentAnchorRef.current = {
        chapterIndex: firstSlice.chapterIndex,
        paragraphIndex: firstSlice.paragraphIndex,
        charOffset: firstSlice.charStart,
      };
    }
  }, [currentPage]);

  useEffect(() => {
    const target = pageForAnchor(pages, currentAnchorRef.current);
    setPageIndex((prev) => (prev === target ? prev : target));
  }, [pages]);

  const documentWordsSet = useMemo(() => {
    const words = new Set<string>();
    for (const chapter of doc.chapters) {
      for (const paragraph of chapter.paragraphs) {
        const parts = readingKey(paragraph.text, langObj).split(" ");
        for (const p of parts) {
          if (p.length > 0) words.add(p);
        }
      }
    }
    return words;
  }, [doc.chapters, langObj]);

  const persistPlace = useCallback(
    (nextPage: number, finishedOverride?: boolean): void => {
      const clampedPage = Math.max(0, Math.min(nextPage, Math.max(0, pages.length - 1)));
      const anchorPage = pages[clampedPage];
      const firstSlice = anchorPage?.slices[0];
      const existing = store.place(doc.id);
      const trackWords = tracksReading(progressStore);
      const mergedWords = trackWords
        ? new Set([...existing.words, ...documentWordsSet])
        : existing.words;
      const place: ReadingPlace = makeReadingPlace({
        page: clampedPage,
        totalPages: Math.max(1, pages.length),
        chapterIndex: firstSlice?.chapterIndex ?? 0,
        paragraphIndex: firstSlice?.paragraphIndex ?? 0,
        charOffset: firstSlice?.charStart ?? 0,
        openedAt: clock.nowMs(),
        finished: finishedOverride ?? existing.finished,
        words: mergedWords,
      });
      void store.savePlace(doc.id, place);
    },
    [clock, doc.id, documentWordsSet, pages, progressStore, store],
  );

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

  useEffect(() => {
    let active = true;
    if (!tappedWord) {
      setTappedMeaning(null);
      return;
    }
    setTappedMeaning(wordMeanings.syncMeaningOf(tappedWord.word));
    void wordMeanings.lookupMeaning(tappedWord.word).then((resolved) => {
      if (active) setTappedMeaning(resolved);
    });
    return () => {
      active = false;
    };
  }, [tappedWord, wordMeanings]);

  const handleTapWord = useCallback(
    (word: string, paragraph: ReaderParagraph, charOffset: number) => {
      const key = readingKey(word, langObj);
      if (!key) return;
      const extracted = extractReaderSentence(paragraph, charOffset);
      const tapKey = `${String(pageIndex)}:${String(charOffset)}:${key}`;
      setTappedWord({
        word,
        key: tapKey,
        sentence: extracted.sentence,
        opensSentence: extracted.opensSentence,
      });
      const wordMatch = readingAudio.word(word);
      if (wordMatch) {
        void playAtRate(clipPlayer, wordMatch.clip, { rate: settings.speed }).catch(() => {
          // Audio errors do not block reading.
        });
      }
      haptics.tick();
    },
    [clipPlayer, haptics, langObj, pageIndex, readingAudio, settings.speed],
  );

  const goToPage = useCallback(
    (next: number) => {
      flushSilentReadingTime();
      setTappedWord(null);
      if (next >= pages.length) {
        setShowFin(true);
        persistPlace(Math.max(0, pages.length - 1), true);
        if (isCourseBook) {
          progressStore.markRead(doc.id);
        }
        return;
      }
      const clamped = Math.max(0, next);
      setShowFin(false);
      setPageIndex(clamped);
      persistPlace(clamped);
    },
    [
      doc.id,
      flushSilentReadingTime,
      isCourseBook,
      pages.length,
      persistPlace,
      progressStore,
    ],
  );

  const handleKeyDown = useCallback(
    (event: KeyboardEvent) => {
      const target = event.target;
      if (
        target instanceof HTMLInputElement ||
        target instanceof HTMLTextAreaElement
      ) {
        return;
      }
      if (event.key === "ArrowRight") {
        event.preventDefault();
        goToPage(pageIndex + 1);
      } else if (event.key === "ArrowLeft") {
        event.preventDefault();
        if (showFin) {
          setShowFin(false);
        } else if (pageIndex > 0) {
          goToPage(pageIndex - 1);
        }
      }
    },
    [goToPage, pageIndex, showFin],
  );

  useEffect(() => {
    window.addEventListener("keydown", handleKeyDown);
    return () => {
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [handleKeyDown]);

  const stopListening = useCallback(() => {
    listeningRef.current = false;
    setListening(false);
    setActiveSentence(null);
    void clipPlayer.stop();
  }, [clipPlayer]);

  const startListening = useCallback(async (): Promise<void> => {
    if (allLines.length === 0) return;
    listeningRef.current = true;
    setListening(true);
    const isStillListening = (): boolean => listeningRef.current;
    try {
      for (const line of allLines) {
        if (!isStillListening()) break;
        const clipId = line.clipId;
        if (clipId === undefined || clipId === null || clipId.length === 0) continue;
        setActiveSentence(settings.lightUpSentence ? line.text : null);
        try {
          await playAtRate(clipPlayer, clipId, { rate: settings.speed });
        } catch {
          // Skip broken audio clips without aborting playback.
        }
      }
    } finally {
      listeningRef.current = false;
      setListening(false);
      setActiveSentence(null);
    }
  }, [allLines, clipPlayer, settings.lightUpSentence, settings.speed]);

  const tappedWordClip = useMemo(() => {
    if (!tappedWord) return null;
    return readingAudio.word(tappedWord.word)?.clip ?? null;
  }, [readingAudio, tappedWord]);

  const tappedKeepState = useMemo(() => {
    if (keepTick < 0 || !tappedWord) return null;
    return wordKeeper.stateOf(tappedWord.word);
  }, [keepTick, tappedWord, wordKeeper]);

  const lineHeightRatio = READER_LINE_SPACING_MULTIPLIER[settings.spacing];
  const readerStyle: CSSProperties & {
    "--library-reader-font-size": string;
    "--library-reader-line-height": string;
  } = {
    "--library-reader-font-size": `${String(settings.bodyFontSize)}px`,
    "--library-reader-line-height": String(lineHeightRatio),
  };

  const progressRatio = showFin
    ? 1
    : pages.length > 0
      ? (pageIndex + 1) / pages.length
      : 1;
  const fontClass = fontTypeClass(settings.font);
  const themeClass = `library-reader--${settings.page}`;
  const canListen = doc.hasAudio && allLines.length > 0;

  return (
    <NocheScreen>
      <div
        className={`library-reader ${themeClass}`}
        data-testid={`book:${doc.id}`}
        style={readerStyle}
      >
        <header className="library-reader-topbar">
          <button
            type="button"
            className="noche-pressable noche-icon-button"
            data-testid="reader-close-button"
            aria-label={ReaderTexts.close}
            onClick={() => {
              stopListening();
              flushSilentReadingTime();
              onClose();
            }}
          >
            <NocheIcon icon="close" size={24} />
          </button>

          <div className="library-reader-track" aria-hidden="true">
            <div
              className="library-reader-track-fill"
              style={{ width: `${String(Math.round(progressRatio * 100))}%` }}
            />
          </div>

          <span
            className={`library-reader-counter ${typeClass("label")}`}
            data-testid="reader-page-counter"
          >
            {showFin
              ? LibraryWording.readerFin
              : ReaderTexts.pageCounter(pageIndex + 1, Math.max(1, pages.length))}
          </span>

          {doc.chapters.length > 1 ? (
            <NocheIconButton
              icon="chapters"
              label={ReaderTexts.chaptersTitle}
              onPress={() => {
                setChaptersOpen(true);
              }}
            />
          ) : null}

          {canListen ? (
            <NochePill
              label={listening ? ReaderTexts.pauseAction : ReaderTexts.listenAction}
              leading={<NocheIcon icon={listening ? "pause" : "play"} size={16} />}
              selected={listening}
              onPress={() => {
                if (listening) {
                  stopListening();
                } else {
                  void startListening();
                }
              }}
            />
          ) : null}

          <NochePill
            label={ReaderTexts.settingsButton}
            ariaLabel={ReaderTexts.textSize}
            onPress={() => {
              setSettingsOpen(true);
            }}
          />
        </header>

        <main className="library-reader-page">
          {showFin ? (
            <ReaderFinView
              course={uiCourse}
              title={doc.title}
              onReadAgain={() => {
                setShowFin(false);
                setPageIndex(0);
                persistPlace(0);
              }}
              onBackToLibrary={() => {
                flushSilentReadingTime();
                onClose();
              }}
            />
          ) : (
            <>
              {pageIndex === 0 ? (
                <CourseText course={uiCourse} type="bookTitle" as="h1">
                  {doc.title}
                </CourseText>
              ) : null}
              {currentPage?.slices.map((slice, idx) => {
                const chapter = doc.chapters[slice.chapterIndex];
                const paragraph = chapter?.paragraphs[slice.paragraphIndex];
                if (!chapter || !paragraph) return null;
                const showChapterHeading =
                  idx === 0 &&
                  currentPage.isChapterStart &&
                  slice.charStart === 0 &&
                  chapter.title.trim().length > 0 &&
                  doc.chapters.length > 1;
                return (
                  <ReaderSliceParagraph
                    key={`${String(slice.chapterIndex)}:${String(slice.paragraphIndex)}:${String(slice.charStart)}:${String(idx)}`}
                    slice={slice}
                    paragraph={paragraph}
                    chapterHeading={showChapterHeading ? chapter.title : null}
                    fontClass={fontClass}
                    course={uiCourse}
                    language={langObj}
                    earIndex={earIndex}
                    underlineWords={settings.underlineWords}
                    selectedKey={tappedWord?.key ?? null}
                    litSentence={activeSentence}
                    onTapWord={handleTapWord}
                  />
                );
              })}
            </>
          )}
        </main>

        {tappedWord ? (
          <WordMeaningBubble
            word={tappedWord.word}
            meaning={tappedMeaning}
            course={uiCourse}
            hasAudio={tappedWordClip !== null}
            canKeep={wordKeeper.canKeep}
            needsMeaning={wordKeeper.needsMeaning(tappedWord.word, tappedMeaning)}
            keepState={tappedKeepState}
            onPlayWord={() => {
              if (tappedWordClip) {
                void playAtRate(clipPlayer, tappedWordClip, {
                  rate: settings.speed,
                }).catch(() => {
                  // Ignore failed audio replay.
                });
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
            onDismiss={() => {
              setTappedWord(null);
            }}
          />
        ) : null}

        {!showFin ? (
          <footer className="library-reader-footer">
            <NocheOutlineButton
              label={ReaderTexts.previousPage}
              onPress={
                pageIndex > 0
                  ? () => {
                      goToPage(pageIndex - 1);
                    }
                  : undefined
              }
            />
            <span className={`library-reader-counter ${typeClass("label")}`}>
              {doc.chapters[currentPage?.chapterIndex ?? 0]?.title ??
                ReaderTexts.pageCounter(pageIndex + 1, Math.max(1, pages.length))}
            </span>
            <NocheOutlineButton
              label={
                pageIndex + 1 >= pages.length
                  ? ReaderTexts.finishBook
                  : ReaderTexts.nextPage
              }
              onPress={() => {
                goToPage(pageIndex + 1);
              }}
            />
          </footer>
        ) : null}

        <ReaderSettingsSheet
          open={settingsOpen}
          settings={settings}
          canListen={canListen}
          onChange={(next) => {
            setSettings(next);
            void saveReaderSettings(leerStorage, next);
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
