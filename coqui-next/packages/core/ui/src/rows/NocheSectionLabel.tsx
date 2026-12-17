import type { ReactNode } from "react";
import { courseAttributes } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { typeClass } from "../tokens/type.ts";
import "./rows.css";

export interface NocheSectionLabelProps {
  readonly label: string;
  /** Set when the label is course text. */
  readonly course?: CourseLanguage | undefined;
  /** The heading level, or a plain element when the label names nothing to navigate by. */
  readonly as?: "h2" | "h3" | "div" | "span";
  /** Space below, in CSS px. */
  readonly bottomGap?: number;
  /** Something at the end edge, such as a count or a small button. Not part of the heading. */
  readonly trailing?: ReactNode;
}

/** The capital-letter label above a block, in the label colour. Margins are zero but the gap below. */
export function NocheSectionLabel({ label, course, as = "h2", bottomGap = 16, trailing }: NocheSectionLabelProps) {
  const Tag = as;
  const attributes = course ? { ...courseAttributes(course), translate: "no" as const } : {};
  const gap = { marginBlockEnd: bottomGap };
  const classes = `${typeClass("label")} noche-section-label`;
  if (trailing === undefined || trailing === null || trailing === false) {
    return (
      <Tag {...attributes} className={classes} style={gap}>
        {label}
      </Tag>
    );
  }
  return (
    <div className="noche-section-row" style={gap}>
      <Tag {...attributes} className={classes}>
        {label}
      </Tag>
      {trailing}
    </div>
  );
}
