/* Story #379: Abuela's house through a whole day (casa2): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt, heap, eggProf } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, steam, sheet, candle, flat, disc, glassOf, rtable, jar, glow, sun, moon, star } = T;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK, GREY } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI, RIGHT0 = KT.RIGHT;
const room = (h = 2.8) => T.land(h, 'plank');
const bath = (h = 2.6) => T.land(h, 'floor', K(210, 200, 180));
const SHIRT = K(240, 190, 60), SHORTS = K(70, 110, 190), SHOE = K(214, 70, 60);
const shoe = (x, y, rot = 0) => at(() => { bx(-.45, -.22, 0, .45, .22, .18, K(60, 50, 50)); bx(-.4, -.2, .18, .2, .2, .5, SHOE); bx(.1, -.2, .18, .45, .2, .3, SHOE); }, x, y, 0, 1);
function bedL(blanket = K(80, 140, 210), pillow = true) {
  bx(-1.9, -2.7, 0, 1.9, 2.7, .7, WOOD, WOOD); bx(-1.9, -2.8, 0, 1.9, -2.6, 2.4, WOODD, WOODD);
  bx(-1.8, -2.5, .7, 1.8, 2.5, 1.2, WHITE, WHITE);
  bx(-1.85, -.4, 1.2, 1.85, 2.55, 1.35, blanket, blanket, false);
  if (pillow) lathe(0, -1.8, [[0, 1.2], [1.0, 1.2], [1.1, 1.45], [.6, 1.65], [0, 1.68]], K(250, 244, 226), { g: .2, ex: 1.15 });
}
const FR = K(240, 130, 160);
function lampL(lit) {
  lathe(0, 0, [[0, 0], [.7, 0], [.75, .12], [.15, .35], [.12, 1.6], [.2, 1.7]], K(120, 90, 160), { g: .2, spec: .05 });
  lathe(0, 0, [[.5, 2.0], [.9, 1.7], [.9, 1.7], [.5, 1.7]].slice(0, 0).concat([[.85, 1.7], [.55, 2.7], [.2, 2.7], [.2, 2.6], [.5, 2.6], [.78, 1.78]]), K(250, 226, 140), { g: .15, shadow: false });
  if (lit) { ball(0, 0, 2.15, .5, K(255, 244, 190), 'gloss', false); }
}

T.place('casa2', [206, 184, 160], ['Abuela\'s house through a whole day: the sun on one side, the moon on the other', () => {
  T.land(3.4, 'grass');
  put(() => T.houseHero(), 0, -.3, 0, .8);
  put(() => sun(0, 0, 0, .6), -3.9, -2.2, 4.4); put(() => moon(0, 0, 0, 1.0, false), 3.4, -2.3, 4.8); put(() => star(0, 0, 0, .35), 2.5, -3.2, 5.4, 1);
}], [
  ['buenos-dias', 'A bed in the morning sun, a shirt and shoes beside it', () => {
    room(2.3); put(bedL, -.5, -.3, 0, 1.0); sun(-2.0, -2.0, 3.8, .55);
    put(() => flat(-.8, -.6, .8, .6, .03, null, (a, b) => (Math.abs(b) < .3 + (Math.abs(a) > .45 ? .12 : 0) || (Math.abs(a) < .25) ? SHIRT : null)), 2.3, .2, 0, 1.0);
    shoeP(1.5, 1.6); shoeP(2.2, 1.9);
  }],
  ['a-las-siete', 'A little bell on the night table beside a cradle with the sleeping baby', () => {
    room(2.6);
    put(() => { bx(-.8, -.6, 0, .8, .6, 1.6, WOOD, WOOD); bx(-.9, -.7, 1.6, .9, .7, 1.75, WOODL, WOODL); onWall('y', .6, -.6, .6, .2, .6, rampOf(WOODD)[2]); }, -1.7, -.3, 0, 1.0);
    // a small brass hand bell: a flared bell, a rim, a clapper and a turned handle
    put(() => {
      const BR = K(232, 178, 56);
      lathe(0, 0, [[.62, 0], [.58, .1], [.46, .5], [.3, .85], [.2, .98], [0, 1.0]], BR, { g: .15, spec: .12 });
      lathe(0, 0, [[.66, -.02], [.66, .06], [.6, .06]], mixc(BR, WHITE, .3), { g: .1, shadow: false });
      ball(0, 0, .05, .13, K(150, 100, 40), 'solid', false);
      cap([0, 0, .95], [0, 0, 1.7], .12, .09, K(120, 70, 40), 'solid'); ball(0, 0, 1.75, .17, K(120, 70, 40), 'solid', false);
    }, -1.7, -.3, 1.75, 1.0);
    put(() => {
      lathe(0, 0, vessel([[0, 0], [.9, 0], [1.2, .9]], .07, [[1.12, .86], [.8, .2], [0, .15]]), (z, f, r, seg) => (seg < 3 ? K(190, 130, 90) : K(236, 196, 160)), { g: .2, ex: 1.6, rot: -PI / 4 });
      at(R.bebé, 0, 0, .3, .55);
    }, 1.5, .7, 0, 1.0);
  }],
  ['se-viste', 'A shirt, shorts and shoes laid on a chair, a school bag beside it', () => {
    room(2.6);
    word('silla', -.6, -.2, .9);
    put(() => { bx(-.7, -.6, 1.65, .7, .6, 1.72, SHIRT, SHIRT, false); bx(-.5, -.5, 1.72, .6, .45, 1.8, SHORTS, SHORTS, false); cap([-.7, 0, 1.7], [-1.1, .2, 1.4], .2, .17, SHIRT, 'solid', false); cap([.7, 0, 1.7], [1.1, .2, 1.4], .2, .17, SHIRT, 'solid', false); }, -.6, -.2, 0, 1.0);
    shoeP(.6, 1.4); shoeP(1.4, 1.8);
    put(() => { bx(-.8, -.4, 0, .8, .4, 1.5, K(70, 160, 110), K(90, 180, 130)); bx(-.7, .38, .6, .7, .5, 1.3, K(50, 130, 90), K(50, 130, 90), false); cap([-.5, -.4, 1.3], [-.5, -.7, .3], .08, .08, K(30, 80, 60), 'solid', false); cap([.5, -.4, 1.3], [.5, -.7, .3], .08, .08, K(30, 80, 60), 'solid', false); }, 2.0, 0, 0, 1.0);
  }],
  ['limpio-y-sucio', 'A big bar of soap on the sink, a clean towel', () => {
    bath(2.6);
    put(() => { bx(-1.9, -1.0, 0, 1.9, 1.0, 1.6, WHITE, WHITE); bx(-2.0, -1.1, 1.6, 2.0, 1.1, 1.75, K(226, 232, 240), K(236, 240, 246)); lathe(0, 0, [[1.0, 1.75], [.8, 1.55], [0, 1.45]].slice(0, 0).concat([[1.0, 1.76], [.0, 1.76]]), K(180, 206, 226), { g: .2, shadow: false }); cap([-.0, -.9, 1.75], [0, -.9, 2.8], .1, .1, STEEL, 'solid'); cap([0, -.9, 2.8], [0, -.3, 2.8], .1, .1, STEEL, 'solid', false); }, -.6, -.6, 0, .95);
    put(() => { bx(-.7, -.4, 0, .7, .4, .35, K(250, 190, 210), K(255, 210, 225)); for (const [x, y, z, r] of [[-.4, -.2, .5, .12], [.3, .1, .6, .14], [.55, -.1, .45, .09], [-.5, .15, .45, .1]]) ball(x, y, z, r, K(250, 252, 255), 'gloss', false); }, .5, .1, 1.76, 1.3);
    put(() => { cap([0, 0, 0], [0, 0, 3.0], .06, .06, STEEL, 'solid'); sheet(RIGHT0[0] * .0, RIGHT0[1] * 0, 2.0, .6, 1.0, (a, b) => (b > .85 ? STEEL : (Math.floor((a + .6) * 6) % 2 ? K(130, 200, 230) : K(160, 216, 240)))); }, 2.5, .6, 0, .9);
  }],
  ['se-bana', 'The shower running, a towel beside it', () => {
    bath(2.6);
    put(() => {
      bx(-1.2, -1.2, 0, 1.2, 1.2, .3, WHITE, WHITE); cap([-1.0, -1.0, .3], [-1.0, -1.0, 4.4], .1, .1, STEEL, 'solid'); cap([-1.0, -1.0, 4.4], [-.2, -.2, 4.4], .1, .1, STEEL, 'solid', false); lathe(-.2, -.2, [[.95, 3.9], [.3, 4.3], [0, 4.4]], STEEL, { g: .15, shadow: false });
      const col = rampOf(K(150, 210, 250))[4];
      for (let k = 0; k < 40; k++) { const a = hash(k, 1) * PI * 2, q = Math.sqrt(hash(k, 2)) * .85; for (let z = 3.8; z > .3; z -= ST * .6) if (((z * 5 + k * 3) % 3) < 2) for (const d of [0, ST]) plot(-.2 + cos(a) * q + d, -.2 + sin(a) * q, z, col); }
    }, -.4, -.4, 0, .9);
    put(() => { cap([0, 0, 0], [0, 0, 3.2], .06, .06, WOODD, 'solid'); cap([-.8, 0, 3.0], [.8, 0, 3.0], .05, .05, WOODD, 'solid', false); sheet(0, 0, 1.9, .7, 1.1, (a, b) => (Math.floor((b + 1.1) * 2.6) % 2 ? K(236, 130, 90) : K(250, 170, 130)), 3.1, .1); }, 1.9, 1.2, 0, .9);
  }],
  ['los-dientes', 'A tube of toothpaste and a tiny toothbrush on the sink\'s edge', () => {
    bath(2.4);
    put(() => { bx(-2.2, -1.1, 0, 2.2, 1.1, 1.5, WHITE, WHITE); bx(-2.3, -1.2, 1.5, 2.3, 1.2, 1.7, K(226, 232, 240), K(236, 240, 246)); }, 0, 0, 0, 1.0);
    put(() => { cap([-.9, 0, .4], [.9, 0, .4], .4, .34, WHITE, 'solid'); cap([.9, 0, .4], [1.3, 0, .4], .3, .3, RED, 'solid', false); bx(-1.25, -.4, .0, -.9, .4, .8, WHITE, WHITE, false); for (let t = -.5; t < .5; t += .3) ball(t, .35, .45, .12, K(60, 130, 210), 'solid', false); }, -.8, .2, 1.7, 1.0);
    put(() => { cap([-.9, 0, .06], [.7, 0, .06], .09, .06, K(70, 160, 220), 'solid'); bx(.6, -.1, .0, 1.1, .1, .25, K(70, 160, 220), K(70, 160, 220), false); for (let t = .65; t < 1.05; t += .1) cap([t, 0, .25], [t, 0, .45], .035, .035, WHITE, 'solid', false); }, .5, 1.5, 1.7, 1.8);
  }],
  ['lee-y-escribe', 'An open book and a sheet of paper with a pencil', () => {
    room(2.6);
    put(() => { bx(-1.5, -1.0, 0, 0, 1.0, .12, K(176, 80, 70), K(176, 80, 70)); bx(0, -1.0, 0, 1.5, 1.0, .12, K(176, 80, 70), K(176, 80, 70)); bx(-1.4, -.9, .12, -.03, .9, .22, K(250, 246, 232), K(250, 246, 232), false); bx(.03, -.9, .12, 1.4, .9, .22, K(250, 246, 232), K(250, 246, 232), false); flat(-1.2, -.6, -.3, .1, .23, null, (a, b) => K(150, 200, 230)); flat(.3, -.5, 1.1, .5, .23, null, (a, b) => (hyp(a - .7, b) < .45 ? K(240, 190, 90) : null)); }, -1.2, -.2, 0, 1.0);
    put(() => { bx(-.9, -.7, 0, .9, .7, .05, WHITE, WHITE, false); cap([-.5, .2, .1], [1.3, .5, .1], .08, .08, K(250, 210, 60), 'solid'); cap([1.3, .5, .1], [1.55, .56, .1], .08, .02, K(230, 190, 150), 'solid', false); cap([-.5, .2, .1], [-.6, .17, .1], .08, .08, K(240, 130, 150), 'solid', false); }, 1.6, 1.1, 0, 1.0);
  }],
  ['el-telefono', 'The home telephone', () => {
    room(2.2);
    put(() => {
      const PB = K(214, 60, 52);
      lathe(0, 0, [[0, 0], [1.3, 0], [1.2, .5], [.9, .85], [0, .9]], PB, { g: .2, spec: .06, ex: 1.15 });
      lathe(0, -.1, [[.7, .87], [.7, .96], [0, .96]], WHITE, { g: .15, shadow: false });
      for (let k = 0; k < 9; k++) { const a = k / 9 * PI * 1.6 + .3; ball(cos(a) * .5, -.1 + sin(a) * .5, 1.0, .07, INKC, 'solid', false); }
      const L = -.9, R = .9;
      cap([L, .0, 1.15], [R, 0, 1.15], .16, .16, PB, 'solid'); ball(L, 0, 1.15, .34, PB, 'solid'); ball(R, 0, 1.15, .34, PB, 'solid');
      let prev = [1.3, .2, .3]; for (let k = 1; k <= 14; k++) { const t = k / 14, p = [1.3 + sin(t * 18) * .1 + t * 1.2, .2 + cos(t * 18) * .1 + t * .8, .2 - t * .15]; cap(prev, p, .05, .05, INKC, 'solid', false); prev = p; }
    }, 0, 0, 0, 1.0);
  }],
  ['por-la-tarde', 'An open photo album with three gold stars', () => {
    room(2.5);
    put(() => {
      bx(-2.0, -1.4, 0, 0, 1.4, .15, K(110, 70, 120), K(110, 70, 120)); bx(0, -1.4, 0, 2.0, 1.4, .15, K(110, 70, 120), K(110, 70, 120));
      bx(-1.9, -1.3, .15, -.05, 1.3, .25, K(250, 244, 226), K(250, 244, 226), false); bx(.05, -1.3, .15, 1.9, 1.3, .25, K(250, 244, 226), K(250, 244, 226), false);
      flat(-1.6, -1.0, -.4, -.1, .26, null, () => K(150, 200, 236)); flat(-1.6, .2, -.4, 1.0, .26, null, () => K(160, 210, 140)); flat(.4, -1.0, 1.6, -.1, .26, null, () => K(250, 200, 160));
      const goldStar = (cx, cy, r) => flat(cx - r, cy - r, cx + r, cy + r, .3, null, (a, b) => { const x = a - cx, y = b - cy, ang = Math.atan2(y, x) + PI / 2, d = hyp(x, y) / r, k = ((ang % (PI * 2 / 5)) + PI * 2 / 5) % (PI * 2 / 5) / (PI * 2 / 5); return d < .4 + .6 * Math.abs(k * 2 - 1) ? K(250, 200, 40) : null; });
      goldStar(.5, .62, .36); goldStar(1.0, .62, .36); goldStar(1.5, .62, .36);
    }, 0, 0, 0, 1.0);
  }],
  ['prende-y-apaga', 'A lamp switched on beside a knitted scarf with three stripes', () => {
    room(2.5);
    put(() => lampL(true), -1.2, -.4, 0, 1.0);
    put(() => { for (const [x, c] of [[-1.5, K(214, 60, 60)], [-.5, K(250, 214, 80)], [.5, K(60, 130, 210)]]) bx(x - .5, -.6, 0, x + .5, .6, .16, c, mixc(c, WHITE, .15), false); for (let t = -1.9; t < 1.2; t += .3) cap([t, .6, .08], [t, .85, .05], .035, .03, K(250, 244, 226), 'solid', false); flat(-2.0, -.6, 1.0, .6, .165, null, (a, b) => (Math.floor(a * 9) % 2 && Math.floor(b * 9) % 2 ? K(255, 255, 255) : null)); }, 1.4, 1.0, 0, 1.0);
  }, true],
  ['antes-y-despues', 'The dinner table with a tall candle', () => {
    room(2.7);
    put(() => { R.mesa(); for (const [x, y] of [[-1.3, .3], [1.3, -.3]]) at(R.plato, x, y, 2.25, .35); at(() => { lathe(0, 0, [[.3, 0], [.3, 2.4], [0, 2.42]], K(250, 240, 220), { g: .15, shadow: false }); glow(0, 0, 2.8, .32, K(255, 190, 70)); }, 0, 0, 2.25, 1.0); }, 0, 0, 0, .9);
  }, true],
  ['se-acuesta', 'A bed with an open storybook on the pillow', () => {
    room(2.8);
    put(bedL, 0, -.2, 0, .9);
    put(() => { bx(-.7, -.5, 0, 0, .5, .1, K(60, 120, 180), K(60, 120, 180), false); bx(0, -.5, 0, .7, .5, .1, K(60, 120, 180), K(60, 120, 180), false); bx(-.65, -.45, .1, -.02, .45, .17, WHITE, WHITE, false); bx(.02, -.45, .1, .65, .45, .17, WHITE, WHITE, false); flat(-.5, -.3, -.2, .3, .18, null, () => K(250, 200, 120)); }, 0, -.7, 1.68, 1.9);
  }, true],
]);
function shoeP(u, v) { put(() => { bx(-.45, -.22, 0, .45, .22, .18, K(60, 50, 50)); bx(-.4, -.2, .18, .2, .2, .5, SHOE); bx(.1, -.2, .18, .45, .2, .3, SHOE); }, u, v, 0, 1.0); }
})();
