import type { CourseLanguage } from "../language/course.ts";
import { ControlLabel } from "../controls/ControlLabel.tsx";
import "./card.css";

export interface NocheChipProps {
  readonly label: string;
  /** Set when the label is course text. */
  readonly course?: CourseLanguage | undefined;
}

/** A word or topic chip: 32 high, radius 16, one line with an ellipsis. Not touchable, so it is a span, not a button. */
export function NocheChip({ label, course }: NocheChipProps) {
  return (
    <span className="noche-chip">
      <ControlLabel text={label} type="button" course={course} />
    </span>
  );
}
