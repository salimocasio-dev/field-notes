// @vitest-environment node
import { mkdtempSync, rmSync } from "node:fs";
import type { Server } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { chromium } from "playwright";
import type { Browser, Page } from "playwright";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildProbe, findChrome, onCi, serveSite } from "./helpers.ts";

// jsdom cannot show what Chrome does on a second Escape, so this runs a real Chrome with trusted key presses.
const chrome = findChrome();
if (chrome === undefined && onCi) throw new Error("Chrome is required when CI is set: install it or set CHROME_PATH");
const suite = chrome === undefined ? describe.skip : describe;
if (chrome === undefined) console.warn("sheet keys test skipped: no Chrome found (set CHROME_PATH)");

interface Seen { onClose: number; closeEvents: number; render: (view: { dismissible: boolean; busy: boolean }) => void }
interface State { seen: { onClose: number; closeEvents: number }; focusedTag: string; modal: boolean; open: boolean; inSheet: boolean; focusedName: string }

suite("sheet keys in real Chrome", () => {
  let dir = "";
  let server: Server | undefined;
  let browser: Browser | undefined;
  let port = 0;

  beforeAll(async () => {
    dir = mkdtempSync(path.join(tmpdir(), "noche-keys-"));
    const site = await buildProbe(dir);
    const served = await serveSite(site);
    server = served.server;
    port = served.port;
    browser = await chromium.launch({ executablePath: chrome ?? "", headless: true, args: onCi ? ["--no-sandbox"] : [] });
  }, 120_000);

  afterAll(async () => {
    await browser?.close();
    await new Promise<void>((done) => {
      if (server) server.close(() => { done(); });
      else done();
    });
    if (dir) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
  });

  async function open(kind: "fixed" | "default"): Promise<Page> {
    if (!browser) throw new Error("no browser");
    const page = await browser.newPage();
    await page.goto(`http://127.0.0.1:${String(port)}/?sheetkeys=${kind}`);
    await page.waitForFunction(() => "sheetKeysReady" in window);
    return page;
  }

  const state = (page: Page): Promise<State> =>
    page.evaluate(() => {
      const dialog = document.querySelector("dialog");
      const active = document.activeElement;
      return {
        seen: { onClose: (window as unknown as { sheetKeys: Seen }).sheetKeys.onClose, closeEvents: (window as unknown as { sheetKeys: Seen }).sheetKeys.closeEvents },
        focusedTag: active?.tagName ?? "",
        modal: dialog?.matches(":modal") ?? false,
        open: dialog?.open ?? false,
        inSheet: dialog?.contains(active) ?? false,
        focusedName: active?.textContent ?? "",
      };
    });

  async function escapes(page: Page, times: number): Promise<void> {
    for (let count = 0; count < times; count += 1) {
      await page.keyboard.press("Escape");
      // Chrome queues the close event; give it a turn.
      await page.waitForTimeout(60);
    }
  }

  for (const clicked of [false, true]) {
    const how = clicked ? "after a click in the page" : "without a click";

    it(`a fixed sheet stays modal through several Escapes, with no close event (${how})`, async () => {
      const page = await open("fixed");
      try {
        expect(await page.evaluate(() => document.querySelector("dialog")?.getAttribute("closedby"))).toBe("none");
        if (clicked) await page.click("#inside");
        await escapes(page, 5);
        const after = await state(page);
        expect(after.modal).toBe(true);
        expect(after.seen.closeEvents).toBe(0);
        expect(after.seen.onClose).toBe(0);
        expect(after.inSheet).toBe(true);
      } finally {
        await page.close();
      }
    });

    it(`the fallback shows a fixed sheet again when Chrome closes it anyway (${how})`, async () => {
      const page = await open("fixed");
      try {
        // Without closedby the platform's second-Escape close is back, so the sheet's own handler must hold.
        await page.evaluate(() => { document.querySelector("dialog")?.removeAttribute("closedby"); });
        await page.focus("button:has-text('Done')");
        if (clicked) await page.click("#inside");
        await page.focus("button:has-text('Done')");
        await escapes(page, 5);
        const after = await state(page);
        expect(after.modal).toBe(true);
        // Chrome did close it, so the fallback is what put it back.
        expect(after.seen.closeEvents).toBeGreaterThan(0);
        expect(after.seen.onClose).toBe(0);
        expect(after.inSheet).toBe(true);
        expect(after.focusedName).toBe("Done");
      } finally {
        await page.close();
      }
    });
  }

  it("the default sheet asks to close on Escape", async () => {
    const page = await open("default");
    try {
      expect(await page.evaluate(() => document.querySelector("dialog")?.hasAttribute("closedby"))).toBe(false);
      await escapes(page, 1);
      const after = await state(page);
      expect(after.seen.onClose).toBeGreaterThanOrEqual(1);
    } finally {
      await page.close();
    }
  });
  // The queued close event and at least one rendered frame.
  const settle = (page: Page): Promise<unknown> =>
    page.evaluate(() => new Promise<void>((done) => { requestAnimationFrame(() => { requestAnimationFrame(() => { setTimeout(done, 80); }); }); }));

  const change = (page: Page, view: { dismissible: boolean; busy: boolean }): Promise<void> =>
    page.evaluate((next) => { (window as unknown as { sheetKeys: Seen }).sheetKeys.render(next); }, view);

  it("a fixed sheet closed by force, then made dismissible before the close event, stays open and silent", async () => {
    const page = await open("fixed");
    try {
      await page.evaluate(() => {
        document.querySelector("dialog")?.close();
        (window as unknown as { sheetKeys: Seen }).sheetKeys.render({ dismissible: true, busy: false });
      });
      await settle(page);
      const after = await state(page);
      expect(after.modal).toBe(true);
      expect(after.seen.onClose).toBe(0);
      expect(after.seen.closeEvents).toBe(1);
      expect(after.inSheet).toBe(true);
    } finally {
      await page.close();
    }
  });

  it("a dismissible sheet closed by force, then made fixed before the close event, stays open and silent", async () => {
    const page = await open("default");
    try {
      await page.evaluate(() => {
        document.querySelector("dialog")?.close();
        (window as unknown as { sheetKeys: Seen }).sheetKeys.render({ dismissible: false, busy: false });
      });
      await settle(page);
      const after = await state(page);
      expect(after.modal).toBe(true);
      expect(after.seen.onClose).toBe(0);
      expect(after.seen.closeEvents).toBe(1);
      expect(after.inSheet).toBe(true);
    } finally {
      await page.close();
    }
  });

  it("the Done button disabled with the flip to fixed: the focus goes to the title, and stays in the sheet on the way back", async () => {
    const page = await open("default");
    try {
      await page.focus("button:has-text('Done')");
      await change(page, { dismissible: false, busy: true });
      await settle(page);
      const busy = await state(page);
      expect(busy.focusedTag).toBe("H2");
      expect(busy.inSheet).toBe(true);
      await change(page, { dismissible: true, busy: false });
      await settle(page);
      expect((await state(page)).inSheet).toBe(true);
    } finally {
      await page.close();
    }
  });

  it("a fixed sheet opens with the focus on its first usable control, not on the title", async () => {
    const page = await open("fixed");
    try {
      await settle(page);
      const after = await state(page);
      expect(after.focusedName).toBe("Done");
      expect(after.focusedTag).toBe("BUTTON");
    } finally {
      await page.close();
    }
  });

  it("the Close button focused, then the flip to fixed: the focus goes to the title", async () => {
    const page = await open("default");
    try {
      await page.focus("button[aria-label='Close']");
      await change(page, { dismissible: false, busy: false });
      await settle(page);
      const after = await state(page);
      expect(after.focusedTag).toBe("H2");
      expect(after.inSheet).toBe(true);
    } finally {
      await page.close();
    }
  });
});
