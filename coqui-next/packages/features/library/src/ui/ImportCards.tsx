import type { ReactElement, Ref } from "react";
import type { CourseLanguage } from "@coqui/ui";
import { CourseText, NocheIcon, type NocheIconName, typeClass } from "@coqui/ui";
import type { ImportBookResult, ImportErrorItem, ImportJobState } from "../book-importer.ts";
import { LibraryWording } from "../wording.ts";
import { LibraryCover } from "./LibraryCover.tsx";
import { ProgressBar } from "./LibraryPieces.tsx";
import "./import.css";

export function stepDetailFor(job: ImportJobState): string {
  if (job.step === 1) {
    return job.webPage ? LibraryWording.stepOpeningPageDetail : LibraryWording.stepOpeningDetail;
  }
  if (job.step === 2) {
    if (
      job.pagesDone !== undefined &&
      job.pagesDone !== null &&
      job.pagesTotal !== undefined &&
      job.pagesTotal !== null &&
      job.pagesTotal > 0
    ) {
      return job.scannedPages
        ? LibraryWording.stepReadingScannedPagesDetail(job.pagesDone, job.pagesTotal)
        : LibraryWording.stepReadingPagesDetail(job.pagesDone, job.pagesTotal);
    }
    return LibraryWording.stepReadingDetail;
  }
  return LibraryWording.stepCheckingDetail;
}

function dashValue(job: ImportJobState, index: number): number {
  const stepNumber = index + 1;
  if (stepNumber < job.step) return 1;
  if (stepNumber === job.step) return Math.max(0, Math.min(1, job.stepProgress));
  return 0;
}

/** `_AddingNowCard`: name and size, three segmented bars, then "Step n of 3" and its detail. */
export function AddingNowCard({ job }: { readonly job: ImportJobState }): ReactElement {
  return (
    <div className="library-import-card" data-testid={`import-job:${job.id}`}>
      <div className="library-import-card-head">
        <span className={`library-import-card-name ${typeClass("rowTitle")}`}>{job.fileName}</span>
        {job.byteSize > 0 ? (
          <span className={`library-import-card-size ${typeClass("label")}`}>
            {LibraryWording.formatFileSize(job.byteSize)}
          </span>
        ) : null}
      </div>
      <div
        className="library-import-dashes"
        role="img"
        aria-label={LibraryWording.stepSemanticLabel(job.step)}
      >
        {[0, 1, 2].map((index) => (
          <ProgressBar key={index} value={dashValue(job, index)} height={8} />
        ))}
      </div>
      <p className={`library-import-step-line ${typeClass("body")}`}>
        <strong className="library-import-step-strong">{LibraryWording.stepOfTotal(job.step)} </strong>
        {stepDetailFor(job)}
      </p>
    </div>
  );
}

/** `_ReadyBookCard`: a small cover with the title, the meta line and the coverage summary. */
export function ReadyBookCard({
  item,
  course,
  isWeb,
  onOpen,
}: {
  readonly item: ImportBookResult;
  readonly course: CourseLanguage;
  readonly isWeb: boolean;
  readonly onOpen: () => void;
}): ReactElement {
  const { book, coverage } = item;
  const metaLine = LibraryWording.bookMetaLine({
    format: book.format ?? LibraryWording.formatTxt,
    pages: book.estimatedPages ?? 1,
    chapters: book.chapters?.length ?? null,
  });
  const skipped = book.skippedScannedPages ?? 0;
  const warning = skipped > 0 ? LibraryWording.skippedScannedPagesWarning(skipped, { isWeb }) : null;
  const base = `${book.title}. ${metaLine}. ${coverage.headline} ${coverage.phrase}`;
  return (
    <button
      type="button"
      className="library-import-card library-import-ready"
      data-testid={`imported-book:${book.id}`}
      aria-label={warning === null ? base : `${base} ${warning}`}
      onClick={onOpen}
    >
      <LibraryCover bookId={book.id} title={book.title} course={course} size="small" />
      <span className="library-import-ready-body">
        <CourseText course={course} type="rowTitle" as="span" className="library-import-ready-title">
          {book.title}
        </CourseText>
        <span className={`library-import-ready-meta ${typeClass("bodySmall")}`}>{metaLine}</span>
        <ProgressBar
          value={coverage.percent / 100}
          height={8}
          label={LibraryWording.coverageSemanticLabel(coverage.percent)}
        />
        <span className={`library-import-ready-coverage ${typeClass("bodySmall")}`}>
          {coverage.headline} {coverage.phrase}
        </span>
        {warning !== null ? (
          <span
            className={`library-import-ready-warning ${typeClass("bodySmall")}`}
            data-testid={`import-skipped-scanned-warning:${book.id}`}
            role="status"
          >
            {warning}
          </span>
        ) : null}
      </span>
    </button>
  );
}

/** `_ImportErrorCard`: an outlined card with a library or lock mark, the name and the reason. */
export function ImportErrorCard({
  error,
  onDismiss,
  cardRef,
}: {
  readonly error: ImportErrorItem;
  readonly onDismiss: () => void;
  readonly cardRef?: Ref<HTMLDivElement> | undefined;
}): ReactElement {
  return (
    <div ref={cardRef} className="library-import-error" role="alert">
      <NocheIcon icon={error.locked === true ? "lock" : "library"} size={24} />
      <span className="library-import-error-body">
        <span className={`library-import-error-name ${typeClass("rowTitle")}`}>{error.fileName}</span>
        <span className={`library-import-error-reason ${typeClass("bodySmall")}`}>{error.reason}</span>
      </span>
      <button
        type="button"
        className="noche-pressable library-import-error-close"
        aria-label={LibraryWording.importClose}
        onClick={onDismiss}
      >
        <NocheIcon icon="close" size={20} />
      </button>
    </div>
  );
}

/** `_SourceTile`: a 64 high tile above "Choose a file". */
export function SourceTile({
  icon,
  label,
  note,
  disabled,
  title,
  onPress,
  buttonRef,
}: {
  readonly icon: NocheIconName;
  readonly label: string;
  readonly note?: string | undefined;
  readonly disabled?: boolean | undefined;
  readonly title?: string | undefined;
  readonly onPress: () => void;
  readonly buttonRef?: Ref<HTMLButtonElement> | undefined;
}): ReactElement {
  return (
    <button
      ref={buttonRef}
      type="button"
      className="library-source-tile"
      disabled={disabled}
      title={title}
      onClick={disabled ? undefined : onPress}
    >
      <NocheIcon icon={icon} size={22} />
      <span className={`library-source-tile-label ${typeClass("bodySmall")}`}>{label}</span>
      {note !== undefined ? (
        <span className={`library-source-tile-note ${typeClass("label")}`}>{note}</span>
      ) : null}
    </button>
  );
}
