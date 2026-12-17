// @vitest-environment node
import { mkdtempSync, rmSync } from "node:fs";
import type { Server } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { chromium } from "playwright";
import type { Browser, Page } from "playwright";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildProbe, findChrome, onCi, serveSite } from "./helpers.ts";

const chrome = findChrome();
const launch = { headless: true, args: onCi ? ["--no-sandbox"] : [], ...(chrome === undefined ? {} : { executablePath: chrome }) };
if (chrome === undefined && onCi) throw new Error("Chrome is required when CI is set: install it or set CHROME_PATH");
const suite = chrome === undefined ? describe.skip : describe;

interface Box { x: number; y: number; width: number; height: number }

suite("keys and clicks in real Chrome", () => {
  let dir = "";
  let server: Server | undefined;
  let port = 0;
  let browser: Browser | undefined;

  beforeAll(async () => {
    dir = mkdtempSync(path.join(tmpdir(), "noche-interact-"));
    const served = await serveSite(await buildProbe(dir, "interact.html"));
    server = served.server;
    port = served.port;
    browser = await chromium.launch(launch);
  }, 90_000);

  afterAll(async () => {
    await browser?.close();
    await new Promise<void>((done) => {
      if (server) server.close(() => { done(); });
      else done();
    });
    if (dir) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  });

  async function open(search: string, viewportWidth: number): Promise<Page> {
    if (!browser) throw new Error("no browser");
    const context = await browser.newContext({ viewport: { width: viewportWidth, height: 800 }, reducedMotion: "reduce" });
    const page = await context.newPage();
    await page.goto(`http://127.0.0.1:${String(port)}/interact.html?${search}`);
    await page.evaluate(async () => { await document.fonts.ready; });
    return page;
  }

  const boxOf = async (page: Page, selector: string): Promise<Box> => {
    const box = await page.locator(selector).boundingBox();
    if (!box) throw new Error(`no box for ${selector}`);
    return box;
  };

  describe("a segmented control with an icon, a labelled option and an icon", () => {
    const cases = [
      ["ltr", 393, "dir=ltr"],
      ["rtl", 393, "dir=rtl"],
      ["ltr", 1280, "dir=ltr"],
      ["rtl", 1280, "dir=rtl"],
    ] as const;
    it.each(cases)("%s at %i: equal slots, the thumb is the selected option, and clicks on its edges keep it", async (_dir, viewport, search) => {
      const page = await open(search, viewport);
      const options = page.getByRole("radio");
      const widths = await Promise.all([0, 1, 2].map(async (at) => (await options.nth(at).boundingBox())?.width ?? 0));
      for (const width of widths) expect(Math.abs(width - (widths[0] ?? 0)), `widths ${widths.join(" ")}`).toBeLessThanOrEqual(0.5);
      for (const at of [1, 2, 0]) {
        await options.nth(at).click();
        await expect.poll(() => page.locator("[data-value]").getAttribute("data-value")).toBe("abc"[at]);
        const option = await boxOf(page, `[role="radio"]:nth-of-type(${String(at + 1)})`);
        const thumb = await boxOf(page, ".noche-segmented__thumb");
        for (const key of ["x", "y", "width", "height"] as const) expect(Math.abs(thumb[key] - option[key]), `index ${String(at)} ${key}: thumb ${JSON.stringify(thumb)} option ${JSON.stringify(option)}`).toBeLessThanOrEqual(0.5);
        const middle = thumb.y + thumb.height / 2;
        await page.mouse.click(thumb.x + 2, middle);
        await page.mouse.click(thumb.x + thumb.width - 2, middle);
        expect(await page.locator("[data-value]").getAttribute("data-value"), `after edge clicks on index ${String(at)}`).toBe("abc"[at]);
      }
      await page.context().close();
    });

    it.each([false, true])("in a 154 px box (compact %s) every option is at least 48 wide and 48 high", async (compact) => {
      const page = await open(`dir=ltr&width=154${compact ? "&compact=1" : ""}`, 393);
      const options = page.getByRole("radio");
      for (const at of [0, 1, 2]) {
        const box = await options.nth(at).boundingBox();
        expect(box?.width ?? 0, `option ${String(at)}`).toBeGreaterThanOrEqual(47.9);
        expect(box?.height ?? 0).toBeGreaterThanOrEqual(47.9);
      }
      const widths = await Promise.all([0, 1, 2].map(async (at) => (await options.nth(at).boundingBox())?.width ?? 0));
      expect(Math.max(...widths) - Math.min(...widths)).toBeLessThanOrEqual(0.5);
      await page.context().close();
    });
  });

  describe("the tab bar between two buttons", () => {
    const focused = (page: Page): Promise<string> => page.evaluate(() => document.activeElement?.id || document.activeElement?.getAttribute("data-tab") || document.activeElement?.tagName || "");
    const selected = (page: Page): Promise<string | null> => page.locator('[role="tab"][aria-selected="true"]').getAttribute("data-tab");

    it("an arrow moves the focus and Tab then leaves the bar, forwards", async () => {
      const page = await open("mode=tabs", 393);
      await page.locator('[data-tab="words"]').focus();
      await page.keyboard.press("ArrowLeft");
      expect(await focused(page)).toBe("library");
      await page.keyboard.press("Tab");
      expect(await focused(page)).toBe("after");
      expect(await selected(page)).toBe("words");
      await page.context().close();
    });

    it("an arrow moves the focus and Shift+Tab then leaves the bar, backwards", async () => {
      const page = await open("mode=tabs", 393);
      await page.locator('[data-tab="words"]').focus();
      await page.keyboard.press("ArrowRight");
      expect(await focused(page)).toBe("map");
      await page.keyboard.press("Shift+Tab");
      expect(await focused(page)).toBe("before");
      expect(await selected(page)).toBe("words");
      await page.context().close();
    });

    it("coming back in from either side lands on the selected tab", async () => {
      const page = await open("mode=tabs", 393);
      await page.locator("#before").focus();
      await page.keyboard.press("Tab");
      expect(await focused(page)).toBe("words");
      await page.keyboard.press("ArrowRight");
      await page.keyboard.press("Tab");
      expect(await focused(page)).toBe("after");
      await page.keyboard.press("Shift+Tab");
      expect(await focused(page), "back in from the end").toBe("words");
      await page.keyboard.press("Shift+Tab");
      expect(await focused(page)).toBe("before");
      await page.keyboard.press("Tab");
      expect(await focused(page), "in from the start").toBe("words");
      await page.context().close();
    });
  });
});
