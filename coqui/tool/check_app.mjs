#!/usr/bin/env node
// Order 26, the browser check of the app: a build made by tool/build_sitio.sh, served as the live site serves it (the
// build at /field-notes/app/, the repository's own historia/ at /field-notes/historia/), opened in headless Chrome at
// the two phone sizes of coqui/ref/pantallas/ (412 x 915 at 2.625, an Android Chrome; 390 x 844 at 3, an iPhone Safari).
//
//   node coqui/tool/check_app.mjs <build dir> --out=<dir> [--only=android|iphone]
//
// Serves, on a free port of 127.0.0.1, /field-notes/app/... from <build dir> and every other /field-notes/... from the
// repository this script is in (so the content is the real historia/). Playwright is installed globally on this
// machine; it is not a dependency of the repo. A request to any other host is not let out: it is aborted and listed.
//
// For each phone, with an empty store and with the mid-course seed (coqui/ref/pantallas/seeds/curso.json put into
// localStorage under coqui.palabras.v1 before the app starts), it checks, and exits 1 if any fails:
//   - the app starts with no console error and no page error;
//   - a bare address opens the Spanish Town on the single Noche AppShell (five-tab bottom bar with Pueblo selected,
//     Noche language pill "Spanish, level A1. Change language."), with the welcome only for an empty store;
//   - no historia/ request starts before the first Town part opens, including through welcome dismissal;
//   - each non-Town bottom tab (Biblioteca, Palabras, Hablar, Yo) opens at its own address with the Noche bottom bar
//     staying visible and that tab selected; Videos opens via Biblioteca, Repaso opens via Palabras, and Pueblo and
//     browser Back return to the Town;
//   - #/tab/map lands on #/town;
//   - empty store: story 1 opens by its address (#/cuento/la-lluvia) and reaches its first spoken line (the caption is
//     in the page and the picture is drawn), and its clips are asked for from /field-notes/historia/audio/; the
//     browser's back from it returns to the Town, and so does its X;
//   - the book reader, Repaso's start, the level check's start, Hablar and Yo render;
//   - mid-course seed: Repaso (the games of page 15) starts from Palabras, and one item is played by touches until it
//     writes an Ear answer; when a "Touch the word you heard" item is shown (the first, or the next of the first six
//     items), the clips of its three words said alone (w_*.mp3, and the clip each of its three words has in
//     historia/datos/repaso.json) have been asked for from /field-notes/historia/audio/, and each of its tiles has a
//     speaker;
//   - reloading on a lesson's address (#/nivel) opens that lesson again;
//   - external requests are blocked and listed. Only the ElevenLabs library's URL is expected on seeded Hablar,
//     where La casa is already done.
// It saves a screenshot of each screen into <out>/<phone>-<state>-<screen>.png, and <out>/report.json.
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import {
  blockExternalRequests, enableSemantics, finishWelcome, has, nocheTabBar, nodes, says, tapText, townReady,
  waitFor, waitForTown, waitForWelcome, watchTownStartup,
} from './check_town.mjs';

const { chromium } = createRequire(import.meta.url)('playwright');

const args = process.argv.slice(2);
const flag = (name, dflt) => { const a = args.find((x) => x.startsWith(`--${name}=`)); return a ? a.slice(name.length + 3) : dflt; };
const dir = args.find((x) => !x.startsWith('--'));
const OUT = flag('out', '');
if (!dir || !fs.existsSync(path.join(dir, 'index.html')) || !OUT) {
  console.error('usage: node coqui/tool/check_app.mjs <build dir> --out=<dir> [--only=android|iphone]');
  process.exit(2);
}
fs.mkdirSync(OUT, { recursive: true });
const BUILD = path.resolve(dir);
const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const ONLY = flag('only', '');
const SEED = fs.readFileSync(path.join(REPO, 'coqui/ref/pantallas/seeds/curso.json'), 'utf8').replace(/\n/g, '');
const REPASO = JSON.parse(fs.readFileSync(path.join(REPO, 'historia/datos/repaso.json'), 'utf8'));
const FIRST_LINE = JSON.parse(fs.readFileSync(path.join(REPO, 'historia/cuentos/la-lluvia.json'), 'utf8')).clips.esta_casa.text;

const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json', '.png': 'image/png', '.wasm': 'application/wasm', '.otf': 'font/otf', '.ttf': 'font/ttf',
  '.mp3': 'audio/mpeg', '.frag': 'text/plain', '.svg': 'image/svg+xml', '.css': 'text/css',
};

// ---- the server: /field-notes/app/ is the build, the rest of /field-notes/ the repository -------------------------
const served = []; // { url, status }
const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  let status = 404;
  let body = 'not found';
  let type = 'text/plain';
  const p = decodeURIComponent(url.pathname);
  let root = null, rel = null;
  if (p.startsWith('/field-notes/app/')) { root = BUILD; rel = p.slice('/field-notes/app/'.length); }
  else if (p.startsWith('/field-notes/')) { root = REPO; rel = p.slice('/field-notes/'.length); }
  if (root !== null) {
    if (rel === '' || rel.endsWith('/')) rel += 'index.html';
    const file = path.resolve(root, rel);
    if (file.startsWith(root + path.sep) && fs.existsSync(file) && fs.statSync(file).isFile()) {
      status = 200;
      body = fs.readFileSync(file);
      type = TYPES[path.extname(file)] || 'application/octet-stream';
    }
  }
  served.push({ url: url.pathname + url.search, status });
  // GitHub Pages answers with max-age=600; the old pages' cache rules are what the app asks for
  res.writeHead(status, { 'content-type': type, 'cache-control': 'max-age=600' });
  res.end(body);
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const ORIGIN = `http://127.0.0.1:${server.address().port}`;
const APP = `${ORIGIN}/field-notes/app/`;

// ---- results ------------------------------------------------------------------------------------------------------
let failed = 0;
const results = [];
const check = (ok, what, detail = '') => {
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${what}${detail ? `  (${detail})` : ''}`);
  results.push({ ok, what, detail });
  if (!ok) failed++;
};
const left = []; // every attempt to leave the site: { phone, state, url, hablarOpenCard }
const EL = /^https:\/\/cdn\.jsdelivr\.net\/npm\/@elevenlabs\//;

const PHONES = {
  android: {
    viewport: { width: 412, height: 915 }, deviceScaleFactor: 2.625, isMobile: true, hasTouch: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
  },
  iphone: {
    viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true,
    userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1',
  },
};

const browser = await chromium.launch({
  args: ['--autoplay-policy=no-user-gesture-required'],
  proxy: { server: 'http://127.0.0.1:9', bypass: '127.0.0.1' },
});

// A page, watched: console problems, page errors, the requests that leave (aborted and listed).
async function openPage(phone, state, { seed = false } = {}) {
  const context = await browser.newContext(PHONES[phone]);
  if (seed) {
    await context.addInitScript(({ origin, progress }) => {
      if (window === window.top && location.origin === origin && !localStorage.getItem('coqui.palabras.v1')) {
        localStorage.setItem('coqui.palabras.v1', progress);
      }
    }, { origin: ORIGIN, progress: SEED });
  }
  const page = await context.newPage();
  const w = { console: [], errors: [], outside: [] };
  await blockExternalRequests(context, ORIGIN, (url) => {
    const request = { phone, state, url, hablarOpenCard: state === 'seed' && tabOf(page) === '/tab/speak' };
    w.outside.push(request);
    left.push(request);
  });
  page.on('console', (m) => {
    if (m.type() === 'error' || (m.type() === 'warning' && !/GL Driver Message/.test(m.text()))) w.console.push(`${m.type()}: ${m.text()}`);
  });
  page.on('pageerror', (e) => w.errors.push(String(e)));
  return { context, page, w };
}

async function startApp(page, address = APP) {
  await page.goto(address, { waitUntil: 'load' });
  await page.waitForSelector('flt-glass-pane', { state: 'attached', timeout: 60000 });
  await enableSemantics(page);
}
async function shot(page, name) {
  await page.waitForTimeout(600);
  await page.screenshot({ path: path.join(OUT, `${name}.png`) });
}
const tabOf = (page) => new URL(page.url()).hash.replace(/^#/, '');
const waitForRoute = (page, route) =>
  page.waitForFunction((hash) => location.hash === hash, `#${route}`, { timeout: 15000 });
const partTabs = (ns) => ns.some((n) => n.role === 'tablist' && n.text === 'Tabs');
// Whether the picture area is drawn (not one flat colour): from a screenshot of a region.
async function drawn(page, clip) {
  const png = await page.screenshot({ clip });
  return png.length > 3000; // a flat region compresses to a few hundred bytes
}

async function run(phone, state) {
  const seed = state === 'seed';
  const { context, page, w } = await openPage(phone, state, { seed });
  const openFirstPart = watchTownStartup(context);
  const tag = `${phone}-${state}`;
  const step = async (what, f) => {
    try { await f(); check(true, `${tag}: ${what}`); } catch (e) { check(false, `${tag}: ${what}`, String(e.message || e).slice(0, 900)); }
  };
  await step(`a bare address opens the Town ${seed ? 'without the welcome' : 'with the welcome over it'}`, async () => {
    await startApp(page);
    if (seed) await townReady(page);
    else await waitForWelcome(page);
  });
  if (!seed) {
    await step('completing the welcome reveals the Town', async () => {
      await shot(page, `${tag}-01-welcome`);
      await finishWelcome(page, () => shot(page, `${tag}-02-welcome-3`));
    });
  }

  const vp = PHONES[phone].viewport;
  await shot(page, `${tag}-03-town`);
  for (const [label, route, name, sure] of [
    ['Biblioteca', '/tab/library', 'library', /^\+ Add your own$/],
    ['Palabras', '/tab/words', 'words', /^\+ Add a word or goal$/],
    ['Hablar', '/tab/speak', 'speak', seed ? /^Place$/ : /opens when you finish La casa\./],
    ['Yo', '/tab/me', 'me', /^How Coquí works$/],
  ]) {
    const openPart = async () => {
      const tab = (await waitForTown(page)).find((n) => n.text === label);
      if (!tab) throw new Error(`no ${label} in the Noche bottom tab bar`);
      await page.mouse.click(tab.x, tab.y);
    };
    if (name === 'library') {
      await step('zero historia requests before opening the first Town part', async () => {
        const tab = (await waitForTown(page)).find((n) => n.text === label);
        if (!tab) throw new Error(`no ${label} in the Noche bottom tab bar`);
        await openFirstPart(page, tab);
      });
    }
    await step(`the Town’s ${label} tab opens #${route}`, async () => {
      if (name !== 'library') await openPart();
      await waitForRoute(page, route);
      await waitFor(page, has(sure), `${label}’s own words`, 15000);
      await waitFor(page, (ns) => {
        try {
          nocheTabBar(ns, vp.width, vp.height, label);
          return true;
        } catch {
          return false;
        }
      }, `Noche bottom tab bar with ${label} selected`, 15000);
      await shot(page, `${tag}-04-tab-${name}`);
    });
    if (name === 'library') {
      await step('Videos opens from Biblioteca', async () => {
        const findOpenVideos = (ns) => ns.find(
          (n) => n.role === 'button' && /^Open videos/.test(n.text) && n.y > 0 && n.y + n.h / 2 < vp.height - 108,
        );
        let openVideos = findOpenVideos(await nodes(page));
        for (let drags = 0; !openVideos && drags < 12; drags++) {
          await page.mouse.move(vp.width / 2, Math.round(vp.height * 0.65));
          await page.mouse.down();
          await page.mouse.move(vp.width / 2, Math.round(vp.height * 0.25), { steps: 10 });
          await page.mouse.up();
          await page.waitForTimeout(250);
          openVideos = findOpenVideos(await nodes(page));
        }
        if (!openVideos) throw new Error('Open videos button never became visible above the tab bar on Biblioteca');
        await page.mouse.click(openVideos.x, openVideos.y);
        await waitForRoute(page, '/videos');
        await waitFor(page, has(/^Suggested for your level$/), 'Videos’s own words', 15000);
        await shot(page, `${tag}-04-tab-videos`);
        await page.goBack();
        await waitForRoute(page, '/tab/library');
        await waitFor(page, has(/^\+ Add your own$/), 'Biblioteca after returning from Videos', 15000);
      });
      await step('the centre Pueblo tab returns from Biblioteca to the Town', async () => {
        const ns = await waitFor(page, (items) => {
          try {
            nocheTabBar(items, vp.width, vp.height, 'Biblioteca');
            return true;
          } catch {
            return false;
          }
        }, 'the Noche bottom tab bar on Biblioteca', 15000);
        const pueblo = nocheTabBar(ns, vp.width, vp.height, 'Biblioteca').find((n) => n.text === 'Pueblo');
        await page.mouse.click(pueblo.x, pueblo.y);
        await townReady(page);
      });
    }
    if (name === 'words') {
      if (seed) {
        let repasoFrom = 0; // the requests from the moment Repaso is opened
        await step('Repaso opens from Palabras, at its start', async () => {
          repasoFrom = served.length;
          const startReview = (await nodes(page)).find((n) => n.role === 'button' && n.text === 'Start review');
          if (!startReview) throw new Error('no Start review button on seeded Palabras');
          await page.mouse.click(startReview.x, startReview.y);
          await waitForRoute(page, '/repaso');
          await waitFor(page, has(/^Start$/), 'Repaso\'s start disc', 30000);
          if (partTabs(await nodes(page))) throw new Error('the tab bar is there on Repaso');
          await shot(page, `${tag}-05-repaso-start`);
        });
        await step('Repaso: Start, and one item of the games (page 15) is played: an Ear answer is written; a "Touch the word you heard" item has asked for its words\' clips', async () => {
          const earAnswers = () => page.evaluate(() => {
            const db = JSON.parse(localStorage.getItem('coqui.es.palabras.v1') || '{}');
            return Object.values(db.palabras || {}).reduce((n, r) => n + ((r.ear && r.ear.n) || 0), 0);
          });
          const line = /^Listen\. Touch the (word you heard|picture that fits)\.$/;
          // the options under the line: ¿Cuál?'s two pictures, or ¿Qué oyes?'s three word tiles
          const optionsOf = (ns, game, words) => (words
            ? ns.filter((n) => n.role === 'button' && n.y > game.y + 10 && n.y < vp.height - 120 && !/^(Hear the word|Close|Sound|Hear it again|Next)$/.test(n.text) && !line.test(n.text))
            : ns.filter((n) => /^Picture \d$/.test(n.text)));
          // The clips of the three words said alone were asked for when Repaso opened (w_*.mp3 for the words that have no clip
          // in a story), the item's own three words' clips among them, and each tile has its speaker.
          const wordClipsAsked = async (ns, game) => {
            const asked = served.slice(repasoFrom).filter((x) => x.status === 200 && /^\/field-notes\/historia\/audio\/[^/?]+\.mp3(\?|$)/.test(x.url)).map((x) => x.url.split('?')[0].split('/').pop().replace(/\.mp3$/, ''));
            const solas = asked.filter((id) => /^w_/.test(id));
            if (!solas.length) throw new Error('no request for a w_*.mp3 under /field-notes/historia/audio/ since Repaso opened; asked: ' + [...new Set(asked)].slice(0, 12).join(', '));
            const tiles = optionsOf(ns, game, true).map((n) => n.text);
            if (tiles.length !== 3) throw new Error(`the item has ${tiles.length} word tiles (${tiles.join(' | ')}), not 3`);
            const clipOf = (w) => { const r = REPASO.palabras.find((x) => x.w === w); if (!r || !r.solo) throw new Error(`repaso.json has no clip of the word alone for "${w}"`); return r.solo; };
            const missing = tiles.map(clipOf).filter((id) => !asked.includes(id));
            if (missing.length) throw new Error(`the clips of the item's words were not asked for: ${missing.join(', ')} (tiles ${tiles.join(' | ')})`);
            const speakers = ns.filter((n) => n.text === 'Hear the word').length;
            if (speakers !== 3) throw new Error(`${speakers} speakers on the three tiles, not 3`);
            check(true, `${tag}: a "Touch the word you heard" item is shown: ${solas.length} clips w_*.mp3 asked for (e.g. ${solas[0]}.mp3), and the clips of its three words (${tiles.map(clipOf).join(', ')}), each tile with its speaker`);
          };
          // Touches the item's options in turn until an Ear answer is written (a touch before the sentence ends does not
          // count; after a wrong one only the right one is taken).
          const answer = async (game, words, before) => {
            const t0 = Date.now();
            let after = before;
            while (after === before) {
              if (Date.now() - t0 > 40000) throw new Error('no answer was written in 40 s');
              const opts = optionsOf(await nodes(page), game, words);
              if (!opts.length) throw new Error(`no option under the line; on screen: ${JSON.stringify((await nodes(page)).map((n) => n.text)).slice(0, 400)}`);
              for (const o of opts) {
                await page.mouse.click(o.x, o.y);
                await page.waitForTimeout(700);
                after = await earAnswers();
                if (after !== before) break;
              }
            }
            if (after !== before + 1) throw new Error(`ear answers went from ${before} to ${after}`);
            return after;
          };
          let ear = await earAnswers();
          const first = ear;
          await tapText(page, /^Start$/);
          let hearChecked = false;
          for (let item = 1; item <= 6; item++) {
            const ns0 = await waitFor(page, has(line), `item ${item}'s line (the first six items are asked: ¿Cuál? and ¿Qué oyes? take turns for three, then a play game)`, 30000);
            const game = ns0.find((n) => says(n, line));
            const words = game.text.includes('word');
            await page.waitForTimeout(800);
            const ns = await nodes(page);
            if (item === 1) await shot(page, `${tag}-05b-repaso-${words ? 'que-oyes' : 'cual'}`);
            if (words && !hearChecked) {
              await wordClipsAsked(ns, game);
              hearChecked = true;
              if (item > 1) await shot(page, `${tag}-05b-repaso-que-oyes-item-${item}`);
            }
            ear = await answer(game, words, ear);
            if (item === 1) {
              await page.waitForTimeout(1500);
              await shot(page, `${tag}-05c-repaso-answered`);
            }
            if (hearChecked) break;
            // not the game: on to the next item (a wrong touch leaves the right one to be touched; Next shows then)
            for (let k = 0; k < 20 && !has(/^Next$/)(await nodes(page)); k++) {
              const opts = optionsOf(await nodes(page), game, words);
              if (opts.length) await page.mouse.click(opts[k % opts.length].x, opts[k % opts.length].y);
              await page.waitForTimeout(500);
            }
            await tapText(page, /^Next$/);
          }
          if (!hearChecked) throw new Error('no "Touch the word you heard" item among the first six items of the session');
          if (ear <= first) throw new Error('no Ear answer was written');
          await page.goBack();
          await waitForRoute(page, '/tab/words');
          await waitFor(page, has(/^\+ Add a word or goal$/), 'Palabras after returning from Repaso', 15000);
        });
      } else {
        await step('empty Palabras shows Nothing to review yet without Start review', async () => {
          const ns = await waitFor(page, has(/^Nothing to review yet$/), 'Nothing to review yet on Palabras', 15000);
          if (ns.some((n) => n.role === 'button' && n.text === 'Start review')) {
            throw new Error('Start review button is shown on empty Palabras');
          }
        });
      }
    }
    await step(`browser Back from ${label} returns to the Town`, async () => {
      if (name === 'library') {
        await openPart();
        await waitForRoute(page, route);
      }
      await page.goBack();
      await townReady(page);
    });
  }

  await step('#/tab/map lands on #/town', async () => {
    await page.goto('about:blank');
    await startApp(page, `${APP}#/tab/map`);
    await townReady(page);
  });
  if (!seed) {
    await step('story 1 opens by its address and reaches its first spoken line', async () => {
      const before = served.length;
      await page.evaluate(() => { location.hash = '/cuento/la-lluvia'; });
      await waitForRoute(page, '/cuento/la-lluvia');
      await waitFor(page, has(/^Start story$/), 'the start disc', 30000);
      const ns = await nodes(page);
      if (partTabs(ns)) throw new Error('the tab bar is there on the story');
      await shot(page, `${tag}-05-story-start`);
      await tapText(page, /^Start story$/);
      await waitFor(page, has(new RegExp(FIRST_LINE.replace(/[.?]/g, '\\$&'))), 'the first line\'s caption', 30000);
      await shot(page, `${tag}-06-story-first-line`);
      if (!(await drawn(page, { x: 0, y: 80, width: vp.width, height: Math.round(vp.width * 216 / 196) - 40 }))) throw new Error('the picture is not drawn');
      const audio = served.slice(before).filter((s) => s.status === 200 && s.url.startsWith('/field-notes/historia/audio/') && /\.mp3\?v=/.test(s.url));
      if (!audio.length) throw new Error('no clip was asked for from /field-notes/historia/audio/');
      check(true, `${tag}: clips asked for from /field-notes/historia/audio/ (${audio.length}, e.g. ${audio[0].url})`);
    });
    await step('the browser\'s back from the story returns to the Town', async () => {
      await page.goBack();
      await townReady(page);
    });
    await step('the story\'s X returns to the Town, by the browser\'s own back', async () => {
      const len = await page.evaluate(() => history.length);
      await page.evaluate(() => { location.hash = '/cuento/la-lluvia'; });
      await waitForRoute(page, '/cuento/la-lluvia');
      await waitFor(page, has(/^Close story$/), 'the X', 30000);
      await tapText(page, /^Close story$/);
      await townReady(page);
      const after = await page.evaluate(() => history.length);
      if (after !== len) throw new Error(`history.length was ${len}, is ${after}`);
    });
  }
  for (const [hash, name, sure] of [
    ['/libro/hasta-manana', 'book', /^Hasta mañana$/i],
    ['/repaso', 'repaso', seed ? /^Start$/ : /^Nothing to review yet$/],
    ['/nivel', 'level-check', /^Start$/],
  ]) {
    await step(`#${hash} renders (${name})`, async () => {
      await page.evaluate((h) => { location.hash = h; }, hash);
      await waitForRoute(page, hash);
      await waitFor(page, has(sure), name, 30000);
      await page.waitForTimeout(1000);
      const ns = await nodes(page);
      if (partTabs(ns) && name !== 'book') throw new Error('the tab bar is there on a lesson');
      await shot(page, `${tag}-07-${name}`);
    });
  }
  await step('reloading on a lesson\'s address reopens it', async () => {
    await page.reload({ waitUntil: 'load' });
    await page.waitForSelector('flt-glass-pane', { state: 'attached', timeout: 60000 });
    await enableSemantics(page);
    await waitFor(page, has(/^Start$/), 'the level check after the reload', 60000);
    if (tabOf(page) !== '/nivel') throw new Error(`the address is ${page.url()}`);
    if (partTabs(await nodes(page))) throw new Error('the tab bar is there');
  });
  await step('an unknown address opens the Town', async () => {
    await page.evaluate(() => { location.hash = '/no-es-nada'; });
    await townReady(page);
  });
  await step('the voice test’s address (#/prueba-voz) renders the voice test', async () => {
    await page.evaluate(() => { location.hash = '/prueba-voz'; });
    await waitForRoute(page, '/prueba-voz');
    await waitFor(page, has(/^Tap the mic and say each Spanish line\.$/), 'the voice test');
    await shot(page, `${tag}-08-prueba-voz`);
  });
  // the ElevenLabs library's address is not let out from this machine: each aborted load prints one "Failed to load resource"
  const aborted = w.outside.filter(({ url, hablarOpenCard }) => hablarOpenCard && EL.test(url)).length;
  const own = w.console.filter((m, i) => !(m === 'error: Failed to load resource: net::ERR_FAILED' && w.console.slice(0, i + 1).filter((x) => x === m).length <= aborted));
  check(own.length === 0 && w.errors.length === 0, `${tag}: no console error and no page error${aborted ? ` (but the ${aborted} "Failed to load resource" of the aborted library loads)` : ''}`, [...own, ...w.errors].join(' | ').slice(0, 1500));
  const bad = w.outside.filter(({ url, hablarOpenCard }) => !(hablarOpenCard && EL.test(url)));
  check(bad.length === 0, `${tag}: every request stays local except the blocked ElevenLabs library on seeded Hablar`, [...new Set(w.outside.map(({ url }) => url))].join(', '));
  await context.close();
}

for (const phone of Object.keys(PHONES)) {
  if (ONLY && ONLY !== phone) continue;
  for (const state of ['empty', 'seed']) await run(phone, state);
}

await browser.close();
server.close();
console.log('\nrequests that left the site (aborted):');
for (const l of left) console.log(`  ${l.phone}-${l.state}: ${l.url}${l.hablarOpenCard ? ' (seeded Hablar)' : ''}`);
if (!left.length) console.log('  none');
fs.writeFileSync(path.join(OUT, 'report.json'), JSON.stringify({ results, left, notFound: served.filter((s) => s.status !== 200) }, null, 2));
console.log(`\n${failed ? `${failed} check(s) FAILED` : 'all checks passed'}; screenshots and report.json in ${OUT}`);
process.exit(failed ? 1 : 0);
