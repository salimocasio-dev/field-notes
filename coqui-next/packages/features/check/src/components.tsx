import type { Language } from '@coqui/contracts';
import { CourseText as NocheCourseText, NocheNextButton, NocheOutlineButton, NocheRoot, NocheScreen } from '@coqui/ui';
import { useLayoutEffect, useRef, type ComponentProps, type ReactNode } from 'react';
import type { CheckPassage } from './models.ts';
import { copy, timeText } from './wording.ts';
import './check.css';

export function CourseText({ course, ...props }: Omit<ComponentProps<typeof NocheCourseText>, 'course'> & { readonly course: Language }) {
  return <NocheCourseText {...props} course={{ lang: course.code, dir: course.direction, script: course.script }} />;
}

export type PictureResolver = (path: string) => string | null | undefined;

export function CheckFrame({ title, detail, back, children }: {
  readonly title: string; readonly detail?: ReactNode; readonly back?: () => void; readonly children: ReactNode;
}) {
  const heading = useRef<HTMLHeadingElement>(null);
  useLayoutEffect(() => { heading.current?.focus(); }, [title]);
  return (
    <NocheRoot>
      <NocheScreen className="check-screen">
        <header className="check-header">
          {back === undefined ? null : <NocheOutlineButton label={copy.back} onPress={back} expand={false} />}
          <h1 ref={heading} tabIndex={-1} className="noche-type-page-title">{title}</h1>
          {detail}
        </header>
        <div className="check-body">{children}</div>
      </NocheScreen>
    </NocheRoot>
  );
}

export function TimerLabel({ label, ms }: { readonly label: string; readonly ms: number }) {
  return <span className="check-clock" role="timer" aria-label={label}><span>{label}</span> {timeText(ms)}</span>;
}

export function Picture({ path, resolve, description = copy.picture }: {
  readonly path: string; readonly resolve: PictureResolver; readonly description?: string;
}) {
  const src = resolve(path);
  return src == null || src === '' ? <span role="img" aria-label={description}>{copy.pictureUnavailable}</span> :
    <img className="check-picture" src={src} alt={description} />;
}

export function PassageView({ passage, language, resolve, points, body }: {
  readonly passage: CheckPassage; readonly language: Language; readonly resolve: PictureResolver;
  readonly points?: readonly string[] | undefined;
  readonly body?: ReactNode;
}) {
  const visiblePoints = points ?? passage.points;
  return (
    <article className="check-passage">
      {passage.title === undefined ? null : <CourseText as="h3" course={language}>{passage.title}</CourseText>}
      {passage.picture === undefined ? null : <Picture path={passage.picture} resolve={resolve} />}
      {body ?? (passage.text === undefined ? null : <CourseText as="p" course={language}>{passage.text}</CourseText>)}
      {visiblePoints.length === 0 ? null : (
        <ul>{visiblePoints.map((point, index) => <li key={index}><CourseText course={language}>{point}</CourseText></li>)}</ul>
      )}
    </article>
  );
}

export function Choice({ children, selected, disabled = false, onPress }: {
  readonly children: ReactNode; readonly selected: boolean; readonly disabled?: boolean; readonly onPress: () => void;
}) {
  return (
    <button className="check-choice" type="button" aria-pressed={selected} disabled={disabled} onClick={onPress}>
      {children}
    </button>
  );
}

export interface Confirmation {
  readonly title: string;
  readonly body: string;
  readonly label: string;
  readonly confirm: () => void;
}
export function Confirm({ request, close }: { readonly request: Confirmation; readonly close: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const element = dialog.current;
    if (typeof element?.showModal === 'function') element.showModal();
    else element?.setAttribute('open', '');
    return () => { if (typeof element?.close === 'function') element.close(); };
  }, []);
  return (
    <dialog ref={dialog} className="check-dialog" aria-label={request.title}
      onCancel={(event) => { event.preventDefault(); close(); }}>
      <h2>{request.title}</h2>
      <p>{request.body}</p>
      <NocheOutlineButton label={copy.keepWorking} onPress={close} />
      <button className="check-choice" type="button" onClick={() => { close(); request.confirm(); }}>{request.label}</button>
    </dialog>
  );
}

export function CardChoices({ cards, selection, choose, language, resolve }: {
  readonly cards: readonly CheckPassage[]; readonly selection: string | undefined;
  readonly choose: (id: string) => void; readonly language: Language; readonly resolve: PictureResolver;
}) {
  return (
    <div className="check-options" role="group" aria-label={copy.chooseCard}>
      {cards.map((card, i) => (
        <section key={card.id} className="check-card">
          <PassageView passage={card} language={language} resolve={resolve} />
          <Choice selected={card.id === selection} onPress={() => { choose(card.id); }}>{copy.option(i + 1)}</Choice>
        </section>
      ))}
    </div>
  );
}

export { NocheNextButton as Primary, NocheOutlineButton as Outline };
