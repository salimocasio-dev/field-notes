import {
  languageTokens,
  type Haptics,
  type Language,
  type WordDictionary,
} from '@coqui/contracts';
import {
  CourseText,
  NocheIcon,
  typeClass,
  type CourseLanguage,
  type NocheIconName,
} from '@coqui/ui';
import {
  Fragment,
  useEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
  type KeyboardEvent as ReactKeyboardEvent,
  type ReactNode,
} from 'react';
import type { ClipLoop } from './clip-loop.ts';
import { WORDS_MOTION } from './motion.ts';
import { occurrences, wordTokens } from './text-rules.ts';
import { dictionaryForCourse, formatDictionaryMeanings } from './word-lookup.ts';
import { defaultWordImageUrl, isValidWordAssetPath } from './word-pictures.ts';
import { WORDS_WORDING } from './wording.ts';
import './words.css';

export function courseDirection(lang: Language): 'ltr' | 'rtl' {
  return lang.direction === 'rtl' ? 'rtl' : 'ltr';
}

export function toCourseLanguage(lang: Language): CourseLanguage {
  return {
    lang: lang.code,
    dir: courseDirection(lang),
    script: lang.script,
  };
}

export interface NocheCardProps {
  readonly children: ReactNode;
  readonly onPress?: (() => void) | undefined;
  readonly semanticLabel?: string | undefined;
  readonly compact?: boolean;
  readonly flush?: boolean;
  readonly testId?: string;
}

export function NocheCard({
  children,
  onPress,
  semanticLabel,
  compact = false,
  flush = false,
  testId,
}: NocheCardProps) {
  const classes = [
    'words-card',
    compact ? 'words-card--compact' : '',
    flush ? 'words-card--flush' : '',
    onPress !== undefined ? 'words-card--button' : '',
  ]
    .filter(Boolean)
    .join(' ');

  if (onPress !== undefined) {
    return (
      <button
        type="button"
        data-testid={testId}
        className={classes}
        aria-label={semanticLabel}
        onClick={onPress}
      >
        {children}
      </button>
    );
  }
  return (
    <div data-testid={testId} className={classes}>
      {children}
    </div>
  );
}

export interface NocheSectionLabelProps {
  readonly text: string;
  /** Gap under the label in px: 16 by default (the Flutter `bottomGap`), 12 in the word sheet. */
  readonly bottomGap?: number;
}

export function NocheSectionLabel({ text, bottomGap = 16 }: NocheSectionLabelProps) {
  return (
    <h2
      className={`${typeClass('label')} words-section-label`}
      style={bottomGap === 16 ? undefined : { marginBlockEnd: bottomGap }}
    >
      {text}
    </h2>
  );
}

export interface NocheFieldProps {
  readonly id?: string;
  readonly testId?: string;
  readonly value: string;
  readonly onChange: (next: string) => void;
  readonly onSubmit?: (() => void) | undefined;
  readonly onBlur?: (() => void) | undefined;
  readonly hint?: string | undefined;
  readonly semanticLabel: string;
  readonly dir?: 'ltr' | 'rtl';
  readonly lang?: string;
  readonly script?: string;
  readonly inputRef?: React.RefObject<HTMLInputElement | null>;
}

export function NocheField({
  id,
  testId,
  value,
  onChange,
  onSubmit,
  onBlur,
  hint,
  semanticLabel,
  dir,
  lang,
  script,
  inputRef,
}: NocheFieldProps) {
  return (
    <input
      ref={inputRef}
      id={id}
      data-testid={testId}
      type="text"
      className={`${typeClass('bodyLarge')} words-field`}
      aria-label={semanticLabel}
      placeholder={hint}
      value={value}
      dir={dir}
      lang={lang}
      data-script={script}
      translate="no"
      autoComplete="off"
      autoCorrect="off"
      autoCapitalize="none"
      spellCheck={false}
      onChange={(event) => {
        onChange(event.target.value);
      }}
      onBlur={onBlur}
      onKeyDown={(event) => {
        if (event.key === 'Enter' && onSubmit !== undefined) {
          event.preventDefault();
          onSubmit();
        }
      }}
    />
  );
}

export function FieldLabel({ text, htmlFor }: { readonly text: string; readonly htmlFor?: string }) {
  return (
    <label htmlFor={htmlFor} className={`${typeClass('body')} words-field-label`}>
      {text}
    </label>
  );
}

export function NoteText({
  text,
  strong = false,
  small = false,
  testId,
  className,
}: {
  readonly text: string;
  readonly strong?: boolean;
  /** `bodySmall` in the label colour, as the dots legend of the word sheet. */
  readonly small?: boolean;
  readonly testId?: string;
  readonly className?: string;
}) {
  return (
    <p
      data-testid={testId}
      className={`${typeClass(strong ? 'bodyLarge' : small ? 'bodySmall' : 'body')} words-note${strong ? ' words-note--strong' : ''}${className !== undefined ? ` ${className}` : ''}`}
    >
      {text}
    </p>
  );
}

export function WordTag({
  label,
  tone = 'default',
  icon,
}: {
  readonly label: string;
  readonly tone?: 'default' | 'listening';
  readonly icon?: NocheIconName;
}) {
  return (
    <span
      className={`${typeClass('labelStrong')} words-tag${tone === 'listening' ? ' words-tag--listening' : ''}`}
    >
      {icon !== undefined && <NocheIcon icon={icon} size={16} />}
      <span>{label}</span>
    </span>
  );
}

export function GameChip({ label }: { readonly label: string }) {
  return <span className={`${typeClass('button')} words-game-chip`}>{label}</span>;
}

export function SpeakerButton({
  clipId,
  loop,
  semanticLabel = WORDS_WORDING.hearWord,
}: {
  readonly clipId: string;
  readonly loop: ClipLoop;
  readonly semanticLabel?: string;
}) {
  const [ready, setReady] = useState<boolean | null>(null);
  const snap = useSyncExternalStore(loop.subscribe, loop.getSnapshot, loop.getSnapshot);

  useEffect(() => {
    let active = true;
    void loop.ready(clipId).then((ok) => {
      if (active) setReady(ok);
    });
    return () => {
      active = false;
    };
  }, [loop, clipId]);

  if (ready === false) return null;
  const playing = snap.playing === clipId;

  return (
    <button
      type="button"
      data-testid={`speaker:${clipId}`}
      className="words-disc-button"
      aria-label={playing ? WORDS_WORDING.stopWord : semanticLabel}
      onClick={() => {
        loop.toggle(clipId);
      }}
    >
      <NocheIcon icon={playing ? 'pause' : 'speaker'} size={24} />
    </button>
  );
}

export function PhoneVoiceSpeaker({
  word,
  locale,
  loop,
}: {
  readonly word: string;
  readonly locale: string;
  readonly loop: ClipLoop;
}) {
  const snap = useSyncExternalStore(loop.subscribe, loop.getSnapshot, loop.getSnapshot);
  if (!loop.canSpeak(locale)) return null;
  const playing = snap.speaking === word;

  return (
    <div className="words-phone-voice">
      <button
        type="button"
        data-testid={`phone-voice-speaker:${word}`}
        className="words-disc-button"
        aria-label={playing ? WORDS_WORDING.stopWord : WORDS_WORDING.hearWordPhoneVoice}
        onClick={() => {
          loop.toggleSpeak(word, locale);
        }}
      >
        <NocheIcon icon={playing ? 'pause' : 'speaker'} size={24} />
      </button>
      <span dir="ltr" className={`${typeClass('tabLabel')} words-phone-voice__caption`}>
        {WORDS_WORDING.phoneVoice}
      </span>
    </div>
  );
}

export function TextAction({
  label,
  onPress,
  testId,
  lang,
}: {
  readonly label: string;
  readonly onPress: () => void;
  readonly testId?: string;
  readonly lang?: string;
}) {
  return (
    <button
      type="button"
      data-testid={testId}
      className={`${typeClass('buttonStrong')} words-text-action`}
      lang={lang}
      onClick={onPress}
    >
      {label}
    </button>
  );
}

export function StageDots({
  skill,
  stage,
  max,
}: {
  readonly skill: string;
  readonly stage: number;
  readonly max: number;
}) {
  return (
    <span
      role="img"
      aria-label={WORDS_WORDING.stageSemantic(skill, stage, max)}
      className="words-stage-dots"
    >
      {Array.from({ length: max }, (_, index) => (
        <span
          key={index}
          aria-hidden="true"
          className={`words-stage-dots__dot${index < stage ? ' words-stage-dots__dot--filled' : ''}`}
        />
      ))}
    </span>
  );
}

export function NocheStageBar({
  stage,
  max,
  semanticLabel,
}: {
  readonly stage: number;
  readonly max: number;
  readonly semanticLabel?: string;
}) {
  const ratio = max <= 0 ? 0 : Math.min(1, Math.max(0, stage / max));
  return (
    <div
      role="img"
      aria-label={semanticLabel ?? `Stage ${String(stage)} of ${String(max)}`}
      className="words-stage-bar"
    >
      <div
        className="words-stage-bar__fill"
        style={{ inlineSize: `${String(Math.round(ratio * 100))}%` }}
      />
    </div>
  );
}

export interface NocheBarItem {
  readonly label: string;
  readonly value: number;
  readonly highlighted?: boolean;
}

/** Height of the bar plot area, and the smallest bar with a positive value (Flutter `NocheBarChart`). */
const CHART_PLOT_PX = 96;
const CHART_MIN_BAR_PX = 12;

/** Bar height in px: none for zero or less, else 12 up to 96 for the largest value. */
export function chartBarHeight(value: number, max: number): number {
  if (max <= 0 || value <= 0) return 0;
  return CHART_MIN_BAR_PX + Math.min(1, value / max) * (CHART_PLOT_PX - CHART_MIN_BAR_PX);
}

export function NocheBarChart({
  items,
  semanticLabel,
}: {
  readonly items: readonly NocheBarItem[];
  readonly semanticLabel: string;
}) {
  const maxVal = items.reduce((max, item) => Math.max(max, item.value), 0);
  const isEmpty = maxVal <= 0;
  const style = {
    '--words-chart-delay': `${String(WORDS_MOTION.chartArrivalDelayMs)}ms`,
  } as CSSProperties;
  return (
    <div
      role="img"
      aria-label={semanticLabel}
      className={`words-chart${isEmpty ? ' words-chart--empty' : ''}`}
      style={style}
    >
      {items.map((item, index) => {
        const height = chartBarHeight(item.value, maxVal);
        const today = item.highlighted === true;
        const barStyle = {
          blockSize: height,
          '--words-bar-i': Math.min(index, 4),
        } as CSSProperties;
        return (
          <div key={item.label} className="words-chart__col">
            <span
              className={`${typeClass('buttonStrong')} words-chart__value${today ? ' words-chart__value--today' : ''}`}
            >
              {item.value}
            </span>
            <div className="words-chart__plot" style={{ blockSize: height }}>
              {height > 0 && (
                <div
                  data-testid="words-chart-bar"
                  data-height={height}
                  className={`words-chart__bar${today ? ' words-chart__bar--today' : ''}`}
                  style={barStyle}
                />
              )}
            </div>
            <span
              className={`${typeClass('label')} words-chart__label${today ? ' words-chart__label--today' : ''}`}
            >
              {item.label}
            </span>
          </div>
        );
      })}
    </div>
  );
}

export interface NocheSegmentOption<T extends string> {
  readonly value: T;
  readonly label: string;
}

export function NocheSegmented<T extends string>({
  options,
  selected,
  onChanged,
  semanticLabel,
  dir = 'ltr',
}: {
  readonly options: readonly NocheSegmentOption<T>[];
  readonly selected: T;
  readonly onChanged: (value: T) => void;
  readonly semanticLabel: string;
  readonly dir?: 'ltr' | 'rtl';
}) {
  const refs = useRef(new Map<number, HTMLButtonElement>());

  function moveTo(index: number): void {
    const option = options[index];
    if (option === undefined) return;
    refs.current.get(index)?.focus();
    onChanged(option.value);
  }

  function handleKeyDown(event: ReactKeyboardEvent<HTMLButtonElement>, index: number): void {
    const len = options.length;
    if (len === 0) return;
    const isRtl = dir === 'rtl';
    if (event.key === 'Home') {
      event.preventDefault();
      moveTo(0);
    } else if (event.key === 'End') {
      event.preventDefault();
      moveTo(len - 1);
    } else if (event.key === 'ArrowRight') {
      event.preventDefault();
      moveTo(isRtl ? (index - 1 + len) % len : (index + 1) % len);
    } else if (event.key === 'ArrowLeft') {
      event.preventDefault();
      moveTo(isRtl ? (index + 1) % len : (index - 1 + len) % len);
    }
  }

  const selectedIndex = options.findIndex((option) => option.value === selected);

  return (
    <div role="tablist" aria-label={semanticLabel} className="words-segmented">
      <span
        aria-hidden="true"
        data-testid="words-segmented-thumb"
        data-index={Math.max(0, selectedIndex)}
        className="words-segmented__thumb"
        style={
          {
            '--words-seg-i': Math.max(0, selectedIndex),
            '--words-seg-n': Math.max(1, options.length),
          } as CSSProperties
        }
      />
      {options.map((option, index) => {
        const isSelected = option.value === selected;
        return (
          <button
            key={option.value}
            ref={(el) => {
              if (el !== null) refs.current.set(index, el);
              else refs.current.delete(index);
            }}
            type="button"
            role="tab"
            aria-selected={isSelected}
            tabIndex={isSelected ? 0 : -1}
            className={`${typeClass(isSelected ? 'buttonStrong' : 'button')} words-segmented__tab`}
            onClick={() => {
              onChanged(option.value);
            }}
            onKeyDown={(event) => {
              handleKeyDown(event, index);
            }}
          >
            {option.label}
          </button>
        );
      })}
    </div>
  );
}

export type WordImageUrl = (path: string) => string;

export function WordPicture({
  path,
  alt = '',
  imageUrl = defaultWordImageUrl,
  size = 'large',
  onError,
}: {
  readonly path: string;
  readonly alt?: string;
  readonly imageUrl?: WordImageUrl;
  readonly size?: 'large' | 'small';
  readonly onError?: () => void;
}) {
  const [failed, setFailed] = useState(false);
  const trimmed = path.trim();

  useEffect(() => {
    setFailed(false);
  }, [trimmed]);

  if (!isValidWordAssetPath(trimmed) || failed) return null;

  return (
    <div
      dir="ltr"
      className={`words-picture-frame words-picture-frame--${size}`}
    >
      <img
        src={imageUrl(trimmed)}
        alt={alt}
        className="words-picture-img"
        onError={() => {
          setFailed(true);
          onError?.();
        }}
      />
    </div>
  );
}

interface SentenceSegment {
  readonly kind: 'plain' | 'token';
  readonly text: string;
  readonly isTarget: boolean;
  readonly key: string;
}

function buildSentenceSegments(
  text: string,
  targetWord: string,
  language: Language,
): readonly SentenceSegment[] {
  const targetTokens = wordTokens(targetWord, language);
  const targetRanges =
    targetTokens.length > 0 ? occurrences(text, [targetTokens], language) : [];
  const wordRuns = languageTokens(language, text);
  const segments: SentenceSegment[] = [];

  const inTarget = (start: number, end: number): boolean =>
    targetRanges.some((range) => start >= range.a && end <= range.z);

  let cursor = 0;
  for (let i = 0; i < wordRuns.length; i += 1) {
    const tok = wordRuns[i];
    if (tok === undefined) continue;
    if (tok.start > cursor) {
      segments.push({
        kind: 'plain',
        text: text.slice(cursor, tok.start),
        isTarget: false,
        key: `gap:${String(cursor)}`,
      });
    }
    segments.push({
      kind: 'token',
      text: tok.text,
      isTarget: inTarget(tok.start, tok.end),
      key: `tok:${String(i)}:${String(tok.start)}`,
    });
    cursor = tok.end;
  }
  if (cursor < text.length) {
    segments.push({
      kind: 'plain',
      text: text.slice(cursor),
      isTarget: false,
      key: `tail:${String(cursor)}`,
    });
  }
  return segments;
}

export function TappableSentenceLine({
  text,
  targetWord,
  targetMeaning,
  language,
  wordDictionary,
  haptics,
}: {
  readonly text: string;
  readonly targetWord: string;
  readonly targetMeaning?: string | null;
  readonly language: Language;
  readonly wordDictionary?: WordDictionary | null;
  readonly haptics?: Haptics;
}) {
  const course = useMemo(() => toCourseLanguage(language), [language]);
  const segments = useMemo(
    () => buildSentenceSegments(text, targetWord, language),
    [text, targetWord, language],
  );
  const [meaningsByToken, setMeaningsByToken] = useState<ReadonlyMap<string, string>>(
    () => new Map(),
  );
  const [openKey, setOpenKey] = useState<string | null>(null);
  const containerRef = useRef<HTMLDivElement>(null);
  const popoverRef = useRef<HTMLDivElement>(null);
  const buttonRefs = useRef(new Map<string, HTMLButtonElement>());

  useEffect(() => {
    setOpenKey(null);
    const dict = dictionaryForCourse(wordDictionary, language);
    if (dict === null) {
      setMeaningsByToken(new Map());
      return undefined;
    }

    let cancelled = false;
    const uniqueWords = Array.from(
      new Set(segments.filter((seg) => seg.kind === 'token').map((seg) => seg.text)),
    );

    void Promise.all(
      uniqueWords.map(async (word) => {
        try {
          const results = await dict.lookup(word);
          const formatted = formatDictionaryMeanings(word, results);
          return [word, formatted] as const;
        } catch {
          return [word, null] as const;
        }
      }),
    ).then((entries) => {
      if (cancelled) return;
      const next = new Map<string, string>();
      for (const [word, meaning] of entries) {
        if (meaning !== null) next.set(word, meaning);
      }
      setMeaningsByToken(next);
    });

    return () => {
      cancelled = true;
    };
  }, [segments, wordDictionary, language]);

  useEffect(() => {
    if (openKey === null) return undefined;

    const handleKeyDown = (event: KeyboardEvent): void => {
      if (event.key !== 'Escape') return;
      event.preventDefault();
      event.stopPropagation();
      const currentKey = openKey;
      setOpenKey(null);
      buttonRefs.current.get(currentKey)?.focus();
    };

    const handlePointerDown = (event: PointerEvent): void => {
      const target = event.target;
      if (!(target instanceof Node)) return;
      if (containerRef.current?.contains(target) === true) return;
      setOpenKey(null);
    };

    document.addEventListener('keydown', handleKeyDown, true);
    document.addEventListener('pointerdown', handlePointerDown, true);
    return () => {
      document.removeEventListener('keydown', handleKeyDown, true);
      document.removeEventListener('pointerdown', handlePointerDown, true);
    };
  }, [openKey]);

  useEffect(() => {
    if (
      openKey !== null &&
      popoverRef.current !== null &&
      typeof popoverRef.current.scrollIntoView === 'function'
    ) {
      popoverRef.current.scrollIntoView({ block: 'nearest', behavior: 'auto' });
    }
  }, [openKey]);

  const singleTargetWord = useMemo(
    () => wordTokens(targetWord, language).length === 1,
    [targetWord, language],
  );

  const meaningFor = (seg: SentenceSegment): string | null => {
    const dictMeaning = meaningsByToken.get(seg.text);
    if (dictMeaning !== undefined) return dictMeaning;
    if (
      singleTargetWord &&
      seg.isTarget &&
      targetMeaning !== undefined &&
      targetMeaning !== null
    ) {
      const trimmed = targetMeaning.trim();
      if (trimmed !== '') return trimmed;
    }
    return null;
  };

  const openSegment =
    openKey === null ? undefined : segments.find((seg) => seg.key === openKey);
  const openMeaning = openSegment !== undefined ? meaningFor(openSegment) : null;

  return (
    <div ref={containerRef} className="words-sentence-wrap">
      <CourseText course={course} as="div" type="body" className="words-sentence">
        {segments.map((seg) => {
          if (seg.kind === 'plain') {
            return <Fragment key={seg.key}>{seg.text}</Fragment>;
          }
          const meaning = meaningFor(seg);
          const content = seg.isTarget ? (
            <strong className="words-strong">{seg.text}</strong>
          ) : (
            seg.text
          );
          if (meaning === null) {
            return <Fragment key={seg.key}>{content}</Fragment>;
          }
          const expanded = openKey === seg.key;
          return (
            <button
              key={seg.key}
              ref={(el) => {
                if (el !== null) buttonRefs.current.set(seg.key, el);
                else buttonRefs.current.delete(seg.key);
              }}
              type="button"
              className="words-tappable-token"
              aria-expanded={expanded}
              onClick={() => {
                haptics?.tick();
                setOpenKey((prev) => (prev === seg.key ? null : seg.key));
              }}
            >
              {content}
            </button>
          );
        })}
      </CourseText>
      <span role="status" className="words-visually-hidden">
        {openSegment !== undefined && openMeaning !== null
          ? `${openSegment.text}, ${openMeaning}`
          : ''}
      </span>
      {openSegment !== undefined && openMeaning !== null && (
        <div
          ref={popoverRef}
          role="note"
          data-testid="word-tap-popover"
          className="words-meaning-popover"
        >
          <CourseText course={course} type="body" className="words-meaning-popover__word">
            {openSegment.text}
          </CourseText>
          <span lang="en" className={`${typeClass('body')} words-meaning-popover__meaning`}>
            {openMeaning}
          </span>
        </div>
      )}
    </div>
  );
}
