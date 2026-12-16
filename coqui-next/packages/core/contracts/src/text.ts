// Internal string helpers that keep Dart's behaviour.

// Dart's String.trim removes U+0085 as well as everything JavaScript's trim removes.
const DART_SPACE = /[\s\u0085]/;

/** Dart `String.trim`. */
export function dartTrim(value: string): string {
  let start = 0;
  let end = value.length;
  while (start < end && DART_SPACE.test(value.charAt(start))) start += 1;
  while (end > start && DART_SPACE.test(value.charAt(end - 1))) end -= 1;
  return value.slice(start, end);
}

/** Trimmed, with every inner run of whitespace collapsed to one space. */
export function collapseWhitespace(value: string): string {
  return dartTrim(value).replace(/\s+/g, ' ');
}

/** Dart `String.compareTo`: UTF-16 code unit order. */
export function compareCodeUnits(left: string, right: string): number {
  if (left < right) return -1;
  return left > right ? 1 : 0;
}
