import { courseLanguage, type Language } from '@coqui/contracts';
import {
  a11yLabel,
  CourseText,
  NocheIcon,
  NocheIconButton,
  NocheNextButton,
  NocheOutlineButton,
  NocheScreen,
  typeClass,
} from '@coqui/ui';
import {
  useAppInfo,
  useAppNavigator,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useEntitlements,
  useProgressStore,
} from '@coqui/wiring';
import { useEffect, useMemo, useSyncExternalStore } from 'react';
import {
  CALL_TICK_MS,
  CallController,
  type CallSnapshot,
} from './call-controller.ts';
import { getCallMinutesMeter } from './call-minutes.ts';
import { takeCallLaunch } from './call-plan.ts';
import { CALL_TEXTS } from './call-text.ts';
import { CallMicStage } from './call-widgets.tsx';
import { CallWord, MinutesPill, toCourseLanguage } from './hablar-widgets.tsx';
import {
  useSpeakingCallSession,
  useSpeakingOptions,
  useSpeakStorage,
} from './speaking-context.tsx';
import { SPEAK_WORDING } from './wording.ts';
import './speaking.css';

export interface CallScreenProps {
  readonly placeId: string;
  readonly callId?: string | null;
}

function CallUnavailableView({
  language,
  message,
  backLabel,
  onBack,
}: {
  readonly language: Language;
  readonly message: string;
  readonly backLabel: string;
  readonly onBack: () => void;
}) {
  return (
    <NocheScreen className="coqui-call-screen">
      <div
        data-testid="call-screen"
        className="coqui-call-shell"
        dir={language.direction}
        aria-label={CALL_TEXTS.callPartner(language.partnerName)}
      >
        <div className="coqui-call-topbar">
          <div data-testid="call-close" className="coqui-call-close">
            <NocheIconButton icon="close" label={a11yLabel('close')} onPress={onBack} />
          </div>
        </div>
        <div className="coqui-call-centered">
          <p
            data-testid="speak-coming-soon"
            className={`${typeClass('lessonPrompt')} coqui-call-line`}
          >
            {message}
          </p>
          <div data-testid="call-error-back" className="coqui-speak-action">
            <NocheNextButton label={backLabel} onPress={onBack} />
          </div>
        </div>
      </div>
    </NocheScreen>
  );
}

function CallErrorView({
  errorLine,
  errorBack,
  backLabel,
  onBack,
}: {
  readonly errorLine: string;
  readonly errorBack: boolean;
  readonly backLabel: string;
  readonly onBack: () => void;
}) {
  return (
    <div className="coqui-call-centered" role="status" aria-live="polite">
      <p className={`${typeClass('lessonPrompt')} coqui-call-line`}>{errorLine}</p>
      {errorBack && (
        <div data-testid="call-error-back" className="coqui-speak-action">
          <NocheNextButton label={backLabel} onPress={onBack} />
        </div>
      )}
    </div>
  );
}

function CallDoneView({
  language,
  snapshot,
  backLabel,
  onBack,
}: {
  readonly language: Language;
  readonly snapshot: CallSnapshot;
  readonly backLabel: string;
  readonly onBack: () => void;
}) {
  return (
    <div className="coqui-call-shell" dir={language.direction}>
      <div className="coqui-call-summary">
        <h1 className={`${typeClass('placeTitle')} coqui-call-summary__title`}>
          {CALL_TEXTS.done}
        </h1>
        <p className={`${typeClass('row')} coqui-call-summary__subtitle`}>
          {snapshot.summaryLine}
        </p>
        {snapshot.said.length > 0 && (
          <div className="coqui-speak-word-row">
            {snapshot.said.map((word) => (
              <CallWord key={word} word={word} language={language} lesson />
            ))}
          </div>
        )}
        {snapshot.helped.length > 0 && (
          <>
            <p className={`${typeClass('labelStrong')} coqui-call-summary__section`}>
              {SPEAK_WORDING.comingBack}
            </p>
            <div className="coqui-speak-word-row">
              {snapshot.helped.map((word) => (
                <CallWord key={word} word={word} language={language} lesson />
              ))}
            </div>
          </>
        )}
      </div>
      <div data-testid="call-end-back" className="coqui-speak-action">
        <NocheNextButton label={backLabel} onPress={onBack} />
      </div>
    </div>
  );
}

function CallLiveScreen({ placeId, callId = null }: CallScreenProps) {
  const options = useSpeakingOptions();
  const session = useSpeakingCallSession();
  const speakStorage = useSpeakStorage();
  const clock = useClock();
  const course = useCourseCatalog();
  const progress = useProgressStore();
  const entitlements = useEntitlements();
  const clips = useClipPlayer();
  const navigator = useAppNavigator();

  const language = courseLanguage(course);
  const speakTabName = language.tabNames.speak;
  const backLabel = SPEAK_WORDING.backToSpeak(speakTabName);

  const meter = useMemo(
    () => getCallMinutesMeter(session, entitlements, clock, speakStorage),
    [session, entitlements, clock, speakStorage],
  );

  const controller = useMemo(
    () =>
      new CallController({
        session,
        clock,
        course,
        progress,
        placeId,
        callId,
        entitlements,
        minutes: meter,
        clips,
        onClose: () => {
          navigator.back();
        },
      }),
    [session, clock, course, progress, placeId, callId, entitlements, meter, clips, navigator],
  );

  useEffect(() => {
    controller.open();
    if (
      takeCallLaunch(session, clock, progress, {
        type: 'callRoute',
        placeId,
        callId,
      })
    ) {
      void controller.start();
    }
    const handlePageHide = () => {
      controller.pageHide();
    };
    window.addEventListener('pagehide', handlePageHide);
    return () => {
      window.removeEventListener('pagehide', handlePageHide);
      controller.leave();
      controller.dispose();
    };
  }, [controller, session, clock, progress, placeId, callId]);

  const subscribe = useMemo(
    () => (listener: () => void) => controller.subscribe(listener),
    [controller],
  );
  const getSnapshot = useMemo(() => () => controller.getSnapshot(), [controller]);
  const snapshot = useSyncExternalStore(subscribe, getSnapshot, getSnapshot);

  useEffect(() => {
    if (!snapshot.ticking) return undefined;
    const id = window.setInterval(() => {
      controller.tick();
    }, CALL_TICK_MS);
    return () => {
      window.clearInterval(id);
    };
  }, [controller, snapshot.ticking]);

  if (snapshot.state === 'done') {
    return (
      <NocheScreen className="coqui-call-screen">
        <div
          data-testid="call-screen"
          aria-label={CALL_TEXTS.callPartner(language.partnerName)}
        >
          <CallDoneView
            language={language}
            snapshot={snapshot}
            backLabel={backLabel}
            onBack={() => {
              controller.close();
            }}
          />
        </div>
      </NocheScreen>
    );
  }

  const isError = snapshot.state === 'err';
  const showHelp = snapshot.state !== 'idle' && snapshot.state !== 'connecting';

  return (
    <NocheScreen className="coqui-call-screen">
      <div
        data-testid="call-screen"
        className="coqui-call-shell"
        dir={language.direction}
        aria-label={CALL_TEXTS.callPartner(language.partnerName)}
      >
        <div className="coqui-call-topbar">
          <div data-testid="call-close" className="coqui-call-close">
            <NocheIconButton
              icon="close"
              label={a11yLabel('close')}
              onPress={() => {
                controller.closeX();
              }}
            />
          </div>
          {!isError && snapshot.displayMinutes !== null && (
            <MinutesPill minutes={snapshot.displayMinutes} variant="call" />
          )}
        </div>

        {isError ? (
          <CallErrorView
            errorLine={snapshot.errorLine}
            errorBack={snapshot.errorBack}
            backLabel={backLabel}
            onBack={() => {
              controller.close();
            }}
          />
        ) : (
          <>
            <div className="coqui-call-transcript">
              {snapshot.pictureShown && snapshot.pictureWord !== null && (
                <div data-testid="call-picture" className="coqui-call-picture">
                  <NocheIcon icon="bookmark" size={16} />
                  <CourseText course={toCourseLanguage(language)} type="buttonStrong">
                    {snapshot.pictureWord}
                  </CourseText>
                </div>
              )}

              <div role="status" aria-live="polite">
                {snapshot.lineMuted ? (
                  <p
                    data-muted="true"
                    className={`${typeClass('bodyLarge')} coqui-call-line`}
                  >
                    {snapshot.dannyLine}
                  </p>
                ) : (
                  <CourseText
                    course={toCourseLanguage(language)}
                    as="p"
                    type="lessonLine"
                    className="coqui-call-line"
                  >
                    {snapshot.dannyLine}
                  </CourseText>
                )}
              </div>

              {snapshot.heardLine !== '' && (
                <div role="status" aria-live="polite">
                  <CourseText
                    course={toCourseLanguage(language)}
                    as="p"
                    type="cardTitle"
                    className="coqui-call-heard"
                  >
                    {snapshot.heardLine}
                  </CourseText>
                </div>
              )}

              {snapshot.note !== '' && (
                <p className={`${typeClass('body')} coqui-call-note`}>{snapshot.note}</p>
              )}
            </div>

            <div className="coqui-call-controls">
              <span className={`${typeClass('tabLabel')} coqui-call-timer`}>
                {snapshot.timerText}
              </span>
              <CallMicStage
                state={snapshot.state}
                language={language}
                ring={snapshot.ring}
                wave={snapshot.wave}
                label={snapshot.label}
                reduceMotion={options.reduceMotion ?? false}
                onTap={() => void controller.start()}
              />
              {showHelp && (
                <div
                  className="coqui-call-help"
                  data-pressed={snapshot.helpPressed ? 'true' : 'false'}
                >
                  <NocheOutlineButton
                    label={CALL_TEXTS.help}
                    ariaLabel={CALL_TEXTS.help}
                    onPress={() => {
                      controller.help();
                    }}
                  />
                </div>
              )}
            </div>
          </>
        )}
      </div>
    </NocheScreen>
  );
}

/** Live call screen (`call_screen.dart`: `CallScreen`). Enforces safe unavailable state when `callsAllowed` is false. */
export function CallScreen({ placeId, callId = null }: CallScreenProps) {
  const options = useSpeakingOptions();
  const appInfo = useAppInfo();
  const course = useCourseCatalog();
  const navigator = useAppNavigator();

  const language = courseLanguage(course);
  const speakTabName = language.tabNames.speak;
  const backLabel = SPEAK_WORDING.backToSpeak(speakTabName);
  const unavailableLine =
    options.callsLater ?? SPEAK_WORDING.callsLaterFor(language.partnerName);

  if (!appInfo.callsAllowed) {
    return (
      <CallUnavailableView
        language={language}
        message={unavailableLine}
        backLabel={backLabel}
        onBack={() => {
          navigator.back();
        }}
      />
    );
  }

  return <CallLiveScreen placeId={placeId} callId={callId} />;
}
