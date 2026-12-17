import type { ReactNode } from "react";
import { typeClass } from "../tokens/type.ts";
import type { NocheDerivedTypeName, NocheTypeName } from "../tokens/type.ts";
import { courseAttributes } from "./course.ts";
import type { CourseLanguage } from "./course.ts";

export type CourseTextTag = "span" | "p" | "div" | "h1" | "h2" | "h3";

export interface CourseTextProps {
  readonly course: CourseLanguage;
  readonly as?: CourseTextTag;
  /** A Noche text style; the Arabic form is chosen from the course script. */
  readonly type?: NocheTypeName | NocheDerivedTypeName;
  readonly className?: string;
  readonly id?: string;
  readonly children: ReactNode;
}

/** Text in the language being learned: carries `lang`, `dir`, `translate="no"` and the script. */
export function CourseText({ course, as = "span", type, className, id, children }: CourseTextProps) {
  const Tag = as;
  const classes = [type ? typeClass(type) : undefined, className].filter(Boolean).join(" ");
  return (
    <Tag {...courseAttributes(course)} translate="no" id={id} className={classes || undefined}>
      {children}
    </Tag>
  );
}
