import type { Language } from '@coqui/contracts';
import {
  CourseText as NocheCourseText, NocheIcon, NocheNextButton, NocheOutlineButton, NocheSheet, typeClass,
  type NocheIconData, type NocheIconName, type NocheTypeName,
} from '@coqui/ui';
import { useLayoutEffect, useRef, useState, type ComponentProps, type CSSProperties, type KeyboardEvent, type ReactNode, type RefObject } from 'react';
import { checkIcons } from './icons.ts';
import { copy, examCopy } from './wording.ts';
import './check.css';

/** The type class of a Noche text style. */
export function tx(name: NocheTypeName, ...extra: (string | false | undefined)[]): string {
  return [typeClass(name), ...extra].filter(Boolean).join(' ');
}

export function CourseText({ course, ...props }: Omit<ComponentProps<typeof NocheCourseText>, 'course'> & { readonly course: Language }) {
  return <NocheCourseText {...props} course={{ lang: course.code, dir: course.direction, script: course.script }} />;
}

export type PictureResolver = (path: string) => string | null | undefined;

/** The one next action of a screen (orange when it is granted). 56 high, as the Flutter primary button. */
export function Primary({ label, onPress }: { readonly label: string; readonly onPress?: (() => void) | undefined }) {
  return <NocheNextButton label={label} small onPress={onPress} />;
}
export { NocheOutlineButton as Outline };

/** A word picture, or its placeholder when the file is not there. */
export function Picture({ path, resolve, description, size = 64 }: {
  readonly path: string; readonly resolve: PictureResolver; readonly description?: string | undefined; readonly size?: number;
}) {
  const src = resolve(path.trim());
  const style = { '--check-picture': `${String(size)}px` } as CSSProperties;
  return <PictureLoad key={src ?? ''} src={src} description={description} style={style} />;
}

function PictureLoad({ src, description, style }: {
  readonly src: string | null | undefined; readonly description: string | undefined; readonly style: CSSProperties;
}) {
  const [failed, setFailed] = useState(false);
  return failed || src == null || src === '' ? (
    <span className={tx('bodySmall', 'check-picture check-picture--missing')} style={style} role="img"
      aria-label={description ?? copy.comingSoon}>{examCopy.pictureNotLoaded}</span>
  ) : <img className="check-picture" style={style} src={src} alt={description ?? ''} onError={() => { setFailed(true); }} />;
}

export function Chevron({ size = 18 }: { readonly size?: number }) {
  return <NocheIcon icon={checkIcons.chevronForward} size={size} />;
}
export function Icon({ icon, size = 24 }: { readonly icon: NocheIconName | NocheIconData; readonly size?: number }) {
  return <NocheIcon icon={icon} size={size} />;
}

/** A small label above content, in capitals. */
export function SectionLabel({ children }: { readonly children: ReactNode }) {
  return <p className={tx('label', 'check-section-label')}>{children}</p>;
}

/** The panel card of the Noche boards: standard, or the highlighted next-coloured border. */
export function Card({ children, highlight = false, className }: {
  readonly children: ReactNode; readonly highlight?: boolean; readonly className?: string;
}) {
  return <div className={['check-card', highlight && 'check-card--highlight', className].filter(Boolean).join(' ')}>{children}</div>;
}

/** A dot list line. */
export function BulletLine({ children }: { readonly children: ReactNode }) {
  return (
    <p className={tx('body', 'check-bullet check-label-text')}>
      <span className="check-bullet__dot" aria-hidden="true" />
      <span>{children}</span>
    </p>
  );
}

/** Five bars that move while `active`, and sit still otherwise or when motion is reduced. */
export function AudioBars({ active, scale = 1 }: { readonly active: boolean; readonly scale?: number }) {
  const style = { '--check-bars-scale': String(scale) } as CSSProperties;
  return (
    <span className="check-bars" data-active={active} style={style} aria-hidden="true">
      {[0, 1, 2, 3, 4].map((index) => <span key={index} style={{ '--check-bar-index': String(index) } as CSSProperties} />)}
    </span>
  );
}

export function ProgressBar({ value, tone = 'listening', track = 'chip' }: {
  readonly value: number; readonly tone?: 'listening' | 'other'; readonly track?: 'chip' | 'ground';
}) {
  const style = { '--check-fill': `${String(Math.round(Math.min(1, Math.max(0, value)) * 1000) / 10)}%` } as CSSProperties;
  return <div className="check-progress" data-tone={tone} data-track={track} style={style} aria-hidden="true"><span /></div>;
}

/** The round letter of an option. */
export function LetterBadge({ letter, selected, small = false }: {
  readonly letter: string; readonly selected: boolean; readonly small?: boolean;
}) {
  return <span className={tx('bodySmall', 'check-letter', selected && 'check-letter--selected', small && 'check-letter--small')}
    aria-hidden="true">{letter}</span>;
}

/** The displayed letter of the option at `index`. */
export function letterFor(index: number, uppercase: boolean): string {
  return index >= 0 && index < 26 ? String.fromCharCode((uppercase ? 65 : 97) + index) : String(index + 1);
}

/** Tabs in a rounded track: one is selected. */
export function Segmented<T extends string | number>({ label, options, selected, onChange, pendingFocus }: {
  readonly label?: string | undefined;
  readonly options: readonly { readonly value: T; readonly label: string }[];
  readonly selected: T;
  readonly onChange: (value: T) => void;
  readonly pendingFocus?: RefObject<boolean>;
}) {
  const tabs = useRef<(HTMLButtonElement | null)[]>([]);
  const tabStop = Math.max(0, options.findIndex((option) => option.value === selected));

  useLayoutEffect(() => {
    // A writing task switch remounts the tabs after the top bar has focused its heading.
    if (pendingFocus?.current !== true) return;
    pendingFocus.current = false;
    tabs.current[tabStop]?.focus();
  }, [pendingFocus, tabStop]);

  function onKeyDown(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    let target: number;
    switch (event.key) {
      case 'Home': target = 0; break;
      case 'End': target = options.length - 1; break;
      case 'ArrowLeft':
      case 'ArrowRight': {
        const rtl = getComputedStyle(event.currentTarget).direction === 'rtl';
        const step = (event.key === 'ArrowRight') !== rtl ? 1 : -1;
        target = (index + step + options.length) % options.length;
        break;
      }
      default: return;
    }
    event.preventDefault();
    const option = options[target];
    if (option === undefined) return;
    tabs.current[target]?.focus();
    if (option.value !== selected) onChange(option.value);
  }

  return (
    <div className="check-segmented" role="tablist" aria-label={label}>
      {options.map((option, index) => (
        <button key={String(option.value)} type="button" role="tab" aria-selected={option.value === selected}
          className={tx(option.value === selected ? 'buttonStrong' : 'button', 'check-segmented__tab')}
          tabIndex={index === tabStop ? 0 : -1} ref={(tab) => { tabs.current[index] = tab; }}
          onKeyDown={(event) => { onKeyDown(event, index); }}
          onClick={() => { onChange(option.value); }}>{option.label}</button>
      ))}
    </div>
  );
}

export interface Confirmation {
  readonly title: string;
  readonly body: string;
  /** The label of the button that does the thing. */
  readonly label: string;
  readonly confirm: () => void;
  /** The label of the button that goes back to the work. */
  readonly keep: string;
  /** Leaving: the keep button is the first and orange one, and the thing is the second. */
  readonly keepFirst?: boolean;
}

/** The two-button confirmation sheet of a runner. */
export function ConfirmSheet({ request, close }: { readonly request: Confirmation | undefined; readonly close: () => void }) {
  if (request === undefined) return null;
  const doit = () => { close(); request.confirm(); };
  const keep = () => { close(); };
  const first = request.keepFirst === true;
  return (
    <NocheSheet open title={request.title} onClose={close}>
      <div className="check-sheet">
        <p className={tx('bodyLarge')}>{request.body}</p>
        <Primary label={first ? request.keep : request.label} onPress={first ? keep : doit} />
        <NocheOutlineButton label={first ? request.label : request.keep} onPress={first ? doit : keep} />
      </div>
    </NocheSheet>
  );
}

/** The sheet of a skill that has no test yet. */
export function NoticeSheet({ title, body, close }: { readonly title: string; readonly body: string; readonly close: () => void }) {
  return (
    <NocheSheet open title={title} onClose={close}>
      <div className="check-sheet">
        <p className={tx('bodyLarge', 'check-label-text')}>{body}</p>
        <Primary label={copy.gotIt} onPress={close} />
      </div>
    </NocheSheet>
  );
}

/** A heading that takes the focus when its screen opens, so a screen change is announced and the keyboard starts at the top. */
export function FocusHeading({ as: Tag = 'h2', className, children }: {
  readonly as?: 'h1' | 'h2'; readonly className?: string; readonly children: ReactNode;
}) {
  const heading = useRef<HTMLHeadingElement>(null);
  useLayoutEffect(() => { heading.current?.focus(); }, []);
  return <Tag ref={heading} tabIndex={-1} className={className}>{children}</Tag>;
}
