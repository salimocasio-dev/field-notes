// Drives a Flutter web build (semantics enabled) through the shared action vocabulary.
import { sleep } from './lib.mjs';

const INTERACTIVE = new Set(['button', 'textbox', 'switch', 'radio', 'checkbox', 'tab', 'link', 'menuitem']);
const norm = (s) => s.replace(/\s+/g, ' ').trim();

/** Every semantics node with its label, role and rect (viewport px). */
const SNAPSHOT = () => {
  const out = [];
  for (const el of globalThis.document.querySelectorAll('flt-semantics, flt-semantics-container h1, h2, h3, h4, h5, h6')) {
    if (!(el instanceof globalThis.HTMLElement)) continue;
    const aria = el.getAttribute('aria-label');
    const own = [...el.childNodes].map((n) => (n.nodeType === 3 ? n.textContent
      : (n instanceof globalThis.HTMLElement && n.tagName === 'SPAN' ? n.textContent : ''))).join(' ');
    const label = (aria ?? own ?? '').replace(/\s+/g, ' ').trim();
    const rect = el.getBoundingClientRect();
    if (rect.width === 0 || rect.height === 0) continue;
    out.push({ id: el.id, label, role: el.getAttribute('role') ?? el.tagName.toLowerCase(), x: rect.x, y: rect.y, w: rect.width, h: rect.height,
      tappable: el.hasAttribute('flt-tappable'), checked: el.getAttribute('aria-checked'), selected: el.getAttribute('aria-selected'),
      disabled: el.getAttribute('aria-disabled') });
  }
  return out;
};

export class FlutterDriver {
  constructor(page, baseUrl) { this.page = page; this.baseUrl = baseUrl; this.kind = 'flutter'; }

  async open() {
    await this.page.goto(this.baseUrl);
    await this.page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
    await sleep(1500);
    await this.page.evaluate(() => { globalThis.document.querySelector('flt-semantics-placeholder')?.click(); });
    await this.page.waitForSelector('flt-semantics[role="button"], flt-semantics h2, h2', { state: 'attached', timeout: 30000 });
    await this.settle();
  }

  async settle(ms = 500) {
    await this.page.evaluate(() => globalThis.document.fonts.ready);
    await sleep(ms);
  }

  snapshot() { return this.page.evaluate(SNAPSHOT); }

  async labels() { return (await this.snapshot()).map((n) => n.label).filter(Boolean); }

  /** Visible text nodes that match `text` (exact, then prefix before a comma, then contains). */
  async find(text, { role, nth = 0, exact = false, enabled = false } = {}) {
    const all = (await this.snapshot()).filter((n) => n.label !== '' && n.y + n.h > 0 && n.y < 4000
      && !(enabled && n.disabled === 'true'));
    const want = norm(text);
    const roleOk = (n) => role === undefined || n.role === role;
    const tiers = [
      all.filter((n) => roleOk(n) && n.label === want),
      ...(exact ? [] : [
        all.filter((n) => roleOk(n) && n.label.startsWith(`${want},`)),
        all.filter((n) => roleOk(n) && n.label.startsWith(want)),
        all.filter((n) => roleOk(n) && n.label.includes(want)),
        all.filter((n) => roleOk(n) && n.label.toLowerCase().includes(want.toLowerCase())),
      ]),
    ];
    for (const tier of tiers) {
      // Prefer interactive nodes inside a tier.
      // Later nodes sit on top (a dialog's button over the screen's own), so they come first.
      const interactive = (n) => n.tappable || INTERACTIVE.has(n.role);
      const sorted = [...tier.filter(interactive).reverse(), ...tier.filter((n) => !interactive(n)).reverse()];
      if (sorted[nth]) return sorted[nth];
    }
    return null;
  }

  async has(text, opts) { return (await this.find(text, opts)) !== null; }

  async waitFor(text, { timeout = 15000, ...opts } = {}) {
    const end = Date.now() + timeout;
    while (Date.now() < end) {
      if (await this.has(text, opts)) return;
      await sleep(150);
    }
    throw new Error(`timed out waiting for "${text}" (visible: ${(await this.labels()).slice(0, 25).join(' | ')})`);
  }

  async waitGone(text, { timeout = 15000, ...opts } = {}) {
    const end = Date.now() + timeout;
    while (Date.now() < end) {
      if (!(await this.has(text, opts))) return;
      await sleep(150);
    }
    throw new Error(`timed out waiting for "${text}" to go away`);
  }

  async tap(text, opts = {}) {
    // Only an enabled control is tapped: wait for it, and for it to stop moving (page transitions).
    await this.waitFor(text, { timeout: opts.timeout ?? 15000, ...opts, enabled: true });
    let node = await this.find(text, { ...opts, enabled: true });
    for (let i = 0; i < 20; i += 1) {
      await sleep(120);
      const again = await this.find(text, { ...opts, enabled: true });
      if (again === null) continue;
      const still = Math.abs(again.x - node.x) < 0.5 && Math.abs(again.y - node.y) < 0.5;
      node = again;
      if (still) break;
    }
    const before = await this.signature();
    for (let attempt = 0; attempt < 3; attempt += 1) {
      if (opts.mouse === true) {
        const x = node.x + node.w / 2;
        const y = node.y + node.h / 2;
        await this.page.mouse.move(x, y);
        await sleep(60);
        await this.page.mouse.down();
        await this.page.mouse.up();
      } else {
        // The accessibility path: a DOM click on the semantics node is Flutter's "tap" action.
        await this.page.evaluate((id) => { globalThis.document.getElementById(id)?.click(); }, node.id);
      }
      // A tap that changes nothing was swallowed (a control that is still settling): tap again.
      const end = Date.now() + (opts.expect === undefined ? 1200 : 4000);
      let changed = false;
      while (Date.now() < end && !changed) {
        await sleep(100);
        changed = opts.expect === undefined ? (await this.signature()) !== before : await this.has(opts.expect);
      }
      if (changed || opts.once === true || opts.expect === undefined) break;
    }
    await this.settle(350);
  }

  /** What the screen says and shows as selected, without clocks (so a running timer does not count as change). */
  async signature() {
    return JSON.stringify((await this.snapshot()).filter((n) => !/^Time left|^\d+:\d\d left$/.test(n.label))
      .map((n) => [n.label, n.checked, n.selected, n.disabled, Math.round(n.y)]));
  }

  /** Scrolls the page content so `text` is on screen (wheel over the middle). */
  async reveal(text, { steps = 12 } = {}) {
    const vp = this.page.viewportSize();
    for (let i = 0; i < steps; i += 1) {
      const node = await this.find(text);
      if (node && node.y >= 0 && node.y + node.h <= vp.height) return;
      await this.page.mouse.move(vp.width / 2, vp.height / 2);
      await this.page.mouse.wheel(0, node && node.y < 0 ? -300 : 300);
      await sleep(250);
    }
  }

  /** Focuses a text field Flutter does not expose in semantics: a real click `dy` px below the label's top. */
  async focusField(labelText, dy = 60) {
    await this.waitFor(labelText);
    const node = await this.find(labelText);
    const x = node.x + 40;
    const y = node.y + dy;
    await this.page.mouse.move(x, y);
    await sleep(80);
    await this.page.mouse.down();
    await this.page.mouse.up();
    await this.settle(500);
  }

  async type(text) {
    // Flutter echoes the field's value back asynchronously; typing faster than that loses characters.
    for (const ch of text) {
      await this.page.keyboard.type(ch);
      await sleep(25);
    }
    await this.settle(400);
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
