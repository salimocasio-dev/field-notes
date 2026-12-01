/* Story #379: Abuela's house (casa): the hero and the 11 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, tile, mixc, vessel, patch, leafAt, screenPt } = T.KT, CL = T.KT.c;
const R = T.R, { put, word, at, land, cloud, rain, sun, glow, basket, rtable, palmAt } = T;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, PINK, GREEN } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI;

const WALL = K(246, 206, 140), ROOF = K(204, 70, 54);
// a flower with a stem, planted in the ground (no pot)
function bloom(u, v, h, c, s = 1) {
  put(() => {
    let prev = [0, 0, 0];
    for (let k = 1; k <= 5; k++) { const t = k / 5, p = [sin(t * 2) * .08, 0, t * h]; cap(prev, p, .07, .06, K(70, 150, 66), 'solid', k === 1); prev = p; }
    leafAt([0, 0, h * .35], .5, .6, .2, K(80, 164, 70)); leafAt([0, 0, h * .55], PI - .5, .55, .18, K(70, 150, 64));
    const top = [prev[0], 0, h];
    for (let k = 0; k < 8; k++) { const a = k / 8 * PI * 2; patch(screenPt(top[0], top[1], top[2], cos(a) * .52, sin(a) * .52), a, .34, .2, k % 2 ? c : mixc(c, WHITE, .3), 3); }
    ball(top[0] + .06, top[1] + .06, top[2] + .04, .3, K(250, 200, 50), 'rough');
  }, u, v, 0, s);
}
function gate(u, v, s = 1, c = K(246, 240, 226)) {
  put(() => {
    for (const x of [-1.5, 1.5]) { bx(x - .22, -.22, 0, x + .22, .22, 2.9, K(214, 200, 176)); ball(x, 0, 3.1, .28, K(214, 200, 176), 'solid', false); }
    for (const z of [.7, 1.9]) bx(-1.3, -.07, z, 1.3, .07, z + .16, c, c, false);
    for (let a = -1.2; a <= 1.2; a += .3) { bx(a - .07, -.06, .2, a + .07, .06, 2.4, c, c, false); ball(a, 0, 2.5, .1, c, 'solid', false); }
  }, u, v, 0, s);
}
function house(sc = 1) { // the whole house for the hero: two floors, a door, a balcony over it
  bx(-3.2, -2.4, 0, 1.8, 1.6, 4.2, WALL, WALL);
  windowOn('y', 1.6, -2.3, 1.2, .8, .9); windowOn('y', 1.6, -2.3, 3.2, .8, .9); windowOn('x', 1.8, -.4, 1.4, .9, .9); windowOn('x', 1.8, -.4, 3.2, .9, .9);
  // the front door
  onWall('y', 1.6, -.85, .85, 0, 2.2, rampOf(K(238, 232, 216))[3]);
  paneY(1.62, -.7, .7, 0, 2.05, (a, z) => (Math.abs(a + .0) < .04 || Math.abs(z - 1.1) < .04 ? rampOf(K(150, 80, 44))[2] : rampOf(K(176, 100, 56))[3]));
  ball(.45, 1.68, 1.05, .08, K(236, 204, 90), 'gloss', false);
  // the balcony: a floor, a rail and posts
  bx(-1.5, 1.6, 2.5, 1.2, 2.5 + .8, 2.62, K(226, 216, 196), K(226, 216, 196));
  for (const x of [-1.4, -.7, 0, .7, 1.1]) bx(x - .05, 2.3, 2.62, x + .05, 2.4, 3.3, WHITE, WHITE, false);
  bx(-1.5, 2.3, 3.3, 1.2, 2.42, 3.42, WHITE, WHITE, false);
  gable(-3.5, -2.7, 1.5, 1.9, 4.2, 1.5, ROOF, WALL);
  shadowBox(-3.2, -2.4, 1.8, 1.6, 4.2, .5);
}

T.houseHero = house;

T.place('casa', [244, 198, 170], ['Abuela\'s house: the front door, the balcony and a palm tree', () => {
  land(4.4, 'grass');
  put(() => { house(); }, -1.6, -1.0, 0, .9);
  palmAt(2.4, 1.4, 1.1, 5.4, .6);
  for (const [x, y, c] of [[-2.4, 2.3, K(240, 90, 130)], [-1.6, 2.6, K(250, 210, 60)], [-.8, 2.3, K(250, 120, 60)]]) put(() => ball(0, 0, .16, .12, c, 'solid', false), x - 1, y + 1.6, 0);
  put(() => { ball(0, 0, .4, .5, K(70, 140, 64), 'rough'); ball(.6, -.2, .3, .35, K(84, 156, 70), 'rough'); }, -2.6, 3.2);
}], [
  ['la-lluvia', 'Abuela\'s front door, closed, under a grey rain cloud', () => {
    land(2.4, 'grass'); word('puerta', 0, 0.5, 1.15); cloud(0, 0, 6.4, 1.1); rain(0, 0, 5.6, 1.1, 9);
  }],
  ['el-bizcocho', 'Abuela\'s pink cake, with a little bird beside it', () => {
    land(2.6, 'plank'); word('bizcocho', -.8, -.2, .75); word('pájaro', 2.1, 1.1, .6);
  }],
  ['donde-esta-el-pajaro', 'A bird peeking out from behind a palm tree', () => {
    land(2.2, 'grass'); word('pájaro', .9, -.7, .75); palmAt(-.1, .5, 1.5, 4.2, .4);
  }],
  ['el-jugo', 'A glass of juice on a small table beside a chair, under a hot sun', () => {
    land(2.4, 'grass'); rtable(-1.2, .5, 0, 1.2, 1.5, WOODL, null); word('jugo', -1.2, .5, .6, 1.5); word('silla', 1.5, -.1, .75); sun(-1.8, -1.8, 3.8, .55);
  }],
  ['que-calor', 'Abuela in her chair under a blazing sun, a glass of water beside her', () => {
    land(1.9, 'grass'); word('silla', -.2, -.5, .85); T.sitAbuela(-.2, .1, 1.0, 1.4); word('agua', 1.8, .9, .4); sun(-1.5, -1.5, 3.6, .5);
  }],
  ['la-familia', 'A plate of cake slices, with the family behind it', () => {
    land(3, 'plank'); word('familia', 0, -2.0, 1.2); T.cakePlate(0, 1.6, .75);
  }],
  ['la-foto', 'Three picture frames on a wall: two empty, one with a photo of two children', () => {
    land([3.4, 1.9], 'plank');
    put(() => {
      bx(-3.4, -1.9, 0, 3.4, -1.6, 3.9, K(236, 222, 190), K(236, 222, 190), false);
      const fr = (a, photo) => {
        const a0 = a - 1.0, a1 = a + 1.0, z0 = 1.0, z1 = 3.3, y = -1.59;
        paneY(y, a0, a1, z0, z1, () => rampOf(K(120, 76, 44))[3]);
        paneY(y + .02, a0 + .14, a1 - .14, z0 + .14, z1 - .14, (x, z) => {
          if (!photo) return rampOf(K(250, 244, 226))[3];
          const sky = rampOf(K(150, 200, 236))[3], grass = rampOf(K(110, 170, 90))[3];
          const kid = (cx, hc, bc, hz) => (hyp(x - cx, z - (z0 + hz + .6)) < .22 ? hc : (Math.abs(x - cx) < .2 && z < z0 + hz + .4 && z > z0 + hz - .25 ? bc : null));
          return kid(a - .27, rampOf(K(222, 168, 124))[3], rampOf(K(220, 60, 60))[3], .7) || kid(a + .27, rampOf(K(190, 132, 92))[3], rampOf(K(240, 130, 170))[3], .7) || (z < z0 + .55 ? grass : sky);
        });
      };
      fr(-2.3, false); fr(0, true); fr(2.3, false);
    }, 0, 0);
  }],
  ['quien-eres-tu', 'Abuelo\'s lost glasses on a sofa cushion', () => {
    land(3.2, 'plank');
    put(() => {
      const SO = K(104, 150, 170);
      bx(-2.6, -1.3, 0.3, 2.6, 1.3, 1.2, SO, SO); bx(-2.6, -1.5, .3, 2.6, -.9, 2.8, SO, SO); for (const a of [-1, 1]) bx(a * 2.6 - (a < 0 ? .0 : .5), -1.4, .3, a * 2.6 + (a < 0 ? .5 : .0), 1.3, 1.9, mixc(SO, WHITE, .1), SO);
      lathe(0, .1, [[0, 1.15], [1.35, 1.2], [1.5, 1.45], [1.05, 1.75], [0, 1.78]], K(250, 238, 212), { g: .2, ex: 1.3 });
      const g = K(52, 40, 36);
      for (const s of [-1, 1]) for (let t = 0; t < PI * 2; t += .35) ball(s * .75 + cos(t) * .55, .2 + sin(t) * .5, 1.84, .09, g, 'solid', false);
      cap([-.25, .2, 1.84], [.25, .2, 1.84], .08, .08, g, 'solid', false);
      cap([-1.3, .2, 1.84], [-1.9, -.8, 1.84], .07, .07, g, 'solid', false); cap([1.3, .2, 1.84], [1.9, -.8, 1.84], .07, .07, g, 'solid', false);
    }, 0, .2);
  }],
  ['las-flores', 'Three flowers planted in a garden bed, with a little trowel', () => {
    land(3, 'grass');
    put(() => bx(-2.2, -1.1, 0, 2.2, 1.1, .35, K(116, 80, 54), K(98, 66, 44)), 0, -.4);
    bloom(-1.5, -.2, 2.6, K(240, 90, 140)); bloom(0.2, -1.0, 3.1, K(250, 200, 60)); bloom(1.7, -.2, 2.4, K(240, 130, 60));
    put(() => { bx(-.6, -.12, 0, .35, .12, .08, K(190, 196, 206), K(190, 196, 206), false); cap([.3, 0, .1], [1.2, 0, .1], .08, .08, WOOD, 'solid'); }, 0, 2.7);
  }],
  ['que-es-esto', 'An open sack with a ball and a fruit tumbling out, beside a basket', () => {
    land(3.2, 'grass');
    put(() => {
      const SK = K(214, 184, 130), SD = K(150, 118, 76), weave = (z, f, r, seg, lx, ly) => (((Math.floor(lx * 9) + Math.floor((ly + z) * 9)) % 2) ? SK : mixc(SK, SD, .25));
      // a slumped cloth sack: a baggy belly, and a floppy neck that leans to one side, its mouth open and dark inside
      lathe(0, 0, [[0, 0], [1.1, 0], [1.5, .5], [1.4, 1.2], [1.0, 1.9]], weave, { g: .3, ex: 1.12 });
      at(() => {
        lathe(0, 0, [[1.0, -.15], [.8, .4], [.75, .8], [1.0, 1.2], [1.25, 1.15]], weave, { g: .3 });
        lathe(0, 0, [[1.2, 1.15], [1.0, 1.08], [.7, .8], [0, .7]], SD, { g: .2, shadow: false });
        for (const a of [.6, 1.6, 2.7, 3.9, 5.1]) ball(Math.cos(a) * 1.18, Math.sin(a) * 1.18, 1.17, .22, SK, 'rough', false);
      }, -.55, .45, 1.9, 1.0);
      ball(1.2, 1.2, 1.1, .45, SK, 'rough', false); ball(-1.2, .6, 1.3, .4, mixc(SK, SD, .3), 'rough', false);
      at(R.manzana, .35, 1.3, 2.7, .6);
    }, -1.0, -.8, 0, 1.0);
    word('bola', .9, 1.0, .46, .0); basket(2.5, .5, 0, 1.0, .7);
  }],
  ['hasta-manana', 'Abuela\'s gate at dusk, with fireflies around it', () => {
    land(3.2, 'grass');
    gate(0, 0.2, 1.1);
    for (let k = 0; k < 9; k++) put(() => glow(0, 0, 0, .18, K(235, 255, 140)), -3 + hash(k, 1) * 6, -2 + hash(k, 2) * 5, .8 + hash(k, 3) * 3);
  }, true],
]);
})();
