#!/usr/bin/env node
'use strict';
/* Story #378: one picture for every concrete Repaso word, drawn with the course's own pixel engine.
   node content/word_assets/draw.js          writes the pictures, the index and the contact sheet
   node content/word_assets/draw.js --check  writes nothing; exits 1 if anything on disk differs
   Run from the repo root. No npm packages. No network. The engine files are read, never changed;
   no scene set is loaded: the pictures come from the engine's primitives (recipes.js) alone. */
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const zlib = require('node:zlib');

const ROOT = process.cwd();
const ENGINE = ['pp-engine.js', 'mapa.js', 'set-kit.js'].map(f => path.join(ROOT, 'docs/proyecto/pixel', f));
const RECIPES = path.join(ROOT, 'content/word_assets/recipes.js');
const OUT_DIR = path.join(ROOT, 'historia/libros/word_assets');
const INDEX = path.join(OUT_DIR, 'index.json');
const SHEET = path.join(ROOT, 'content/word_assets/contact-sheet.png');
const REPASO = path.join(ROOT, 'historia/datos/repaso.json');
const BG = [234, 227, 211];
const SIZE = 128;
const TARGET = 100; // the longer side of a picture (object and its shadow), of 128

/* ---------- the classification (Salim's decision, story #378) ---------- */
const DRAW = ('casa puerta ventana abuela silla vaso jugo agua mamá papá abuelo bebé familia niño niña flor sol ' +
  'parque pájaro perro gato árbol bola pato pez hombre mujer señor señora rojo azul verde amarillo blanco negro uno dos tres ' +
  'mesa plato taza cuchara tenedor cuchillo comida pan cocina arroz habichuelas olla pollo huevo sal leche queso fruta guineo ' +
  'manzana china mantequilla café azúcar bizcocho chocolate piragua').split(' ');
const POSE = ['toca', 'abre', 'cierra', 'se sienta', 'toma', 'juega', 'mira', 'ven', 'vamos', 'camina', 'corre', 'espera', 'tira',
  'coge', 'dame', 'salta', 'nada', 'vuela', 'come', 'bebe', 'duerme', 'pone', 'hace', 'huele', 'busca', 'entra', 'sí', 'no', 'hola',
  'adiós', 'hasta mañana', 'rápido', 'despacio', 'arriba', 'abajo', 'grande', 'pequeña', 'caliente', 'frío', 'lleno', 'vacío',
  'joven', 'viejo', 'cansado', 'contento', 'triste', 'tengo hambre', 'tengo sed', 'hace calor', 'me gusta', 'no me gusta', 'rico',
  'cuidado'];
const NONE = ['hermano', 'hermana', 'amigo', 'tiene', 'quiere', 'quiero', 'quieres', '¿qué quieres?', 'soy', 'eres', 'me llamo',
  'para', 'ahora', 'también', '¿qué es esto?', 'de nada', 'gracias', '¿cómo estás?', 'bien', 'él', 'ella', 'yo', 'tú', 'aquí', 'allá',
  'hay', 'no hay', '¿dónde está?', 'está', 'con', '¿quién?', 'mi', 'tu', 'más', 'otra vez', 'no más', '¿de qué color?', '¿cuál?',
  '¿y tú?', 'por favor', 'otra', 'este', 'esta', 'todo', 'ya', 'listo', 'un poco', 'mucho', 'buen provecho'];
const KIND = new Map();
for (const w of DRAW) KIND.set(w, 'draw');
for (const w of POSE) KIND.set(w, 'pose');
for (const w of NONE) KIND.set(w, 'none');

function slugOf(w) {
  return w.toLowerCase().replace(/[¿?¡!]/g, '')
    .replace(/á/g, 'a').replace(/é/g, 'e').replace(/í/g, 'i').replace(/ó/g, 'o').replace(/ú/g, 'u').replace(/ü/g, 'u').replace(/ñ/g, 'n')
    .replace(/ /g, '-');
}

/* ---------- the words ---------- */
function loadWords(problems) {
  const palabras = JSON.parse(fs.readFileSync(REPASO, 'utf8')).palabras;
  const seen = new Set(), slugs = new Set(), out = [];
  for (const p of palabras) {
    if (seen.has(p.w)) problems.push(`repaso.json lists "${p.w}" twice`);
    seen.add(p.w);
    const kind = KIND.get(p.w);
    if (!kind) { problems.push(`repaso.json word "${p.w}" is not in the classification table`); continue; }
    const slug = slugOf(p.w);
    if (kind === 'draw') {
      if (slugs.has(slug)) problems.push(`slug "${slug}" is not unique`);
      slugs.add(slug);
    }
    out.push({ w: p.w, lugar: p.lugar, kind, slug });
  }
  for (const w of KIND.keys()) if (!seen.has(w)) problems.push(`the table names "${w}", which is not in repaso.json`);
  if (DRAW.length + POSE.length + NONE.length !== KIND.size) problems.push('a word is listed under two kinds');
  return out;
}

/* ---------- one drawing: the engine files in a fresh vm context ---------- */
const read = f => fs.readFileSync(f, 'utf8');
const engineSrc = ENGINE.map(f => [f, read(f)]);
const recipesSrc = () => read(RECIPES);

function seedOf(slug) { let h = 2166136261; for (const c of slug) h = Math.imul(h ^ c.charCodeAt(0), 16777619); return h >>> 0; }

function drawOnce(slug, s, originX, originY) {
  const data = new Uint8ClampedArray(SIZE * SIZE * 4);
  const noop = () => {};
  const g2d = { createImageData: (w, h) => ({ data, width: w, height: h }), putImageData: noop, drawImage: noop, fillRect: noop, clearRect: noop };
  const canvas = { width: 0, height: 0, style: {}, getContext: () => g2d, addEventListener: noop };
  const win = { PP_SCENE: { w: SIZE, h: SIZE, s, originX, originY, shadowX: 0.55, shadowY: -0.1 }, devicePixelRatio: 1, addEventListener: noop };
  const ctx = vm.createContext({
    window: win, document: { getElementById: () => canvas, addEventListener: noop },
    matchMedia: () => ({ matches: false }), innerWidth: SIZE, innerHeight: SIZE, requestAnimationFrame: noop, addEventListener: noop,
  });
  vm.runInContext(`(function(){let a=${seedOf(slug)}|0;Math.random=function(){a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);` +
    't=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}})()', ctx);
  for (const [f, src] of engineSrc) vm.runInContext(src, ctx, { filename: f });
  vm.runInContext(recipesSrc(), ctx, { filename: RECIPES });
  vm.runInContext(`__W.render(${JSON.stringify(slug)}, ${JSON.stringify(BG)})`, ctx);
  return data;
}

function bounds(data) {
  let x0 = SIZE, y0 = SIZE, x1 = -1, y1 = -1;
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    const i = (y * SIZE + x) * 4;
    if (data[i] === BG[0] && data[i + 1] === BG[1] && data[i + 2] === BG[2]) continue;
    if (x < x0) x0 = x;
    if (x > x1) x1 = x;
    if (y < y0) y0 = y;
    if (y > y1) y1 = y;
  }
  if (x1 < 0) throw new Error('nothing drawn');
  return { x0, y0, x1: x1 + 1, y1: y1 + 1 };
}

// frame the picture: draw small, measure, scale and centre, measure again, draw for real
const FIT_LIKE = { uno: 'tres', dos: 'tres' }; // the three counting pictures share one frame, so a cube is the same size in each
const frames = new Map();
function drawWord(slug) {
  const like = FIT_LIKE[slug];
  if (like) {
    if (!frames.has(like)) drawWord(like);
    const fr = frames.get(like), data = drawOnce(slug, fr.s, fr.ox, fr.oy), b = bounds(data);
    if (b.x0 < 1 || b.y0 < 1 || b.x1 > SIZE - 1 || b.y1 > SIZE - 1) throw new Error(`${slug}: cut off at the edge ${JSON.stringify(b)}`);
    return { data, s: fr.s, ox: fr.ox, oy: fr.oy, b };
  }
  let s = 12, ox = 0, oy = 0, data = drawOnce(slug, s, ox, oy);
  for (let pass = 0; pass < 3; pass++) {
    const b = bounds(data), f = TARGET / Math.max(b.x1 - b.x0, b.y1 - b.y0), cx = (b.x0 + b.x1) / 2, cy = (b.y0 + b.y1) / 2;
    const nox = 64 - (cx - (64 + ox)) * f - 64, noy = 64 - (cy - (64 + oy)) * f - 64;
    s = Math.round(s * f * 1000) / 1000; ox = Math.round(nox * 1000) / 1000; oy = Math.round(noy * 1000) / 1000;
    data = drawOnce(slug, s, ox, oy);
  }
  const b = bounds(data);
  if (b.x0 < 1 || b.y0 < 1 || b.x1 > SIZE - 1 || b.y1 > SIZE - 1) throw new Error(`${slug}: cut off at the edge ${JSON.stringify(b)}`);
  frames.set(slug, { s, ox, oy });
  return { data, s, ox, oy, b };
}

/* ---------- PNG by hand: IHDR, IDAT, IEND, filter 0 ---------- */
const CRC = new Uint32Array(256).map((_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ c >>> 1 : c >>> 1; return c >>> 0; });
function crc32(buf) { let c = 0xffffffff; for (const b of buf) c = CRC[(c ^ b) & 255] ^ c >>> 8; return (c ^ 0xffffffff) >>> 0; }
function chunk(type, body) {
  const out = Buffer.alloc(12 + body.length);
  out.writeUInt32BE(body.length, 0); out.write(type, 4, 'latin1'); body.copy(out, 8);
  out.writeUInt32BE(crc32(out.subarray(4, 8 + body.length)), 8 + body.length);
  return out;
}
function png(w, h, rgba) {
  const raw = Buffer.alloc((w * 4 + 1) * h);
  for (let y = 0; y < h; y++) Buffer.from(rgba.buffer, rgba.byteOffset + y * w * 4, w * 4).copy(raw, y * (w * 4 + 1) + 1);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 6;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))]);
}

/* ---------- a small pixel font: 3 x 5, lowercase and the Spanish accents ---------- */
const FONT = {
  a: '010 101 111 101 101', b: '110 101 110 101 110', c: '011 100 100 100 011', d: '110 101 101 101 110', e: '111 100 110 100 111',
  f: '111 100 110 100 100', g: '011 100 101 101 011', h: '101 101 111 101 101', i: '111 010 010 010 111', j: '001 001 001 101 010',
  k: '101 101 110 101 101', l: '100 100 100 100 111', m: '101 111 111 101 101', n: '110 101 101 101 101', o: '010 101 101 101 010',
  p: '110 101 110 100 100', q: '010 101 101 110 011', r: '110 101 110 101 101', s: '011 100 010 001 110', t: '111 010 010 010 010',
  u: '101 101 101 101 111', v: '101 101 101 101 010', w: '101 101 111 111 101', x: '101 101 010 101 101', y: '101 101 010 010 010',
  z: '111 001 010 100 111', '-': '000 000 111 000 000',
  0: '111 101 101 101 111', 1: '010 110 010 010 111', 2: '111 001 111 100 111', 3: '111 001 111 001 111', 4: '101 101 111 001 001',
  5: '111 100 111 001 111', 6: '111 100 111 101 111', 7: '111 001 001 001 001', 8: '111 101 111 101 111', 9: '111 101 111 001 111',
};
const ACCENT = { á: ['a', '001'], é: ['e', '001'], í: ['i', '001'], ó: ['o', '001'], ú: ['u', '001'], ü: ['u', '101'], ñ: ['n', '111'] };
function glyph(ch) {
  if (ch === ' ') return { rows: ['000', '000', '000', '000', '000'], top: null };
  const [base, top] = ACCENT[ch] || [ch, null];
  return { rows: (FONT[base] || '111 101 101 101 111').split(' '), top };
}
const textWidth = (t, sc) => [...t].length * 4 * sc - sc;
function putText(buf, W, x, y, t, sc, rgb) {
  let cx = x;
  for (const ch of t) {
    const { rows, top } = glyph(ch);
    const put = (row, line) => [...line].forEach((v, c) => {
      if (v !== '1') return;
      for (let dy = 0; dy < sc; dy++) for (let dx = 0; dx < sc; dx++) {
        const i = ((y + row * sc + dy) * W + cx + c * sc + dx) * 4;
        buf[i] = rgb[0]; buf[i + 1] = rgb[1]; buf[i + 2] = rgb[2]; buf[i + 3] = 255;
      }
    });
    rows.forEach((line, r) => put(r + 2, line));
    if (top) put(0, top);
    cx += 4 * sc;
  }
}

/* ---------- the contact sheet: 8 columns, each picture at 2x, its word under it, a header per place ---------- */
function contactSheet(items) {
  const COLS = 8, CELL = 256, GAP = 12, LABEL = 36, HEAD = 64, MARGIN = 16;
  const places = [...new Set(items.map(i => i.lugar))];
  const layout = [];
  let y = MARGIN;
  for (const place of places) {
    const mine = items.filter(i => i.lugar === place);
    layout.push({ head: place, y }); y += HEAD;
    mine.forEach((it, n) => layout.push({ it, x: MARGIN + (n % COLS) * (CELL + GAP), y: y + Math.floor(n / COLS) * (CELL + LABEL + GAP) }));
    y += Math.ceil(mine.length / COLS) * (CELL + LABEL + GAP);
  }
  const W = MARGIN * 2 + COLS * CELL + (COLS - 1) * GAP, H = y + MARGIN - GAP;
  const buf = new Uint8ClampedArray(W * H * 4);
  for (let i = 0; i < W * H; i++) { buf[i * 4] = BG[0]; buf[i * 4 + 1] = BG[1]; buf[i * 4 + 2] = BG[2]; buf[i * 4 + 3] = 255; }
  const INK = [58, 48, 44];
  for (const L of layout) {
    if (L.head) { putText(buf, W, MARGIN, L.y + 8, L.head, 5, INK); continue; }
    const d = L.it.data;
    for (let py = 0; py < SIZE; py++) for (let px = 0; px < SIZE; px++) {
      const s = (py * SIZE + px) * 4;
      for (let dy = 0; dy < 2; dy++) for (let dx = 0; dx < 2; dx++) {
        const o = ((L.y + py * 2 + dy) * W + L.x + px * 2 + dx) * 4;
        buf[o] = d[s]; buf[o + 1] = d[s + 1]; buf[o + 2] = d[s + 2]; buf[o + 3] = 255;
      }
    }
    putText(buf, W, L.x + Math.floor((CELL - textWidth(L.it.w, 2)) / 2), L.y + CELL + 8, L.it.w, 2, INK);
  }
  return png(W, H, buf);
}

/* ---------- main ---------- */
function build() {
  const problems = [];
  const words = loadWords(problems);
  if (problems.length) return { problems, words };
  const lines = [], pictures = new Map(), drawn = [];
  for (const w of words) {
    let rest;
    if (w.kind === 'draw') {
      const r = drawWord(w.slug);
      const file = `${w.slug}.png`;
      pictures.set(file, png(SIZE, SIZE, r.data));
      drawn.push({ w: w.w, lugar: w.lugar, data: r.data });
      rest = `"picturable": true, "img": "word_assets/${file}"`;
    } else if (w.kind === 'pose') rest = '"picturable": true, "img": null, "espera": "pose"';
    else rest = '"picturable": false, "img": null';
    lines.push(`  {"w": ${JSON.stringify(w.w)}, "lugar": ${JSON.stringify(w.lugar)}, ${rest}}`);
  }
  const index = `{"v": 1, "palabras": [\n${lines.join(',\n')}\n]}\n`;
  return { problems, words, index, pictures, sheet: contactSheet(drawn) };
}

function main() {
  const check = process.argv.includes('--check');
  const b = build();
  if (b.problems.length) { for (const p of b.problems) console.error('PROBLEM: ' + p); process.exit(1); }
  const files = new Map([[INDEX, Buffer.from(b.index, 'utf8')], [SHEET, b.sheet]]);
  for (const [f, buf] of b.pictures) files.set(path.join(OUT_DIR, f), buf);
  const counts = { draw: 0, pose: 0, none: 0 };
  for (const w of b.words) counts[w.kind]++;
  if (check) {
    let bad = 0;
    for (const [f, buf] of files) {
      if (!fs.existsSync(f) || !fs.readFileSync(f).equals(buf)) { console.error('DIFFERS: ' + path.relative(ROOT, f)); bad++; }
    }
    if (fs.existsSync(OUT_DIR)) for (const f of fs.readdirSync(OUT_DIR)) {
      if (!files.has(path.join(OUT_DIR, f))) { console.error('EXTRA: historia/libros/word_assets/' + f); bad++; }
    }
    const idx = JSON.parse(b.index).palabras, rep = JSON.parse(fs.readFileSync(REPASO, 'utf8')).palabras;
    if (idx.length !== rep.length || idx.some((e, i) => e.w !== rep[i].w || e.lugar !== rep[i].lugar)) { console.error('DIFFERS: index does not match repaso.json'); bad++; }
    console.log(`check: ${bad ? bad + ' problem(s)' : 'ok'} (${counts.draw} draw, ${counts.pose} pose, ${counts.none} none)`);
    process.exit(bad ? 1 : 0);
  }
  fs.mkdirSync(OUT_DIR, { recursive: true });
  for (const f of fs.readdirSync(OUT_DIR)) if (!files.has(path.join(OUT_DIR, f))) fs.unlinkSync(path.join(OUT_DIR, f));
  let bytes = 0;
  for (const [f, buf] of files) { fs.writeFileSync(f, buf); if (f !== SHEET && f.endsWith('.png')) bytes += buf.length; }
  console.log(`wrote ${b.pictures.size} pictures (${bytes} bytes), the index and the contact sheet (${counts.draw} draw, ${counts.pose} pose, ${counts.none} none)`);
}

module.exports = { drawWord, png, slugOf, contactSheet, putText, textWidth };
if (require.main === module) main();
