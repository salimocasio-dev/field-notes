import type { ReactNode } from "react";
import type { TextDirection } from "../language/course.ts";
import "../tokens/fonts.css";
import "../tokens/tokens.css";
import "../tokens/base.css";

export interface NocheRootProps {
  /** The whole interface mirrors with this. Course text carries its own direction. */
  readonly dir?: TextDirection;
  readonly className?: string;
  readonly children: ReactNode;
}

/** The Noche ground: dark fill, text colour, English interface language, no browser translation. */
export function NocheRoot({ dir = "ltr", className, children }: NocheRootProps) {
  return (
    <div data-noche-root="" lang="en" dir={dir} translate="no" className={className ? `noche-root ${className}` : "noche-root"}>
      {children}
    </div>
  );
}
