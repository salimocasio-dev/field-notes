// @vitest-environment node
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import type { Server } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { chromium } from "playwright";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildProbe, findChrome, onCi, serveSite } from "./helpers.ts";
import type { Scan } from "./probe/probe.tsx";
import { registerSheetKeys } from "./sheetKeys.ts";

interface Box { x: number; y: number; w: number; h: number; r: number; b: number }
interface Captioned { rows: number; overflow: string | undefined; clientH: number; scrollH: number; fit: string | undefined }
interface DirResult {
  wordHeights: number[];
  scans: Record<string, Scan>;
  textTops: number[];
  buttons: ({ name: string } & Box)[];
  captions: Record<string, Captioned>;
  hits: { word: string; centre: boolean }[];
  backTransform: string;
  islandTransform: string;
  tagIconTransform: string;
  popover: Box | undefined;
  viewport: { w: number; h: number };
}
interface SheetResult { animations: string[]; dragMoved: number; handleTop: number; closeTransform: string; closeRect: Box | undefined; modal: boolean }
interface Entrance {
  motion: boolean;
  states: string[];
  delivered: boolean;
  /** The sheet's surface straight after the render, before anything touches the animation. */
  first: Box;
  firstViewportH: number;
  /** The slide, paused at 0, 25, 50 and 75 % of its duration. Empty with reduced motion. */
  samples: { top: number; scrollTop: number; scrollLeft: number; pageY: number; viewportH: number }[];
  /** The surface's top when animationend arrived. Missing with reduced motion. */
  landed?: number;
  final: Box;
  viewportH: number;
  scrollTop: number;
  pageY: number;
  scrolled: boolean;
  focused: boolean;
  popover: Box | undefined;
  word: Box | undefined;
  controls: { looked: number; failures: string[] };
  /** The window changed size during the last try: its measurements do not compare. */
  resized: boolean;
  /** How many times the entrance ran: a try the window resized under is thrown away. */
  tries: number;
}
type Entrances = Record<"ltr" | "rtl", Entrance>;
type Probe = Record<"ltr" | "rtl", DirResult> & Record<"ltrSheet" | "rtlSheet", SheetResult> & Record<"ltrFocusReturned" | "rtlFocusReturned", boolean> & { fonts: { loaded: number }; gallery: Record<string, string[]>; tab: Record<string, { prevented: boolean; onDone: boolean }> };

const chrome = findChrome();
if (chrome === undefined && onCi) throw new Error("Chrome is required when CI is set: install it or set CHROME_PATH");
const suite = chrome === undefined ? describe.skip : describe;
if (chrome === undefined) console.warn("layout test skipped: no Chrome found (set CHROME_PATH)");

const heights = ({ tries, firstViewportH, samples, viewportH }: Entrance): string =>
  `try ${String(tries)}, viewport heights: first ${String(firstViewportH)}, samples ${samples.map((sample) => sample.viewportH).join(" ") || "none"}, final ${String(viewportH)}`;

// The popover is 8 px from the open word, above or below, with the word's centre within it.
function expectBeside({ popover, word }: Entrance): void {
  if (!popover || !word) throw new Error("no popover or no open word");
  const gap = popover.b <= word.y + 1 ? word.y - popover.b : popover.y - word.b;
  expect(Math.abs(gap - 8), `gap ${String(gap)}`).toBeLessThanOrEqual(1);
  const centre = word.x + word.w / 2;
  expect(centre).toBeGreaterThanOrEqual(popover.x);
  expect(centre).toBeLessThanOrEqual(popover.r);
}

suite("layout in headless Chrome", () => {
  let dir = "";
  let server: Server | undefined;
  let port = 0;
  let result: Probe;
  let entrance: Entrances;
  let reduced: Entrances;

  beforeAll(async () => {
    dir = mkdtempSync(path.join(tmpdir(), "noche-probe-"));
    let answer: (body: string) => void = () => undefined;
    const site = await buildProbe(dir);
    const served = await serveSite(site, (body) => { answer(body); });
    server = served.server;
    port = served.port;
    const flags = ["--headless=new", "--disable-gpu", "--window-size=500,2000"];
    if (onCi) flags.push("--no-sandbox");
    // Motion is on unless a run asks for it off, whatever the machine is set to.
    const motionOn = "--force-prefers-no-reduced-motion";
    const motionOff = "--force-prefers-reduced-motion";
    const page = `http://127.0.0.1:${String(port)}/`;
    // Asynchronous: the server above must keep answering while Chrome runs.
    const output = await new Promise<{ stdout: string; stderr: string }>((done, fail) => {
      const child = spawn(chrome ?? "", [...flags, motionOn, `--user-data-dir=${path.join(dir, "profile")}`, "--virtual-time-budget=15000", "--dump-dom", page]);
      let stdout = "";
      let stderr = "";
      const timer = setTimeout(() => {
        child.kill("SIGKILL");
        fail(new Error("Chrome did not finish in 90 seconds"));
      }, 90_000);
      child.stdout.on("data", (chunk: Buffer) => { stdout += chunk.toString(); });
      child.stderr.on("data", (chunk: Buffer) => { stderr += chunk.toString(); });
      child.on("error", fail);
      child.on("close", () => {
        clearTimeout(timer);
        done({ stdout, stderr });
      });
    });
    const match = /RESULT(.*?)END/s.exec(output.stdout);
    if (!match?.[1]) throw new Error(`the probe produced no result: ${output.stdout.slice(-600)} ${output.stderr.slice(-600)}`);
    result = JSON.parse(match[1]) as Probe;

    // Runs in real time, for what needs CSS animations to run; the page posts its answer.
    const realTime = async (motionFlag: string, profile: string): Promise<Entrances> => {
      const posted = new Promise<string>((done) => { answer = done; });
      const live = spawn(chrome ?? "", [...flags, motionFlag, `--user-data-dir=${path.join(dir, profile)}`, `${page}?entrance`], { stdio: "ignore" });
      const closed = new Promise<void>((done) => { live.on("close", () => { done(); }); });
      let late: NodeJS.Timeout | undefined;
      try {
        const body = await Promise.race([
          posted,
          new Promise<never>((_, fail) => {
            live.on("error", fail);
            // Room for five tries in both directions, each running into both of the page's deadlines (8 s).
            late = setTimeout(() => { fail(new Error(`Chrome posted nothing in 100 seconds (${motionFlag})`)); }, 100_000);
          }),
        ]);
        if (body.startsWith("ERROR")) throw new Error(body);
        return JSON.parse(body) as Entrances;
      } finally {
        clearTimeout(late);
        live.kill("SIGKILL");
        await closed;
      }
    };
    entrance = await realTime(motionOn, "profile-live");
    reduced = await realTime(motionOff, "profile-reduced");
  }, 360_000);

  afterAll(async () => {
    await new Promise<void>((done) => {
      if (server) server.close(() => { done(); });
      else done();
    });
    if (dir) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  });

  for (const direction of ["ltr", "rtl"] as const) {
    describe(direction, () => {
      it("every control outside inline words is at least 48 by 48", () => {
        const found = result[direction].buttons;
        expect(found.length).toBeGreaterThan(4);
        for (const button of found) {
          expect(button.w, button.name).toBeGreaterThanOrEqual(47.9);
          expect(button.h, button.name).toBeGreaterThanOrEqual(47.9);
        }
      });

      it("a caption of 7 and of 12 words takes at most two rows at every size", () => {
        for (const [name, value] of Object.entries(result[direction].captions)) {
          if (name.startsWith("long")) continue;
          expect(value.rows, name).toBeLessThanOrEqual(2);
          expect(value.overflow, name).toBe("false");
        }
      });

      it("only the 14 px step ever scrolls, and the scroll area stays at two 48 px rows", () => {
        for (const [name, value] of Object.entries(result[direction].captions)) {
          if (value.overflow !== "true") continue;
          expect(value.fit, name).toBe("14");
          expect(value.clientH, name).toBeLessThanOrEqual(96);
        }
      });

      it("a very long caption shows two rows and scrolls inside", () => {
        for (const size of ["line", "prompt", "body"]) {
          const value = result[direction].captions[`long-${size}`];
          expect(value?.overflow, size).toBe("true");
          expect(value?.fit, size).toBe("14");
          expect(value?.scrollH ?? 0, size).toBeGreaterThan(value?.clientH ?? 0);
        }
      });

      it("every caption word is 48 high", () => {
        expect(result[direction].wordHeights.length).toBeGreaterThan(20);
        for (const height of result[direction].wordHeights) expect(height).toBeGreaterThanOrEqual(47.9);
      });

      it("the middle of a word hits the word itself", () => {
        expect(result[direction].hits.length).toBeGreaterThan(3);
        for (const hit of result[direction].hits) expect(hit.centre, hit.word).toBe(true);
      });

      it("wrapped words have natural widths, 7 px gaps and separate 48 px tall hit areas", () => {
        const names = ["adjacent-line", "adjacent-body", "reviewer-line", "twelve-line", "twelve-prompt", "twelve-body", "seven-line"];
        for (const name of names) {
          const scan = result[direction].scans[name];
          if (!scan) throw new Error(`missing scan for ${name}`);
          expect(scan.words.length, name).toBeGreaterThanOrEqual(4);
          for (const word of scan.words) {
            expect(word.width, `${name} ${word.text}`).toBeCloseTo(word.textWidth + 7, 0);
          }
          expect(scan.gaps.length, name).toBeGreaterThan(0);
          for (const gap of scan.gaps) expect(gap, name).toBeCloseTo(7, 0);
          expect(scan.minV, `${name} vertical`).toBeGreaterThanOrEqual(47);
          expect(scan.intersect, `${name} boxes overlap`).toBe(false);
          expect(scan.textInside, `${name} text outside its box`).toBe(true);
        }
      });

      it("wrapped prompts and body text sit closer together inside separate full-height targets", () => {
        for (const name of ["twelve-prompt", "twelve-body"]) {
          const scan = result[direction].scans[name];
          if (!scan) throw new Error(`missing scan for ${name}`);
          expect(result[direction].captions[name]?.rows, name).toBe(2);
          expect(scan.rowPitch, name).toBeGreaterThanOrEqual(26);
          expect(scan.rowPitch, name).toBeLessThanOrEqual(34);
        }
      });

      it("words with and without a meaning have their text at the same height", () => {
        const tops = result[direction].textTops;
        expect(tops).toHaveLength(3);
        for (const top of tops) expect(Math.abs(top - (tops[0] ?? 0))).toBeLessThan(0.5);
      });

      it("after the opening animation, an inline drag transform moves the sheet", () => {
        expect(result[`${direction}Sheet`].dragMoved, JSON.stringify(result[`${direction}Sheet`].animations)).toBeCloseTo(50, 0);
      });

      it("the popover is inside the viewport", () => {
        const box = result[direction].popover;
        const view = result[direction].viewport;
        expect(box).toBeDefined();
        expect(box?.x ?? -1).toBeGreaterThanOrEqual(0);
        expect(box?.r ?? 9999).toBeLessThanOrEqual(view.w);
        expect(box?.y ?? -1).toBeGreaterThanOrEqual(0);
      });

      it("the window keeps its size while the sheet is measured", () => {
        for (const found of [entrance[direction], reduced[direction]]) {
          expect(found.resized, `motion ${String(found.motion)}, ${heights(found)}`).toBe(false);
        }
      });

      it("a popover opened with the sheet is beside its word once the sheet has slid in", () => {
        const found = entrance[direction];
        expect(found.motion).toBe(true);
        expect(found.states.length).toBeGreaterThan(0);
        for (const state of found.states) expect(state).toBe("running");
        expect(found.delivered).toBe(true);
        expectBeside(found);
      });

      it("the sheet slides up from below the screen and stays at the bottom", () => {
        const { samples, final, landed, viewportH } = entrance[direction];
        const tops = samples.map((sample) => sample.top);
        const seen = `tops ${tops.join(", ")}, final ${String(final.y)}, height ${String(final.h)}, ${heights(entrance[direction])}`;
        expect(tops, seen).toHaveLength(4);
        expect(Math.abs((tops[0] ?? 0) - final.y - final.h), seen).toBeLessThanOrEqual(1);
        for (const [index, top] of tops.entries()) {
          if (index > 0) expect(top, seen).toBeLessThan(tops[index - 1] ?? 0);
          expect(top, seen).toBeGreaterThan(final.y);
        }
        expect(Math.abs((landed ?? -1) - final.y), seen).toBeLessThanOrEqual(0.5);
        expect(Math.abs(final.b - viewportH), `bottom ${String(final.b)}, ${heights(entrance[direction])}`).toBeLessThanOrEqual(1);
      });

      it("neither the dialog nor the page scrolls while the sheet opens", () => {
        const { samples, scrollTop, scrolled, pageY } = entrance[direction];
        expect(samples).toHaveLength(4);
        expect(samples.map((sample) => sample.scrollTop)).toEqual([0, 0, 0, 0]);
        expect(samples.map((sample) => sample.scrollLeft)).toEqual([0, 0, 0, 0]);
        expect(samples.map((sample) => sample.pageY)).toEqual([0, 0, 0, 0]);
        expect(scrollTop).toBe(0);
        expect(scrolled).toBe(false);
        expect(pageY).toBe(0);
      });

      it("focus lands inside the sheet when it opens", () => {
        expect(entrance[direction].focused).toBe(true);
        expect(reduced[direction].focused).toBe(true);
      });

      it("with reduced motion the sheet is in place at once and the popover is beside its word", () => {
        const found = reduced[direction];
        expect(found.motion).toBe(false);
        expect(found.states).toEqual([]);
        expect(Math.abs(found.first.b - found.viewportH), `bottom ${String(found.first.b)}, ${heights(found)}`).toBeLessThanOrEqual(1);
        expect(found.final, heights(found)).toEqual(found.first);
        expect(found.scrollTop).toBe(0);
        expectBeside(found);
      });

      it("the sheet handle sits 12 px from the top of the sheet and the sheet is modal", () => {
        expect(result[`${direction}Sheet`].handleTop).toBeCloseTo(12, 0);
        expect(result[`${direction}Sheet`].modal).toBe(true);
      });

      it("the focus returns to the opener when the sheet closes", () => {
        expect(result[`${direction}FocusReturned`]).toBe(true);
      });
    });
  }

  it.each([["la", "adjacent-line"], ["de", "twelve-body"]] as const)("keeps ‘%s’ narrower than 48 px", (text, name) => {
    const word = result.ltr.scans[name]?.words.find((item) => item.text === text);
    expect(word?.width, text).toBeLessThan(48);
  });

  it("directional icons mirror in rtl and not in ltr", () => {
    expect(result.ltr.backTransform).toBe("none");
    expect(result.rtl.backTransform).toMatch(/^matrix\(-1/);
    expect(result.ltrSheet.closeTransform).toBe("none");
    // An ltr island inside rtl does not mirror.
    expect(result.rtl.islandTransform).toBe("none");
  });

  it("the tag icon does not mirror (it is not directional)", () => {
    expect(result.ltr.tagIconTransform).toBe("none");
    expect(result.rtl.tagIconTransform).toBe("none");
  });

  it.each(["ltr", "rtl"] as const)("every control of the gallery, with a popover open and in an open sheet, is reachable along both centre lines (%s)", (direction) => {
    for (const open of ["none", "popover"]) {
      expect(result.gallery[`${direction}-${open}`], `${direction} ${open}`).toEqual([]);
    }
    // Scanned in the real-time run: the popover needs a real animationend to reach its place.
    const { looked, failures } = entrance[direction].controls;
    expect(looked, `${direction} sheet-popover controls looked at`).toBeGreaterThanOrEqual(3);
    expect(failures, `${direction} sheet-popover`).toEqual([]);
  });

  it.each(["ltr", "rtl"] as const)("Tab from the replay button skips a hidden group, outside and inside a sheet, and reaches Done (%s)", (direction) => {
    for (const where of ["page", "sheet"]) {
      expect(result.tab[`${direction}-${where}`], `${direction} ${where}`).toEqual({ prevented: true, onDone: true });
    }
  });

  it("the fonts load", () => {
    expect(result.fonts.loaded).toBeGreaterThan(0);
  });

  it.each([
    ["ltr", 393, 852], ["rtl", 393, 852],
    ["ltr", 1280, 800], ["rtl", 1280, 800],
  ] as const)("keeps the popover clear of both caption rows (%s, %i × %i)", async (dir, width, height) => {
    const browser = await chromium.launch({ executablePath: chrome ?? "", args: onCi ? ["--no-sandbox"] : [] });
    try {
      const page = await browser.newPage({ viewport: { width, height }, hasTouch: width === 393 });
      await page.goto(`http://127.0.0.1:${String(port)}/?caption=${dir}`);
      await page.evaluate(async () => { await document.fonts.ready; });
      const caption = page.locator('.noche-caption[data-overflow="false"]');
      const first = caption.locator('button[data-caption-row="first"]');
      const second = caption.locator('button[data-caption-row="second"]');
      expect(await caption.getAttribute("dir")).toBe(dir);
      expect(await first.count()).toBeGreaterThan(0);
      expect(await second.count()).toBeGreaterThan(0);
      const word = second.last();
      if (width === 393) await word.tap();
      else await word.click();
      const popover = page.locator("[data-noche-popover]");
      await popover.waitFor();
      await page.evaluate(async () => { await document.fonts.ready; });
      const button = await word.boundingBox();
      if (!button) throw new Error("missing tapped word");
      const centre = button.x + button.width / 2;
      await expect.poll(async () => {
        const rect = await popover.boundingBox();
        return rect ? Math.abs(rect.x + rect.width / 2 - centre) : Infinity;
      }).toBeLessThan(1);
      const box = await popover.boundingBox();
      const tail = await popover.locator(".noche-popover__tail").boundingBox();
      if (!box || !tail) throw new Error("missing popover or tail");
      const tops = await first.evaluateAll((words) => words.map((w) => w.getBoundingClientRect().top));
      for (const top of tops) {
        expect(box.y + box.height).toBeLessThanOrEqual(top);
        expect(tail.y + tail.height).toBeLessThanOrEqual(top);
      }
      expect(Math.abs(tail.x + tail.width / 2 - centre)).toBeLessThan(2);
      expect(box.x).toBeGreaterThanOrEqual(0);
      expect(box.x + box.width).toBeLessThanOrEqual(width);
      expect(box.y).toBeGreaterThanOrEqual(0);

      // With no space above, even a tap on the first row must clear the last row.
      await page.keyboard.press("Escape");
      await caption.evaluate((element) => { element.scrollIntoView(); });
      await first.first().click();
      const below = await popover.boundingBox();
      if (!below) throw new Error("missing flipped popover");
      expect(below.y).toBeGreaterThanOrEqual(await caption.evaluate((element) => element.getBoundingClientRect().bottom));
      expect(below.y + below.height).toBeLessThanOrEqual(height);

      // Widen just the caption while open. The popover must follow it back to one row.
      if (width === 1280) {
        await caption.evaluate((element) => {
          element.style.maxInlineSize = "none";
          element.style.inlineSize = "560px";
        });
        await expect.poll(() => second.count()).toBe(0);
        const bottom = await caption.evaluate((element) => element.getBoundingClientRect().bottom);
        await expect.poll(async () => (await popover.boundingBox())?.y).toBeCloseTo(bottom + 8, 0);
      }

      // Scroll within the two-row box. Hidden rows must not push the popover off screen.
      await page.keyboard.press("Escape");
      await page.evaluate(() => { window.scrollTo(0, 0); });
      const scrolling = page.locator('.noche-caption[data-overflow="true"]');
      await scrolling.evaluate((element) => { element.scrollTop = element.scrollHeight; });
      await scrolling.locator("button[data-word]").last().click();
      const scrolled = await popover.boundingBox();
      if (!scrolled) throw new Error("missing popover after scrolling");
      const top = await scrolling.evaluate((element) => element.getBoundingClientRect().top);
      expect(Math.abs(top - scrolled.y - scrolled.height - 8)).toBeLessThan(1);
    } finally {
      await browser.close();
    }
  }, 60_000);

  it("keeps wrapped Arabic vowel marks visible and taps in their own row at each size", async () => {
    const browser = await chromium.launch({ executablePath: chrome ?? "", args: onCi ? ["--no-sandbox"] : [] });
    try {
      const page = await browser.newPage({ viewport: { width: 360, height: 400 } });
      await page.goto(`http://127.0.0.1:${String(port)}/?vowels`);
      await page.evaluate(async () => { await document.fonts.ready; });
      for (const size of ["line", "prompt", "body"]) {
        const caption = page.locator(`.noche-caption[data-size="${size}"]`);
        expect(await caption.locator('[data-caption-row="second"]').count(), size).toBeGreaterThan(0);
        // A DOM range measures the font box, not the ink of a fatha above a shadda.
        const painted = await caption.screenshot();
        const unclipped = await caption.screenshot({ style: ".noche-caption__text { overflow: visible }" });
        expect(painted.equals(unclipped), `${size} clips Arabic vowel marks`).toBe(true);
        const misses = await caption.locator("button[data-word]").evaluateAll((words) => words.filter((word) => {
          const box = word.getBoundingClientRect();
          const x = box.left + box.width / 2;
          return [box.top + 1, box.bottom - 1].some((y) => !word.contains(document.elementFromPoint(x, y)));
        }).map((word) => word.textContent));
        expect(misses, `${size} taps inside row edges`).toEqual([]);
      }
    } finally {
      await browser.close();
    }
  }, 60_000);

  // After everything above, in this file: one probe build and server, and Chrome never runs twice at once.
  registerSheetKeys(chrome ?? "", () => port);
});
