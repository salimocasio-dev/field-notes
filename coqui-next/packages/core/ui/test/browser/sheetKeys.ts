import { chromium } from "playwright";
import type { Browser, BrowserContext, Page } from "playwright";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { onCi } from "./helpers.ts";

interface Seen { onClose: number; closeEvents: number; render: (view: { dismissible: boolean; busy: boolean }) => void }
interface State { seen: { onClose: number; closeEvents: number }; focusedTag: string; modal: boolean; open: boolean; inSheet: boolean; focusedName: string }

/**
 * Registers the key tests. They run inside the layout suite, after its own tests, on its probe build and
 * server: one build, one server, and never two Chromes at once. The browser starts here, after layout's
 * Chrome processes have ended, and closes when these tests are done.
 */
export function registerSheetKeys(chrome: string, getPort: () => number): void {
  describe("sheet keys in real Chrome", () => {
    let browser: Browser | undefined;
    let context: BrowserContext | undefined;

    beforeAll(async () => {
      browser = await chromium.launch({ executablePath: chrome, headless: true, args: onCi ? ["--no-sandbox"] : [] });
      context = await browser.newContext();
    }, 60_000);

    afterAll(async () => {
      await browser?.close();
    });

    async function open(kind: "fixed" | "default"): Promise<Page> {
      if (!context) throw new Error("no browser");
      const page = await context.newPage();
      await page.goto(`http://127.0.0.1:${String(getPort())}/?sheetkeys=${kind}`);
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

    const frame = (page: Page): Promise<unknown> => page.evaluate(() => new Promise<void>((done) => { requestAnimationFrame(() => { done(); }); }));

    async function escapes(page: Page, times: number): Promise<void> {
      for (let count = 0; count < times; count += 1) {
        await page.keyboard.press("Escape");
        // Chrome queues the close event; one frame is a turn for it.
        await frame(page);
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
      page.evaluate(() => new Promise<void>((done) => { requestAnimationFrame(() => { requestAnimationFrame(() => { setTimeout(done, 20); }); }); }));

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
        expect(after.focusedName).toBe("First");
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
}
