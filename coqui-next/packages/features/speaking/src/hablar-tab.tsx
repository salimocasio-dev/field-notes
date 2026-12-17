import {
  courseLanguage,
  type AppRoute,
  type CourseCatalog,
} from '@coqui/contracts';
import {
  CourseText,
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
  useHaptics,
  usePhoneVoice,
  useProgressStore,
  useSpeechListener,
} from '@coqui/wiring';
import { useCallback, useEffect, useMemo, useState, useSyncExternalStore } from 'react';
import type { AudioDiagnosticsHost } from './audio-diagnostics.ts';
import { getCallMinutesMeter } from './call-minutes.ts';
import {
  readCallPlan,
  rememberSpeakingUnlocked,
  requestCallLaunch,
  type CallRoute,
} from './call-plan.ts';
import { callVocabulary } from './call-review.ts';
import { loadPlaceCallWords, nextConversation } from './hablar-route.ts';
import {
  AudioDiagnosticsPanel,
  MinutesPill,
  SpeakingDashboard,
  SpeakingGate,
  toCourseLanguage,
} from './hablar-widgets.tsx';
import {
  useSpeakingCallSession,
  useSpeakingOptions,
  useSpeakStorage,
} from './speaking-context.tsx';
import { speechNote } from './speech-note.ts';
import { SPEAK_WORDING } from './wording.ts';
import './speaking.css';

export interface HablarTabProps {
  readonly callsLater?: string | undefined;
  readonly voiceTestLabel?: string | undefined;
  readonly showSpeechNote?: boolean;
  readonly showDiagnostics?: boolean;
  readonly diagnosticsHost?: AudioDiagnosticsHost | undefined;
  readonly completedCallIds?: ReadonlySet<string> | undefined;
  readonly shortCallsEnabled?: boolean;
}

function LockedFooter({ onOpenTown }: { readonly onOpenTown: () => void }) {
  return (
    <div className="coqui-speak-footer">
      <div className="coqui-speak-action">
        <NocheNextButton label={SPEAK_WORDING.town} onPress={onOpenTown} />
      </div>
    </div>
  );
}

function EmptyMinutesFooter({
  refillDate,
  onReview,
}: {
  readonly refillDate: Date;
  readonly onReview: () => void;
}) {
  return (
    <div className="coqui-speak-footer">
      <p className={`${typeClass('bodyLarge')} coqui-speak-message`}>
        {SPEAK_WORDING.noMinutes(refillDate)}
      </p>
      <div className="coqui-speak-action">
        <NocheNextButton
          label={SPEAK_WORDING.goTo(SPEAK_WORDING.reviewTabLabel)}
          onPress={onReview}
        />
      </div>
    </div>
  );
}

function PlansFooter({ onPlans }: { readonly onPlans: () => void }) {
  return (
    <div className="coqui-speak-footer">
      <p className={`${typeClass('bodyLarge')} coqui-speak-message`}>
        {SPEAK_WORDING.planCardTitle}
      </p>
      <div className="coqui-speak-action">
        <NocheNextButton label={SPEAK_WORDING.seePlans} onPress={onPlans} />
      </div>
    </div>
  );
}

function ComingSoonFooter({ message }: { readonly message: string }) {
  return (
    <div className="coqui-speak-footer">
      <p
        data-testid="speak-coming-soon"
        className={`${typeClass('bodyLarge')} coqui-speak-message`}
      >
        {message}
      </p>
    </div>
  );
}

function StartCallFooter({
  partnerName,
  onCall,
}: {
  readonly partnerName: string;
  readonly onCall: () => void;
}) {
  return (
    <div className="coqui-speak-footer">
      <div data-testid="speak-call-disc" className="coqui-speak-action">
        <NocheNextButton label={SPEAK_WORDING.callPartner(partnerName)} onPress={onCall} />
      </div>
    </div>
  );
}

const EMPTY_COMPLETED_CALL_IDS: ReadonlySet<string> = new Set();

/** Main Hablar tab (`hablar_tab.dart`: `HablarTab`). */
export function HablarTab(props: HablarTabProps) {
  const options = useSpeakingOptions();
  const course = useCourseCatalog();
  const progress = useProgressStore();
  const entitlements = useEntitlements();
  const appInfo = useAppInfo();
  const navigator = useAppNavigator();
  const clock = useClock();
  const haptics = useHaptics();
  const speech = useSpeechListener();
  const phoneVoice = usePhoneVoice();
  const clipPlayer = useClipPlayer();
  const callSession = useSpeakingCallSession();
  const speakStorage = useSpeakStorage();

  const callsLater = props.callsLater ?? options.callsLater;
  const voiceTestLabel =
    props.voiceTestLabel ??
    (options.voiceTest === undefined ? undefined : options.voiceTestEntry);
  const showSpeechNote = props.showSpeechNote ?? options.showSpeechNote ?? false;
  const showDiagnostics = props.showDiagnostics ?? options.showDiagnostics ?? false;
  const diagnosticsHost = props.diagnosticsHost ?? options.diagnosticsHost;
  const completedCallIds =
    props.completedCallIds ?? options.completedCallIds ?? EMPTY_COMPLETED_CALL_IDS;
  const shortCallsEnabled = props.shortCallsEnabled ?? options.shortCallsEnabled ?? false;

  const language = courseLanguage(course);
  const title = language.tabNames.speak;

  // Re-evaluate entitlement changes.
  const [, setEntitlementTick] = useState(0);
  useEffect(() => {
    return entitlements.changes.subscribe(() => {
      setEntitlementTick((value) => value + 1);
    });
  }, [entitlements]);

  // Observe progress changes.
  const [progressVersion, setProgressVersion] = useState(0);
  useEffect(() => {
    return progress.changes.subscribe(() => {
      setProgressVersion((value) => value + 1);
    });
  }, [progress]);
  const plan = useMemo(() => {
    if (progressVersion < 0) return readCallPlan(progress);
    return readCallPlan(progress);
  }, [progress, progressVersion]);

  useEffect(() => {
    rememberSpeakingUnlocked(progress, plan);
  }, [progress, plan]);

  const meter = useMemo(
    () => getCallMinutesMeter(callSession, entitlements, clock, speakStorage),
    [callSession, entitlements, clock, speakStorage],
  );

  const subscribeMeter = useMemo(
    () => (listener: () => void) => meter.subscribe(listener),
    [meter],
  );
  const remainingMinutes = useSyncExternalStore(
    subscribeMeter,
    () => meter.displayMinutes,
    () => meter.displayMinutes,
  );
  const empty = !meter.canStart;

  const route: CallRoute | null = useMemo(() => {
    if (!plan.open || progressVersion < 0) return null;
    return nextConversation(course, progress, {
      shortCallsEnabled,
      completed: completedCallIds,
    });
  }, [plan.open, course, progress, progressVersion, shortCallsEnabled, completedCallIds]);

  const [placeWordsState, setPlaceWordsState] = useState<{
    readonly course: CourseCatalog;
    readonly placeId: string;
    readonly words: readonly string[];
  } | null>(null);

  useEffect(() => {
    if (route === null) return undefined;
    const place = course.places.find((candidate) => candidate.id === route.placeId);
    if (place === undefined) return undefined;
    let active = true;
    void loadPlaceCallWords(course, place).then((result) => {
      if (active) {
        setPlaceWordsState({ course, placeId: route.placeId, words: result.words });
      }
    });
    return () => {
      active = false;
    };
  }, [course, route]);

  const reviewWords = useMemo(() => {
    if (route === null || placeWordsState === null) return [];
    if (placeWordsState.course !== course || placeWordsState.placeId !== route.placeId) {
      return [];
    }
    return callVocabulary(course, plan, placeWordsState.words).review;
  }, [course, plan, route, placeWordsState]);

  const [noteState, setNoteState] = useState<string | null>(null);
  useEffect(() => {
    if (!showSpeechNote) return undefined;
    let active = true;
    void speechNote({ speech, progress, clock }).then((loadedNote) => {
      if (active) setNoteState(loadedNote);
    });
    return () => {
      active = false;
    };
  }, [showSpeechNote, speech, progress, clock]);
  const note = showSpeechNote ? noteState : null;

  const go = useCallback(
    (target: AppRoute) => {
      haptics.tick();
      navigator.go(target);
    },
    [haptics, navigator],
  );

  const handleCallTap = useCallback(() => {
    if (route === null) return;
    if (!appInfo.callsAllowed || !entitlements.has('calls') || !meter.canStart || !readCallPlan(progress).open) {
      return;
    }
    haptics.tick();
    requestCallLaunch(callSession, navigator, clock, progress, route);
  }, [appInfo.callsAllowed, callSession, clock, entitlements, haptics, meter.canStart, navigator, progress, route]);

  const diagnosticsOptions = useMemo(
    () => ({
      clock,
      appInfo,
      language,
      entitlements,
      speechListener: speech,
      phoneVoice,
      clipPlayer,
      callSession,
    }),
    [appInfo, callSession, clipPlayer, clock, entitlements, language, phoneVoice, speech],
  );

  const sessionAvailable = appInfo.callsAllowed ? callSession.available : false;
  const unavailableLine = callsLater ?? SPEAK_WORDING.callsLaterFor(language.partnerName);

  const renderFooter = () => {
    if (!plan.open) {
      return (
        <LockedFooter
          onOpenTown={() => {
            go({ type: 'tabRoute', tab: 'map' });
          }}
        />
      );
    }
    if (!appInfo.callsAllowed) {
      return <ComingSoonFooter message={unavailableLine} />;
    }
    if (empty) {
      return (
        <EmptyMinutesFooter
          refillDate={meter.now}
          onReview={() => {
            go({ type: 'reviewRoute', practice: false });
          }}
        />
      );
    }
    if (!entitlements.has('calls')) {
      return (
        <PlansFooter
          onPlans={() => {
            go({ type: 'plansRoute' });
          }}
        />
      );
    }
    if (route === null || !sessionAvailable) {
      return <ComingSoonFooter message={unavailableLine} />;
    }
    return <StartCallFooter partnerName={language.partnerName} onCall={handleCallTap} />;
  };

  return (
    <NocheScreen>
      <div className="coqui-speak-shell" dir={language.direction}>
        <header className="coqui-speak-header">
          <CourseText
            course={toCourseLanguage(language)}
            as="h1"
            type="pageTitle"
            className="coqui-speak-title"
          >
            {title}
          </CourseText>
          {plan.open && appInfo.callsAllowed && remainingMinutes !== null && !empty && (
            <MinutesPill minutes={remainingMinutes} variant="dashboard" />
          )}
        </header>

        {plan.open ? (
          <SpeakingDashboard
            plan={plan}
            words={reviewWords}
            language={language}
            empty={empty}
            onWords={() => {
              go({ type: 'tabRoute', tab: 'words' });
            }}
          />
        ) : (
          <SpeakingGate count={plan.speaking.size} partnerName={language.partnerName} />
        )}

        {voiceTestLabel !== undefined && (
          <NocheOutlineButton
            label={voiceTestLabel}
            onPress={() => {
              go({ type: 'voiceTestRoute' });
            }}
          />
        )}

        {note !== null && (
          <p className={`${typeClass('bodyLarge')} coqui-speak-message`}>{note}</p>
        )}

        {showDiagnostics && (
          <AudioDiagnosticsPanel
            diagnosticsOptions={diagnosticsOptions}
            host={diagnosticsHost}
          />
        )}

        {renderFooter()}
      </div>
    </NocheScreen>
  );
}
