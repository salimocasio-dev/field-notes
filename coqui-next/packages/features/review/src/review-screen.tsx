import type { Language } from '@coqui/contracts';
import { NocheScreen, typeClass } from '@coqui/ui';
import { useEffect, useMemo, useState, useSyncExternalStore } from 'react';
import { stageMax } from '@coqui/contracts';
import { Dashes } from './dashes';
import { EndView } from './end-view';
import { LessonFrame } from './frame';
import { REVIEW_CAP } from './items';
import { loadWordPictures, wordPictureUrl } from './pictures';
import { isScoredRound, RoundGame } from './round';
import { ReviewSession, type ReviewSessionOptions, type ReviewSnapshot } from './session';
import { NextButton, SkipSpeaking } from './next-slot';
import { StartView, type FrameBase } from './start-view';
import { wording } from './wording';
import './review-screen.css';

export interface ReviewScreenProps {
  readonly services: ReviewSessionOptions | null;
  readonly onClose: () => void;
  readonly onDone?: () => void;
  readonly onAddWord?: () => void;
  readonly imageUrl?: (path: string) => string;
}

export function ReviewScreen({ services, imageUrl = wordPictureUrl, ...actions }: ReviewScreenProps) {
  if (!services) {
    return (
      <NocheScreen as="section" className="review-screen">
        <LessonFrame onClose={actions.onClose} showSound={false}>
          <div className="rv-centered"><p className={typeClass('bodyLarge')}>{wording.unavailable}</p></div>
        </LessonFrame>
      </NocheScreen>
    );
  }
  return <AvailableReview services={services} actions={actions} imageUrl={imageUrl} />;
}

type ReviewActions = Pick<ReviewScreenProps, 'onClose' | 'onDone' | 'onAddWord'>;

function AvailableReview({ services, actions, imageUrl }: {
  readonly services: ReviewSessionOptions;
  readonly actions: ReviewActions;
  readonly imageUrl: (path: string) => string;
}) {
  const options = useMemo(() => ({
    ...services,
    loadPictures: services.loadPictures ?? ((paths, signal) => loadWordPictures(paths, imageUrl, signal)),
  }), [services, imageUrl]);
  const [active, setActive] = useState<{ options: ReviewSessionOptions; session: ReviewSession } | null>(null);
  useEffect(() => {
    const session = new ReviewSession(options);
    setActive({ options, session });
    return () => { session.close(); };
  }, [options]);
  if (!active || active.options !== options) {
    return (
      <NocheScreen as="section" className="review-screen">
        <LessonFrame onClose={actions.onClose} showSound={false}>
          <div className="rv-centered"><p role="status" className={typeClass('bodyLarge')}>{wording.preparing}</p></div>
        </LessonFrame>
      </NocheScreen>
    );
  }
  return <SessionView session={active.session} language={services.language} imageUrl={imageUrl} actions={actions}
    cap={Math.min(services.review?.cap ?? REVIEW_CAP, REVIEW_CAP)} stageMax={stageMax(services.progress)} />;
}

/** The dashes: one for each planned word, none for a review with no words. */
function progressOf(snapshot: ReviewSnapshot) {
  const { screen, round, dashes } = snapshot;
  if (dashes.size === 0) return undefined;
  const words = [...dashes.keys()];
  const current = screen === 'play' && round?.target && isScoredRound(round) ? words.indexOf(round.target.word) : -1;
  return <Dashes marks={[...dashes.values()]} current={current === -1 ? null : current} />;
}

function SessionView({ session, actions, language, imageUrl, cap, stageMax: max }: {
  readonly session: ReviewSession;
  readonly actions: ReviewActions;
  readonly language: Language;
  readonly imageUrl: (path: string) => string;
  readonly cap: number;
  readonly stageMax: number;
}) {
  const snapshot = useSyncExternalStore(session.subscribe, session.getSnapshot, session.getSnapshot);
  const { screen, round } = snapshot;
  const leave = (action: () => void) => {
    session.close();
    action();
  };
  const close = () => { leave(actions.onClose); };
  const done = () => { leave(actions.onDone ?? actions.onClose); };
  const base: FrameBase = {
    onClose: close, muted: snapshot.muted, onSound: () => { session.toggleSound(); }, dashes: progressOf(snapshot),
  };
  return (
    <NocheScreen as="section" className="review-screen">
      {screen === 'start' && <StartView snapshot={snapshot} language={language} cap={cap} base={base} start={() => void session.start()}
        addWord={actions.onAddWord ? () => { leave(actions.onAddWord ?? actions.onClose); } : undefined} done={done} />}
      {screen === 'play' && (
        <LessonFrame {...base} foot={(
          <div className="rv-next-slot" data-testid="next-slot">
            {round?.phase === 'reveal' && (
              <div data-testid="review-next-button"><NextButton onPress={() => { session.next(); }} /></div>
            )}
            {round?.item.kind === 'say' && round.phase !== 'reveal' && (
              <div data-testid="review-skip-speaking"><SkipSpeaking onPress={() => { session.skipSpeech(); }} /></div>
            )}
          </div>
        )}>
          <div className="rv-col" data-round={round ? true : undefined}>
            {round ? <RoundGame key={round.key} round={round} session={session} language={language}
              imageUrl={imageUrl} streak={snapshot.streak} muted={snapshot.muted} /> : <p role="status" className={typeClass('bodyLarge')}>{wording.preparing}</p>}
          </div>
        </LessonFrame>
      )}
      {screen === 'end' && (
        <EndView summary={snapshot.summary} practice={snapshot.plan.practice} language={language} stageMax={max} base={base}
          replay={(row) => { session.replaySummary(row); }} done={done} />
      )}
    </NocheScreen>
  );
}
