import type { Language } from '@coqui/contracts';
import { NocheIcon, NocheIconButton, NocheRoot, NocheScreen, type NocheIconName } from '@coqui/ui';
import { useLayoutEffect, useRef, type CSSProperties, type ReactNode } from 'react';
import type { CheckPassage } from './models.ts';
import { Chevron, CourseText, Outline, Picture, Primary, tx, type PictureResolver } from './components.tsx';
import { copy, timeText } from './wording.ts';

/** A screen of the check: the Noche ground with one centred column, 720 wide, as the Flutter frame. */
export function CheckPage({ children, wide = false }: { readonly children: ReactNode; readonly wide?: boolean }) {
  return (
    <NocheRoot className="check-root">
      <NocheScreen className="check-screen">
        <div className="check-frame" data-wide={wide}>{children}</div>
      </NocheScreen>
    </NocheRoot>
  );
}

/** The 64 high header of the start, results and exam pages: a round back button and the page title. */
export function CheckHeader({ title, back, backLabel = copy.back, focus = true }: {
  readonly title: string; readonly back: () => void; readonly backLabel?: string; readonly focus?: boolean;
}) {
  const heading = useRef<HTMLHeadingElement>(null);
  useLayoutEffect(() => { if (focus) heading.current?.focus(); }, [focus, title]);
  return (
    <header className="check-header">
      <NocheIconButton icon="back" label={backLabel} onPress={back} />
      <h1 ref={heading} tabIndex={-1} className={tx('pageTitle', 'check-header__title')}>{title}</h1>
    </header>
  );
}

/** A page with only its title, a message and a way back: a test that is not ready. */
export function UnavailablePage({ title, message, back }: { readonly title: string; readonly message: string; readonly back: () => void }) {
  return (
    <CheckPage>
      <CheckHeader title={title} back={back} />
      <div className="check-center">
        <p className={tx('lessonPrompt', 'check-label-text')}>{message}</p>
      </div>
    </CheckPage>
  );
}

/** The 56 high top bar of a runner: close, the skill and the part, the clock. */
export function RunnerTopBar({ skillUpper, subtitle, clock, onClose, clockLabel = copy.timeLeft, focusKey }: {
  readonly skillUpper: string; readonly subtitle: string; readonly clock: string; readonly onClose: () => void;
  readonly clockLabel?: string; readonly focusKey?: string;
}) {
  const heading = useRef<HTMLHeadingElement>(null);
  // Once when the screen, the part or the phase changes (never on a clock tick).
  useLayoutEffect(() => { heading.current?.focus(); }, [subtitle, focusKey]);
  return (
    <header className="check-topbar">
      <NocheIconButton icon="close" label={copy.leaveTheTest} onPress={onClose} />
      <div className="check-topbar__title">
        <p className={tx('label', 'check-label-text')}>{skillUpper}</p>
        <h1 ref={heading} tabIndex={-1} className={tx('rowTitle', 'check-topbar__subtitle')}>{subtitle}</h1>
      </div>
      <span className={tx('button', 'check-clock check-label-text')} role="timer" aria-label={`${clockLabel} ${clock}`}>
        <NocheIcon icon={'clock' satisfies NocheIconName} size={16} />
        <span aria-hidden="true">{clock}</span>
      </span>
    </header>
  );
}

/** One thin segment for each task, the finished ones lit. */
export function SegmentedTaskProgress({ total, current }: { readonly total: number; readonly current: number }) {
  return (
    <div className="check-segments" aria-hidden="true">
      {Array.from({ length: Math.max(0, total) }, (_unused, index) => {
        const number = index + 1;
        return <span key={number} data-state={number < current ? 'done' : number === current ? 'current' : 'todo'} />;
      })}
    </div>
  );
}

/** A runner: top bar, the task strip, and the body. */
export function RunnerScaffold({ skillUpper, subtitle, clock, total, current, onClose, wide = false, clockLabel, focusKey, children }: {
  readonly skillUpper: string; readonly subtitle: string; readonly clock: string; readonly total: number; readonly current: number;
  readonly onClose: () => void; readonly wide?: boolean; readonly clockLabel?: string; readonly focusKey?: string; readonly children: ReactNode;
}) {
  return (
    <CheckPage wide={wide}>
      <RunnerTopBar skillUpper={skillUpper} subtitle={subtitle} clock={clock} onClose={onClose}
        {...(clockLabel === undefined ? {} : { clockLabel })} {...(focusKey === undefined ? {} : { focusKey })} />
      <SegmentedTaskProgress total={total} current={current} />
      <div className="check-runner-body">{children}</div>
    </CheckPage>
  );
}

export function PinnedFooter({ children }: { readonly children: ReactNode }) {
  return <footer className="check-footer">{children}</footer>;
}
/** The quiet underlined link under a primary button. */
export function QuietLink({ label, onPress }: { readonly label: string; readonly onPress: () => void }) {
  return <button type="button" className={tx('buttonStrong', 'check-quiet-link')} onClick={onPress}>{label}</button>;
}
export function PinnedPrimaryFooter({ label, onPress }: { readonly label: string; readonly onPress: (() => void) | undefined }) {
  return <PinnedFooter><Primary label={label} onPress={onPress} /></PinnedFooter>;
}
export function PinnedLinkFooter({ primaryLabel, onPrimary, quietLabel, onQuiet }: {
  readonly primaryLabel: string; readonly onPrimary: (() => void) | undefined; readonly quietLabel: string; readonly onQuiet: () => void;
}) {
  return (
    <PinnedFooter>
      <Primary label={primaryLabel} onPress={onPrimary} />
      <div className="check-footer__link"><QuietLink label={quietLabel} onPress={onQuiet} /></div>
    </PinnedFooter>
  );
}

/** A scrolling body above a pinned footer. */
export function ScrollFooterLayout({ children, footer, padding = [8, 16, 16], start = false }: {
  readonly children: ReactNode; readonly footer: ReactNode;
  /** Padding above, at the sides and below, in px. */
  readonly padding?: readonly [number, number, number];
  readonly start?: boolean;
}) {
  const style = {
    paddingBlockStart: padding[0], paddingInline: padding[1], paddingBlockEnd: padding[2],
  } satisfies CSSProperties;
  return (
    <>
      <div className="check-scroll" style={style} data-start={start}>{children}</div>
      {footer}
    </>
  );
}

/** The end of a skill: a title and a body, then the next step. */
export function SkillEndView({ title, body, extra, primaryLabel, onPrimary, onLeave, top = 40 }: {
  readonly title: string; readonly body: string; readonly extra?: string | undefined;
  readonly primaryLabel: string; readonly onPrimary: () => void; readonly onLeave: () => void; readonly top?: number;
}) {
  return (
    <ScrollFooterLayout padding={[top, 16, 16]} start
      footer={<PinnedLinkFooter primaryLabel={primaryLabel} onPrimary={onPrimary} quietLabel={copy.backToLevelCheck} onQuiet={onLeave} />}>
      <h2 className={tx('placeTitle')}>{title}</h2>
      <p className={tx('lessonPrompt', 'check-gap-14')}>{body}</p>
      {extra === undefined ? null : <p className={tx('bodyLarge', 'check-label-text check-gap-12')}>{extra}</p>}
    </ScrollFooterLayout>
  );
}

/** The stimulus of a writing prompt or a speaking step. */
export function ContextCard({ passage, text, picture, resolve, language, header, pictureHeight = 160, bodyNode, titleAsLabel = false }: {
  readonly passage?: CheckPassage | undefined; readonly text?: string | undefined; readonly picture?: string | undefined;
  readonly resolve: PictureResolver; readonly language: Language; readonly header?: ReactNode;
  readonly pictureHeight?: number; readonly bodyNode?: ReactNode; readonly titleAsLabel?: boolean;
}) {
  const pic = passage?.picture ?? picture;
  const title = passage?.title;
  const body = passage?.text ?? text;
  const points = passage?.points ?? [];
  return (
    <div className="check-lesson-card">
      {header === undefined ? null : <div className="check-lesson-card__header">{header}</div>}
      {pic === undefined || pic === '' ? null : <Picture path={pic} resolve={resolve} size={pictureHeight} />}
      {title === undefined || title === '' ? null
        : titleAsLabel ? <CourseText as="p" course={language} type="label" className="check-label-text">{title.toUpperCase()}</CourseText>
        : <CourseText as="p" course={language} type="primarySmall">{title}</CourseText>}
      {bodyNode !== undefined ? bodyNode : body === undefined || body === '' ? null
        : <CourseText as="p" course={language} type="transcript">{body}</CourseText>}
      {points.map((point, index) => <CourseText key={index} as="p" course={language} type="body" className="check-label-text">{point}</CourseText>)}
    </div>
  );
}

/** A choice between prompts: a labelled card that may carry a picture, a title and a text. */
export function ChoiceCard({ label, selected, picture, title, text, onPress, resolve, language }: {
  readonly label: string; readonly selected?: boolean | undefined; readonly picture?: string | undefined;
  readonly title?: string | undefined; readonly text?: string | undefined; readonly onPress: () => void;
  readonly resolve: PictureResolver; readonly language: Language;
}) {
  const selectable = selected !== undefined;
  const name = [label, title, text].filter((part) => part !== undefined && part !== '').join(', ');
  return (
    <button type="button" className="check-choice-card" aria-pressed={selectable ? selected : undefined}
      data-selected={selected === true} aria-label={name} onClick={onPress}>
      {selectable ? <span className={tx('bodySmall', 'check-choice-card__tag')}>{label}</span>
        : <span className={tx('label', 'check-label-text')}>{label.toUpperCase()}</span>}
      {picture === undefined || picture === '' ? null : <Picture path={picture} resolve={resolve} size={selectable ? 130 : 120} />}
      {title === undefined || title === '' ? null : <CourseText as="span" course={language} type="primarySmall">{title}</CourseText>}
      {text === undefined || text === '' ? null : <CourseText as="span" course={language} type="bodyLarge">{text}</CourseText>}
    </button>
  );
}

/** Back and Next side by side, pinned at the foot of a runner. */
export function PillPair({ backLabel, onBack, nextLabel, onNext }: {
  readonly backLabel: string; readonly onBack: (() => void) | undefined; readonly nextLabel: string; readonly onNext: () => void;
}) {
  return (
    <div className="check-pill-pair">
      <button type="button" className={tx('buttonStrong', 'check-pill')} disabled={onBack === undefined} onClick={onBack}>{backLabel}</button>
      <button type="button" className={tx('buttonStrong', 'check-pill check-pill--next')} onClick={onNext}>{nextLabel}</button>
    </div>
  );
}

/** A pill of a dock: the next step is filled with the accent. */
export function DockPill({ label, onPress, accent = false, trailing = false, disabled = false, outline = false }: {
  readonly label: string; readonly onPress: () => void; readonly accent?: boolean; readonly outline?: boolean; readonly trailing?: boolean; readonly disabled?: boolean;
}) {
  return (
    <button type="button" className={tx('buttonStrong', 'check-pill', accent && 'check-pill--next', outline && 'check-pill--outline')} disabled={disabled} onClick={onPress}>
      <span className="check-pill__label">{label}</span>
      {trailing ? <Chevron /> : null}
    </button>
  );
}

export { Outline, timeText };
