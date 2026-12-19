import {
  addedWordKey,
  courseLanguage,
  supportsAddedWords,
  type AppNavigator,
  type ClipPlayer,
  type Clock,
  type CourseCatalog,
  type Haptics,
  type HeardLine,
  type Language,
  type PhoneVoice,
  type ProgressStore,
  type WordDictionary,
  type WordRecord,
} from '@coqui/contracts';
import {
  CourseText,
  NocheIcon,
  NocheNextButton,
  NochePill,
  NocheScreen,
  NocheSheet,
  typeClass,
} from '@coqui/ui';
import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react';
import { AddBoxSheetBody } from './add-box.tsx';
import { stopPhoneVoice } from './clip-loop.ts';
import { skillFollowSide, WORDS_MOTION, type SkillFollowSide } from './motion.ts';
import {
  courseDirection,
  NocheBarChart,
  NocheCard,
  NocheSectionLabel,
  NocheSegmented,
  NocheStageBar,
  toCourseLanguage,
  type WordImageUrl,
} from './word-parts.tsx';
import { defaultWordImageUrl, wordPicturePathOf } from './word-pictures.ts';
import { WordSheet } from './word-sheet.tsx';
import { WORDS_WORDING } from './wording.ts';
import {
  buildWordsView,
  buildWordsViewSync,
  DEFAULT_STAGE_MAX,
  playedStories,
  reviewDoneLineFor,
  ServingView,
  skillViewOf,
  type WordRowEntry,
  type WordsSkill,
  type WordsView,
} from './words-view.ts';
import './words.css';

export interface WordsTabProps {
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly clips: ClipPlayer;
  readonly haptics: Haptics;
  readonly nav: AppNavigator;
  readonly phoneVoice?: PhoneVoice | null;
  readonly wordDictionary?: WordDictionary | null;
  readonly stageMax?: number;
  readonly initialSkill?: WordsSkill;
  readonly imageUrl?: WordImageUrl;
  readonly externalNotice?: { readonly id: number; readonly word: string } | null;
}

interface NoticeState {
  readonly id: number;
  readonly word: string;
  readonly tail: string;
}

interface WordSheetTarget {
  readonly record: WordRecord;
  readonly picturePath: string | null;
  readonly lines: readonly HeardLine[];
}

function localDateTuple(ms: number): readonly [number, number, number] {
  const date = new Date(ms);
  return [date.getFullYear(), date.getMonth(), date.getDate()];
}

function sameDateTuple(
  a: readonly [number, number, number] | null,
  b: readonly [number, number, number],
): boolean {
  return a !== null && a[0] === b[0] && a[1] === b[1] && a[2] === b[2];
}

export function WordsTab({
  course,
  progress,
  clock,
  clips,
  haptics,
  nav,
  phoneVoice = null,
  wordDictionary = null,
  stageMax,
  initialSkill = 'listening',
  imageUrl = defaultWordImageUrl,
  externalNotice = null,
}: WordsTabProps) {
  const [view, setView] = useState<WordsView | null>(null);
  const [skill, setSkill] = useState<WordsSkill>(initialSkill);
  const [notice, setNotice] = useState<NoticeState | null>(null);
  const [addOpen, setAddOpen] = useState(false);
  const [wordSheet, setWordSheet] = useState<WordSheetTarget | null>(null);
  // The side the list slides in from after a skill change: null until the first change.
  const [follow, setFollow] = useState<SkillFollowSide | null>(null);
  const skillRef = useRef(skill);
  skillRef.current = skill;

  const genRef = useRef(0);
  const loadedDateRef = useRef<readonly [number, number, number] | null>(null);
  const noticeCountRef = useRef(0);
  const noticeTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const midnightTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const openingWordRef = useRef(false);
  const lastExternalNoticeIdRef = useRef(0);
  const pendingAddResultRef = useRef<{ added: string | null; see: string | null }>({
    added: null,
    see: null,
  });

  const load = useCallback(async () => {
    const myGen = ++genRef.current;
    const loadedDate = localDateTuple(clock.nowMs());
    const nextView = await buildWordsView(
      { course, progress, clock, phoneVoice },
      stageMax !== undefined ? { stageMax } : {},
    );
    if (myGen !== genRef.current) return;
    loadedDateRef.current = loadedDate;
    setView(nextView);
    setSkill((prev) => (!nextView.tracksReading && prev === 'reading' ? 'listening' : prev));
  }, [course, progress, clock, phoneVoice, stageMax]);

  const scheduleMidnightRefresh = useCallback(() => {
    if (midnightTimerRef.current !== null) clearTimeout(midnightTimerRef.current);
    const now = new Date(clock.nowMs());
    const nextMidnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
    const delta = nextMidnight.getTime() - now.getTime();
    const wait =
      delta < 0 ? WORDS_MOTION.midnightMarginMs : delta + WORDS_MOTION.midnightMarginMs;
    midnightTimerRef.current = setTimeout(() => {
      void load();
      scheduleMidnightRefresh();
    }, wait);
  }, [clock, load]);

  useEffect(() => {
    void load();
    scheduleMidnightRefresh();
    const unsubscribe = progress.changes.subscribe(() => {
      void load();
    });
    const handleVisibility = (): void => {
      if (document.visibilityState !== 'visible') return;
      if (!sameDateTuple(loadedDateRef.current, localDateTuple(clock.nowMs()))) {
        void load();
      }
      scheduleMidnightRefresh();
    };
    document.addEventListener('visibilitychange', handleVisibility);
    return () => {
      unsubscribe();
      document.removeEventListener('visibilitychange', handleVisibility);
      if (midnightTimerRef.current !== null) clearTimeout(midnightTimerRef.current);
      if (noticeTimerRef.current !== null) clearTimeout(noticeTimerRef.current);
    };
  }, [load, scheduleMidnightRefresh, progress, clock]);

  const openWord = useCallback(
    async (word: string) => {
      haptics.tick();
      const record = progress.word(word);
      if (record === null || openingWordRef.current) return;
      openingWordRef.current = true;
      try {
        try {
          void clips.stop().catch(() => undefined);
        } catch {
          // Best effort stop.
        }
        stopPhoneVoice(phoneVoice);
        const picturePath = wordPicturePathOf(course, word);
        const lines = await course
          .linesWith(word, playedStories(course, progress))
          .catch(() => [] as readonly HeardLine[]);
        setWordSheet({ record, picturePath, lines });
      } finally {
        openingWordRef.current = false;
      }
    },
    [haptics, progress, clips, phoneVoice, course],
  );

  const showNotice = useCallback(
    (word: string) => {
      const freshView = buildWordsViewSync(
        { course, progress, clock, phoneVoice },
        stageMax !== undefined ? { stageMax } : {},
      );
      const key = addedWordKey(word);
      const entry = freshView.listening.rows.find((row) => addedWordKey(row.record.w) === key);
      const today = entry !== undefined && entry.bucket === 'today';
      const shown = entry?.record.w ?? word;
      let tail: string;
      if (today) {
        tail = WORDS_WORDING.noticeInReviewTail;
      } else {
        const serving = new ServingView(course, progress, phoneVoice);
        const story = !serving.canServe(shown) && serving.returnsInStory(shown);
        tail = WORDS_WORDING.noticeInWordsTail + (story ? WORDS_WORDING.noticeStoryTail : '');
      }
      if (noticeTimerRef.current !== null) clearTimeout(noticeTimerRef.current);
      noticeCountRef.current += 1;
      setNotice({ id: noticeCountRef.current, word: shown, tail });
      noticeTimerRef.current = setTimeout(() => {
        setNotice(null);
      }, WORDS_MOTION.noticeHoldMs);
    },
    [course, progress, clock, phoneVoice, stageMax],
  );

  const handleOpenAdd = useCallback(() => {
    if (!supportsAddedWords(progress) || addOpen) return;
    haptics.tick();
    pendingAddResultRef.current = { added: null, see: null };
    setAddOpen(true);
  }, [progress, addOpen, haptics]);

  const handleCloseAdd = useCallback(() => {
    setAddOpen(false);
    const { added, see } = pendingAddResultRef.current;
    pendingAddResultRef.current = { added: null, see: null };
    if (added !== null) showNotice(added);
    if (see !== null) void openWord(see);
  }, [showNotice, openWord]);

  const handleReview = useCallback(
    (practice: boolean) => {
      haptics.tick();
      nav.go({ type: 'reviewRoute', practice });
    },
    [haptics, nav],
  );

  const handleOpenTab = useCallback(
    (tab: 'speak' | 'library') => {
      haptics.tick();
      nav.go({ type: 'tabRoute', tab });
    },
    [haptics, nav],
  );

  const changeSkill = useCallback((nextSkill: WordsSkill) => {
    if (nextSkill === skillRef.current) return;
    setFollow(skillFollowSide(skillRef.current, nextSkill));
    skillRef.current = nextSkill;
    setSkill(nextSkill);
  }, []);

  useEffect(() => {
    if (externalNotice === null || externalNotice.id === lastExternalNoticeIdRef.current) return;
    lastExternalNoticeIdRef.current = externalNotice.id;
    changeSkill('listening');
    showNotice(externalNotice.word);
  }, [externalNotice, changeSkill, showNotice]);

  const handleSelectSkill = useCallback(
    (nextSkill: WordsSkill) => {
      if (nextSkill === skillRef.current) return;
      haptics.tick();
      changeSkill(nextSkill);
    },
    [changeSkill, haptics],
  );

  const lang = courseLanguage(course);
  const courseLang = useMemo(() => toCourseLanguage(lang), [lang]);
  const dir = courseDirection(lang);
  const canAddWords = supportsAddedWords(progress);

  if (view === null) {
    return (
      <NocheScreen className="words-screen">
        <div dir={dir} data-testid="words-tab" className="words-root" />
      </NocheScreen>
    );
  }

  const effectiveSkill: WordsSkill =
    !view.tracksReading && skill === 'reading' ? 'listening' : skill;
  const skillView = skillViewOf(view, effectiveSkill);
  const b = skillView.buckets;
  const dueLabel = WORDS_WORDING.dueTodayLabel(skillView.dueToday);
  const dueCardAction: { readonly onPress: () => void; readonly semanticLabel: string } | null =
    effectiveSkill === 'listening'
      ? view.hasReviewDue && skillView.dueToday > 0
        ? {
            onPress: () => {
              handleReview(false);
            },
            semanticLabel: WORDS_WORDING.dueCardSemanticLabel(skillView.dueToday),
          }
        : null
      : effectiveSkill === 'speaking'
        ? view.speaking.dueToday > 0
          ? {
              onPress: () => {
                handleOpenTab('speak');
              },
              semanticLabel: WORDS_WORDING.speakingDueCardSemanticLabel(skillView.dueToday),
            }
          : null
        : view.reading.dueToday > 0
          ? {
              onPress: () => {
                handleOpenTab('library');
              },
              semanticLabel: WORDS_WORDING.readingDueCardSemanticLabel(skillView.dueToday),
            }
          : null;
  const chartHeading = WORDS_WORDING.chartHeading(skillView.totalWords);
  const chartSemanticLabel = WORDS_WORDING.chartSemanticLabel(b);

  const skillOptions: readonly { readonly value: WordsSkill; readonly label: string }[] = [
    { value: 'listening', label: WORDS_WORDING.listening },
    { value: 'speaking', label: WORDS_WORDING.speaking },
    ...(view.tracksReading ? [{ value: 'reading', label: WORDS_WORDING.reading } as const] : []),
  ];

  const showDoneLine =
    effectiveSkill === 'listening'
      ? !view.hasReviewDue
      : effectiveSkill === 'speaking'
        ? view.speaking.dueToday === 0
        : view.reading.dueToday === 0;

  const footerCta: {
    readonly testId: string;
    readonly label: string;
    readonly onPress: () => void;
  } | null =
    effectiveSkill === 'listening'
      ? view.hasReviewDue
        ? {
            testId: 'words-review-button',
            label: WORDS_WORDING.startReview,
            onPress: () => {
              handleReview(false);
            },
          }
        : view.hasReviewWords
          ? {
              testId: 'words-practice-button',
              label: WORDS_WORDING.practiceNow,
              onPress: () => {
                handleReview(true);
              },
            }
          : null
      : effectiveSkill === 'speaking'
        ? view.speaking.dueToday > 0 || view.speaking.rows.length > 0
          ? {
              testId: 'words-speaking-button',
              label: WORDS_WORDING.practiceSpeaking,
              onPress: () => {
                handleOpenTab('speak');
              },
            }
          : null
        : view.reading.dueToday > 0 || view.reading.rows.length > 0
          ? {
              testId: 'words-reading-button',
              label: WORDS_WORDING.practiceReading,
              onPress: () => {
                handleOpenTab('library');
              },
            }
          : null;

  return (
    <NocheScreen className="words-screen">
      <div dir={dir} data-testid="words-tab" className="words-root">
        <div className="words-body">
          <div className="words-scroll">
            <WordsHeader
              lang={lang}
              courseLang={courseLang}
              onAddTap={canAddWords ? handleOpenAdd : undefined}
            />

            <div className="words-section">
              <NocheCard
                testId="words-due-card"
                onPress={dueCardAction?.onPress}
                semanticLabel={dueCardAction?.semanticLabel}
              >
                <div className="words-due-card__row">
                  <span
                    data-testid="words-due-count"
                    className={`${typeClass('bigNumber')} words-due-card__count`}
                  >
                    {skillView.dueToday}
                  </span>
                  <span className={`${typeClass('row')} words-due-card__label`}>{dueLabel}</span>
                </div>
              </NocheCard>
            </div>

            <div className="words-section words-section--chart">
              <NocheSectionLabel text={chartHeading} />
              <NocheBarChart
                semanticLabel={chartSemanticLabel}
                items={[
                  { label: WORDS_WORDING.bucketToday, value: b.today, highlighted: true },
                  { label: WORDS_WORDING.bucketTomorrow, value: b.tomorrow },
                  { label: WORDS_WORDING.bucketThreeDays, value: b.threeDays },
                  { label: WORDS_WORDING.bucketThisWeek, value: b.thisWeek },
                  { label: WORDS_WORDING.bucketLater, value: b.later },
                ]}
              />
            </div>

            <div className="words-section words-section--segmented">
              <NocheSegmented
                semanticLabel={WORDS_WORDING.skillSwitchSemanticLabel}
                selected={effectiveSkill}
                onChanged={handleSelectSkill}
                options={skillOptions}
                dir={dir}
              />
            </div>

            <div
              key={effectiveSkill}
              data-testid="words-list"
              className={`words-list${follow !== null ? ` words-list--follow-${follow}` : ''}`}
              style={
                { '--words-follow-distance': `${String(WORDS_MOTION.skillListDistancePx)}px` } as CSSProperties
              }
            >
              {skillView.rows.length === 0 ? (
                <p className={`${typeClass('body')} words-empty`}>
                  {effectiveSkill === 'listening'
                    ? WORDS_WORDING.emptyListening
                    : effectiveSkill === 'speaking'
                      ? WORDS_WORDING.emptySpeaking
                      : WORDS_WORDING.emptyReading}
                </p>
              ) : (
                <div className="words-section">
                  <p
                    data-testid="words-stage-legend"
                    className={`${typeClass('bodySmall')} words-list-legend`}
                  >
                    {WORDS_WORDING.stageBarLegend(view.stageMax)}
                  </p>
                  {skillView.rows.map((entry, index) => (
                    <WordRow
                      key={entry.record.w}
                      entry={entry}
                      stageMax={view.stageMax}
                      courseLang={courseLang}
                      divided={index < skillView.rows.length - 1}
                      onTap={() => void openWord(entry.record.w)}
                    />
                  ))}
                </div>
              )}
            </div>
          </div>

            {notice !== null && (
              <div
                key={notice.id}
                role="status"
                data-testid="words-notice"
                className="words-notice"
              >
                <span className="words-notice__disc" aria-hidden="true">
                  <NocheIcon icon="check" size={16} />
                </span>
                <p className={`${typeClass('body')} words-notice__text`}>
                  <CourseText course={courseLang} className="words-strong">
                    {notice.word}
                  </CourseText>
                  <span>{notice.tail}</span>
                </p>
              </div>
            )}
        </div>

        <div className="words-footer">
          {showDoneLine && (
            <p
              data-testid="words-review-done"
              className={`${typeClass('row')} words-done-line`}
            >
              {reviewDoneLineFor(view, effectiveSkill)}
            </p>
          )}
          {footerCta !== null && (
            <div data-testid={footerCta.testId}>
              <NocheNextButton label={footerCta.label} onPress={footerCta.onPress} />
            </div>
          )}
        </div>

        <NocheSheet open={addOpen} title={WORDS_WORDING.addSheetTitle} onClose={handleCloseAdd}>
          <AddBoxSheetBody
            course={course}
            progress={progress}
            clock={clock}
            clips={clips}
            haptics={haptics}
            phoneVoice={phoneVoice}
            wordDictionary={wordDictionary}
            close={handleCloseAdd}
            onAdded={(word) => {
              pendingAddResultRef.current.added = word;
              changeSkill('listening');
            }}
            onSee={(word) => {
              pendingAddResultRef.current.see = word;
            }}
            imageUrl={imageUrl}
          />
        </NocheSheet>

        {wordSheet !== null && (
          <WordSheet
            open
            onClose={() => {
              setWordSheet(null);
            }}
            record={wordSheet.record}
            picturePath={wordSheet.picturePath}
            lines={wordSheet.lines}
            stageMax={view.stageMax || stageMax || DEFAULT_STAGE_MAX}
            imageUrl={imageUrl}
            course={course}
            progress={progress}
            clock={clock}
            clips={clips}
            haptics={haptics}
            phoneVoice={phoneVoice}
            wordDictionary={wordDictionary}
          />
        )}
      </div>
    </NocheScreen>
  );
}

function WordsHeader({
  lang,
  courseLang,
  onAddTap,
}: {
  readonly lang: Language;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly onAddTap?: (() => void) | undefined;
}) {
  return (
    <header className="words-header">
      <div className="words-header__titles">
        <span className={`${typeClass('label')} words-header__lang`}>
          {lang.englishName.toUpperCase()}
        </span>
        <CourseText course={courseLang} as="h1" type="pageTitle" className="words-header__title">
          {WORDS_WORDING.screenTitleFor(lang)}
        </CourseText>
      </div>
      {onAddTap !== undefined && (
        <div dir="ltr" data-testid="words-add-pill">
          <NochePill label={WORDS_WORDING.addPillLabel} onPress={onAddTap} />
        </div>
      )}
    </header>
  );
}

export function WordRow({
  entry,
  stageMax,
  courseLang,
  divided,
  onTap,
}: {
  readonly entry: WordRowEntry;
  readonly stageMax: number;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly divided: boolean;
  readonly onTap: () => void;
}) {
  const semanticLabel = WORDS_WORDING.wordRowSemanticLabel({
    word: entry.record.w,
    dueLine: entry.dueLine,
    stage: entry.stage,
    stageMax,
  });

  return (
    <button
      type="button"
      data-testid={`word-row:${entry.record.w}`}
      aria-label={semanticLabel}
      className={`words-row${divided ? ' words-row--divided' : ''}`}
      onClick={onTap}
    >
      <span className="words-row__main">
        <CourseText course={courseLang} type="row" className="words-row__word">
          {entry.record.w}
        </CourseText>
        {entry.dueLine !== '' && (
          <span
            className={`${typeClass('bodySmall')} words-row__due${entry.isDueToday ? ' words-row__due--today' : ''}`}
          >
            {entry.dueLine}
          </span>
        )}
      </span>
      <NocheStageBar stage={entry.stage} max={stageMax} />
    </button>
  );
}
