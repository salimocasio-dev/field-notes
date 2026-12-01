/* Story #379: the shared part of every thumbnail and place hero.
   draw.js loads this after the engine and content/word_assets/recipes.js, in the same vm context; the place files (casa.js ...) load after it.
   The word pictures' recipes and helpers come from __W.kit; this file adds a transform (offset and scale) so a recipe can be drawn
   anywhere in a scene, the ground slabs, and the new objects several places share. Nothing here comes from a story's scene set.
   Coordinates: u across the screen, v down it (x = (v + u) / R2, y = (v - u) / R2), z up. A scene is drawn around (0, 0). */
(() => {
'use strict';
const KT = __W.kit, R = __W.RECIPES, CL = KT.c;
const { K, lathe, bx, ball, cap, tile, person, skirt, hair, patch, screenPt, mixc, gd, vis, vessel, dome, handleArc, grassAt, pathAt, EARTH, RIGHT, pl } = KT;
const { WHITE, INKC, WOOD, WOODD, WOODL, STEEL, GLASS, SKIN, RED, ORANGE, YELLOW, GREEN, BLUE, CREAM, BROWN, PINK, PURPLE, GREY } = CL;
const PI = Math.PI, TAU = PI * 2, sin = Math.sin, cos = Math.cos, hyp = Math.hypot;

/* ---------- the transform: every engine call that takes world coordinates goes through project, sphere or castShadow ---------- */
let T = null, raw = 0;
const _project = project, _sphere = sphere, _cast = castShadow;
project = (x, y, z) => (T && !raw ? _project(x * T.s + T.x, y * T.s + T.y, z * T.s + T.z) : _project(x, y, z));
sphere = (x, y, z, r, c, m) => {
  if (!T || raw) return _sphere(x, y, z, r, c, m);
  raw++; try { _sphere(x * T.s + T.x, y * T.s + T.y, z * T.s + T.z, r * T.s, c, m); } finally { raw--; }
};
castShadow = (x, y, z, r, s, d) => {
  if (!T || raw) return _cast(x, y, z, r, s, d);
  raw++; try { _cast(x * T.s + T.x, y * T.s + T.y, z * T.s + T.z, r * T.s, s, d); } finally { raw--; }
};
// run fn with its origin moved to (x, y, z) and everything scaled by s; may nest
function at(fn, x = 0, y = 0, z = 0, s = 1) {
  const o = T, p0 = pendingShadows.length, l0 = leaves.length;
  T = o ? { s: o.s * s, x: o.x + o.s * x, y: o.y + o.s * y, z: o.z + o.s * z } : { s, x, y, z };
  try { fn(); } finally {
    const mine = pendingShadows.splice(p0), keep = pendingShadows.splice(0);
    pendingShadows.push(...mine); flushShadows(); pendingShadows.length = 0; pendingShadows.push(...keep);
    const ml = leaves.splice(l0), kl = leaves.splice(0);
    leaves.push(...ml); drawLeaves(0); leaves.length = 0; leaves.push(...kl);
    T = o;
  }
}
const uv = (u, v) => [(v + u) / R2, (v - u) / R2];
const put = (fn, u, v, z = 0, s = 1) => { const [x, y] = uv(u, v); at(fn, x, y, z, s); };
// a word picture's recipe, placed on the screen grid; the sun draws without shadows
const word = (name, u, v, s = 1, z = 0) => {
  const old = KT.shadows(), flat = name === 'sol';
  if (flat) KT.shadows(false);
  put(R[name], u, v, z, s);
  KT.shadows(old);
};
const xy = (x, y) => [(x - y) / R2, (x + y) / R2]; // the screen (u, v) of a ground point (x, y)
const along = uv; // a point t to the right and b down the screen

/* ---------- a flat sheet that faces the viewer: signs, kites, stars, photos. fn(u, v) gives a colour or nothing ---------- */
function sheet(cx, cy, cz, hw, hh, fn, base = 3.1, g = .15) {
  const st = .45 / (S * (T ? T.s : 1));
  for (let u = -hw; u <= hw; u += st) for (let v = -hh; v <= hh; v += st) {
    const c = fn(u, v);
    if (!c) continue;
    const p = screenPt(cx, cy, cz, u, v);
    pl(p[0], p[1], p[2], c, base, g);
  }
}
const sheetAt = (u, v, z, hw, hh, fn, base, g) => { const [x, y] = uv(u, v); sheet(x, y, z, hw, hh, fn, base, g); };

/* ---------- ground slabs ---------- */
let NIGHT = false;
const dark = c => rgb((c & 255) * .6, (c >> 8 & 255) * .63, (c >> 16 & 255) * .88);
const TILE_A = [238, 232, 216], TILE_B = [200, 124, 92];
const SURF = {
  grass: (x, y, ix, iy, i) => grassAt(x, y, ix, iy, i),
  path: (x, y, ix, iy, i) => { kinds[i] = 0; return pathAt(ix, iy, .5 + noise(x * 2, y * 2) * .5); },
  sand: (x, y, ix, iy) => toneOf(C.sand, .3 + .5 * noise(x * 1.3, y * 1.3) + (hash(ix, iy) - .5) * .2, ix, iy),
  wet: (x, y, ix, iy) => toneOf(C.sand.map(c => c.map(v => v * .8)), .3 + .5 * noise(x * 1.3, y * 1.3), ix, iy),
  sea: (x, y, ix, iy) => toneOf(C.sea, .35 + .4 * noise(x * 1.2, y * 3 + 4) + (Math.sin((x - y) * 3.2) > .8 ? .35 : 0), ix, iy),
  pond: (x, y, ix, iy) => toneOf(C.pond, .3 + .45 * noise(x * 1.1, y * 1.1) + (hash(ix, iy) > .93 ? .3 : 0), ix, iy),
  pave: (x, y, ix, iy) => {
    const jx = ((x + 20) % 1.2) < .08, jy = ((y + 20) % 1.2) < .08;
    return toneOf(C.pave, (jx || jy ? .1 : .55) + noise(x * 2.5, y * 2.5) * .45, ix, iy);
  },
  road: (x, y, ix, iy) => toneOf(C.asphalt, .3 + noise(x * 2, y * 2) * .6, ix, iy),
  cement: (x, y, ix, iy) => toneOf(C.pave, .7 + noise(x * 5, y * 5) * .3, ix, iy),
  wetcement: (x, y, ix, iy) => toneOf([[120, 112, 104], [134, 126, 116], [148, 140, 128], [160, 152, 140]], .5 + noise(x * 5, y * 5) * .5, ix, iy),
  plank: (x, y, ix, iy) => {
    const p = Math.floor((x + 40) / .75), seam = ((x + 40) % .75) < .07;
    return toneOf([[120, 80, 50], [148, 100, 62], [172, 122, 76], [196, 148, 96]], seam ? .1 : .35 + hash(p, 3) * .45 + noise(x * .6 + p, y * 5) * .2, ix, iy);
  },
  floor: (x, y, ix, iy) => rampOf(((Math.floor((x + 40) / .85) + Math.floor((y + 40) / .85)) % 2) ? TILE_A : TILE_B)[3],
  rug: (x, y, ix, iy) => toneOf([[170, 70, 70], [196, 90, 84], [220, 118, 100], [238, 150, 120]], .4 + noise(x * 3, y * 3) * .5, ix, iy),
  stone: (x, y, ix, iy) => toneOf([[160, 146, 120], [184, 170, 140], [206, 192, 158], [222, 208, 176]], .3 + noise(x * 2, y * 2) * .6 + (hash(Math.floor(x * 2), Math.floor(y * 2)) - .5) * .3, ix, iy),
  kerb: (x, y, ix, iy) => toneOf(C.pave, .8, ix, iy),
};
const SIDE = { grass: EARTH, sand: K(196, 170, 120), pave: K(168, 160, 144), road: K(76, 76, 84), plank: K(112, 74, 44), floor: K(210, 200, 180), stone: K(150, 136, 112), sea: K(40, 90, 120), rug: K(150, 60, 60) };
// h: half side of the slab (a number, or [hx, hy]); pick: a surface name, or fn(x, y) -> a surface name
function land(h, pick, side, thick = .5) {
  const nm = typeof pick === 'string' ? () => pick : pick, hx = h[0] || h;
  tile(h, (x, y, ix, iy, i) => { ground[i] = 1; const c = SURF[nm(x, y)](x, y, ix, iy, i); return NIGHT ? dark(c) : c; }, thick, side || SIDE[nm(hx, 0)] || SIDE[nm(0, 0)] || EARTH);
  growGrass();
}

/* ---------- small things many scenes share ---------- */
const LIT = K(255, 214, 110), HOT = K(255, 246, 200);
// a glowing ball: a lantern, a flame, a firefly
const glow = (x, y, z, r, c = LIT) => { ball(x, y, z, r * 1.5, mixc(c, WHITE, .0), 'gloss', false); ball(x, y, z, r, HOT, 'gloss', false); };
function cloud(x, y, z, s = 1, c = K(176, 182, 198)) {
  const hi = mixc(c, WHITE, .5);
  put(() => {
    for (const [t, b, h, r, k] of [[-1.25, 0, 0, .8, c], [0, .1, .35, 1.05, hi], [1.3, 0, 0, .85, c], [.55, -.3, .3, .75, hi], [-.6, .3, .1, .65, c], [.4, .45, -.1, .6, c]]) {
      const p = along(t, b); ball(p[0], p[1], h, r, k, 'rough', false);
    }
  }, x, y, z, s);
}
function rain(x, y, z, s = 1, n = 9) {
  put(() => {
    const col = rampOf(K(150, 196, 250))[3];
    for (let k = 0; k < n; k++) {
      const t = -1.4 + 2.8 * hash(k, 1), b = -.5 + hash(k, 2), p = along(t, b), h = 1.6 * hash(k, 3);
      for (let q = 0; q < .55; q += ST * .6 / (T ? T.s : 1)) plot(p[0] - q * .08, p[1] - q * .08, -h - q, col);
    }
  }, x, y, z, s);
}
const sun = (u, v, z, s) => word('sol', u, v, s, z);
function star(cx, cy, cz, r, c = K(255, 216, 70), pts = 5) {
  sheet(cx, cy, cz, r, r, (u, v) => {
    const a = Math.atan2(v, u) + PI / 2, d = hyp(u, v) / r, k = (a % (TAU / pts) + TAU / pts) % (TAU / pts) / (TAU / pts);
    return d < .45 + .55 * Math.abs(k * 2 - 1) * (pts === 5 ? 1 : 1) ? c : null;
  });
}
function moon(cx, cy, cz, r, full = false) {
  sheet(cx, cy, cz, r, r, (u, v) => {
    if (hyp(u, v) > r) return null;
    if (!full && hyp(u - r * .45, v - r * .15) < r * .85) return null;
    return K(250, 242, 200);
  }, 3.6);
}
function balloon(x, y, z, c, s = 1) { put(() => { ball(0, 0, 0, .55, c, 'gloss', false); ball(0, 0, -.6, .1, c, 'solid', false); cap([0, 0, -.62], [.1, .1, -z / s + .05], .015, .015, WHITE, 'solid', false); }, x, y, z, s); }
function candle(x, y, z, h = 1.2, c = K(250, 240, 220), s = 1, lit = true) {
  put(() => { lathe(0, 0, [[.14, 0], [.14, h], [0, h + .02]], c, { g: .15, shadow: false }); if (lit) { ball(0, 0, h + .14, .11, K(255, 150, 40), 'gloss', false); ball(0, 0, h + .3, .075, K(255, 236, 150), 'gloss', false); } }, x, y, z, s);
}
const BOWL = K(236, 240, 246);
function plate(x, y, z, s = 1, band = K(88, 128, 200)) { put(() => lathe(0, 0, KT.plateProf(1.6), KT.plateCol(1.6, band), { g: .2, spec: .03 }), x, y, z, s); }
function can(x, y, z, c, h = 1.2, r = .5, s = 1) {
  put(() => lathe(0, 0, [[0, 0], [r, 0], [r, h], [r * .85, h + .06], [0, h + .06]], (zz, f, rr, seg) => (zz > h * .3 && zz < h * .72 && seg < 3 ? mixc(c, WHITE, .75) : seg > 2 ? STEEL : c), { g: .15, spec: .06 }), x, y, z, s);
}
function bottle(x, y, z, c, h = 2.2, r = .4, s = 1, capc = K(240, 200, 60)) {
  put(() => lathe(0, 0, [[0, 0], [r, 0], [r, h * .5], [r * .5, h * .75], [r * .38, h * .94], [r * .44, h], [0, h]], (zz, f, rr, seg) => (zz > h * .94 ? capc : zz > h * .16 && zz < h * .4 ? mixc(c, WHITE, .6) : c), { g: .15, spec: .08 }), x, y, z, s);
}
// a drinking glass with a liquid; ice and a straw optional
function glassOf(x, y, z, liq, h = 2.4, r = .55, s = 1, straw = false) {
  put(() => {
    const LG = K(214, 238, 250), LD = K(176, 214, 232);
    lathe(0, 0, [[0, 0], [r * .8, 0], [r * .9, .06], [r, h], [r * .88, h], [r * .78, .4], [0, .4]], (zz, f, rr, seg) => (seg < 2 ? LG : seg === 3 ? WHITE : zz < h * .86 && seg > 3 ? mixc(LD, liq, .9) : seg < 3 ? (zz < h * .86 ? mixc(LG, liq, .55) : LG) : LD), { g: .2, spec: .05 });
    lathe(0, 0, [[r * .9, h * .86], [0, h * .86]], liq, { g: .15, shadow: false });
    if (straw) cap([r * .2, 0, h * .6], [r * .25, 0, h + .7], .06, .06, RED, 'solid', false);
  }, x, y, z, s);
}
function jar(x, y, z, r = .8, h = 1.8, s = 1, coins = false) {
  put(() => {
    const GL = K(214, 240, 252);
    // a clear glass jar: only its rim, its base and a few glints are drawn, so what is inside shows through
    lathe(0, 0, [[0, 0], [r * .9, 0], [r, .1], [r, h], [r * .8, h + .06], [r * .7, h + .35], [r * .6, h + .35]], (zz, f, rr, seg) => (seg === 5 ? STEEL : seg > 3 ? (coins ? null : GL) : (!coins || zz < .14 || zz > h - .12 || (Math.floor(f * 3.2) % 8 === 0 && zz > .3) ? GL : null)), { g: .2, spec: .06 });
    if (coins) {
      const GOLD = K(244, 196, 60), SILV = K(214, 220, 232);
      for (let k = 0; k < 15; k++) for (let n = 0; n < 6; n++) {
        const a = hash(k, n * 3 + 1) * TAU, q = Math.sqrt(hash(k, n * 3 + 2)) * (r - .38), c = hash(k, n * 3 + 3) > .5 ? GOLD : SILV, zc = .14 + k * (h * .72 - .14) / 15;
        lathe(cos(a) * q, sin(a) * q, [[0, zc], [.34, zc], [.34, zc + .07], [0, zc + .07]], (zz, f, rr) => (rr > .27 ? mixc(c, INKC, .35) : c), { g: .1, shadow: false });
      }
    }
  }, x, y, z, s);
}
function basket(x, y, z, r = 1.1, h = .9, s = 1, c = K(196, 142, 72)) {
  put(() => {
    const w = (zz, f) => (Math.floor(f / TAU * 14 + (Math.floor(zz * 5) % 2) * .5) % 2 ? c : mixc(c, BROWN, .35));
    lathe(0, 0, vessel([[0, 0], [r * .8, 0], [r, h]], .08, [[r * .92, h * .95], [r * .7, .12], [0, .1]]), (zz, f, rr, seg) => (seg < 3 ? w(zz, f) : seg === 3 ? mixc(c, WHITE, .3) : mixc(c, BROWN, .5)), { g: .2 });
  }, x, y, z, s);
}
// a stool, a round table, a table with legs: the top at height h
function rtable(x, y, z, r = 1.4, h = 1.5, c = WOODL, cloth = null, s = 1) {
  put(() => {
    lathe(0, 0, [[0, 0], [r * .45, 0], [r * .45, .1], [.12, .25], [.12, h - .1], [r, h - .1], [r, h], [r * .96, h], [0, h]], (zz, f, rr, seg) => (seg > 4 && cloth ? cloth : c), { g: .2 });
    if (cloth) lathe(0, 0, [[r, h - .1], [r * 1.02, h - .5], [r * .98, h - .5]], cloth, { g: .15, shadow: false });
  }, x, y, z, s);
}
function benchL(w = 2.6) {
  const D = K(80, 80, 90);
  for (const t of [.2, w - .2]) { bx(t - .08, .1, 0, t + .08, .65, .62, D, D, false); bx(t - .08, .05, .62, t + .08, .2, 1.5, D, D, false); }
  bx(0, .05, .62, w, .75, .8, WOODL, WOODL);
  for (const zz of [.95, 1.2]) bx(0, 0, zz, w, .12, zz + .17, WOODL, WOODL, false);
}
const bench = (x, y, z, w = 2.6, s = 1) => put(() => benchL(w), x, y, z, s);
// a tall low-poly tree for the scenes that need a big one; the crown count keeps it light
function tree(u, v, s = 1, count = 360, seed = 3) { put(() => { growTree(0, 0, 1, count, seed); for (let z = .2; z < 2.4; z += .5) castShadow(.2, .05, z, .36, 1, .2); }, u, v, 0, s); }
const palmAt = (u, v, s = 1, h = 4.4, lean = .5) => put(() => { palm(0, 0, h, lean, 2); }, u, v, 0, s);
function gift(x, y, z, w, h, c, rib = K(250, 220, 90), s = 1) {
  put(() => { bx(-w, -w, 0, w, w, h, c, c); bx(-.12 * w - .02, -w - .01, 0, .12 * w + .02, w + .01, h + .02, rib, rib, false); bx(-w - .01, -.12 * w - .02, 0, w + .01, .12 * w + .02, h + .03, rib, rib, false); ball(0, 0, h + .25 * w, .28 * w, rib, 'solid', false); }, x, y, z, s);
}
// a wall standing at the back (its face to +y, lit): x from a0 to a1, height h
function wall(a0, a1, yb, h, c, th = .3) { bx(a0, yb - th, 0, a1, yb, h, c, c, false); }
function door(at0, a, w, h, c = K(176, 100, 56), frame = K(238, 232, 216)) {
  onWall('y', at0, a - w / 2 - .12, a + w / 2 + .12, 0, h + .12, rampOf(frame)[3]);
  paneY(at0 + .02, a - w / 2, a + w / 2, 0, h, (u, z) => ((u - a + w / 2 < .1 || z > h - .1) ? rampOf(c)[1] : ((Math.abs(u - a) < .06 || Math.abs(z - h * .35) < .05 || Math.abs(z - h * .75) < .05) ? rampOf(c)[2] : rampOf(c)[3])));
  ball(a + w * .34, at0 + .06, h * .48, .08, K(236, 204, 90), 'gloss', false);
}
function house(u, v, s = 1, wall0 = K(246, 206, 140), roof = K(204, 70, 54)) {
  put(() => {
    bx(-1.6, -1.2, 0, 1.2, 1.0, 2.0, wall0, wall0);
    windowOn('y', 1.0, -.9, 1.15, .6, .65); windowOn('x', 1.2, -.1, 1.15, .65, .65);
    onWall('y', 1.0, -.1, .65, 0, 1.5, rampOf(K(170, 98, 56))[2]);
    gable(-1.9, -1.5, 1.5, 1.3, 2.0, 1.2, roof, wall0);
    shadowBox(-1.6, -1.2, 1.2, 1.0, 3.0, .5);
  }, u, v, 0, s);
}
// a banner or flag on a pole
function flagAt(u, v, c, s = 1, h = 3.2) {
  put(() => { cap([0, 0, 0], [0, 0, h], .05, .05, STEEL, 'solid'); sheet(RIGHT[0] * .55, RIGHT[1] * .55, h - .4, .55, .35, (a, b) => c); }, u, v, 0, s);
}
// a lantern: a coloured glow with a cap
function lantern(x, y, z, c, s = 1) { put(() => { cap([0, 0, .5], [0, 0, .75], .02, .02, INKC, 'solid', false); ball(0, 0, 0, .4, c, 'gloss', false); ball(0, 0, 0, .28, mixc(c, HOT, .6), 'gloss', false); }, x, y, z, s); }
// steam rising: small white balls
function steam(x, y, z, s = 1, n = 9) { put(() => { for (let k = 0; k < n; k++) { const t = k / (n - 1); ball(sin(t * 5 + x) * .14, sin(t * 5 + 1) * .08, t * 1.5, .1 * (1 - t * .3), K(250, 250, 252), 'solid', false); } }, x, y, z, s); }
// a long flat tile of colour on the ground (a puddle, a blanket, a cloth): fn(a, b) -> colour on the local x, y
function flat(x0, y0, x1, y1, z, c, fn = null) {
  const st = ST * .8 / (T ? T.s : 1);
  for (let a = x0; a <= x1; a += st) for (let b = y0; b <= y1; b += st) { const col = fn ? fn(a, b) : c; if (col) pl(a, b, z, col, 3, .2); }
}
const disc = (cx, cy, z, r, c, fn = null) => flat(cx - r, cy - r, cx + r, cy + r, z, c, (a, b) => (hyp(a - cx, b - cy) < r ? (fn ? fn(a - cx, b - cy) : c) : null));


/* ---------- people sitting, and a plate of cake slices ---------- */
// Abuela on a seat whose top is at seatZ: the figure crouched, her shins drawn down to the floor
function sitAbuela(u, v, s = 1, seatZ = 1.65) {
  put(() => {
    const f = KT.abuelaAt({ crouch: 1.7, z: seatZ - .5 }, [2, 4, 5, 6]);
    for (const b of [-.19, .19]) {
      const knee = f.P(.8, b, .6), foot = [knee[0] + f.F[0] * .1, knee[1] + f.F[1] * .1, .12];
      cap(knee, [knee[0], knee[1], .2], .14, .11, f.pal.legs, 'solid');
      ball(foot[0] + f.F[0] * .12, foot[1] + f.F[1] * .12, .1, .15, K(236, 232, 222), 'solid', false);
    }
  }, u, v, 0, s);
}
function slice(x, y, z, a, FR = K(240, 130, 160), SP = K(236, 190, 100)) {
  turnedBox(x, y, z, z + .55, .5, .38, a, SP, (ss, t, zz, face) => (face === 'top' ? rampOf(FR)[3] : zz > z + .4 ? rampOf(FR)[2] : zz > z + .22 && zz < z + .3 ? rampOf(CREAM)[3] : null));
}
function cakePlate(u, v, s = 1) {
  put(() => {
    lathe(0, 0, KT.plateProf(1.7), KT.plateCol(1.7, K(240, 130, 160)), { g: .2, spec: .03 });
    for (const [x, y, a] of [[-.85, .5, .3], [.05, -.55, -.3], [.85, .5, .8]]) slice(x, y, .26, a);
  }, u, v, 0, s);
}

function boat(u, v, c, s = 1) {
  put(() => {
    lathe(0, 0, vessel([[0, 0], [.5, .05], [.85, .55]], .06, [[.78, .5], [.45, .15], [0, .12]]), (z, f, r, seg) => (seg === 3 ? WHITE : seg < 3 && z < .2 ? mixc(c, INKC, .3) : c), { ex: 1.9, g: .15, spec: .04 });
    cap([0, 0, .1], [0, 0, 2.3], .05, .05, WOODL, 'solid', false);
    sheet(RIGHT[0] * .02, RIGHT[1] * .02, 1.3, .75, 1.0, (a, b) => (a > -.7 * (1 - (b + 1) / 2.0) - .05 && a < .75 - (b + 1) * .37 ? mixc(c, WHITE, .75) : null), 3.1, 0);
  }, u, v, .0, s);
}

function busL(c = K(244, 196, 60), open = false, lit = false) {
  const GL = lit ? K(255, 214, 110) : K(150, 200, 230);
  bx(0, 0, .6, 5.2, 2.1, 2.6, c, c);
  bx(0, 0, 2.6, 5.2, 2.1, 2.72, mixc(c, WHITE, .3), mixc(c, WHITE, .3), false);
  onWall('y', 2.1, .15, 5.05, 1.4, 2.25, rampOf(GL)[lit ? 4 : 3]);
  for (const x of [1.2, 2.5, 3.1, 4.2]) onWall('y', 2.12, x - .05, x + .05, 1.4, 2.25, rampOf(c)[2]);
  onWall('y', 2.12, .1, 5.1, .95, 1.1, rampOf(mixc(c, INKC, .35))[3]);
  onWall('x', 5.2, .2, 1.9, 1.4, 2.25, rampOf(GL)[lit ? 4 : 3]); onWall('x', 5.2, .9, 1.0, 1.4, 2.25, rampOf(c)[2]);
  ball(5.2, .35, .95, .12, K(255, 236, 160), 'gloss', false); ball(5.2, 1.75, .95, .12, K(255, 236, 160), 'gloss', false);
  if (open) { onWall('y', 2.13, 3.3, 4.0, .65, 2.3, rampOf(INKC)[1]); leaf(3.3, 2.14, .75, .65, 2.3, PI / 2 + .55, (t, z) => (z > 1.4 ? rampOf(GL)[lit ? 4 : 3] : rampOf(c)[2])); }
  else { onWall('y', 2.13, 3.3, 4.0, .65, 2.3, rampOf(mixc(c, INKC, .2))[2]); onWall('y', 2.14, 3.62, 3.68, .65, 2.3, rampOf(INKC)[2]); }
  for (const x of [1.0, 4.2]) { ball(x, 2.0, .62, .55, INKC, 'solid'); ball(x, 2.5, .62, .2, STEEL, 'solid', false); }
}

function registerL() {
  const BODY = K(190, 120, 86);
      bx(-1.6, -1.1, 0, 1.6, 1.1, 1.3, BODY, BODY); bx(-1.0, -1.0, 1.3, 1.0, -.3, 2.4, K(70, 74, 86), K(90, 94, 106)); onWall('y', -.3, -.85, .85, 1.6, 2.2, rampOf(K(120, 220, 170))[3]);
      for (let a = -1.2; a <= 1.2; a += .5) for (let b = -.1; b <= .8; b += .4) ball(a, b, 1.34, .12, K(240, 226, 200), 'solid', false);
      onWall('y', 1.1, -1.2, 1.2, .2, .7, rampOf(K(120, 76, 54))[2]); ball(0, 1.16, .45, .09, K(236, 204, 90), 'gloss', false);
      bx(1.0, -.2, 1.3, 1.5, .5, 1.5, STEEL, STEEL, false); bx(1.0, .45, 1.3, 1.5, .5, 2.0, STEEL, STEEL, false);
      sheet(RIGHT[0] * 1.2 + 1.2, RIGHT[1] * 1.2 + .2, 1.9, .5, .35, (a, b) => (Math.abs(a) > .38 || Math.abs(b) > .26 ? K(70, 150, 90) : K(150, 210, 150)));
}
function hatL(c = K(232, 196, 110), band = RED) { lathe(0, 0, [[1.25, 0], [1.3, .04], [.62, .14], [.58, .14], [.58, .72], [.44, .82], [0, .8]], (zz, f, r, seg) => (seg === 3 && zz < .4 ? band : (Math.floor((f / PI * 9 + zz * 4)) % 2 ? c : mixc(c, BROWN, .25))), { g: .2 }); }

/* ---------- the registry and the render ---------- */
const PLACES = [], REG = new Map();
// place(id, bg, hero, stories): hero = [muestra, fn, night?]; stories = [[id, muestra, fn, night?], ...]
function place(id, bg, hero, stories) {
  PLACES.push({ id, bg, hero: 'hero-' + id, stories: stories.map(s => s[0]) });
  REG.set('hero-' + id, { place: id, text: hero[0], fn: hero[1], night: !!hero[2], bg, hero: true });
  for (const [sid, text, fn, night] of stories) {
    if (REG.has(sid)) throw new Error('two recipes for ' + sid);
    REG.set(sid, { place: id, text, fn, night: !!night, bg });
  }
}
const nightOf = b => [Math.round(b[0] * .34 + 14), Math.round(b[1] * .34 + 16), Math.round(b[2] * .42 + 40)];
function render(id) {
  const e = REG.get(id);
  if (!e) throw new Error('no recipe for ' + id);
  const bg = e.night ? nightOf(e.bg) : e.bg;
  zb.fill(-1e9); groundZ.fill(-1e9); pix.fill(rgb(bg[0], bg[1], bg[2]));
  ground.fill(0); kinds.fill(0); shadowMask.fill(0); pendingShadows.length = 0; leaves.length = 0; tufts.length = 0;
  T = null; NIGHT = e.night; KT.shadows(true);
  e.fn();
  flushShadows(); drawLeaves(0); drawTufts(0); applyShadows(groundZ); shadeEdges();
  return JSON.stringify(bg);
}
const info = () => JSON.stringify({ places: PLACES, texts: [...REG].map(([id, e]) => [id, e.place, e.text]) });

globalThis.__T = { busL, registerL, hatL, boat, xy, benchL, sitAbuela, slice, cakePlate, place, render, info, at, put, word, uv, sheet, sheetAt, land, SURF, glow, cloud, rain, sun, star, moon, balloon, candle, plate, can, bottle, glassOf, jar, basket, rtable,
  bench, tree, palmAt, gift, wall, door, house, flagAt, lantern, steam, flat, disc, along, LIT, HOT, BOWL, KT, R, nightOf, isNight: () => NIGHT };
})();
