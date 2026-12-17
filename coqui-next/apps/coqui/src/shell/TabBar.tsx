import type { Language } from '@coqui/contracts';
import { NocheIcon, nocheA11yEnglish, typeClass, type NocheIconName } from '@coqui/ui';
import { useRef, type KeyboardEvent } from 'react';

import { MAP_TAB, TAB_IDS, type TabId } from '../nav/routes.ts';

const ICONS: Readonly<Record<TabId, NocheIconName>> = {
  library: 'library',
  words: 'words',
  map: 'map',
  speak: 'mic',
  me: 'me',
};

export interface TabBarProps {
  /** The tab shown; null on a screen that belongs to none. */
  readonly selected: TabId | null;
  readonly language: Language;
  /** The centre tab goes by the Town's name. */
  readonly homeName: string;
  readonly onSelect: (tab: TabId) => void;
}

// noche_chrome.dart: NocheTabBar. The order never mirrors; the names carry their own direction.
export function TabBar({ selected, language, homeName, onSelect }: TabBarProps) {
  const buttons = useRef(new Map<TabId, HTMLButtonElement>());
  const index = selected === null ? -1 : TAB_IDS.indexOf(selected);
  const pill = selected !== null && selected !== MAP_TAB;
  // The pill keeps the last column it showed in while it is hidden.
  const last = useRef(0);
  if (pill) last.current = index;
  const focusable: TabId = selected ?? MAP_TAB;

  const move = (event: KeyboardEvent, from: number): void => {
    const count = TAB_IDS.length;
    const to =
      event.key === 'ArrowRight'
        ? (from + 1) % count
        : event.key === 'ArrowLeft'
          ? (from + count - 1) % count
          : event.key === 'Home'
            ? 0
            : event.key === 'End'
              ? count - 1
              : null;
    if (to === null) return;
    event.preventDefault();
    const tab = TAB_IDS[to];
    if (tab !== undefined) buttons.current.get(tab)?.focus();
  };

  return (
    <div className="tab-bar" dir="ltr">
      <div className="tab-bar-box">
        <div className="tab-bar-panel" />
        <div className="tab-pill-layer" aria-hidden="true">
          <div
            className="tab-pill-slot"
            data-column={last.current}
            data-shown={pill ? 'true' : 'false'}
          >
            <span className="tab-pill" />
            <span className={`${typeClass('tabLabel')} tab-metric`} data-script={language.script}>
              {language.script === 'Arab' ? 'ا' : 'x'}
            </span>
          </div>
        </div>
        <div className="tab-row" role="tablist" aria-label={nocheA11yEnglish.tabs}>
          {TAB_IDS.map((tab, i) => {
            const on = tab === selected;
            const name = tab === MAP_TAB ? homeName : language.tabNames[tab];
            return (
              <button
                key={tab}
                ref={(button) => {
                  if (button === null) buttons.current.delete(tab);
                  else buttons.current.set(tab, button);
                }}
                type="button"
                role="tab"
                className={tab === MAP_TAB ? 'noche-pressable tab tab-map' : 'noche-pressable tab'}
                aria-selected={on}
                tabIndex={tab === focusable ? 0 : -1}
                data-tab={tab}
                onClick={() => {
                  onSelect(tab);
                }}
                onKeyDown={(event) => {
                  move(event, i);
                }}
              >
                {tab === MAP_TAB ? (
                  <span className="map-ring">
                    <span className="map-disc">
                      <NocheIcon icon={ICONS[tab]} size={26} strokeWidth={2.2} />
                    </span>
                  </span>
                ) : (
                  <span className="tab-icon">
                    <NocheIcon icon={ICONS[tab]} size={22} />
                  </span>
                )}
                <span
                  className={`${typeClass(on ? 'tabLabelOn' : 'tabLabel')} tab-label`}
                  data-script={language.script}
                  lang={language.code}
                  dir={language.direction}
                >
                  {name}
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
