/** The sizes a caption steps down through, in CSS px. */
export const captionFitSteps = [28, 22, 18, 16, 14] as const;

export type CaptionSize = "body" | "prompt" | "line";

/** The size a caption starts at: 16, 18 or 28 px. */
export const captionStartSize: Readonly<Record<CaptionSize, number>> = { body: 16, prompt: 18, line: 28 };

/** The most rows a caption shows. */
export const captionMaxRows = 2;

/** The steps from `size` down to 14. */
export function stepsFrom(size: CaptionSize): readonly number[] {
  return captionFitSteps.filter((step) => step <= captionStartSize[size]);
}

const rowTop = (word: HTMLElement): number => Math.round(word.offsetTop / 4);

/** How many rows the words take, counted by their distinct top edges. */
export function rowsOf(words: readonly HTMLElement[]): number {
  return new Set(words.map(rowTop)).size;
}

/**
 * Sets `data-fit` on the caption to the largest size at which the words take at most two rows, and
 * measures at once, so no frame shows a third row. If 14 px still needs more, two rows stay visible and
 * the rest scrolls inside (`data-overflow="true"`), so no word is lost.
 */
export function fitCaption(element: HTMLElement, size: CaptionSize): number {
  const words = [...element.querySelectorAll<HTMLElement>("[data-word]")];
  // A refit can move the break, unwrap the caption or switch it to scrolling.
  for (const word of words) delete word.dataset["captionRow"];
  element.dataset["overflow"] = "false";
  const steps = stepsFrom(size);
  for (const step of steps) {
    element.dataset["fit"] = String(step);
    const rows = rowsOf(words);
    if (rows > captionMaxRows) continue;
    if (rows === 2) {
      // Read all positions before changing alignment so we only lay out once.
      const tops = words.map(rowTop);
      words.forEach((word, index) => {
        word.dataset["captionRow"] = tops[index] === tops[0] ? "first" : "second";
      });
    }
    return step;
  }
  const smallest = steps.at(-1) ?? 14;
  element.dataset["fit"] = String(smallest);
  element.dataset["overflow"] = "true";
  return smallest;
}
