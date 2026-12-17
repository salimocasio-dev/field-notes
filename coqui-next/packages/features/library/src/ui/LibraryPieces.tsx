import type { CSSProperties, ReactElement, ReactNode } from "react";
import { NocheIcon, typeClass } from "@coqui/ui";
import { LibraryWording } from "../wording.ts";
import "./library.css";

/**
 * Local copies of the Flutter `NocheSectionLabel`, `NocheProgressBar` and `NochePlayDisc`, and of the
 * library's own plank and badges. See
 * coqui/requests/1785-next-feature-library-needs-next-ui-noche-cover-and-shelf-pieces.md.
 */

/** `NocheSectionLabel`: the `label` style in capitals, `label` colour, `bottomGap` below. */
export function SectionLabel({
  text,
  bottomGap = 16,
  trailing,
}: {
  readonly text: string;
  readonly bottomGap?: number;
  readonly trailing?: ReactNode;
}): ReactElement {
  const style = { "--library-label-gap": `${String(bottomGap)}px` } as CSSProperties;
  return (
    <div className="library-section-label" style={style}>
      <h2 className={`library-section-label-text ${typeClass("label")}`}>{text}</h2>
      {trailing}
    </div>
  );
}

/** `NocheProgressBar`: 8 high (4 in the reader), radius 4 (2 at height 4), track `line`. */
export function ProgressBar({
  value,
  height = 8,
  tone = "text",
  label,
}: {
  readonly value: number;
  readonly height?: 4 | 8;
  /** `text` is the keep-reading fill; `label` is the reader's fill on its own track. */
  readonly tone?: "text" | "label";
  readonly label?: string;
}): ReactElement {
  const clamped = Math.max(0, Math.min(1, value));
  return (
    <div
      className="library-progress"
      data-height={String(height)}
      data-tone={tone}
      role={label === undefined ? undefined : "img"}
      aria-label={label}
      aria-hidden={label === undefined ? true : undefined}
    >
      <div className="library-progress-fill" style={{ width: `${String(Math.round(clamped * 1000) / 10)}%` }} />
    </div>
  );
}

/** `LibraryShelfPlank`: 4 of `line` over 8 of `chip`, inset 16 at the end. */
export function ShelfPlank(): ReactElement {
  return (
    <div className="library-plank" aria-hidden="true">
      <span className="library-plank-top" />
      <span className="library-plank-bottom" />
    </div>
  );
}

/** `LibraryReadBadge`: a ground pill with a `line` border, "Read ✓". */
export function ReadBadge({ id }: { readonly id: string }): ReactElement {
  return (
    <span className={`library-read-badge ${typeClass("labelStrong")}`} data-testid={`library-read-badge:${id}`}>
      {LibraryWording.readBadge}
    </span>
  );
}

/** The 24 high "NEW" tag of a fresh story. */
export function NewTag({ id }: { readonly id: string }): ReactElement {
  return (
    <span className={`library-new-tag ${typeClass("labelStrong")}`} data-testid={`library-story-new-tag:${id}`}>
      {LibraryWording.newStoryTag}
    </span>
  );
}

/** `ReaderPlayDisc`: the orange 64 disc with a play or pause mark. */
export function PlayDisc({
  playing,
  label,
  onPress,
}: {
  readonly playing: boolean;
  readonly label: string;
  readonly onPress: () => void;
}): ReactElement {
  return (
    <button
      type="button"
      className="noche-pressable library-play-disc"
      data-testid="reader-play-disc"
      aria-label={label}
      aria-pressed={playing}
      onClick={onPress}
    >
      <span className="library-play-mark" data-on={playing ? "false" : "true"}>
        <NocheIcon icon="play" size={28} />
      </span>
      <span className="library-play-mark" data-on={playing ? "true" : "false"}>
        <NocheIcon icon="pause" size={26} />
      </span>
    </button>
  );
}
