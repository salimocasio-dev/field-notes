// Drives the web host (Vite dev server) through the same action vocabulary as the Flutter driver.
// Targets are found by visible text or accessible name, the way the Flutter semantics tree exposes them.
import { sleep } from './lib.mjs';

const ROLES = ['button', 'radio', 'checkbox', 'switch', 'tab', 'link', 'menuitem', 'option', 'textbox'];
const escapeRegExp = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

export class NextDriver {
  constructor(page, baseUrl) { this.page = page; this.baseUrl = baseUrl; this.kind = 'next'; }

  async open(scenario) {
    await this.page.goto(`${this.baseUrl}?scenario=${scenario}`);
    await this.page.waitForSelector('.coqui-screen > *', { state: 'attached', timeout: 30000 });
    await this.settle();
  }

  async settle(ms = 400) {
    await this.page.evaluate(() => globalThis.document.fonts.ready);
    await sleep(ms);
  }

  /** An enabled/visible element by name: exact, then prefix, then contains, then contains ignoring case (as the Flutter driver does). */
  async locate(text, { enabled = false, role } = {}) {
    const esc = escapeRegExp(text);
    const roles = role === undefined ? ROLES : [role];
    const tiers = [
      () => [...roles.map((r) => this.page.getByRole(r, { name: text, exact: true })), this.page.getByText(text, { exact: true })],
      () => [...roles.map((r) => this.page.getByRole(r, { name: new RegExp(`^${esc}`) })), this.page.getByText(new RegExp(`^${esc}`))],
      () => [...roles.map((r) => this.page.getByRole(r, { name: new RegExp(esc) })), this.page.getByText(new RegExp(esc))],
      () => [...roles.map((r) => this.page.getByRole(r, { name: new RegExp(esc, 'i') })), this.page.getByText(new RegExp(esc, 'i'))],
    ];
    for (const tier of tiers) {
      for (const loc of tier()) {
        const all = await loc.all();
        // Later elements sit on top (a dialog's button over the screen's own).
        for (const item of all.reverse()) {
          if (!(await item.isVisible())) continue;
          if (enabled && !(await item.isEnabled())) continue;
          return item;
        }
      }
    }
    return null;
  }

  async has(text, opts) { return (await this.locate(text, opts)) !== null; }

  async waitFor(text, { timeout = 15000, enabled = false, role } = {}) {
    const end = Date.now() + timeout;
    while (Date.now() < end) {
      if (await this.locate(text, { enabled, role })) return;
      await sleep(150);
    }
    const seen = await this.page.evaluate(() => globalThis.document.body.innerText.replace(/\s+/g, ' ').slice(0, 400));
    throw new Error(`timed out waiting for "${text}" (page text: ${seen})`);
  }

  async waitGone(text, { timeout = 15000, role } = {}) {
    const end = Date.now() + timeout;
    while (Date.now() < end) {
      if (!(await this.locate(text, { role }))) return;
      await sleep(150);
    }
    throw new Error(`timed out waiting for "${text}" to go away`);
  }

  /** What the screen says and shows as selected, without clocks (a running timer is not a change). */
  signature() {
    return this.page.evaluate(() => {
      const text = globalThis.document.body.innerText.replace(/Time left[^\n]*|\b\d+:\d\d( left)?\b/g, '');
      const marks = [...globalThis.document.querySelectorAll('[aria-checked],[aria-selected],[aria-pressed],[aria-current],:disabled,[data-state]')]
        .map((el) => [el.getAttribute('aria-checked'), el.getAttribute('aria-selected'), el.getAttribute('aria-pressed'),
          el.getAttribute('aria-current'), el.hasAttribute('disabled'), el.getAttribute('data-state')].join('/'));
      return `${text}|${marks.join(',')}`;
    });
  }

  async tap(text, opts = {}) {
    await this.waitFor(text, { timeout: opts.timeout ?? 15000, enabled: true, role: opts.role });
    const before = await this.signature();
    for (let attempt = 0; attempt < 3; attempt += 1) {
      const item = await this.locate(text, { enabled: true, role: opts.role });
      if (item === null) break;
      await item.scrollIntoViewIfNeeded();
      await item.click({ timeout: 5000 });
      // A tap that changes nothing was swallowed: tap again.
      const end = Date.now() + (opts.expect === undefined ? 1200 : 4000);
      let changed = false;
      while (Date.now() < end && !changed) {
        await sleep(100);
        changed = opts.expect === undefined ? (await this.signature()) !== before : await this.has(opts.expect);
      }
      if (changed || opts.once === true || opts.expect === undefined) break;
    }
    await this.settle(300);
  }

  /** Scrolls the answer dock down (the Flutter app has no such dock: its driver has no scrollDock). */
  async scrollDock(pixels) {
    await this.page.evaluate((by) => {
      const dock = globalThis.document.querySelector('.check-dock__scroll');
      if (dock !== null) dock.scrollTop = by;
    }, pixels);
  }

  /** Scrolls the passage area (the part above the dock). */
  async scrollPassage(pixels) {
    await this.page.evaluate((by) => {
      const area = globalThis.document.querySelector('.check-scroll');
      if (area !== null) area.scrollTop = by;
    }, pixels);
  }

  async reveal(text) {
    const item = await this.locate(text);
    if (item) await item.scrollIntoViewIfNeeded();
  }

  /** Focuses the (first) text field of the screen. `dy` is only used by the Flutter driver. */
  async focusField(labelText) {
    await this.waitFor(labelText);
    await this.page.getByRole('textbox').first().click();
    await this.settle(300);
  }

  async type(text) {
    await this.page.keyboard.type(text, { delay: 5 });
    await this.settle(200);
  }

  /** Moves the fake clock on by `ms` (the page's window.__coquiAdvance). */
  async advance(ms) {
    await this.page.evaluate((by) => { globalThis.__coquiAdvance(by); }, ms);
    await sleep(300);
  }

  async shot(path) {
    await this.settle(300);
    await this.page.screenshot({ path, animations: 'disabled' });
  }
}
