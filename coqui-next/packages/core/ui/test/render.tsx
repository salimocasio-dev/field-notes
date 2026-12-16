import { render } from "@testing-library/react";
import type { RenderResult } from "@testing-library/react";
import type { ReactElement } from "react";
import { NocheRoot } from "../src/screen/NocheRoot.tsx";
import { NocheScreen } from "../src/screen/NocheScreen.tsx";
import type { TextDirection } from "../src/language/course.ts";

export const spanish = { lang: "es" } as const;
export const arabic = { lang: "ar" } as const;

function wrap(ui: ReactElement, dir: TextDirection): ReactElement {
  return (
    <NocheRoot dir={dir}>
      <NocheScreen>{ui}</NocheScreen>
    </NocheRoot>
  );
}

export interface ScreenView extends Omit<RenderResult, "rerender"> {
  /** Replaces what is on the screen; the root and the screen stay. */
  rerender: (ui: ReactElement) => void;
}

/** Renders a piece the way an app does: a root and one screen. */
export function renderScreen(ui: ReactElement, dir: TextDirection = "ltr"): ScreenView {
  const view = render(wrap(ui, dir));
  return { ...view, rerender: (next) => {
      view.rerender(wrap(next, dir));
    },
  };
}

/** A transitionend, with the property jsdom's Event does not carry. */
export function transitionEnd(target: Element, propertyName: string): void {
  const event = new Event("transitionend", { bubbles: true });
  Object.assign(event, { propertyName });
  target.dispatchEvent(event);
}
