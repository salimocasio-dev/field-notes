// An Escape that closed the word popover must not also close the sheet the popover sits in.
// The browser may send the dialog a cancel event for the same key press, so the popover leaves a mark.
let handledAt = Number.NEGATIVE_INFINITY;

export function markEscapeHandled(): void {
  handledAt = performance.now();
}

export function escapeWasHandled(): boolean {
  return performance.now() - handledAt < 100;
}
