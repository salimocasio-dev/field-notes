import { useState } from "react";
import type { ReactNode } from "react";
import { NextActionContext, NextActionStore } from "./nextAction.ts";
import "./screen.css";

export interface NocheScreenProps {
  /** The element to draw: `main` by default. */
  readonly as?: "main" | "section" | "div";
  readonly className?: string;
  readonly children: ReactNode;
}

/** One screen: one scope for the single orange next action. */
export function NocheScreen({ as = "main", className, children }: NocheScreenProps) {
  const [store] = useState(() => new NextActionStore());
  const Tag = as;
  return (
    <NextActionContext value={store}>
      <Tag data-screen="" className={className ? `noche-screen ${className}` : "noche-screen"}>
        {children}
      </Tag>
    </NextActionContext>
  );
}
