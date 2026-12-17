import type { Language } from '@coqui/contracts';
import { CourseText, NocheIcon, NocheIconButton, NocheNextButton, NocheScreen, typeClass } from '@coqui/ui';
import { useEffect, useMemo, useState, useSyncExternalStore } from 'react';
import { loadWordPictures, wordPictureUrl } from './pictures';
import { isScoredRound, RoundGame } from './review-games';
import { ReviewSession, type ReviewSessionOptions, type ReviewSnapshot, type ReviewSummaryRow } from './session';
import { missedSubtitle, sessionMeta, whenBack, wording, wordsRight } from './wording';
import './review.css';

export interface ReviewScreenProps {
  readonly services: ReviewSessionOptions | null;
  readonly onClose: () => void;
  readonly onDone?: () => void;
  readonly onAddWord?: () => void;
  readonly imageUrl?: (path: string) => string;
}

function CloseButton({ close }: { readonly close: () => void }) {
  return <div data-testid="noche-lesson-close"><NocheIconButton icon="close" label={wording.close} onPress={close} /></div>;
}

export function ReviewScreen({ services, imageUrl = wordPictureUrl, ...actions }: ReviewScreenProps) {
  if (!services) {
    return (
      <NocheScreen as="section" className="review-screen">
        <header className="review-top"><CloseButton close={actions.onClose} /></header>
        <div className="review-start">
          <h1 className={typeClass('lessonLine')}>{wording.title}</h1>
          <p>{wording.unavailable}</p>
        </div>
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
        <header className="review-top"><CloseButton close={actions.onClose} /></header>
        <p role="status">{wording.preparing}</p>
      </NocheScreen>
    );
  }
  return <SessionView session={active.session} language={services.language} imageUrl={imageUrl} actions={actions} />;
}

function SessionView({ session, actions, language, imageUrl }: {
  readonly session: ReviewSession;
  readonly actions: ReviewActions;
  readonly language: Language;
  readonly imageUrl: (path: string) => string;
}) {
  const snapshot = useSyncExternalStore(session.subscribe, session.getSnapshot, session.getSnapshot);
  const { screen, round } = snapshot;
  const leave = (action: () => void) => {
    session.close();
    action();
  };
  const close = () => { leave(actions.onClose); };
  const done = () => { leave(actions.onDone ?? actions.onClose); };
  return (
    <NocheScreen as="section" className="review-screen">
      {screen !== 'end' && (
        <header className="review-top">
          <CloseButton close={close} />
          {screen === 'play' && (
            <ol className="review-dashes" aria-label={wording.progress}>
              {[...snapshot.dashes].map(([word, mark], index) => (
                <li key={word} data-mark={mark} data-active={round?.target?.word === word && isScoredRound(round) || undefined}
                  aria-label={`Word ${String(index + 1)}, ${mark}`} />
              ))}
            </ol>
          )}
          <div className="review-sound">
            <NocheIconButton icon="speaker" label={snapshot.muted ? wording.unmute : wording.mute}
              onPress={() => { session.toggleSound(); }} />
          </div>
        </header>
      )}
      {screen === 'start' && <Start snapshot={snapshot} language={language} start={() => void session.start()}
        addWord={actions.onAddWord ? () => { leave(actions.onAddWord ?? actions.onClose); } : undefined} done={done} />}
      {screen === 'play' && (
        <div className="review-round">
          {round ? <RoundGame key={round.key} round={round} session={session} language={language}
            imageUrl={imageUrl} streak={snapshot.streak} /> : <p role="status">{wording.preparing}</p>}
          <div className="review-next" data-testid="next-slot">
            {round?.phase === 'reveal' && (
              <div data-testid="review-next-button"><NocheNextButton label={wording.next} onPress={() => { session.next(); }} /></div>
            )}
          </div>
        </div>
      )}
      {screen === 'end' && <Summary snapshot={snapshot} language={language} imageUrl={imageUrl}
        replay={(row) => { session.replaySummary(row); }} close={done} />}
    </NocheScreen>
  );
}

function Start({ snapshot, language, start, addWord, done }: {
  readonly snapshot: ReviewSnapshot;
  readonly language: Language;
  readonly start: () => void;
  readonly addWord: (() => void) | undefined;
  readonly done: () => void;
}) {
  const { plan, allHaveAlternates } = snapshot;
  const count = plan.entries.length;
  if (count === 0) return <EmptyReview addWord={addWord} done={done} />;
  const minutes = Math.max(1, Math.round(plan.queue.length * 17 / 60));
  const words = plan.entries.slice(0, 4);
  const course = { lang: language.code, dir: language.direction, script: language.script };
  return (
    <div className="review-start">
      <h1 className={typeClass('lessonLine')}>{wording.title}</h1>
      {plan.practice && <p>{wording.practice}</p>}
      <p>{allHaveAlternates ? wording.alternateHint : wording.hint}</p>
      <p className="review-muted">{sessionMeta(count, minutes, plan.practice)}</p>
      {plan.entries.some(({ target }) => target.added) && (
        <div className="review-start-card" data-testid="review-start-card">
          <h2 className={typeClass('rowTitle')}>{wording.inThisReview}</h2>
          <ul>
            {words.map(({ target }) => (
              <li key={target.word}>
                <CourseText course={course} type="rowTitle">{target.word}</CourseText>
                {target.meaning && <span lang="en">{target.meaning}</span>}
                {target.added && <span className="review-added">{wording.added}</span>}
              </li>
            ))}
          </ul>
          {count > words.length && <p>And {count - words.length} more</p>}
        </div>
      )}
      <button type="button" className="noche-pressable review-start-disc" data-testid="review-start-disc"
        aria-label={wording.start} onClick={start}><NocheIcon icon="play" size={34} /></button>
    </div>
  );
}

function EmptyReview({ addWord, done }: { readonly addWord: (() => void) | undefined; readonly done: () => void }) {
  return (
    <div className="review-start">
      <h1 className={typeClass('lessonLine')}>{wording.title}</h1>
      <p>{wording.nothingYet}</p>
      <p>{wording.nothingYetSub}</p>
      <div data-testid="review-empty-back-button">
        <NocheNextButton label={addWord ? wording.addWord : wording.backToWords} onPress={addWord ?? done} />
      </div>
      {addWord && <p className="review-muted">{wording.addWordNote}</p>}
    </div>
  );
}

function Summary({ snapshot, language, imageUrl, replay, close }: {
  readonly snapshot: ReviewSnapshot;
  readonly language: Language;
  readonly imageUrl: (path: string) => string;
  readonly replay: (row: ReviewSummaryRow) => void;
  readonly close: () => void;
}) {
  const missed = snapshot.summary.filter((row) => !row.ok);
  const right = snapshot.summary.filter((row) => row.ok);
  const practice = snapshot.plan.practice;
  return (
    <div className="review-end">
      <h1 className={typeClass('lessonLine')}>{wording.done}</h1>
      <p>{wordsRight(right.length, snapshot.summary.length)}</p>
      {[
        { heading: practice ? wording.missed : wording.comingBack, rows: missed, subtitle: missedSubtitle(missed.map(({ days }) => days), practice) },
        { heading: practice ? wording.right : wording.gotItFirst, rows: right, subtitle: practice ? '' : wording.movingUpSub },
      ].map(({ heading, rows, subtitle }) => rows.length > 0 && (
        <section key={heading}>
          <h2 className={typeClass('rowTitle')}>{heading}</h2>
          {subtitle && <p className="review-muted">{subtitle}</p>}
          <ul className="review-summary-rows">
            {rows.map((row) => (
              <li key={row.target.word}>
                <button type="button" className="noche-pressable review-summary-row" onClick={() => { replay(row); }}>
                  {row.picture && <img src={imageUrl(row.picture)} alt="" loading="lazy"
                    onError={(event) => { event.currentTarget.hidden = true; }} />}
                  <span className="review-summary-text">
                    <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }} type="rowTitle">{row.target.word}</CourseText>
                    {row.target.own && row.target.meaning && <span lang="en">{row.target.meaning}</span>}
                    <CourseText course={{ lang: language.code, dir: language.direction, script: language.script }}>{row.text}</CourseText>
                    {!practice && row.days !== null && <span className="review-muted">back {whenBack(row.days)}</span>}
                  </span>
                  <NocheIcon icon="speaker" size={24} />
                </button>
              </li>
            ))}
          </ul>
        </section>
      ))}
      <div data-testid="review-end-action"><NocheNextButton label={wording.backToWords} onPress={close} /></div>
    </div>
  );
}
