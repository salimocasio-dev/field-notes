#!/usr/bin/env node
'use strict';
/* Story #379: a small picture for every story (128 x 96) and a hero for every place (256 x 192), drawn with the course's own pixel engine,
   the way content/word_assets/draw.js draws the word pictures.
   node content/story_thumbs/draw.js          writes every picture, the index and the contact sheet
   node content/story_thumbs/draw.js --check  writes nothing; exits 1 if anything on disk differs or the course and the recipes disagree
   Run from the repo root. No npm packages. No network. Inputs: the three engine files, content/word_assets/recipes.js, the recipe files in
   content/story_thumbs/recipes, and the two course files. No scene set, sheet, book picture or recorded run is read. */
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { png, putText, textWidth } = require('../word_assets/draw.js');

const ROOT = process.cwd();
const ENGINE = ['pp-engine.js', 'mapa.js', 'set-kit.js'].map(f => path.join(ROOT, 'docs/proyecto/pixel', f));
const RECIPE_DIR = path.join(ROOT, 'content/story_thumbs/recipes');
const WORD_RECIPES = path.join(ROOT, 'content/word_assets/recipes.js');
const THUMB_DIR = path.join(ROOT, 'historia/libros/story_thumbs');
const HERO_DIR = path.join(ROOT, 'historia/libros/place_heroes');
const INDEX = path.join(THUMB_DIR, 'index.json');
const SHEET = path.join(ROOT, 'content/story_thumbs/contact-sheet.png');
const CURSO = path.join(ROOT, 'historia/datos/curso.json');
const PREVIA = path.join(ROOT, 'coqui/app/assets/previa/curso.json');
const SIZES = { thumb: { w: 128, h: 96, maxW: 122, maxH: 88 }, hero: { w: 256, h: 192, maxW: 228, maxH: 172 } };

/* ---------- the course: what the pictures are checked against ---------- */
function loadCourse(problems) {
  const lugares = JSON.parse(fs.readFileSync(CURSO, 'utf8')).lugares, previa = JSON.parse(fs.readFileSync(PREVIA, 'utf8')).lugares;
  return lugares.map(l => {
    const cuentos = l.cuentos || previa[l.id];
    if (!cuentos) { problems.push(`place ${l.id} has no story list`); return { id: l.id, cuentos: [] }; }
    return { id: l.id, cuentos };
  });
}

/* ---------- one drawing: the engine files and the recipes in a fresh vm context ---------- */
const compile = f => new vm.Script(fs.readFileSync(f, 'utf8'), { filename: f });
let scripts = null;
function loadScripts() {
  const order = ['kit.js', 'casa.js', 'parque.js', 'cocina.js', 'colmado.js', 'calle.js', 'plaza.js', 'playa.js', 'fonda.js', 'casa2.js', 'fuerte.js'];
  const extra = fs.readdirSync(RECIPE_DIR).filter(f => f.endsWith('.js') && !order.includes(f));
  scripts = [...ENGINE, WORD_RECIPES, ...order.concat(extra).filter(f => fs.existsSync(path.join(RECIPE_DIR, f))).map(f => path.join(RECIPE_DIR, f))].map(compile);
}
function seedOf(slug) { let h = 2166136261; for (const c of slug) h = Math.imul(h ^ c.charCodeAt(0), 16777619); return h >>> 0; }
function makeCtx(id, size, s, originX, originY, data) {
  if (!scripts) loadScripts();
  const noop = () => {};
  const g2d = { createImageData: (w, h) => ({ data, width: w, height: h }), putImageData: noop, drawImage: noop, fillRect: noop, clearRect: noop };
  const canvas = { width: 0, height: 0, style: {}, getContext: () => g2d, addEventListener: noop };
  const win = { PP_SCENE: { w: size.w, h: size.h, s, originX, originY, shadowX: 0.55, shadowY: -0.1 }, devicePixelRatio: 1, addEventListener: noop };
  const ctx = vm.createContext({
    window: win, document: { getElementById: () => canvas, addEventListener: noop },
    matchMedia: () => ({ matches: false }), innerWidth: size.w, innerHeight: size.h, requestAnimationFrame: noop, addEventListener: noop,
  });
  vm.runInContext(`(function(){let a=${seedOf(id)}|0;Math.random=function(){a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);` +
    't=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}})()', ctx);
  for (const sc of scripts) sc.runInContext(ctx);
  return ctx;
}
function drawOnce(id, size, s, ox, oy) {
  const data = new Uint8ClampedArray(size.w * size.h * 4);
  const ctx = makeCtx(id, size, s, ox, oy, data);
  const bg = JSON.parse(vm.runInContext(`__T.render(${JSON.stringify(id)})`, ctx));
  return { data, bg };
}
function bounds(data, size, bg) {
  let x0 = size.w, y0 = size.h, x1 = -1, y1 = -1;
  for (let y = 0; y < size.h; y++) for (let x = 0; x < size.w; x++) {
    const i = (y * size.w + x) * 4;
    if (data[i] === bg[0] && data[i + 1] === bg[1] && data[i + 2] === bg[2]) continue;
    if (x < x0) x0 = x;
    if (x > x1) x1 = x;
    if (y < y0) y0 = y;
    if (y > y1) y1 = y;
  }
  if (x1 < 0) throw new Error('nothing drawn');
  return { x0, y0, x1: x1 + 1, y1: y1 + 1 };
}
// frame the picture: a cheap small draw to measure, then scale and centre, measure again, correct once more if needed
function drawFramed(id, kind) {
  const size = SIZES[kind], cx = size.w / 2, cy = size.h / 2;
  let s = 5, ox = 0, oy = 0, r = drawOnce(id, size, s, ox, oy), b = bounds(r.data, size, r.bg);
  for (let pass = 0; pass < 4; pass++) {
    const f = Math.min(size.maxW / (b.x1 - b.x0), size.maxH / (b.y1 - b.y0));
    const bx = (b.x0 + b.x1) / 2, by = (b.y0 + b.y1) / 2;
    const nox = -(bx - (cx + ox)) * f, noy = -(by - (cy + oy)) * f;
    const ns = Math.round(s * f * 1000) / 1000, nx = Math.round(nox * 1000) / 1000, ny = Math.round(noy * 1000) / 1000;
    const fits = pass > 0 && Math.abs(f - 1) < .02 && Math.abs(bx - cx) < 1.5 && Math.abs(by - cy) < 1.5;
    if (fits) break;
    s = ns; ox = nx; oy = ny;
    r = drawOnce(id, size, s, ox, oy); b = bounds(r.data, size, r.bg);
  }
  if (b.x0 < 2 || b.y0 < 2 || b.x1 > size.w - 2 || b.y1 > size.h - 2) throw new Error(`${id}: cut off at the edge ${JSON.stringify(b)}`);
  if (kind === 'hero' && (b.x0 < size.w * .04 || b.x1 > size.w * .96 || b.y0 < size.h * .04 || b.y1 > size.h * .96)) throw new Error(`${id}: less than a 4% margin ${JSON.stringify(b)}`);
  return { data: r.data, bg: r.bg, b };
}

/* ---------- the contact sheet: per place a header, then the hero at 1x and the stories at 2x, 6 columns ---------- */
function contactSheet(places, BG) {
  const COLS = 6, CELL = 256, CH = 192, GAP = 12, LABEL = 28, HEAD = 56, MARGIN = 16, INK = [58, 48, 44];
  const layout = [];
  let y = MARGIN;
  for (const p of places) {
    layout.push({ head: p.id, y }); y += HEAD;
    p.cells.forEach((c, n) => layout.push({ c, x: MARGIN + (n % COLS) * (CELL + GAP), y: y + Math.floor(n / COLS) * (CH + LABEL + GAP) }));
    y += Math.ceil(p.cells.length / COLS) * (CH + LABEL + GAP);
  }
  const W = MARGIN * 2 + COLS * CELL + (COLS - 1) * GAP, H = y + MARGIN - GAP;
  const buf = new Uint8ClampedArray(W * H * 4);
  for (let i = 0; i < W * H; i++) { buf[i * 4] = BG[0]; buf[i * 4 + 1] = BG[1]; buf[i * 4 + 2] = BG[2]; buf[i * 4 + 3] = 255; }
  for (const L of layout) {
    if (L.head) { putText(buf, W, MARGIN, L.y + 8, L.head, 5, INK); continue; }
    const { data, w, h, label } = L.c, z = w === 256 ? 1 : 2;
    for (let py = 0; py < h; py++) for (let px = 0; px < w; px++) {
      const s = (py * w + px) * 4;
      for (let dy = 0; dy < z; dy++) for (let dx = 0; dx < z; dx++) {
        const o = ((L.y + py * z + dy) * W + L.x + px * z + dx) * 4;
        buf[o] = data[s]; buf[o + 1] = data[s + 1]; buf[o + 2] = data[s + 2]; buf[o + 3] = 255;
      }
    }
    putText(buf, W, L.x + Math.floor((CELL - textWidth(label, 2)) / 2), L.y + CH + 8, label, 2, INK);
  }
  return png(W, H, buf);
}

/* ---------- main ---------- */
function build(problems) {
  const course = loadCourse(problems);
  const info = JSON.parse(vm.runInContext('__T.info()', makeCtx('info', SIZES.thumb, 5, 0, 0, new Uint8ClampedArray(128 * 96 * 4))));
  const texts = new Map(info.texts.map(([id, place, text]) => [id, { place, text }]));
  const known = new Set(), pictures = new Map(), cellsByPlace = [], lugares = [];
  const placeIds = course.map(p => p.id);
  if (JSON.stringify(info.places.map(p => p.id)) !== JSON.stringify(placeIds)) problems.push(`recipes cover places ${info.places.map(p => p.id).join(' ')}, the course has ${placeIds.join(' ')}`);
  for (const p of course) {
    const rec = info.places.find(q => q.id === p.id);
    if (!rec) { problems.push(`place ${p.id} has no recipe file`); continue; }
    for (const id of p.cuentos) if (!texts.has(id) || texts.get(id).place !== p.id) problems.push(`story ${id} has no recipe in place ${p.id}`);
    for (const id of rec.stories) if (!p.cuentos.includes(id)) problems.push(`recipe ${id} names no story of place ${p.id}`);
    known.add('hero-' + p.id); p.cuentos.forEach(id => known.add(id));
  }
  if (problems.length) return null;
  for (const p of course) {
    const cells = [], hero = drawFramed('hero-' + p.id, 'hero');
    pictures.set(path.join(HERO_DIR, p.id + '.png'), png(256, 192, hero.data));
    cells.push({ data: hero.data, w: 256, h: 192, label: 'hero' });
    const cuentos = [];
    for (const id of p.cuentos) {
      const r = drawFramed(id, 'thumb');
      pictures.set(path.join(THUMB_DIR, id + '.png'), png(128, 96, r.data));
      cells.push({ data: r.data, w: 128, h: 96, label: id });
      cuentos.push({ id, img: `story_thumbs/${id}.png`, muestra: texts.get(id).text });
    }
    cellsByPlace.push({ id: p.id, cells });
    lugares.push({ id: p.id, hero: `place_heroes/${p.id}.png`, muestra: texts.get('hero-' + p.id).text, cuentos });
  }
  const index = JSON.stringify({ v: 1, lugares }, null, 2) + '\n';
  return { pictures, index, sheet: contactSheet(cellsByPlace, [234, 227, 211]), course };
}
const distinctColours = rgba => { const set = new Set(); for (let i = 0; i < rgba.length; i += 4) set.add(rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2]); return set.size; };

function main() {
  const check = process.argv.includes('--check');
  const problems = [], b = build(problems);
  if (!b) { for (const p of problems) console.error('PROBLEM: ' + p); process.exit(1); }
  const files = new Map([[INDEX, Buffer.from(b.index, 'utf8')], [SHEET, b.sheet]]);
  for (const [f, buf] of b.pictures) files.set(f, buf);
  if (check) {
    let bad = 0;
    for (const [f, buf] of files) if (!fs.existsSync(f) || !fs.readFileSync(f).equals(buf)) { console.error('DIFFERS: ' + path.relative(ROOT, f)); bad++; }
    for (const dir of [THUMB_DIR, HERO_DIR]) if (fs.existsSync(dir)) for (const f of fs.readdirSync(dir)) {
      if (!files.has(path.join(dir, f))) { console.error('EXTRA: ' + path.relative(ROOT, path.join(dir, f))); bad++; }
    }
    const seen = new Map();
    for (const [f, buf] of b.pictures) {
      const px = require('node:zlib').inflateSync(Buffer.concat(pngIdat(buf)));
      const rgba = new Uint8Array(px.length); // filter 0 rows: drop the first byte of each row
      const w = buf.readUInt32BE(16), h = buf.readUInt32BE(20);
      for (let y = 0; y < h; y++) px.copy(rgba, y * w * 4, y * (w * 4 + 1) + 1, (y + 1) * (w * 4 + 1));
      const n = distinctColours(rgba);
      if (n < 12) { console.error(`BLANK: ${path.relative(ROOT, f)} uses ${n} colours`); bad++; }
      const key = buf.toString('base64');
      if (seen.has(key)) { console.error(`IDENTICAL: ${path.relative(ROOT, f)} and ${seen.get(key)}`); bad++; } else seen.set(key, path.relative(ROOT, f));
    }
    const idx = JSON.parse(b.index).lugares;
    if (idx.length !== b.course.length || idx.some((l, i) => l.id !== b.course[i].id || l.cuentos.length !== b.course[i].cuentos.length || l.cuentos.some((c, k) => c.id !== b.course[i].cuentos[k]))) { console.error('DIFFERS: index does not match the course'); bad++; }
    console.log(`check: ${bad ? bad + ' problem(s)' : 'ok'} (${b.pictures.size} pictures)`);
    process.exit(bad ? 1 : 0);
  }
  for (const dir of [THUMB_DIR, HERO_DIR]) {
    fs.mkdirSync(dir, { recursive: true });
    for (const f of fs.readdirSync(dir)) if (!files.has(path.join(dir, f))) fs.unlinkSync(path.join(dir, f));
  }
  let bytes = 0;
  for (const [f, buf] of files) { fs.writeFileSync(f, buf); if (f !== SHEET && f.endsWith('.png')) bytes += buf.length; }
  console.log(`wrote ${b.pictures.size} pictures (${bytes} bytes), the index and the contact sheet`);
}
function pngIdat(buf) {
  const out = [];
  for (let p = 8; p < buf.length;) { const len = buf.readUInt32BE(p), type = buf.toString('latin1', p + 4, p + 8); if (type === 'IDAT') out.push(buf.subarray(p + 8, p + 8 + len)); p += 12 + len; }
  return out;
}

module.exports = { drawFramed, drawOnce, build, SIZES };
if (require.main === module) main();
