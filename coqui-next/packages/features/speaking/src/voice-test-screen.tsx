import { courseLanguage, type Language } from '@coqui/contracts';
import {
  CourseText,
  NocheIcon,
  NocheIconButton,
  NocheMic,
  NocheNextButton,
  NocheOutlineButton,
  NocheScreen,
  typeClass,
  type NocheMicState,
} from '@coqui/ui';
import { useAppNavigator, useClock, useCourseCatalog, useSpeechListener } from '@coqui/wiring';
import { useEffect, useMemo, useState, useSyncExternalStore } from 'react';
import { toCourseLanguage } from './hablar-widgets.tsx';
import { useVoiceTestStorage } from './speaking-context.tsx';
import {
  VoiceTestController,
  type VoiceLineRun,
  type VoiceTestContent,
  type VoiceTestSnapshot,
  type VoiceTestState,
} from './voice-test-controller.ts';
import { SPEAK_WORDING } from './wording.ts';
import './speaking.css';

/** Maps `VoiceTestState` (and whether the line was heard right) to `NocheMicState`. */
export function nocheMicStateForVoiceTest(
  state: VoiceTestState,
  options: { readonly ok: boolean },
): NocheMicState {
  switch (state) {
    case 'load':
      return 'thinking';
    case 'ready':
      return 'ready';
    case 'listen':
      return 'listening';
    case 'proc':
      return 'thinking';
    case 'done':
      return options.ok ? 'right' : 'notYet';
    case 'end':
      return 'right';
  }
}

function StatusMark({ ok }: { readonly ok: boolean }) {
  return (
    <span className="coqui-voice-mark" data-ok={ok ? 'true' : 'false'} aria-hidden="true">
      {ok ? <NocheIcon icon="check" size={14} strokeWidth={3.5} /> : '—'}
    </span>
  );
}

function VoiceTestEndView({
  language,
  content,
  snapshot,
  onRestart,
  onClose,
}: {
  readonly language: Language;
  readonly content: VoiceTestContent;
  readonly snapshot: VoiceTestSnapshot;
  readonly onRestart: () => void;
  readonly onClose: () => void;
}) {
  const uiCourse = toCourseLanguage(language);
  return (
    <div className="coqui-voice-shell" dir={language.direction}>
      <div className="coqui-voice-topbar">
        <div data-testid="voice-test-close" className="coqui-call-close">
          <NocheIconButton icon="close" label={SPEAK_WORDING.closeVoiceTest} onPress={onClose} />
        </div>
      </div>
      <h1 className={typeClass('pageTitle')} role="status" aria-live="polite" dir="ltr">
        {snapshot.result}
      </h1>
      {snapshot.unavailable !== '' && (
        <CourseText course={uiCourse} as="p" type="bodyLarge">
          {content.labels.unavailable}
        </CourseText>
      )}
      <div className="coqui-voice-end-list">
        {snapshot.runLines.map((entry: VoiceLineRun) => {
          const hasAlt = entry.alts.length > 0;
          const best = entry.alts[0] ?? SPEAK_WORDING.emptyHeard;
          const more = entry.alts.slice(1).join(' · ');
          return (
            <div key={entry.i} className="coqui-voice-row">
              <StatusMark ok={entry.ok} />
              <div className="coqui-voice-row__body">
                <CourseText course={uiCourse} as="span" type="rowTitle">
                  {entry.line}
                </CourseText>
                {hasAlt ? (
                  <CourseText
                    course={uiCourse}
                    as="span"
                    type="bodyLarge"
                    className="coqui-voice-heard"
                  >
                    <span data-ok={entry.ok ? 'true' : 'false'}>{best}</span>
                  </CourseText>
                ) : (
                  <span className={`${typeClass('bodyLarge')} coqui-voice-heard`}>
                    {best}
                  </span>
                )}
                {more !== '' && (
                  <CourseText
                    course={uiCourse}
                    as="span"
                    type="tabLabel"
                    className="coqui-voice-row__alts"
                  >
                    {more}
                  </CourseText>
                )}
              </div>
            </div>
          );
        })}
      </div>
      <div data-testid="voice-test-again" className="coqui-speak-action">
        <NocheOutlineButton label={content.labels.again} onPress={onRestart} />
      </div>
    </div>
  );
}

export interface VoiceTestScreenProps {
  readonly content: VoiceTestContent;
}

const NOOP_SUBSCRIBE = (): (() => void) => () => {};
const NULL_VOICE_SNAPSHOT = (): VoiceTestSnapshot | null => null;

/** Twelve-line voice test screen (`voice_test_screen.dart`: `VoiceTestScreen`). */
export function VoiceTestScreen({ content }: VoiceTestScreenProps) {
  const course = useCourseCatalog();
  const speech = useSpeechListener();
  const clock = useClock();
  const store = useVoiceTestStorage();
  const navigator = useAppNavigator();
  const language = courseLanguage(course);
  const handleClose = () => {
    navigator.back();
  };

  const [controller, setController] = useState<VoiceTestController | null>(null);

  useEffect(() => {
    const ctrl = new VoiceTestController({
      speech,
      clock,
      content,
      store,
      language,
    });
    setController(ctrl);
    void ctrl.start();
    return () => {
      ctrl.dispose();
      setController((current) => (current === ctrl ? null : current));
    };
  }, [speech, clock, content, store, language]);

  const subscribe = useMemo(
    () =>
      controller === null
        ? NOOP_SUBSCRIBE
        : (listener: () => void) => controller.subscribe(listener),
    [controller],
  );
  const getSnapshot = useMemo<() => VoiceTestSnapshot | null>(
    () => (controller === null ? NULL_VOICE_SNAPSHOT : () => controller.getSnapshot()),
    [controller],
  );
  const snapshot = useSyncExternalStore(subscribe, getSnapshot, getSnapshot);

  if (controller === null || snapshot === null) {
    return (
      <NocheScreen className="coqui-voice-screen">
        <div className="coqui-voice-shell" data-testid="voice-test-screen" />
      </NocheScreen>
    );
  }

  if (snapshot.state === 'end') {
    return (
      <NocheScreen className="coqui-voice-screen">
        <div data-testid="voice-test-screen">
          <VoiceTestEndView
            language={language}
            content={content}
            snapshot={snapshot}
            onRestart={() => void controller.start()}
            onClose={handleClose}
          />
        </div>
      </NocheScreen>
    );
  }

  const currentLine = snapshot.currentLine;
  const currentRun = snapshot.currentRun;
  const done = snapshot.state === 'done';
  const showFeedback = done && currentRun !== null;
  const showMic =
    snapshot.state === 'ready' ||
    snapshot.state === 'listen' ||
    snapshot.state === 'proc' ||
    snapshot.state === 'done';
  const bestHeard = currentRun?.alts[0] ?? SPEAK_WORDING.emptyHeard;
  const uiCourse = toCourseLanguage(language);

  return (
    <NocheScreen className="coqui-voice-screen">
      <div
        data-testid="voice-test-screen"
        className="coqui-voice-shell"
        dir={language.direction}
      >
        <div className="coqui-voice-topbar">
          <div data-testid="voice-test-close" className="coqui-call-close">
            <NocheIconButton
              icon="close"
              label={SPEAK_WORDING.closeVoiceTest}
              onPress={handleClose}
            />
          </div>
          <div
            className="coqui-voice-dashes"
            role="progressbar"
            aria-label={content.labels.progress}
            aria-valuemin={0}
            aria-valuemax={snapshot.total}
            aria-valuenow={snapshot.tried}
          >
            {snapshot.runLines.map((entry, idx) => {
              const dashState = entry.tried
                ? 'done'
                : idx === snapshot.index
                  ? 'current'
                  : 'notYet';
              return (
                <span key={entry.i} className="coqui-voice-dash" data-state={dashState} />
              );
            })}
          </div>
        </div>

        <p className={`${typeClass('bodyLarge')} coqui-voice-instruction`} dir="ltr">
          {SPEAK_WORDING.voiceTestInstruction(language.englishName)}
        </p>

        <div className="coqui-voice-main">
          <p className={`${typeClass('label')} coqui-voice-count`}>
            {`${String(snapshot.index + 1)} / ${String(snapshot.total)}`}
          </p>
          {currentLine !== null && (
            <CourseText course={uiCourse} as="p" type="lessonLine" className="coqui-voice-line">
              {currentLine.text}
            </CourseText>
          )}
          {currentLine?.hint !== undefined && currentLine.hint !== '' && (
            <CourseText course={uiCourse} as="p" type="bodyLarge" className="coqui-voice-hint">
              {currentLine.hint}
            </CourseText>
          )}
          <div
            className="coqui-voice-feedback"
            data-visible={showFeedback ? 'true' : 'false'}
            aria-hidden={!showFeedback || undefined}
          >
            {showFeedback && (
              <>
                <StatusMark ok={currentRun.ok} />
                {currentRun.alts.length > 0 ? (
                  <CourseText
                    course={uiCourse}
                    as="span"
                    type="bodyLarge"
                    className="coqui-voice-heard"
                  >
                    <span data-ok={currentRun.ok ? 'true' : 'false'}>{bestHeard}</span>
                  </CourseText>
                ) : (
                  <span className={`${typeClass('bodyLarge')} coqui-voice-heard`}>
                    {bestHeard}
                  </span>
                )}
              </>
            )}
          </div>
        </div>

        <div className="coqui-voice-footer">
          <span
            className={`${typeClass('tabLabel')} coqui-voice-status`}
            role="status"
            aria-live="polite"
          >
            {snapshot.status}
          </span>

          <div className="coqui-voice-mic-slot">
            {showMic && (
              <div data-testid="voice-test-mic">
                <NocheMic
                  state={nocheMicStateForVoiceTest(snapshot.state, {
                    ok: currentRun?.ok ?? false,
                  })}
                  words={language.micWords}
                  course={uiCourse}
                  level={snapshot.state === 'listen' ? 0.6 : 0}
                  compactLabel
                  labelGap={24}
                  ariaLabel={content.labels.mic}
                  onPress={snapshot.state === 'ready' ? () => void controller.onMic() : undefined}
                />
              </div>
            )}
          </div>

          <div data-testid="voice-test-next" className="coqui-speak-action">
            <NocheNextButton
              label={content.labels.next}
              ariaLabel={content.labels.next}
              onPress={
                done
                  ? () => {
                      controller.onNext();
                    }
                  : undefined
              }
            />
          </div>
        </div>
      </div>
    </NocheScreen>
  );
}
