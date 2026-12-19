import { NocheNextButton, NocheOutlineButton, NocheScreen, typeClass } from '@coqui/ui';

import { WORDS } from './wording.ts';

function Dots() {
  return (
    <span className="load-dots" aria-hidden="true">
      <span />
      <span />
      <span />
    </span>
  );
}

/** The app starting: nothing for a moment, then the dots and the line. */
export function BootLoading() {
  return (
    <NocheScreen className="state-screen">
      <div className="state-column load-late" role="status">
        <Dots />
        <p className={`${typeClass('bodyLarge')} load-line`}>{WORDS.gettingCourse}</p>
      </div>
    </NocheScreen>
  );
}

/** A part loading: the dots alone, from the first frame. */
export function PartLoading() {
  return (
    <NocheScreen as="div" className="state-screen">
      <div className="state-column" role="status" aria-label={WORDS.loading}>
        <Dots />
      </div>
    </NocheScreen>
  );
}

export function LoadFailed({
  line = WORDS.couldNotLoad,
  onRetry,
  onHome,
}: {
  readonly line?: string;
  readonly onRetry: () => void;
  readonly onHome?: () => void;
}) {
  return (
    <NocheScreen as="div" className="state-screen">
      <div className="state-column load-arrive">
        <p className={`${typeClass('bodyLarge')} failed-line`} role="alert">
          {line}
        </p>
        <NocheNextButton label={WORDS.tryAgain} onPress={onRetry} />
        {onHome === undefined ? null : (
          <NocheOutlineButton label={WORDS.backToTown} onPress={onHome} expand={false} />
        )}
      </div>
    </NocheScreen>
  );
}

/** A tab whose part is not in this build. */
export function MissingPart({
  title,
  lang,
  dir,
  script,
  onHome,
}: {
  readonly title: string;
  readonly lang: string;
  readonly dir: 'ltr' | 'rtl';
  readonly script: string;
  readonly onHome: () => void;
}) {
  return (
    <NocheScreen as="div" className="state-screen">
      <div className="state-column">
        <h1 className={typeClass('pageTitle')} data-script={script} lang={lang} dir={dir}>
          {title}
        </h1>
        <p className={`${typeClass('bodyLarge')} failed-line`}>{WORDS.partMissing}</p>
        <NocheOutlineButton label={WORDS.backToTown} onPress={onHome} expand={false} />
      </div>
    </NocheScreen>
  );
}
