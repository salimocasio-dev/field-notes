// @vitest-environment node
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import type { Server } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildProbe, findChrome, onCi, serveSite } from "./helpers.ts";

interface Box { x: number; y: number; w: number; h: number; r: number; b: number }
interface DirResult {
  labels: { cls: string; text: string; clientH: number; scrollH: number; clipH: number | undefined; ownH: number }[];
  tab: { bar: Box; panel: Box; ring: Box; scope: Box };
  buttons: ({ name: string } & Box)[];
  switchRows: { row: Box; track: Box; knob: Box; checked: string }[];
  segmented: { group: Box; track: Box; thumb: Box | undefined; options: Box[] }[];
  screenPaddingBottom: string;
  barHeight: number;
}
type Probe = Record<"ltr" | "rtl", DirResult>;

const chrome = findChrome();
if (chrome === undefined && onCi) throw new Error("Chrome is required when CI is set: install it or set CHROME_PATH");
const suite = chrome === undefined ? describe.skip : describe;
if (chrome === undefined) console.warn("parity layout test skipped: no Chrome found (set CHROME_PATH)");

const near = (a: number, b: number, tolerance = 0.6): boolean => Math.abs(a - b) <= tolerance;

suite("the shared pieces and one-line labels in headless Chrome at 360 px", () => {
  let dir = "";
  let server: Server | undefined;
  let result: Probe;

  beforeAll(async () => {
    dir = mkdtempSync(path.join(tmpdir(), "noche-parity-"));
    const site = await buildProbe(dir, "parity.html");
    const served = await serveSite(site);
    server = served.server;
    const flags = ["--headless=new", "--disable-gpu", "--window-size=500,3000", "--force-prefers-reduced-motion"];
    if (onCi) flags.push("--no-sandbox");
    const page = `http://127.0.0.1:${String(served.port)}/parity.html`;
    const output = await new Promise<string>((done, fail) => {
      const child = spawn(chrome ?? "", [...flags, `--user-data-dir=${path.join(dir, "profile")}`, "--virtual-time-budget=10000", "--dump-dom", page]);
      let stdout = "";
      const timer = setTimeout(() => {
        child.kill("SIGKILL");
        fail(new Error("Chrome did not finish in 60 seconds"));
      }, 60_000);
      child.stdout.on("data", (chunk: Buffer) => { stdout += chunk.toString(); });
      child.on("error", fail);
      child.on("close", () => {
        clearTimeout(timer);
        done(stdout);
      });
    });
    const match = /RESULT(.*?)END/s.exec(output);
    if (!match?.[1]) throw new Error(`the parity probe produced no result: ${output.slice(-600)}`);
    result = JSON.parse(match[1]) as Probe;
  }, 120_000);

  afterAll(async () => {
    await new Promise<void>((done) => {
      if (server) server.close(() => { done(); });
      else done();
    });
    if (dir) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  });

  for (const direction of ["ltr", "rtl"] as const) {
    describe(direction, () => {
      it("no one-line label is cut: buttons, pills, tags, chips, the sheet title, the mic word and the tab bar", () => {
        const labels = result[direction].labels;
        const seen = new Set(labels.map((label) => label.cls));
        for (const needed of ["noche-label", "noche-tag__name", "noche-sheet__title", "noche-mic__word", "noche-tab-bar__label"]) expect([...seen].join(" "), needed).toContain(needed);
        expect(labels.length).toBeGreaterThanOrEqual(17);
        for (const label of labels) {
          expect(label.scrollH, `${label.cls} "${label.text}" client ${String(label.clientH)} scroll ${String(label.scrollH)}`).toBeLessThanOrEqual(label.clientH);
          // A tag's name is inside a clip that only cuts across the width: it must fill the 32 px chip.
          if (label.clipH !== undefined) expect(label.clipH, `clip of "${label.text}"`).toBeGreaterThanOrEqual(31.9);
        }
      });

      it("every button is at least 48 by 48", () => {
        const buttons = result[direction].buttons;
        expect(buttons.length).toBeGreaterThan(15);
        for (const button of buttons) {
          expect(button.w, button.name).toBeGreaterThanOrEqual(47.9);
          expect(button.h, button.name).toBeGreaterThanOrEqual(47.9);
        }
      });

      it("the tab bar is 64 high, 16 from each side, with the disc ring 24 above it and 104 above the bottom", () => {
        const { bar, panel, ring, scope } = result[direction].tab;
        expect(result[direction].barHeight).toBe(64);
        expect(panel.x - bar.x).toBeCloseTo(16, 0);
        expect(bar.r - panel.r).toBeCloseTo(16, 0);
        expect(panel.y - ring.y).toBeCloseTo(24, 0);
        expect(ring.h).toBeCloseTo(64, 0);
        expect(bar.b - ring.y).toBeCloseTo(104, 0);
        expect(bar.w).toBeCloseTo(scope.w, 0);
      });

      it("a switch row is at least 52 high and its knob is at the end when on, the start when off", () => {
        const [on, off] = result[direction].switchRows;
        if (!on || !off) throw new Error("no switch rows");
        expect(on.row.h).toBeGreaterThanOrEqual(51.9);
        expect(off.row.h).toBeGreaterThanOrEqual(51.9);
        expect(on.track.w).toBeCloseTo(52, 0);
        expect(on.track.h).toBeCloseTo(32, 0);
        expect(on.knob.w).toBeCloseTo(24, 0);
        const rtl = direction === "rtl";
        // The end edge is the right in ltr and the left in rtl.
        expect(rtl ? near(on.knob.x, on.track.x + 4) : near(on.knob.r, on.track.r - 4), `on ${JSON.stringify([on.knob, on.track])}`).toBe(true);
        expect(rtl ? near(off.knob.r, off.track.r - 4) : near(off.knob.x, off.track.x + 4), `off ${JSON.stringify([off.knob, off.track])}`).toBe(true);
        // The track sits at the end edge of the row.
        expect(rtl ? near(on.track.x, on.row.x) : near(on.track.r, on.row.r)).toBe(true);
      });

      it("segmented options are 48 high and equal, and the thumb is under the selected one", () => {
        const [labelled, icons] = result[direction].segmented;
        if (!labelled || !icons) throw new Error("no segmented controls");
        for (const option of [...labelled.options, ...icons.options]) expect(option.h).toBeGreaterThanOrEqual(47.9);
        const widths = labelled.options.map((option) => option.w);
        for (const width of widths) expect(width).toBeCloseTo(widths[0] ?? 0, 0);
        const third = labelled.options[2];
        const thumb = labelled.thumb;
        if (!third || !thumb) throw new Error("no thumb");
        // The third option is last in reading order: at the right in ltr, at the left in rtl. The thumb is over it.
        expect(thumb.x).toBeCloseTo(third.x, 0);
        expect(thumb.w).toBeCloseTo(third.w, 0);
        const first = labelled.options[0];
        expect(direction === "ltr" ? thumb.x > (first?.x ?? 0) : thumb.x < (first?.x ?? 0)).toBe(true);
        expect(labelled.group.h).toBeCloseTo(48 + 8 + 2, 0);
        expect(icons.group.h).toBeCloseTo(48 + 2, 0);
      });

      it("a screen that clears the tab bar pads 104 at the bottom", () => {
        expect(result[direction].screenPaddingBottom).toBe("104px");
      });
    });
  }
});
