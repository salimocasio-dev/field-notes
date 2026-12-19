import {
  addedWordsOf,
  courseLanguage,
  editAddedWord,
  removeAddedWord,
  supportsAddedWords,
  type AddedWord,
  type ClipPlayer,
  type Clock,
  type CourseCatalog,
  type Haptics,
  type HeardLine,
  type PhoneVoice,
  type ProgressStore,
  type WordDictionary,
  type WordRecord,
} from '@coqui/contracts';
import {
  CourseText,
  NocheIcon,
  NocheOutlineButton,
  NocheSheet,
  NocheTextButton,
  typeClass,
} from '@coqui/ui';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ClipLoop, stopPhoneVoice } from './clip-loop.ts';
import { comesBack } from './text-rules.ts';
import { lookupSingleWordMeaning, soloClipOf } from './word-lookup.ts';
import {
  courseDirection,
  FieldLabel,
  GameChip,
  NocheCard,
  NocheField,
  NocheSectionLabel,
  NoteText,
  PhoneVoiceSpeaker,
  SpeakerButton,
  StageDots,
  TappableSentenceLine,
  TextAction,
  toCourseLanguage,
  WordPicture,
  WordTag,
  type WordImageUrl,
} from './word-parts.tsx';
import { defaultWordImageUrl, isValidWordAssetPath } from './word-pictures.ts';
import { WORDS_WORDING } from './wording.ts';
import { DEFAULT_STAGE_MAX, earReturnLine, ServingView, tracksReading } from './words-view.ts';

export interface WordSheetProps {
  readonly open: boolean;
  readonly onClose: () => void;
  readonly record: WordRecord;
  readonly picturePath: string | null;
  readonly lines: readonly HeardLine[];
  readonly stageMax?: number;
  readonly imageUrl?: WordImageUrl;
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly clips: ClipPlayer;
  readonly haptics: Haptics;
  readonly phoneVoice?: PhoneVoice | null;
  readonly wordDictionary?: WordDictionary | null;
}

function daysAgoLocal(addedAt: number, now: number): number {
  const a = new Date(addedAt);
  const b = new Date(now);
  const utcA = Date.UTC(a.getFullYear(), a.getMonth(), a.getDate());
  const utcB = Date.UTC(b.getFullYear(), b.getMonth(), b.getDate());
  return Math.round((utcB - utcA) / 864e5);
}

function originLine(added: AddedWord, nowMs: number): string {
  switch (added.source) {
    case 'video':
      return WORDS_WORDING.keptFromVideo(added.sourceTitle);
    case 'text':
      return WORDS_WORDING.keptFromText(added.sourceTitle);
    case 'typed':
    case 'migrated': {
      const days = daysAgoLocal(added.addedAt, nowMs);
      if (days <= 0) return WORDS_WORDING.typedToday;
      if (days === 1) return WORDS_WORDING.typedYesterday;
      return WORDS_WORDING.typedDaysAgo(days);
    }
  }
}

export function WordSheet({
  open,
  onClose,
  record,
  picturePath,
  lines,
  stageMax = DEFAULT_STAGE_MAX,
  imageUrl = defaultWordImageUrl,
  course,
  progress,
  clock,
  clips,
  haptics,
  phoneVoice = null,
  wordDictionary = null,
}: WordSheetProps) {
  const lang = courseLanguage(course);
  const courseLang = useMemo(() => toCourseLanguage(lang), [lang]);
  const dir = courseDirection(lang);

  const loop = useMemo(
    () => new ClipLoop({ clips, haptics, phoneVoice }),
    [clips, haptics, phoneVoice],
  );

  const [progressTick, setProgressTick] = useState(0);
  useEffect(() => {
    return progress.changes.subscribe(() => {
      setProgressTick((t) => t + 1);
    });
  }, [progress]);

  const serving = useMemo(
    () => new ServingView(course, progress, phoneVoice),
    [course, progress, phoneVoice, progressTick],
  );
  const added = useMemo(() => {
    if (!supportsAddedWords(progress)) return null;
    return addedWordsOf(progress).find((entry) => entry.word === record.w) ?? progress.addedWord(record.w);
  }, [progress, record.w, progressTick]);

  const courseWord = serving.serving?.courseWord(record.w) ?? null;
  const soloClip = soloClipOf(course, courseWord?.solo);
  const editable = added !== null && !serving.courseKnows(record.w);

  const staticMeaning = useMemo(() => {
    const courseMeaning = courseWord?.meaning?.trim();
    if (courseMeaning !== undefined && courseMeaning !== '') return courseMeaning;
    return added?.meaning ?? null;
  }, [courseWord, added]);

  const [dictMeaning, setDictMeaning] = useState<string | null>(null);
  const [meaningText, setMeaningText] = useState<string>(staticMeaning ?? '');
  const [confirmingRemove, setConfirmingRemove] = useState(false);

  const meaningTextRef = useRef(meaningText);
  meaningTextRef.current = meaningText;
  const removedRef = useRef(false);
  const closedRef = useRef(false);

  useEffect(() => {
    removedRef.current = false;
    closedRef.current = false;
    setConfirmingRemove(false);
    setMeaningText(staticMeaning ?? '');
    setDictMeaning(null);
  }, [record.w, staticMeaning]);

  useEffect(() => {
    if (editable || staticMeaning !== null) return undefined;
    let cancelled = false;
    void lookupSingleWordMeaning(wordDictionary, lang, record.w).then((found) => {
      if (!cancelled && found !== null) setDictMeaning(found);
    });
    return () => {
      cancelled = true;
    };
  }, [editable, staticMeaning, wordDictionary, lang, record.w]);

  const commitMeaning = useCallback(() => {
    if (removedRef.current || !editable || !supportsAddedWords(progress)) return;
    const stored = progress.addedWord(record.w)?.meaning ?? '';
    const trimmed = meaningTextRef.current.trim();
    if (trimmed === '') {
      meaningTextRef.current = stored;
      setMeaningText(stored);
      return;
    }
    if (trimmed === stored) return;
    editAddedWord(progress, record.w, { meaning: trimmed });
  }, [editable, progress, record.w]);

  useEffect(() => {
    return () => {
      loop.closed();
    };
  }, [loop]);

  useEffect(() => {
    return () => {
      commitMeaning();
    };
  }, [commitMeaning]);

  const handleClose = useCallback(() => {
    if (closedRef.current) return;
    closedRef.current = true;
    commitMeaning();
    loop.closed();
    stopPhoneVoice(phoneVoice);
    onClose();
  }, [commitMeaning, loop, phoneVoice, onClose]);

  const handleRemove = useCallback(() => {
    if (removedRef.current || !supportsAddedWords(progress)) return;
    removedRef.current = true;
    haptics.tick();
    removeAddedWord(progress, record.w);
    loop.closed();
    closedRef.current = true;
    onClose();
  }, [progress, haptics, record.w, loop, onClose]);

  const validPicture =
    picturePath !== null && isValidWordAssetPath(picturePath.trim()) ? picturePath.trim() : null;
  const [pictureFailed, setPictureFailed] = useState(false);
  useEffect(() => {
    setPictureFailed(false);
  }, [validPicture, record.w]);
  const showPicture = validPicture !== null && !pictureFailed;
  const nowMs = clock.nowMs();
  const earBack = earReturnLine({
    record,
    serves: serving.canServe(record.w),
    returnsInStory: serving.returnsInStory(record.w),
    nowMs,
  });
  const mouthBack =
    record.mouth.etapa === 0 && record.mouth.n === 0
      ? WORDS_WORDING.notSaidYet
      : comesBack(
          record.mouth.aparcada > nowMs &&
            (record.mouth.due === 0 ||
              !Number.isFinite(record.mouth.due) ||
              record.mouth.aparcada > record.mouth.due)
            ? record.mouth.aparcada
            : record.mouth.due,
          nowMs,
        );

  const showReadingRow = tracksReading(progress) && record.read !== null && record.read.etapa > 0;
  const readRecord = showReadingRow ? record.read : null;
  const readBack =
    readRecord === null
      ? ''
      : comesBack(
          readRecord.aparcada > nowMs &&
            (readRecord.due === 0 ||
              !Number.isFinite(readRecord.due) ||
              readRecord.aparcada > readRecord.due)
            ? readRecord.aparcada
            : readRecord.due,
          nowMs,
        );

  const displayedMeaning = staticMeaning ?? dictMeaning;
  const games = added === null ? [] : (serving.serving?.gamesFor(record.w) ?? []);

  const speaker =
    soloClip !== null ? (
      <SpeakerButton clipId={soloClip} loop={loop} />
    ) : loop.canSpeak(lang.recognitionLocale) ? (
      <PhoneVoiceSpeaker word={record.w} locale={lang.recognitionLocale} loop={loop} />
    ) : null;

  return (
    <NocheSheet open={open} title={record.w} titleCourse={courseLang} onClose={handleClose}>
      <div dir={dir} data-testid="word-sheet-body" className="words-sheet-stack">
        {added !== null && (
          <div className="words-sheet-origin">
            <WordTag label={WORDS_WORDING.youAddedThis} tone="listening" icon="plus" />
            <span className={`${typeClass('bodySmall')} words-note`}>
              {originLine(added, nowMs)}
            </span>
          </div>
        )}

        {showPicture ? (
          <div className="words-sheet-picture-wrap">
            <WordPicture
              path={validPicture}
              alt={record.w}
              imageUrl={imageUrl}
              size="large"
              onError={() => {
                setPictureFailed(true);
              }}
            />
            {speaker !== null && <div className="words-sheet-picture-speaker">{speaker}</div>}
          </div>
        ) : (
          <div data-testid="word-sheet-tile" className="words-sheet-tile">
            <span
              className={`${typeClass('bodySmall')} words-sheet-tile__caption${speaker === null ? ' words-sheet-tile__caption--centered' : ''}`}
            >
              {serving.courseKnows(record.w)
                ? WORDS_WORDING.noPictureYet
                : WORDS_WORDING.noPicture}
            </span>
            {speaker}
          </div>
        )}

        {editable ? (
          <div className="words-meaning-block">
            <FieldLabel text={WORDS_WORDING.yourMeaning} htmlFor="word-sheet-meaning-input" />
            <NocheField
              id="word-sheet-meaning-input"
              testId="word-sheet-meaning-field"
              semanticLabel={WORDS_WORDING.yourMeaning}
              value={meaningText}
              hint={WORDS_WORDING.meaningHint}
              dir="ltr"
              onChange={setMeaningText}
              onSubmit={commitMeaning}
              onBlur={commitMeaning}
            />
            <NoteText text={WORDS_WORDING.sheetMeaningNote} className="words-above-8" />
          </div>
        ) : (
          displayedMeaning !== null && (
            <div className="words-sheet-row words-sheet-row--means">
              <span className={`${typeClass('bodyLarge')} words-sheet-row__label`}>
                {WORDS_WORDING.means}
              </span>
              <span dir="ltr" className={`${typeClass('bodyLarge')} words-sheet-row__value`}>
                {displayedMeaning}
              </span>
            </div>
          )
        )}

        <div className="words-sheet-row">
          <span className={`${typeClass('bodyLarge')} words-sheet-row__label`}>
            {WORDS_WORDING.ear}
          </span>
          <StageDots skill={WORDS_WORDING.ear} stage={record.ear.etapa} max={stageMax} />
          {earBack !== '' && (
            <span
              data-testid="word-sheet-comes-back"
              className={`${typeClass('body')} words-sheet-row__back`}
            >
              {earBack}
            </span>
          )}
        </div>

        <div className="words-sheet-row">
          <span className={`${typeClass('bodyLarge')} words-sheet-row__label`}>
            {WORDS_WORDING.mouth}
          </span>
          <StageDots skill={WORDS_WORDING.mouth} stage={record.mouth.etapa} max={stageMax} />
          {mouthBack !== '' && (
            <span className={`${typeClass('body')} words-sheet-row__back`}>{mouthBack}</span>
          )}
        </div>

        {readRecord !== null && (
          <div className="words-sheet-row">
            <span className={`${typeClass('bodyLarge')} words-sheet-row__label`}>
              {WORDS_WORDING.reading}
            </span>
            <StageDots skill={WORDS_WORDING.reading} stage={readRecord.etapa} max={stageMax} />
            {readBack !== '' && (
              <span className={`${typeClass('body')} words-sheet-row__back`}>{readBack}</span>
            )}
          </div>
        )}

        <NoteText
          text={WORDS_WORDING.stageDotsLegend(stageMax)}
          testId="word-sheet-dots-legend"
          small
          className="words-sheet-legend"
        />

        {added !== null && added.sentence !== null && (
          <div className="words-sheet-section">
            <NocheSectionLabel text={WORDS_WORDING.itsSentence} bottomGap={12} />
            <NocheCard>
              <TappableSentenceLine
                text={added.sentence}
                targetWord={record.w}
                targetMeaning={displayedMeaning}
                language={lang}
                wordDictionary={wordDictionary}
                haptics={haptics}
              />
            </NocheCard>
          </div>
        )}

        {lines.length > 0 && (
          <div className="words-sheet-section">
            <NocheSectionLabel text={WORDS_WORDING.heardIn} bottomGap={12} />
            <NocheCard flush>
              {lines.map((line, index) => (
                <HeardLineRow
                  key={line.clipId}
                  line={line}
                  targetWord={record.w}
                  targetMeaning={displayedMeaning}
                  language={lang}
                  courseLang={courseLang}
                  wordDictionary={wordDictionary}
                  haptics={haptics}
                  loop={loop}
                  divided={index < lines.length - 1}
                />
              ))}
            </NocheCard>
          </div>
        )}

        {added !== null && games.length > 0 && (
          <div className="words-sheet-section">
            <NocheSectionLabel text={WORDS_WORDING.appearsIn} bottomGap={12} />
            <div className="words-sheet-chips">
              {games.map((game) => (
                <GameChip key={game} label={WORDS_WORDING.gameName(game)} />
              ))}
            </div>
            <NoteText text={WORDS_WORDING.gamesNote} className="words-above-12" />
          </div>
        )}

        {added !== null && (
          <div className="words-sheet-remove">
            {!confirmingRemove ? (
              <div className="words-add-center-action">
                <TextAction
                  testId="word-sheet-remove"
                  label={WORDS_WORDING.removeFromReview}
                  onPress={() => {
                    haptics.tick();
                    setConfirmingRemove(true);
                  }}
                />
              </div>
            ) : (
              <div className="words-remove-confirm">
                <p
                  lang="en"
                  className={`${typeClass('bodyLarge')} words-remove-confirm__question`}
                >
                  {WORDS_WORDING.removeQuestionPrefix}
                  <CourseText course={courseLang}>{record.w}</CourseText>
                  {WORDS_WORDING.removeQuestionSuffix}
                </p>
                <NoteText
                  text={editable ? WORDS_WORDING.removeBodyOwn : WORDS_WORDING.removeBodyCourse}
                  className="words-above-4"
                />
                <div data-testid="word-sheet-keep" className="words-remove-confirm__keep">
                  <NocheTextButton
                    label={WORDS_WORDING.keepIt}
                    onPress={() => {
                      haptics.tick();
                      setConfirmingRemove(false);
                    }}
                  />
                </div>
                <div data-testid="word-sheet-remove-confirm" className="words-remove-confirm__remove">
                  <NocheOutlineButton label={WORDS_WORDING.remove} onPress={handleRemove} />
                </div>
              </div>
            )}
          </div>
        )}
      </div>
    </NocheSheet>
  );
}

function HeardLineRow({
  line,
  targetWord,
  targetMeaning,
  language,
  courseLang,
  wordDictionary,
  haptics,
  loop,
  divided,
}: {
  readonly line: HeardLine;
  readonly targetWord: string;
  readonly targetMeaning: string | null;
  readonly language: ReturnType<typeof courseLanguage>;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly wordDictionary: WordDictionary | null;
  readonly haptics: Haptics;
  readonly loop: ClipLoop;
  readonly divided: boolean;
}) {
  const [playing, setPlaying] = useState(() => loop.playing === line.clipId);
  useEffect(() => {
    setPlaying(loop.playing === line.clipId);
    return loop.subscribe(() => {
      setPlaying(loop.playing === line.clipId);
    });
  }, [loop, line.clipId]);

  return (
    <div className={`words-heard-row${divided ? ' words-heard-row--divided' : ''}`}>
      <div className="words-heard-row__body">
        <TappableSentenceLine
          text={line.text}
          targetWord={targetWord}
          targetMeaning={targetMeaning}
          language={language}
          wordDictionary={wordDictionary}
          haptics={haptics}
        />
        <CourseText course={courseLang} type="bodySmall" className="words-heard-row__story">
          {line.storyTitle}
        </CourseText>
      </div>
      <button
        type="button"
        data-testid={`heard-line-play:${line.clipId}`}
        className="words-disc-button words-disc-button--chip"
        aria-label={WORDS_WORDING.playLineSemantic(line.text)}
        onClick={() => {
          loop.toggle(line.clipId);
        }}
      >
        <NocheIcon icon={playing ? 'pause' : 'play'} size={20} />
      </button>
    </div>
  );
}
