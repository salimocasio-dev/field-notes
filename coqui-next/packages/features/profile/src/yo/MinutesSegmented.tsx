import { typeClass } from "@coqui/ui";
import { minutePillLabel } from "../wording.ts";
import { MINUTE_PILLS } from "./me-data.ts";

export interface MinutesSegmentedProps {
  /** The minutes that are on, or a value that matches none. */
  readonly selected: number | null;
  readonly ariaLabel: string;
  readonly onSelect: (minutes: number) => void;
  readonly testId?: string;
}

/**
 * The daily-minutes choice of Me and of the welcome's second step: one track holding four
 * equal 48 px slots, the chosen one filled (Flutter `NocheSegmented`, radio group).
 */
export function MinutesSegmented({ selected, ariaLabel, onSelect, testId }: MinutesSegmentedProps) {
  return (
    <div className="profile-segmented" role="radiogroup" aria-label={ariaLabel} data-testid={testId}>
      {MINUTE_PILLS.map((minutes) => {
        const checked = minutes === selected;
        return (
          <button
            key={minutes}
            type="button"
            role="radio"
            aria-checked={checked}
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
