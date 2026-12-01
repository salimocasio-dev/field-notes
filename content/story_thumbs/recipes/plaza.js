/* Story #379: the town square (plaza): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, benchL, steam, sheet, balloon, candle, flat, disc } = T, pl = KT.pl;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK, GREY } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI, RIGHT0 = KT.RIGHT;
const sq = (h = 2.8) => T.land(h, 'pave', K(168, 160, 144));
const PIG = [K(150, 154, 166), K(104, 108, 122), K(190, 192, 204), K(230, 120, 140)];
const pigeon = (u, v, s) => put(() => KT.birdAt(...PIG), u, v, 0, s);
const STONE = K(226, 214, 186);
// a clock face painted on a +y wall: centre (a, zc), radius r, hands at hour hh and minute mm
function clockOn(at0, a, zc, r, hh, mm) {
  const hand = (len, ang, col) => { for (let t = 0; t <= len; t += ST * .5) { const p = [a + sin(ang) * t, zc + cos(ang) * t]; for (const d of [0, .03]) plot(p[0] + d, at0 + .05, p[1], col); } };
  for (let x = -r; x <= r; x += ST * .6) for (let z = -r; z <= r; z += ST * .6) { const d = hyp(x, z); if (d <= r) plot(a + x, at0 + .03, zc + z, d > r - .08 ? rampOf(INKC)[2] : rampOf(K(252, 248, 232))[3]); }
  for (let k = 0; k < 12; k++) { const g = k / 12 * PI * 2; ball(a + sin(g) * r * .82, at0 + .05, zc + cos(g) * r * .82, .04, INKC, 'solid', false); }
  hand(r * .52, (hh % 12) / 12 * PI * 2, rampOf(INKC)[1]); hand(r * .78, mm / 60 * PI * 2, rampOf(INKC)[1]);
  ball(a, at0 + .06, zc, .06, RED, 'solid', false);
}
function cakeL(r, h, frost, sponge, z0) {
  lathe(0, 0, [[0, z0], [r, z0], [r, z0 + h], [0, z0 + h]], (z, f, rr, seg, lx, ly) => (seg === 2 ? (hash(Math.floor(lx * 12), Math.floor(ly * 12)) > .93 ? K(255, 230, 90) : frost) : z > z0 + h - .22 ? frost : sponge), { g: .2 });
}
function towerL() {
  bx(-1.6, -1.6, 0, 1.6, 1.6, 5.0, STONE, STONE); bx(-1.75, -1.75, 5.0, 1.75, 1.75, 5.2, K(180, 90, 70), K(180, 90, 70));
  clockOn(1.6, 0, 3.6, 1.05, 10, 10);
  for (const z of [1.0, 2.0]) windowOn('y', 1.6, 0, z, .5, .6);
  lathe(0, 0, [[1.8, 5.2], [1.1, 6.2], [0, 7.2]], K(190, 80, 64), { g: .15 });
  bx(-.1, -.1, 7.1, .1, .1, 7.9, STEEL, STEEL, false);
}

T.place('plaza', [122, 206, 192], ['The town square: the clock tower, the kiosk, a bench and pigeons', () => {
  sq(3.6);
  put(towerL, -.9, -2.7, 0, .7);
  put(() => {
    bx(-2.0, -1.0, 0, 2.0, 1.0, 1.6, K(214, 100, 80), K(214, 100, 80)); bx(-2.1, -1.1, 1.6, 2.1, 1.1, 1.78, STONE, STONE);
    for (let a = -2.0; a < 2.0; a += .5) bx(a, 1.0, 3.4, a + .5, 1.6, 3.5, Math.round((a + 2) / .5) % 2 ? RED : WHITE, Math.round((a + 2) / .5) % 2 ? RED : WHITE, false);
    for (const a of [-1.9, 1.9]) bx(a - .08, .9, 1.6, a + .08, 1.1, 3.4, WOODD);
    bx(-2.0, -1.0, 3.4, 2.0, 1.0, 3.5, RED, RED, false);
  }, 2.6, .3, 0, .6);
  put(() => benchL(2.6), -3.0, 1.0, 0, .75);
  pigeon(-1.0, 2.2, .45); pigeon(.2, 2.6, .45);
}], [
  ['mucho-gusto', 'Pigeons walking along a bench towards a bag of bread', () => {
    sq(2.8);
    put(() => benchL(3.2), -2.4, -1.2, 0, .9);
    pigeon(-1.8, 1.1, .55); pigeon(-.5, 1.2, .55); pigeon(.8, 1.1, .55);
    put(() => { bx(-.6, -.45, 0, .6, .45, 1.1, K(200, 154, 96), K(214, 170, 110)); at(R.pan, 0, 0, 1.1, .4); }, 2.4, 1.1, 0, 1.0);
  }],
  ['de-donde-eres', 'A notice board with photos pinned on it', () => {
    sq(2.5);
    put(() => {
      for (const a of [-1.9, 1.9]) bx(a - .1, -.1, 0, a + .1, .1, 2.6, WOODD);
      bx(-2.4, -.15, 1.0, 2.4, .15, 4.4, WOOD, WOOD); paneY(.16, -2.25, 2.25, 1.15, 4.25, (a, z) => rampOf(K(210, 170, 110))[3 - (hash(Math.floor(a * 9), Math.floor(z * 9)) > .85 ? 1 : 0)]);
      let n = 0;
      for (const [a, z] of [[-1.5, 3.4], [0, 3.5], [1.5, 3.4], [-.8, 2.0], [.8, 1.9], [1.75, 2.1]]) {
        const c = [K(120, 190, 230), K(130, 200, 120), K(250, 200, 100), K(240, 140, 160)][n++ % 4];
        onWall('y', .17, a - .5, a + .5, z - .5, z + .5, rampOf(WHITE)[3]);
        paneY(.18, a - .4, a + .4, z - .4, z + .4, (x, y) => (y < z - .1 ? rampOf(mixc(c, GREEN, .4))[3] : rampOf(c)[3]));
        ball(a, .22, z + .52, .07, RED, 'gloss', false);
      }
    }, 0, -.3, 0, 1.0);
  }],
  ['hablo-espanol', 'The piragua cart with two visitors waiting', () => {
    sq(3.0);
    put(() => {
      const CB = K(70, 150, 200);
      bx(-1.5, -.8, .7, 1.5, .8, 2.0, CB, CB); bx(-1.55, -.85, 2.0, 1.55, .85, 2.15, WHITE, WHITE); for (const [x, y] of [[-1.0, .9], [1.0, .9]]) ball(x, y, .5, .5, INKC, 'solid');
      for (let k = 0; k < 4; k++) at(() => lathe(0, 0, [[0, 0], [.2, 0], [.3, 1.1], [0, 1.1]], [RED, YELLOW, GREEN, BLUE][k], { g: .2 }), -1.1 + k * .7, .3, 2.15);
      at(() => { cap([0, 0, 0], [0, 0, 2.6], .06, .06, STEEL, 'solid'); lathe(0, 0, [[1.45, 2.2], [1.5, 2.3], [0, 2.9]], (z, f) => (Math.floor(f / PI * 4) % 2 ? RED : WHITE), { g: .15 }); }, 0, -.3, 2.15);
      at(R.piragua, 1.0, .0, 2.15, .3);
    }, -.9, -.8, 0, .8);
    word('hombre', 1.8, 1.0, .95); word('mujer', 2.9, 1.7, .95);
  }],
  ['que-hora-es', 'The clock tower', () => { sq(2.0); put(towerL, 0, -.5, 0, 1.0); }],
  ['y-media', 'A clock at half past, a little figure peeking from its door', () => {
    sq(2.2);
    put(() => {
      bx(-1.5, -1.0, 0, 1.5, 1.0, 3.0, K(156, 100, 60), K(156, 100, 60)); gable(-1.8, -1.2, 1.8, 1.2, 3.0, 1.2, K(120, 70, 44), K(156, 100, 60));
      clockOn(1.0, 0, 2.0, .95, 6.5, 30);
      onWall('y', 1.0, -.5, .5, .0, .85, rampOf(INKC)[1]);
      ball(0, .96, .5, .34, K(222, 168, 124), 'solid'); ball(-.1, 1.0, .6, .05, INKC, 'solid', false); ball(.1, 1.0, .6, .05, INKC, 'solid', false); lathe(0, .96, [[.36, .6], [.2, .95], [0, 1.05]], RED, { g: .15, shadow: false });
      bx(-.26, .9, 0, .26, 1.0, .25, K(70, 120, 190), K(70, 120, 190), false);
    }, 0, -.6, 0, 1.2);
  }],
  ['bingo', 'A bingo card with beans on it', () => {
    sq(2.6);
    put(() => {
      bx(-2.0, -2.0, 0, 2.0, 2.0, .12, WHITE, WHITE); bx(-2.0, -2.0, .12, 2.0, -1.4, .14, K(214, 60, 52), K(214, 60, 52), false);
      flat(-2.0, -1.4, 2.0, 2.0, .145, null, (a, b) => ((Math.floor((a + 2) / .8 + .0) !== Math.floor((a + 2 - .08) / .8) || Math.floor((b + 1.4) / .68) !== Math.floor((b + 1.4 - .08) / .68)) ? K(60, 90, 160) : null));
      for (const [i, j] of [[0, 0], [1, 1], [2, 2], [3, 3], [4, 4], [3, 1], [1, 3], [2, 0], [0, 2]]) ball(-1.6 + i * .8, -1.06 + j * .68, .3, .26, K(110, 62, 38), 'rough');
    }, 0, 0, 0, 1.0);
  }],
  ['un-cafe-para-la-maestra', 'A cup of coffee beside a glass dome with three quesitos', () => {
    sq(2.6);
    word('café', -1.5, .2, .8);
    put(() => {
      lathe(0, 0, KT.plateProf(1.5), KT.plateCol(1.5, K(236, 150, 160)), { g: .2 });
      for (const [x, y] of [[-.5, 0], [.5, -.3], [.2, .5]]) bx(x - .3, y - .3, .26, x + .3, y + .3, .6, K(232, 170, 64), K(246, 198, 96), false);
      const G = K(210, 236, 248);
      for (let th = 0; th < PI * 2; th += .09) for (let ph = 0; ph < PI / 2; ph += .1) if (hash(Math.floor(th * 10), Math.floor(ph * 10)) > .72 || ph > 1.5) pl(cos(th) * cos(ph) * 1.3, sin(th) * cos(ph) * 1.3, .24 + sin(ph) * 1.25, G, 3.3, 0);
      ball(0, 0, 1.55, .12, STEEL, 'gloss', false);
    }, 1.6, .0, 0, 1.0);
  }],
  ['en-que-trabajas', 'A hammer, a paintbrush and a book left on the kiosk counter', () => {
    sq(2.8);
    put(() => {
      bx(-3.0, -.8, 0, 3.0, .8, 1.4, K(214, 100, 80), K(214, 100, 80)); bx(-3.1, -.9, 1.4, 3.1, .9, 1.6, STONE, STONE); onWall('y', .8, -2.7, 2.7, .3, 1.1, rampOf(K(176, 76, 60))[2]);
      at(() => { cap([-1.0, 0, .2], [.9, 0, .2], .1, .1, WOOD, 'solid'); bx(.7, -.3, .0, 1.3, .3, .5, STEEL, STEEL); }, -1.6, -.2, 1.6, 1.5);
      at(() => { cap([-.9, 0, .1], [.6, 0, .1], .07, .07, WOODL, 'solid'); cap([.6, 0, .1], [1.1, 0, .1], .12, .1, K(60, 110, 200), 'solid'); cap([-1.0, 0, .1], [-.9, 0, .1], .08, .08, STEEL, 'solid', false); }, .3, .1, 1.6, 1.5);
      at(() => { bx(-.6, -.45, 0, .6, .45, .25, K(70, 130, 90), K(70, 130, 90)); bx(-.55, -.4, .05, .58, .43, .2, WHITE, WHITE, false); }, 2.0, -.1, 1.6, 1.5);
    }, 0, 0, 0, .95);
  }],
  ['cuantos-anos-tienes', 'A tower of three cakes with candles', () => {
    sq(2.0);
    put(() => {
      cakeL(1.7, .95, K(240, 130, 160), K(236, 190, 100), 0); cakeL(1.25, .95, K(250, 244, 220), K(236, 190, 100), .95); cakeL(.8, .95, K(120, 190, 230), K(236, 190, 100), 1.9);
      for (let k = 0; k < 4; k++) { const a = k / 4 * PI * 2; candle(...xy(cos(a) * .4, sin(a) * .4), 2.85, .7, [RED, BLUE, YELLOW, GREEN][k], 1.0); }
    }, 0, 0, 0, 1.0);
  }],
  ['el-lunes-hay-frutas', 'A board with picture cards, three balloons tied to its post', () => {
    sq(2.5);
    put(() => {
      cap([0, 0, 0], [0, 0, 3.2], .1, .1, WOODD, 'solid'); bx(-1.9, -.12, 1.3, 1.9, .12, 4.3, K(80, 140, 196), K(80, 140, 196));
      onWall('y', .13, -1.8, 1.8, 1.4, 4.2, rampOf(K(80, 140, 196))[3]);
      let n = 0;
      for (const [a, z] of [[-1.2, 3.6], [0, 3.6], [1.2, 3.6], [-1.2, 2.2], [0, 2.2], [1.2, 2.2]]) {
        const c = [K(214, 60, 52), K(250, 214, 60), K(240, 140, 34), K(80, 170, 70), K(130, 70, 160), K(240, 110, 150)][n++];
        paneY(.14, a - .5, a + .5, z - .5, z + .5, (x, y) => (hyp(x - a, y - z) < .4 ? rampOf(c)[3] : rampOf(K(250, 250, 244))[3]));
      }
    }, -.4, .4, 0, 1.0);
    for (const [du, dz, c] of [[-.7, 4.8, RED], [.2, 5.4, BLUE], [1.0, 4.9, K(70, 180, 90)]]) put(() => balloon(du, 0, dz, c, 1), -.4, .4, 0, 1);
  }],
  ['el-fin-de-semana', 'A kite with three paper bows on its tail', () => {
    sq(2.0);
    put(() => {
      sheet(0, 0, 4.4, .95, 1.2, (a, b) => (Math.abs(a) / .95 + Math.abs(b) / 1.2 < 1 ? (a * b > 0 ? K(230, 70, 80) : K(250, 210, 60)) : null));
      let prev = [0, 0, 3.2]; const cols = [BLUE, K(70, 180, 90), K(240, 130, 170)];
      for (let k = 1; k <= 9; k++) { const t = k / 9, p = [RIGHT0[0] * sin(t * 6) * .5, RIGHT0[1] * sin(t * 6) * .5, 3.2 - t * 3.1]; cap(prev, p, .02, .02, WHITE, 'solid', false); prev = p; if (k % 3 === 0) { const c = cols[k / 3 - 1]; sheet(p[0], p[1], p[2], .38, .2, (a, b) => (Math.abs(a) < .08 || Math.abs(b) < (Math.abs(a) - .05) * .8 + .0 && Math.abs(a) < .38 ? c : null)); } }
    }, 0, 0, 0, 1.0);
  }],
  ['hoy-y-manana', 'Abuela on the plaza bench with her basket', () => {
    sq(2.8);
    put(() => benchL(3.0), -1.1, -.7, 0, 1.0);
    T.sitAbuela(-.3, .65, 1.0, .8); T.basket(.95, 1.1, .8, .5, .4, 1.0);
  }],
]);
})();
