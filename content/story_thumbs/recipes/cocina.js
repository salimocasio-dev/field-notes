/* Story #379: the kitchen (cocina): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt, heap, handleArc, eggProf } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { put, at, word, land, basket, rtable, glassOf, steam, candle, sheet, flat, disc, plate } = T;
const { WHITE, INKC, WOOD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI;

const FLOOR = K(210, 200, 180);
const kfloor = (h = 2.8) => T.land(h, 'floor', FLOOR);
const GOLD = K(236, 170, 60), BEANR = [K(150, 44, 34), K(112, 30, 26)];
function stoveL() {
  bx(-2.4, -1.3, 0, 2.4, 1.3, 1.5, WHITE, WHITE);
  onWall('y', 1.3, -1.9, 1.9, .2, 1.1, rampOf(K(40, 40, 48))[1]); onWall('y', 1.3, -1.7, 1.7, .35, .95, rampOf(K(86, 106, 126))[2]);
  cap([-1.7, 1.38, 1.25], [1.7, 1.38, 1.25], .05, .05, STEEL, 'solid', false);
  bx(-2.4, -1.3, 1.5, 2.4, 1.3, 1.62, K(50, 50, 58), K(50, 50, 58), false);
  for (const [bx0, by0] of [[-1.2, -.5], [1.2, -.5], [-1.2, .6], [1.2, .6]]) for (let r = .08; r <= .5; r += ST) for (let a = 0; a < 6.3; a += ST / r) plot(bx0 + cos(a) * r, by0 + sin(a) * r, 1.63, r < .25 ? rampOf(K(30, 28, 32))[1] : rampOf(K(110, 108, 118))[3]);
  for (const x of [-1.8, -.6, .6, 1.8]) ball(x, 1.36, 1.38, .09, INKC, 'solid', false);
}
function potL(content, c = K(166, 174, 192)) {
  lathe(0, 0, vessel([[0, 0], [1.15, 0], [1.25, .1], [1.25, 1.4]], .1, [[1.14, 1.3], [1.1, .2], [0, .15]]), (z, f, r, seg) => (seg < 3 ? (z > .15 && z < .3 ? mixc(c, INKC, .5) : c) : mixc(c, INKC, .2)), { g: .2, spec: .05 });
  for (const a of [0, PI]) { const d = KT.gd(a); bx(d[0] * 1.2 - .15, d[1] * 1.2 - .15, 1.0, d[0] * 1.7 + .15, d[1] * 1.7 + .15, 1.2, INKC); }
  content();
}
const rice = () => heap(0, 0, 1.15, 1.1, .5, [K(252, 250, 244), K(228, 224, 212)], .45);
const beans = () => { lathe(0, 0, [[1.1, 1.1], [0, 1.1]], K(120, 40, 30), { g: .2, shadow: false }); for (let k = 0; k < 40; k++) { const a = hash(k, 1) * 6.28, q = Math.sqrt(hash(k, 2)) * .95; ball(cos(a) * q, sin(a) * q, 1.17, .13, BEANR[k % 2], 'rough', false); } };
function fridgeL(open = true) {
  const IN = K(228, 238, 244), OUT = K(236, 238, 242);
  bx(-1.3, -1.2, 0, 1.3, -1.0, 4.6, IN, IN, false); bx(-1.3, -1.2, 0, -1.1, 1.0, 4.6, IN, IN, false); bx(1.1, -1.2, 0, 1.3, 1.0, 4.6, OUT, OUT); bx(-1.3, -1.2, 4.4, 1.3, 1.0, 4.6, OUT, OUT); bx(-1.3, -1.2, 0, 1.3, 1.0, .25, OUT, OUT);
  for (const z of [1.5, 2.8]) bx(-1.1, -1.0, z, 1.1, .9, z + .1, K(190, 214, 230), K(200, 224, 238), false);
}

T.place('cocina', [246, 226, 128], ['The kitchen: the stove with a pot, the table set, the fridge', () => {
  T.land(4.2, 'floor', FLOOR);
  const WL = K(240, 230, 190);
  bx(-4.2, -4.2, 0, 4.2, -3.95, 5.6, WL, WL, false); bx(-4.2, -4.2, 0, -3.95, 4.2, 5.6, WL, WL, false);
  windowOn('y', -3.95, 2.4, 3.3, 1.8, 1.5); windowOn('x', -3.95, 1.0, 3.3, 1.8, 1.5);
  at(() => { stoveL(); at(() => potL(rice), 0, 0, 1.63, .55); }, -.6, -3.0, 0, .7);
  at(() => fridgeL(false), -3.0, -2.6, 0, .75);
  at(() => { R.mesa(); for (const [x, y] of [[-1.1, .1], [1.1, -.1]]) { at(R.plato, x, y, 2.25, .4); at(R.taza, x + .1, y - .75, 2.25, .22); } }, 1.0, 1.2, 0, .75);
}], [
  ['la-mesa', 'A table set with plates and cups', () => {
    kfloor(2.8);
    put(() => { R.mesa(); for (const [x, y] of [[-1.1, .0], [1.1, .0]]) { at(R.plato, x, y, 2.25, .42); at(R.taza, x - .1, y - .95, 2.25, .24); } at(R.taza, 0, .9, 2.25, .24); }, 0, 0, 0, .95);
  }],
  ['la-cuchara', 'A spoon, a fork and a knife beside a plate of food', () => {
    kfloor(2.8);
    word('comida', 1.3, .2, .6); word('cuchara', -2.9, -.5, .8); word('tenedor', -2.6, .5, .8); word('cuchillo', -2.3, 1.5, .8);
  }],
  ['tengo-hambre', 'A plate of food and a glass of water side by side', () => {
    kfloor(2.6); word('comida', -.7, .3, .62); glassOf(2.0, -.2, 0, K(120, 190, 250), 2.4, .55, 1.0);
  }],
  ['arroz-con-habichuelas', 'Two pots on the stove: white rice and red beans', () => {
    kfloor(2.9); put(() => { stoveL(); at(() => potL(rice), -1.2, -.5, 1.63, .7); at(() => potL(beans, K(130, 96, 80)), 1.2, .55, 1.63, .7); }, 0, 0, 0, .95);
  }],
  ['el-pollo-y-el-huevo', 'A chicken leg and a fried egg on a plate, the salt beside them', () => {
    kfloor(2.8);
    put(() => {
      lathe(0, 0, KT.plateProf(2.3), KT.plateCol(2.3, K(196, 120, 60)), { g: .2 });
      cap([-.9, .6, .6], [.1, 1.1, 1.0], .4, .26, K(196, 112, 46), 'rough'); cap([.1, 1.1, 1.0], [.7, 1.4, 1.2], .12, .1, K(244, 236, 214), 'solid', false); ball(.78, 1.45, 1.25, .17, K(244, 236, 214), 'solid', false);
      disc(.4, -.6, .26, 1.0, WHITE, (a, b) => (hyp(a, b) < .62 + .18 * sin(Math.atan2(b, a) * 3) ? WHITE : null)); ball(.4, -.6, .5, .38, K(252, 190, 40), 'gloss');
    }, -.8, .2, 0, .82);
    word('sal', 2.5, .6, .38);
  }],
  ['cuidado', 'A pan of hot fritters and a steaming cup of chocolate', () => {
    kfloor(2.8);
    put(() => {
      lathe(0, 0, vessel([[0, 0], [1.1, 0], [1.6, .55]], .08, [[1.5, .5], [1.0, .1], [0, .08]]), K(70, 72, 82), { g: .2, spec: .04 }); cap([1.55, 0, .45], [3.1, 0, .6], .1, .1, K(70, 72, 82), 'solid');
      for (const [x, y] of [[-.5, -.3], [.4, -.5], [.5, .4], [-.4, .4], [0, 0]]) ball(x, y, .5, .38, K(222, 150, 54), 'rough', false);
    }, -1.3, .2, 0, .8);
    word('taza', 1.9, .8, .6); put(() => { lathe(0, 0, [[.66, 1.15], [0, 1.15]], K(92, 52, 30), { g: .2, shadow: false }); steam(0, 0, 1.2, 1, 8); }, 1.9, .8, 0, .6);
  }],
  ['no-hay-leche', 'The open fridge: a cheese, and an empty spot where the milk goes', () => {
    kfloor(2.5);
    put(() => {
      fridgeL(true); at(R.queso, -.35, -.2, 1.6, .26);
      flat(.15, -.6, .85, .0, 1.64, null, (a, b) => ((Math.abs(a - .15) < .05 || Math.abs(a - .85) < .05 || Math.abs(b + .6) < .05 || Math.abs(b) < .05) && (Math.floor(a * 14 + b * 14) % 2) ? K(120, 140, 200) : null));
    }, -.3, .1, 0, .85);
  }],
  ['para-los-pajaros', 'A picnic basket of fruit, guineos and bread', () => {
    kfloor(2.6);
    basket(0, .3, 0, 1.7, 1.3);
    put(() => { at(R.guineo, -.5, .0, 1.5, .5); at(R.guineo, .4, .2, 1.9, .5); at(R.pan, .5, -.5, 1.5, .5); ball(-.8, .6, 1.5, .45, K(212, 44, 40), 'gloss'); ball(.9, .5, 1.4, .4, K(240, 140, 34), 'rough'); }, 0, .3);
  }],
  ['jugo-de-china', 'A jug of orange juice with oranges beside it', () => {
    kfloor(2.7);
    put(() => {
      const LG = K(214, 238, 250), JO = K(252, 170, 40);
      lathe(0, 0, vessel([[0, 0], [.9, 0], [1.1, .3], [1.0, 2.6]], .06, [[.94, 2.5], [1.04, .3], [.8, .15], [0, .15]]), (z, f, r, seg) => (z < 2.2 && seg < 3 ? mixc(LG, JO, .8) : seg === 3 ? WHITE : seg > 3 && z < 2.2 ? mixc(LG, JO, .6) : LG), { g: .2, spec: .06 });
      lathe(0, 0, [[.95, 2.2], [0, 2.2]], JO, { g: .15, shadow: false });
      KT.handleArc(0, 0, KT.gd(0), 1.0, 1.4, .55, .9, .11, LG);
    }, -1.0, -.4, 0, .85);
    word('china', 1.5, 1.0, .65);
  }],
  ['que-quieres', 'A bread roll filled with cheese, the butter beside it', () => {
    kfloor(2.7);
    put(() => { R.pan(); turnedBox(.05, .15, .35, .55, .85, .6, -.5, K(250, 206, 66)); }, -.9, .0, 0, 1.0);
    word('mantequilla', 2.0, 1.0, .5);
  }],
  ['buen-provecho', 'A full lunch plate kept at an empty chair', () => {
    kfloor(2.8);
    rtable(.4, -.3, 0, 1.5, 1.4, WOODL, K(220, 70, 70), .9); word('comida', .4, -.3, .42, 1.25); word('silla', -2.0, 1.0, .5);
  }],
  ['cafe-con-azucar', 'A cup of coffee with sugar cubes and a spoon', () => {
    kfloor(2.6);
    word('café', -.7, -.2, .85); put(() => { for (const [x, y, a] of [[0, 0, .3], [.5, .35, .9], [.2, -.55, .1]]) turnedBox(x, y, 0, .42, .21, .21, a, K(252, 252, 250)); }, 1.8, .8); word('cuchara', 1.4, 2.1, .5);
  }],
]);
})();
