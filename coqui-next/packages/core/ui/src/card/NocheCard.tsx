import type { ReactNode } from "react";
import "./card.css";

export type NocheCardVariant = "standard" | "highlight" | "dashed";

export interface NocheCardProps {
  /** `standard`: panel fill, 1 px line border. `highlight`: panel fill, 2 px `next` border. `dashed`: no fill, 1 px dashed line border. */
  readonly variant?: NocheCardVariant;
  /** Padding inside the border, in CSS px. */
  readonly padding?: 0 | 16 | 24;
  /** The element to draw. Ignored when `onPress` is set: that is always a button. */
  readonly as?: "div" | "section" | "article" | "li";
  readonly className?: string;
  /**
   * With `onPress` the whole card is one `<button type="button">`, so its children must be phrasing
   * content (text, spans, icons), never a heading, list or another button.
   */
  readonly children: ReactNode;
  /** Present: the card is a full-width button, at least 48 high. */
  readonly onPress?: (() => void) | undefined;
  /** What a screen reader says for a pressable card, when it is not the text inside. */
  readonly ariaLabel?: string | undefined;
}

/**
 * A card: radius 24, body type, and the text colour (the label colour when dashed).
 * `highlight` is an outline, not an action: it makes no claim on the screen's next action, so it
 * does not take the one orange from a next button, and it does not count as that orange either.
 */
export function NocheCard({ variant = "standard", padding = 16, as = "div", className, children, onPress, ariaLabel }: NocheCardProps) {
  const classes = className ? `noche-card ${className}` : "noche-card";
  if (onPress !== undefined) {
    return (
      <button type="button" className={`noche-pressable ${classes}`} data-variant={variant} data-padding={padding} aria-label={ariaLabel} onClick={onPress}>
        {children}
      </button>
    );
  }
  const Tag = as;
  return (
    <Tag className={classes} data-variant={variant} data-padding={padding} aria-label={ariaLabel}>
      {children}
    </Tag>
  );
}
