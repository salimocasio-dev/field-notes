import { Fragment, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import type { KeyboardEvent as ReactKeyboardEvent } from "react";
import { a11yLabel } from "../a11y/labels.ts";
import { markEscapeHandled } from "../internal/escape.ts";
import { tabbables } from "../internal/tabbable.ts";
import { courseAttributes, resolveCourseLanguage } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { typeClass } from "../tokens/type.ts";
import type { NocheTypeName } from "../tokens/type.ts";
import { fitCaption } from "./fit.ts";
import type { CaptionSize } from "./fit.ts";
import { MeaningPopover } from "./MeaningPopover.tsx";
import "./caption.css";

export interface CaptionWord {
  readonly text: string;
  /** What the word means, in `meaningLanguage`. A word without one is plain text, never a dead tap. */
  readonly meaning?: string | undefined;
}

export interface NocheCaptionProps {
  readonly course: CourseLanguage;
  readonly words: readonly CaptionWord[];
  /** The language of the meanings. English by default. */
  readonly meaningLanguage?: CourseLanguage;
  /** A word with a meaning was tapped (to open or to close its popover). */
  readonly onWordTap?: ((index: number, word: CaptionWord) => void) | undefined;
  /** The popover's replay button: present, the popover shows it. */
  readonly onReplayWord?: ((index: number, word: CaptionWord) => void) | undefined;
  /** Body 16 px, prompt 18 px or line 28 px. The caption steps down to keep to two rows. */
  readonly size?: CaptionSize;
  /** The replay button's name. */
  readonly replayLabel?: string;
  /** Start with this word's popover open. */
  readonly defaultOpenIndex?: number | undefined;
}

const styleBySize: Readonly<Record<CaptionSize, NocheTypeName>> = { body: "bodyLarge", prompt: "lessonPrompt", line: "lessonLine" };
const english: CourseLanguage = { lang: "en" };

interface Open {
  readonly index: number;
  /** The words it was opened for: a different sentence closes it. */
  readonly key: string;
}

/**
 * A line of course text whose words can be tapped for their meaning. Words keep their natural width
 * and real spaces, each button is 48 high, and the line never takes a third row: the type steps down
 * through 28, 22, 18, 16 and 14 px, then scrolls inside two rows.
 */
export function NocheCaption({
  course,
  words,
  meaningLanguage = english,
  onWordTap,
  onReplayWord,
  size = "line",
  replayLabel,
  defaultOpenIndex,
}: NocheCaptionProps) {
  const box = useRef<HTMLDivElement>(null);
  const buttons = useRef(new Map<number, HTMLButtonElement>());
  const replay = useRef<HTMLButtonElement>(null);
  const key = useMemo(() => JSON.stringify(words.map((word) => [word.text, word.meaning ?? null])), [words]);
  const [opened, setOpened] = useState<Open | undefined>(() =>
    defaultOpenIndex === undefined ? undefined : { index: defaultOpenIndex, key },
  );
  // A different sentence forgets the open word: the same sentence coming back starts closed.
  if (opened !== undefined && opened.key !== key) setOpened(undefined);
  const open = opened?.key === key ? opened.index : undefined;
  const openWord = open === undefined ? undefined : words[open];
  const anchor = open === undefined ? undefined : buttons.current.get(open);
  const [, redraw] = useState(0);

  // Fit before the first paint, then again whenever the width, the words or the fonts change.
  const refit = useCallback(() => {
    if (box.current) fitCaption(box.current, size);
  }, [size]);
  useLayoutEffect(refit, [refit, key, course.lang]);
  useEffect(() => {
    const element = box.current;
    if (!element) return undefined;
    let width = element.getBoundingClientRect().width;
    const observer =
      typeof ResizeObserver === "undefined"
        ? undefined
        : new ResizeObserver((entries) => {
            const next = entries[0]?.borderBoxSize[0]?.inlineSize ?? width;
            if (Math.abs(next - width) < 0.5) return;
            width = next;
            refit();
          });
    observer?.observe(element);
    // Late fonts change every word's width.
    const fonts = typeof document.fonts === "undefined" ? undefined : document.fonts;
    void fonts?.ready.then(refit);
    fonts?.addEventListener("loadingdone", refit);
    return () => {
      observer?.disconnect();
      fonts?.removeEventListener("loadingdone", refit);
    };
  }, [refit]);

  // The popover needs the word's button, which exists once the caption has drawn.
  useLayoutEffect(() => {
    if (defaultOpenIndex !== undefined) redraw((count) => count + 1);
  }, [defaultOpenIndex]);

  const close = useCallback(
    (focusWord: boolean) => {
      const index = open;
      setOpened(undefined);
      if (focusWord && index !== undefined) buttons.current.get(index)?.focus();
    },
    [open],
  );

  // Escape closes the popover and nothing behind it; a press outside it and its word closes it.
  useEffect(() => {
    if (open === undefined) return undefined;
    const onKey = (event: KeyboardEvent): void => {
      if (event.key !== "Escape") return;
      markEscapeHandled();
      event.preventDefault();
      event.stopPropagation();
      close(true);
    };
    const onPointer = (event: PointerEvent): void => {
      const target = event.target;
      if (!(target instanceof Node)) return;
      if (target instanceof Element && target.closest("[data-noche-popover]")) return;
      if (buttons.current.get(open)?.contains(target)) return;
      setOpened(undefined);
    };
    document.addEventListener("keydown", onKey, true);
    document.addEventListener("pointerdown", onPointer, true);
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.removeEventListener("pointerdown", onPointer, true);
    };
  }, [open, close]);

  function tap(index: number, word: CaptionWord): void {
    setOpened(open === index ? undefined : { index, key });
    onWordTap?.(index, word);
  }

  // The popover is drawn elsewhere in the page, so Tab is steered by hand: the word, the replay
  // button (which has no other place in the Tab order), then whatever follows the word. A modal
  // sheet wraps inside itself.
  function wordKey(event: ReactKeyboardEvent<HTMLButtonElement>, index: number): void {
    if (event.key === "Tab" && !event.shiftKey && open === index && replay.current) {
      event.preventDefault();
      replay.current.focus();
    }
  }
  function replayKey(event: ReactKeyboardEvent<HTMLButtonElement>): void {
    if (event.key !== "Tab" || open === undefined) return;
    const word = buttons.current.get(open);
    if (event.shiftKey) {
      event.preventDefault();
      word?.focus();
      return;
    }
    if (!word) return;
    const dialog = word.closest("dialog");
    const order = tabbables(dialog ?? document);
    const at = order.indexOf(word);
    // An element can look reachable and still refuse the focus (a hidden or disabled group around it), so
    // each candidate is tried: the first one that really takes the focus gets the Tab. If none does, the
    // browser's own Tab runs.
    const candidates = [...order.slice(at + 1), ...(dialog ? order.slice(0, at + 1) : [])];
    for (const candidate of candidates) {
      candidate.focus();
      if (document.activeElement === candidate) {
        event.preventDefault();
        return;
      }
    }
  }

  const resolved = resolveCourseLanguage(course);
  const meaning = resolveCourseLanguage(meaningLanguage);
  return (
    <div
      ref={box}
      {...courseAttributes(course)}
      translate="no"
      className={`${typeClass(styleBySize[size])} noche-caption`}
      data-size={size}
    >
      {words.map((word, index) => (
        <Fragment key={`${String(index)}:${word.text}`}>
          {index > 0 && " "}
          {word.meaning === undefined ? (
            <span data-word="" className="noche-caption__plain">
              <span className="noche-caption__text">{word.text}</span>
            </span>
          ) : (
            <button
              ref={(element) => {
                if (element) buttons.current.set(index, element);
                else buttons.current.delete(index);
              }}
              type="button"
              data-word=""
              className="noche-caption__word"
              aria-expanded={open === index}
              onClick={() => {
                tap(index, word);
              }}
              onKeyDown={(event) => {
                wordKey(event, index);
              }}
            >
              <span className="noche-caption__text">{word.text}</span>
            </button>
          )}
        </Fragment>
      ))}
      <span role="status" className="noche-visually-hidden">
        {openWord?.meaning !== undefined && (
          <>
            <span lang={resolved.lang} dir={resolved.dir} translate="no">
              {openWord.text}
            </span>
            {", "}
            <span lang={meaning.lang} dir={meaning.dir} translate="no">
              {openWord.meaning}
            </span>
          </>
        )}
      </span>
      {openWord?.meaning !== undefined && anchor && open !== undefined && (
        <MeaningPopover
          anchor={anchor}
          word={openWord.text}
          meaning={openWord.meaning}
          course={course}
          meaningLanguage={meaningLanguage}
          replayLabel={replayLabel ?? a11yLabel("playAgain")}
          onReplay={
            onReplayWord
              ? () => {
                  onReplayWord(open, openWord);
                }
              : undefined
          }
          replayRef={replay}
          onReplayKey={replayKey}
        />
      )}
    </div>
  );
}
