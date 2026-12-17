import { useState } from "react";
import type { ReactNode } from "react";
import { NextActionContext, NextActionStore } from "./nextAction.ts";
import "./screen.css";

export interface NocheScreenProps {
  /** The element to draw: `main` by default. */
  readonly as?: "main" | "section" | "div";
  readonly className?: string;
  /** The screen sits above the tab bar: its content stops 104 px (and the home bar) from the bottom. */
  readonly clearsTabBar?: boolean;
  readonly children: ReactNode;
}

/** One screen: one scope for the single orange next action. */
export function NocheScreen({ as = "main", className, clearsTabBar = false, children }: NocheScreenProps) {
  const [store] = useState(() => new NextActionStore());
  const Tag = as;
  return (
    <NextActionContext value={store}>
      <Tag data-screen="" data-clears-tab-bar={clearsTabBar ? "true" : undefined} className={className ? `noche-screen ${className}` : "noche-screen"}>
        {children}
      </Tag>
    </NextActionContext>
  );
}
