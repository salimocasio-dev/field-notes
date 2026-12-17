import { useRef } from "react";
import type { CSSProperties, KeyboardEvent } from "react";
import { ControlLabel } from "../controls/ControlLabel.tsx";
import { NocheIcon } from "../icons/NocheIcon.tsx";
import type { NocheIconData, NocheIconName } from "../icons/icons.ts";
import type { CourseLanguage } from "../language/course.ts";
import "../controls/controls.css";
import "./segmented.css";

export interface NocheSegmentOption<T extends string | number> {
  readonly value: T;
  /** An option needs a label, or an icon with an `ariaLabel`. */
  readonly label?: string | undefined;
  readonly icon?: NocheIconName | NocheIconData | undefined;
  /** Icon size in CSS px. */
  readonly iconSize?: number | undefined;
  /** Draws the option in the label colour when it is not selected. */
  readonly muted?: boolean | undefined;
  /** What a screen reader says, when it is not the label. Required for an icon alone. */
  readonly ariaLabel?: string | undefined;
  /** Set when the label is course text. */
  readonly course?: CourseLanguage | undefined;
}

export interface NocheSegmentedProps<T extends string | number> {
  readonly options: readonly NocheSegmentOption<T>[];
  readonly selected: T;
  readonly onChange: (value: T) => void;
  /** A set of one-of-many choices (default), or the tabs of a page. */
  readonly role?: "radiogroup" | "tablist";
  readonly ariaLabel: string;
  /** 16 px text instead of 14. */
  readonly large?: boolean;
  /** No padding: the options reach the border. */
  readonly compact?: boolean;
}

/** The index of the option a key moves to, or undefined when the key does nothing here. */
function target(key: string, from: number, count: number, rtl: boolean, vertical: boolean): number | undefined {
  const next = (from + 1) % count;
  const previous = (from + count - 1) % count;
  if (key === "Home") return 0;
  if (key === "End") return count - 1;
  // Left and Right follow what the learner sees, so they swap when the row is mirrored.
  if (key === "ArrowRight") return rtl ? previous : next;
  if (key === "ArrowLeft") return rtl ? next : previous;
  if (vertical && key === "ArrowDown") return next;
  if (vertical && key === "ArrowUp") return previous;
  return undefined;
}

/**
 * A segmented control: equal-width options, 48 high, and one thumb that slides behind them. Choosing
 * an option selects it, so the arrow keys move the focus and the selection together. Choosing the
 * selected one again does nothing. If `selected` is not one of the options, there is no thumb.
 */
export function NocheSegmented<T extends string | number>({ options, selected, onChange, role = "radiogroup", ariaLabel, large = false, compact = false }: NocheSegmentedProps<T>) {
  const buttons = useRef<(HTMLButtonElement | null)[]>([]);
  const index = options.findIndex((option) => option.value === selected);
  const radios = role === "radiogroup";
  const stop = index < 0 ? 0 : index;

  const choose = (value: T): void => {
    if (value !== selected) onChange(value);
  };

  const onKeyDown = (event: KeyboardEvent<HTMLElement>): void => {
    const at = buttons.current.findIndex((button) => button === event.target);
    if (at < 0 || options.length === 0) return;
    const rtl = getComputedStyle(event.currentTarget).direction === "rtl";
    const to = target(event.key, at, options.length, rtl, radios);
    const option = to === undefined ? undefined : options[to];
    if (to === undefined || option === undefined) return;
    event.preventDefault();
    buttons.current[to]?.focus();
    choose(option.value);
  };

  const geometry = { "--segment-index": index < 0 ? 0 : index, "--segment-count": Math.max(options.length, 1) } as CSSProperties;
  return (
    <div role={role} aria-label={ariaLabel} className="noche-segmented" data-compact={compact ? "true" : "false"} onKeyDown={onKeyDown}>
      <div className="noche-segmented__track" style={geometry}>
        {index >= 0 && <span className="noche-segmented__thumb" aria-hidden="true" />}
        {options.map((option, at) => {
          const on = at === index;
          const label = option.label;
          const type = large ? (on ? "segmentLargeStrong" : "segmentLarge") : on ? "buttonStrong" : "button";
          return (
            <button
              key={option.value}
              ref={(button) => {
                buttons.current[at] = button;
              }}
              type="button"
              role={radios ? "radio" : "tab"}
              aria-checked={radios ? on : undefined}
              aria-selected={radios ? undefined : on}
              aria-label={option.ariaLabel}
              tabIndex={at === stop ? 0 : -1}
              className="noche-pressable noche-segmented__option"
              data-selected={on ? "true" : "false"}
              data-muted={option.muted === true ? "true" : "false"}
              data-labelled={label === undefined || label === "" ? "false" : "true"}
              onClick={() => {
                choose(option.value);
              }}
            >
              {option.icon !== undefined && <NocheIcon icon={option.icon} size={option.iconSize ?? 22} />}
              {label !== undefined && label !== "" && <ControlLabel text={label} type={type} course={option.course} />}
            </button>
          );
        })}
      </div>
    </div>
  );
}
