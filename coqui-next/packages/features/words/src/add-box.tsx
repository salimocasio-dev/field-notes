import {
  addAddedWord,
  addedWordKey,
  courseLanguage,
  makeAddedWord,
  stageMax as storeStageMax,
  supportsAddedWords,
  type AppNavigator,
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
  NocheNextButton,
  NocheOutlineButton,
  NocheSheet,
  typeClass,
} from '@coqui/ui';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ClipLoop, stopPhoneVoice } from './clip-loop.ts';
import {
  dictionaryForCourse,
  formatDictionaryAutofill,
  lookUpWord,
  type WordLookup,
} from './word-lookup.ts';
import {
  courseDirection,
  FieldLabel,
  NocheCard,
  NocheField,
  NoteText,
  PhoneVoiceSpeaker,
  SpeakerButton,
  TextAction,
  toCourseLanguage,
  WordPicture,
  WordTag,
  type WordImageUrl,
} from './word-parts.tsx';
import { defaultWordImageUrl, isValidWordAssetPath, wordPicturePathOf } from './word-pictures.ts';
import { WordSheet } from './word-sheet.tsx';
import { WORDS_WORDING } from './wording.ts';
import { playedStories } from './words-view.ts';

export interface AddBoxSheetBodyProps {
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly clips: ClipPlayer;
  readonly haptics: Haptics;
  readonly phoneVoice?: PhoneVoice | null;
  readonly wordDictionary?: WordDictionary | null;
  readonly close: () => void;
  readonly onAdded: (word: string) => void;
  readonly onSee: (word: string) => void;
  readonly imageUrl?: WordImageUrl;
}

export function AddBoxSheetBody({
  course,
  progress,
  clock,
  clips,
  haptics,
  phoneVoice = null,
  wordDictionary = null,
  close,
  onAdded,
  onSee,
  imageUrl = defaultWordImageUrl,
}: AddBoxSheetBodyProps) {
  const lang = courseLanguage(course);
  const courseLang = useMemo(() => toCourseLanguage(lang), [lang]);
  const [wordText, setWordText] = useState('');
  const [meaningText, setMeaningText] = useState('');
  const [asTyped, setAsTyped] = useState(false);
  const [meaningEdited, setMeaningEdited] = useState(false);
  const [settledDictKey, setSettledDictKey] = useState<string | null>(null);
  const [, setProgressTick] = useState(0);

  const meaningInputRef = useRef<HTMLInputElement>(null);
  const mountedRef = useRef(true);
  const addingRef = useRef(false);
  const dictReqRef = useRef(0);
  const lastDictKeyRef = useRef<string | null>(null);
  const meaningEditedRef = useRef(false);
  const meaningFromDictRef = useRef(false);
  const lastWordRef = useRef('');

  const loop = useMemo(
    () => new ClipLoop({ clips, haptics, phoneVoice }),
    [clips, haptics, phoneVoice],
  );

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  useEffect(() => {
    return () => {
      loop.closed();
    };
  }, [loop]);

  useEffect(() => {
    return progress.changes.subscribe(() => {
      setProgressTick((t) => t + 1);
    });
  }, [progress]);

  const lookup = lookUpWord({ course, progress, clock, phoneVoice }, wordText, { asTyped });
  const lookupKind = lookup.kind;
  const unknownWord = lookup.kind === 'unknown' ? lookup.word : null;
  const dict = dictionaryForCourse(wordDictionary, lang);
  const dictKey =
    lookupKind === 'unknown' && unknownWord !== null
      ? `${lang.code}:${addedWordKey(unknownWord)}`
      : null;
  const lookupPending =
    dictKey !== null && dict !== null && !meaningEdited && settledDictKey !== dictKey;

  useEffect(() => {
    if (lookupKind !== 'unknown' || unknownWord === null) {
      dictReqRef.current += 1;
      lastDictKeyRef.current = null;
      setSettledDictKey(null);
      if (meaningFromDictRef.current) {
        meaningFromDictRef.current = false;
        setMeaningText('');
      }
      return;
    }

    const nextDictKey = `${lang.code}:${addedWordKey(unknownWord)}`;
    if (nextDictKey === lastDictKeyRef.current) {
      if (meaningEditedRef.current) {
        setSettledDictKey(nextDictKey);
      }
      return;
    }
    lastDictKeyRef.current = nextDictKey;
    dictReqRef.current += 1;
    if (meaningFromDictRef.current) {
      meaningFromDictRef.current = false;
      setMeaningText('');
    }
    const isMeaningEdited = (): boolean => meaningEditedRef.current;
    if (isMeaningEdited()) {
      setSettledDictKey(nextDictKey);
      return;
    }

    const courseDict = dictionaryForCourse(wordDictionary, lang);
    if (courseDict === null) return;

    const req = dictReqRef.current;
    const targetWord = unknownWord;
    void (async () => {
      try {
        const results = await courseDict.lookup(targetWord);
        if (
          !mountedRef.current ||
          addingRef.current ||
          req !== dictReqRef.current ||
          isMeaningEdited()
        ) {
          return;
        }
        const formatted = formatDictionaryAutofill(targetWord, results);
        if (formatted === null) return;
        meaningFromDictRef.current = true;
        setMeaningText(formatted);
      } catch {
        // Offline dictionary lookup failures leave the field empty.
      } finally {
        if (mountedRef.current && req === dictReqRef.current) {
          setSettledDictKey(nextDictKey);
        }
      }
    })();
  }, [lookupKind, unknownWord, wordDictionary, lang]);

  if (!supportsAddedWords(progress)) return null;

  const handleWordChanged = (next: string): void => {
    if (loop.isActive) loop.stopNow();
    const nowChars = Array.from(next.trim().toLowerCase());
    const beforeChars = Array.from(lastWordRef.current.trim().toLowerCase());
    if (
      nowChars.length === 0 ||
      (beforeChars.length > 0 && nowChars[0] !== beforeChars[0])
    ) {
      setMeaningText('');
      meaningEditedRef.current = false;
      setMeaningEdited(false);
      meaningFromDictRef.current = false;
    } else if (meaningText.trim() === '') {
      meaningEditedRef.current = false;
      setMeaningEdited(false);
    }
    lastWordRef.current = next;
    setAsTyped(false);
    setWordText(next);
  };

  const handleMeaningChanged = (next: string): void => {
    meaningEditedRef.current = true;
    setMeaningEdited(true);
    meaningFromDictRef.current = false;
    dictReqRef.current += 1;
    if (dictKey !== null) setSettledDictKey(dictKey);
    setMeaningText(next);
  };

  const handleAdd = (currentLookup: WordLookup): void => {
    if (addingRef.current || !supportsAddedWords(progress)) return;
    let word: string;
    let meaning: string | null = null;
    if (currentLookup.kind === 'known') {
      word = currentLookup.word;
    } else if (currentLookup.kind === 'unknown') {
      word = currentLookup.word;
      const trimmed = meaningText.trim();
      if (trimmed === '') return;
      meaning = trimmed;
    } else {
      return;
    }

    addingRef.current = true;
    haptics.tick();
    if (loop.isActive) loop.stopNow();
    const stored = addAddedWord(
      progress,
      makeAddedWord({
        word,
        meaning,
        source: 'typed',
        addedAt: clock.nowMs(),
      }),
    );
    onAdded(stored.word);
    close();
  };

  const handleSee = (word: string): void => {
    haptics.tick();
    if (loop.isActive) loop.stopNow();
    onSee(word);
    close();
  };

  const handleSubmitWord = (): void => {
    if (lookup.kind === 'known') {
      handleAdd(lookup);
    } else if (lookup.kind === 'unknown') {
      meaningInputRef.current?.focus();
    }
  };

  const suggested =
    (lookup.kind === 'known' || lookup.kind === 'already') && lookup.suggested;
  const typedCollapsed = wordText.trim().replace(/\s+/g, ' ');
  const canSubmit =
    lookup.kind === 'known' ||
    (lookup.kind === 'unknown' && meaningText.trim() !== '');

  return (
    <div className="words-add-body">
      <div className="words-add-field">
        <FieldLabel
          text={WORDS_WORDING.wordFieldLabel(lang.englishName)}
          htmlFor="add-word-input"
        />
        <NocheField
          id="add-word-input"
          testId="add-word-field"
          semanticLabel={WORDS_WORDING.wordFieldLabel(lang.englishName)}
          value={wordText}
          dir={courseDirection(lang)}
          lang={lang.code}
          script={lang.script}
          onChange={handleWordChanged}
          onSubmit={handleSubmitWord}
        />
      </div>

      {lookup.kind === 'empty' && <NoteText text={WORDS_WORDING.addEmptyNote} />}

      {lookup.kind === 'known' && (
        <AddLookupKnownSection
          lookup={lookup}
          lang={lang}
          courseLang={courseLang}
          loop={loop}
          imageUrl={imageUrl}
        />
      )}

      {lookup.kind === 'unknown' && (
        <AddLookupUnknownSection
          word={lookup.word}
          lang={lang}
          courseLang={courseLang}
          meaningText={meaningText}
          meaningInputRef={meaningInputRef}
          loop={loop}
          onMeaningChanged={handleMeaningChanged}
          onSubmit={() => {
            handleAdd(lookup);
          }}
        />
      )}

      {lookup.kind === 'already' && (
        <AddLookupAlreadySection
          lookup={lookup}
          lang={lang}
          courseLang={courseLang}
          loop={loop}
          imageUrl={imageUrl}
          onSee={handleSee}
        />
      )}

      {lookup.kind !== 'already' && (
        <div data-testid="add-submit" className="words-add-submit">
          <NocheNextButton
            label={WORDS_WORDING.addToReview}
            onPress={
              canSubmit
                ? () => {
                    handleAdd(lookup);
                  }
                : undefined
            }
          />
        </div>
      )}

      {lookup.kind === 'unknown' && meaningText.trim() === '' && !lookupPending && (
        <NoteText text={WORDS_WORDING.needMeaning} className="words-above-8" />
      )}

      {suggested && (
        <div className="words-add-center-action">
          <TextAction
            testId="add-use-typed"
            label={WORDS_WORDING.useTyped(typedCollapsed)}
            onPress={() => {
              haptics.tick();
              if (loop.isActive) loop.stopNow();
              setAsTyped(true);
            }}
          />
        </div>
      )}
    </div>
  );
}

function AddLookupKnownSection({
  lookup,
  lang,
  courseLang,
  loop,
  imageUrl,
}: {
  readonly lookup: Extract<WordLookup, { readonly kind: 'known' }>;
  readonly lang: ReturnType<typeof courseLanguage>;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly loop: ClipLoop;
  readonly imageUrl: WordImageUrl;
}) {
  const validPath =
    lookup.picturePath !== null && isValidWordAssetPath(lookup.picturePath.trim())
      ? lookup.picturePath.trim()
      : null;
  const note = WORDS_WORDING.courseBrings({
    meaning: lookup.meaning !== null,
    picture: validPath !== null,
    sound: lookup.soloClip !== null,
  });

  return (
    <>
      <AddWordCard
        word={lookup.word}
        meaning={lookup.meaning}
        picturePath={validPath}
        soloClip={lookup.soloClip}
        tagLabel={WORDS_WORDING.tagInCourse}
        lang={lang}
        courseLang={courseLang}
        loop={loop}
        imageUrl={imageUrl}
      />
      {note !== null && <NoteText text={note} className="words-above-12" />}
    </>
  );
}

function AddLookupUnknownSection({
  word,
  lang,
  courseLang,
  meaningText,
  meaningInputRef,
  loop,
  onMeaningChanged,
  onSubmit,
}: {
  readonly word: string;
  readonly lang: ReturnType<typeof courseLanguage>;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly meaningText: string;
  readonly meaningInputRef: React.RefObject<HTMLInputElement | null>;
  readonly loop: ClipLoop;
  readonly onMeaningChanged: (next: string) => void;
  readonly onSubmit: () => void;
}) {
  return (
    <>
      <NocheCard compact>
        <div className="words-add-card-row">
          <div className="words-add-card-main">
            <CourseText course={courseLang} type="cardTitle">
              {word}
            </CourseText>
            <WordTag label={WORDS_WORDING.tagNotInCourse} />
          </div>
          <PhoneVoiceSpeaker word={word} locale={lang.recognitionLocale} loop={loop} />
        </div>
        <div className="words-above-12">
          <FieldLabel text={WORDS_WORDING.meaningLabel} htmlFor="add-meaning-input" />
          <NocheField
            id="add-meaning-input"
            testId="add-meaning-field"
            semanticLabel={WORDS_WORDING.meaningLabel}
            value={meaningText}
            inputRef={meaningInputRef}
            hint={WORDS_WORDING.meaningHint}
            dir="ltr"
            onChange={onMeaningChanged}
            onSubmit={() => {
              onSubmit();
            }}
          />
        </div>
        <NoteText text={WORDS_WORDING.meaningDictionaryNote} className="words-above-8" />
      </NocheCard>
      <NoteText text={WORDS_WORDING.unknownNote} className="words-above-12" />
    </>
  );
}

function AddLookupAlreadySection({
  lookup,
  lang,
  courseLang,
  loop,
  imageUrl,
  onSee,
}: {
  readonly lookup: Extract<WordLookup, { readonly kind: 'already' }>;
  readonly lang: ReturnType<typeof courseLanguage>;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly loop: ClipLoop;
  readonly imageUrl: WordImageUrl;
  readonly onSee: (word: string) => void;
}) {
  return (
    <>
      <AddWordCard
        word={lookup.word}
        meaning={lookup.meaning}
        picturePath={null}
        soloClip={lookup.soloClip}
        tagLabel={WORDS_WORDING.tagAlready}
        lang={lang}
        courseLang={courseLang}
        loop={loop}
        imageUrl={imageUrl}
      />
      {lookup.back !== '' && (
        <NoteText
          text={lookup.back}
          strong
          testId="add-already-back"
          className="words-above-12"
        />
      )}
      <NoteText text={WORDS_WORDING.nothingTwice} className="words-above-4" />
      {lookup.record !== null && (
        <div data-testid="add-see" className="words-above-16">
          <NocheOutlineButton
            label={WORDS_WORDING.seeWord(lookup.word)}
            onPress={() => {
              onSee(lookup.word);
            }}
          />
        </div>
      )}
    </>
  );
}

function AddWordCard({
  word,
  meaning,
  picturePath,
  soloClip,
  tagLabel,
  lang,
  courseLang,
  loop,
  imageUrl,
}: {
  readonly word: string;
  readonly meaning: string | null;
  readonly picturePath: string | null;
  readonly soloClip: string | null;
  readonly tagLabel: string;
  readonly lang: ReturnType<typeof courseLanguage>;
  readonly courseLang: ReturnType<typeof toCourseLanguage>;
  readonly loop: ClipLoop;
  readonly imageUrl: WordImageUrl;
}) {
  return (
    <NocheCard compact>
      <div className="words-add-card-row">
        {picturePath !== null && (
          <WordPicture path={picturePath} alt={word} imageUrl={imageUrl} size="small" />
        )}
        <div className="words-add-card-main">
          <CourseText course={courseLang} type="cardTitle">
            {word}
          </CourseText>
          {meaning !== null && (
            <span dir="ltr" lang="en" className={typeClass('bodyLarge')}>
              {meaning}
            </span>
          )}
          <WordTag label={tagLabel} />
        </div>
        {soloClip !== null ? (
          <SpeakerButton clipId={soloClip} loop={loop} />
        ) : (
          <PhoneVoiceSpeaker word={word} locale={lang.recognitionLocale} loop={loop} />
        )}
      </div>
    </NocheCard>
  );
}

export interface AddWordSheetProps {
  readonly course: CourseCatalog;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly clips: ClipPlayer;
  readonly haptics: Haptics;
  readonly nav: AppNavigator;
  readonly phoneVoice?: PhoneVoice | null;
  readonly wordDictionary?: WordDictionary | null;
  readonly stageMax?: number;
  readonly imageUrl?: WordImageUrl;
  readonly onAdded?: (word: string) => void;
}

export function AddWordSheet({
  course,
  progress,
  clock,
  clips,
  haptics,
  nav,
  phoneVoice = null,
  wordDictionary = null,
  stageMax,
  imageUrl = defaultWordImageUrl,
  onAdded,
}: AddWordSheetProps) {
  const closedRef = useRef(false);
  const seeingRef = useRef(false);
  const [closed, setClosed] = useState(false);
  const [wordSheetTarget, setWordSheetTarget] = useState<{
    readonly record: WordRecord;
    readonly picturePath: string | null;
    readonly lines: readonly HeardLine[];
  } | null>(null);

  const stopAudio = useCallback(() => {
    try {
      void clips.stop().catch(() => undefined);
    } catch {
      // Best effort stop.
    }
    stopPhoneVoice(phoneVoice);
  }, [clips, phoneVoice]);

  const handleClose = useCallback(() => {
    if (closedRef.current) return;
    closedRef.current = true;
    setClosed(true);
    stopAudio();
    nav.back();
  }, [stopAudio, nav]);

  const handleCloseFromBody = useCallback(() => {
    if (seeingRef.current) return;
    handleClose();
  }, [handleClose]);

  useEffect(() => {
    return () => {
      stopAudio();
    };
  }, [stopAudio]);

  const handleSee = useCallback(
    (word: string) => {
      seeingRef.current = true;
      const record = progress.word(word);
      if (record === null) {
        seeingRef.current = false;
        handleClose();
        return;
      }
      stopAudio();
      void course
        .linesWith(word, playedStories(course, progress))
        .catch(() => [] as readonly HeardLine[])
        .then((lines) => {
          if (closedRef.current) return;
          setWordSheetTarget({
            record,
            picturePath: wordPicturePathOf(course, word),
            lines,
          });
        });
    },
    [course, progress, stopAudio, handleClose],
  );

  if (closed) return null;

  const resolvedStageMax = Math.max(1, stageMax ?? storeStageMax(progress));

  if (wordSheetTarget !== null) {
    return (
      <WordSheet
        open
        onClose={handleClose}
        record={wordSheetTarget.record}
        picturePath={wordSheetTarget.picturePath}
        lines={wordSheetTarget.lines}
        stageMax={resolvedStageMax}
        imageUrl={imageUrl}
        course={course}
        progress={progress}
        clock={clock}
        clips={clips}
        haptics={haptics}
        phoneVoice={phoneVoice}
        wordDictionary={wordDictionary}
      />
    );
  }

  return (
    <NocheSheet open title={WORDS_WORDING.addSheetTitle} onClose={handleClose}>
      <div data-testid="add-word-sheet">
        <AddBoxSheetBody
          course={course}
          progress={progress}
          clock={clock}
          clips={clips}
          haptics={haptics}
          phoneVoice={phoneVoice}
          wordDictionary={wordDictionary}
          close={handleCloseFromBody}
          onAdded={(word) => {
            onAdded?.(word);
          }}
          onSee={handleSee}
          imageUrl={imageUrl}
        />
      </div>
    </NocheSheet>
  );
}
