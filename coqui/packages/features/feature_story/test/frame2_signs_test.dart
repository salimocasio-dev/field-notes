// What stands over a frame-2 scene (page 26, section 1): the answer cards in the band, drawn on the display picture
// under the hand, and speech bubbles that never cover the band.
import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_story/src/play/play.dart';
import 'package:feature_story/src/runner/band_signs.dart';
import 'package:feature_story/src/runner/bubble_place.dart';
import 'package:feature_story/src/runner/renderer.dart';
import 'package:feature_story/src/screen/frame_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/stand_in_scene.dart';
import 'support/frame2_scene.dart';
import 'support/frame2_story.dart' show cardsBeat;
import 'support/rig.dart';
import 'support/stories.dart';

const int _white = 0xFFFFFFFF;

/// A runner on the fake frame-2 scene, its frames drawn as the screen draws them.
Future<(Rig, Frame2Scene, FrameRenderer)> _rig({
  List<Object?> beats = const [],
  Map<String, String> clips = const {},
  Map<String, dynamic> extra = const {},
  List<String>? stub,
}) async {
  final scene = Frame2Scene();
  Rig? made;
  final renderer = FrameRenderer(
    setup: frame2StoryScene(scene).frame,
    spaces: scene.spaces,
    // the runner draws once while it is being made, in the largest frame
    storyFrame: () => made?.runner.frame ?? const StoryFrame(216, 384, 1),
  );
  final r = made = await Rig.make(
    story(beats: beats, clips: clips, extra: extra),
    scene: scene,
    spaces: scene.spaces,
    renderer: renderer,
    stub: stub,
    allOpen: true,
  );
  return (r, scene, renderer);
}

List<num> _onDisplay(Rig r, List<num> box) {
  final f = r.runner.frame,
      at = pictureToDisplay(
        r.runner.cam,
        box[0],
        box[1],
        frameW: f.w,
        frameH: f.h,
      ),
      z = zoomOf(r.runner.cam, frameW: f.w, frameH: f.h);
  return [at.x, at.y, box[2] * z, box[3] * z];
}

void main() {
  group('the answer cards', () {
    // the largest frame, and the frames of page 26's six phones
    for (final (frame, three, two) in [
      (const StoryFrame(216, 384, 1), [18, 80, 142], [49, 111]),
      (const StoryFrame(216, 324, 3), [18, 80, 142], [49, 111]),
      (const StoryFrame(216, 342, 3), [18, 80, 142], [49, 111]),
      (const StoryFrame(180, 312, 6), [0, 62, 124], [31, 93]),
      (const StoryFrame(192, 312, 6), [6, 68, 130], [37, 99]),
      (const StoryFrame(180, 318, 6), [0, 62, 124], [31, 93]),
      (const StoryFrame(186, 312, 7), [3, 65, 127], [34, 96]),
    ]) {
      for (final view in ['casa.wide', 'casa.puerta', 'casa.llave']) {
        test('in a ${frame.w} × ${frame.h} frame at $view: 56 × 56, 6 apart, '
            'centred, 14 rows into the band', () async {
          final (r, _, _) = await _rig(extra: {'cam': view});
          r.runner.setFrame(frame);
          for (final (keys, xs) in [
            (['a', 'b', 'c'], three),
            (['a', 'b'], two),
          ]) {
            r.runner.W['resp'] = keys;
            // a scene's own place for the cards is nothing here
            r.runner.W['respEn'] = [10, 10];
            for (final (i, k) in keys.indexed) {
              final want = [xs[i], frame.h - 82, 56, 56],
                  got = _onDisplay(r, r.runner.respBox(k)!);
              for (var j = 0; j < 4; j++) {
                expect(got[j], closeTo(want[j], 1e-9), reason: '$k $j');
              }
              expect(r.runner.bx(k), r.runner.respBox(k));
            }
          }
          expect(r.runner.respBox('c'), isNull);
        });
      }
    }

    test('are drawn on the display picture, with no tail, and the scene gets '
        'their box', () async {
      final (r, scene, renderer) = await _rig();
      r.runner.W['resp'] = ['a', 'b', 'c'];
      r.runner.draw();
      final d = renderer.display;
      expect(d.length, 216 * 384);
      int at(int x, int y) => d[y * 216 + x];
      for (final (i, k) in ['a', 'b', 'c'].indexed) {
        final x = 18 + 62 * i;
        expect(at(x + 2, 304), _white, reason: 'the card $k');
        expect(at(x + 28, 330), cardColours[k], reason: 'its picture');
        // under the card, where an old bubble has its tail: the picture
        expect(at(x + 48, 302 + 57), frame2Colours['casa']!.near);
        expect(at(x + 8, 302 + 57), frame2Colours['casa']!.near);
      }
      expect(scene.cardBoxes, [
        [18, 302, 56, 56],
        [80, 302, 56, 56],
        [142, 302, 56, 56],
      ]);
      expect(r.runner.W.containsKey('respEn'), isFalse);
    });

    test(
      'are the same size at 3×, and a scene\'s `respEn` is put back',
      () async {
        final (r, scene, renderer) = await _rig(extra: {'cam': 'casa.llave'});
        r.runner.W['resp'] = ['a', 'b'];
        r.runner.W['respEn'] = [1, 2];
        r.runner.draw();
        expect(scene.cardBoxes, [
          [49, 302, 56, 56],
          [111, 302, 56, 56],
        ]);
        expect(renderer.display[304 * 216 + 51], _white);
        expect(r.runner.W['respEn'], [1, 2]);
      },
    );

    test('a touch on a card is that answer', () async {
      final (r, _, _) = await _rig(
        beats: [
          {
            'elige': true,
            'kind': 'say',
            'options': ['a', 'b', 'c'],
            'a': <dynamic>[],
            'b': [
              {'cam': 'sala.wide'},
            ],
            'c': <dynamic>[],
          },
        ],
        extra: {'cam': 'casa.puerta'},
      );
      await r.start();
      await r.untilAsked();
      expect(r.runner.hasAnswerCards, isTrue);
      // the middle of the second card, as the screen hands a tap over
      final p = displayToPicture(
        r.runner.cam,
        108,
        330,
        frameW: 216,
        frameH: 384,
      );
      r.runner.tap(p.x, p.y);
      await r.until(() => !r.runner.running);
      expect(r.runner.V['elegido'], 'b');
      expect(r.runner.W['space'], 'sala');
    });

    for (final (view, zoom) in [
      ('casa.wide', 1),
      ('casa.puerta', 2),
      ('casa.llave', 3),
    ]) {
      for (final (keys, xs) in [
        (['a', 'b', 'c'], [18, 80, 142]),
        (['a', 'b'], [49, 111]),
      ]) {
        test('at $zoom× a touch just inside any edge of one of ${keys.length} '
            'cards is that card, and 3 display pixels round it', () async {
          /// The answer a tap at ([x], [y]) of the display picture gives, or null when it gives none.
          Future<String?> touched(int x, int y) async {
            final (r, _, _) = await _rig(
              beats: [
                {
                  'elige': true,
                  'kind': 'say',
                  'options': keys,
                  for (final k in keys) k: <dynamic>[],
                },
              ],
              extra: {'cam': view},
            );
            await r.start();
            await r.untilAsked();
            expect(zoomOf(r.runner.cam, frameW: 216, frameH: 384), zoom);
            final asked = r.runner.pendingNow!,
                p = displayToPicture(
                  r.runner.cam,
                  x,
                  y,
                  frameW: 216,
                  frameH: 384,
                );
            r.runner.tap(p.x, p.y);
            final got = asked.got;
            r.runner.leave();
            return got;
          }

          const top = 302, side = 56, middle = 28;
          for (final (i, k) in keys.indexed) {
            final x = xs[i];
            // the edge's own pixel, and the one inside it
            for (final into in [0, 1]) {
              for (final (name, at) in [
                ('left', (x + into, top + middle)),
                ('right', (x + side - 1 - into, top + middle)),
                ('top', (x + middle, top + into)),
                ('bottom', (x + middle, top + side - 1 - into)),
              ]) {
                expect(
                  await touched(at.$1, at.$2),
                  k,
                  reason: '$k, $into inside the $name edge',
                );
              }
            }
            // 2 outside it is still the card, 4 outside it is not
            expect(await touched(x - 2, top + middle), k);
            expect(await touched(x + side + 1, top + middle), k);
            expect(await touched(x + middle, top - 2), k);
            expect(await touched(x + middle, top - 4), isNull);
          }
        });
      }
    }

    test('the hand stands over them', () async {
      final (r, _, renderer) = await _rig();
      r.runner.W['resp'] = ['a', 'b', 'c'];
      r.runner.W['spot'] = 'b';
      r.runner.draw();
      // the hand points at the card's middle, 6 rows above its bottom; its first dark pixel is 4 hand pixels along
      final b = r.runner.respBox('b')!, cam = r.runner.cam;
      final hx = (b[0] + b[2] / 2 - cam[0] + .5).floor() - 12,
          hy = (b[1] + b[3] - 6 - cam[1] + .5).floor();
      final down = (r.runner.F >> 2) % 2 == 1;
      expect(renderer.display[(hy + (down ? 0 : 9)) * 216 + hx + 12], OUT);
    });

    test('each space is baked once, on an engine of its own size', () async {
      final (r, scene, renderer) = await _rig();
      r.runner.draw();
      expect(renderer.bakes, 1);
      unawaited(r.runner.camGo('sala.wide'));
      r.runner.draw();
      expect(renderer.display[10 * 216 + 10], frame2Colours['sala']!.sky);
      unawaited(r.runner.camGo('casa.wide'));
      r.runner.draw();
      expect(renderer.display[10 * 216 + 10], frame2Colours['casa']!.sky);
      expect(renderer.bakes, 2);
      expect(renderer.bakeMs.keys, ['casa|k.casa', 'sala|k.sala']);
      expect(scene.drawnSpaces.last, 'casa');
    });

    test('the no-screen player draws them on its scratch picture', () async {
      final scene = Frame2Scene();
      final r = await Rig.make(story(), scene: scene, spaces: scene.spaces);
      final headless = r.runner.renderer as HeadlessRenderer;
      expect(headless.display.length, 216 * 384);
      r.runner.W['resp'] = ['a', 'b', 'c'];
      r.runner.W['spot'] = 'b';
      r.runner.draw();
      expect(scene.cardBoxes, [
        [18, 302, 56, 56],
        [80, 302, 56, 56],
        [142, 302, 56, 56],
      ]);
      int at(int x, int y) => headless.display[y * 216 + x];
      for (final (i, k) in ['a', 'b', 'c'].indexed) {
        final x = 18 + 62 * i;
        expect(at(x + 2, 304), _white, reason: 'card $k border/fill');
        expect(at(x + 28, 330), cardColours[k], reason: 'card $k icon');
      }
    });

    test('play(spaces:) runs a frame-2 story with cardsBeat on a 216 × 384 '
        'scratch display picture', () async {
      final scene = Frame2Scene();
      final trace = await play(
        story: story(beats: [cardsBeat], clips: {'pregunta': 'Elige.'}),
        plan: 'right',
        seed: 1,
        sceneFor: (_) => scene,
        course: TestCourse(),
        progress: TestProgress(),
        spaces: (s) => (s as Frame2Scene).spaces,
      );
      expect(trace['finished'], isTrue);
      expect(scene.cardBoxes, isNotEmpty);
      expect(scene.cardBoxes.take(3).toList(), [
        [18, 302, 56, 56],
        [80, 302, 56, 56],
        [142, 302, 56, 56],
      ]);
    });

    test(
      'an old scene (no spaces) keeps a 196 × 216 headless display',
      () async {
        final r = await Rig.make(story(), scene: StandInScene());
        final headless = r.runner.renderer as HeadlessRenderer;
        expect(headless.display.length, 196 * 216);
      },
    );

    test('BandSigns with inBand: false keeps cards off-band and draws single '
        '58 × 58 cards cleanly', () async {
      final scene = Frame2Scene();
      final r = await Rig.make(story(), scene: scene, spaces: scene.spaces);
      final band = BandSigns(
        host: r.runner,
        scene: scene,
        frame: () => r.runner.frame,
        inBand: () => false,
      );
      r.runner.W['resp'] = ['a', 'b', 'c'];
      r.runner.W['spot'] = 'b';
      expect(band.respBox('b'), isNull);
      final p = displayToPicture(
        r.runner.cam,
        108,
        330,
        frameW: 216,
        frameH: 384,
      );
      expect(band.touches('b', p.x, p.y), isFalse);

      final dcPix = Uint32List(216 * 384);
      final dc = Ctx(dcPix, 216, 384);
      band.drawCards(dc, 0);
      expect(dcPix.every((px) => px == 0), isTrue);

      const side = BandSigns.cardPictureSide;
      expect(side, 58);
      final cardPix = Uint32List(side * side);
      final cardCtx = Ctx(cardPix, side, side);
      band.drawCard('b', cardCtx, 0);
      expect(cardPix[0 * side + 1], OUT);
      expect(cardPix[1 * side + 0], OUT);
      expect(cardPix[2 * side + 2], _white);
      expect(cardPix[29 * side + 29], cardColours['b']);
      // W['resp'] and W['respEn'] are restored
      expect(r.runner.W['resp'], ['a', 'b', 'c']);
      expect(r.runner.W.containsKey('respEn'), isFalse);

      // spotted answer card does not place a hand or dim the picture
      expect(band.handPoint(), isNull);
      final picPix = Uint32List(scene.SW * scene.SH)
        ..fillRange(0, scene.SW * scene.SH, frame2Colours['casa']!.sky);
      final picCtx = Ctx(picPix, scene.SW, scene.SH);
      band.drawSigns(picCtx, 0);
      expect(picPix[10 * scene.SW + 10], frame2Colours['casa']!.sky);
      expect(r.runner.W['spot'], 'b');

      // non-card scene thing still gets hand and spot dimming
      r.runner.W['spot'] = 'puerta';
      expect(band.handPoint(), isNotNull);
      band.drawSigns(picCtx, 0);
      expect(picPix[10 * scene.SW + 10], isNot(frame2Colours['casa']!.sky));
      expect(r.runner.W['spot'], 'puerta');
    });

    test('the display picture is the frame\'s size', () async {
      final (r, _, renderer) = await _rig();
      expect(renderer.display.length, 216 * 384);
      r.runner.setFrame(const StoryFrame(180, 312, 6));
      r.runner.draw();
      expect(renderer.display.length, 180 * 312);
    });
  });

  group('bubbles and the band', () {
    const cw = 216.0, ch = 384.0, band = 288.0;
    const cam = [0, 0, 216, 384];
    final frogs = [
      for (var y = 0; y <= 360; y += 20)
        for (final x in [0, 90, 180])
          frogBox({'x': x, 'y': y, 's': 1, 'dy': 0}),
    ];

    BubblePlacement place(
      String who,
      ({num x, num y, num w, num h}) frog,
      double bw,
      double bh, [
      double? bandTop,
    ]) => placeBubble(
      who: who,
      cam: cam,
      cw: cw,
      ch: ch,
      bw: bw,
      bh: bh,
      frog: frog,
      frogDy: 0,
      at: [frog.x + frog.w / 2, frog.y - 1],
      bandTop: bandTop,
    )!;

    test('with a band, no bubble goes under its top', () {
      final modes = <BubbleSideMode>{};
      for (final top in [band, 287.6, 233.25]) {
        for (final f in frogs) {
          for (final who in ['coqui', 'luis']) {
            for (final (bw, bh) in [(56.0, 45.0), (150.0, 90.0)]) {
              final p = place(who, f, bw, bh, top), r = bubbleRectOf(p, bw, bh);
              modes.add(p.mode);
              expect(
                r[1] + r[3],
                lessThanOrEqualTo(top),
                reason: '$who at $f, $bw × $bh, ${p.mode}',
              );
            }
          }
        }
      }
      expect(modes, BubbleSideMode.values.toSet());
    });

    test('above the band a bubble stands where it always did', () {
      var kept = 0;
      for (final f in frogs) {
        for (final who in ['coqui', 'luis']) {
          final old = place(who, f, 56, 45),
              r = bubbleRectOf(old, 56, 45),
              with_ = place(who, f, 56, 45, band);
          if (r[1] + r[3] > band - 4) continue;
          kept++;
          expect(
            [with_.left, with_.top, with_.mode, with_.tail, with_.maxWidth],
            [old.left, old.top, old.mode, old.tail, old.maxWidth],
          );
        }
      }
      expect(kept, greaterThan(20));
    });

    test(
      'with no band the numbers are today\'s, down to the stage\'s foot',
      () {
        // a frog at the foot of the stage: beside him the bubble's middle stops half a bubble and 4 above the foot
        final f = frogBox({'x': 0, 'y': 380, 's': 1, 'dy': 0});
        final beside = place('coqui', f, 56, 45);
        expect(beside.mode, BubbleSideMode.right);
        expect(beside.top, (ch - 45 / 2 - 4 + .5).floor());
        expect(place('luis', f, 56, 45).top, 379);
        expect(
          placeAboveMic(
            const MicAnchor(cx: 100, top: 330, viewLeft: 0, viewRight: cw),
            56,
          )!.top,
          306,
        );
      },
    );

    test('a bubble above the mic stays above the band too', () {
      MicAnchor mic(double top) =>
          MicAnchor(cx: 100, top: top, viewLeft: 0, viewRight: cw);
      // a mic in the band
      expect(placeAboveMic(mic(330), 56)!.top, 306);
      expect(placeAboveMic(mic(330), 56, bandTop: band)!.top, 287);
      expect(placeAboveMic(mic(330), 56, bandTop: 287.6)!.top, 286);
      // a mic over the stage, the cards up
      expect(placeAboveMic(mic(180), 56, bandTop: band)!.top, 156);
      expect(placeAboveMic(null, 56, bandTop: band), isNull);
    });

    // a turn of Coquí's with the frog at [y]: where its bubble goes, and with what the screen measured
    Future<String?> turnAt(
      num y, {
      required bool screen,
      bool old = false,
    }) async {
      final Rig r;
      final beats = [
        {'act': 'baja'},
        'turno',
      ];
      void lower(Rig rig) {
        (rig.runner.W['cq'] as Map<String, dynamic>)['y'] = y;
      }

      Map<String, dynamic> marked() => story(
        beats: beats,
        extra: {
          'clips': <String, dynamic>{
            'turno': {
              'who': 'tu',
              'text': 'hola',
              'tu_turno': [
                {
                  'palabra': 'hola',
                  'formas': ['hola'],
                },
              ],
            },
          },
        },
      );

      late final Rig rig;
      final acts = {'baja': (Map<String, dynamic> _) async => lower(rig)};
      if (old) {
        rig = await Rig.make(
          marked(),
          scene: StandInScene(acts: acts),
          stub: ['none'],
          allOpen: true,
        );
      } else {
        final scene = Frame2Scene(acts: acts);
        rig = await Rig.make(
          marked(),
          scene: scene,
          spaces: scene.spaces,
          stub: ['none'],
          allOpen: true,
        );
      }
      r = rig;
      if (screen) {
        final h = r.runner.frame.h.toDouble();
        r.runner.bubbleMetrics = () => BubbleMetrics(
          cw: r.runner.frame.w.toDouble(),
          ch: h,
          bw: 56,
          bh: 45,
          bandTop: r.runner.bandTopOn(h),
        );
      }
      await r.start();
      await r.until(() => r.runner.HAB.est == 'ready', what: 'the mic');
      expect(r.runner.view.bubbleOn, isTrue);
      final where = r.runner.view.bubbleWho;
      r.runner.leave();
      return where;
    }

    test(
      'a turn\'s bubble at the frog takes the whole band as covered',
      () async {
        // on the stage, he speaks beside himself
        expect(await turnAt(180, screen: true), 'coqui');
        // the bubble beside him there would reach the band (row 288): above the mic
        expect(await turnAt(260, screen: true), 'mic');
        expect(await turnAt(320, screen: true), 'mic');
        // with no screen to measure it, and on an old scene, there is no band
        expect(await turnAt(320, screen: false), 'coqui');
        expect(await turnAt(150, screen: true, old: true), 'coqui');
      },
    );
  });
}
