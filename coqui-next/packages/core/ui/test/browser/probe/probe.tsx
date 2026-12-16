import { flushSync } from "react-dom";
import { createRoot } from "react-dom/client";
import type { Root } from "react-dom/client";
import { NocheCaption, NocheIconButton, NocheNextButton, NocheRoot, NocheScreen, NocheSheet, NocheTag, NocheMic, NochePill } from "../../../src/index.ts";
import type { CaptionWord, CourseLanguage } from "../../../src/index.ts";
import "../../../src/tokens/fonts.css";
import "../../../src/tokens/tokens.css";
import "../../../src/tokens/base.css";

type Dir = "ltr" | "rtl";
const nothing = (): void => undefined;
const es: CourseLanguage = { lang: "es" };
const ar: CourseLanguage = { lang: "ar" };

function make(texts: string[]): CaptionWord[] {
  return texts.map((text) => ({ text, meaning: "meaning" }));
}
const spanish = {
  seven: make("La casa de mi abuela es azul".split(" ")),
  twelve: make("La casa de mi abuela tiene una puerta grande cerca del mar".split(" ")),
  long: make("La casa de mi abuela tiene una puerta grande cerca del mar donde siempre desayunamos pan con mantequilla antes de caminar por la playa hasta el pueblo vecino y volvemos tarde".split(" ")),
};
const arabic = {
  seven: make("بيت جدتي له باب كبير قرب البحر".split(" ")),
  twelve: make("بيت جدتي له باب كبير قرب البحر حيث نفطر دائما قبل".split(" ")),
  long: make("بيت جدتي له باب كبير قرب البحر حيث نفطر دائما الخبز مع الزبدة قبل أن نمشي على الشاطئ حتى القرية المجاورة ثم نعود مساء إلى البيت وننام باكرا".split(" ")),
};

const spanishAdjacent = make(["Voy", "a", "la", "casa"]);
const arabicAdjacent = make(["ما", "هو", "في", "البيت"]);

const sizes = ["line", "prompt", "body"] as const;

function Page({ dir, sheet }: { dir: Dir; sheet: boolean }) {
  const course = dir === "rtl" ? ar : es;
  const set = dir === "rtl" ? arabic : spanish;
  const mic = { ready: "r", listening: "l", thinking: "t", theySpeak: "s", right: "y", notYet: "n" };
  return (
    <NocheRoot dir={dir}>
      <div style={{ inlineSize: 360 }} data-probe={dir}>
        <NocheScreen as="section">
          <NocheIconButton icon="back" label="Back" onPress={nothing} />
          <div dir="ltr" data-island=""><NocheIconButton icon="back" label="Island back" onPress={nothing} /></div>
          <NocheTag kind="rest" icon="map" course={course} onPress={nothing} />
          <NocheTag kind="named" icon="map" name="x" course={course} onPress={nothing} />
          <NocheTag kind="locked" name="x" course={course} />
          <NochePill label="p" onPress={nothing} />
          <NocheNextButton label="Go" onPress={nothing} />
          <NocheMic state="ready" words={mic} course={course} onPress={nothing} />
        </NocheScreen>
        {sizes.map((size) => (
          <NocheScreen as="section" key={size}>
            <div data-case={`seven-${size}`}><NocheCaption course={course} words={set.seven} size={size} /></div>
            <div data-case={`twelve-${size}`}><NocheCaption course={course} words={set.twelve} size={size} /></div>
            <div data-case={`long-${size}`}><NocheCaption course={course} words={set.long} size={size} /></div>
          </NocheScreen>
        ))}
        <NocheScreen as="section">
          <div data-case="popover"><NocheCaption course={course} words={set.seven} defaultOpenIndex={1} onReplayWord={nothing} /></div>
        </NocheScreen>
        <NocheScreen as="section">
          {(["line", "body"] as const).map((size) => (
            <div key={size} data-case={`adjacent-${size}`}>
              <NocheCaption course={course} words={dir === "rtl" ? arabicAdjacent : spanishAdjacent} size={size} />
            </div>
          ))}
          <div data-case="mixed">
            <NocheCaption course={course} words={[{ text: "La", meaning: "the" }, { text: "es" }, { text: "azul", meaning: "blue" }]} />
          </div>
        </NocheScreen>
        <button id={`opener-${dir}`} type="button">opener</button>
        <NocheSheet open={sheet} title="Sheet" onClose={nothing}>
          <p>inside</p>
        </NocheSheet>
      </div>
    </NocheRoot>
  );
}

const rect = (element: Element) => {
  const box = element.getBoundingClientRect();
  return { x: box.x, y: box.y, w: box.width, h: box.height, r: box.right, b: box.bottom };
};

function rows(box: Element): { rows: number; overflow: string | undefined; clientH: number; scrollH: number } {
  const tops = new Set([...box.querySelectorAll<HTMLElement>("[data-word]")].map((word) => Math.round(word.offsetTop / 4)));
  const caption = box.querySelector<HTMLElement>(".noche-caption");
  return { rows: tops.size, overflow: caption?.dataset["overflow"], clientH: caption?.clientHeight ?? 0, scrollH: caption?.scrollHeight ?? 0 };
}

function measureDir(dir: Dir) {
  const scope = document.querySelector(`[data-probe="${dir}"]`);
  if (!scope) throw new Error("no scope");
  const buttons = [...scope.querySelectorAll("button")].filter((b) => b.id === "" && !b.hasAttribute("data-word")).map((b) => ({ name: b.getAttribute("aria-label") ?? b.textContent, ...rect(b) }));
  const wordHeights = [...scope.querySelectorAll("button[data-word]")].map((w) => w.getBoundingClientRect().height);
  const captions: Record<string, ReturnType<typeof rows> & { fit: string | undefined }> = {};
  for (const size of sizes) {
    for (const kind of ["seven", "twelve", "long"]) {
      const holder = scope.querySelector(`[data-case="${kind}-${size}"]`);
      if (holder) captions[`${kind}-${size}`] = { ...rows(holder), fit: holder.querySelector<HTMLElement>(".noche-caption")?.dataset["fit"] };
    }
  }
  // hit areas: the centre and the points 23 px away must reach the word or its box
  const hits: { word: string; centre: boolean }[] = [];
  const popoverHolder = scope.querySelector('[data-case="popover"]');
  for (const word of popoverHolder?.querySelectorAll<HTMLElement>("button[data-word]") ?? []) {
    const box = word.getBoundingClientRect();
    const target = document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2);
    hits.push({ word: word.textContent, centre: target !== null && word.contains(target) });
  }
  // Scan along the middle of the row: every word owns a run of at least 48 contiguous px, and no two boxes meet.
  const adjacent: Record<string, { runs: Record<string, number>; intersect: boolean }> = {};
  for (const size of ["line", "body"]) {
    const holder = scope.querySelector(`[data-case="adjacent-${size}"]`);
    const words = [...(holder?.querySelectorAll<HTMLElement>("button[data-word]") ?? [])];
    const first = words[0]?.getBoundingClientRect();
    const runs: Record<string, number> = {};
    if (first) {
      const y = first.y + first.height / 2;
      const origin = scope.getBoundingClientRect().left;
      for (let x = 0; x < 360; x += 1) {
        const hit = document.elementFromPoint(origin + x + 0.5, y)?.closest("button[data-word]");
        if (hit instanceof HTMLElement && words.includes(hit)) runs[hit.textContent] = (runs[hit.textContent] ?? 0) + 1;
      }
    }
    let intersect = false;
    for (const left of words) {
      for (const right of words) {
        if (left === right) continue;
        const one = left.getBoundingClientRect();
        const two = right.getBoundingClientRect();
        if (one.left < two.right - 0.01 && two.left < one.right - 0.01 && one.top < two.bottom - 0.01 && two.top < one.bottom - 0.01) intersect = true;
      }
    }
    adjacent[size] = { runs, intersect };
  }
  // The text of words with and without a meaning sits at the same height.
  const tops = [...scope.querySelectorAll('[data-case="mixed"] [data-word]')].map((word) => {
    const walker = document.createTreeWalker(word, NodeFilter.SHOW_TEXT);
    const node = walker.nextNode();
    if (!node) return -1;
    const range = document.createRange();
    range.selectNodeContents(node);
    return range.getBoundingClientRect().top;
  });
  const icon = (label: string) => {
    const button = scope.querySelector(`button[aria-label="${label}"]`);
    const svg = button?.querySelector("svg");
    return svg?.parentElement ? getComputedStyle(svg.parentElement).transform : "missing";
  };
  const tagIcon = scope.querySelector(".noche-tag svg");
  const popover = document.querySelector<HTMLElement>(`[data-probe="${dir}"] [data-noche-popover]`) ?? document.querySelector<HTMLElement>("[data-noche-popover]");
  return {
    buttons,
    wordHeights,
    adjacent,
    textTops: tops,
    captions,
    hits,
    backTransform: icon("Back"),
    islandTransform: icon("Island back"),
    tagIconTransform: tagIcon ? getComputedStyle(tagIcon).transform : "missing",
    popover: popover ? rect(popover) : undefined,
    viewport: { w: document.documentElement.clientWidth, h: window.innerHeight },
  };
}

async function run(): Promise<unknown> {
  await document.fonts.ready;
  const mount = document.getElementById("app");
  if (!mount) throw new Error("no mount");
  const out: Record<string, unknown> = {};
  let root: Root = createRoot(mount);
  for (const dir of ["ltr", "rtl"] as const) {
    flushSync(() => { root.render(<Page dir={dir} sheet={false} />); });
    await document.fonts.ready;
    await new Promise((done) => setTimeout(done, 50));
    out[dir] = measureDir(dir);
    // sheet: handle position and focus return
    const opener = document.getElementById(`opener-${dir}`);
    opener?.focus();
    flushSync(() => { root.render(<Page dir={dir} sheet />); });
    const surface = document.querySelector(".noche-sheet__surface");
    const handle = document.querySelector(".noche-sheet__handle");
    // After the opening animation has ended, an inline transform still moves the surface.
    // Jump to the end of the opening animation: the virtual clock does not run CSS animations.
    for (const animation of surface?.getAnimations() ?? []) animation.finish();
    const before = surface?.getBoundingClientRect().top ?? 0;
    if (surface instanceof HTMLElement) surface.style.transform = "translateY(50px)";
    const after = surface?.getBoundingClientRect().top ?? 0;
    if (surface instanceof HTMLElement) surface.style.transform = "";
    const close = document.querySelector('.noche-sheet button[aria-label="Close"] svg');
    out[`${dir}Sheet`] = {
      handleTop: surface && handle ? handle.getBoundingClientRect().top - surface.getBoundingClientRect().top : -1,
      closeTransform: close?.parentElement ? getComputedStyle(close.parentElement).transform : "missing",
      closeRect: close ? rect(close) : undefined,
      dragMoved: after - before,
      animations: surface?.getAnimations().map((a) => `${a.playState}:${String(a.effect?.getComputedTiming().fill)}`) ?? [],
      modal: document.querySelector("dialog")?.matches(":modal") ?? false,
    };
    flushSync(() => { root.render(<Page dir={dir} sheet={false} />); });
    out[`${dir}FocusReturned`] = document.activeElement === document.getElementById(`opener-${dir}`);
    root.unmount();
    root = createRoot(mount);
  }
  out["fonts"] = { loaded: [...document.fonts].filter((face) => face.status === "loaded").length };
  return out;
}

const target = document.getElementById("result");
run().then(
  (value) => { if (target) target.textContent = `RESULT${JSON.stringify(value)}END`; },
  (error: unknown) => { if (target) target.textContent = `ERROR${String(error)}END`; },
);
