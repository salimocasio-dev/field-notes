/* Story #378: what each word's picture shows, drawn with the course's pixel engine.
   draw.js loads this after pp-engine.js, mapa.js and set-kit.js, in the same vm context, and calls __W.render(slug, bg).
   Everything is built from the engine's primitives and helpers: sphere, capsule, plot, box, block, drum, turnedBox, figure,
   growTree, castShadow + applyShadows, shadeEdges, rampOf. Nothing here comes from a story's scene set.
   World units as in mapa.js: x and y on the ground (the camera looks from +x +y), z up. Each picture is framed by draw.js. */
(() => {
'use strict';
const PI = Math.PI, TAU = PI * 2;
const sin = Math.sin, cos = Math.cos, hyp = Math.hypot;
const TOCAM = [.612372, .612372, .5];
const RIGHT = [1 / R2, -1 / R2, 0];             // the screen's right, on the ground
const UP = [-.353553, -.353553, .866025];       // the screen's up, in space
// a direction on the ground at a screen angle (0 = to the right, PI/2 = away from the viewer)
const gd = a => [(cos(a) - sin(a)) / R2, (-cos(a) - sin(a)) / R2];

/* ---------- colours: the same array every time, so rampOf keeps one ramp per colour ---------- */
const palette = new Map();
const K = (r, g, b) => { const key = r + ',' + g + ',' + b; let c = palette.get(key); if (!c) { c = [r, g, b]; palette.set(key, c); } return c; };
const WHITE = K(246, 244, 236), INKC = K(40, 34, 38), WOOD = K(168, 112, 64), WOODD = K(116, 76, 46), WOODL = K(206, 154, 92);
const STEEL = K(190, 196, 206), GLASS = K(196, 224, 236), SKIN = K(222, 168, 124), SKIND = K(150, 98, 66), SKINM = K(190, 132, 92);
const RED = K(214, 52, 44), ORANGE = K(240, 140, 36), YELLOW = K(250, 212, 52), GREEN = K(70, 150, 70), BLUE = K(60, 110, 210);
const CREAM = K(250, 240, 214), BROWN = K(122, 78, 44), PINK = K(240, 150, 170), PURPLE = K(130, 84, 168), GREY = K(150, 150, 158);
const lerpK = (a, b, t) => K(Math.round(lerp(a[0], b[0], t)), Math.round(lerp(a[1], b[1], t)), Math.round(lerp(a[2], b[2], t)));

/* ---------- a lit pixel: base 0..4 picks the shade of the colour's ramp, g is the dither ---------- */
function pl(x, y, z, c, base, g = .3) {
  const p = project(x, y, z), ix = p.sx | 0, iy = p.sy | 0;
  if (ix < 0 || iy < 0 || ix >= W || iy >= H) return;
  const i = iy * W + ix;
  if (p.d <= zb[i]) return;
  zb[i] = p.d;
  pix[i] = rampOf(c)[clamp(Math.floor(base + (bayerAt(ix, iy) - .5) * g * 2), 0, 4)];
}
// how lit a surface is by its normal: faces to +y bright, to +x dark, the top brightest (like block())
function nb(nx, ny, nz) {
  const h = hyp(nx, ny);
  let b = h > 1e-6 ? faceBase(nx, ny) : 2.2;
  if (nz >= 0) b += (3.5 - b) * Math.min(1, nz); else b += (.5 - b) * Math.min(1, -nz);
  return b;
}
const SPEC = (() => { const v = [TOCAM[0] * .8 - RIGHT[0] * .45 + UP[0] * .5, TOCAM[1] * .8 - RIGHT[1] * .45 + UP[1] * .5, TOCAM[2] * .8 + UP[2] * .5], l = hyp(...v); return v.map(a => a / l); })();
const SPECC = K(255, 252, 238);

/* ---------- shadows ---------- */
let shadowsOn = true;
function sh(x, y, z, r, s = 1, d = .4) { if (shadowsOn) castShadow(x, y, z, r, s, d); }
function shLine(a, b, r) {
  const n = Math.max(1, Math.ceil(hyp(b[0] - a[0], b[1] - a[1], b[2] - a[2]) / (r * .8)));
  for (let k = 0; k <= n; k++) sh(lerp(a[0], b[0], k / n), lerp(a[1], b[1], k / n), lerp(a[2], b[2], k / n), r, 1, .2);
}

/* ---------- primitives ---------- */
// a surface of revolution: prof is a list of [radius, height] traced so that the outside is on the right of the walk
// (bottom to top up the outside, then in over the top; or from the rim down the inside). colf: a colour, or fn(z, angle, r, seg, lx, ly)
// o: ex (stretch along the local x), rot (turn on the ground), g (dither), spec (white glint, 0..1), shadow (false for none), step
function lathe(cx, cy, prof, colf, o = {}) {
  const ex = o.ex || 1, rot = o.rot || 0, g = o.g == null ? .3 : o.g, st = (o.step || .55) / S;
  const cr = cos(rot), sr = sin(rot), fn = typeof colf === 'function' ? colf : () => colf;
  for (let s = 0; s < prof.length - 1; s++) {
    const [r0, z0] = prof[s], [r1, z1] = prof[s + 1], dr = r1 - r0, dz = z1 - z0, len = hyp(dr, dz);
    if (len < 1e-9) continue;
    const nr = dz / len, nz = -dr / len, n = Math.max(1, Math.ceil(len / st));
    for (let a = 0; a <= n; a++) {
      const t = a / n, r = r0 + dr * t, z = z0 + dz * t, m = Math.max(1, Math.ceil(Math.max(r, 1e-4) * Math.max(ex, 1) * TAU / st));
      for (let k = 0; k < m; k++) {
        const f = k / m * TAU, c = cos(f), sn = sin(f), hl = hyp(c / ex, sn);
        const nx0 = nr * c / ex / hl, ny0 = nr * sn / hl, nx = nx0 * cr - ny0 * sr, ny = nx0 * sr + ny0 * cr;
        if (nx * TOCAM[0] + ny * TOCAM[1] + nz * TOCAM[2] < -.08) continue;
        const lx = r * c * ex, ly = r * sn, col = fn(z, f, r, s, lx, ly);
        if (!col) continue;
        const x = cx + lx * cr - ly * sr, y = cy + lx * sr + ly * cr;
        if (o.spec && nx * SPEC[0] + ny * SPEC[1] + nz * SPEC[2] > 1 - o.spec) pl(x, y, z, SPECC, 3.4, 0);
        else pl(x, y, z, col, nb(nx, ny, nz), g);
      }
    }
  }
  if (o.shadow !== false && shadowsOn) {
    let rmax = 0;
    for (const [r] of prof) rmax = Math.max(rmax, r);
    const zs = prof.map(p => p[1]), zlo = Math.min(...zs), zhi = Math.max(...zs);
    for (let z = zlo; z <= zhi + 1e-9; z += Math.max(.12, rmax * .3)) {
      let r = 0;
      for (let s = 0; s < prof.length - 1; s++) {
        const [r0, z0] = prof[s], [r1, z1] = prof[s + 1];
        if ((z - z0) * (z - z1) <= 0 && z1 !== z0) r = Math.max(r, lerp(r0, r1, (z - z0) / (z1 - z0)));
      }
      const xs = o.ex ? o.ex : 1;
      sh(cx, cy, z, Math.max(r, .12) * Math.max(xs, 1) * .95, 1, .3);
    }
  }
}
const bx = (x0, y0, z0, x1, y1, z1, c, top = c, shadow = true) => {
  block(x0, y0, z0, x1, y1, z1, c, top);
  if (shadow && shadowsOn) for (let x = x0; x <= x1 + 1e-9; x += .28) for (let y = y0; y <= y1 + 1e-9; y += .28) for (let z = z0 + .1; z <= z1 + 1e-9; z += .4) sh(x, y, z, .3, 1, .3);
};
const ball = (x, y, z, r, c, mode = 'solid', shadow = true) => { sphere(x, y, z, r, c, mode); if (shadow) sh(x, y, z, r * .9, 1, .2); };
const cap = (a, b, r0, r1, c, mode = 'solid', shadow = true) => { capsule(a, b, r0, r1, () => c, mode); if (shadow) shLine(a, b, Math.max(r0, r1) * .9); };
// a flat disc in the plane that faces the camera (the sun, a flower's petals)
const screenPt = (cx, cy, cz, u, v) => [cx + RIGHT[0] * u + UP[0] * v, cy + RIGHT[1] * u + UP[1] * v, cz + UP[2] * v];
const dither = (a, b, ix, iy, t) => (bayerAt(ix, iy) < t ? b : a);

/* ---------- a ground tile for the three place pictures ---------- */
function tile(hh, colorFn, thick, sideC) {
  const hx = hh[0] || hh, hy = hh[1] || hh, h = hx; // a number: a square; [hx, hy]: a rectangle (story #379)
  for (let iy = 0; iy < H; iy++) for (let ix = 0; ix < W; ix++) {
    const gp = unproject(ix + .5, iy + .5);
    if (Math.abs(gp.x) > hx || Math.abs(gp.y) > hy) continue;
    const i = iy * W + ix, c = colorFn(gp.x, gp.y, ix, iy, i);
    pix[i] = c; zb[i] = groundZ[i] = (gp.x + gp.y) / R2 * COS;
  }
  for (let a = -hx; a <= hx; a += ST) for (let z = -thick; z <= 0; z += ST) plot(a, hy, z, shade(sideC, 2.4, a, z));
  for (let a = -hy; a <= hy; a += ST) for (let z = -thick; z <= 0; z += ST) plot(hx, a, z, shade(sideC, 1.3, a, z));
}

/* ---------- people: the engine's figure(), with a face and the extras each word needs ---------- */
function FIG(px, py, yaw, pose) {
  const fx = cos(yaw), fy = sin(yaw), sx = -fy, sy = fx, base = pose.z || 0, k = pose.scale || 1;
  const P = (a, b, c) => [px + (fx * a + sx * b) * k, py + (fy * a + sy * b) * k, c * k + base];
  const crouch = pose.crouch || 0, lean = pose.lean || 0, hipZ = 1.28 - crouch * .4, hipA = -crouch * .15;
  const shA = hipA + sin(lean) * .95, shZ = hipZ + cos(lean) * .95;
  return { P, k, fx, fy, sx, sy, F: [fx, fy], L: [sx, sy], head: P(shA + sin(lean) * .32, 0, shZ + .36), shR: P(shA, .36, shZ - .03), shL: P(shA, -.36, shZ - .03), neck: P(shA, 0, shZ + .08), hip: P(hipA, 0, hipZ), x: px, y: py };
}
const FACE_YAW = PI / 4;
function person(x, y, pal, o = {}) {
  const pose = Object.assign({ scale: o.k || 1 }, o.pose || {}), yaw = o.yaw == null ? FACE_YAW : o.yaw;
  let n = 0;
  const skip = o.skip || [];
  const add = (a, b, r0, r1, f) => { n++; if (skip.includes(n)) return; capsule(a, b, r0, r1, f, 'solid'); pendingShadows.push(a, r0, b, r1); };
  const pl2 = Object.assign({ shirt: K(90, 120, 190), stripe: K(90, 120, 190), legs: K(60, 70, 110), skin: SKIN, hair: BROWN }, pal);
  const hand = figure(x, y, yaw, pose, pl2, add);
  const f = FIG(x, y, yaw, pose);
  const k = f.k, eye = o.eyes === false ? null : INKC;
  sphere(f.head[0] + f.F[0] * .035 * k, f.head[1] + f.F[1] * .035 * k, f.head[2] - .02 * k, .235 * k, pl2.skin, 'solid');
  if (eye) for (const s of [-1, 1]) {
    const e = [f.head[0] + f.F[0] * .255 * k + f.L[0] * .09 * k * s, f.head[1] + f.F[1] * .255 * k + f.L[1] * .09 * k * s, f.head[2] + .07 * k];
    sphere(e[0], e[1], e[2], .04 * k, eye, 'solid');
  }
  f.hand = hand; f.pal = pl2;
  return f;
}
// a skirt or dress over the legs, from the figure's waist down
function skirt(f, c, zTop, zBot, rTop, rBot) {
  lathe(f.x, f.y, [[rBot * f.k, zBot * f.k + (f.P(0, 0, 0)[2])], [rTop * f.k, zTop * f.k + f.P(0, 0, 0)[2]]], c, { g: .15, shadow: false });
}
function hair(f, c, parts) { for (const [a, b, z, r] of parts) ball(f.head[0] + f.F[0] * a * f.k + f.L[0] * b * f.k, f.head[1] + f.F[1] * a * f.k + f.L[1] * b * f.k, f.head[2] + z * f.k, r * f.k, c, 'solid', false); }
function glasses(f, c = INKC) {
  const k = f.k;
  for (const s of [-1, 1]) {
    const cx = f.head[0] + f.F[0] * .26 * k + f.L[0] * .09 * k * s, cy = f.head[1] + f.F[1] * .26 * k + f.L[1] * .09 * k * s, cz = f.head[2] + .07 * k;
    for (let t = 0; t < TAU; t += .5) sphere(cx + (RIGHT[0] * cos(t) + UP[0] * sin(t)) * .075 * k, cy + (RIGHT[1] * cos(t) + UP[1] * sin(t)) * .075 * k, cz + UP[2] * sin(t) * .075 * k, .02 * k, c, 'solid');
  }
  cap([f.head[0] + f.F[0] * .26 * k, f.head[1] + f.F[1] * .26 * k, f.head[2] + .07 * k], [f.head[0] + f.F[0] * .26 * k + f.L[0] * .04 * k, f.head[1] + f.F[1] * .26 * k + f.L[1] * .04 * k, f.head[2] + .07 * k], .016 * k, .016 * k, c, 'solid', false);
}

// thin light rims with the skin showing through and around them (no dark block over the face)
function rimGlasses(f, c) {
  const k = f.k;
  for (const s of [-1, 1]) {
    const cx = f.head[0] + f.F[0] * .27 * k + f.L[0] * .1 * k * s, cy = f.head[1] + f.F[1] * .27 * k + f.L[1] * .1 * k * s, cz = f.head[2] + .07 * k;
    for (let t = 0; t < TAU; t += .55) sphere(cx + (RIGHT[0] * cos(t) + UP[0] * sin(t)) * .085 * k, cy + (RIGHT[1] * cos(t) + UP[1] * sin(t)) * .085 * k, cz + UP[2] * sin(t) * .085 * k, .016 * k, c, 'solid');
  }
}
/* ---------- the recipes ---------- */
const RECIPES = {};
let OPTIONS = {};

/* ---------- small helpers for the recipes ---------- */
const mixc = (a, b, t) => lerpK(a, b, clamp(t, 0, 1));
const ringAt = (cx, cy, z, r, n, fn) => { for (let k = 0; k < n; k++) { const f = k / n * TAU; fn(cx + cos(f) * r, cy + sin(f) * r, z, f, k); } };
const along = (o, d, t, z = 0) => [o[0] + d[0] * t, o[1] + d[1] * t, z];
// a plate: bottom, rim, inner dish
const plateProf = R => [[0, 0], [R * .5, 0], [R * .88, R * .1], [R, R * .24], [R * .94, R * .26], [R * .62, R * .11], [0, R * .09]];
const plateCol = (R, band = K(88, 128, 200)) => (z, f, r, seg) => (seg >= 4 && r > R * .72 && r < R * .84 ? band : WHITE);

RECIPES.manzana = () => {
  lathe(0, 0, [[0, .1], [.3, .03], [.65, .08], [.92, .35], [1.0, .75], [.92, 1.15], [.68, 1.45], [.35, 1.52], [.14, 1.36], [0, 1.3]],
    (z, f, r, seg, lx, ly) => {
      const n = noise(f * 1.7 + 3, z * 2.4);
      if (z > 1.3 && r < .5) return K(196, 150, 60);
      return n > .62 ? K(228, 70, 46) : n < .3 ? K(160, 26, 34) : K(204, 38, 40);
    }, { spec: .03 });
  cap([0, 0, 1.28], [.1, .05, 1.85], .06, .05, BROWN);
  leafAt([.1, .05, 1.8], .5, .8, .26, K(76, 160, 64));
};

RECIPES.plato = () => {
  lathe(0, 0, plateProf(1.6), plateCol(1.6), { g: .2, spec: .03 });
};

RECIPES.sol = () => {
  shadowsOn = false; OPTIONS.noShadow = true;
  const c = [0, 0, 3.2];
  for (let k = 0; k < 12; k++) {
    const a = k / 12 * TAU, long = k % 2 ? .62 : .95;
    const p0 = screenPt(c[0], c[1], c[2], cos(a) * 1.28, sin(a) * 1.28), p1 = screenPt(c[0], c[1], c[2], cos(a) * (1.28 + long), sin(a) * (1.28 + long));
    cap(p0, p1, .14, .05, k % 2 ? K(255, 190, 30) : K(255, 150, 30), 'solid', false);
  }
  sphere(c[0], c[1], c[2], 1.2, K(255, 214, 40), 'gloss');
  sphere(c[0] + .05, c[1] + .05, c[2], 1.05, K(255, 226, 70), 'solid');
};

RECIPES.puerta = () => {
  const frame = K(238, 232, 216), wood = K(176, 100, 56), stone = K(184, 180, 170);
  bx(-1.6, -.5, 0, 1.6, .8, .2, stone);
  bx(-1.2, -.2, .2, -.96, .2, 4.2, frame); bx(.96, -.2, .2, 1.2, .2, 4.2, frame); bx(-1.2, -.2, 3.96, 1.2, .2, 4.2, frame);
  bx(-.96, -.1, .2, .96, .12, 3.96, wood, wood);
  const dark = rampOf(wood)[1], light = rampOf(wood)[4], mid = rampOf(wood)[3];
  for (const [a0, a1, z0, z1] of [[-.7, -.08, 2.2, 3.7], [.08, .7, 2.2, 3.7], [-.7, -.08, .5, 1.95], [.08, .7, .5, 1.95]]) {
    paneY(.14, a0, a1, z0, z1, (a, z) => (a < a0 + .06 || z < z0 + .06) ? dark : (a > a1 - .06 || z > z1 - .06) ? light : mid);
  }
  ball(.66, .2, 2.1, .11, K(236, 204, 90), 'gloss');
  ball(.66, .2, 2.1, .02, K(236, 204, 90), 'solid', false);
};

const tumbler = (fill, o = {}) => {
  const outer = [[0, 0], [.46, 0], [.5, .06], [.76, 2.7], [.66, 2.7]], inner = [[.66, 2.7], [.5, .42], [0, .42]];
  const LG = K(214, 238, 250), LD = K(176, 214, 232);
  const ink = fill ? K(255, 170, 40) : null;
  lathe(0, 0, outer.concat(inner.slice(1)), (z, f, r, seg) => {
    if (seg === 3) return WHITE;
    if (seg === 0 || seg === 1) return LG;
    if (seg === 2) return fill && z < fill ? mixc(LG, ink, .9) : LG;
    return fill && z < fill ? mixc(LD, ink, .95) : LD;
  }, { g: .2, spec: .04 });
  if (fill) lathe(0, 0, [[.69, fill], [0, fill]], K(255, 178, 40), { g: .1, shadow: false });
};
RECIPES.vaso = () => tumbler(0);
RECIPES.jugo = () => {
  tumbler(2.2);
  for (let k = 0; k < 6; k++) { const t = k / 5; cap([.1 + t * .0, .0, 2.2 + t * .5], [.1 - .0, .0, 2.2 + (t + .2) * .5], .07, .07, k % 2 ? WHITE : RED, 'solid', false); }
  cap([.1, 0, 2.2], [.1, 0, 3.6], .07, .07, RED, 'solid', false);
  for (let k = 0; k < 4; k++) cap([.1, 0, 2.5 + k * .3], [.1, 0, 2.62 + k * .3], .075, .075, WHITE, 'solid', false);
};
RECIPES.agua = () => {
  const outer = [[0, 0], [.85, 0], [1.0, .1], [1.05, 1.0], [.95, 1.9], [.78, 2.6], [.74, 3.0], [.66, 3.0]];
  const inner = [[.7, 2.6], [.88, 1.9], [.96, 1.0], [.9, .2], [0, .2]];
  const LG = K(212, 236, 250), LD = K(176, 214, 234), WB = K(96, 170, 240);
  const water = 2.5;
  lathe(0, 0, outer.concat(inner), (z, f, r, seg) => {
    if (seg === 6) return WHITE;
    if (seg < 6) return z < water ? mixc(LG, WB, .6) : LG;
    return z < water ? mixc(LD, K(60, 140, 226), .75) : LD;
  }, { g: .2, spec: .04 });
  lathe(0, 0, [[.75, water], [0, water]], K(70, 150, 230), { g: .15, shadow: false });
  const dir = gd(0), tube = K(158, 200, 226);
  let prev = null;
  for (let k = 0; k <= 14; k++) {
    const th = -PI / 2 + PI * k / 14, h = 1.0 + .6 * cos(th), p = [dir[0] * h, dir[1] * h, 1.75 + .75 * sin(th)];
    if (prev) cap(prev, p, .11, .11, tube, 'solid', false);
    prev = p;
  }
};

/* ---------- the kitchen ---------- */
// a vessel: outer wall bottom to rim, the rim, then the inside down to the bottom
const vessel = (outer, thick, inner) => { const r = outer[outer.length - 1]; return outer.concat([[r[0] - thick, r[1]]], inner); };
const dome = (R, h, z0 = 0, n = 10) => { const pts = []; for (let k = 0; k <= n; k++) { const a = k / n * PI / 2; pts.push([R * cos(a), z0 + h * sin(a)]); } return pts; };
const eggProf = (h, w, n = 28) => { const pts = []; for (let k = 0; k <= n; k++) { const t = k / n; pts.push([Math.max(0, w * sin(PI * t) * (1.12 - .3 * t)), h * (1 - cos(PI * t)) / 2]); } return pts; };
const handleArc = (cx, cy, dir, h0, zc, rh, rz, tube, c) => {
  let prev = null;
  for (let k = 0; k <= 14; k++) {
    const th = -PI / 2 + PI * k / 14, h = h0 + rh * cos(th), p = [cx + dir[0] * h, cy + dir[1] * h, zc + rz * sin(th)];
    if (prev) cap(prev, p, tube, tube, c, 'solid', false);
    prev = p;
  }
};
const noisy = (a, b, lx, ly, sc = 9) => (hash(Math.floor(lx * sc), Math.floor(ly * sc)) > .5 ? a : b);

RECIPES.taza = () => {
  const MUG = K(70, 168, 150), IN = K(238, 230, 206);
  lathe(0, 0, vessel([[0, 0], [.6, 0], [.8, 1.4]], .1, [[.68, 1.2], [.55, .35], [0, .3]]), (z, f, r, seg) => (seg === 2 ? K(250, 248, 240) : seg < 2 ? MUG : IN), { g: .2, spec: .05 });
  handleArc(0, 0, gd(0), .78, .75, .46, .44, .1, MUG);
};
RECIPES.café = () => {
  lathe(0, 0, vessel([[0, 0], [.7, 0], [1.4, .2], [1.6, .3]], .08, [[1.45, .26], [.7, .12], [0, .1]]), (z, f, r, seg) => (seg >= 4 && r > .95 && r < 1.15 ? K(88, 128, 200) : WHITE), { g: .2 });
  lathe(0, 0, vessel([[0, .1], [.4, .1], [.55, .2], [.82, 1.35]], .08, [[.68, 1.25], [.5, .9]]), (z, f, r, seg) => (seg === 3 ? WHITE : seg < 3 ? WHITE : K(232, 224, 204)), { g: .2, spec: .04, shadow: false });
  lathe(0, 0, [[.74, 1.2], [0, 1.2]], K(46, 26, 18), { g: .2, spec: .05, shadow: false });
  handleArc(0, 0, gd(0), .78, .78, .42, .4, .09, WHITE);
  for (const [ox, ph] of [[-.25, 0], [0, 1.6], [.25, 3.1]]) {
    for (let k = 0; k < 10; k++) { const t = k / 9; ball(ox + sin(t * 5 + ph) * .14, sin(t * 5 + ph + 1) * .08, 1.6 + t * 1.5, .1 * (1 - t * .3), K(250, 250, 252), 'solid', false); }
  }
};
const cutlery = {
  a: .62,
  spoon() {
    const d = gd(this.a), rot = atan2(d[1], d[0]);
    lathe(0, 0, vessel([[0, .08], [.4, .1], [.58, .26]], .06, [[.5, .22], [.3, .12], [0, .1]]), STEEL, { ex: 1.45, rot, g: .15, spec: .12 });
    cap([d[0] * .8, d[1] * .8, .12], [d[0] * 3.4, d[1] * 3.4, .12], .1, .13, STEEL, 'solid');
  },
  fork() {
    const d = gd(this.a), p = gd(this.a + PI / 2);
    cap([d[0] * .1, d[1] * .1, .12], [d[0] * 3.3, d[1] * 3.3, .12], .1, .13, STEEL, 'solid');
    turnedBox(d[0] * .25, d[1] * .25, .06, .2, .55, .6, atan2(d[1], d[0]), STEEL);
    for (const s of [-.45, -.15, .15, .45]) cap([d[0] * -.2 + p[0] * s, d[1] * -.2 + p[1] * s, .13], [d[0] * -1.35 + p[0] * s, d[1] * -1.35 + p[1] * s, .13], .075, .06, STEEL, 'solid');
  },
  knife() {
    const d = gd(this.a), ang = atan2(d[1], d[0]);
    turnedBox(d[0] * -.1, d[1] * -.1, .05, .17, 1.3, .27, ang, STEEL);
    turnedBox(d[0] * -1.55, d[1] * -1.55, .05, .17, .3, .2, ang, STEEL);
    turnedBox(d[0] * 2.05, d[1] * 2.05, .02, .32, .95, .2, ang, K(86, 52, 34));
    for (const t of [1.6, 2.1, 2.55]) ball(d[0] * t, d[1] * t, .34, .05, STEEL, 'solid', false);
  },
};
const atan2 = Math.atan2;
RECIPES.cuchara = () => cutlery.spoon();
RECIPES.tenedor = () => cutlery.fork();
RECIPES.cuchillo = () => cutlery.knife();

const heap = (cx, cy, z, R, h, col, rough = .5) => lathe(cx, cy, dome(R, h, z), (zz, f, r, seg, lx, ly) => (hash(Math.floor(lx * 14), Math.floor(ly * 14)) > rough ? col[0] : col[1]), { g: .2 });
const BEANR = [K(150, 44, 34), K(112, 30, 26)];
RECIPES.comida = () => {
  lathe(0, 0, plateProf(2.3), plateCol(2.3), { g: .2 });
  const zp = .24;
  heap(-.85, -.2, zp, .85, .6, [K(250, 248, 240), K(232, 228, 214)]);
  heap(.0, -1.0, zp, .75, .38, BEANR);
  for (let k = 0; k < 14; k++) ball(-.1 + hash(k, 3) * .8 - .4, -1.0 + hash(k, 5) * .8 - .4, zp + .3 + hash(k, 7) * .1, .12, BEANR[k % 2], 'rough', false);
  // fried plantain
  for (const [x, y] of [[.8, .55], [1.2, .1], [.55, .15]]) lathe(x, y, [[.36, zp], [.36, zp + .16], [0, zp + .16]], K(244, 190, 60), { g: .2, shadow: false });
  // chicken leg
  cap([-.3, .85, zp + .3], [.5, 1.3, zp + .65], .3, .2, K(196, 112, 46), 'rough');
  cap([.5, 1.3, zp + .65], [.95, 1.55, zp + .85], .12, .1, K(244, 236, 214), 'solid', false);
  ball(1.0, 1.58, zp + .9, .15, K(244, 236, 214), 'solid', false);
  // a little salad
  for (const [x, y, z, r] of [[1.15, -.6, .45, .35], [.85, -.9, .5, .3], [1.3, -.25, .55, .28]]) ball(x, y, z, r, K(88, 170, 70), 'rough');
  ball(1.05, -.62, .75, .2, K(220, 50, 40), 'gloss', false);
};
RECIPES.pan = () => {
  const rot = -.5, CR = K(206, 142, 66), CL = K(238, 192, 116);
  lathe(0, 0, [[.78, 0], [.88, .2], [.8, .6], [.5, .92], [0, 1.02]], (z, f, r, seg, lx, ly) => {
    const u = (lx * .75 + ly) / .95;
    const band = u - Math.floor(u);
    if (z > .5 && band > .35 && band < .62) return CL;
    return z < .25 ? K(160, 100, 48) : CR;
  }, { ex: 2.15, rot, g: .22 });
};
const bowlProf = [[0, 0], [.5, 0], [1.05, .6], [1.4, 1.35]];
RECIPES.arroz = () => {
  const BL = K(236, 240, 246);
  lathe(0, 0, vessel(bowlProf, .1, [[1.28, 1.2], [.5, .25], [0, .2]]), (z, f, r, seg) => (seg < 3 && z > .55 && z < .8 ? K(70, 120, 200) : seg < 3 ? BL : K(224, 230, 238)), { g: .2, spec: .03 });
  heap(0, 0, 1.15, 1.3, .8, [K(252, 250, 244), K(228, 224, 212)], .45);
};
RECIPES.habichuelas = () => {
  const BL = K(196, 104, 66);
  lathe(0, 0, vessel(bowlProf, .1, [[1.28, 1.2], [.5, .25], [0, .2]]), (z, f, r, seg) => (seg < 3 && z > .55 && z < .8 ? K(236, 214, 160) : seg < 3 ? BL : K(166, 84, 52)), { g: .2, spec: .03 });
  lathe(0, 0, [[1.3, 1.05], [0, 1.05]], K(110, 46, 30), { g: .2, shadow: false });
  for (let k = 0; k < 64; k++) {
    const a = hash(k, 1) * TAU, rr = Math.sqrt(hash(k, 2)) * 1.1;
    ball(cos(a) * rr, sin(a) * rr, 1.12 + (1 - rr / 1.2) * .12, .15, BEANR[k % 2], 'rough', false);
  }
};
RECIPES.olla = () => {
  const POT = K(150, 160, 178);
  lathe(0, 0, [[0, 0], [1.35, 0], [1.46, .1], [1.46, 1.95]], (z, f, r, seg) => (z > .15 && z < .3 ? K(60, 70, 90) : POT), { g: .2, spec: .05 });
  lathe(0, 0, [[1.52, 1.95], [1.56, 2.1], [1.3, 2.3], [.75, 2.55], [.45, 2.6], [0, 2.6]], POT, { g: .2, spec: .06 });
  ball(0, 0, 2.85, .24, INKC, 'gloss');
  for (const a of [0, PI]) { const d = gd(a); bx(d[0] * 1.45 - .2, d[1] * 1.45 - .2, 1.4, d[0] * 1.95 + .2, d[1] * 1.95 + .2, 1.62, INKC); }
};
RECIPES.pollo = () => {
  lathe(0, 0, plateProf(2.5), plateCol(2.5, K(196, 120, 60)), { g: .2 });
  const zp = .26, rot = .3, G1 = K(206, 126, 46), G2 = K(150, 84, 36), G3 = K(232, 164, 76);
  lathe(0, 0, [[1.25, zp], [1.4, zp + .4], [1.2, zp + 1.0], [.7, zp + 1.45], [0, zp + 1.6]], (z, f, r, seg, lx, ly) => {
    const n = noise(lx * 3 + 7, ly * 3);
    return n > .66 ? G3 : n < .32 ? G2 : G1;
  }, { ex: 1.3, rot, g: .25 });
  for (const s of [-1, 1]) {
    const f = gd(-PI / 2 + s * .7);
    cap([f[0] * .3, f[1] * .3, zp + .55], [f[0] * 1.5, f[1] * 1.5, zp + .6], .32, .22, G1, 'rough');
    ball(f[0] * 1.5, f[1] * 1.5, zp + .6, .2, G2, 'rough', false);
    cap([f[0] * 1.55, f[1] * 1.55, zp + .6], [f[0] * 1.95, f[1] * 1.95, zp + .62], .1, .1, K(244, 236, 214), 'solid', false);
    ball(f[0] * 2.0, f[1] * 2.0, zp + .62, .15, K(244, 236, 214), 'solid', false);
  }
  for (const [x, y, z, r] of [[-1.55, -.5, .5, .3], [-1.3, -.95, .45, .26], [-1.7, -.15, .46, .24]]) ball(x, y, z, r, K(80, 160, 64), 'rough');
};
RECIPES.huevo = () => {
  lathe(0, 0, eggProf(2.2, 0.82), (z, f, r, seg, lx, ly) => (hash(Math.floor(lx * 18), Math.floor(ly * 18)) > .93 ? K(176, 120, 76) : K(222, 172, 118)), { g: .2, spec: .06 });
};
RECIPES.sal = () => {
  lathe(0, 0, [[0, 0], [.74, 0], [.8, .1], [.78, 1.7], [.7, 1.7]], (z, f, r, seg) => (seg === 3 ? STEEL : z < 1.55 ? K(238, 240, 242) : STEEL), { g: .2, spec: .05 });
  lathe(0, 0, [[.82, 1.65], [.84, 1.78], [.74, 2.05], [.5, 2.2], [0, 2.2]], (z, f, r, seg, lx, ly) => {
    if (seg === 3) {
      for (const [hx, hy] of [[0, 0], [.28, 0], [-.28, 0], [0, .28], [0, -.28], [.2, .2], [-.2, -.2], [.2, -.2], [-.2, .2]]) if (hyp(lx - hx, ly - hy) < .06) return INKC;
    }
    return Math.floor(z * 14) % 2 && z < 1.95 ? K(150, 156, 166) : STEEL;
  }, { g: .2, spec: .08 });
  heap(1.35, .95, 0, .85, .38, [K(252, 252, 250), K(226, 226, 222)], .5);
  for (const [x, y] of [[2.05, .35], [2.3, 1.1], [1.9, 1.75]]) turnedBox(x, y, 0, .12, .09, .09, x * 3, K(252, 252, 250));
};
RECIPES.leche = () => {
  const x1 = .95, y1 = .95, top = 2.5, BL = K(70, 130, 220);
  bx(-x1, -y1, 0, x1, y1, top, WHITE, WHITE);
  paneY(y1 + .01, -x1, x1, .55, 1.85, (a, z) => (hyp(a, z - 1.2) < .5 ? rampOf(WHITE)[3] : rampOf(BL)[2]));
  paneY(y1 + .01, -x1, x1, .0, .12, () => rampOf(BL)[2]);
  for (let b = -y1; b <= y1; b += ST * .8) for (let z = .55; z <= 1.85; z += ST * .8) plot(x1 + .01, b, z, hyp(b, z - 1.2) < .5 ? rampOf(WHITE)[1] : rampOf(BL)[1]);
  for (let y = -y1; y <= y1; y += ST * .7) for (let x = -x1; x <= x1; x += ST * .7) {
    const q = 1 - Math.abs(y) / y1, z = top + .8 * q;
    if (y >= 0) plot(x, y, z, rampOf(WHITE)[3]);
  }
  for (let y = -y1; y <= y1; y += ST * .7) for (let z = top; z <= top + .8 * (1 - Math.abs(y) / y1); z += ST * .7) plot(x1, y, z, rampOf(WHITE)[1]);
  bx(-x1, -.08, top + .8, x1, .08, top + 1.0, WHITE, WHITE, false);
  paneY(.09, -x1, x1, top + .8, top + 1.0, () => rampOf(BL)[3]);
};
function wedge(R, h, a0, a1, face) {
  const st = .5 / S, CH = K(250, 206, 66), RIND = K(232, 160, 44), HOLE = K(188, 128, 28);
  const holes = [[.7, .5, .2], [1.35, .72, .17], [1.7, .38, .24], [2.15, .78, .14], [1.05, .28, .12], [2.2, .35, .1]];
  const dark = (u, v) => holes.some(([hu, hv, hr]) => hyp(u - hu, (v - hv) * 1.0) < hr);
  for (let r = 0; r <= R; r += st) for (let a = a0; a <= a1; a += st / Math.max(r, .2)) {
    const x = cos(a) * r, y = sin(a) * r;
    { const cu = Math.floor(x / .62), cv = Math.floor(y / .62), fu = x / .62 - cu - .5, fv = y / .62 - cv - .5; pl(x, y, h, hash(cu, cv) > .55 && hyp(fu, fv) < .3 && r > .5 ? HOLE : CH, 3.4, .2); }
  }
  for (let a = a0; a <= a1; a += st / R) for (let z = 0; z <= h; z += st) pl(cos(a) * R, sin(a) * R, z, RIND, nb(cos(a), sin(a), 0), .2);
  for (const [a, nx, ny] of [[a0, sin(a0), -cos(a0)], [a1, -sin(a1), cos(a1)]]) {
    for (let r = 0; r <= R; r += st) for (let z = 0; z <= h; z += st) pl(cos(a) * r, sin(a) * r, z, dark(r, z) ? HOLE : CH, nb(nx, ny, 0), .2);
  }
  if (shadowsOn) for (let r = .3; r < R; r += .5) for (let a = a0; a <= a1; a += .3) sh(cos(a) * r, sin(a) * r, .5, .35, 1, .3);
}
RECIPES.queso = () => wedge(2.6, 1.15, -1.75, -.5);
RECIPES.fruta = () => {
  const WD = K(176, 112, 62);
  lathe(0, 0, vessel([[0, 0], [.8, 0], [1.5, .6], [1.9, 1.3]], .12, [[1.74, 1.15], [.9, .4], [0, .35]]), (z, f, r, seg) => (seg === 3 ? WOODL : seg < 3 ? WD : K(140, 88, 50)), { g: .22, spec: .03 });
  ball(.1, -.55, 1.5, .62, K(212, 44, 40), 'gloss'); cap([.1, -.55, 2.05], [.15, -.5, 2.3], .05, .04, BROWN, 'solid', false);
  ball(.8, .55, 1.35, .55, K(240, 140, 34), 'rough');
  for (let k = 0; k < 12; k++) { const a = hash(k, 1) * TAU, rr = hash(k, 2) * .45; ball(-.85 + cos(a) * rr, .35 + sin(a) * rr, 1.28 + hash(k, 3) * .42, .2, K(112, 56, 150), 'gloss', false); }
  let prev = null;
  for (let k = 0; k <= 10; k++) { const t = k / 10 * 2 - 1, p = [-.2 + RIGHT[0] * t * 1.5, -.5 + RIGHT[1] * t * 1.5, 2.05 + .55 * t * t]; if (prev) cap(prev, p, .19, .19, k < 2 || k > 9 ? BROWN : YELLOW, 'solid', false); prev = p; }
  ball(-.3, -1.1, 1.3, .45, K(170, 196, 70), 'gloss');
};
RECIPES.guineo = () => {
  const d = gd(0), pts = [];
  for (let k = 0; k <= 16; k++) { const t = k / 16 * 2 - 1; pts.push([d[0] * t * 1.9, d[1] * t * 1.9, .45 + .9 * t * t]); }
  for (let k = 0; k < 16; k++) {
    const t = k / 16, rad = .36 * (1 - .35 * Math.abs(t * 2 - 1) ** 2), c = k < 1 ? BROWN : k > 14 ? INKC : K(250, 216, 56);
    cap(pts[k], pts[k + 1], rad, .36 * (1 - .35 * Math.abs((k + 1) / 16 * 2 - 1) ** 2), c, 'solid');
  }
  cap(pts[16], [pts[16][0] + d[0] * .05, pts[16][1] + d[1] * .05, pts[16][2] + .15], .12, .1, K(116, 90, 40), 'solid', false);
  ball(pts[0][0], pts[0][1], pts[0][2], .12, INKC, 'solid', false);
};
RECIPES.china = () => {
  ball(-.5, -.5, 1.0, 1.0, K(244, 142, 30), 'rough');
  cap([-.5, -.5, 1.95], [-.45, -.45, 2.15], .06, .05, K(80, 130, 50), 'solid', false);
  leafAt([-.45, -.45, 2.1], .45, .7, .24, K(76, 150, 60));
  const SEG = [K(252, 162, 38), K(255, 190, 70)];
  lathe(1.15, 1.2, [[0, .05], [.4, .1], [.72, .35], [.8, .75], [.64, .75], [0, .75]], (z, f, r, seg, lx, ly) => {
    if (seg < 3) return K(240, 130, 24);
    if (seg === 3) return K(250, 244, 226);
    if (r < .09) return K(250, 244, 226);
    const q = (f / TAU * 10) % 1;
    return q < .1 ? K(250, 244, 226) : SEG[Math.floor(f / TAU * 10) % 2];
  }, { g: .15 });
};
RECIPES.mantequilla = () => {
  lathe(0, 0, plateProf(2.2), (z, f, r, seg) => (seg >= 4 && r > 1.4 ? K(120, 176, 226) : K(206, 228, 246)), { g: .2 });
  const z0 = .22, BU = K(252, 228, 120);
  bx(-.35, -.55, z0, 1.1, .55, z0 + .7, BU, BU);
  bx(-1.15, -.58, z0, -.3, .58, z0 + .72, K(240, 238, 232), K(240, 238, 232));
  paneY(.6, -1.15, -.3, z0 + .15, z0 + .45, () => rampOf(RED)[3]);
  bx(-.1, .85, z0, .45, 1.2, z0 + .22, BU, BU);
};
RECIPES.azúcar = () => {
  const PK = K(238, 160, 180);
  lathe(0, 0, vessel([[0, 0], [.7, 0], [1.35, .5], [1.5, 1.3]], .1, [[1.38, 1.2], [.9, .55], [0, .4]]), (z, f, r, seg) => (seg < 3 && z > .6 && z < .85 ? WHITE : seg === 3 ? WHITE : seg < 3 ? PK : K(222, 130, 156)), { g: .2, spec: .04 });
  lathe(0, 0, [[1.38, 1.12], [0, 1.12]], K(252, 252, 250), { g: .2, shadow: false });
  const cubes = [[-.6, -.2, 1.12, .2], [.0, -.5, 1.12, .6], [.55, .1, 1.12, -.2], [-.2, .35, 1.12, .9], [.1, 0, 1.55, .3], [-.45, -.15, 1.55, .7], [.4, -.35, 1.55, .1], [-.05, -.2, 1.98, .5]];
  for (const [x, y, z, a] of cubes) { turnedBox(x, y, z, z + .42, .21, .21, a, K(252, 252, 250)); sh(x, y, z + .2, .3, 1, .3); }
  for (const [x, y, a] of [[1.9, 1.3, .3], [2.3, .7, .9], [2.0, 2.0, .5]]) turnedBox(x, y, 0, .42, .21, .21, a, K(252, 252, 250));
};
RECIPES.bizcocho = () => {
  const SP = K(236, 190, 100), CRM = K(252, 244, 220), FR = K(240, 130, 160);
  const drip = f => 1.98 - (.16 + .3 * (.5 + .5 * sin(f * 7 + 1)) * (.5 + .5 * sin(f * 3 + 2)));
  lathe(0, 0, [[0, 0], [1.6, 0], [1.6, 2.0], [0, 2.0]], (z, f, r, seg, lx, ly) => {
    if (seg === 2) return hash(Math.floor(lx * 12), Math.floor(ly * 12)) > .93 ? K(255, 230, 90) : FR;
    if (z > drip(f)) return FR;
    if (z > .88 && z < 1.06) return CRM;
    return SP;
  }, { g: .22 });
  for (const [x, y] of [[-.7, -.4], [.4, -.7], [.5, .6]]) { ball(x, y, 2.3, .32, K(206, 30, 50), 'gloss'); cap([x, y, 2.55], [x + .1, y - .05, 2.9], .03, .03, BROWN, 'solid', false); }
};
RECIPES.chocolate = () => {
  const CH = K(104, 58, 34), x0 = -1.7, x1 = 1.7, y0 = -1.1, y1 = 1.1, h = .42;
  bx(x0, y0, 0, x1, y1, h, CH, CH);
  for (let x = x0; x <= x1; x += ST * .6) for (let y = y0; y <= y1; y += ST * .6) {
    if (x < -.55) continue;
    const fx = ((x - x0) / 1.133) % 1, fy = ((y - y0) / 1.1) % 1;
    const e = Math.min(fx, 1 - fx, fy, 1 - fy);
    pl(x, y, h + .004, CH, e < .05 ? .2 : e < .12 ? 2.2 : 3.6, .2);
  }
  bx(x0 - .04, y0 - .04, 0, -.55, y1 + .04, h + .05, RED, RED, false);
  paneY(y1 + .05, x0 - .04, -.55, .1, .3, () => rampOf(K(240, 200, 70))[3]);
  bx(-.62, y0 - .03, .02, -.5, y1 + .03, h + .07, STEEL, STEEL, false);
};
RECIPES.piragua = () => {
  const BLU = K(66, 116, 210), RS = K(214, 30, 62);
  lathe(0, 0, vessel([[0, 0], [.2, 0], [1.1, 2.0]], .1, [[1.0, 1.9], [0, .3]]), (z, f, r, seg) => (seg === 2 ? WHITE : seg === 3 ? WHITE : (Math.floor(f / TAU * 8) % 2 ? BLU : WHITE)), { g: .2 });
  lathe(0, 0, [[1.08, 1.85], [1.12, 2.15], [.95, 2.55], [.55, 2.9], [0, 3.0]], (z, f, r, seg, lx, ly) => {
    const n = noise(lx * 3 + 4, ly * 3 + z * 2);
    if (z > 2.2 + n * .35 || (z > 1.95 && n > .62)) return hash(Math.floor(lx * 16), Math.floor(ly * 16)) > .5 ? RS : K(176, 20, 52);
    return hash(Math.floor(lx * 16), Math.floor(ly * 16)) > .5 ? K(240, 248, 252) : K(212, 230, 244);
  }, { g: .22 });
};
RECIPES.mesa = () => {
  const x1 = 2.2, y1 = 1.5;
  for (const [a, b] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) {
    box(a * (x1 - .2) - .17, b * (y1 - .2) - .17, 0, a * (x1 - .2) + .17, b * (y1 - .2) + .17, 1.95, WOODD, 3);
    for (let z = .2; z < 1.9; z += .5) sh(a * (x1 - .2), b * (y1 - .2), z, .22, 1, .2);
  }
  box(-x1, -y1, 1.95, x1, y1, 2.25, WOODL, 5);
  for (let x = -x1; x <= x1; x += .3) for (let y = -y1; y <= y1; y += .3) sh(x, y, 2.1, .32, 1, .3);
};

/* ---------- flat shapes that face the viewer: leaves, petals, fins ---------- */
function patch(c, ang, len, wid, col, base = 3, g = .2) {
  const st = .5 / S, ca = cos(ang), sa = sin(ang);
  for (let u = -len; u <= len; u += st) for (let v = -wid; v <= wid; v += st) {
    const e = (u / len) ** 2 + (v / wid) ** 2;
    if (e > 1) continue;
    const p = screenPt(c[0], c[1], c[2], u * ca - v * sa, u * sa + v * ca);
    pl(p[0], p[1], p[2], col, Math.abs(v) < st * 1.3 ? base - 1.3 : base - e * .9, g);
  }
}
// a leaf: from a point, pointing at a screen angle
const leafAt = (p, ang, len, wid, col) => patch(screenPt(p[0], p[1], p[2], cos(ang) * len, sin(ang) * len), ang, len, wid, col, 3);
const dotc = (a, b) => a[0] * b[0] + a[1] * b[1];
const vis = d => { const s = [-d[1], d[0]]; return dotc(s, TOCAM) > 0 ? s : [-s[0], -s[1]]; }; // the side of a thing facing the camera

/* ---------- people ---------- */
const SK = { a: SKIN, b: SKINM, c: SKIND };
const GREY_HAIR = K(212, 212, 218), DARKH = K(54, 38, 32), BLK = K(36, 30, 32);
const abuelaAt = (pose, skip) => {
  const f = person(0, 0, { shirt: K(150, 92, 172), stripe: K(142, 84, 164), legs: K(150, 92, 172), skin: SKIN, hair: GREY_HAIR }, { k: .95, eyes: false, pose, skip });
  for (const s of [-1, 1]) ball(f.head[0] + f.F[0] * .27 * f.k + f.L[0] * .1 * f.k * s, f.head[1] + f.F[1] * .27 * f.k + f.L[1] * .1 * f.k * s, f.head[2] + .07 * f.k, .022 * f.k, INKC, 'solid', false);
  skirt(f, K(150, 92, 172), 1.4, .22, .3, .56);
  hair(f, GREY_HAIR, [[-.24, 0, .24, .13]]);
  rimGlasses(f, K(214, 214, 224));
  for (const s of [-1, 1]) ball(f.head[0] + f.F[0] * .2 * f.k + f.L[0] * .12 * f.k * s, f.head[1] + f.F[1] * .2 * f.k + f.L[1] * .12 * f.k * s, f.head[2] - .08 * f.k, .05 * f.k, K(236, 140, 130), 'solid', false);
  return f;
};
RECIPES.abuela = () => { abuelaAt(); };
RECIPES.mamá = () => {
  const f = person(0, 0, { shirt: K(240, 190, 70), stripe: K(236, 180, 60), legs: K(70, 96, 150), skin: SKINM, hair: DARKH }, { k: 1, pose: { armR: .95, armL: .95, stance: .12 } });
  hair(f, DARKH, [[-.2, .17, -.08, .15], [-.2, -.17, -.08, .15], [-.26, 0, -.2, .18], [-.28, .1, -.42, .16], [-.28, -.1, -.42, .16], [-.28, 0, -.62, .14]]);
  // the baby in her arms
  const a = f.P(.62, -.3, 1.72), b = f.P(.62, .3, 1.72);
  cap(a, b, .27, .3, K(252, 232, 150), 'solid');
  cap(f.P(.62, .3, 1.72), f.P(.62, .5, 1.62), .22, .18, K(252, 232, 150), 'solid', false);
  const hd = f.P(.7, -.3, 1.95);
  ball(hd[0], hd[1], hd[2], .22, SKIN, 'solid');
  ball(hd[0] - f.F[0] * .06, hd[1] - f.F[1] * .06, hd[2] + .1, .2, K(120, 80, 50), 'solid', false);
  for (const s of [-1, 1]) ball(hd[0] + f.F[0] * .2 + f.L[0] * .08 * s, hd[1] + f.F[1] * .2 + f.L[1] * .08 * s, hd[2] + .03, .03, INKC, 'solid', false);
};
RECIPES.papá = () => {
  const dad = FIG(0, 0, FACE_YAW, { scale: 1 });
  const H = dad.P(0, .72, 1.3), kidXY = dad.P(0, 1.12, 0);
  const man = person(0, 0, { shirt: K(60, 120, 190), stripe: K(54, 110, 178), legs: K(66, 66, 92), skin: SKINM, hair: DARKH }, { k: 1, skip: [11, 12] });
  const kid = person(kidXY[0], kidXY[1], { shirt: K(240, 200, 60), stripe: K(236, 120, 50), legs: K(70, 100, 160), skin: SKINM, hair: BROWN }, { k: .62, skip: [13, 14] });
  const arm = (S0, E, Hh, c1, c2, r) => { cap(S0, E, r, r * .9, c1, 'solid'); cap(E, Hh, r * .9, r * .8, c2, 'solid'); };
  const ms = man.shR, me = [lerp(ms[0], H[0], .5) + dad.L[0] * .06, lerp(ms[1], H[1], .5) + dad.L[1] * .06, lerp(ms[2], H[2], .5) - .02];
  arm(ms, me, H, man.pal.shirt, man.pal.skin, .12);
  const ks = kid.shL, ke = [lerp(ks[0], H[0], .5) - dad.L[0] * .12, lerp(ks[1], H[1], .5) - dad.L[1] * .12, lerp(ks[2], H[2], .5) - .1];
  arm(ks, ke, H, kid.pal.shirt, kid.pal.skin, .075);
  ball(H[0], H[1], H[2], .1, SKINM, 'solid', false);
};
RECIPES.abuelo = () => {
  const f = person(0, 0, { shirt: K(104, 126, 94), stripe: K(180, 150, 100), legs: K(96, 90, 86), skin: SKIN, hair: GREY_HAIR }, { k: .98, pose: { lean: .12 } });
  glasses(f);
  const h = f.hand;
  cap([h[0] + .02, h[1] + .02, h[2] + .22], [h[0] + .06, h[1] + .06, 0.03], .05, .05, K(110, 70, 40), 'solid');
  cap([h[0] + .02, h[1] + .02, h[2] + .22], [h[0] - .1, h[1] + .1, h[2] + .26], .05, .05, K(110, 70, 40), 'solid', false);
  ball(h[0], h[1], h[2] + .02, .1, SKIN, 'solid', false);
  // white eyebrows and moustache
  cap([f.head[0] + f.F[0] * .22 * f.k + f.L[0] * -.1 * f.k, f.head[1] + f.F[1] * .22 * f.k + f.L[1] * -.1 * f.k, f.head[2] - .07 * f.k], [f.head[0] + f.F[0] * .22 * f.k + f.L[0] * .1 * f.k, f.head[1] + f.F[1] * .22 * f.k + f.L[1] * .1 * f.k, f.head[2] - .07 * f.k], .04 * f.k, .04 * f.k, WHITE, 'solid', false);
};
RECIPES.bebé = () => {
  const BLN = K(250, 240, 214), BLD = K(236, 222, 190), SK1 = SKIN, R = RIGHT, B = gd(PI / 2);
  const n0 = [TOCAM[0] * .5, TOCAM[1] * .5, .85], nl = hyp(...n0), n = n0.map(v => v / nl);
  const hc = [R[0] * -1.75, R[1] * -1.75, .7];
  // a soft pillow, then the swaddled body lying on its back, the head at the left end
  lathe(hc[0], hc[1], [[0, 0], [1.2, 0], [1.1, .22], [0, .3]], K(190, 220, 240), { g: .2 });
  cap([R[0] * -.9, R[1] * -.9, .62], [R[0] * 1.9, R[1] * 1.9, .6], .62, .5, BLN, 'solid');
  ball(R[0] * 1.95, R[1] * 1.95, .6, .5, BLN, 'solid', false);
  cap([R[0] * -.55, R[1] * -.55, .7], [R[0] * -.15, R[1] * -.15, .72], .67, .66, BLD, 'solid', false);
  for (const [t, b] of [[.3, .35], [.9, -.3], [1.4, .3], [.6, -.52], [1.7, -.2]]) ball(R[0] * t + B[0] * b, R[1] * t + B[1] * b, 1.05 - Math.abs(b) * .5, .08, K(244, 160, 170), 'solid', false);
  const at = (a, b, r) => { const v = [n[0] + B[0] * a + R[0] * b, n[1] + B[1] * a + R[1] * b, n[2] + 0], l = hyp(...v); return [hc[0] + v[0] / l * r, hc[1] + v[1] / l * r, hc[2] + n[2] / l * r]; };
  ball(...hc, .62, SK1, 'solid');
  ball(hc[0] - R[0] * .32, hc[1] - R[1] * .32, hc[2] - .1, .45, BLD, 'solid', false);
  for (const sg of [-1, 1]) {
    const e = at(.34 * sg, -.12, .6);
    ball(e[0], e[1], e[2], .06, INKC, 'solid', false);
    const c = at(.62 * sg, .42, .58);
    ball(c[0], c[1], c[2], .1, K(246, 150, 150), 'solid', false);
  }
  const nose = at(0, .12, .62), mouth = at(0, .62, .6);
  ball(nose[0], nose[1], nose[2], .05, K(226, 140, 130), 'solid', false);
  ball(mouth[0], mouth[1], mouth[2], .06, K(214, 90, 100), 'solid', false);
  const tuft = at(0, -.75, .6);
  ball(tuft[0], tuft[1], tuft[2], .12, K(120, 80, 50), 'solid', false);
  for (const sg of [-1, 1]) { const ear = at(1.4 * sg, -.05, .62); ball(ear[0], ear[1], ear[2] - .05, .1, SK1, 'solid', false); }
};
RECIPES.familia = () => {
  const at = t => [RIGHT[0] * t, RIGHT[1] * t];
  const mk = (t, pal, o, extra) => { const [x, y] = at(t); const f = person(x, y, pal, o); if (extra) extra(f); return f; };
  mk(-2.55, { shirt: K(70, 120, 190), stripe: K(64, 110, 178), legs: K(70, 70, 96), skin: SKINM, hair: DARKH }, { k: .95 });
  mk(-1.15, { shirt: K(226, 90, 100), stripe: K(220, 84, 94), legs: K(226, 90, 100), skin: SKIN, hair: K(110, 66, 40) }, { k: .88 }, f => {
    skirt(f, K(226, 90, 100), 1.4, .3, .3, .55);
    hair(f, K(110, 66, 40), [[-.2, .17, -.08, .15], [-.2, -.17, -.08, .15], [-.26, 0, -.2, .18], [-.28, 0, -.42, .16]]);
  });
  mk(.15, { shirt: K(240, 200, 60), stripe: K(236, 120, 50), legs: K(70, 100, 160), skin: SKINM, hair: BROWN }, { k: .58 });
  mk(1.15, { shirt: K(130, 200, 160), stripe: K(130, 200, 160), legs: K(130, 200, 160), skin: SKIN, hair: DARKH }, { k: .54 }, f => {
    skirt(f, K(130, 200, 160), 1.4, .45, .3, .62);
    hair(f, DARKH, [[-.26, 0, .1, .1], [-.36, 0, -.06, .11], [-.4, 0, -.24, .1]]);
    ball(f.head[0] - f.F[0] * .22 * f.k, f.head[1] - f.F[1] * .22 * f.k, f.head[2] + .15 * f.k, .06 * f.k, RED, 'solid', false);
  });
};
RECIPES.niño = () => {
  // a child: a big head on a short body and short legs
  const k = .8, pal = { shirt: K(220, 60, 60), stripe: K(250, 244, 236), legs: K(70, 100, 170), skin: SKINM, hair: BROWN };
  const f = person(0, 0, pal, { k, eyes: false, skip: [1, 2, 3, 4, 5, 6], pose: { z: -.4 * k } });
  for (const b of [.15, -.15]) {
    const hp = f.P(0, b, 1.28), kn = f.P(.05, b, .55);
    const foot = [hp[0], hp[1], .1];
    cap(hp, foot, .17 * k, .13 * k, pal.legs, 'solid');
    ball(foot[0] + f.F[0] * .12, foot[1] + f.F[1] * .12, .1, .15 * k, K(236, 232, 222), 'solid', false);
  }
  const hd = f.head, r = .34, F = f.F, L = f.L;
  ball(hd[0] + F[0] * .03, hd[1] + F[1] * .03, hd[2] + .02, r, SKINM, 'solid');
  ball(hd[0] - F[0] * .05, hd[1] - F[1] * .05, hd[2] + .13, r * .96, BROWN, 'solid', false);
  for (const [a, b, z] of [[.05, .22, .36], [-.05, -.2, .38], [.14, 0, .38], [-.2, 0, .3]]) ball(hd[0] + F[0] * a + L[0] * b, hd[1] + F[1] * a + L[1] * b, hd[2] + z, .11, BROWN, 'solid', false);
  for (const s of [-1, 1]) {
    ball(hd[0] + F[0] * (r + .02) + L[0] * .13 * s, hd[1] + F[1] * (r + .02) + L[1] * .13 * s, hd[2] - .02, .05, INKC, 'solid', false);
    ball(hd[0] + F[0] * (r - .02) + L[0] * .24 * s, hd[1] + F[1] * (r - .02) + L[1] * .24 * s, hd[2] - .12, .06, K(232, 130, 120), 'solid', false);
  }
  ball(hd[0] + F[0] * (r + .0), hd[1] + F[1] * (r + .0), hd[2] - .17, .045, K(200, 80, 80), 'solid', false);
};
RECIPES.niña = () => {
  const f = person(0, 0, { shirt: K(240, 130, 170), stripe: K(240, 130, 170), legs: K(240, 130, 170), skin: SKIN, hair: DARKH }, { k: .85 });
  skirt(f, K(240, 130, 170), 1.42, .4, .3, .68);
  hair(f, DARKH, [[-.27, 0, .14, .12], [-.38, 0, .0, .12], [-.43, 0, -.17, .12], [-.42, 0, -.36, .1], [-.38, 0, -.52, .08]]);
  ball(f.head[0] - f.F[0] * .24 * f.k, f.head[1] - f.F[1] * .24 * f.k, f.head[2] + .18 * f.k, .07 * f.k, RED, 'solid', false);
  ball(f.head[0] + f.F[0] * .2 * f.k, f.head[1] + f.F[1] * .2 * f.k, f.head[2] - .08 * f.k, .03 * f.k, K(210, 90, 100), 'solid', false);
};
RECIPES.hombre = () => {
  person(0, 0, { shirt: K(70, 150, 90), stripe: K(64, 140, 82), legs: K(64, 80, 130), skin: SKINM, hair: BLK }, { k: 1 });
};
RECIPES.mujer = () => {
  const f = person(0, 0, { shirt: K(176, 70, 160), stripe: K(170, 64, 154), legs: K(60, 70, 120), skin: SKIN, hair: DARKH }, { k: .94 });
  skirt(f, K(60, 70, 120), 1.38, .35, .3, .52);
  hair(f, DARKH, [[-.18, .2, -.1, .15], [-.18, -.2, -.1, .15], [-.27, 0, -.25, .2], [-.27, .13, -.5, .15], [-.27, -.13, -.5, .15], [.1, .12, .2, .12], [.1, -.12, .2, .12]]);
  ball(f.head[0] + f.F[0] * .235 * f.k, f.head[1] + f.F[1] * .235 * f.k, f.head[2] - .08 * f.k, .03 * f.k, K(200, 50, 70), 'solid', false);
};
const hat = (f, c, band, crown, brim, wide, lift = .2) => {
  const k = f.k, hx = f.head[0], hy = f.head[1], z0 = f.head[2] + lift * k;
  lathe(hx, hy, [[brim * k, z0], [(brim + .03) * k, z0 + .03 * k], [wide * k, z0 + .06 * k], [crown * k, z0 + .09 * k], [crown * k, z0 + .4 * k], [crown * .8 * k, z0 + .46 * k], [0, z0 + .42 * k]],
    (z, ff, r, seg) => (seg === 3 && z < z0 + .22 * k ? band : c), { g: .2, shadow: false });
};
RECIPES.señor = () => {
  const f = person(0, 0, { shirt: K(70, 74, 96), stripe: K(66, 70, 90), legs: K(80, 82, 96), skin: SKIN, hair: GREY_HAIR }, { k: 1, pose: { lean: .08 } });
  hat(f, K(104, 86, 74), K(180, 56, 50), .27, .4, .44, .17);
  cap(f.P(.31, 0, 2.15), f.P(.31, 0, 1.55), .08, .06, K(200, 50, 50), 'solid', false);
  cap(f.P(.3, 0, 2.2), f.P(.3, 0, 2.12), .12, .1, WHITE, 'solid', false);
  for (const s of [-1, 1]) cap([f.head[0] + f.F[0] * .23 + f.L[0] * .03 * s, f.head[1] + f.F[1] * .23 + f.L[1] * .03 * s, f.head[2] - .08], [f.head[0] + f.F[0] * .21 + f.L[0] * .17 * s, f.head[1] + f.F[1] * .21 + f.L[1] * .17 * s, f.head[2] - .1], .04, .035, GREY_HAIR, 'solid', false);
};
RECIPES.señora = () => {
  const f = person(0, 0, { shirt: K(236, 214, 176), stripe: K(230, 206, 166), legs: K(140, 40, 70), skin: SKIN, hair: GREY_HAIR }, { k: .95 });
  skirt(f, K(140, 40, 70), 1.4, .2, .3, .58);
  hair(f, GREY_HAIR, [[-.05, .2, -.05, .13], [-.05, -.2, -.05, .13], [-.2, 0, -.1, .15]]);
  hat(f, K(150, 90, 190), K(236, 120, 150), .27, .42, .5, .22);
  for (const [a, b] of [[.0, .38], [.1, .44], [.04, .46]]) ball(f.head[0] + f.F[0] * .3 + f.L[0] * .3, f.head[1] + f.F[1] * .3 + f.L[1] * .3, f.head[2] + .25, .1, K(240, 100, 130), 'solid', false);
  ball(f.head[0] + f.F[0] * .235 * f.k, f.head[1] + f.F[1] * .235 * f.k, f.head[2] - .08 * f.k, .03 * f.k, K(200, 40, 60), 'solid', false);
  for (let t = -1.2; t <= 1.2; t += .4) ball(f.neck[0] + f.F[0] * .2 + f.L[0] * sin(t) * .2, f.neck[1] + f.F[1] * .2 + f.L[1] * sin(t) * .2, f.neck[2] - .05 - (1 - cos(t)) * .02, .045, WHITE, 'solid', false);
  const h = f.hand;
  bx(h[0] - .22, h[1] - .12, h[2] - .5, h[0] + .22, h[1] + .12, h[2] - .08, K(120, 60, 40), K(150, 80, 50), false);
  ball(h[0], h[1], h[2] - .3, .04, K(236, 204, 90), 'solid', false);
  cap([h[0] - .12, h[1], h[2] - .08], [h[0] - .1, h[1], h[2]], .03, .03, BLK, 'solid', false);
  sh(h[0], h[1], h[2] - .3, .3);
};

/* ---------- animals ---------- */
const birdAt = (B, BD, BEL, OR) => {
  const d = gd(-.35), s = vis(d);
  const at = (a, z, b = 0) => [d[0] * a + s[0] * b, d[1] * a + s[1] * b, z];
  for (const sg of [-1, 1]) cap(at(0, .75, .15 * sg), at(.05, .06, .15 * sg), .05, .05, OR, 'solid');
  for (const sg of [-1, 1]) cap(at(.05, .06, .15 * sg), at(.4, .06, .15 * sg), .045, .04, OR, 'solid', false);
  cap(at(-.6, 1.25), at(-1.9, .75), .26, .14, BD, 'solid');
  ball(...at(0, 1.35), .85, B, 'solid');
  ball(...at(.35, 1.1), .6, BEL, 'solid', false);
  cap(at(.2, 1.55, .78), at(-.7, 1.2, .72), .3, .2, BD, 'solid', false);
  ball(...at(.8, 2.0), .5, B, 'solid');
  cap(at(1.2, 1.98), at(1.75, 1.85), .15, .03, OR, 'solid', false);
  ball(...at(1.0, 2.15, .38), .08, INKC, 'solid', false);
};
RECIPES.pájaro = () => birdAt(K(70, 130, 212), K(36, 78, 168), K(252, 232, 190), K(240, 150, 40));
RECIPES.perro = () => {
  const d = gd(-.15), s = vis(d), CO = K(190, 124, 66), CD = K(110, 66, 38), CL = K(236, 200, 150);
  const at = (a, z, b = 0) => [d[0] * a + s[0] * b, d[1] * a + s[1] * b, z];
  for (const [a, sg] of [[-.85, -1], [-.85, 1], [.65, -1], [.65, 1]]) { cap(at(a, 1.1, .32 * sg), at(a, .15, .32 * sg), .2, .14, sg < 0 ? CD : CO, 'solid'); ball(...at(a + .08, .12, .32 * sg), .17, CL, 'solid', false); }
  cap(at(-1.0, 1.55), at(.7, 1.6), .6, .55, CO, 'solid');
  ball(...at(.7, 1.45), .5, CL, 'solid', false);
  cap(at(-1.1, 1.8), at(-1.8, 2.6), .2, .12, CO, 'solid');
  cap(at(.75, 1.9), at(1.0, 2.2), .38, .4, CO, 'solid', false);
  ball(...at(1.2, 2.45), .62, CO, 'solid');
  cap(at(1.45, 2.3), at(2.1, 2.2), .34, .28, CL, 'solid');
  ball(...at(2.2, 2.25), .14, BLK, 'gloss', false);
  cap(at(1.0, 2.6, -.42), at(.9, 1.9, -.5), .2, .15, CD, 'solid', false);
  cap(at(1.0, 2.6, .42), at(.9, 1.9, .5), .2, .15, CD, 'solid', false);
  ball(...at(1.65, 2.6, .36), .08, INKC, 'solid', false);
  ball(...at(1.65, 2.6, -.36), .08, INKC, 'solid', false);
  cap(at(.85, 1.95, -.2), at(.9, 1.9, .2), .1, .1, RED, 'solid', false);
  ball(...at(2.0, 1.95), .1, PINK, 'solid', false);
};
RECIPES.gato = () => {
  const F = [cos(FACE_YAW), sin(FACE_YAW)], L = [-F[1], F[0]], CO = K(238, 150, 56), CS = K(176, 92, 34), CW = K(252, 236, 214);
  const at = (a, b, z) => [F[0] * a + L[0] * b, F[1] * a + L[1] * b, z];
  lathe(0, 0, eggProf(2.1, .95), (z, f, r, seg, lx, ly) => (Math.sin(z * 9 + noise(lx, ly) * 3) > .45 ? CS : CO), { g: .22 });
  ball(...at(.5, 0, .9), .5, CW, 'solid', false);
  for (const sg of [-1, 1]) cap(at(.7, .27 * sg, 1.1), at(.85, .27 * sg, .08), .17, .15, CW, 'solid', false);
  let prev = at(-.3, -.55, .25);
  for (let k = 1; k <= 12; k++) { const t = k / 12, p = at(-.3 + sin(t * 2.5) * .9, -.55 - t * .85 + sin(t * 3) * .3, .25 + t * 1.5); cap(prev, p, .15, .13, k % 3 === 0 ? CS : CO, 'solid', false); prev = p; }
  const hd = at(.18, 0, 2.55);
  ball(...hd, .68, CO, 'solid');
  ball(...at(.62, 0, 2.3), .26, CW, 'solid', false);
  for (const sg of [-1, 1]) {
    lathe(hd[0] + L[0] * .42 * sg, hd[1] + L[1] * .42 * sg, [[.28, hd[2] + .45], [0, hd[2] + 1.1]], CO, { g: .2, shadow: false });
    lathe(hd[0] + L[0] * .42 * sg + F[0] * .06, hd[1] + L[1] * .42 * sg + F[1] * .06, [[.15, hd[2] + .5], [0, hd[2] + .95]], K(246, 170, 170), { g: .2, shadow: false });
    ball(hd[0] + F[0] * .6 + L[0] * .26 * sg, hd[1] + F[1] * .6 + L[1] * .26 * sg, hd[2] + .1, .1, K(120, 200, 80), 'gloss', false);
    ball(hd[0] + F[0] * .66 + L[0] * .26 * sg, hd[1] + F[1] * .66 + L[1] * .26 * sg, hd[2] + .1, .05, BLK, 'solid', false);
    for (const dz of [-.04, .06]) cap([hd[0] + F[0] * .62 + L[0] * .32 * sg, hd[1] + F[1] * .62 + L[1] * .32 * sg, hd[2] - .1 + dz], [hd[0] + F[0] * .62 + L[0] * .85 * sg, hd[1] + F[1] * .62 + L[1] * .85 * sg, hd[2] - .1 + dz * 3], .012, .01, BLK, 'solid', false);
  }
  ball(hd[0] + F[0] * .68, hd[1] + F[1] * .68, hd[2] - .05, .07, K(240, 120, 140), 'solid', false);
};
const duckAt = (Y, YD, OR) => {
  const d = gd(-.2), s = vis(d);
  const at = (a, z, b = 0) => [d[0] * a + s[0] * b, d[1] * a + s[1] * b, z];
  for (const sg of [-1, 1]) { cap(at(.1, .6, .3 * sg), at(.15, .08, .3 * sg), .08, .07, OR, 'solid', false); cap(at(.15, .08, .3 * sg), at(.6, .06, .3 * sg), .09, .06, OR, 'solid', false); }
  ball(...at(0, 1.1), .95, Y, 'solid');
  cap(at(-.2, 1.2), at(-1.3, 1.6), .6, .12, Y, 'solid');
  cap(at(.55, 1.5), at(.8, 2.2), .4, .38, Y, 'solid', false);
  ball(...at(.85, 2.45), .58, Y, 'solid');
  cap(at(1.25, 2.35), at(1.95, 2.25), .2, .16, OR, 'solid');
  cap(at(.0, 1.3, .8), at(-.9, 1.3, .6), .35, .15, YD, 'solid', false);
  ball(...at(1.1, 2.62, .42), .09, INKC, 'solid', false);
};
RECIPES.pato = () => duckAt(K(252, 214, 50), K(226, 164, 30), K(244, 128, 30));
RECIPES.pez = () => {
  const d = gd(.25), s = vis(d), OR = K(250, 130, 30), WH = K(250, 248, 240), BK = K(36, 30, 40);
  const at = (a, z, b = 0) => [d[0] * a + s[0] * b, d[1] * a + s[1] * b, z];
  const zc = 1.5;
  for (let k = 0; k <= 16; k++) {
    const t = k / 16 * 2 - 1, r = .12 + .72 * Math.sqrt(Math.max(0, 1 - t * t)), c = (t > -.45 && t < -.28) || (t > .1 && t < .27) ? WH : (t > -.3 && t < -.25) || (t > .27 && t < .32) || (t > .07 && t < .1) || (t > -.5 && t < -.45) ? BK : OR;
    ball(...at(t * 1.5, zc + (1 - Math.abs(t)) * .06), r, c, 'solid');
  }
  const tail = at(-1.45, zc);
  patch(screenPt(tail[0], tail[1], tail[2], -.5, .4), 2.4, .55, .3, OR, 3);
  patch(screenPt(tail[0], tail[1], tail[2], -.5, -.35), -2.4, .55, .3, OR, 3);
  const top = at(-.1, zc + .85);
  patch(screenPt(top[0], top[1], top[2], 0, .22), .0, .75, .3, OR, 3);
  const pf = at(.35, zc - .15, .4);
  patch(screenPt(pf[0], pf[1], pf[2], -.15, -.1), -.5, .32, .17, OR, 3);
  const e = at(1.05, zc + .25, .62);
  ball(...e, .2, WH, 'solid', false);
  ball(e[0] + d[0] * .08 + s[0] * .1, e[1] + d[1] * .08 + s[1] * .1, e[2], .11, BK, 'solid', false);
};
RECIPES.árbol = () => {
  growTree(0, 0, 1, 640, 0);
  for (let z = .2; z < 2.4; z += .5) sh(.2, .05, z, .36, 1, .2);
};
RECIPES.bola = () => {
  const R = 1.35, pts = [], P = [RED, WHITE, BLUE, WHITE, YELLOW, WHITE];
  for (let k = 0; k <= 24; k++) { const a = k / 24 * PI; pts.push([R * sin(a), R - R * cos(a)]); }
  lathe(0, 0, pts, (z, f, r) => (z > 2 * R - .3 || z < .3 ? K(250, 250, 248) : P[Math.floor(f / TAU * 6) % 6]), { g: .2, spec: .04 });
};
RECIPES.flor = () => {
  const POTC = K(206, 104, 60), top = [0, 0, 3.7];
  lathe(0, 0, vessel([[0, 0], [.6, 0], [.82, 1.0]], .0, []).slice(0, 3).concat([[.96, 1.0], [.96, 1.2], [.82, 1.2]]), (z, f, r, seg) => (z > 1.0 ? K(226, 124, 76) : POTC), { g: .2, spec: .03 });
  lathe(0, 0, [[.82, 1.18], [0, 1.18]], K(96, 62, 40), { g: .2, shadow: false });
  let prev = [0, 0, 1.18];
  for (let k = 1; k <= 8; k++) { const t = k / 8, p = [sin(t * 2) * .14, 0, 1.18 + t * 2.5]; cap(prev, p, .08, .07, K(70, 150, 66), 'solid', k === 1); prev = p; }
  leafAt([0, 0, 1.9], .45, .75, .22, K(80, 164, 70)); leafAt([0, 0, 2.5], PI - .45, .75, .22, K(70, 150, 64));
  for (let k = 0; k < 9; k++) { const a = k / 9 * TAU; patch(screenPt(top[0], top[1], top[2], cos(a) * .6, sin(a) * .6), a, .38, .22, k % 2 ? K(240, 90, 140) : K(250, 120, 160), 3); }
  ball(top[0] + TOCAM[0] * .1, top[1] + TOCAM[1] * .1, top[2] + .05, .36, K(250, 200, 50), 'rough');
  sh(0, 0, 2.5, .3);
};
const PAINT_COL = { rojo: K(214, 36, 40), azul: K(40, 90, 214), verde: K(44, 160, 70), amarillo: K(252, 214, 30), blanco: K(252, 252, 250), negro: K(30, 30, 36) };
const paintPot = pc => {
  const CAN = K(178, 184, 196);
  const drip = f => { const d = Math.abs(f - PI / 4); const d2 = Math.abs(f - (PI / 4 + .75)); return (d < .17 && .5 + d * 3 < 1) ? .35 + d * 3.2 : d2 < .1 ? 1.0 + d2 * 3 : 9; };
  lathe(0, 0, [[0, 0], [1.42, 0], [1.5, .1], [1.5, 1.55], [1.62, 1.63], [1.62, 1.72], [1.46, 1.72], [1.4, 1.6], [1.4, 1.4]], (z, f, r, seg) => {
    if (seg >= 3 && seg < 5 && Math.abs(f - PI / 4) < .5) return pc;
    if (seg === 2 && z > drip(f) + 0) return pc;
    if (seg === 2 && (Math.abs(z - .35) < .05 || Math.abs(z - 1.1) < .05)) return K(130, 136, 150);
    return CAN;
  }, { g: .2, spec: .04 });
  lathe(0, 0, [[1.4, 1.4], [0, 1.4]], pc, { g: .15, spec: .07, shadow: false });
  let prev = null;
  for (let k = 0; k <= 16; k++) { const th = k / 16 * PI, p = [RIGHT[0] * cos(th) * 1.58, RIGHT[1] * cos(th) * 1.58, 1.66 + 1.25 * sin(th)]; if (prev) cap(prev, p, .045, .045, K(110, 116, 130), 'solid', false); prev = p; }
};
for (const [w, c] of Object.entries(PAINT_COL)) RECIPES[w] = () => paintPot(c);
const cubes = n => {
  for (let i = 0; i < n; i++) { const t = (i - (n - 1) / 2) * 2.0, x = RIGHT[0] * t, y = RIGHT[1] * t; box(x - .7, y - .7, 0, x + .7, y + .7, 1.4, K(232, 186, 112), 2); for (let z = .2; z < 1.4; z += .5) sh(x, y, z, .62, 1, .2); }
};
RECIPES.uno = () => cubes(1); RECIPES.dos = () => cubes(2); RECIPES.tres = () => cubes(3);

/* ---------- things of the house ---------- */
RECIPES.silla = () => {
  const W1 = WOODL, W2 = K(150, 98, 56);
  for (const [a, b] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) bx(a * .72 - .11, b * .72 - .11, 0, a * .72 + .11, b * .72 + .11, 1.45, W2);
  bx(-.85, -.85, 1.45, .85, .85, 1.65, W1, W1);
  for (const a of [-1, 1]) bx(a * .72 - .11, -.85, 1.65, a * .72 + .11, -.65, 3.5, W2);
  for (const z of [2.0, 2.55, 3.1]) bx(-.7, -.82, z, .7, -.68, z + .3, W1, W1, false);
  bx(-.85, -.88, 3.4, .85, -.62, 3.62, W1, W1, false);
};
RECIPES.ventana = () => {
  const FR = K(246, 240, 224), G = K(70, 150, 70), z0 = .4, z1 = 3.2;
  for (const a of [-1, 1]) bx(a * 1.4 - .9 * 0 - .14 + (a > 0 ? 0 : 0), -.2, 0, a * 1.4 + .14, .2, .12, WOOD, WOOD, false);
  bx(-1.35, -.2, z0, -1.12, .2, z1, FR); bx(1.12, -.2, z0, 1.35, .2, z1, FR);
  bx(-1.35, -.2, z1 - .22, 1.35, .2, z1, FR); bx(-1.35, -.2, z0, 1.35, .2, z0 + .22, FR);
  bx(-1.5, -.4, .12, 1.5, .4, z0, K(196, 190, 176));
  const sky = rampOf(K(120, 180, 226)), skyD = rampOf(K(90, 150, 206)), bar = rampOf(FR)[3];
  paneY(.05, -1.12, 1.12, z0 + .22, z1 - .22, (a, z) => (Math.abs(a) < .05 || Math.abs(z - 1.8) < .05 ? bar : ((a + z) % 1.2 < .18 ? sky[4] : (a * 3 + z) % 2 < 1 ? sky[3] : skyD[3])));
  for (const [hx, ang] of [[1.35, 1.15], [-1.35, PI - 1.15]]) {
    leaf(hx, .2, 1.2, z0 + .05, z1 - .05, ang, (t, z) => (Math.floor(z * 6) % 2 ? rampOf(G)[3] : rampOf(G)[2]));
    leaf(hx, .2, 1.2, z0 + .05, z0 + .2, ang, () => rampOf(G)[1]);
    leaf(hx, .2, 1.2, z1 - .2, z1 - .05, ang, () => rampOf(G)[1]);
  }
  for (let z = z0; z < z1; z += .6) sh(0, 0, z, .8, 1, .3);
};

const GRASS_T = [[58, 98, 54], [88, 130, 58], [126, 154, 64], [160, 172, 74]];
const EARTH = K(132, 96, 66);
const grassAt = (x, y, ix, iy, i) => {
  const t = .3 + .45 * noise(x * 1.1, y * 1.1) + (hash(ix, iy) - .5) * .2;
  kinds[i] = KIND_GRASS;
  return rgb(...GRASS_T[clamp(Math.floor(t * 4 + (bayerAt(ix, iy) - .5) * .8), 0, 3)]);
};
const PATH_T = [[190, 160, 120], [208, 182, 140], [224, 202, 160]];
const pathAt = (ix, iy, t) => rgb(...PATH_T[clamp(Math.floor(t * 3 + (bayerAt(ix, iy) - .5) * .8), 0, 2)]);
RECIPES.casa = () => {
  OPTIONS.tufts = true;
  const h = 3.1;
  tile(h, (x, y, ix, iy, i) => (Math.abs(x + .2) < .45 && y > 1.4 && x - y > -9 ? (kinds[i] = 0, pathAt(ix, iy, .5 + noise(x * 2, y * 2) * .5)) : grassAt(x, y, ix, iy, i)), .5, EARTH);
  growGrass();
  const WALL = K(246, 206, 140), ROOF = K(204, 70, 54);
  bx(-2.1, -1.5, 0, 1.2, 1.0, 2.2, WALL, WALL);
  windowOn('y', 1.0, -1.4, 1.25, .62, .7); windowOn('y', 1.0, .72, 1.25, .62, .7); windowOn('x', 1.2, -.25, 1.25, .7, .7);
  onWall('y', 1.0, -.6, .2, 0, 1.6, rampOf(K(170, 98, 56))[2]);
  onWall('y', 1.0, -.45, .05, .9, 1.45, rampOf(K(196, 124, 76))[3]);
  ball(.0, 1.05, .8, .06, K(240, 210, 100), 'solid', false);
  gable(-2.4, -1.9, 1.5, 1.4, 2.2, 1.35, ROOF, WALL);
  shadowBox(-2.1, -1.5, 1.2, 1.0, 3.2, .5);
  bx(-.8, 1.0, 0, .4, 1.55, .16, K(190, 186, 176));
  ball(1.0, 1.7, .4, .5, K(70, 140, 64), 'rough'); ball(1.5, 1.45, .3, .35, K(84, 156, 70), 'rough');
  for (const [x, y, c] of [[-1.9, 1.5, K(240, 90, 130)], [-1.5, 1.7, K(250, 210, 60)], [-1.2, 1.45, K(250, 120, 60)], [1.2, 1.95, K(240, 90, 130)]]) ball(x, y, .16, .1, c, 'solid', false);
};
RECIPES.parque = () => {
  OPTIONS.tufts = true;
  const h = 3.0;
  tile(h, (x, y, ix, iy, i) => (Math.abs(x - y) < .6 && x + y > -.3 ? (kinds[i] = 0, pathAt(ix, iy, .5 + noise(x * 2, y * 2) * .5)) : grassAt(x, y, ix, iy, i)), .5, EARTH);
  growGrass();
  growTree(-1.9, -1.5, .68, 360, 11);
  for (let z = .3; z < 2.4; z += .5) sh(-1.8, -1.5, z, .3, 1, .2);
  const x0 = .5, x1 = 2.7, y0 = -2.35, y1 = -1.6;
  for (const x of [x0 + .15, x1 - .15]) { bx(x - .08, y0 + .1, 0, x + .08, y1 - .1, .62, K(80, 80, 90), K(80, 80, 90), false); bx(x - .08, y0 + .05, .62, x + .08, y0 + .2, 1.5, K(80, 80, 90), K(80, 80, 90), false); }
  bx(x0, y0 + .05, .62, x1, y1, .8, WOODL, WOODL);
  for (const z of [.95, 1.2]) bx(x0, y0, z, x1, y0 + .12, z + .17, WOODL, WOODL, false);
  ball(1.4, 1.2, .3, .5, K(70, 140, 64), 'rough'); ball(2.1, 1.0, .25, .32, K(84, 156, 70), 'rough');
  for (const [x, y, c] of [[-1.9, 1.7, K(240, 90, 130)], [-1.5, 2.0, K(250, 210, 60)], [-2.2, 2.2, K(250, 250, 250)], [-1.2, 1.6, K(240, 90, 130)]]) { cap([x, y, 0], [x, y, .3], .02, .02, K(70, 140, 64), 'solid', false); ball(x, y, .34, .1, c, 'solid', false); }
};
RECIPES.cocina = () => {
  const h = 3.4, EDGE = K(210, 200, 180);
  tile(h, (x, y, ix, iy) => rampOf(((Math.floor((x + h) / .85) + Math.floor((y + h) / .85)) % 2) ? [238, 232, 216] : [200, 124, 92])[3], .45, EDGE);
  // counter on the left wall, facing +x
  const CB = K(70, 150, 176), TOP = K(232, 226, 214), cz = 1.5;
  bx(-3.4, -3.4, 0, -2.2, 1.6, cz, CB, CB);
  bx(-3.45, -3.45, cz, -2.15, 1.65, cz + .14, TOP, TOP);
  for (const [a0, a1] of [[-3.2, -1.7], [-1.55, -.05], [.1, 1.5]]) {
    onWall('x', -2.2, a0, a1, .15, cz - .12, rampOf(K(96, 172, 196))[2]);
    onWall('x', -2.2, a0 + .05, a1 - .05, .2, cz - .17, rampOf(K(80, 156, 182))[3]);
    onWall('x', -2.19, (a0 + a1) / 2 - .06, (a0 + a1) / 2 + .06, cz - .45, cz - .25, rampOf(K(236, 204, 90))[3]);
  }
  for (let y = -.9; y < .3; y += ST) for (let x = -3.1; x < -2.45; x += ST) plot(x, y, cz + .15, rampOf(K(150, 160, 176))[2]);
  cap([-3.2, -.3, cz + .15], [-3.2, -.3, cz + .75], .06, .06, STEEL, 'solid', false); cap([-3.2, -.3, cz + .75], [-2.9, -.3, cz + .8], .06, .05, STEEL, 'solid', false);
  ball(-2.7, 1.0, cz + .45, .3, K(236, 150, 50), 'rough'); ball(-2.75, 1.0, cz + .75, .06, K(80, 130, 50), 'solid', false);
  // stove on the back wall, facing +y
  const ST1 = -2.05;
  bx(-2.0, -3.4, 0, .4, ST1, cz, WHITE, WHITE);
  bx(-2.05, -3.45, cz, .45, ST1 + .05, cz + .12, K(60, 60, 68), K(60, 60, 68));
  for (const [bx0, by0] of [[-1.5, -2.95], [-.3, -2.95], [-1.5, -2.45], [-.3, -2.45]]) {
    for (let r = .08; r <= .3; r += ST) for (let a = 0; a < TAU; a += ST / r) plot(bx0 + cos(a) * r, by0 + sin(a) * r, cz + .13, r < .15 ? rampOf(K(30, 28, 32))[1] : rampOf(K(110, 108, 118))[3]);
  }
  lathe(-1.5, -2.95, [[.34, cz + .13], [.36, cz + .72], [.3, cz + .74]], RED, { g: .2, shadow: true });
  lathe(-1.5, -2.95, [[.36, cz + .72], [.3, cz + .78], [0, cz + .8]], K(190, 40, 36), { g: .2, shadow: false });
  onWall('y', ST1, -1.8, .2, .2, 1.15, rampOf(K(40, 40, 48))[1]);
  onWall('y', ST1, -1.7, .1, .3, 1.05, rampOf(K(80, 100, 120))[2]);
  cap([-1.75, ST1 + .08, 1.2], [.15, ST1 + .08, 1.2], .045, .045, STEEL, 'solid', false);
  for (const x of [-1.6, -1.0, -.4, .2]) ball(x, ST1 + .06, cz - .1 - .06, .07, K(30, 28, 32), 'solid', false);
};

/* @@MORE@@ */

/* ---------- render ---------- */
const BY_SLUG = {};
for (const k of Object.keys(RECIPES)) BY_SLUG[k.normalize('NFD').replace(/[\u0300-\u036f]/g, '')] = RECIPES[k];
function render(slug, bg) {
  const make = RECIPES[slug] || BY_SLUG[slug];
  if (!make) throw new Error('no recipe for ' + slug);
  zb.fill(-1e9); groundZ.fill(-1e9); pix.fill(rgb(bg[0], bg[1], bg[2]));
  ground.fill(1); kinds.fill(0); shadowMask.fill(0); pendingShadows.length = 0; leaves.length = 0; tufts.length = 0;
  OPTIONS = {}; shadowsOn = true;
  make();
  flushShadows();
  drawLeaves(0);
  if (OPTIONS.tufts) drawTufts(0);
  if (OPTIONS.noShadow) shadowMask.fill(0); else applyShadows(groundZ);
  shadeEdges();
}

/* Story #379 (thumbnails and place heroes) draws these same recipes and helpers at an offset and a scale: see content/story_thumbs. */
const kit = { K, lathe, bx, ball, cap, tile, person, skirt, hair, glasses, rimGlasses, hat, patch, leafAt, screenPt, FIG, mixc, gd, vis, heap, dome, vessel, eggProf,
  handleArc, plateProf, plateCol, abuelaAt, birdAt, duckAt, grassAt, pathAt, EARTH, RIGHT, UP, TOCAM, sh, shLine, pl, nb, ringAt, tumbler, wedge, cutlery, paintPot,
  c: { WHITE, INKC, WOOD, WOODD, WOODL, STEEL, GLASS, SKIN, SKIND, SKINM, RED, ORANGE, YELLOW, GREEN, BLUE, CREAM, BROWN, PINK, PURPLE, GREY, GREY_HAIR, DARKH, BLK },
  shadows: v => { const o = shadowsOn; if (v !== undefined) shadowsOn = v; return o; } };
globalThis.__W = { render, RECIPES, kit };
})();
