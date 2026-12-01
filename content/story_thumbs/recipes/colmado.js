/* Story #379: the corner shop (colmado): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt, heap, eggProf } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, basket, steam, sheet, flat, disc, can, bottle, jar } = T;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI;
const shop = (h = 2.8) => T.land(h, 'pave', K(168, 160, 144));
const CANC = [RED, K(240, 180, 40), GREEN, BLUE, K(236, 120, 40)], BOTC = [K(70, 150, 70), K(200, 120, 40), K(60, 100, 190), K(190, 60, 60)];
const wood = K(176, 124, 72);
const coin = (x, y, z, c = K(244, 196, 60)) => lathe(x, y, [[0, z], [.3, z], [.3, z + .07], [0, z + .07]], (zz, f, rr) => (rr > .23 ? mixc(c, INKC, .3) : c), { g: .15, shadow: false });
function counterL(w = 3.0) { bx(-w, -.9, 0, w, .9, 2.0, wood, wood); bx(-w - .1, -1.0, 2.0, w + .1, 1.0, 2.2, K(236, 226, 206), K(236, 226, 206)); onWall('y', .9, -w + .3, w - .3, .3, 1.7, rampOf(K(150, 100, 60))[2]); }
function shelfL(rows = 2, w = 2.4) {
  for (const x of [-w, w]) bx(x - .12, -.5, 0, x + .12, .5, rows * 1.7 + .3, WOODD);
  for (let r = 0; r <= rows; r++) bx(-w, -.5, r * 1.7, w, .5, r * 1.7 + .14, wood, WOODL);
}
const veg = {
  tomato: (x, y, z) => { ball(x, y, z + .5, .5, K(214, 44, 38), 'gloss'); ball(x, y, z + .98, .14, K(70, 140, 60), 'solid', false); },
  onion: (x, y, z) => { ball(x, y, z + .45, .45, K(226, 176, 90), 'rough'); cap([x, y, z + .8], [x, y, z + 1.15], .1, .03, K(190, 150, 80), 'solid', false); },
  potato: (x, y, z) => lathe(x, y, eggProf(.8, .5), (zz, f, r, seg, lx, ly) => (hash(Math.floor(lx * 14), Math.floor(ly * 14 + zz * 14)) > .88 ? K(130, 94, 56) : K(190, 150, 96)), { g: .2, ex: 1.35, rot: .5 }),
  plantain: (x, y, z, s = 1) => at(() => { const d = KT.gd(0); let prev = null; for (let k = 0; k <= 12; k++) { const t = k / 12 * 2 - 1, p = [d[0] * t * 1.5, d[1] * t * 1.5, .4 + .35 * t * t]; if (prev) cap(prev, p, .26, .26, K(96, 156, 60), 'solid'); prev = p; } }, x, y, z, s),
};

T.place('colmado', [226, 138, 160], ['The corner shop: the counter, shelves of cans and bottles, crates of fruit', () => {
  shop(4.0);
  put(() => { counterL(2.2); at(() => { bx(-1.2, -.5, 0, 1.2, .5, .3, STEEL, STEEL, false); for (const x of [-.7, 0, .7]) bx(x - .25, -.25, .3, x + .25, .25, .6, K(240, 190, 80), K(250, 214, 110), false); }, 0, 0, 2.2, .8); }, 0, 2.0, 0, .85);
  put(() => { shelfL(2, 2.0); for (let k = 0; k < 4; k++) { can(...xy(-1.5 + k * .8, 0), 1.84, CANC[k % 5], 1.0, .35); bottle(...xy(-1.5 + k * .8, 0), .14, BOTC[k % 4], 1.4, .28); bottle(...xy(-1.5 + k * .8, 0), 3.54, BOTC[(k + 1) % 4], 1.4, .28); } }, -1.6, -2.4, 0, .85);
  put(() => { bx(-1.1, -.8, 0, 1.1, .8, .8, wood, WOODL); for (const [x, y, c] of [[-.5, -.2, K(240, 140, 34)], [.4, .1, K(240, 140, 34)], [-.1, .35, K(250, 216, 60)], [.5, -.4, K(212, 44, 40)]]) ball(x, y, 1.15, .42, c, 'rough'); }, 2.3, -.3, 0, .8);
}], [
  ['el-colmado', 'The shop counter with a tray of warm quesitos', () => {
    shop(2.8);
    put(() => { counterL(2.6); at(() => { bx(-1.7, -.6, 0, 1.7, .6, .18, STEEL, STEEL, false); for (const [x, y] of [[-1.0, -.1], [-.2, .15], [.6, -.1], [1.2, .2], [-.4, -.3]]) { bx(x - .3, y - .3, .18, x + .3, y + .3, .55, K(232, 170, 64), K(246, 198, 96), false); } for (const x of [-.8, .4]) steam(x, 0, .6, 1, 7); }, 0, 0, 2.2, 1.2); }, 0, 0, 0, 1);
  }],
  ['algo-mas', 'A full paper shopping bag, coins beside it', () => {
    shop(2.4);
    put(() => {
      const PA = K(200, 154, 96); bx(-.95, -.75, 0, .95, .75, 2.5, PA, PA);
      onWall('y', .75, -.7, .7, .1, 1.0, rampOf(K(230, 190, 130))[2]);
      cap([-.2, 0, 2.3], [.7, .2, 3.9], .25, .2, K(222, 170, 80), 'rough'); cap([-.5, -.1, 2.3], [-.9, .3, 3.5], .22, .2, K(222, 170, 80), 'rough');
      leafAt([.2, 0, 2.6], 1.5, 1.1, .3, K(80, 164, 70)); leafAt([.3, 0, 2.6], 1.0, 1.0, .25, K(70, 150, 64)); ball(.55, -.25, 2.75, .4, K(214, 44, 38), 'gloss');
    }, -.6, -.4, 0, 1.0);
    put(() => { for (const [x, y, z] of [[0, 0, 0], [.1, 0, .09], [.9, .4, 0], [-.7, .7, 0], [.5, 1.1, 0]]) coin(x, y, z); }, 1.9, 1.1, 0, 1.5);
  }],
  ['esto-y-eso', 'Three colourful limbers on a freezer chest', () => {
    shop(2.8);
    put(() => {
      bx(-2.5, -1.2, 0, 2.5, 1.2, 1.5, WHITE, WHITE); bx(-2.55, -1.25, 1.5, 2.55, 1.25, 1.7, K(196, 226, 240), K(206, 232, 246)); onWall('y', 1.25, -2.4, 2.4, .6, .75, rampOf(K(110, 170, 210))[2]);
      for (const [x, c] of [[-1.5, RED], [0, YELLOW], [1.5, K(70, 180, 90)]]) at(() => { lathe(0, 0, [[0, 0], [.4, 0], [.6, 1.3], [0, 1.3]], (z, f, r, seg) => (z > 1.0 ? WHITE : c), { g: .2, spec: .05 }); ball(0, 0, 1.4, .5, c, 'rough'); }, x, .1, 1.7, 1.0);
    }, 0, 0, 0, 1);
  }],
  ['latas-y-botellas', 'A shelf of cans and bottles', () => {
    shop(2.6);
    put(() => { shelfL(2, 2.4); for (let k = 0; k < 5; k++) { can(...xy(k * .8 - 1.6, 0), 1.84, CANC[k % 5], 1.1, .36); bottle(...xy(k * .8 - 1.6, 0), .14, BOTC[k % 4], 1.5, .3); } for (let k = 0; k < 5; k++) if (k % 2) bottle(...xy(k * .8 - 1.6, 0), 3.54, BOTC[k % 4], 1.4, .3); else can(...xy(k * .8 - 1.6, 0), 3.54, CANC[(k + 2) % 5], 1.1, .36); }, 0, -.3, 0, 1.0);
  }],
  ['siete-latas', 'A pyramid of seven cans', () => {
    shop(2.4);
    put(() => {
      for (const u of [-1.575, -.525, .525, 1.575]) can(u, 0, 0, CANC[Math.round(u * 2 + 4) % 5], 1.3, .5);
      for (const u of [-.525, .525]) can(u, 0, 1.36, CANC[(Math.round(u * 2) + 2) % 5], 1.3, .5);
      can(0, 0, 2.72, CANC[3], 1.3, .5);
    }, 0, .3, 0, .95);
  }],
  ['diez-botellas', 'A crate of ten bottles', () => {
    shop(2.6);
    put(() => {
      for (let i = 0; i < 5; i++) for (let j = 0; j < 2; j++) bottle(...xy(-1.9 + i * .95, -.45 + j * .9), .2, BOTC[(i + j) % 4], 2.4, .38);
      bx(-2.5, -1.05, 0, 2.5, 1.05, .2, WOODL, WOODL);
      bx(-2.5, 1.0, 0, 2.5, 1.1, 1.2, wood, wood); bx(2.45, -1.05, 0, 2.55, 1.1, 1.2, wood, wood);
      for (const x of [-1.6, -.4, .8, 2.0]) onWall('y', 1.1, x - .06, x + .06, .1, 1.1, rampOf(WOODD)[2]);
    }, -.3, 0, 0, 1.0);
  }],
  ['la-sopa-de-abuela', 'A tomato, an onion, a potato and a plantain beside a soup pot', () => {
    shop(2.8);
    word('olla', 1.6, -.3, .85); put(() => { veg.tomato(0, 0, 0); veg.onion(1.1, 0, 0); veg.potato(0, 1.2, 0); veg.plantain(1.2, 1.9, 0); }, -2.2, .2, 0, 1.0);
  }],
  ['esta-bueno', 'A basket with an avocado, a pineapple and a lime', () => {
    shop(2.6);
    basket(0, .4, 0, 1.9, 1.3);
    put(() => {
      lathe(-.8, .3, eggProf(1.3, .5), (z, f, r, seg, lx, ly) => (hash(Math.floor(lx * 12), Math.floor(ly * 12)) > .7 ? K(30, 70, 40) : K(50, 100, 52)), { g: .2, rot: .3 });
      lathe(.5, -.1, eggProf(1.7, .75), (z, f, r, seg, lx, ly) => (((Math.floor((lx + 5) * 4) + Math.floor(z * 4)) % 2) ? K(234, 180, 50) : K(206, 140, 40)), { g: .2 });
      for (let k = 0; k < 7; k++) { const a = k / 7 * PI * 2; leafAt([.5, -.1, 1.8], a, .8 + .2 * hash(k, 2), .13, k % 2 ? K(70, 150, 60) : K(90, 170, 70)); }
      ball(1.0, .9, 1.1, .35, K(130, 200, 60), 'rough');
    }, 0, .4, 1.0, 1.0);
  }],
  ['una-libra', 'A shop scale weighing tomatoes, onions beside it', () => {
    shop(2.8);
    put(() => {
      bx(-1.3, -.8, 0, 1.3, .8, .5, K(150, 160, 176), K(176, 186, 200)); bx(-.25, -.5, .5, .25, -.2, 2.6, K(150, 160, 176), K(176, 186, 200));
      bx(-1.0, -.7, 2.2, 1.0, -.1, 3.2, K(150, 160, 176), K(176, 186, 200));
      for (let a = -.6; a <= .6; a += ST * .6) for (let z = 2.4; z <= 3.0; z += ST * .6) if (hyp(a, z - 2.7) < .32) plot(a, -.095, z, hyp(a, z - 2.7) < .05 ? rampOf(INKC)[1] : rampOf(WHITE)[3]);
      cap([0, -.095, 2.7], [.2, -.095, 2.95], .03, .03, RED, 'solid', false);
      lathe(0, .4, vessel([[.0, .8], [1.1, .85], [1.3, 1.1]], .05, [[1.2, 1.06], [0, .9]]), K(200, 206, 216), { g: .2 });
      for (const [x, y] of [[-.4, .1], [.4, .1], [0, .8], [-.2, .5]]) ball(x, .3 + y * .5, 1.5, .38, K(214, 44, 38), 'gloss');
    }, -.6, -.4, 0, 1.0);
    put(() => { veg.onion(0, 0, 0); veg.onion(.9, .3, 0); veg.onion(.3, .9, 0); }, 2.0, 1.3, 0, .8);
  }],
  ['cuanto-es', 'The cash register, a bill under its clip', () => {
    shop(2.5);
    put(() => {
      T.registerL();
    }, 0, 0, 0, 1.0);
  }],
  ['caro-y-barato', 'A cup on a sheet of gift paper', () => {
    shop(2.7);
    put(() => flat(-2.4, -1.7, 2.4, 1.7, .04, null, (a, b) => (hyp((a * 2.2) % 1 - .5, (b * 2.2) % 1 - .5) < .22 ? K(250, 214, 80) : (Math.floor((a + b) * 3) % 2 ? K(222, 70, 100) : K(236, 110, 130)))), 0, 0);
    word('taza', .2, .2, .85);
  }],
  ['el-cambio', 'A jar of coins beside a new ball', () => {
    shop(2.5);
    jar(-1.4, -.5, 0, 1.0, 2.2, 1.1, true); word('bola', 1.8, -.2, .55);
    put(() => { coin(0, 0, 0); coin(1.1, .5, 0, K(214, 220, 232)); }, .4, 1.2, 0, 1.5);
  }],
]);
const RIGHT0 = KT.RIGHT;
})();
