/* Story #379: the park (parque): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, screenPt } = T.KT, CL = T.KT.c, KT = T.KT;
const R = T.R, { put, word, land, bench, basket, tree, sheet, disc, flat } = T;
const { WHITE, INKC, WOOD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI;

const pathAlong = (x, y) => (Math.abs(x + y) < .75 ? 'path' : 'grass');
const pondAt = (cx, cy, r, other = 'grass') => (x, y) => (hyp(x - cx, y - cy) < r ? 'pond' : other);
const GREYB = [K(150, 154, 166), K(104, 108, 122), K(190, 192, 204), K(230, 120, 140)];
const duck = (u, v, c, s, z = 0) => put(() => KT.duckAt(c[0], c[1], c[2]), u, v, z, s);
const DUCKY = [K(252, 214, 50), K(226, 164, 30), K(244, 128, 30)], DUCKW = [K(250, 248, 244), K(206, 206, 214), K(244, 128, 30)], DUCKK = [K(52, 50, 60), K(30, 28, 36), K(244, 128, 30)];
const boat = T.boat;
const pigeon = (u, v, s) => put(() => KT.birdAt(...GREYB), u, v, 0, s);
const { at, benchL } = T;
const RIGHT = KT.RIGHT;
function umbrella(c) {
  {
    cap([0, 0, .28], [2.3, 0, .28], .3, .04, c, 'solid');
    for (let t = .2; t < 2.2; t += .55) cap([t, 0, .28], [t + .1, 0, .28], .31 * (1 - t / 2.6), .31 * (1 - t / 2.6), mixc(c, WHITE, .4), 'solid', false);
    cap([-.0, 0, .28], [-.9, 0, .28], .06, .06, WOODD(), 'solid');
    cap([-.9, 0, .28], [-1.1, 0, .0], .06, .06, WOODD(), 'solid', false);
    ball(2.35, 0, .28, .05, STEEL, 'solid', false);
  }
}
const WOODD = () => CL.WOODD;
function hatObj(c, band) {
  lathe(0, 0, [[.95, 0], [1.0, .05], [.62, .12], [.55, .12], [.55, .7], [.4, .78], [0, .74]], (zz, f, r, seg) => (seg === 3 && zz < .35 ? band : c), { g: .2, shadow: true });
}

T.place('parque', [168, 214, 162], ['The park: a path, a big tree, a pond with a duck and a bench', () => {
  land(4.4, (x, y) => (hyp(x + .6, y - 1.4) < 1.5 ? 'pond' : (Math.abs(x - y) < .7 && x + y > -2 ? 'path' : 'grass')));
  tree(-2.0, -1.4, .95, 380);
  bench(1.8, -2.4, 0, 2.4, .9);
  put(() => KT.duckAt(...DUCKY), -1.4, 1.4, -.05, .6);
  put(() => { ball(0, 0, .4, .5, K(70, 140, 64), 'rough'); ball(.6, -.2, .3, .35, K(84, 156, 70), 'rough'); }, 2.4, 3.4);
}], [
  ['uno-dos-tres', 'Canelo trotting along a path to a big tree', () => {
    land(2.8, pathAlong); tree(2.6, -.3, .85, 320); word('perro', -.9, .3, .7);
  }],
  ['donde-esta-el-gato', 'A cat up in a tree, its basket waiting below', () => {
    land(2.2, 'grass'); tree(0, -.3, 1.0, 340); word('gato', .3, 2.4, .5, 3.2); basket(1.5, 1.5, 0, 1.0, .8);
  }],
  ['rapido-despacio', 'Canelo beside a bunch of three guineos', () => {
    land(2.6, pathAlong); word('perro', -1.2, .3, .75); for (const [du, dv, z] of [[0, .45, 0], [.1, -.15, 0], [.05, .15, .45]]) word('guineo', 1.6 + du, .3 + dv, .5, z);
  }],
  ['la-bola', 'Canelo with the ball at his paws', () => {
    land(2.4, 'grass'); word('perro', -.7, 0, .85); word('bola', 1.6, .9, .4);
  }],
  ['arriba-abajo', 'A ball stuck high in a tree', () => {
    land(2.0, 'grass'); tree(0, -.2, 1.0, 340); word('bola', .5, 2.3, .45, 3.7);
  }],
  ['otra-vez', 'Canelo leaping after a ball, a puddle below', () => {
    land(2.7, 'grass'); put(() => disc(0, 0, .03, 1.1, K(104, 152, 196), (a, b) => (hash(Math.floor(a * 9), Math.floor(b * 9)) > .9 ? K(190, 220, 240) : K(104, 152, 196))), -.7, 1.0);
    word('perro', -1.2, -.2, .8, 1.3); word('bola', 1.9, -.9, .4, 2.6);
  }],
  ['pan-para-el-pato', 'A duck on the pond, a piece of bread floating in front of it', () => {
    land(2.6, pondAt(0, 0, 2.3)); duck(-.5, .2, DUCKY, .7, -.1); word('pan', 1.5, .9, .22, -.05);
  }],
  ['los-botes', 'Three toy boats on the pond: red, blue and green', () => {
    land(2.7, pondAt(0, 0, 2.6)); boat(-1.8, -.2, RED, .55); boat(.1, .8, BLUE, .55); boat(1.8, -.3, GREEN, .55);
  }],
  ['cual', 'Three ducks by a little dock: yellow, white and black', () => {
    land(2.8, (x, y) => (x + y > -1.7 ? 'pond' : 'grass'));
    put(() => { bx(-2.3, -1.0, -.05, 2.3, -.1, .3, WOOD, WOODL); for (let a = -2.1; a < 2.3; a += .8) bx(a, -1.02, -.05, a + .06, -.08, .32, CL.WOODD, CL.WOODD, false); for (const a of [-2.2, 2.2]) bx(a - .1, -1.1, -.4, a + .1, -.9, .8, CL.WOODD); }, 0, -.7);
    duck(-2.0, 1.3, DUCKY, .6, -.1); duck(0, 1.7, DUCKW, .6, -.1); duck(2.0, 1.2, DUCKK, .6, -.1);
  }],
  ['la-piragua', 'A piragua on the park bench, a pigeon nearby', () => {
    land(2.5, 'grass'); put(() => { benchL(3.0); at(R.piragua, 1.5, .4, .8, .38); }, -1.0, -.5); pigeon(1.6, 1.3, .55);
  }],
  ['senor-senora', 'A forgotten umbrella and a hat on the park bench', () => {
    land(2.5, 'grass'); put(() => { benchL(3.0); at(() => umbrella(RED), .3, .4, .8, .8); at(() => hatObj(K(112, 90, 76), K(190, 56, 50)), 2.3, .4, .8, .55); }, -1.1, -.5);
  }],
  ['el-bebe-duerme', 'The baby asleep on a blanket, toys around', () => {
    land(2.8, 'grass');
    put(() => { bx(-2.5, -1.8, 0, 2.5, 1.8, .1, K(240, 190, 90), K(240, 190, 90), false); flat(-2.5, -1.8, 2.5, 1.8, .105, null, (a, b) => (Math.floor((a + 5) * 1.6) % 2 ? K(236, 150, 150) : null)); }, 0, 0);
    word('bebé', -.2, .1, .9, .1); word('bola', 2.0, 1.2, .25, .1); put(() => { bx(-.3, -.3, 0, .3, .3, .6, K(220, 70, 70)); }, -1.9, -1.0, .1);
    put(() => bx(-.3, -.3, 0, .3, .3, .6, K(70, 120, 210)), -1.2, -1.45, .1); word('pato', 1.3, -1.2, .22, .1);
  }],
]);
})();
