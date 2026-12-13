// Makes the expected values of the differential tests, from the OLD code.
//
//   cd coqui/packages/features/feature_review && node tool/diff/make_fixture.mjs
//
// Writes test/fixtures/:
//   course.json            the course data the sessions run on, copied from historia/ (the review pairs of every
//                          cual-*.json in CURSO.cual's order, their clip lines, the places,
//                          the fixed lines, and each story's focus_words)
//
// The files are the same byte for byte on every run (a seeded generator, virtual time, nothing from the clock).
// Where the old code cannot be run outside the page, the Dart test says so ("by reading"): see the tests.

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import { HISTORIA, layoutProbe } from './old_harness.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.resolve(here, '..', '..', 'test', 'fixtures');
fs.mkdirSync(out, { recursive: true });
const read = (p) => fs.readFileSync(path.join(HISTORIA, p), 'utf8');

// ---------------------------------------------------------------- the course
const cursoCtx = vm.createContext({});
vm.runInContext(read('curso.js') + ';this.CURSO=CURSO', cursoCtx);
const CURSO = JSON.parse(JSON.stringify(cursoCtx.CURSO));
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
      // Skip stories without a source file.
    }
  }
const course = {
  from: 'historia/curso.js, historia/cuentos/cual-*.json, historia/datos/fijos.json, historia/cuentos/<story>.json (focus_words)',
  places: CURSO.lugares,
  pairs,
  clips,
  fixed: JSON.parse(read('datos/fijos.json')).clips,
  stories,
};
fs.writeFileSync(path.join(out, 'course.json'), JSON.stringify(course) + '\n');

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
]);
fs.writeFileSync(path.join(out, 'layout.json'), JSON.stringify({ node: process.version, cases: layout }) + '\n');
