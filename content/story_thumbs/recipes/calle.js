/* Story #379: the street (calle): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, benchL, steam, sheet, cloud, rain, balloon, bench } = T;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK, GREY } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI;
const GL = K(150, 200, 230), CURB = K(200, 196, 184);
const YEL = K(244, 196, 60), BUSR = K(214, 60, 52), BUSB = K(60, 120, 196);

function carL(c = BUSR) {
  bx(0, 0, .35, 3.0, 1.5, 1.2, c, c); bx(.7, .1, 1.2, 2.2, 1.4, 2.0, c, c);
  onWall('y', 1.41, .85, 2.05, 1.3, 1.85, rampOf(GL)[3]); onWall('x', 2.21, .2, 1.3, 1.3, 1.85, rampOf(GL)[3]);
  for (const x of [.7, 2.3]) ball(x, 1.45, .45, .42, INKC, 'solid');
}
function shopL(w, c, awn) {
  bx(-w, -.6, 0, w, 0, 3.4, c, c);
  T.door(0, -w / 2 + .3, 1.2, 2.3);
  windowOn('y', 0, w / 2, 1.7, 1.4, 1.3);
  for (let a = -w; a < w; a += .5) bx(a, 0, 2.7, a + .5, 1.0, 2.82, Math.round((a + w) / .5) % 2 ? awn : WHITE, Math.round((a + w) / .5) % 2 ? awn : WHITE, false);
}
function coneL() { lathe(0, 0, [[.45, 0], [.4, .12], [.2, .9], [0, 1.0]], (z) => (Math.floor(z * 4.5) % 2 ? WHITE : K(240, 110, 30)), { g: .2 }); bx(-.5, -.5, 0, .5, .5, .06, K(240, 110, 30), K(240, 110, 30), false); }
const roadSlab = (hx, hy, curbW = 0) => T.land([hx, hy], (x, y) => (y < -hy + curbW ? 'pave' : 'road'), K(76, 76, 84));
const curb = (hx, hy, w) => put(() => bx(-hx, -hy, 0, hx, -hy + w, .3, CURB, K(214, 210, 198)), 0, 0);

T.place('calle', [160, 166, 228], ['A street corner: a guagua at the curb, a crossing and shops', () => {
  T.land(3.8, (x, y) => (y < -2.4 || x < -2.6 ? 'pave' : (Math.abs(x - .4) < 1.0 ? (Math.floor((y + 40) / .5) % 2 ? 'cement' : 'road') : 'road')), K(76, 76, 84));
  put(() => { shopL(1.8, K(246, 210, 150), K(214, 60, 52)); }, -2.0, -3.6 - 0, 0, .7);
  put(() => { shopL(1.8, K(170, 214, 200), K(60, 120, 196)); }, 1.4, -4.3, 0, .7);
  at(() => T.busL(YEL, false), -.2, -1.8, 0, .6);
}], [
  ['la-calle', 'A guagua at the curb, a car behind it', () => {
    roadSlab(3.8, 2.1, .8); curb(3.8, 2.1, .8);
    at(() => T.busL(YEL), -.2, -1.2, .3, .62); at(() => carL(BUSR), -3.5, -1.0, 0, .62);
  }],
  ['la-esquina', 'A crossing with its button post, three balloons tied to it', () => {
    T.land([2.8, 2.6], (x, y) => (y < -1.4 ? 'pave' : (Math.abs(x) < 1.3 && Math.floor((y + 40) / .45) % 2 ? 'cement' : 'road')), K(76, 76, 84));
    put(() => bx(-2.8, -2.6, 0, 2.8, -1.4, .3, CURB, K(214, 210, 198)), 0, 0);
    put(() => { cap([0, 0, 0], [0, 0, 3.0], .1, .1, STEEL, 'solid'); bx(-.3, -.3, 1.3, .3, .3, 2.1, YEL, YEL); ball(.0, .34, 1.7, .13, RED, 'gloss', false); ball(0, 0, 3.1, .16, STEEL, 'solid', false); }, -.2, -1.1, .3, 1.0);
    for (const [du, dz, c] of [[-.7, 4.0, RED], [.1, 4.5, BLUE], [.9, 4.0, K(70, 180, 90)]]) put(() => balloon(du, 0, dz, c, 1), -.2, -1.1, .3, 1);
  }],
  ['ahora-y-despues', 'A square of fresh cement at the roadworks, with a flag', () => {
    T.land(2.7, (x, y) => (Math.abs(x) < 1.3 && Math.abs(y) < 1.3 ? 'wetcement' : 'road'), K(76, 76, 84));
    put(() => { bx(-1.4, -1.4, 0, 1.4, -1.3, .15, WOODL, WOODL, false); bx(-1.4, -1.4, 0, -1.3, 1.4, .15, WOODL, WOODL, false); bx(-1.4, 1.3, 0, 1.4, 1.4, .15, WOODL, WOODL, false); bx(1.3, -1.4, 0, 1.4, 1.4, .15, WOODL, WOODL, false); }, 0, 0);
    T.flagAt(2.2, -1.0, RED, 1, 3.4); put(coneL, -2.2, .6, 0, .8);
  }],
  ['para-donde-vas', 'A bus stop with its bench, a strip of four tickets', () => {
    T.land([2.8, 2.4], 'pave', K(168, 160, 144));
    put(() => { cap([0, 0, 0], [0, 0, 4.0], .1, .1, STEEL, 'solid'); bx(-.5, -.08, 3.0, .5, .08, 4.2, BUSB, BUSB, false); onWall('y', .09, -.3, .3, 3.4, 3.9, rampOf(WHITE)[3]); }, 1.8, -1.6, 0, 1.0);
    put(() => benchL(2.6), -1.6, -1.0, 0, .9);
    put(() => { for (let k = 0; k < 4; k++) { bx(k * .62, 0, 0, k * .62 + .58, 1.0, .05, K(250, 236, 150), K(250, 236, 150), false); bx(k * .62 + .1, .3, .05, k * .62 + .48, .7, .06, K(214, 60, 52), K(214, 60, 52), false); } }, -.8, 1.1, 0, 1.2);
  }],
  ['se-monta-y-se-baja', 'A guagua with its door open', () => {
    roadSlab(3.4, 2.4, 0); at(() => T.busL(BUSR, true), -1.5, -1.0, 0, .8);
  }],
  ['cerca-y-lejos', 'A long road: a near house and a far house', () => {
    T.land([4.4, 1.4], (x, y) => (Math.abs(y + .2) < .06 && Math.floor((x + 40) / .8) % 2 ? 'cement' : 'road'), K(76, 76, 84));
    T.house(2.6, 1.0, .85, K(246, 206, 140), K(204, 70, 54)); T.house(-3.0, -2.0, .4, K(176, 214, 230), K(120, 80, 160));
  }],
  ['las-tiendas', 'A little ride-on horse in front of a shop door', () => {
    T.land([3.0, 2.4], 'pave', K(168, 160, 144));
    put(() => shopL(2.4, K(246, 214, 160), K(214, 60, 52)), -.8, -1.0, 0, .9);
    put(() => {
      bx(-.8, -.3, 0, .8, .3, .12, K(80, 80, 96)); cap([0, 0, .1], [0, 0, 1.0], .1, .1, STEEL, 'solid');
      const H = K(140, 90, 50);
      cap([-.6, 0, 1.2], [.6, 0, 1.3], .45, .42, H, 'solid'); cap([.5, 0, 1.4], [.95, 0, 2.1], .26, .22, H, 'solid'); ball(1.05, 0, 2.2, .3, H, 'solid'); ball(1.4, 0, 2.1, .2, K(206, 150, 100), 'solid', false);
      cap([.7, 0, 2.3], [.6, 0, 2.6], .07, .02, H, 'solid', false); cap([.5, 0, 1.8], [.1, 0, 2.2], .08, .1, BROWN, 'solid', false); cap([-1.0, 0, 1.2], [-1.4, 0, .8], .14, .06, BROWN, 'solid', false);
      ball(-.1, 0, 1.7, .3, RED, 'solid', false); ball(1.2, .25, 2.3, .06, INKC, 'solid', false);
      for (const s of [-1, 1]) { cap([-.4, .25 * s, 1.1], [-.4, .25 * s, .3], .12, .08, H, 'solid', false); cap([.4, .25 * s, 1.1], [.4, .25 * s, .3], .12, .08, H, 'solid', false); }
    }, 1.0, 1.4, 0, .9);
  }],
  ['el-edificio-alto', 'A tall building, a steaming lunch tin in front', () => {
    T.land(2.2, 'pave', K(168, 160, 144));
    put(() => {
      const B = K(224, 198, 164);
      bx(-1.3, -1.1, 0, 1.3, 1.1, 8.0, B, B); bx(-1.4, -1.2, 8.0, 1.4, 1.2, 8.2, K(190, 90, 70), K(190, 90, 70));
      for (let z = 1.6; z < 8.0; z += 1.6) { windowOn('y', 1.1, -.65, z, .6, .8); windowOn('y', 1.1, .65, z, .6, .8); windowOn('x', 1.3, -.2, z, .6, .8); }
      T.door(1.1, 0, .8, 1.2, K(150, 80, 44));
    }, -.6, -.9, 0, 1.0);
    put(() => {
      for (let k = 0; k < 3; k++) lathe(0, 0, [[.66, k * .75], [.7, k * .75 + .05], [.7, k * .75 + .68], [.62, k * .75 + .7], [0, k * .75 + .7]], (z, f, r, seg) => (Math.floor(z * 1.3) % 2 ? STEEL : mixc(STEEL, WHITE, .3)), { g: .15, spec: .1 });
      cap([-.6, 0, .4], [-.6, 0, 2.4], .04, .04, INKC, 'solid', false); cap([.6, 0, .4], [.6, 0, 2.4], .04, .04, INKC, 'solid', false); cap([-.6, 0, 2.4], [.6, 0, 2.4], .05, .05, INKC, 'solid', false); cap([0, 0, 2.2], [0, 0, 2.6], .06, .06, INKC, 'solid', false);
      steam(.1, 0, 2.7, 1, 8);
    }, 1.4, 1.5, 0, .85);
  }],
  ['abierto-y-cerrado', 'An open shop door, an umbrella, a rain cloud coming', () => {
    T.land([2.8, 2.2], 'pave', K(168, 160, 144));
    put(() => {
      bx(-2.4, -.6, 0, 2.4, 0, 3.6, K(246, 214, 160), K(246, 214, 160));
      onWall('y', 0, -1.4, -.2, 0, 2.6, rampOf(INKC)[1]); onWall('y', 0, -1.35, -.25, 1.5, 2.55, rampOf(K(250, 220, 120))[3]); leaf(-.2, 0, 1.2, 0, 2.6, PI / 2 + .45, (t, z) => rampOf(K(176, 100, 56))[z > 1.9 ? 3 : 2]);
      windowOn('y', 0, 1.4, 1.7, 1.2, 1.2);
      for (let a = -2.4; a < 2.4; a += .5) bx(a, 0, 2.9, a + .5, .9, 3.0, Math.round((a + 2.4) / .5) % 2 ? RED : WHITE, Math.round((a + 2.4) / .5) % 2 ? RED : WHITE, false);
    }, 0, -1.0, 0, 1.0);
    put(() => { cap([0, 0, 0], [0, 0, 2.4], .06, .06, WOODD, 'solid'); lathe(0, 0, [[0, 2.6], [.9, 2.0], [1.5, 1.7], [1.4, 1.65], [0, 2.6]], (z, f, r, seg) => (Math.floor(f / PI * 3.5) % 2 ? BUSB : mixc(BUSB, WHITE, .6)), { g: .15, shadow: true }); }, 1.8, 1.2, 0, .7);
    cloud(-1.6, -2.2, 5.0, .75); rain(-1.6, -2.2, 4.3, .75, 7);
  }],
  ['izquierda-o-derecha', 'A signpost pointing two ways, a kite beside it', () => {
    T.land(2.4, 'pave', K(168, 160, 144));
    put(() => {
      cap([0, 0, 0], [0, 0, 4.2], .13, .13, WOODD, 'solid');
      const arrow = (dir, z, c) => sheet(RIGHT0[0] * dir * 1.0, RIGHT0[1] * dir * 1.0, z, 1.2, .35, (a, b) => { const q = a * dir; return (q > -1.2 && q < .6 && Math.abs(b) < .3) || (q >= .6 && Math.abs(b) < .35 * (1.2 - q) / .6 + 0) ? c : null; });
      arrow(1, 3.6, K(236, 190, 60)); arrow(-1, 2.8, K(230, 90, 70));
    }, -.6, -.2, 0, 1.0);
    put(() => {
      sheet(0, 0, 4.4, .7, .9, (a, b) => (Math.abs(a) / .7 + Math.abs(b) / .9 < 1 ? (a * b > 0 ? K(230, 70, 80) : K(250, 210, 60)) : null)); cap([0, 0, 3.5], [.5, .5, 0], .015, .015, WHITE, 'solid', false);
    }, 1.7, .6, 0, 1.0);
  }],
  ['sigue-derecho', 'A block of ice on a little cart going down the street', () => {
    T.land([4.0, 1.6], (x, y) => (Math.abs(y) < .05 && Math.floor((x + 40) / .8) % 2 ? 'cement' : 'road'), K(76, 76, 84));
    put(() => {
      bx(-1.3, -.8, .5, 1.3, .8, .65, WOODL, WOODL); for (const [x, y] of [[-1.0, -.85], [1.0, -.85], [-1.0, .85], [1.0, .85]]) ball(x, y, .4, .4, INKC, 'solid');
      cap([1.3, 0, .65], [2.5, 0, 1.4], .07, .07, STEEL, 'solid'); bx(-1.0, -.6, .65, 1.0, .6, 1.8, K(176, 220, 240), K(214, 242, 252)); onWall('y', .6, -.9, .9, .8, 1.7, rampOf(K(226, 248, 255))[3]);
    }, -.6, 0, 0, 1.0);
  }],
  ['al-frente-y-detras', 'A camera on its stand in front of two children posing', () => {
    T.land(2.6, 'pave', K(168, 160, 144));
    word('niño', -.9, -1.4, 1.0); word('niña', .8, -1.5, 1.0);
    put(() => {
      for (const [a, b] of [[-.7, .0], [.5, .6], [.5, -.6]]) cap([0, 0, 2.3], [a * 1.2, b * 1.2, 0], .06, .06, WOODD, 'solid');
      bx(-.5, -.35, 2.3, .5, .35, 3.1, K(60, 62, 72), K(84, 86, 98)); ball(.6, 0, 2.7, .3, STEEL, 'gloss'); ball(.62, 0, 2.7, .15, K(40, 60, 120), 'gloss', false); bx(-.2, -.2, 3.1, .2, .2, 3.3, K(200, 200, 210), K(200, 200, 210), false);
    }, 1.0, 1.3, 0, .9);
  }],
]);
const RIGHT0 = KT.RIGHT;
})();
