import {
  courseLanguage,
  wordPicturePath,
  type CourseCatalog,
  type Language,
  type ProgressStore,
  type ReviewPair,
} from '@coqui/contracts';
import {
  CourseText,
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
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import type { CallSession } from './call-contracts.ts';
import {
  CALL_TICK_MS,
  CallController,
  type CallSnapshot,
} from './call-controller.ts';
import { getCallMinutesMeter } from './call-minutes.ts';
import { takeCallLaunch } from './call-plan.ts';
import { CALL_TEXTS } from './call-text.ts';
import { CallMicStage } from './call-widgets.tsx';
import { resolveCallBrief } from './hablar-route.ts';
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

function callWordPictureUrl(relPath: string): string | null {
  if (typeof document === 'undefined') return null;
  return new URL(relPath, new URL('./historia/libros/', document.baseURI)).href;
}

function CallWordPicture({
  course,
  pair,
  language,
}: {
  readonly course: CourseCatalog;
  readonly pair: ReviewPair;
  readonly language: Language;
}) {
  const relPath = wordPicturePath(course, pair.word);
  const imgUrl = relPath === null ? null : callWordPictureUrl(relPath);
  const [failedUrl, setFailedUrl] = useState<string | null>(null);
  const showImg = imgUrl !== null && failedUrl !== imgUrl;
  const label = pair.say !== '' ? pair.say : pair.word;

  return (
    <div data-testid="call-picture" className="coqui-call-picture">
      {showImg && (
        <img
          src={imgUrl}
          alt={label}
          className="coqui-call-picture__img"
          onError={() => {
            setFailedUrl(imgUrl);
          }}
        />
      )}
      <CourseText
        course={toCourseLanguage(language)}
        type="rowTitle"
        className="coqui-call-picture__label"
      >
        {label}
      </CourseText>
    </div>
  );
}

function CallTopBar({
  onClose,
  minutes,
}: {
  readonly onClose: () => void;
  readonly minutes: number | null;
}) {
  return (
    <div className="coqui-call-topbar">
      <div data-testid="call-close" className="coqui-call-close">
        <NocheIconButton icon="close" iconSize={20} label={CALL_TEXTS.closeCall} onPress={onClose} />
      </div>
      {minutes !== null && <MinutesPill minutes={minutes} variant="call" />}
    </div>
  );
}

function CallArrival({
  line,
  lineTestId,
  backLabel,
  onBack,
}: {
  readonly line: string;
  readonly lineTestId?: string | undefined;
  readonly backLabel: string | null;
  readonly onBack: () => void;
}) {
  return (
    <div className="coqui-call-arrival">
      <p
        data-testid={lineTestId}
        dir="ltr"
        className={`${typeClass('lessonPrompt')} coqui-call-error__line`}
      >
        {line}
      </p>
      {backLabel !== null && (
        <div data-testid="call-error-back" className="coqui-speak-action">
          <NocheNextButton label={backLabel} onPress={onBack} />
        </div>
      )}
    </div>
  );
}

function CallUnavailableView({
  language,
  message,
  lineTestId,
  backLabel,
  reduceMotion,
  onBack,
}: {
  readonly language: Language;
  readonly message: string;
  readonly lineTestId?: string | undefined;
  readonly backLabel: string;
  readonly reduceMotion: boolean;
  readonly onBack: () => void;
}) {
  return (
    <NocheScreen className="coqui-call-screen">
      <section
        data-testid="call-screen"
        className="coqui-call-shell"
        data-reduce={reduceMotion ? 'true' : 'false'}
        dir={language.direction}
        aria-label={CALL_TEXTS.callPartner(language.partnerName)}
      >
        <CallTopBar onClose={onBack} minutes={null} />
        <div className="coqui-call-error" role="status" aria-live="polite">
          <CallArrival
            line={message}
            lineTestId={lineTestId}
            backLabel={backLabel}
            onBack={onBack}
          />
        </div>
      </section>
    </NocheScreen>
  );
}

function CallDoneView({
  language,
  snapshot,
  backLabel,
  reduceMotion,
  onBack,
}: {
  readonly language: Language;
  readonly snapshot: CallSnapshot;
  readonly backLabel: string;
  readonly reduceMotion: boolean;
  readonly onBack: () => void;
}) {
  return (
    <section
      data-testid="call-screen"
      className="coqui-call-shell"
      data-reduce={reduceMotion ? 'true' : 'false'}
      dir={language.direction}
      aria-label={CALL_TEXTS.callPartner(language.partnerName)}
    >
      <div className="coqui-call-summary">
        <h1 className={`${typeClass('placeTitle')} coqui-call-summary__title`}>
          {CALL_TEXTS.done}
        </h1>
        <p className={`${typeClass('row')} coqui-call-summary__subtitle`}>
          {snapshot.summaryLine}
        </p>
        <div className="coqui-call-words">
          {snapshot.said.map((word) => (
            <CallWord key={word} word={word} language={language} lesson />
          ))}
        </div>
        {snapshot.helped.length > 0 && (
          <>
            <p className={`${typeClass('labelStrong')} coqui-call-summary__section`}>
              {SPEAK_WORDING.comingBack}
            </p>
            <div className="coqui-call-words">
              {snapshot.helped.map((word) => (
                <CallWord key={word} word={word} language={language} lesson />
              ))}
            </div>
          </>
        )}
      </div>
      <div data-testid="call-end-back" className="coqui-call-end">
        <NocheNextButton label={backLabel} onPress={onBack} />
      </div>
    </section>
  );
}

interface LaunchIntent {
  readonly key: string;
  readonly session: CallSession;
  readonly progress: ProgressStore;
  pending: boolean;
}

const NOOP_SUBSCRIBE = (): (() => void) => () => {};
const NULL_SNAPSHOT = (): CallSnapshot | null => null;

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

  const [controller, setController] = useState<CallController | null>(null);
  const launchIntentRef = useRef<LaunchIntent | null>(null);

  useEffect(() => {
    const routeKey = `${placeId}:${callId ?? ''}`;
    let intent = launchIntentRef.current;
    if (
      intent === null ||
      intent.key !== routeKey ||
      intent.session !== session ||
      intent.progress !== progress
    ) {
      const taken = takeCallLaunch(session, clock, progress, {
        type: 'callRoute',
        placeId,
        callId,
      });
      intent = {
        key: routeKey,
        session,
        progress,
        pending: taken,
      };
      launchIntentRef.current = intent;
    }

    const ctrl = new CallController({
      session,
      clock,
      course,
      progress,
      placeId,
      callId,
      entitlements,
      minutes: meter,
      clips,
      onSessionStart: () => {
        const current = launchIntentRef.current;
        if (
          current !== null &&
          current.key === routeKey &&
          current.session === session &&
          current.progress === progress
        ) {
          current.pending = false;
        }
      },
      onClose: () => {
        navigator.go({ type: 'tabRoute', tab: 'speak' });
      },
    });
    setController(ctrl);
    ctrl.open();

    if (intent.pending) {
      void ctrl.start();
    }

    const handlePageHide = () => {
      ctrl.pageHide();
    };
    window.addEventListener('pagehide', handlePageHide);
    return () => {
      window.removeEventListener('pagehide', handlePageHide);
      ctrl.leave();
      ctrl.dispose();
      setController((current) => (current === ctrl ? null : current));
    };
  }, [session, clock, course, progress, placeId, callId, entitlements, meter, clips, navigator]);

  const subscribe = useMemo(
    () =>
      controller === null
        ? NOOP_SUBSCRIBE
        : (listener: () => void) => controller.subscribe(listener),
    [controller],
  );
  const getSnapshot = useMemo<() => CallSnapshot | null>(
    () => (controller === null ? NULL_SNAPSHOT : () => controller.getSnapshot()),
    [controller],
  );
  const snapshot = useSyncExternalStore(subscribe, getSnapshot, getSnapshot);
  const ticking = snapshot?.ticking ?? false;
  const reduceMotion = options.reduceMotion ?? false;

  useEffect(() => {
    if (controller === null || !ticking) return undefined;
    const id = window.setInterval(() => {
      controller.tick();
    }, CALL_TICK_MS);
    return () => {
      window.clearInterval(id);
    };
  }, [controller, ticking]);

  if (controller === null || snapshot === null) {
    return (
      <NocheScreen className="coqui-call-screen">
        <section
          data-testid="call-screen"
          className="coqui-call-shell"
          data-reduce={reduceMotion ? 'true' : 'false'}
          dir={language.direction}
          aria-label={CALL_TEXTS.callPartner(language.partnerName)}
        />
      </NocheScreen>
    );
  }

  if (snapshot.state === 'done') {
    return (
      <NocheScreen className="coqui-call-screen">
        <CallDoneView
          language={language}
          snapshot={snapshot}
          backLabel={backLabel}
          reduceMotion={reduceMotion}
          onBack={() => {
            controller.close();
          }}
        />
      </NocheScreen>
    );
  }

  const isError = snapshot.state === 'err';
  const showHelp = snapshot.state !== 'idle' && snapshot.state !== 'connecting';
  const partnerLine = snapshot.dannyLine;
  const heardLine = snapshot.heardLine;

  return (
    <NocheScreen className="coqui-call-screen">
      <section
        data-testid="call-screen"
        className="coqui-call-shell"
        data-reduce={reduceMotion ? 'true' : 'false'}
        dir={language.direction}
        aria-label={CALL_TEXTS.callPartner(language.partnerName)}
      >
        <CallTopBar
          onClose={() => {
            controller.closeX();
          }}
          minutes={isError ? null : snapshot.displayMinutes}
        />

        {isError ? (
          <div className="coqui-call-error" role="status" aria-live="polite">
            <CallArrival
              line={snapshot.errorLine}
              backLabel={snapshot.errorBack ? backLabel : null}
              onBack={() => {
                controller.close();
              }}
            />
          </div>
        ) : (
          <>
            <div className="coqui-call-transcript">
              <div role="status" aria-live="polite">
                <div
                  key={partnerLine}
                  className="coqui-call-rise"
                  data-rise={partnerLine === '' ? 'false' : 'true'}
                >
                  {snapshot.lineMuted ? (
                    <p
                      data-muted="true"
                      className={`${typeClass('bodyLarge')} coqui-call-line`}
                    >
                      {partnerLine}
                    </p>
                  ) : (
                    <CourseText
                      course={toCourseLanguage(language)}
                      as="p"
                      type="lessonLine"
                      className="coqui-call-line"
                    >
                      {partnerLine}
                    </CourseText>
                  )}
                </div>
              </div>

              <div className="coqui-call-heard-slot" role="status" aria-live="polite">
                <div
                  key={heardLine}
                  className="coqui-call-rise"
                  data-rise={heardLine === '' ? 'false' : 'true'}
                >
                  <CourseText
                    course={toCourseLanguage(language)}
                    as="p"
                    type="cardTitle"
                    className="coqui-call-heard"
                  >
                    {heardLine}
                  </CourseText>
                </div>
              </div>

              {snapshot.pictureFromTool && snapshot.pictureShown && snapshot.picturePair !== null && (
                <div className="coqui-call-picture-slot" role="status" aria-live="polite">
                  <div
                    key={snapshot.picturePair.word}
                    className="coqui-call-rise"
                    data-rise="true"
                  >
                    <CallWordPicture
                      course={course}
                      pair={snapshot.picturePair}
                      language={language}
                    />
                  </div>
                </div>
              )}

              {snapshot.note !== '' && (
                <div className="coqui-call-note-slot" role="status" aria-live="polite">
                  <div
                    key={snapshot.note}
                    className="coqui-call-rise"
                    data-rise="true"
                  >
                    <p
                      data-testid="call-note"
                      dir="ltr"
                      className={`${typeClass('body')} coqui-call-note`}
                    >
                      {snapshot.note}
                    </p>
                  </div>
                </div>
              )}
            </div>

            <div className="coqui-call-controls">
              <CallMicStage
                state={snapshot.state}
                language={language}
                ring={snapshot.ring}
                wave={snapshot.wave}
                label={snapshot.label}
                reduceMotion={reduceMotion}
                onTap={() => void controller.start()}
              />
              <div
                data-testid="call-help"
                className="coqui-call-help"
                data-visible={showHelp ? 'true' : 'false'}
                data-pressed={snapshot.helpPressed ? 'true' : 'false'}
                inert={!showHelp}
              >
                <NocheOutlineButton
                  label={CALL_TEXTS.help}
                  ariaLabel={CALL_TEXTS.help}
                  onPress={
                    showHelp
                      ? () => {
                          controller.help();
                        }
                      : undefined
                  }
                />
              </div>
            </div>
          </>
        )}
      </section>
    </NocheScreen>
  );
}

/** Live call screen (`call_screen.dart`: `CallScreen`). Enforces safe unavailable state when `callsAllowed` is false. */
export function CallScreen({ placeId, callId = null }: CallScreenProps) {
  const options = useSpeakingOptions();
  const appInfo = useAppInfo();
  const course = useCourseCatalog();
  const entitlements = useEntitlements();
  const navigator = useAppNavigator();

  const [, setEntitlementTick] = useState(0);
  useEffect(() => {
    return entitlements.changes.subscribe(() => {
      setEntitlementTick((value) => value + 1);
    });
  }, [entitlements]);

  const language = courseLanguage(course);
  const speakTabName = language.tabNames.speak;
  const backLabel = SPEAK_WORDING.backToSpeak(speakTabName);
  const unavailableLine =
    options.callsLater ?? SPEAK_WORDING.callsLaterFor(language.partnerName);
  const goToSpeak = () => {
    navigator.go({ type: 'tabRoute', tab: 'speak' });
  };

  if (!appInfo.callsAllowed) {
    return (
      <CallUnavailableView
        language={language}
        message={unavailableLine}
        lineTestId="speak-coming-soon"
        backLabel={backLabel}
        reduceMotion={options.reduceMotion ?? false}
        onBack={goToSpeak}
      />
    );
  }

  if (!entitlements.has('calls')) {
    return (
      <CallUnavailableView
        language={language}
        message={SPEAK_WORDING.callsNotOpenForYou(language.partnerName)}
        backLabel={backLabel}
        reduceMotion={options.reduceMotion ?? false}
        onBack={goToSpeak}
      />
    );
  }

  const place = course.places.find((candidate) => candidate.id === placeId) ?? null;
  const brief = resolveCallBrief(course, placeId, callId);
  if (place === null || brief === null) {
    return (
      <CallUnavailableView
        language={language}
        message={unavailableLine}
        lineTestId="speak-coming-soon"
        backLabel={backLabel}
        reduceMotion={options.reduceMotion ?? false}
        onBack={goToSpeak}
      />
    );
  }

  return <CallLiveScreen placeId={placeId} callId={callId} />;
}
