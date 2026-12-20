import type { Language } from '@coqui/contracts';
import {
  CourseText,
  NocheIcon,
  NocheOutlineButton,
  typeClass,
  type CourseLanguage,
} from '@coqui/ui';
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import {
  AudioDiagnosticsController,
  type AudioDiagnosticsHost,
  type RunSpeakingDiagnosticsOptions,
  type SpeakingDiagnosticsReport,
} from './audio-diagnostics.ts';
import { CALL_PLAN_MINIMUM, type CallPlan } from './call-plan.ts';
import { CALL_TEXTS } from './call-text.ts';
import { arrowForwardIcon, phoneIcon } from './speak-icons.ts';
import { SPEAK_WORDING } from './wording.ts';

export interface MinutesPillProps {
  readonly minutes: number;
  readonly variant?: 'dashboard' | 'call';
}

/** Warm call-halo + sepia border/text highlight when 5 minutes or fewer (respects Noche's single `--noche-next` action rule). */
export function MinutesPill({ minutes, variant = 'dashboard' }: MinutesPillProps) {
  const low = minutes <= 5;
  return (
    <span
      data-testid="minutes-pill"
      data-variant={variant}
      data-low={low ? 'true' : 'false'}
      className="coqui-minutes-pill"
    >
      <NocheIcon icon="clock" size={16} />
      <span className={typeClass('buttonStrong')}>{SPEAK_WORDING.minutesLeft(minutes)}</span>
    </span>
  );
}

export interface HablarActionProps {
  readonly text: string;
  readonly onPress: () => void;
  readonly call?: boolean;
  readonly testId?: string | undefined;
}

/** The one primary action above the raised Town tab (`hablar_widgets.dart`: `HablarAction`). */
export function HablarAction({ text, onPress, call = false, testId }: HablarActionProps) {
  const label = <span className={`${typeClass('primarySmall')} coqui-speak-action-button__label`}>{text}</span>;
  return (
    <button
      type="button"
      data-testid={testId}
      data-call={call ? 'true' : 'false'}
      className="noche-pressable coqui-speak-action-button"
      aria-label={text}
      onClick={onPress}
    >
      {call && <NocheIcon icon={phoneIcon} size={20} />}
      {label}
      {!call && <NocheIcon icon={arrowForwardIcon} size={20} />}
    </button>
  );
}

export function toCourseLanguage(language: Language): CourseLanguage {
  return {
    lang: language.code,
    dir: language.direction,
    script: language.script,
  };
}

export interface CallWordProps {
  readonly word: string;
  readonly language: Language;
  readonly lesson?: boolean;
}

export function CallWord({ word, language, lesson = false }: CallWordProps) {
  return (
    <span className="coqui-call-word" data-lesson={lesson ? 'true' : 'false'}>
      <CourseText course={toCourseLanguage(language)} type="rowTitle" as="span">
        {CALL_TEXTS.chip(word)}
      </CourseText>
    </span>
  );
}

export interface SpeakingGateProps {
  readonly count: number;
  readonly partnerName: string;
}

export function SpeakingGate({ count, partnerName }: SpeakingGateProps) {
  const clamped = Math.max(0, Math.min(CALL_PLAN_MINIMUM, count));
  const widthPct = `${String((clamped / CALL_PLAN_MINIMUM) * 100)}%`;

  return (
    <div data-testid="speak-next-call-card" className="coqui-speak-gate">
      <div className="coqui-speak-gate__badge" aria-hidden="true">
        <NocheIcon icon="lock" size={24} />
      </div>
      <p className={`${typeClass('bigNumber')} coqui-speak-number coqui-speak-gate__count`}>
        {SPEAK_WORDING.countOf(count, CALL_PLAN_MINIMUM)}
      </p>
      <p className={`${typeClass('row')} coqui-speak-gate__subtitle`}>
        {SPEAK_WORDING.wordsYouCanSay}
      </p>
      <div className="coqui-speak-gate__track" aria-hidden="true">
        <div
          data-testid="speaking-progress"
          className="coqui-speak-gate__fill"
          style={{ inlineSize: widthPct }}
        />
      </div>
      <p className={`${typeClass('row')} coqui-speak-gate__after`}>
        {SPEAK_WORDING.afterUnlock(partnerName)}
      </p>
    </div>
  );
}

export interface WordRowProps {
  readonly words: readonly string[];
  readonly language: Language;
}

/** One scrolling line of chips; fades at the end edge while more lies beyond it (Flutter `_WordRow`). */
export function WordRow({ words, language }: WordRowProps) {
  const ref = useRef<HTMLDivElement>(null);
  const [more, setMore] = useState(false);

  useEffect(() => {
    const element = ref.current;
    if (element === null) return undefined;
    const update = () => {
      const after = element.scrollWidth - element.clientWidth - Math.abs(element.scrollLeft);
      setMore(after > 1);
    };
    update();
    element.addEventListener('scroll', update, { passive: true });
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(update);
    observer?.observe(element);
    return () => {
      element.removeEventListener('scroll', update);
      observer?.disconnect();
    };
  }, [words]);

  return (
    <div ref={ref} className="coqui-speak-word-row" data-more={more ? 'true' : 'false'}>
      {words.map((word) => (
        <CallWord key={word} word={word} language={language} />
      ))}
    </div>
  );
}

export interface SpeakingDashboardProps {
  readonly plan: CallPlan;
  readonly words: readonly string[];
  readonly language: Language;
  readonly empty: boolean;
  readonly onWords: () => void;
}

export function SpeakingDashboard({
  plan,
  words,
  language,
  empty,
  onWords,
}: SpeakingDashboardProps) {
  const reviewTitle = empty ? SPEAK_WORDING.review : SPEAK_WORDING.nextReview;

  return (
    <div className="coqui-speak-dashboard">
      <div className="coqui-speak-tiles">
        <button
          type="button"
          className="noche-pressable coqui-speak-card"
          aria-label={`${SPEAK_WORDING.speaking}, ${String(plan.speaking.size)}`}
          onClick={onWords}
        >
          <span className={`${typeClass('labelStrong')} coqui-speak-card__label`}>
            {SPEAK_WORDING.speaking}
          </span>
          <span className={`${typeClass('bigNumber')} coqui-speak-number coqui-speak-card__number`}>
            {plan.speaking.size}
          </span>
        </button>

        <button
          type="button"
          className="noche-pressable coqui-speak-card"
          aria-label={`${SPEAK_WORDING.listening}, ${String(plan.listeningCount)}`}
          onClick={onWords}
        >
          <span className={`${typeClass('labelStrong')} coqui-speak-card__label`}>
            {SPEAK_WORDING.listening}
          </span>
          <span className={`${typeClass('bigNumber')} coqui-speak-number coqui-speak-card__number`}>
            {plan.listeningCount}
          </span>
        </button>
      </div>

      <button
        type="button"
        data-testid="speak-next-call-card"
        className="noche-pressable coqui-speak-card"
        aria-label={`${reviewTitle}, ${String(words.length)} ${SPEAK_WORDING.words(words.length)}`}
        onClick={onWords}
      >
        <span className={`${typeClass('labelStrong')} coqui-speak-card__label`}>
          {reviewTitle}
        </span>
        <span className="coqui-speak-card__count-row">
          <span
            className={`${typeClass('bigNumber')} coqui-speak-number coqui-speak-number--review coqui-speak-card__number`}
          >
            {words.length}
          </span>
          <span className={`${typeClass('rowTitle')} coqui-speak-card__unit`}>
            {SPEAK_WORDING.words(words.length)}
          </span>
        </span>
        {words.length > 0 && <WordRow words={words} language={language} />}
      </button>
    </div>
  );
}

function formatCallReadiness(report: SpeakingDiagnosticsReport): string {
  switch (report.callUnavailableReason) {
    case 'mobile_disabled':
      return SPEAK_WORDING.diagnosticsDisabledBuild;
    case 'plan_required':
      return SPEAK_WORDING.diagnosticsPlanRequired;
    case 'session_unavailable':
      return SPEAK_WORDING.diagnosticsUnavailable;
    case null:
      return SPEAK_WORDING.diagnosticsReady;
  }
}

export interface AudioDiagnosticsPanelProps {
  readonly diagnosticsOptions: Omit<RunSpeakingDiagnosticsOptions, 'includeTorture'>;
  readonly host?: AudioDiagnosticsHost | undefined;
}

export function AudioDiagnosticsPanel({
  diagnosticsOptions,
  host,
}: AudioDiagnosticsPanelProps) {
  const controller = useMemo(
    () =>
      new AudioDiagnosticsController({
        ...diagnosticsOptions,
        ...(host !== undefined ? { host } : {}),
      }),
    [diagnosticsOptions, host],
  );

  const subscribe = useMemo(
    () => (listener: () => void) => controller.subscribe(listener),
    [controller],
  );
  const getSnapshot = useMemo(() => () => controller.getSnapshot(), [controller]);
  const snapshot = useSyncExternalStore(subscribe, getSnapshot, getSnapshot);

  useEffect(() => {
    void controller.run(false);
  }, [controller]);

  const report = snapshot.report;

  return (
    <section
      data-testid="speaking-diagnostics"
      className="coqui-diagnostics-card"
      aria-label={SPEAK_WORDING.diagnosticsTitle}
    >
      <div className="coqui-diagnostics-card__header">
        <h2 className={`${typeClass('rowTitle')} coqui-diagnostics-card__title`}>
          {SPEAK_WORDING.diagnosticsTitle}
        </h2>
        <NocheOutlineButton
          label={
            snapshot.state === 'running'
              ? SPEAK_WORDING.diagnosticsRunning
              : SPEAK_WORDING.diagnosticsRun
          }
          expand={false}
          onPress={
            snapshot.state === 'running' ? undefined : () => void controller.run(false)
          }
        />
      </div>

      {report !== null && (
        <dl className="coqui-diagnostics-grid">
          <div className="coqui-diagnostics-item">
            <dt className={typeClass('bodySmall')}>{SPEAK_WORDING.diagnosticsSpeechLabel}</dt>
            <dd
              className={typeClass('buttonStrong')}
              data-ok={report.speechAvailable ? 'true' : 'false'}
            >
              {report.speechAvailable
                ? SPEAK_WORDING.diagnosticsReady
                : SPEAK_WORDING.diagnosticsUnavailable}
            </dd>
          </div>
          <div className="coqui-diagnostics-item">
            <dt className={typeClass('bodySmall')}>{SPEAK_WORDING.diagnosticsVoiceLabel}</dt>
            <dd
              className={typeClass('buttonStrong')}
              data-ok={report.phoneVoiceAvailable ? 'true' : 'false'}
            >
              {report.phoneVoiceAvailable
                ? SPEAK_WORDING.diagnosticsReady
                : SPEAK_WORDING.diagnosticsUnavailable}
            </dd>
          </div>
          <div className="coqui-diagnostics-item">
            <dt className={typeClass('bodySmall')}>{SPEAK_WORDING.diagnosticsClipLabel}</dt>
            <dd
              className={typeClass('buttonStrong')}
              data-ok={
                !report.clipPlayerMuted && report.clipCheckPassed !== false ? 'true' : 'false'
              }
            >
              {report.clipPlayerMuted
                ? SPEAK_WORDING.diagnosticsMuted
                : report.clipCheckPassed === false
                  ? SPEAK_WORDING.diagnosticsFailed
                  : SPEAK_WORDING.diagnosticsReady}
            </dd>
          </div>
          <div className="coqui-diagnostics-item">
            <dt className={typeClass('bodySmall')}>{SPEAK_WORDING.diagnosticsCallsLabel}</dt>
            <dd
              className={typeClass('buttonStrong')}
              data-ok={report.callUnavailableReason === null ? 'true' : 'false'}
            >
              {formatCallReadiness(report)}
            </dd>
          </div>
        </dl>
      )}

      {report?.tortureReport !== null && report?.tortureReport !== undefined && (
        <p data-testid="speaking-diagnostics-torture" className={typeClass('bodySmall')}>
          {SPEAK_WORDING.diagnosticsTortureResult(
            report.tortureReport.cycles,
            report.tortureReport.failures.length,
            report.tortureReport.maxRecoveryMs,
          )}
        </p>
      )}

      {host?.runAudioTorture !== undefined && (
        <div className="coqui-diagnostics-actions">
          <NocheOutlineButton
            label={SPEAK_WORDING.diagnosticsTortureRun}
            expand={false}
            onPress={
              snapshot.state === 'running' ? undefined : () => void controller.run(true)
            }
          />
        </div>
      )}
    </section>
  );
}
