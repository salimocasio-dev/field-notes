import type { CSSProperties } from "react";
import "./progress.css";

export type NocheProgressTone = "text" | "next" | "listening" | "right" | "bar";

export interface NocheProgressBarProps {
  /** 0 to 1. Outside that range it is clamped, and a value that is not a number is 0. */
  readonly value: number;
  /** The fill colour. `next` is orange and is an outline of progress, not the screen's next action. */
  readonly tone?: NocheProgressTone;
  /** 4 high instead of 8. */
  readonly thin?: boolean;
  /** What a screen reader says. Without it the bar is decoration and hidden from them. */
  readonly label?: string | undefined;
}

/** A linear progress bar: line-colour track, fill from the inline start. */
export function NocheProgressBar({ value, tone = "text", thin = false, label }: NocheProgressBarProps) {
  const clamped = Number.isFinite(value) ? Math.min(1, Math.max(0, value)) : 0;
  const fill = { "--progress": clamped } as CSSProperties;
  const accessible =
    label === undefined
      ? { "aria-hidden": true as const }
      : { role: "progressbar", "aria-label": label, "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": Math.round(clamped * 100) };
  return (
    <div {...accessible} className="noche-progress" data-tone={tone} data-thin={thin ? "true" : "false"} style={fill}>
      <span className="noche-progress__fill" />
    </div>
  );
}
