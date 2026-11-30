// The bigger story frame of page 26 (approved Nov 29 2026): the frame rule against the page's six phones and its
// landscape example; views at zoom 1, 2 and 3 of any frame over a space; a `cam` step that cuts on a change of space or
// zoom and pans in whole pixels inside one space, with page 26 section 3's default length; and the frame recipe drawing
// a 3x view into a frame-sized display. Today's 196 x 216 frame is checked to be unchanged by camera_test.dart.
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

import 'support/signs_replay.dart' show SignScene, flatBaked;

void main() {
  group('the frame rule (page 26, section 1)', () {
    // the page's table: phone, points, device pixels a point, insets (top, bottom), then scale, frame, on screen
    final phones = <(String, num, num, num, num, num, int, int, int, int, int)>[
      ('Small phone (page 09)', 360, 640, 2, 24, 0, 3, 216, 324, 324, 486),
      ('iPhone SE', 375, 667, 2, 20, 0, 3, 216, 342, 324, 513),
      ('Android 360 x 800', 360, 800, 3, 24, 24, 6, 180, 312, 360, 624),
      ('iPhone 13 to 16', 390, 844, 3, 47, 34, 6, 192, 312, 384, 624),
      ('Android 412 x 915', 412, 915, 2.625, 24, 24, 6, 180, 318, 411, 727),
      ('iPhone Pro Max', 440, 956, 3, 62, 34, 7, 186, 312, 434, 728),
    ];
    for (final (name, w, h, r, top, bottom, k, fw, fh, pw, ph) in phones) {
      test('$name: scale $k, $fw x $fh, $pw x $ph points', () {
        final f = StoryFrame.portrait(
          width: w,
          height: h,
          ratio: r,
          top: top,
          bottom: bottom,
        );
        expect(f, StoryFrame(fw, fh, k));
        // on screen, in points (the page's column, to the nearest point)
        expect((f.w * f.scale / r).round(), pw);
        expect((f.h * f.scale / r).round(), ph);
        // the safe box always shows; no phone shows more than the largest frame
        expect(f.w, inInclusiveRange(safeW, frameMaxW));
        expect(f.h, inInclusiveRange(safeH, frameMaxH));
        expect(f.w % 6, 0);
        expect(f.h % 6, 0);
        expect(f.zooms, [1, 2, 3]);
        // the stage is never less than 192 rows high
        expect(f.stageH, greaterThanOrEqualTo(192));
        expect(f.stageH, f.h - 96);
      });
    }

    test('landscape: an 844 x 390 iPhone at x3, 47 off each side and 21 off '
        'the bottom, is 216 x 300 at scale 3', () {
      expect(
        StoryFrame.landscape(
          width: 844,
          height: 390,
          ratio: 3,
          left: 47,
          right: 47,
          bottom: 21,
        ),
        const StoryFrame(216, 300, 3),
      );
    });

    test('the rule in device pixels: k = min(floor(w / 180), floor(h / 288)), '
        'then min(216, floor(w / k)) x min(384, floor(h / k)), down to a '
        'multiple of 6', () {
      expect(StoryFrame.fit(720, 976), const StoryFrame(216, 324, 3));
      expect(StoryFrame.fit(1081.5, 1939.875), const StoryFrame(180, 318, 6));
      // exactly the safe box at scale 1
      expect(StoryFrame.fit(180, 288), const StoryFrame(180, 288, 1));
      // a tall narrow screen is capped at 384 rows, a wide short one at 216 columns
      expect(StoryFrame.fit(180, 1000), const StoryFrame(180, 384, 1));
      expect(StoryFrame.fit(1000, 288), const StoryFrame(216, 288, 1));
      // a screen smaller than the safe box gets the safe box at scale 1
      expect(StoryFrame.fit(100, 100), const StoryFrame(180, 288, 1));
      // every size from the smallest to past the largest phone: whole scale, multiples of 6, inside the bounds
      for (var w = 180; w <= 1400; w += 7) {
        for (var h = 288; h <= 2400; h += 13) {
          final f = StoryFrame.fit(w, h);
          expect(f.scale, greaterThanOrEqualTo(1));
          expect(f.w * f.scale, lessThanOrEqualTo(w), reason: '$w x $h');
          expect(f.h * f.scale, lessThanOrEqualTo(h), reason: '$w x $h');
          expect(f.w % 6 + f.h % 6, 0);
          expect(f.w, inInclusiveRange(safeW, frameMaxW));
          expect(f.h, inInclusiveRange(safeH, frameMaxH));
        }
      }
    });

    test('today\'s frame is 196 x 216, zoom 1 and 2 only', () {
      expect(StoryFrame.old.w, displayW);
      expect(StoryFrame.old.h, displayH);
      expect(StoryFrame.old.zooms, [1, 2]);
    });
  });

  group('views at zoom 1, 2 and 3 of a frame over a space', () {
    const f = StoryFrame(216, 324, 3);
    List<int> at(num x, num y, int z, {int sw = 240, int sh = 384}) =>
        viewAt(x, y, z, picW: sw, picH: sh, frameW: f.w, frameH: f.h);

    test('the frame divided by the zoom, centred, kept inside the space', () {
      expect(at(120, 192, 1), [12, 30, 216, 324]);
      expect(at(120, 192, 2), [66, 111, 108, 162]);
      expect(at(120, 192, 3), [84, 138, 72, 108]);
      expect(at(0, 0, 3), [0, 0, 72, 108]);
      expect(at(240, 384, 3), [168, 276, 72, 108]);
      // a long street, panned along
      expect(at(400, 192, 1, sw: 480), [264, 30, 216, 324]);
      expect(at(479, 192, 1, sw: 480), [264, 30, 216, 324]);
    });
    test('every zoom of every frame of the table is whole pixels', () {
      for (final fr in const [
        StoryFrame(216, 324, 3),
        StoryFrame(216, 342, 3),
        StoryFrame(180, 312, 6),
        StoryFrame(192, 312, 6),
        StoryFrame(180, 318, 6),
        StoryFrame(186, 312, 7),
      ]) {
        for (final z in [1, 2, 3]) {
          final v = viewAt(
            108,
            192,
            z,
            picW: 216,
            picH: 384,
            frameW: fr.w,
            frameH: fr.h,
          );
          expect(v[2] * z, fr.w);
          expect(v[3] * z, fr.h);
          expect(zoomOf(v, frameW: fr.w, frameH: fr.h), z);
        }
      }
    });
    test('zoomOf takes 1, 2 and 3 for any frame, and nothing fractional', () {
      expect(zoomOf([0, 0, 216, 324], frameW: 216, frameH: 324), 1);
      expect(zoomOf([0, 0, 108, 162], frameW: 216, frameH: 324), 2);
      expect(zoomOf([0, 0, 72, 108], frameW: 216, frameH: 324), 3);
      for (final bad in [
        [0, 0, 54, 81],
        [0, 0, 216, 162],
        [0, 0, 196, 216],
        [0, 0, 71.9, 108],
      ]) {
        expect(
          () => zoomOf(bad, frameW: 216, frameH: 324),
          throwsArgumentError,
          reason: '$bad',
        );
      }
      // today's frame still refuses a third of itself
      expect(() => zoomOf([0, 0, 65, 72]), throwsArgumentError);
      expect(() => viewAt(120, 108, 3), throwsArgumentError);
    });
    test('zoom 0 and 4 do not exist', () {
      for (final z in [0, 4, 6]) {
        expect(() => at(120, 192, z), throwsArgumentError);
      }
    });
    test('picture <-> display through a 3x view', () {
      final cam = at(120, 192, 3);
      final d = pictureToDisplay(cam, 100, 150, frameW: f.w, frameH: f.h);
      expect(d, (x: 48.0, y: 36.0));
      final p = displayToPicture(cam, 50, 38, frameW: f.w, frameH: f.h);
      expect(p.x.floor(), 100);
      expect(p.y.floor(), 150);
    });
  });

  group('a cam step of a frame-2 scene (page 26, section 3)', () {
    const f = StoryFrame(216, 324, 3);
    List<int> at(num x, num y, int z, {int sw = 480}) =>
        viewAt(x, y, z, picW: sw, picH: 384, frameW: f.w, frameH: f.h);

    test('a change of space is a cut, and still waits n frames', () {
      final a = at(120, 192, 1), b = at(130, 192, 1);
      final m = CamSlide.inFrame(
        from: a,
        to: b,
        f0: 10,
        frame: f,
        fromSpace: 'casa',
        toSpace: 'sala',
      );
      expect(m.cut, isTrue);
      expect(m.n, 9);
      expect(m.at(11).cam, b);
      expect(m.at(18).done, isFalse);
      expect(m.at(19).done, isTrue);
    });
    test('a change of zoom is a cut: 1 to 2, 2 to 3, 3 to 1', () {
      for (final (za, zb) in [(1, 2), (2, 3), (3, 1)]) {
        final a = at(120, 192, za), b = at(120, 192, zb);
        final m = CamSlide.inFrame(
          from: a,
          to: b,
          f0: 0,
          n: 5,
          frame: f,
          fromSpace: 'casa',
          toSpace: 'casa',
        );
        expect(m.cut, isTrue);
        expect(m.n, 5);
        for (var k = 1; k <= 5; k++) {
          expect(m.at(k).cam, b);
        }
      }
    });
    test('inside one space at one zoom it is a pan in whole pixels', () {
      for (final z in [1, 2, 3]) {
        final a = at(110, 192, z), b = at(370, 192, z);
        final m = CamSlide.inFrame(
          from: a,
          to: b,
          f0: 0,
          frame: f,
          fromSpace: 'calle',
          toSpace: 'calle',
        );
        expect(m.cut, isFalse);
        final steps = m.steps();
        expect(steps.last, b);
        var last = a[0];
        for (final s in steps) {
          expect(s[2], a[2]);
          expect(s[3], a[3]);
          expect(s[0], greaterThanOrEqualTo(last));
          last = s[0];
          // the old ease, rounded
          expect(s.every((v) => v == v.roundToDouble()), isTrue);
        }
        expect(m.at(0).cam, a);
      }
    });
    test('a pan\'s default length: 9 frames, 1 for every 12 px over 108, at '
        'most 24', () {
      int n(int dx, [int dy = 0]) => CamSlide.inFrame(
        from: [0, 0, 216, 324],
        to: [dx, dy, 216, 324],
        f0: 0,
        frame: f,
        fromSpace: 'calle',
        toSpace: 'calle',
      ).n;
      expect(n(0), 9);
      expect(n(40), 9);
      expect(n(108), 9);
      expect(n(109), 10);
      expect(n(120), 10);
      expect(n(121), 11);
      expect(n(144), 12);
      expect(n(240), 20);
      expect(n(288), 24);
      expect(n(289), 24);
      expect(n(600), 24);
      // the straight distance: 96 across and 72 down is 120
      expect(n(96, 72), 10);
      expect(CamSlide.panFrames([0, 0], [180, 0]), 15);
      // a given n wins; 0 is no n
      expect(
        CamSlide.inFrame(
          from: [0, 0, 216, 324],
          to: [200, 0, 216, 324],
          f0: 0,
          n: 14,
          frame: f,
          fromSpace: 'calle',
          toSpace: 'calle',
        ).n,
        14,
      );
      expect(
        CamSlide.inFrame(
          from: [0, 0, 216, 324],
          to: [200, 0, 216, 324],
          f0: 0,
          n: 0,
          frame: f,
          fromSpace: 'calle',
          toSpace: 'calle',
        ).n,
        17,
      );
      // a cut keeps 9
      expect(
        CamSlide.inFrame(
          from: [0, 0, 216, 324],
          to: [200, 0, 216, 324],
          f0: 0,
          frame: f,
          fromSpace: 'calle',
          toSpace: 'casa',
        ).n,
        9,
      );
    });
    test('an old scene\'s slide keeps 9 frames, however long', () {
      // the longest slide of today's picture at zoom 2: 142 across, 108 down
      final m = CamSlide(from: [0, 0, 98, 108], to: [142, 108, 98, 108], f0: 0);
      expect(m.n, 9);
      expect(m.cut, isFalse);
    });
    test('a view that is not of the frame is refused', () {
      expect(
        () => CamSlide.inFrame(
          from: [0, 0, 196, 216],
          to: [0, 0, 216, 324],
          f0: 0,
          frame: f,
          fromSpace: 'a',
          toSpace: 'a',
        ),
        throwsArgumentError,
      );
    });
  });

  group('the frame recipe in a bigger frame', () {
    test('a 3x view of a 240 x 384 space fills a 216 x 324 display with 3 x 3 '
        'blocks; the hand follows the view', () {
      const f = StoryFrame(216, 324, 3);
      const sw = 240, sh = 384;
      final engine = PpEngine(w: sw, h: sh, s: 26);
      // every picture pixel a colour of its own
      final pic = Uint32List.fromList([
        for (var i = 0; i < sw * sh; i++) 0xFF000000 | i,
      ]);
      final display = Uint32List(f.w * f.h);
      final scene = SignScene(
        <String, dynamic>{
          'box': <String, dynamic>{},
          'handAt': <String, dynamic>{},
          'heartAt': [0, 0],
        },
        sw,
        sh,
      );
      final cam = viewAt(
        120,
        192,
        3,
        picW: sw,
        picH: sh,
        frameW: f.w,
        frameH: f.h,
      );
      void draw({List<num>? hand}) => drawFrame(
        engine: engine,
        baked: flatBaked(pic),
        scene: scene,
        W: {},
        F: 0,
        tick: 70,
        cam: cam,
        shadows: const [],
        c: Ctx(engine.pix, sw, sh),
        display: display,
        dc: Ctx(display, f.w, f.h),
        signs: (c, a) {},
        handPoint: hand,
        frameW: f.w,
        frameH: f.h,
      );
      draw();
      for (var j = 0; j < f.h; j++) {
        for (var i = 0; i < f.w; i++) {
          final sx = cam[0] + i ~/ 3, sy = cam[1] + j ~/ 3;
          expect(display[j * f.w + i], pic[sy * sw + sx]);
        }
      }
      // the hand is drawn on the display, at the view's zoom
      final before = Uint32List.fromList(display);
      draw(hand: [cam[0] + 36, cam[1] + 54]);
      var changed = 0;
      for (var i = 0; i < display.length; i++) {
        if (display[i] != before[i]) changed++;
      }
      expect(changed, greaterThan(0));
      // a display of today's size is refused for this frame
      expect(
        () => drawFrame(
          engine: engine,
          baked: flatBaked(pic),
          scene: scene,
          W: {},
          F: 0,
          tick: 70,
          cam: cam,
          shadows: const [],
          c: Ctx(engine.pix, sw, sh),
          display: Uint32List(displayW * displayH),
          dc: Ctx(Uint32List(displayW * displayH), displayW, displayH),
          signs: (c, a) {},
          frameW: f.w,
          frameH: f.h,
        ),
        throwsArgumentError,
      );
    });
  });
}
