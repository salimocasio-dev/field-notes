import { flushSync } from "react-dom";
import { createRoot } from "react-dom/client";
import type { Root } from "react-dom/client";
import { NocheCaption, NocheIconButton, NocheNextButton, NocheRoot, NocheScreen, NocheSheet, NocheTag, NocheMic, NochePill } from "../../../src/index.ts";
import type { CaptionWord, CourseLanguage } from "../../../src/index.ts";
import { Gallery } from "../../../dev/gallery/gallery.tsx";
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

const reviewer = make("بيت جدتي له باب كبير قرب البحر".split(" "));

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
          <div data-case="reviewer-line">
            <NocheCaption course={ar} words={reviewer} size="line" />
          </div>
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

// The px of one line through an element's centre, along an axis, that reach the element.
function reach(element: Element, axis: "h" | "v"): number {
  const box = element.getBoundingClientRect();
  const cx = box.x + box.width / 2;
  const cy = box.y + box.height / 2;
  const hits = (x: number, y: number): boolean => {
    const target = document.elementFromPoint(x, y);
    return target !== null && element.contains(target);
  };
  if (!hits(cx, cy)) return 0;
  let count = 1;
  for (const way of [-1, 1]) {
    for (let step = 1; step <= 300; step += 1) {
      if (!(axis === "h" ? hits(cx + way * step, cy) : hits(cx, cy + way * step))) break;
      count += 1;
    }
  }
  return count;
}

const meets = (one: DOMRect, two: DOMRect): boolean =>
  one.left < two.right - 0.01 && two.left < one.right - 0.01 && one.top < two.bottom - 0.01 && two.top < one.bottom - 0.01;

export interface Scan {
  words: { text: string; width: number; textWidth: number }[];
  gaps: number[];
  rowPitch: number;
  minV: number;
  intersect: boolean;
  textInside: boolean;
}

// Measure just the letters, excluding the highlight's padding.
function textRect(text: Element): DOMRect {
  const range = document.createRange();
  range.selectNodeContents(text);
  return range.getBoundingClientRect();
}

function scanWords(holder: Element | null): Scan {
  const words = [...(holder?.querySelectorAll<HTMLElement>("button[data-word]") ?? [])];
  const widths: Scan["words"] = [];
  const gaps: number[] = [];
  const textTops: number[] = [];
  let previous: DOMRect | undefined;
  let intersect = false;
  let textInside = true;
  for (const word of words) {
    const box = word.getBoundingClientRect();
    const label = word.querySelector(".noche-caption__text");
    if (!label) throw new Error("missing caption text");
    const letters = textRect(label);
    textTops.push(letters.top);
    widths.push({ text: word.textContent, width: box.width, textWidth: letters.width });
    if (previous && Math.abs(previous.top - letters.top) < 0.5) {
      // In reading order the next word can be on either side.
      gaps.push(Math.max(letters.left - previous.right, previous.left - letters.right));
    }
    previous = letters;
    const text = label.getBoundingClientRect();
    if (text.top < box.top - 0.5 || text.bottom > box.bottom + 0.5 ||
        text.left < box.left - 0.5 || text.right > box.right + 0.5) textInside = false;
    for (const other of words) if (other !== word && meets(box, other.getBoundingClientRect())) intersect = true;
  }
  return {
    words: widths,
    gaps,
    rowPitch: Math.max(...textTops) - Math.min(...textTops),
    minV: Math.min(...words.map((word) => {
      word.scrollIntoView({ block: "center", behavior: "instant" });
      return reach(word, "v");
    })),
    intersect,
    textInside,
  };
}

// Count whole pixels through the centre, allowing for fractional edges. Inline words can be narrower.
function scanControls(scope: ParentNode, exempt: DOMRect | undefined): { looked: number; failures: string[] } {
  const failures: string[] = [];
  let looked = 0;
  for (const control of scope.querySelectorAll<HTMLElement>("button")) {
    control.scrollIntoView({ block: "center", behavior: "instant" });
    const box = control.getBoundingClientRect();
    // Whatever the open popover covers is covered on purpose; the popover's own buttons are checked.
    if (exempt && !control.closest("[data-noche-popover]") && meets(box, exempt)) continue;
    looked += 1;
    const horizontal = reach(control, "h");
    const vertical = reach(control, "v");
    const minWidth = control.matches("button[data-word]") ? Math.min(48, box.width) : 48;
    if (horizontal < minWidth - 2 || vertical < 46) {
      failures.push(`${control.getAttribute("aria-label") ?? control.textContent} h${String(horizontal)} v${String(vertical)} (${String(Math.round(box.width))}x${String(Math.round(box.height))})`);
    }
  }
  return { looked, failures };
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
  // The centre must hit the word even with its popover open.
  const hits: { word: string; centre: boolean }[] = [];
  const popoverHolder = scope.querySelector('[data-case="popover"]');
  for (const word of popoverHolder?.querySelectorAll<HTMLElement>("button[data-word]") ?? []) {
    const box = word.getBoundingClientRect();
    const target = document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2);
    hits.push({ word: word.textContent, centre: target !== null && word.contains(target) });
  }
  const scans: Record<string, Scan> = {};
  for (const name of ["adjacent-line", "adjacent-body", "reviewer-line", "twelve-line", "twelve-prompt", "twelve-body", "seven-line"]) {
    scans[name] = scanWords(scope.querySelector(`[data-case="${name}"]`));
  }
  // The text of words with and without a meaning sits at the same height.
  const tops = [...scope.querySelectorAll('[data-case="mixed"] .noche-caption__text')].map((label) => textRect(label).top);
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
    scans,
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

// Tab from the replay button of a caption whose last word is open, with a hidden group and then a visible
// Done button behind it: the focus must land on Done and the event must be prevented. Synchronous.
function Tabbing({ dir, sheet }: { dir: Dir; sheet: boolean }) {
  const course = dir === "rtl" ? ar : es;
  const set = dir === "rtl" ? arabic : spanish;
  const body = (
    <>
      <NocheCaption course={course} words={set.seven} defaultOpenIndex={set.seven.length - 1} onReplayWord={nothing} />
      <div hidden><button type="button">Hidden</button></div>
      <button type="button" id="tab-done">Done</button>
    </>
  );
  return (
    <NocheRoot dir={dir}>
      <div data-probe="tab">
        {sheet ? <NocheSheet open title="Sheet" onClose={nothing}>{body}</NocheSheet> : body}
      </div>
    </NocheRoot>
  );
}

function tabFromReplay(): { prevented: boolean; onDone: boolean } {
  const replay = document.querySelector<HTMLElement>('button[aria-label="Play again"]');
  if (!replay) return { prevented: false, onDone: false };
  replay.focus();
  const event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true });
  replay.dispatchEvent(event);
  return { prevented: event.defaultPrevented, onDone: document.activeElement === document.getElementById("tab-done") };
}

const sleep = (ms: number): Promise<unknown> => new Promise((done) => setTimeout(done, ms));

// The popover is 8 px from its word, above or below, with the word's centre within it.
function besideWord(popover: DOMRect, word: DOMRect): boolean {
  const gap = popover.bottom <= word.top + 1 ? word.top - popover.bottom : popover.top - word.bottom;
  const centre = word.left + word.width / 2;
  return Math.abs(gap - 8) <= 1 && centre >= popover.left && centre <= popover.right;
}

// Waits until the popover is beside its word, then returns both. At the deadline it returns what is there,
// so the test fails with numbers. It only reads the geometry, and calls noteSize before each read.
async function popoverAndWord(noteSize: () => void): Promise<{ popover: Element | null; word: Element | null }> {
  const deadline = performance.now() + 3000;
  for (;;) {
    await sleep(20);
    noteSize();
    const popover = document.querySelector("dialog [data-noche-popover]");
    const word = document.querySelector('dialog button[aria-expanded="true"]');
    const beside = popover !== null && word !== null && besideWord(popover.getBoundingClientRect(), word.getBoundingClientRect());
    if (beside || performance.now() >= deadline) return { popover, word };
  }
}

// A sheet that opens with a word's popover, in real time: the virtual clock does not run CSS animations,
// and under --virtual-time-budget Chrome does not deliver animationend even after finish(). The sheet clips
// and never scrolls, so only that event moves the popover to the word once the sheet has slid in. It runs
// once with normal motion and once with reduced motion, at "?entrance". Nothing scrolls, resizes or sends
// an event before the geometry is recorded.
async function entrance(root: Root, dir: Dir) {
  // Late fonts would move words between the measurements.
  await Promise.all([...document.fonts].map((face) => face.load()));
  const motion = window.matchMedia("(prefers-reduced-motion: no-preference)").matches;
  // Headless Chrome can resize its window under a run. Measurements of two viewport sizes do not compare,
  // and the popover's resize listener would hide a broken animation listener.
  const width = window.innerWidth;
  const height = window.innerHeight;
  let resized = false;
  const onResize = (): void => { resized = true; };
  const noteSize = (): void => {
    if (window.innerWidth !== width || window.innerHeight !== height) resized = true;
  };
  window.addEventListener("resize", onResize);
  flushSync(() => { root.render(<Gallery startDirection={dir} startOpen="sheet-popover" />); });
  const dialog = document.querySelector<HTMLDialogElement>("dialog.noche-sheet");
  const surface = dialog?.querySelector(".noche-sheet__surface");
  if (!dialog || !surface) throw new Error("no sheet");
  let scrolled = false;
  dialog.addEventListener("scroll", () => { scrolled = true; });
  noteSize();
  const first = rect(surface);
  const firstViewportH = window.innerHeight;
  const animations = surface.getAnimations();
  const states = animations.map((animation) => animation.playState);

  const samples: { top: number; scrollTop: number; scrollLeft: number; pageY: number; viewportH: number }[] = [];
  let delivered = false;
  let landed: number | undefined;
  const slide = animations[0];
  if (motion && slide) {
    const duration = Number(slide.effect?.getComputedTiming().duration);
    slide.pause();
    for (const at of [0, 0.25, 0.5, 0.75]) {
      slide.currentTime = at * duration;
      noteSize();
      samples.push({ top: surface.getBoundingClientRect().top, scrollTop: dialog.scrollTop, scrollLeft: dialog.scrollLeft, pageY: window.scrollY, viewportH: window.innerHeight });
    }
    const ended = new Promise<boolean>((done) => {
      surface.addEventListener("animationend", () => { done(true); }, { once: true });
      setTimeout(() => { done(false); }, 5000);
    });
    for (const animation of animations) animation.finish();
    delivered = await ended;
    noteSize();
    landed = surface.getBoundingClientRect().top;
  }

  const { popover, word } = await popoverAndWord(noteSize);
  noteSize();
  const geometry = {
    motion,
    states,
    delivered,
    first,
    firstViewportH,
    samples,
    landed,
    final: rect(surface),
    viewportH: window.innerHeight,
    scrollTop: dialog.scrollTop,
    pageY: window.scrollY,
    scrolled,
    focused: document.activeElement !== null && dialog.contains(document.activeElement),
    popover: popover ? rect(popover) : undefined,
    word: word ? rect(word) : undefined,
  };
  // Last, because the scan scrolls each control into view.
  const controls = scanControls(dialog, popover?.getBoundingClientRect());
  // A frame's time, so a resize event that is still pending arrives.
  await sleep(50);
  noteSize();
  window.removeEventListener("resize", onResize);
  return { ...geometry, controls, resized };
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
  const gallery: Record<string, string[]> = {};
  for (const dir of ["ltr", "rtl"] as const) {
    // The sheet with its popover is scanned in real time, in entrance(): its popover needs animationend.
    for (const open of ["none", "popover"]) {
      flushSync(() => { root.render(<Gallery startDirection={dir} startOpen={open === "none" ? null : open} />); });
      await document.fonts.ready;
      await new Promise((done) => setTimeout(done, 100));
      for (const animation of document.getAnimations()) if (Number.isFinite(animation.effect?.getComputedTiming().endTime)) animation.finish();
      const popover = document.querySelector("[data-noche-popover]")?.getBoundingClientRect();
      gallery[`${dir}-${open}`] = scanControls(document.body, popover).failures;
      root.unmount();
      root = createRoot(mount);
    }
  }
  out["gallery"] = gallery;
  const tab: Record<string, { prevented: boolean; onDone: boolean }> = {};
  for (const dir of ["ltr", "rtl"] as const) {
    for (const sheet of [false, true]) {
      flushSync(() => { root.render(<Tabbing dir={dir} sheet={sheet} />); });
      tab[`${dir}-${sheet ? "sheet" : "page"}`] = tabFromReplay();
      root.unmount();
      root = createRoot(mount);
    }
  }
  out["tab"] = tab;
  out["fonts"] = { loaded: [...document.fonts].filter((face) => face.status === "loaded").length };
  return out;
}

async function runEntrance(): Promise<unknown> {
  const mount = document.getElementById("app");
  if (!mount) throw new Error("no mount");
  const out: Record<string, unknown> = {};
  for (const dir of ["ltr", "rtl"] as const) {
    // A run the window resized under is thrown away and done again from a fresh mount, five tries at most.
    // Only a resize earns another try, never a measurement that looks wrong: that would hide a real fault.
    let tries = 0;
    let measured: Awaited<ReturnType<typeof entrance>>;
    do {
      tries += 1;
      const root = createRoot(mount);
      measured = await entrance(root, dir);
      root.unmount();
    } while (measured.resized && tries < 5);
    out[dir] = { ...measured, tries };
  }
  return out;
}

// One sheet for the key presses a real browser sends, at "?sheetkeys=fixed" or "?sheetkeys=default".
// The page counts what the sheet reports; the test drives the keys from outside. `render` draws it
// again at once with another dismissible and busy (busy disables the action in the body).
function mountSheetKeys(fixed: boolean): void {
  const mount = document.getElementById("app");
  if (!mount) throw new Error("no mount");
  const seen = { onClose: 0, closeEvents: 0 };
  const root = createRoot(mount);
  const draw = (dismissible: boolean, busy: boolean): void => {
    flushSync(() => {
      root.render(
        <NocheRoot>
          <NocheScreen>
            <button type="button" id="opener">Opener</button>
            <NocheSheet open dismissible={dismissible} title="Keys" onClose={() => { seen.onClose += 1; }}>
              <p id="inside">Inside</p>
              <button type="button" disabled={busy}>First</button>
              <NocheNextButton label="Done" onPress={busy ? undefined : nothing} />
            </NocheSheet>
          </NocheScreen>
        </NocheRoot>,
      );
    });
  };
  Object.assign(window, { sheetKeys: Object.assign(seen, { render: (view: { dismissible: boolean; busy: boolean }) => { draw(view.dismissible, view.busy); } }) });
  draw(!fixed, false);
  document.querySelector("dialog")?.addEventListener("close", () => { seen.closeEvents += 1; });
  Object.assign(window, { sheetKeysReady: true });
}

const target = document.getElementById("result");
const query = new URLSearchParams(window.location.search);
if (query.has("caption")) {
  const mount = document.getElementById("app");
  if (!mount) throw new Error("no mount");
  const rtl = query.get("caption") === "rtl";
  const course = rtl ? ar : es;
  const words = rtl ? arabic.seven : make("¡Muy bien! Más agua, por favor.".split(" "));
  flushSync(() => {
    createRoot(mount).render(
      <NocheRoot dir={rtl ? "rtl" : "ltr"}>
        <div style={{ inlineSize: 240, marginInline: "auto", paddingBlock: "200px 100vh" }}>
          <NocheCaption course={course} words={words} onReplayWord={nothing} />
          <NocheCaption course={course} words={rtl ? arabic.long : spanish.long} />
        </div>
      </NocheRoot>,
    );
  });
} else if (query.has("vowels")) {
  const mount = document.getElementById("app");
  if (!mount) throw new Error("no mount");
  const words = make("كُلَّ تُفَّاحَة السَّلَامُ يَوْمٍ كُلَّ تُفَّاحَة السَّلَامُ يَوْمٍ".split(" "));
  flushSync(() => {
    createRoot(mount).render(
      <NocheRoot dir="rtl">
        {sizes.map((size) => (
          <div key={size} style={{ inlineSize: size === "line" ? 310 : 267 }}>
            <NocheCaption course={ar} words={words} size={size} />
          </div>
        ))}
      </NocheRoot>,
    );
  });
} else if (query.has("sheetkeys")) {
  mountSheetKeys(query.get("sheetkeys") === "fixed");
} else if (query.has("entrance")) {
  runEntrance().then(
    (value) => fetch("result", { method: "POST", body: JSON.stringify(value) }),
    (error: unknown) => fetch("result", { method: "POST", body: `ERROR${String(error)}` }),
  );
} else {
  run().then(
    (value) => { if (target) target.textContent = `RESULT${JSON.stringify(value)}END`; },
    (error: unknown) => { if (target) target.textContent = `ERROR${String(error)}END`; },
  );
}
