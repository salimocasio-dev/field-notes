// @vitest-environment node
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync } from "node:fs";
import { createServer } from "node:http";
import type { Server } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { build } from "vite";

const packageRoot = path.resolve(import.meta.dirname, "../..");
const onCi = process.env["CI"] !== undefined && process.env["CI"] !== "";

function findChrome(): string | undefined {
  const candidates = [process.env["CHROME_PATH"], "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/usr/bin/google-chrome", "/usr/bin/google-chrome-stable", "/usr/bin/chromium", "/usr/bin/chromium-browser"];
  return candidates.find((candidate): candidate is string => candidate !== undefined && candidate !== "" && existsSync(candidate));
}

interface Box { x: number; y: number; w: number; h: number; r: number; b: number }
interface Captioned { rows: number; overflow: string | undefined; clientH: number; scrollH: number; fit: string | undefined }
interface DirResult {
  wordHeights: number[];
  scans: Record<string, { words: number; minH: number; minV: number; intersect: boolean; textInside: boolean }>;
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
interface Entrance { states: string[]; delivered: boolean; motion: boolean; popover: Box | undefined; word: Box | undefined }
type Probe = Record<"ltr" | "rtl", DirResult> & Record<"ltrSheet" | "rtlSheet", SheetResult> & Record<"ltrFocusReturned" | "rtlFocusReturned", boolean> & { fonts: { loaded: number }; gallery: Record<string, string[]>; tab: Record<string, { prevented: boolean; onDone: boolean }> };

const chrome = findChrome();
if (chrome === undefined && onCi) throw new Error("Chrome is required when CI is set: install it or set CHROME_PATH");
const suite = chrome === undefined ? describe.skip : describe;
if (chrome === undefined) console.warn("layout test skipped: no Chrome found (set CHROME_PATH)");

suite("layout in headless Chrome at 360 px", () => {
  let dir = "";
  let server: Server | undefined;
  let result: Probe;
  let entrance: Record<"ltr" | "rtl", Entrance>;

  beforeAll(async () => {
    dir = mkdtempSync(path.join(tmpdir(), "noche-probe-"));
    await build({
      root: path.join(packageRoot, "test/browser/probe"),
      base: "./",
      logLevel: "silent",
      configFile: false,
      build: { outDir: path.join(dir, "site"), emptyOutDir: true },
    });
    const site = path.join(dir, "site");
    let answer: (body: string) => void = () => undefined;
    const posted = new Promise<string>((done) => { answer = done; });
    server = createServer((request, response) => {
      if (request.method === "POST") {
        let body = "";
        request.on("data", (chunk: Buffer) => { body += chunk.toString(); });
        request.on("end", () => {
          response.writeHead(204).end();
          answer(body);
        });
        return;
      }
      const name = decodeURIComponent((request.url ?? "/").split("?")[0] ?? "/");
      const file = path.join(site, name === "/" ? "index.html" : name);
      if (!file.startsWith(site) || !existsSync(file) || !statSync(file).isFile()) {
        response.writeHead(404).end();
        return;
      }
      const type = file.endsWith(".html") ? "text/html" : file.endsWith(".js") ? "text/javascript" : file.endsWith(".css") ? "text/css" : file.endsWith(".ttf") ? "font/ttf" : "application/octet-stream";
      response.writeHead(200, { "content-type": type }).end(readFileSync(file));
    });
    await new Promise<void>((done) => server?.listen(0, "127.0.0.1", done));
    const address = server.address();
    const port = typeof address === "object" && address ? address.port : 0;
    // Motion is on, whatever the machine is set to.
    const flags = ["--headless=new", "--disable-gpu", "--window-size=500,2000", "--force-prefers-no-reduced-motion"];
    if (onCi) flags.push("--no-sandbox");
    const page = `http://127.0.0.1:${String(port)}/`;
    // Asynchronous: the server above must keep answering while Chrome runs.
    const output = await new Promise<{ stdout: string; stderr: string }>((done, fail) => {
      const child = spawn(chrome ?? "", [...flags, `--user-data-dir=${path.join(dir, "profile")}`, "--virtual-time-budget=15000", "--dump-dom", page]);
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

    // A second run in real time, for what needs CSS animations to run; the page posts its answer.
    const live = spawn(chrome ?? "", [...flags, `--user-data-dir=${path.join(dir, "profile-live")}`, `${page}?entrance`], { stdio: "ignore" });
    const closed = new Promise<void>((done) => { live.on("close", () => { done(); }); });
    let late: NodeJS.Timeout | undefined;
    try {
      const body = await Promise.race([
        posted,
        new Promise<never>((_, fail) => {
          live.on("error", fail);
          late = setTimeout(() => { fail(new Error("Chrome posted nothing in 60 seconds")); }, 60_000);
        }),
      ]);
      if (body.startsWith("ERROR")) throw new Error(body);
      entrance = JSON.parse(body) as Record<"ltr" | "rtl", Entrance>;
    } finally {
      clearTimeout(late);
      live.kill("SIGKILL");
      await closed;
    }
  }, 200_000);

  afterAll(async () => {
    await new Promise<void>((done) => {
      if (server) server.close(() => { done(); });
      else done();
    });
    if (dir) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  });

  for (const direction of ["ltr", "rtl"] as const) {
    describe(direction, () => {
      it("every control is at least 48 by 48", () => {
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

      it("every word of the wrapped captions owns 48 contiguous px on both centre lines, no boxes meet, and its text is inside its box", () => {
        const names = ["adjacent-line", "adjacent-body", "reviewer-line", "twelve-line", "twelve-prompt", "twelve-body", "seven-line"];
        for (const name of names) {
          const scan = result[direction].scans[name];
          expect(scan?.words, name).toBeGreaterThanOrEqual(4);
          expect(scan?.minH ?? 0, `${name} horizontal`).toBeGreaterThanOrEqual(47);
          expect(scan?.minV ?? 0, `${name} vertical`).toBeGreaterThanOrEqual(47);
          expect(scan?.intersect, `${name} boxes meet`).toBe(false);
          expect(scan?.textInside, `${name} text outside its box`).toBe(true);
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

      it("a popover opened with the sheet is beside its word once the sheet has slid in", () => {
        const found = entrance[direction];
        expect(found.motion).toBe(true);
        expect(found.states.length).toBeGreaterThan(0);
        for (const state of found.states) expect(state).toBe("running");
        expect(found.delivered).toBe(true);
        const { popover, word } = found;
        if (!popover || !word) throw new Error("no popover or no open word");
        const gap = popover.b <= word.y + 1 ? word.y - popover.b : popover.y - word.b;
        expect(Math.abs(gap - 8), `gap ${String(gap)}`).toBeLessThanOrEqual(1);
        const centre = word.x + word.w / 2;
        expect(centre).toBeGreaterThanOrEqual(popover.x);
        expect(centre).toBeLessThanOrEqual(popover.r);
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
    for (const open of ["none", "popover", "sheet-popover"]) {
      expect(result.gallery[`${direction}-${open}`], `${direction} ${open}`).toEqual([]);
    }
  });

  it.each(["ltr", "rtl"] as const)("Tab from the replay button skips a hidden group, outside and inside a sheet, and reaches Done (%s)", (direction) => {
    for (const where of ["page", "sheet"]) {
      expect(result.tab[`${direction}-${where}`], `${direction} ${where}`).toEqual({ prevented: true, onDone: true });
    }
  });

  it("the fonts load", () => {
    expect(result.fonts.loaded).toBeGreaterThan(0);
  });
});
