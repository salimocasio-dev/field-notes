import { useEffect, useLayoutEffect, useRef } from 'react';
import { normalizedDisplayWord } from './word-lookup.ts';

const OPEN_WORD_SELECTOR = 'button[data-word][aria-expanded="true"]';
const POPOVER_TITLE_SELECTOR = '[data-noche-popover] .noche-popover__word';

/** Where the shared caption draws its popover: the nearest dialog, Noche root, or the page. */
function popoverHostOf(element: Element): Element {
  return element.closest('dialog') ?? element.closest('[data-noche-root]') ?? document.body;
}

/**
 * The popover's title is the tapped word. A word of a sentence carries the sentence's marks
 * ("puerta.", "¿Cómo"), which belong to the line, not to the word being explained: the title shows
 * the bare word. The line itself keeps every mark.
 */
function showBareWordInPopover(openWord: Element): void {
  const title = popoverHostOf(openWord).querySelector(POPOVER_TITLE_SELECTOR);
  if (title === null) return;
  const raw = openWord.textContent.trim();
  const bare = normalizedDisplayWord(raw);
  if (bare === '' || bare === raw) return;
  const text = title.firstChild;
  // Only the caption's own text is replaced, and only while it still shows the marked word.
  if (text === null || text !== title.lastChild || text.nodeType !== Node.TEXT_NODE) return;
  if ((text.nodeValue ?? '').trim() !== raw) return;
  text.nodeValue = bare;
}

/**
 * Watches the tappable words drawn inside `container` (one or more captions). While a word's
 * meaning is open its popover shows the bare word, and `onOpenChange` hears when a meaning opens
 * and when it closes, however it closes: the word again, a press elsewhere, Escape or a new line.
 */
export function useWordMeaningWatch(
  container: HTMLElement | null,
  onOpenChange?: (open: boolean) => void,
): void {
  const report = useRef(onOpenChange);
  useLayoutEffect(() => {
    report.current = onOpenChange;
  });

  useEffect(() => {
    if (container === null || typeof MutationObserver === 'undefined') return undefined;
    let wasOpen = false;
    const sync = (): void => {
      const openWord = container.querySelector(OPEN_WORD_SELECTOR);
      if (openWord !== null) showBareWordInPopover(openWord);
      const open = openWord !== null;
      if (open === wasOpen) return;
      wasOpen = open;
      report.current?.(open);
    };
    const observer = new MutationObserver(sync);
    observer.observe(container, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ['aria-expanded'],
    });
    // The popover is drawn outside the caption, in its host: seen when it is added there.
    const host = popoverHostOf(container);
    if (host !== container) observer.observe(host, { childList: true });
    sync();
    return () => {
      observer.disconnect();
      if (wasOpen) report.current?.(false);
    };
  }, [container]);
}
