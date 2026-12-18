// The shared pieces and the one-line labels, measured in a real browser, in both directions.
import { flushSync } from "react-dom";
import { createRoot } from "react-dom/client";
import {
  NocheCard,
  NocheChip,
  NocheIconButton,
  NocheMic,
  NocheNextButton,
  NocheOutlineButton,
  NocheProgressBar,
  NochePill,
  NocheRoot,
  NocheScreen,
  NocheSegmented,
  NocheSheet,
  NocheSwitchRow,
  NocheTabBar,
  NocheTag,
  NocheTextButton,
} from "../../../src/index.ts";
import type { CourseLanguage, NocheTabId } from "../../../src/index.ts";
import "../../../src/tokens/fonts.css";
import "../../../src/tokens/tokens.css";
import "../../../src/tokens/base.css";

type Dir = "ltr" | "rtl";
const nothing = (): void => undefined;
const es: CourseLanguage = { lang: "es" };
const ar: CourseLanguage = { lang: "ar" };

// Tails (g, j, p, q, y) and accents; in Arabic, marks above and below the letters.
const text = {
  ltr: { course: es, a: "Gráfico jugábamos", b: "Págin y jugar", c: "Ágil, qué", tabs: { library: "Biblioteca", words: "Palabras", map: "Mapa", speak: "Hablar", me: "Yo" } },
  rtl: { course: ar, a: "أَنَا تَحْتَ ٱلْجِسْر", b: "إِبْرَاهِيمُ يَقُولُ", c: "ٱلْقُرْآنُ", tabs: { library: "المكتبة", words: "الكلمات", map: "الخريطة", speak: "تحدث", me: "أنا" } },
} as const satisfies Record<Dir, { course: CourseLanguage; a: string; b: string; c: string; tabs: Record<NocheTabId, string> }>;

function Page({ dir }: { dir: Dir }) {
  const t = text[dir];
  const mic = { ready: t.a, listening: t.a, thinking: t.a, theySpeak: t.a, right: t.a, notYet: t.a };
  return (
    <NocheRoot dir={dir}>
      <div style={{ inlineSize: 360 }} data-parity={dir}>
        <NocheScreen as="section" clearsTabBar>
          <div data-part="buttons">
            <NocheNextButton label={t.a} course={t.course} onPress={nothing} />
            <NocheTextButton label={t.b} course={t.course} onPress={nothing} />
            <NocheOutlineButton label={t.c} course={t.course} onPress={nothing} />
            <NocheIconButton icon="back" label="Back" onPress={nothing} />
            <NochePill label={t.a} course={t.course} onPress={nothing} />
            <NochePill label={t.b} course={t.course} selected onPress={nothing} />
            <NocheChip label={t.a} course={t.course} />
            <NocheTag kind="named" icon="map" name={t.b} course={t.course} onPress={nothing} />
            <NocheMic state="ready" words={mic} course={t.course} onPress={nothing} />
          </div>
          <div data-part="cards">
            <NocheCard>{t.a}</NocheCard>
            <NocheProgressBar value={0.5} />
          </div>
          <div data-part="switch">
            <NocheSwitchRow label={t.a} subtitle={t.b} course={t.course} checked onChange={nothing} />
            <NocheSwitchRow label={t.a} course={t.course} checked={false} onChange={nothing} />
          </div>
          <div data-part="segmented">
            <NocheSegmented
              ariaLabel="Speed"
              selected="c"
              onChange={nothing}
              options={[
                { value: "a", label: t.a, course: t.course },
                { value: "b", label: t.b, course: t.course },
                { value: "c", label: t.c, course: t.course },
              ]}
            />
            <NocheSegmented ariaLabel="Spacing" compact selected="a" onChange={nothing} options={[{ value: "a", icon: "lineSpacingTight", ariaLabel: "Tight" }, { value: "b", icon: "lineSpacingLoose", ariaLabel: "Loose" }]} />
          </div>
          <div data-part="tabbar">
            <NocheTabBar selected="words" names={t.tabs} course={t.course} onSelect={nothing} />
          </div>
        </NocheScreen>
        <NocheSheet open title={t.a} onClose={nothing}>
          <p>inside</p>
        </NocheSheet>
      </div>
    </NocheRoot>
  );
}

interface Rect { x: number; y: number; w: number; h: number; r: number; b: number }
const rect = (element: Element | null): Rect | undefined => {
  if (!element) return undefined;
  const { x, y, width, height, right, bottom } = element.getBoundingClientRect();
  return { x, y, w: width, h: height, r: right, b: bottom };
};

const labelSelector = ".noche-label, .noche-tag__name, .noche-sheet__title, .noche-mic__word, .noche-tab-bar__label";

function measure(dir: Dir) {
  const scope = document.querySelector<HTMLElement>(`[data-parity="${dir}"]`);
  if (!scope) throw new Error("no scope");
  const part = (name: string): Element => {
    const found = scope.querySelector(`[data-part="${name}"]`);
    if (!found) throw new Error(`no part ${name}`);
    return found;
  };
  // The sheet is in the top layer but still inside the scope's DOM.
  const labels = [...scope.querySelectorAll<HTMLElement>(labelSelector)].map((element) => {
    const clip = element.closest<HTMLElement>(".noche-tag__clip");
    return { cls: element.className.split(" ").pop() ?? "", text: element.textContent, clientH: element.clientHeight, scrollH: element.scrollHeight, clipH: clip?.clientHeight, ownH: element.offsetHeight };
  });
  const tabs = part("tabbar");
  const root = tabs.querySelector(".noche-tab-bar");
  const panel = rect(tabs.querySelector(".noche-tab-bar__panel"));
  const ring = rect(tabs.querySelector(".noche-tab-bar__ring"));
  const bar = rect(root);
  const buttons = [...scope.querySelectorAll("button")].map((button) => ({ name: button.getAttribute("aria-label") ?? button.textContent, ...rect(button) }));
  const switchRows = [...part("switch").querySelectorAll("button")].map((row) => ({ row: rect(row), track: rect(row.querySelector(".noche-switch-row__track")), knob: rect(row.querySelector(".noche-switch-row__knob")), checked: row.getAttribute("aria-checked") }));
  const segmented = [...part("segmented").querySelectorAll('[role="radiogroup"]')].map((group) => ({
    group: rect(group),
    track: rect(group.querySelector(".noche-segmented__track")),
    thumb: rect(group.querySelector(".noche-segmented__thumb")),
    options: [...group.querySelectorAll("button")].map((option) => rect(option)),
  }));
  const screenElement = scope.querySelector("[data-screen]");
  return {
    labels,
    tab: { bar, panel, ring, scope: rect(scope) },
    buttons,
    switchRows,
    segmented,
    screenPaddingBottom: screenElement ? getComputedStyle(screenElement).paddingBlockEnd : "",
    barHeight: tabs.querySelector(".noche-tab-bar__panel")?.getBoundingClientRect().height,
  };
}

async function run() {
  const mount = document.getElementById("app");
  if (!mount) throw new Error("no mount");
  const root = createRoot(mount);
  flushSync(() => {
    root.render(
      <>
        <Page dir="ltr" />
        <Page dir="rtl" />
      </>,
    );
  });
  await Promise.all([...document.fonts].map((face) => face.load()));
  await document.fonts.ready;
  return { ltr: measure("ltr"), rtl: measure("rtl"), fonts: document.fonts.size };
}

const target = document.getElementById("result");
run().then(
  (value) => { if (target) target.textContent = `RESULT${JSON.stringify(value)}END`; },
  (error: unknown) => { if (target) target.textContent = `ERROR${String(error)}END`; },
);
