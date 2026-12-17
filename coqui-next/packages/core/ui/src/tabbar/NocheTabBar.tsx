import { useRef, useState } from "react";
import type { CSSProperties, FocusEvent, KeyboardEvent } from "react";
import { nocheA11yEnglish } from "../a11y/labels.ts";
import { NocheIcon } from "../icons/NocheIcon.tsx";
import type { NocheIconName } from "../icons/icons.ts";
import { courseAttributes, resolveCourseLanguage } from "../language/course.ts";
import type { CourseLanguage } from "../language/course.ts";
import { typeClass } from "../tokens/type.ts";
import "../controls/controls.css";
import "./tabbar.css";

/** The five tabs, in the order they are drawn. The order never mirrors. */
export const nocheTabs = ["library", "words", "map", "speak", "me"] as const;
export type NocheTabId = (typeof nocheTabs)[number];

const icons: Readonly<Record<NocheTabId, NocheIconName>> = {
  library: "library",
  words: "words",
  map: "map",
  speak: "mic",
  me: "me",
};

const mapTab: NocheTabId = "map";
// The pill reserves the label's height. A letter of the course script stands in for it.
const metricGlyph: Readonly<Record<string, string>> = { Arab: "\u0627" };

export interface NocheTabBarProps {
  /** The tab shown; null on a screen that belongs to none. */
  readonly selected: NocheTabId | null;
  /** The name under each tab, in the course language. */
  readonly names: Readonly<Record<NocheTabId, string>>;
  readonly course: CourseLanguage;
  readonly onSelect: (tab: NocheTabId) => void;
}

/**
 * The tab bar of the Flutter `NocheTabBar`: a 64 high panel 16 in from the sides, a pill that slides
 * under the selected tab, and the Map disc raised 24 above it. It is a full-width block with its own
 * padding, 104 high above the bottom edge; the parent decides where it sits. The order never
 * mirrors, but each name carries its own direction.
 */
export function NocheTabBar({ selected, names, course, onSelect }: NocheTabBarProps) {
  const buttons = useRef(new Map<NocheTabId, HTMLButtonElement>());
  const { script } = resolveCourseLanguage(course);
  const index = selected === null ? -1 : nocheTabs.indexOf(selected);
  const pill = selected !== null && selected !== mapTab;
  // The pill keeps the last column it showed in while it is hidden.
  const last = useRef(0);
  if (pill) last.current = index;
  // The tab stop follows the focus, so Tab after an arrow leaves the bar. Arrows never select.
  const [focused, setFocused] = useState<NocheTabId | null>(null);
  const focusable: NocheTabId = focused ?? selected ?? mapTab;

  const leave = (event: FocusEvent<HTMLElement>): void => {
    const next = event.relatedTarget;
    if (!(next instanceof Node && event.currentTarget.contains(next))) setFocused(null);
  };

  const move = (event: KeyboardEvent, from: number): void => {
    const count = nocheTabs.length;
    const to =
      event.key === "ArrowRight" ? (from + 1) % count : event.key === "ArrowLeft" ? (from + count - 1) % count : event.key === "Home" ? 0 : event.key === "End" ? count - 1 : null;
    if (to === null) return;
    event.preventDefault();
    const tab = nocheTabs[to];
    if (tab !== undefined) buttons.current.get(tab)?.focus();
  };

  return (
    <div className="noche-tab-bar" dir="ltr">
      <div className="noche-tab-bar__box">
        <div className="noche-tab-bar__panel" />
        <div className="noche-tab-bar__pill-layer" aria-hidden="true">
          <div className="noche-tab-bar__pill-slot" data-shown={pill ? "true" : "false"} style={{ "--column": last.current } as CSSProperties}>
            <span className="noche-tab-bar__pill" />
            <span className={`${typeClass("tabLabel")} noche-tab-bar__metric`} data-script={script}>
              {metricGlyph[script] ?? "x"}
            </span>
          </div>
        </div>
        <div className="noche-tab-bar__row" role="tablist" aria-label={nocheA11yEnglish.tabs} onBlur={leave}>
          {nocheTabs.map((tab, at) => {
            const on = tab === selected;
            const isMap = tab === mapTab;
            return (
              <button
                key={tab}
                ref={(button) => {
                  if (button === null) buttons.current.delete(tab);
                  else buttons.current.set(tab, button);
                }}
                type="button"
                role="tab"
                className={isMap ? "noche-pressable noche-tab-bar__tab noche-tab-bar__tab--map" : "noche-pressable noche-tab-bar__tab"}
                aria-selected={on}
                tabIndex={tab === focusable ? 0 : -1}
                data-tab={tab}
                onFocus={() => {
                  setFocused(tab);
                }}
                onClick={() => {
                  onSelect(tab);
                }}
                onKeyDown={(event) => {
                  move(event, at);
                }}
              >
                {isMap ? (
                  <span className="noche-tab-bar__ring">
                    <span className="noche-tab-bar__disc">
                      <NocheIcon icon={icons[tab]} size={26} strokeWidth={2.2} />
                    </span>
                  </span>
                ) : (
                  <span className="noche-tab-bar__icon">
                    <NocheIcon icon={icons[tab]} size={22} />
                  </span>
                )}
                <span {...courseAttributes(course)} className={`${typeClass(on ? "tabLabelOn" : "tabLabel")} noche-tab-bar__label`}>
                  {names[tab]}
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
