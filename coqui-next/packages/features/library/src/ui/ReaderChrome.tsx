import type { ReactElement } from "react";
import { CourseText, type CourseLanguage, NocheIcon, NocheNextButton, a11yLabel, typeClass } from "@coqui/ui";
import { LibraryWording, ReaderTexts } from "../wording.ts";
import { PlayDisc, ProgressBar } from "./LibraryPieces.tsx";
import "./reader.css";

/** The finished page (`reader_chrome.dart:64-155`): Fin, title, primary Library action, and Read again. */
export function ReaderFinPage({
  course,
  title,
  onReadAgain,
  onBackToLibrary,
}: {
  readonly course: CourseLanguage;
  readonly title: string;
  readonly onReadAgain: () => void;
  readonly onBackToLibrary: () => void;
}): ReactElement {
  return (
    <section className="library-fin-screen" data-testid="reader-fin-screen">
      <h2 className={`library-fin-title ${typeClass("pageTitle")}`} data-testid="reader-fin-title">
        {LibraryWording.readerFin}
      </h2>
      <CourseText course={course} type="body" as="p" className="library-fin-book">
        {title}
      </CourseText>
      <div className="library-fin-primary">
        <NocheNextButton label={LibraryWording.backToLibrary} small onPress={onBackToLibrary} />
      </div>
      <button
        type="button"
        className="noche-pressable library-fin-again"
        data-testid="reader-fin-again"
        onClick={onReadAgain}
      >
        <NocheIcon icon="replay" size={18} />
        <span className={typeClass("button")}>{LibraryWording.readAgain}</span>
      </button>
    </section>
  );
}

/** One of the 48 round buttons of the reader (`Pressable(disc: true)` with a `rule` ring). */
function Disc({
  label,
  testId,
  onPress,
  children,
}: {
  readonly label: string;
  readonly testId?: string;
  readonly onPress: (() => void) | undefined;
  readonly children: ReactElement | string;
}): ReactElement {
  return (
    <button
      type="button"
      className="noche-pressable library-reader-disc"
      data-testid={testId}
      aria-label={label}
      aria-disabled={onPress === undefined ? "true" : undefined}
      onClick={onPress}
    >
      {children}
    </button>
  );
}

/** `text_reader.dart`: a 56 high bar with the back chevron, the title, "Aa" and the chapters. */
export function ReaderTopBar({
  title,
  settingsOpen,
  showChapters = true,
  onClose,
  onOpenSettings,
  onOpenChapters,
}: {
  readonly title: string;
  readonly settingsOpen: boolean;
  readonly showChapters?: boolean | undefined;
  readonly onClose: () => void;
  readonly onOpenSettings: () => void;
  readonly onOpenChapters: () => void;
}): ReactElement {
  return (
    <header className="library-reader-topbar">
      <button
        type="button"
        className="noche-pressable library-reader-back"
        data-testid="reader-close-button"
        aria-label={ReaderTexts.close}
        onClick={onClose}
      >
        <NocheIcon icon="back" size={24} strokeWidth={2.2} />
      </button>
      <span className={`library-reader-book-title ${typeClass("label")}`} data-testid="reader-book-title">
        {title}
      </span>
      <button
        type="button"
        className={`noche-pressable library-reader-aa ${typeClass("bookTitle")}`}
        data-testid="reader-aa-button"
        data-open={settingsOpen ? "true" : "false"}
        aria-label={ReaderTexts.textSize}
        aria-pressed={settingsOpen}
        onClick={onOpenSettings}
      >
        Aa
      </button>
      {showChapters ? (
        <button
          type="button"
          className="noche-pressable library-reader-back"
          data-testid="reader-chapters-button"
          aria-label={a11yLabel("chapters")}
          onClick={onOpenChapters}
        >
          <NocheIcon icon="chapters" size={24} strokeWidth={2.2} />
        </button>
      ) : null}
    </header>
  );
}

export interface ReaderFooterProps {
  readonly hasAudio: boolean;
  readonly pageCount: number;
  readonly pageIndex: number;
  readonly minutesLeft: number;
  readonly showingFin: boolean;
  readonly playing: boolean;
  readonly speedLabel: string;
  readonly onTurnBackward: () => void;
  readonly onTurnForward: () => void;
  readonly onRepeatSentence: () => void;
  readonly onToggleListen: () => void;
  readonly onCycleSpeed: () => void;
}

/**
 * `ReaderFooter`: the previous disc, "n / N" with the minutes left over a 4 high bar, the next disc;
 * under them, the sentence-again, play and speed discs when the book has a recording.
 */
export function ReaderFooter({
  hasAudio,
  pageCount,
  pageIndex,
  minutesLeft,
  showingFin,
  playing,
  speedLabel,
  onTurnBackward,
  onTurnForward,
  onRepeatSentence,
  onToggleListen,
  onCycleSpeed,
}: ReaderFooterProps): ReactElement {
  const total = Math.max(1, pageCount);
  const current = pageCount === 0 ? 1 : pageIndex + 1;
  const canGoBack = showingFin || pageIndex > 0;
  const canGoForward = !showingFin && pageCount > 0;
  const isLastPage = pageCount > 0 && pageIndex >= pageCount - 1;
  const progress = showingFin ? 1 : current / total;
  return (
    <footer className="library-reader-footer" data-testid="reader-footer">
      <div className="library-reader-nav">
        <Disc
          label={ReaderTexts.previousPage}
          testId="reader-prev-page"
          onPress={canGoBack ? onTurnBackward : undefined}
        >
          <NocheIcon icon="back" size={22} strokeWidth={2.2} />
        </Disc>
        <div className="library-reader-progress">
          <div className="library-reader-progress-row" data-fin={showingFin ? "true" : "false"}>
            <span
              className={`library-reader-counter ${typeClass("bodySmall")}`}
              data-testid="reader-page-counter"
              aria-label={a11yLabel("pageProgress", {
                args: { current: String(current), total: String(total) },
              })}
            >
              {ReaderTexts.pageCounter(current, total)}
            </span>
            {showingFin ? null : (
              <span
                className={`library-reader-minutes ${typeClass("bodySmall")}`}
                aria-label={a11yLabel("minutesRemaining", { args: { minutes: String(minutesLeft) } })}
              >
                <NocheIcon icon="clock" size={14} strokeWidth={2.4} />
                {String(minutesLeft)} min
              </span>
            )}
          </div>
          <ProgressBar value={progress} height={4} tone="label" />
        </div>
        <Disc
          label={isLastPage ? ReaderTexts.finishBook : ReaderTexts.nextPage}
          testId="reader-next-page"
          onPress={canGoForward ? onTurnForward : undefined}
        >
          <span className="library-reader-forward">
            <NocheIcon icon="back" size={22} strokeWidth={2.2} />
          </span>
        </Disc>
      </div>
      {hasAudio ? (
        showingFin ? (
          <div className="library-reader-playback library-reader-playback--spacer" aria-hidden="true" />
        ) : (
          <div className="library-reader-playback">
            <Disc label={a11yLabel("sentenceAgain")} testId="reader-sentence-again" onPress={onRepeatSentence}>
              <NocheIcon icon="sentenceAgain" size={22} strokeWidth={2.2} />
            </Disc>
            <PlayDisc
              playing={playing}
              label={playing ? ReaderTexts.pauseAction : ReaderTexts.listenAction}
              onPress={onToggleListen}
            />
            <Disc
              label={`${a11yLabel("speed")}: ${speedLabel}`}
              testId="reader-speed"
              onPress={onCycleSpeed}
            >
              <span className={`library-reader-speed ${typeClass("bodySmall")}`}>{speedLabel}</span>
            </Disc>
          </div>
        )
      ) : null}
    </footer>
  );
}
