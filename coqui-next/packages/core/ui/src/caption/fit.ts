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

/** How many rows the words take, counted by their distinct top edges. */
export function rowsOf(words: readonly HTMLElement[]): number {
  const tops = new Set(words.map((word) => Math.round(word.offsetTop / 4)));
  return tops.size;
}

/**
 * Sets `data-fit` on the caption to the largest size at which the words take at most two rows, and
 * measures at once, so no frame shows a third row. If 14 px still needs more, two rows stay visible and
 * the rest scrolls inside (`data-overflow="true"`), so no word is lost.
 */
export function fitCaption(element: HTMLElement, size: CaptionSize): number {
  const words = [...element.querySelectorAll<HTMLElement>("[data-word]")];
  element.dataset["overflow"] = "false";
  const steps = stepsFrom(size);
  for (const step of steps) {
    element.dataset["fit"] = String(step);
    if (rowsOf(words) <= captionMaxRows) return step;
  }
  const smallest = steps.at(-1) ?? 14;
  element.dataset["fit"] = String(smallest);
  element.dataset["overflow"] = "true";
  return smallest;
}
