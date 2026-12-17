import type { CSSProperties } from 'react';

/** CSS custom properties for a style attribute: the sizes the screen works out and the stylesheets use. */
export function vars(values: Readonly<Record<`--${string}`, string | number>>): CSSProperties {
  return values as CSSProperties;
}
