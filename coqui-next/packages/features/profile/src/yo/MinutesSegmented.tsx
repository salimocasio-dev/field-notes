import { typeClass } from "@coqui/ui";
import { useRef, type KeyboardEvent } from "react";
import { minutePillLabel } from "../wording.ts";
import { MINUTE_PILLS } from "./me-data.ts";

export interface MinutesSegmentedProps {
  /** The minutes that are on, or a value that matches none. */
  readonly selected: number | null;
  readonly ariaLabel: string;
  readonly onSelect: (minutes: number) => void;
  readonly testId?: string;
}

function resolveArrowTarget(
  key: string,
  from: number,
  count: number,
  rtl: boolean,
): number | undefined {
  if (count <= 0) return undefined;
  const next = (from + 1) % count;
  const previous = (from + count - 1) % count;
  if (key === "Home") return 0;
  if (key === "End") return count - 1;
  if (key === "ArrowRight") return rtl ? previous : next;
  if (key === "ArrowLeft") return rtl ? next : previous;
  if (key === "ArrowDown") return next;
  if (key === "ArrowUp") return previous;
  return undefined;
}

/**
 * The daily-minutes choice of Me and of the welcome's second step: one track holding four
 * equal 48 px slots, the chosen one filled (Flutter `NocheSegmented`, radio group).
 */
export function MinutesSegmented({ selected, ariaLabel, onSelect, testId }: MinutesSegmentedProps) {
  const buttonRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const selectedIndex = MINUTE_PILLS.indexOf(selected ?? -1);
  const tabStopIndex = selectedIndex >= 0 ? selectedIndex : 0;

  const handleKeyDown = (event: KeyboardEvent<HTMLDivElement>): void => {
    const at = buttonRefs.current.findIndex((btn) => btn === event.target);
    if (at < 0) return;
    const rtl = getComputedStyle(event.currentTarget).direction === "rtl";
    const to = resolveArrowTarget(event.key, at, MINUTE_PILLS.length, rtl);
    if (to === undefined) return;
    const targetMinutes = MINUTE_PILLS[to];
    event.preventDefault();
    buttonRefs.current[to]?.focus();
    if (targetMinutes !== undefined && targetMinutes !== selected) {
      onSelect(targetMinutes);
    }
  };

  return (
    <div
      className="profile-segmented"
      role="radiogroup"
      aria-label={ariaLabel}
      data-testid={testId}
      onKeyDown={handleKeyDown}
    >
      {MINUTE_PILLS.map((minutes, index) => {
        const checked = minutes === selected;
        return (
          <button
            key={minutes}
            ref={(el) => {
              buttonRefs.current[index] = el;
            }}
            type="button"
            role="radio"
            aria-checked={checked}
            tabIndex={index === tabStopIndex ? 0 : -1}
            className={`${typeClass(checked ? "buttonStrong" : "button")} profile-segmented__option`}
            onClick={() => {
              onSelect(minutes);
            }}
          >
            {minutePillLabel(minutes)}
          </button>
        );
      })}
    </div>
  );
}
