/* Story #379: the beach (playa): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, benchL, steam, sheet, balloon, candle, flat, disc, cloud, rain, moon, star, glow } = T, pl = KT.pl;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK, GREY } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI, RIGHT0 = KT.RIGHT;
const SAND = K(222, 196, 140), SANDD = K(190, 160, 108), STRAW = K(232, 196, 110);
const beach = (h = 2.8) => T.land(h, 'sand');
const shore = (h, line = 0) => T.land(h, (x, y) => (x + y < line - 1.2 ? 'sea' : (x + y < line ? 'wet' : 'sand')));
function shell(c = K(246, 160, 180), spiral = false) {
  lathe(0, 0, [[0, 0], [.4, 0], [.34, .3], [.14, .55], [0, .6]], (z, f, r, seg, lx, ly) => (spiral ? (Math.floor((f / PI / 2 + z * 1.4) * 3) % 2 ? c : mixc(c, WHITE, .6)) : (Math.floor(f / PI * 5) % 2 ? c : mixc(c, WHITE, .5))), { g: .15, spec: .06 });
}
const shellAt = (u, v, c, s = 1, sp = false, z = 0) => put(() => shell(c, sp), u, v, z, s);
function castleL() {
  const col = (z, f, r, seg, lx, ly) => (hash(Math.floor(lx * 10), Math.floor(ly * 10 + z * 10)) > .8 ? SANDD : SAND);
  lathe(0, 0, [[0, 0], [2.6, 0], [2.6, .8], [0, .8]], col, { g: .25 });
  lathe(0, 0, [[0, .8], [1.0, .8], [1.0, 2.6], [0, 2.6]], col, { g: .25 });
  for (let a = 0; a < PI * 2; a += PI / 4) bx(cos(a) * .85 - .12, sin(a) * .85 - .12, 2.6, cos(a) * .85 + .12, sin(a) * .85 + .12, 2.9, SAND, SAND, false);
  for (const a of [PI * .25, PI * 1.25, PI * 1.75, PI * .75]) if (a !== PI * .75) { const x = cos(a) * 2.0, y = sin(a) * 2.0; lathe(x, y, [[0, .8], [.55, .8], [.55, 2.0], [0, 2.0]], col, { g: .25 }); lathe(x, y, [[.62, 2.0], [0, 2.9]], K(210, 130, 110), { g: .15 }); }
}
const hatL = T.hatL;
function umbrellaL() { cap([0, 0, 0], [0, 0, 3.2], .07, .07, WOODD, 'solid'); lathe(0, 0, [[2.0, 2.6], [1.9, 2.55], [0, 3.5]], (z, f) => (Math.floor(f / PI * 3.5) % 2 ? RED : WHITE), { g: .15 }); }
function blanketL(w = 2.6, d = 2.0) { bx(-w, -d, 0, w, d, .08, K(240, 240, 232), K(240, 240, 232), false); flat(-w, -d, w, d, .09, null, (a, b) => ((Math.floor((a + 9) * 1.3) + Math.floor((b + 9) * 1.3)) % 2 ? K(220, 70, 70) : K(246, 240, 230))); }

T.place('playa', [142, 204, 240], ['The beach: the sea, the sand, an umbrella and a sand castle', () => {
  T.land(4.0, (x, y) => (x + y < -2.8 ? 'sea' : (x + y < -1.7 ? 'wet' : 'sand')));
  T.palmAt(-2.2, -1.2, 1.3, 5.6, .6); put(umbrellaL, 1.6, -.5, 0, .85); put(castleL, -1.1, 1.5, 0, .55); put(() => blanketL(1.5, 1.1), 2.2, 1.9, 0, .6);
  T.boat(0, -3.2, K(214, 60, 52), .55); shellAt(.2, 2.6, PINK, .8); put(() => T.sun(0, 0, 0, .6), 3.0, -2.8, 4.6);
}], [
  ['la-playa', 'A sand castle with three towers and a pink shell', () => { beach(2.6); put(castleL, -.2, -.1, 0, .9); shellAt(2.0, 1.4, PINK, 1.0); }],
  ['flota', 'A toy boat floating on the waves, shells beside it', () => {
    shore(2.8, .6); T.boat(-.4, -2.0, K(214, 60, 52), .8); shellAt(1.7, 1.2, PINK, 1.0); shellAt(.6, 1.7, K(250, 230, 200), .8, true);
  }],
  ['puedo', 'Towels hanging on a rope over the sand', () => {
    beach(2.6);
    put(() => {
      for (const t of [-2.4, 2.4]) cap([RIGHT0[0] * t, RIGHT0[1] * t, 0], [RIGHT0[0] * t, RIGHT0[1] * t, 3.6], .1, .1, WOODD, 'solid');
      cap([RIGHT0[0] * -2.4, RIGHT0[1] * -2.4, 3.5], [RIGHT0[0] * 2.4, RIGHT0[1] * 2.4, 3.5], .03, .03, WHITE, 'solid', false);
      [[-1.5, RED], [0, K(60, 130, 210)], [1.5, YELLOW]].forEach(([t, c], n) => sheet(RIGHT0[0] * t, RIGHT0[1] * t, 2.4, .65, 1.1, (a, b) => (Math.floor((b + 1.1) * 3.2) % 2 ? c : mixc(c, WHITE, .65)), 3.1, .1));
    }, 0, .1, 0, 1.0);
  }],
  ['la-cara', 'A face drawn in the sand, with shells for its eyes, nose and mouth', () => {
    T.land(3.0, (x, y) => { const u = (x - y) / 1.414, v = (x + y) / 1.414, d = hyp(u, v); return (Math.abs(d - 2.3) < .2 || (hyp(u + 1.0, v + .8) < .6 && hyp(u + 1.0, v + .8) > .45) || (hyp(u - 1.0, v + .8) < .6 && hyp(u - 1.0, v + .8) > .45)) ? 'wet' : 'sand'; });
    for (const [u, v] of [[-1.0, -.8], [1.0, -.8]]) shellAt(u, v, K(250, 230, 200), 1.4, true);
    shellAt(0, 0, K(246, 160, 180), 1.2); for (let k = 0; k < 5; k++) { const a = PI * (.2 + k * .15); shellAt(cos(a) * 1.3, .7 + sin(a) * .9, K(246, 200, 120), .9); }
  }],
  ['la-cabeza-y-los-brazos', 'A sand figure with three spiral shells for buttons', () => {
    beach(2.4);
    put(() => {
      const col = (z, f, r, seg, lx, ly) => (hash(Math.floor(lx * 10), Math.floor(ly * 10 + z * 10)) > .8 ? SANDD : SAND);
      lathe(0, 0, [[0, 0], [1.5, 0], [1.3, 1.0], [.9, 1.8], [0, 2.0]], col, { g: .25 }); ball(0, 0, 2.7, .75, SAND, 'rough');
      cap([1.0, 0, 1.3], [2.0, 0, 1.9], .3, .25, SAND, 'rough'); cap([-1.0, 0, 1.3], [-2.0, 0, 1.9], .3, .25, SAND, 'rough');
      ball(-.25, .6, 2.85, .09, INKC, 'solid', false); ball(.25, .6, 2.85, .09, INKC, 'solid', false);
    }, 0, 0, 0, 1.0);
    [[1.25, 1.5], [1.4, 1.0], [1.5, .55]].forEach(([v, z]) => shellAt(0, v, K(250, 230, 200), .8, true, z));
  }],
  ['me-duele', 'A sun hat, dark glasses and sandals on the sand', () => {
    beach(2.7);
    put(() => hatL(), -.4, -.9, 0, 1.0);
    put(() => { for (const s of [-1, 1]) { lathe(s * .75, 0, [[0, 0], [.5, 0], [.5, .1], [0, .1]], K(34, 32, 40), { g: .1, spec: .1 }); } cap([-.25, 0, .05], [.25, 0, .05], .06, .06, INKC, 'solid', false); cap([-1.25, 0, .05], [-1.9, -.9, .05], .05, .05, INKC, 'solid', false); cap([1.25, 0, .05], [1.9, -.9, .05], .05, .05, INKC, 'solid', false); }, -1.7, 1.2, 0, .9);
    for (const [u, v, r] of [[1.2, .9, 0], [2.2, 1.5, 0]]) put(() => { bx(-.3, -.8, 0, .3, .8, .12, K(210, 130, 60), K(226, 150, 76)); bx(-.3, -.1, .12, .3, .1, .3, K(240, 90, 80), K(250, 110, 100), false); }, u, v, 0, 1.0);
  }],
  ['la-ropa-seca', 'A plate of three sandwiches on a blanket, a gull nearby', () => {
    beach(2.8);
    put(() => blanketL(2.4, 1.8), -.5, -.1, 0, 1.0);
    put(() => { lathe(0, 0, KT.plateProf(1.5), KT.plateCol(1.5, K(88, 128, 200)), { g: .2 }); for (const [x, y, a] of [[-.5, -.2, .1], [.5, -.2, -.2], [0, .5, .3]]) { bx(x - .4, y - .35, .24, x + .4, y + .35, .6, K(240, 214, 150), K(246, 226, 176), false); bx(x - .42, y - .37, .38, x + .42, y + .37, .46, K(130, 190, 90), K(130, 190, 90), false); } }, -.5, .0, .09, .8);
    put(() => KT.birdAt(K(248, 248, 250), K(150, 156, 170), K(250, 250, 252), K(240, 140, 40)), 2.4, 1.5, 0, .55);
  }],
  ['mi-sombrero', 'A straw hat floating on the waves', () => { T.land(2.7, 'sea'); put(hatL, 0, .1, -.12, 1.1); }],
  ['se-pone-y-se-quita', 'A hat and a shirt on a beach chair', () => {
    beach(2.4);
    put(() => {
      for (const [x, y] of [[-.9, -.9], [.9, -.9], [-.9, .9], [.9, .9]]) cap([x, y, .1], [x, y, 1.0], .06, .06, WOODD, 'solid', false);
      bx(-1.0, -1.0, 1.0, 1.0, 1.0, 1.15, K(60, 130, 210), K(80, 150, 230)); onWall('y', 1.0, -1.0, 1.0, 1.0, 1.15, rampOf(WHITE)[3]);
      bx(-1.0, -1.1, 1.15, 1.0, -.85, 2.9, K(60, 130, 210), K(80, 150, 230)); for (const z of [1.5, 2.1, 2.7]) bx(-1.0, -.85, z, 1.0, -.8, z + .25, WHITE, WHITE, false);
      bx(-.7, -.3, 1.15, .7, .6, 1.25, K(250, 214, 60), K(255, 226, 90), false); cap([-.7, .1, 1.22], [-1.2, .5, 1.3], .17, .15, K(250, 214, 60), 'solid', false); cap([.7, .1, 1.22], [1.2, .5, 1.3], .17, .15, K(250, 214, 60), 'solid', false);
    }, 0, 0, 0, 1.0);
    put(() => hatL(STRAW, K(60, 130, 210)), .7, -.7, 2.9, .5);
  }],
  ['como-esta-el-tiempo', 'A kite in the wind, a radio on the blanket', () => {
    beach(2.5);
    put(() => blanketL(2.0, 1.5), 0, .8, 0, .9);
    put(() => { bx(-.9, -.4, 0, .9, .4, 1.2, K(214, 80, 70), K(230, 100, 90)); for (let a = -.6; a < 0; a += .22) for (let z = .3; z < 1.0; z += .22) ball(a, .42, z, .06, INKC, 'solid', false); ball(.4, .42, .8, .2, K(240, 226, 200), 'solid', false); cap([.7, 0, 1.2], [.9, 0, 2.2], .03, .03, STEEL, 'solid', false); }, 0, .8, .08, 1.0);
    put(() => { sheet(0, 0, 5.2, .8, 1.0, (a, b) => (Math.abs(a) / .8 + Math.abs(b) / 1.0 < 1 ? (a * b > 0 ? K(230, 70, 80) : K(250, 210, 60)) : null)); cap([0, 0, 4.2], [.2, .2, 3.0], .02, .02, WHITE, 'solid', false); [[.3, 3.7], [.5, 3.2]].forEach(([t, z]) => sheet(RIGHT0[0] * t, RIGHT0[1] * t, z, .3, .17, () => BLUE)); }, -1.4, -.4, 0, 1.0);
  }],
  ['esta-lloviendo', 'Three lit candles on a porch table, a rain cloud over them', () => {
    T.land(2.6, 'plank');
    put(() => { bx(-1.4, -.9, 0, 1.4, .9, 1.3, WOOD, WOOD); bx(-1.5, -1.0, 1.3, 1.5, 1.0, 1.45, WOODL, WOODL); }, 0, 0, 0, 1.0);
    for (const [x, y] of [[-.9, -.1], [0, .3], [.9, -.1]]) candle(...xy(x, y), 1.45, 1.8, K(250, 240, 220), 1.0);
    cloud(0, -.6, 6.0, .95); rain(0, -.6, 5.0, .95, 10);
  }],
  ['la-luna', 'A cardboard telescope pointed at the moon and a big star', () => {
    beach(2.4);
    put(() => {
      for (const [a, b] of [[-.8, .0], [.5, .7], [.5, -.7]]) cap([0, 0, 1.7], [a * 1.2, b * 1.2, 0], .05, .05, WOODD, 'solid');
      const d = RIGHT0, p0 = [0, 0, 1.8], p1 = [d[0] * 2.4 - .5, d[1] * 2.4 - .5, 3.4];
      for (let k = 0; k < 10; k++) { const t0 = k / 10, t1 = (k + 1) / 10; cap([p0[0] + (p1[0] - p0[0]) * t0, p0[1] + (p1[1] - p0[1]) * t0, p0[2] + (p1[2] - p0[2]) * t0], [p0[0] + (p1[0] - p0[0]) * t1, p0[1] + (p1[1] - p0[1]) * t1, p0[2] + (p1[2] - p0[2]) * t1], .2 + .06 * t0, .2 + .06 * t1, k % 3 === 1 ? K(220, 80, 70) : K(236, 214, 170), 'solid'); }
    }, -.4, .6, 0, 1.0);
    put(() => moon(0, 0, 0, 1.0, false), 2.2, -1.2, 4.8); put(() => star(0, 0, 0, .7), -2.0, -1.4, 4.6);
  }, true],
]);
})();
