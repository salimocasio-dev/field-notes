import { CourseText } from "../language/CourseText.tsx";
import type { CourseLanguage } from "../language/course.ts";
import { typeClass } from "../tokens/type.ts";
import type { NocheDerivedTypeName, NocheTypeName } from "../tokens/type.ts";

export interface ControlLabelProps {
  readonly text: string;
  readonly type: NocheTypeName | NocheDerivedTypeName;
  /** Set when the text is in the language being learned. The app's own words are English. */
  readonly course?: CourseLanguage | undefined;
}

/** The one-line, ellipsized label inside a control. */
export function ControlLabel({ text, type, course }: ControlLabelProps) {
  if (course) {
    return (
      <CourseText course={course} type={type} className="noche-label">
        {text}
      </CourseText>
    );
  }
  return <span className={`${typeClass(type)} noche-label`}>{text}</span>;
}
