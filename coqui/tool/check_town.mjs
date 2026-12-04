// Shared browser assertions for the Town home checks.
const TOWN_HASH = '#/town';
const TOWN_TABS = ['Biblioteca', 'Palabras', 'Pueblo', 'Hablar', 'Yo'];
const TOWN_SELECTED_TAB = 'Pueblo';
const LANGUAGE_PILL = 'Spanish, level A1. Change language.';
const REMOVED_TOP_BAR_BUTTONS = new Set(['Biblioteca', 'Palabras', 'Repaso', 'Hablar', 'Videos', 'Yo']);
const FIRST_PART_MARKER = '[check_town] first part pointer down';
const welcome = /^Welcome to Coquí$|^How much time a day\?$|^I'm new to Spanish$/;

// Flutter draws on a canvas. Activate the phone's accessibility placeholder to read its semantics tree.
export async function enableSemantics(page) {
  await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
  await page.evaluate(() => {
    const p = document.querySelector('flt-semantics-placeholder');
    const r = p.getBoundingClientRect();
    p.dispatchEvent(new MouseEvent('click', { clientX: r.left + r.width / 2, clientY: r.top + r.height / 2, bubbles: true }));
  });
  await page.waitForFunction(() => document.querySelectorAll('flt-semantics').length > 0, null, { timeout: 30000 });
}

export function nodes(page) {
  return page.evaluate(() => {
    return [...document.querySelectorAll('flt-semantics')].map((e) => {
      const r = e.getBoundingClientRect();
      const label = (e.getAttribute('aria-label') || '').trim();
      let own = '';
      for (const c of e.childNodes) {
        if (c.nodeType === 3 || (c.nodeType === 1 && c.tagName !== 'FLT-SEMANTICS' && c.tagName !== 'FLT-SEMANTICS-CONTAINER')) {
          own += c.textContent;
        }
      }
      return {
        text: (label || own).trim(),
        role: e.getAttribute('role') || '',
        selected: e.getAttribute('aria-selected') || e.getAttribute('aria-current') || '',
        x: r.x + r.width / 2,
        y: r.y + r.height / 2,
        w: r.width,
        h: r.height,
      };
    }).filter((n) => n.text && n.w > 0 && n.h > 0);
  });
}

// A node may combine several lines from a control into one accessible name.
export const says = (node, re) => re.test(node.text) || node.text.split('\n').some((line) => re.test(line.trim()));
export const has = (re) => (items) => items.some((node) => says(node, re));

export async function waitFor(page, test, what, timeout = 30000) {
  const deadline = Date.now() + timeout;
  for (;;) {
    const items = await nodes(page);
    if (test(items)) return items;
    if (Date.now() > deadline) {
      throw new Error(`${what} never came; on screen: ${JSON.stringify(items.map((node) => node.text)).slice(0, 600)}`);
    }
    await page.waitForTimeout(250);
  }
}

export async function tapText(page, re) {
  const node = (await nodes(page)).find((node) => says(node, re));
  if (!node) throw new Error(`nothing on screen says ${re}`);
  await page.mouse.click(node.x, node.y);
}

const isVisible = (n, width, height) => n.w > 0 && n.h > 0 && n.x > 0 && n.x < width && n.y > 0 && n.y < height;

export function nocheTabBar(semantics, width, height, expectedSelected = TOWN_SELECTED_TAB) {
  const tabLists = semantics.filter(
    (n) => isVisible(n, width, height) && n.role === 'tablist' && n.text === 'Tabs' && n.y > height / 2,
  );
  if (tabLists.length !== 1) {
    throw new Error(`Noche tab bar: expected 1 bottom tablist "Tabs", saw ${tabLists.length}`);
  }
  const tabList = tabLists[0];
  const tabs = semantics
    .filter(
      (n) =>
        isVisible(n, width, height) &&
        n.role === 'tab' &&
        n.x >= tabList.x - tabList.w / 2 - 2 &&
        n.x <= tabList.x + tabList.w / 2 + 2 &&
        n.y >= tabList.y - tabList.h / 2 - 2 &&
        n.y <= tabList.y + tabList.h / 2 + 2,
    )
    .sort((a, b) => a.x - b.x);
  const labels = tabs.map((n) => n.text);
  if (
    tabs.length !== TOWN_TABS.length ||
    tabs.some((n, i) => n.text !== TOWN_TABS[i] || (i > 0 && n.x <= tabs[i - 1].x))
  ) {
    throw new Error(`Noche tab bar, left to right: expected ${TOWN_TABS.join(', ')}; saw ${labels.join(', ') || '(no tabs)'}`);
  }
  if (tabs.some((n) => n.y <= height / 2)) {
    throw new Error(`Noche tab bar: expected all tabs in the bottom half (y > ${height / 2})`);
  }
  if (Math.abs(tabs[2].x - tabList.x) > 2) {
    throw new Error(`Noche tab bar: expected Pueblo at centre x=${tabList.x}, saw x=${tabs[2].x}`);
  }
  const selected = tabs.filter((n) => n.selected === 'true').map((n) => n.text);
  if (selected.length !== 1 || selected[0] !== expectedSelected) {
    throw new Error(
      `Noche tab bar: expected selected tab "${expectedSelected}", saw ${selected.length ? selected.join(', ') : '(none)'}`,
    );
  }
  return tabs;
}

export function townBar(hash, semantics, width, height) {
  if (hash !== TOWN_HASH) throw new Error(`expected ${TOWN_HASH}, got ${hash || '(bare address)'}`);
  const tabs = nocheTabBar(semantics, width, height, TOWN_SELECTED_TAB);
  const allVisibleTabs = semantics.filter((n) => isVisible(n, width, height) && n.role === 'tab');
  if (allVisibleTabs.length !== TOWN_TABS.length) {
    throw new Error(
      `Town bar: expected ${TOWN_TABS.length} visible tabs, saw ${allVisibleTabs.length} (${allVisibleTabs.map((n) => n.text).join(', ')})`,
    );
  }
  const oldLangButtons = semantics.filter((n) => isVisible(n, width, height) && n.role === 'button' && /^Language:\s*/.test(n.text));
  if (oldLangButtons.length) {
    throw new Error(`Town bar: removed language button still visible: ${oldLangButtons.map((n) => n.text).join(', ')}`);
  }
  const oldTopButtons = semantics.filter(
    (n) => isVisible(n, width, height) && n.role === 'button' && n.y < 100 && REMOVED_TOP_BAR_BUTTONS.has(n.text),
  );
  if (oldTopButtons.length) {
    throw new Error(`Town bar: removed top bar buttons still visible: ${oldTopButtons.map((n) => n.text).join(', ')}`);
  }
  const langPills = semantics.filter(
    (n) => isVisible(n, width, height) && n.role === 'button' && n.text === LANGUAGE_PILL && n.y < 100,
  );
  if (langPills.length !== 1) {
    throw new Error(`Town bar: expected 1 "${LANGUAGE_PILL}" pill at top, saw ${langPills.length}`);
  }
  return tabs;
}

export async function waitForTown(page, timeout = 15000) {
  const deadline = Date.now() + timeout;
  for (;;) {
    const semantics = await nodes(page);
    try {
      const { width, height } = page.viewportSize();
      return townBar(new URL(page.url()).hash, semantics, width, height);
    } catch (e) {
      if (Date.now() >= deadline) throw e;
    }
    await page.waitForTimeout(250);
  }
}

export async function townReady(page) {
  await waitFor(page, has(/^Your character$/), 'the Town character creator');
  const buttons = await waitForTown(page);
  if (has(welcome)(await nodes(page))) throw new Error('the welcome is still visible');
  return buttons;
}

export async function waitForWelcome(page) {
  await waitFor(page, (items) => has(/^Welcome to Coquí$/)(items) && has(/^Next$/)(items), 'the welcome');
  await waitForTown(page);
}

export async function finishWelcome(page, beforeChoice = async () => {}) {
  await tapText(page, /^Next$/);
  await waitFor(page, has(/^How much time a day\?$/), 'the welcome time choice');
  await tapText(page, /^Next$/);
  const newToSpanish = /^I'm new to Spanish$/;
  await waitFor(page, has(newToSpanish), 'the welcome’s last step');
  await beforeChoice();
  await tapText(page, newToSpanish);
  return townReady(page);
}

export const isExternal = (url, origin) => url.origin !== origin && !['data:', 'blob:'].includes(url.protocol);

export async function blockExternalRequests(context, origin, onBlocked) {
  await context.route((url) => isExternal(url, origin), (route) => {
    onBlocked(route.request().url());
    return route.abort();
  });
  await context.routeWebSocket((url) => url.origin !== origin.replace(/^http/, 'ws'), (socket) => {
    onBlocked(socket.url());
    return socket.close();
  });
}

// Attach before navigation. Request initiation counts even if the request is
// unresolved or fails. The capture listener marks the actual input, before
// Flutter handles it, so requests during startup or welcome still count.
export function watchTownStartup(context) {
  const early = [];
  const record = (request) => {
    const url = request.url();
    if (/^\/(?:field-notes\/)?historia\//.test(new URL(url).pathname)) early.push(url);
  };
  context.on('request', record);
  return async (page, button) => {
    await page.evaluate((marker) => {
      window.addEventListener('pointerdown', () => console.debug(marker), { capture: true, once: true });
    }, FIRST_PART_MARKER);
    try {
      await Promise.all([
        page.waitForEvent('console', {
          predicate(message) {
            if (message.type() !== 'debug' || message.text() !== FIRST_PART_MARKER) return false;
            context.off('request', record);
            return true;
          },
          timeout: 15000,
        }),
        page.mouse.click(button.x, button.y),
      ]);
    } finally {
      context.off('request', record);
    }
    if (early.length) throw new Error(`historia requests before opening a part: ${early.join(', ')}`);
  };
}
