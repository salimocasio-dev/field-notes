import {
  type CSSProperties,
  type ReactElement,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import { CourseText, type CourseLanguage, NocheIcon, typeClass } from "@coqui/ui";
import {
  BUBBLE_MAX_WIDTH,
  BUBBLE_MIN_INSET,
  BUBBLE_PAGE_EDGE_INSET,
  type BubblePlacement,
  type PlacementRect,
  type PlacementSize,
  placeBubble,
} from "../reader-bubble-placement.ts";
import type { ReaderKeepState } from "../reader-word-keeper.ts";
import { LibraryWording, ReaderTexts } from "../wording.ts";
import "./reader.css";

export interface ReaderWordBubbleProps {
  readonly word: string;
  readonly meaning: string | null;
  readonly course: CourseLanguage;
  readonly isRtl?: boolean;
  readonly hasAudio: boolean;
  readonly canKeep: boolean;
  readonly needsMeaning: boolean;
  readonly keepState: ReaderKeepState | null;
  /** The tapped word, in the page container's own coordinates. */
  readonly anchor: PlacementRect;
  readonly container: PlacementSize;
  readonly onPlayWord: () => void;
  readonly onKeepWord: (meaning: string) => void;
}

/**
 * `ReaderWordBubble`: a card pinned to the tapped word with a pointer. The header (speaker and
 * word) replays the clip; with no clip the header shows the "no recording" line instead.
 */
export function ReaderWordBubble({
  word,
  meaning,
  course,
  isRtl = false,
  hasAudio,
  canKeep,
  needsMeaning,
  keepState,
  anchor,
  container,
  onPlayWord,
  onKeepWord,
}: ReaderWordBubbleProps): ReactElement {
  const ref = useRef<HTMLElement | null>(null);
  const [placement, setPlacement] = useState<BubblePlacement | null>(null);
  const [asking, setAsking] = useState(false);
  const [typed, setTyped] = useState("");
  const [error, setError] = useState<string | null>(null);

  const initialMaxWidth =
    container.width > 0
      ? Math.max(0, Math.min(BUBBLE_MAX_WIDTH, container.width - 2 * BUBBLE_MIN_INSET))
      : BUBBLE_MAX_WIDTH;
  const maxOuterHeight =
    container.height > 2 * BUBBLE_PAGE_EDGE_INSET
      ? container.height - 2 * BUBBLE_PAGE_EDGE_INSET
      : Math.max(0, container.height - 16);
  const maxContentHeight = Math.max(0, maxOuterHeight - 20);

  useLayoutEffect(() => {
    setAsking(false);
    setTyped("");
    setError(null);
  }, [word]);

  useLayoutEffect(() => {
    const element = ref.current;
    if (element === null) return;
    element.style.maxWidth = `${String(initialMaxWidth)}px`;
    if (container.height > 0) {
      element.style.setProperty("--library-bubble-max-height", `${String(maxContentHeight)}px`);
    } else {
      element.style.removeProperty("--library-bubble-max-height");
    }
    const rect1 = element.getBoundingClientRect();
    const first = placeBubble({
      anchor,
      bubble: { width: rect1.width, height: rect1.height },
      container,
      isRtl,
    });
    let final = first;
    if (first.maxWidth < initialMaxWidth) {
      element.style.maxWidth = `${String(first.maxWidth)}px`;
      const rect2 = element.getBoundingClientRect();
      const second = placeBubble({
        anchor,
        bubble: { width: rect2.width, height: rect2.height },
        container,
        isRtl,
      });
      final = second;
      if (
        (first.side === "beside-start" || first.side === "beside-end") &&
        (rect2.height > maxOuterHeight ||
          second.top + rect2.height > container.height)
      ) {
        const altCandidate = placeBubble({
          anchor,
          bubble: { width: rect1.width, height: rect1.height },
          container,
          isRtl,
          excludeBeside: first.side,
        });
        if (
          (altCandidate.side === "beside-start" || altCandidate.side === "beside-end") &&
          altCandidate.maxWidth > first.maxWidth
        ) {
          element.style.maxWidth = `${String(altCandidate.maxWidth)}px`;
          const rect3 = element.getBoundingClientRect();
          const altFinal = placeBubble({
            anchor,
            bubble: { width: rect3.width, height: rect3.height },
            container,
            isRtl,
            excludeBeside: first.side,
          });
          if (
            rect3.height < rect2.height ||
            rect3.height <= maxOuterHeight
          ) {
            final = altFinal;
            element.style.maxWidth = `${String(altFinal.maxWidth)}px`;
          } else {
            element.style.maxWidth = `${String(second.maxWidth)}px`;
          }
        }
      }
    }
    setPlacement(final);
  }, [anchor, container, asking, initialMaxWidth, isRtl, keepState, maxContentHeight, maxOuterHeight, meaning, word]);

  const style: CSSProperties & Record<string, string | number> = {
    maxWidth: placement !== null ? placement.maxWidth : initialMaxWidth,
  };
  if (container.height > 0) {
    style["--library-bubble-max-height"] = `${String(maxContentHeight)}px`;
  }
  if (placement !== null) {
    style["left"] = placement.left;
    style["top"] = placement.top;
    style["--library-bubble-pointer"] = `${String(placement.pointerOffset)}px`;
  }

  const header = (
    <>
      {hasAudio ? <NocheIcon icon="speaker" size={20} /> : null}
      <CourseText course={course} type="primarySmall" as="span" className="library-bubble-word">
        {word}
      </CourseText>
    </>
  );

  return (
    <aside
      ref={ref}
      className="library-bubble"
      data-testid="reader-word-bubble"
      data-side={placement?.side ?? "above"}
      data-placed={placement === null ? "false" : "true"}
      data-silent={hasAudio ? "false" : "true"}
      aria-label={word}
      style={style}
      onClick={(event) => {
        event.stopPropagation();
      }}
    >
      <span className="library-bubble-pointer" aria-hidden="true" />
      <div className="library-bubble-content">
        {hasAudio ? (
          <button
            type="button"
            className="library-bubble-header"
            aria-label={ReaderTexts.playWordAudio(word)}
            onClick={onPlayWord}
          >
            {header}
          </button>
        ) : (
          <div className="library-bubble-header" data-static="true">
            {header}
            <span className={`library-bubble-silent ${typeClass("bodySmall")}`}>
              {LibraryWording.wordNoRecording}
            </span>
          </div>
        )}
        {meaning ? (
          <p className={`library-bubble-meaning ${typeClass("body")}`}>{meaning}</p>
        ) : (
          <p className={`library-bubble-meaning library-bubble-meaning--none ${typeClass("body")}`}>
            {LibraryWording.wordNoMeaning}
          </p>
        )}
        {keepState === "inRepasoToday" ? (
          <span className={`library-bubble-status ${typeClass("label")}`}>
            {LibraryWording.inRepasoToday}
          </span>
        ) : null}
        {keepState === "inRepaso" ? (
          <span className={`library-bubble-status ${typeClass("label")}`}>
            {LibraryWording.inRepaso}
          </span>
        ) : null}
        {canKeep && keepState === "notKept" && !asking ? (
          <button
            type="button"
            className={`library-bubble-pill ${typeClass("buttonStrong")}`}
            onClick={() => {
              if (needsMeaning) setAsking(true);
              else onKeepWord(meaning ?? "");
            }}
          >
            {LibraryWording.learnThisWord}
          </button>
        ) : null}
        {asking ? (
          <div className="library-bubble-ask">
            <label className="library-bubble-ask-label">
              <span className={typeClass("labelStrong")}>{LibraryWording.meaningLabel}</span>
              <input
                type="text"
                className={`library-bubble-input ${typeClass("body")}`}
                value={typed}
                placeholder={LibraryWording.meaningHint}
                onChange={(event) => {
                  setTyped(event.target.value);
                  setError(null);
                }}
              />
            </label>
            {error !== null ? (
              <p className={typeClass("label")} role="alert">
                {error}
              </p>
            ) : null}
            <div className="library-bubble-ask-row">
              <button
                type="button"
                className={`library-bubble-link ${typeClass("buttonStrong")}`}
                onClick={() => {
                  setAsking(false);
                }}
              >
                {LibraryWording.cancel}
              </button>
              <button
                type="button"
                className={`library-bubble-pill ${typeClass("buttonStrong")}`}
                onClick={() => {
                  const trimmed = typed.trim();
                  if (trimmed.length === 0) {
                    setError(LibraryWording.needMeaning);
                    return;
                  }
                  onKeepWord(trimmed);
                  setAsking(false);
                }}
              >
                {LibraryWording.learnThisWord}
              </button>
            </div>
          </div>
        ) : null}
      </div>
    </aside>
  );
}
