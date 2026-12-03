// Makes the expected values of the differential tests, from the OLD code.
//
//   cd coqui/packages/features/feature_review && node tool/diff/make_fixture.mjs
//
// Writes test/fixtures/:
//   course.json            the course data the sessions run on, copied from historia/ (the review pairs of every
//                          cual-*.json in CURSO.cual's order, their clip lines, the level-check items NV, the places,
//                          the fixed lines, and each story's focus_words)
//   level_sessions.json    each scenario with what nivel.js did
//
// The files are the same byte for byte on every run (a seeded generator, virtual time, nothing from the clock).
// Where the old code cannot be run outside the page, the Dart test says so ("by reading"): see the tests.

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import { HISTORIA, layoutProbe, mulberry32, newOldPage } from './old_harness.mjs';
import { runLevel } from './runs.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.resolve(here, '..', '..', 'test', 'fixtures');
fs.mkdirSync(out, { recursive: true });
const read = (p) => fs.readFileSync(path.join(HISTORIA, p), 'utf8');

// ---------------------------------------------------------------- the course
const cursoCtx = vm.createContext({});
vm.runInContext(read('curso.js') + ';this.CURSO=CURSO', cursoCtx);
const CURSO = JSON.parse(JSON.stringify(cursoCtx.CURSO));
// NV is read from the old page itself (nivel.js, loaded in the harness)
const probe = await newOldPage({ seed: 1, now: 0, store: null, nivel: true });
const NV = JSON.parse(JSON.stringify(probe.get('NV')));
if (JSON.stringify(NV) !== JSON.stringify(JSON.parse(read('datos/nivel.json')))) throw new Error('datos/nivel.json is not NV');

const files = [];
const clips = {};
const pairs = [];
for (const f of CURSO.cual) {
  const j = JSON.parse(read(`cuentos/${f}.json`));
  files.push({ file: f, scene: j.scene });
  Object.assign(clips, j.clips);
  for (const it of j.items) pairs.push({ scene: j.scene, item: it });
}
const stories = {};
for (const l of CURSO.lugares)
  for (const id of l.cuentos || []) {
    try {
      stories[id] = { focus_words: JSON.parse(read(`cuentos/${id}.json`)).focus_words || [] };
    } catch (e) {
      // a story with no file: the old page skips it (nivel.js: try/catch around the fetch)
    }
  }
const course = {
  from: 'historia/curso.js, historia/cuentos/cual-*.json, historia/nivel.js (NV), historia/datos/fijos.json, historia/cuentos/<story>.json (focus_words)',
  places: CURSO.lugares,
  pairs,
  clips,
  levelItems: NV,
  fixed: JSON.parse(read('datos/fijos.json')).clips,
  stories,
};
fs.writeFileSync(path.join(out, 'course.json'), JSON.stringify(course) + '\n');

// ---------------------------------------------------------------- stores
const NOW = 1795104000000; // 19 Nov 2026 16:00 UTC, the old pictures' own fixed clock
const baseStore = () => ({ palabras: {}, dias: {}, cuentos: {}, ajustes: { min: 30, todo: 0, bienvenida: 0, habla: 1 }, minutos: 0, v: 1 });
// ---------------------------------------------------------------- level check scenarios
const L = (name, seed, script, more = {}) => ({ name, seed, now: NOW, store: baseStore(), script, ...more });
const levelScenarios = [];
levelScenarios.push(L('all right: 16 items', 1, { plan: '' }));
levelScenarios.push(L('all right (another seed)', 2, { plan: '' }));
levelScenarios.push(L('all wrong: it stops after three misses in a row', 3, { plan: 'w'.repeat(20) }));
levelScenarios.push(L('all wrong (another seed)', 4, { plan: 'w'.repeat(20) }));
levelScenarios.push(L('right, wrong, right, wrong ...: it has gone up and down enough', 5, { plan: 'rw'.repeat(10) }));
levelScenarios.push(L('wrong, right, wrong, right ...', 6, { plan: 'wr'.repeat(10) }));
for (const k of [1, 2, 4, 6, 11, 20, 32]) levelScenarios.push(L(`right on the items of stories up to ${k}, wrong after`, 10 + k, { storyUpTo: k }));
levelScenarios.push(L('every item, all right (todo=1)', 7, { plan: '' }, { query: { todo: '1' } }));
levelScenarios.push(L('every item, right up to story 11 (todo=1)', 8, { storyUpTo: 11 }, { query: { todo: '1' } }));
levelScenarios.push(L('touches before the sentence ends are ignored', 9, { plan: 'rrwrrrwr', early: true }));
levelScenarios.push(L('a touch after 10 s: the sentence has played again (9 s)', 12, { plan: 'rrrwrrr', d: [10011, 1013, 19007] }));
levelScenarios.push(L('all right, no clip ready', 13, { plan: '' }, { clips: 'silent' }));
levelScenarios.push(L('wrong at first, then right (nothing skipped)', 14, { plan: 'wwrrrrrrrrrrrrrr' }));
levelScenarios.push(L('right at the very top: the last two items right ends it', 15, { storyUpTo: 99 }));
function randomPlan(seed, n) {
  const r = mulberry32(seed);
  let s = '';
  for (let i = 0; i < n; i++) s += r() < 0.65 ? 'r' : 'w';
  return s;
}
for (const seed of [401, 402, 403, 404, 405, 406, 407, 408]) levelScenarios.push(L(`random learner ${seed}`, seed, { plan: randomPlan(seed, 20), d: [701, 1303, 2807] }));

const levels = [];
for (const sc of levelScenarios) {
  const res = await runLevel(sc);
  levels.push({ scenario: sc, expected: res });
  const fin = res.result.fin;
  process.stderr.write(`level: ${sc.name}: ${res.result.hecho.length} items, S0=${fin ? fin.S0 : '-'}, ${res.draws} draws\n`);
}
fs.writeFileSync(path.join(out, 'level_sessions.json'), JSON.stringify({ node: process.version, sessions: levels }) + '\n');

// ---------------------------------------------------------------- the layout arithmetic
const phones = [
  { w: 412, h: 915, dpr: 2.625, top: 0, bottom: 0, left: 0, right: 0 }, // the Android reference phone
  { w: 390, h: 844, dpr: 3, top: 0, bottom: 0, left: 0, right: 0 }, // the iPhone reference, no safe area
  { w: 390, h: 844, dpr: 3, top: 47, bottom: 34, left: 0, right: 0 }, // the same with its notch and home bar
  { w: 360, h: 640, dpr: 3, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 360, h: 800, dpr: 2.75, top: 24, bottom: 0, left: 0, right: 0 },
  { w: 393, h: 852, dpr: 3, top: 59, bottom: 34, left: 0, right: 0 },
  { w: 375, h: 667, dpr: 2, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 414, h: 896, dpr: 2, top: 44, bottom: 34, left: 0, right: 0 },
  { w: 320, h: 568, dpr: 2, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 430, h: 932, dpr: 3, top: 59, bottom: 34, left: 0, right: 0 },
  { w: 412, h: 915, dpr: 1, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 800, h: 1280, dpr: 1.5, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 844, h: 390, dpr: 3, top: 0, bottom: 21, left: 47, right: 47 }, // on its side
  { w: 915, h: 412, dpr: 2.625, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 667, h: 375, dpr: 2, top: 0, bottom: 0, left: 0, right: 0 },
  { w: 740, h: 360, dpr: 3, top: 0, bottom: 0, left: 0, right: 0 },
];
const layout = await layoutProbe(phones, [
  { cols: 1, rows: 2, pw: 196, ph: 104 },
  { cols: 2, rows: 2, pw: 96, ph: 106 },
]);
fs.writeFileSync(path.join(out, 'layout.json'), JSON.stringify({ node: process.version, cases: layout }) + '\n');

// ---------------------------------------------------------------- nivelFrontera on its own
{
  const probe2 = await newOldPage({ seed: 1, now: 0, store: null, nivel: true });
  const r = mulberry32(777);
  const logs = [];
  const tops = Math.max(...NV.map((q) => q.s));
  for (let n = 0; n < 400; n++) {
    const len = 1 + Math.floor(r() * 16);
    const h = [];
    for (let k = 0; k < len; k++) {
      const s = 1 + Math.floor(r() * (n % 3 === 0 ? 6 : tops));
      h.push({ i: k, w: 'x', s, ok: r() < (n % 4 === 0 ? 0.9 : 0.6), ms: 1000 });
    }
    logs.push(h);
  }
  // the edges: exactly three right of four (0.75), and just under
  const mk = (oks, ss) => oks.map((ok, k) => ({ i: k, w: 'x', s: ss[k], ok, ms: 1 }));
  logs.push(mk([false, true, true, true], [1, 2, 3, 4]));
  logs.push(mk([true, true, true, false], [1, 2, 3, 3]));
  logs.push(mk([false, false, true, true, true, true, true, true, true], [1, 1, 2, 3, 4, 5, 6, 7, 8]));
  logs.push(mk([true, false, true, true, true, true, true, true], [1, 2, 3, 4, 5, 6, 7, 8]));
  logs.push([]);
  const cases = logs.map((h) => {
    probe2.ctx.__h = h;
    return { h, S0: probe2.get('Nivel.frontera(__h)') };
  });
  fs.writeFileSync(path.join(out, 'frontier.json'), JSON.stringify({ node: process.version, cases }) + '\n');
}
