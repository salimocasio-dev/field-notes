/* Story #379: the diner (fonda): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt, heap, eggProf } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, steam, sheet, candle, flat, disc, glassOf, rtable, jar, glow } = T;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK, GREY } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI, RIGHT0 = KT.RIGHT;
const dinerFloor = (h = 2.8) => T.land(h, 'plank');
const CLOTH = K(236, 90, 100), CLOTH2 = K(250, 244, 226);
const tableCl = (u, v, s = 1, cl = CLOTH, r = 1.5) => rtable(u, v, 0, r, 1.4, WOODL, cl, s);
const OJ = K(255, 150, 20), LEM = K(255, 244, 150), COLA = K(110, 60, 40);
function sweet(x, y, z, c) { ball(x, y, z, .24, c, 'gloss', false); for (const s of [-1, 1]) cap([x + s * .22, y, z], [x + s * .46, y + .12, z + .1 * s], .09, .02, mixc(c, WHITE, .5), 'solid', false); }
function bowlL(fill, r = 1.1) { lathe(0, 0, vessel([[0, 0], [r * .45, 0], [r, r * .9]], .07, [[r * .93, r * .86], [r * .4, .12], [0, .1]]), (z, f, rr, seg) => (seg < 3 && z > r * .4 && z < r * .55 ? K(70, 120, 200) : seg < 3 ? WHITE : K(224, 230, 238)), { g: .2, spec: .04 }); if (fill) lathe(0, 0, [[r * .95, r * .8], [0, r * .8]], fill, { g: .2, shadow: false }); }
function potL() { lathe(0, 0, vessel([[0, 0], [1.1, 0], [1.2, .1], [1.2, 1.5]], .1, [[1.1, 1.4], [1.05, .2], [0, .15]]), (z, f, r, seg) => (seg < 3 ? K(166, 174, 192) : K(120, 126, 140)), { g: .2, spec: .05 }); lathe(0, 0, [[1.1, 1.3], [0, 1.3]], K(220, 120, 60), { g: .2, shadow: false }); for (const a of [0, PI]) { const d = KT.gd(a); bx(d[0] * 1.15 - .12, d[1] * 1.15 - .12, 1.0, d[0] * 1.6 + .12, d[1] * 1.6 + .12, 1.15, INKC); } }

T.place('fonda', [200, 156, 214], ['The diner: tables with tablecloths and the counter', () => {
  dinerFloor(4.0);
  const WL = K(246, 214, 186);
  bx(-4.0, -4.0, 0, 4.0, -3.75, 5.6, WL, WL, false); bx(-4.0, -4.0, 0, -3.75, 4.0, 5.6, WL, WL, false);
  windowOn('y', -3.75, 2.6, 3.4, 1.8, 1.5); windowOn('x', -3.75, .8, 3.4, 1.8, 1.5);
  at(() => { bx(-3.0, -.8, 0, 3.0, .8, 1.7, K(176, 100, 70), K(176, 100, 70)); bx(-3.1, -.9, 1.7, 3.1, .9, 1.9, WOODL, WOODL); onWall('y', .8, -2.8, 2.8, .3, 1.4, rampOf(K(140, 76, 54))[2]); for (const x of [-1.8, 0, 1.8]) at(R.plato, x * .9, 0, 1.9, .3); at(R.taza, 1.0, .1, 1.9, .24); }, .2, -2.8, 0, .75);
  tableCl(-1.9, 1.0, .85); tableCl(1.7, 1.9, .85, CLOTH2);
  for (const [u, v] of [[-1.9, 1.0], [1.7, 1.9]]) { glassOf(u - .3, v, 1.4 * .85, K(120, 190, 250), 1.2, .3, .7); candle(u + .3, v, 1.4 * .85, .7, K(250, 240, 220), .8); }
  word('silla', -3.3, 1.8, .55); word('silla', 3.0, 3.0, .55);
}], [
  ['bienvenidos', 'The diner\'s open door, a table with flowers inside', () => {
    dinerFloor(2.8);
    put(() => {
      bx(-2.8, -1.0, 0, 2.8, -.7, 3.8, K(250, 214, 150), K(250, 214, 150), false);
      onWall('y', -.69, -2.0, -.4, 0, 2.7, rampOf(INKC)[1]); onWall('y', -.68, -2.05, -.35, 2.6, 2.75, rampOf(WHITE)[3]); leaf(-.4, -.68, 1.6, 0, 2.6, PI / 2 + .5, (t, z) => (z > 1.6 && z < 2.3 ? rampOf(K(160, 210, 240))[3] : rampOf(K(70, 140, 190))[t < .1 ? 2 : 3]));
      windowOn('y', -.69, 1.5, 1.7, 1.4, 1.2);
      for (let a = -2.8; a < 2.8; a += .5) bx(a, -.7, 3.0, a + .5, .2, 3.1, Math.round((a + 2.8) / .5) % 2 ? RED : WHITE, Math.round((a + 2.8) / .5) % 2 ? RED : WHITE, false);
    }, 0, 0, 0, 1.0);
    tableCl(.2, 1.4, .8); put(() => { lathe(0, 0, [[.25, 0], [.35, .5], [.2, .8], [.0, .8]], K(120, 190, 230), { g: .2 }); for (const [x, y, c] of [[-.2, 0, K(240, 90, 140)], [.25, .1, YELLOW], [0, -.2, K(250, 120, 60)]]) { cap([0, 0, .7], [x, y, 1.3], .04, .04, GREEN, 'solid', false); ball(x, y, 1.4, .26, c, 'solid', false); } }, .2, 1.4, 1.4 * .8, .8);
  }],
  ['esta-libre', 'A free table for two, a saucer with three wrapped sweets', () => {
    dinerFloor(2.6);
    tableCl(-.2, -.2, 1.0, CLOTH2, 1.5); word('silla', -2.2, .1, .6); word('silla', 1.8, -.7, .6);
    put(() => { lathe(0, 0, KT.plateProf(.9), KT.plateCol(.9, K(236, 150, 160)), { g: .2 }); sweet(-.3, -.1, .35, RED); sweet(.3, -.1, .35, K(70, 180, 90)); sweet(0, .35, .35, YELLOW); }, -.2, -.2, 1.4, 1.0);
  }],
  ['con-y-sin', 'A table with three lit candles, a glass and a plate', () => {
    dinerFloor(2.5);
    tableCl(0, 0, 1.0, CLOTH, 1.7);
    for (const [x, y] of [[-.6, -.4], [.2, -.6], [.8, -.1]]) candle(...xy(x, y), 1.4, 1.1, K(250, 240, 220), 1.0);
    glassOf(1.0, .9, 1.4, K(150, 200, 250), 1.5, .38, 1.0); word('plato', -.9, .9, .4, 1.4);
  }],
  ['que-hay-de-comer', 'The kitchen hatch with a bowl of soup and a plate of fish', () => {
    dinerFloor(2.8);
    put(() => {
      blockHoles(-2.6, -.8, 0, 2.6, -.4, 3.8, K(250, 226, 170), [[-1.5, 1.5, 1.4, 3.1]], 0, false);
      for (let a = -1.5; a <= 1.5; a += ST * .8) for (let z = 1.4; z <= 3.1; z += ST * .8) plot(a, -.7, z, rampOf(K(110, 70, 60))[z > 2.5 ? 1 : 2]);
      bx(-1.7, -.5, 1.3, 1.7, .4, 1.5, WOODL, WOODL);
      at(() => bowlL(K(224, 120, 50), .8), -.7, 0, 1.5, 1.0); at(() => { lathe(0, 0, KT.plateProf(1.0), KT.plateCol(1.0), { g: .2 }); at(R.pez, 0, 0, .1, .28); }, 1.0, 0, 1.5, 1.0);
      steam(-.7, 0, 2.2, .8, 7);
    }, 0, 0, 0, 1.0);
  }],
  ['tostones-y-mofongo', 'A plate of tostones and a mound of mofongo', () => {
    dinerFloor(2.5);
    put(() => {
      lathe(0, 0, KT.plateProf(2.4), KT.plateCol(2.4, K(236, 150, 160)), { g: .2, spec: .03 });
      heap(.8, -.2, .24, 1.0, .9, [K(206, 176, 90), K(176, 144, 70)], .4);
      for (let k = 0; k < 6; k++) ball(.8 + (hash(k, 1) - .5) * 1.2, -.2 + (hash(k, 2) - .5) * 1.2, .8 + hash(k, 3) * .3, .1, K(150, 70, 50), 'rough', false);
      [[-1.1, -.6, 0], [-1.0, .3, .12], [-.5, .9, 0], [-.3, -.3, .13], [-1.4, .1, .26]].forEach(([x, y, z]) => lathe(x, y, [[0, .24 + z], [.45, .24 + z], [.45, .36 + z], [0, .36 + z]], K(244, 192, 70), { g: .2, shadow: false }));
    }, 0, 0, 0, .95);
  }],
  ['las-bebidas', 'A tall glass of orange juice, a soda and a lemonade', () => {
    dinerFloor(2.6);
    glassOf(...xy(-1.6, 0), 0, OJ, 3.0, .55, 1.0, true); T.bottle(0, .4, 0, COLA, 2.6, .5, 1.0, RED); glassOf(...xy(1.5, 0), 0, LEM, 2.4, .6, 1.0);
    put(() => { ball(0, 0, 0, .3, K(250, 232, 90), 'rough', false); }, 1.0, .1, 2.4);
  }],
  ['prueba', 'A jar of lemonade with three glasses', () => {
    dinerFloor(2.6);
    put(() => { lathe(0, 0, [[0, 0], [.9, 0], [1.0, .1], [1.0, 2.4], [.85, 2.5], [.8, 2.9], [0, 2.9]], (z, f, r, seg) => (z < 2.1 ? mixc(K(214, 238, 250), LEM, .75) : seg === 5 ? STEEL : K(214, 238, 250)), { g: .2, spec: .06 }); KT.handleArc(0, 0, KT.gd(0), .9, 1.5, .5, .8, .1, K(214, 238, 250)); }, -1.3, -.4, 0, 1.0);
    for (const [u, v] of [[.6, -.3], [1.6, .3], [1.0, 1.3]]) glassOf(u, v, 0, LEM, 1.6, .45, 1.0);
  }],
  ['falta-algo', 'The salt, the sugar, a bucket of ice and napkins on a side table', () => {
    dinerFloor(2.3);
    put(() => { bx(-2.0, -1.1, 1.3, 2.0, 1.1, 1.5, WOODL, WOODL); for (const [x, y] of [[-1.8, -.9], [1.8, -.9], [-1.8, .9], [1.8, .9]]) bx(x - .1, y - .1, 0, x + .1, y + .1, 1.3, WOODD); }, 0, 0, 0, 1.0);
    word('sal', -1.5, .1, .8, 1.5); word('azúcar', -.1, .1, .7, 1.5);
    put(() => { lathe(0, 0, vessel([[0, 0], [.5, 0], [.75, 1.0]], .06, [[.7, .95], [0, .3]]), (z, f, r, seg) => (seg < 3 ? STEEL : K(200, 224, 240)), { g: .2, spec: .06 }); for (let k = 0; k < 7; k++) ball((hash(k, 1) - .5) * .8, (hash(k, 2) - .5) * .8, 1.0 + hash(k, 3) * .25, .22, K(214, 240, 252), 'gloss', false); }, 1.3, -.2, 1.5, 1.4);
    put(() => { for (let k = 0; k < 4; k++) bx(-.55, -.55, k * .12, .55, .55, k * .12 + .1, k % 2 ? WHITE : K(248, 244, 236), WHITE, false); bx(-.6, -.1, .2, .6, .1, .5, RED, RED, false); }, .6, 1.4, 1.5, 1.2);
  }],
  ['mas-y-menos', 'A pot with a ladle and a bowl', () => {
    dinerFloor(2.6);
    put(potL, -.9, -.3, 0, 1.0); put(() => { cap([0, 0, 1.0], [.9, .4, 1.7], .07, .07, STEEL, 'solid'); ball(.95, .42, 1.75, .25, STEEL, 'solid'); }, -.9, -.3, 0, 1.0);
    put(() => bowlL(null, 1.0), 1.8, .9, 0, 1.0);
  }],
  ['el-postre', 'A cup with three scoops of ice cream and a flan', () => {
    dinerFloor(2.6);
    put(() => {
      lathe(0, 0, [[0, 0], [.5, 0], [.12, .35], [.12, .8], [.8, 1.3], [.78, 1.3], [0, .85]], (z, f, r, seg) => K(214, 238, 250), { g: .2, spec: .06 });
      for (const [x, y, z, c] of [[-.3, 0, 1.55, K(240, 150, 190)], [.35, .1, 1.5, K(250, 244, 226)], [0, -.3, 1.45, K(120, 76, 50)], [.0, .0, 2.0, K(250, 244, 226)]]) ball(x, y, z, .5, c, 'rough');
      ball(0, 0, 2.55, .12, RED, 'gloss', false);
    }, -1.3, -.2, 0, 1.0);
    put(() => { lathe(0, 0, KT.plateProf(1.5), KT.plateCol(1.5, K(236, 150, 160)), { g: .2 }); lathe(0, 0, [[0, .24], [1.0, .24], [.9, .75], [.5, 1.0], [0, 1.0]], K(236, 170, 70), { g: .2 }); lathe(0, 0, [[.5, 1.0], [.8, .85], [.9, .5], [1.0, .26], [1.3, .26], [1.3, .3], [.9, .8], [.4, 1.02], [0, 1.02]], K(150, 76, 36), { g: .2, shadow: false }); }, 1.6, .8, 0, 1.0);
  }],
  ['la-cuenta-por-favor', 'The register and a glass jar of coins', () => {
    dinerFloor(2.6);
    put(() => { bx(-2.0, -1.2, 0, 2.0, 1.2, 1.5, WOOD, WOOD); bx(-2.1, -1.3, 1.5, 2.1, 1.3, 1.7, WOODL, WOODL); }, 0, 0, 0, 1.0);
    put(() => T.registerL(), -.8, -.2, 1.7, .6); jar(1.5, .6, 1.7, .75, 1.7, 1.0, true);
  }],
  ['buenas-noches', 'The last guagua of the night, its windows lit', () => {
    T.land([3.6, 2.0], (x, y) => (Math.abs(y - 1.0) < .05 && Math.floor((x + 40) / .8) % 2 ? 'cement' : 'road'), K(76, 76, 84));
    at(() => T.busL(K(244, 196, 60), false, true), -2.1, -1.3, 0, .8);
    put(() => { glow(0, 0, 0, .25, K(255, 240, 160)); }, 1.5, -.1, .8);
  }, true],
]);
})();
