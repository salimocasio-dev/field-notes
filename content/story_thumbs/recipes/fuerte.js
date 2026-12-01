/* Story #379: the fort (fuerte): the hero and the 12 stories. */
(() => {
'use strict';
const T = __T, { K, lathe, bx, ball, cap, mixc, vessel, patch, leafAt, screenPt, heap, eggProf } = T.KT, CL = T.KT.c, KT = T.KT, R = T.R;
const { xy, put, at, word, land, steam, sheet, candle, flat, disc, glassOf, rtable, jar, glow, sun, moon, star, lantern, balloon, gift } = T;
const { WHITE, INKC, WOOD, WOODD, WOODL, RED, YELLOW, BROWN, GREEN, BLUE, STEEL, CREAM, ORANGE, PINK, GREY } = CL;
const hyp = Math.hypot, sin = Math.sin, cos = Math.cos, PI = Math.PI, RIGHT0 = KT.RIGHT;
const courtyard = (h = 2.8) => T.land(h, 'stone');
const FORT = K(214, 196, 150), FORTD = K(190, 170, 126);
const LC = [K(240, 80, 80), K(250, 200, 60), K(90, 190, 120), K(90, 150, 230), K(230, 110, 200)];
function wallL(w = 3.4, h = 3.4) {
  bx(-w, -.7, 0, w, 0, h, FORT, FORT);
  for (let a = -w; a < w; a += .9) bx(a, -.75, h, a + .5, .05, h + .55, FORT, FORT);
  onWall('y', 0, -w + .2, w - .2, .0, .5, rampOf(FORTD)[2]);
}
function sentryL() {
  bx(-.9, -.9, 0, .9, .9, 2.4, FORT, FORT); onWall('y', .9, -.45, .45, .6, 1.9, rampOf(INKC)[1]);
  lathe(0, 0, [[1.2, 2.4], [1.0, 2.6], [0, 3.8]], K(190, 90, 70), { g: .15 });
  bx(-1.0, -1.0, 2.35, 1.0, 1.0, 2.5, FORTD, FORTD, false);
}
const notes = [[-1.2, 0, 4.4, RED], [0, .0, 5.0, K(250, 200, 60)], [1.2, 0, 4.4, BLUE]];
function noteL(c) { sheet(0, 0, 0, .3, .22, (a, b) => (hyp(a + .08, b + .1) < .17 ? c : (a > .05 && a < .13 && b > -.1 && b < .5 ? c : null)), 3.1, .1); sheet(.1, 0, .35, .3, .2, (a, b) => (b > .0 && b < .2 && a > -.05 && a < .3 ? c : null)); }

T.place('fuerte', [208, 142, 92], ['The fort\'s wall and its sentry box at evening, paper lanterns lit', () => {
  T.land(3.8, 'stone');
  // a corner of the fort: two walls and the sentry box where they meet
  const H = 4.4;
  bx(-3.8, -3.8, 0, 1.0, -3.1, H, FORT, FORT); bx(-3.8, -3.8, 0, -3.1, 1.0, H, FORT, FORT);
  for (let a = -3.3; a < 1.0; a += .9) { bx(a, -3.85, H, a + .5, -3.05, H + .6, FORT, FORT); bx(-3.85, a, H, -3.05, a + .5, H + .6, FORT, FORT); }
  at(sentryL, -3.0, -3.0, H, .9);
  for (let k = 0; k < 4; k++) { put(() => lantern(0, 0, 0, LC[k], 1.2), ...xy(-2.3 + k * 1.0, -2.75), 2.4 - Math.sin(k * 1.0) * .4); put(() => lantern(0, 0, 0, LC[(k + 2) % 5], 1.2), ...xy(-2.75, -2.3 + k * 1.0), 2.4 - Math.sin(k * 1.0) * .4); }
}, true], [
  ['la-fiesta', 'Paper lanterns hanging on the fort\'s wall', () => {
    T.land([3.4, 3.0], 'stone'); put(() => wallL(3.0, 3.2), 1.63, -1.63, 0, 1.0);
    for (let k = 0; k < 5; k++) put(() => lantern(0, 0, 0, LC[k], 1.2), ...xy(-2.4 + k * 1.2, -2.3 + .4), 2.5 - Math.sin(k * PI / 4) * .5);
  }, true],
  ['de-quien-cuando', 'A rolled paper invitation, the moon behind it', () => {
    courtyard(2.2);
    put(() => moon(0, 0, 0, 1.7, true), 0, -1.4, 4.0);
    put(() => { cap([-1.4, 0, .45], [1.4, 0, .45], .45, .45, K(250, 240, 214), 'solid'); ball(-1.4, 0, .45, .38, K(224, 206, 170), 'solid', false); ball(1.4, 0, .45, .45, K(224, 206, 170), 'solid', false); cap([-.15, 0, .45], [.15, 0, .45], .5, .5, RED, 'solid'); }, 0, .6, 0, 1.6);
  }, true],
  ['vamos-a-jugar', 'A hammock, with a jug and food on a table beside it', () => {
    courtyard(2.9);
    put(() => {
      for (const t of [-2.3, 2.3]) cap([RIGHT0[0] * t, RIGHT0[1] * t, 0], [RIGHT0[0] * t, RIGHT0[1] * t, 2.6], .13, .13, WOODD, 'solid');
      for (let k = 0; k < 14; k++) { const t0 = -2.3 + k * 4.6 / 14, t1 = -2.3 + (k + 1) * 4.6 / 14, z0 = 2.5 - 1.2 * Math.sin(PI * k / 14), z1 = 2.5 - 1.2 * Math.sin(PI * (k + 1) / 14); cap([RIGHT0[0] * t0, RIGHT0[1] * t0, z0], [RIGHT0[0] * t1, RIGHT0[1] * t1, z1], .3, .3, (k % 4 < 2) ? K(240, 90, 90) : K(250, 220, 120), 'solid'); }
    }, -.8, -.6, 0, 1.0);
    put(() => { rtable(0, 0, 0, 1.1, 1.3, WOODL, K(80, 150, 200), 1.0); }, 2.1, 1.6, 0, 1.4);
    put(() => { lathe(0, 0, [[0, 0], [.35, 0], [.5, .5], [.3, .95], [.18, 1.15], [.0, 1.15]], K(200, 110, 70), { g: .2, spec: .06 }); }, 1.7, 1.4, 1.3, 1.0);
    word('pan', 2.3, 1.7, .3, 1.3);
  }],
  ['la-musica', 'A guitar and a drum', () => {
    courtyard(2.6);
    put(() => {
      const G = K(196, 120, 64);
      lathe(-.6, 0, [[0, 0], [.95, 0], [.95, .4], [0, .4]], (z, f, r) => (z > .39 ? mixc(G, WHITE, .1) : G), { g: .2, ex: 1.05, shadow: true }); lathe(.55, 0, [[0, 0], [.75, 0], [.75, .4], [0, .4]], (z) => (z > .39 ? mixc(G, WHITE, .1) : G), { g: .2, shadow: false });
      lathe(-.1, 0, [[.0, .41], [.4, .41]].slice(0, 0).concat([[.38, .41], [0, .41]]), INKC, { g: .1, shadow: false });
      bx(-.25, -.5, 0, .25, .5, .4, G, G, false);
      bx(1.0, -.18, .0, 3.4, .18, .22, K(90, 56, 36), K(110, 70, 44)); bx(3.3, -.28, 0, 3.9, .28, .24, K(70, 44, 30), K(70, 44, 30), false);
      for (let t = 1.2; t < 3.3; t += .45) bx(t, -.18, .22, t + .04, .18, .27, STEEL, STEEL, false);
    }, -2.0, -.6, 0, .75);
    put(() => {
      lathe(0, 0, [[.0, 0], [1.3, 0], [1.3, 1.6], [0, 1.6]], (z, f, r, seg) => (seg === 3 ? K(250, 244, 226) : (z > 1.4 || z < .2) ? K(200, 200, 210) : K(214, 60, 52)), { g: .2, spec: .05 });
      for (let k = 0; k < 10; k++) { const a = k / 10 * PI * 2; cap([cos(a) * 1.3, sin(a) * 1.3, 1.5], [cos(a + .3) * 1.3, sin(a + .3) * 1.3, .15], .04, .04, WHITE, 'solid', false); }
      cap([-.2, 0, 1.65], [-.9, .3, 2.2], .07, .07, WOODL, 'solid'); cap([.3, .1, 1.65], [.9, .5, 2.3], .07, .07, WOODL, 'solid');
    }, 1.9, 1.3, 0, .9);
  }],
  ['quieres-bailar', 'A microphone on a little stage, paper notes above it', () => {
    courtyard(2.2);
    put(() => { bx(-1.8, -1.3, 0, 1.8, 1.3, .55, K(176, 100, 70), WOODL); onWall('y', 1.3, -1.7, 1.7, .1, .45, rampOf(K(214, 60, 52))[2]); }, 0, .3, 0, 1.0);
    put(() => { lathe(0, 0, [[0, 0], [.5, 0], [.5, .1], [.08, .15], [.08, 2.0]], STEEL, { g: .2 }); ball(0, 0, 2.3, .34, K(70, 74, 86), 'gloss'); ball(0, 0, 2.3, .26, STEEL, 'rough', false); }, 0, .3, .55, 1.5);
    for (const [t, z, c] of [[-1.3, 5.0, K(250, 244, 226)], [0, 5.6, K(250, 214, 120)], [1.3, 5.0, K(180, 220, 250)]]) put(() => noteL(c), t * .9, -.8, z * .8, 2.4);
  }],
  ['que-bueno', 'A camera and sheets of photo paper', () => {
    courtyard(2.5);
    put(() => { bx(-1.1, -.7, 0, 1.1, .7, 1.2, K(60, 62, 72), K(84, 86, 98)); bx(-1.1, -.7, 1.0, 1.1, .7, 1.2, K(190, 190, 200), K(200, 200, 210), false); ball(.0, .75, .6, .55, STEEL, 'gloss'); ball(0, .85, .6, .3, K(40, 60, 120), 'gloss', false); bx(.5, -.3, 1.2, .9, .1, 1.5, K(250, 214, 80), K(250, 214, 80), false); ball(-.7, .72, .95, .1, RED, 'gloss', false); }, -1.1, -.3, 0, 1.0);
    put(() => { for (let k = 0; k < 4; k++) bx(-.7 + k * .03, -.9, k * .05, .7 + k * .03, .9, k * .05 + .04, WHITE, WHITE, false); flat(-.55, -.5, .55, .6, .21, null, () => K(120, 180, 220)); }, 1.8, 1.0, 0, 1.0);
    put(() => { turnedBox(0, 0, 0, .05, .7, .9, .4, WHITE); }, 1.0, 2.0, 0, 1.0);
  }],
  ['la-sorpresa', 'A birthday table with a present and a cake, a curtain beside it', () => {
    courtyard(2.8);
    rtable(.4, .4, 0, 1.7, 1.4, WOODL, K(70, 150, 200), 1.0); word('bizcocho', -.1, .3, .45, 1.4);
    T.gift(1.2, .9, 1.4, .55, .7, K(240, 110, 120), K(250, 220, 90), 1.0);
    put(() => { cap([0, -.2, 3.6], [0, 2.4, 3.6], .06, .06, WOODD, 'solid'); paneY(.0, .1, 2.3, .0, 3.5, (a, z) => rampOf(K(176, 40, 80))[1 + Math.floor((sin(a * 9) + 1.2) * 1.4)]); }, -3.6, -.5, 0, 1.0);
  }],
  ['las-velas', 'A birthday cake with seven candles', () => {
    courtyard(2.2);
    word('bizcocho', 0, .2, 1.1);
    for (let k = 0; k < 7; k++) { const a = k / 6 * PI * 2, r = k === 6 ? 0 : 1.05; put(() => candle(0, 0, 0, .8, [RED, BLUE, YELLOW, GREEN][k % 4], 1.0), cos(a) * r * 1.1, .2 + sin(a) * r * .55, 2.2 * 1.1, 1.0); }
  }],
  ['para-ti', 'Three wrapped presents on a stool', () => {
    courtyard(2.2);
    put(() => { lathe(0, 0, [[0, 0], [.9, 0], [.15, .1], [.15, 1.4], [1.3, 1.4], [1.3, 1.55], [0, 1.55]], WOODL, { g: .2 }); }, 0, .0, 0, 1.0);
    gift(-.6 * 1.414, .55 * 1.414, 1.55, .55, .8, K(240, 110, 120), K(250, 220, 90)); gift(.6 * 1.414, .6 * 1.414, 1.55, .5, .65, K(80, 150, 220), K(250, 244, 226)); gift(0, -.1, 2.35, .45, .6, K(100, 190, 120), K(240, 110, 130));
  }],
  ['todos-en-la-foto', 'The sentry box with lanterns lit above it', () => {
    courtyard(2.3);
    put(sentryL, 0, .3, 0, 1.2);
    for (let k = 0; k < 4; k++) put(() => lantern(0, 0, 0, LC[k], 1.0), -1.6 + k * 1.1, -.3, 4.8 + Math.sin(k * 1.5) * .2);
  }, true],
  ['por-que-no-bailas', 'A tall candle in a glass, a juice and a chair', () => {
    courtyard(2.5);
    put(() => { lathe(0, 0, [[0, 0], [.6, 0], [.7, 1.2], [.6, 1.25], [.5, 1.15], [.1, .1], [0, .1]].slice(0, 0).concat([[0, 0], [.55, 0], [.7, 1.3], [.62, 1.3], [.5, .3], [0, .3]]), K(200, 230, 245), { g: .2, spec: .06 }); lathe(0, 0, [[.22, .3], [.22, 2.6], [0, 2.62]], K(250, 240, 220), { g: .15, shadow: false }); glow(0, 0, 2.95, .26, K(255, 190, 70)); }, -.8, .1, 0, 1.0);
    word('jugo', 1.4, .6, .75); word('silla', .9, -1.7, .75);
  }, true],
  ['nos-vemos', 'A box, a bag, a hat and a book lined up by the fort\'s steps', () => {
    courtyard(2.8);
    put(() => { for (let k = 0; k < 3; k++) bx(-2.0, -1.6 - k * .6, 0, 2.0, -1.0 - k * .6 + .6, (k + 1) * .45, FORT, mixc(FORT, WHITE, .15)); }, 0, -.7, 0, .9);
    put(() => bx(-.5, -.45, 0, .5, .45, .8, K(190, 140, 90), K(214, 168, 112)), -2.0, .9, 0, 1.4);
    put(() => { bx(-.45, -.35, 0, .45, .35, 1.1, K(70, 150, 110), K(90, 170, 130)); bx(-.4, -.38, .5, .4, -.3, .9, K(50, 120, 90), K(50, 120, 90), false); }, -.5, 1.4, 0, 1.4);
    put(() => T.hatL(K(232, 196, 110), RED), 1.0, 1.4, 0, .75);
    put(() => { bx(-.5, -.35, 0, .5, .35, .22, K(60, 100, 170), K(60, 100, 170)); bx(-.45, -.3, .04, .5, .33, .18, WHITE, WHITE, false); }, 2.1, 1.6, 0, 1.4);
  }],
]);
})();
