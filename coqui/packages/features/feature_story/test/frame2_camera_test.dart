// A frame-2 scene's camera (page 26, section 3): the start view, `cam` steps to `space.view`, bare and old view names,
// cuts and pans and how long each takes, and a new frame from the screen. Played on a fake frame-2 scene.
import 'dart:async';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/stand_in_scene.dart';
import 'support/frame2_scene.dart';
import 'support/rig.dart';
import 'support/stories.dart';

// the cameras of the fake scene's views in the largest frame, 216 × 384
const List<int> wide = [12, 0, 216, 384],
    puerta = [0, 28, 108, 192],
    ventana = [132, 164, 108, 192],
    llave = [102, 115, 72, 128],
    sala = [0, 0, 216, 384];

/// What the runner showed when an act ran.
typedef Mark = ({int F, String space, List<num> cam});

Future<(Rig, List<Mark>)> _rig(
  List<Object?> beats, {
  Map<String, dynamic> extra = const {},
}) async {
  final marks = <Mark>[];
  late final Rig r;
  final scene = Frame2Scene(
    acts: {
      'mark': (_) async => marks.add((
        F: r.runner.F,
        space: r.runner.W['space'] as String,
        cam: List<num>.of(r.runner.cam),
      )),
    },
  );
  r = await Rig.make(
    story(beats: beats, extra: extra),
    scene: scene,
    spaces: scene.spaces,
  );
  return (r, marks);
}

const Map<String, dynamic> _mark = {'act': 'mark'};

/// Goes on to the next frame of the story.
Future<void> _frame(Rig r) async {
  final f = r.runner.F;
  while (r.runner.F == f) {
    expect(await r.tick(), isTrue);
  }
}

void main() {
  test('the fake sheet passes the checker of page 26', () {
    final s = frame2Sheet();
    expect(s.frame, 2);
    expect(s.spaces!.problems(oldNames: ['wide', 'puerta']), isEmpty);
  });

  group('the start view', () {
    test(
      'the sheet\'s `start`, in the largest frame when none is given',
      () async {
        final (r, _) = await _rig([]);
        expect(r.runner.isFrame2, isTrue);
        expect(r.runner.frame, const StoryFrame(216, 384, 1));
        expect([r.runner.DW, r.runner.DH], [216, 384]);
        expect([r.runner.SW, r.runner.SH], [240, 384]);
        expect(r.runner.W['space'], 'casa');
        expect(r.runner.cam, wide);
        expect(r.runner.at('casa.wide'), isTrue);
        expect(r.runner.at('wide'), isTrue);
        expect(r.runner.at('sala.wide'), isFalse);
      },
    );

    for (final (name, space, cam) in [
      ('casa.llave', 'casa', llave),
      ('sala.wide', 'sala', sala),
      // an old view name, and a bare name of the start space
      ('puerta', 'casa', puerta),
      ('ventana', 'casa', ventana),
    ]) {
      test('a story\'s own `cam` "$name" is its start view', () async {
        final (r, _) = await _rig([], extra: {'cam': name});
        expect(r.runner.W['space'], space);
        expect(r.runner.cam, cam);
      });
    }

    test('a story\'s map of old view rectangles is nothing to it', () async {
      final (r, _) = await _rig(
        [],
        extra: {
          'cam': {
            'wide': [1, 2, 196, 216],
          },
        },
      );
      expect(r.runner.W['space'], 'casa');
      expect(r.runner.cam, wide);
    });

    test('it comes back at every new play', () async {
      final (r, marks) = await _rig([
        _mark,
        {'cam': 'sala.wide'},
        _mark,
      ]);
      for (var play = 0; play < 2; play++) {
        await r.finish((_) => null);
      }
      expect(
        [for (final m in marks) m.space],
        ['casa', 'sala', 'casa', 'sala'],
      );
    });
  });

  group('cam steps', () {
    for (final n in [null, 5]) {
      test('a cut to another space waits ${n ?? 9} frames, and shows from the '
          'first', () async {
        final (r, marks) = await _rig([
          _mark,
          {'cam': 'sala.wide', 'n': ?n},
          _mark,
        ]);
        await r.start();
        await r.until(() => marks.isNotEmpty);
        // the space changes at once
        expect(r.runner.W['space'], 'sala');
        expect([r.runner.SW, r.runner.SH], [216, 384]);
        await _frame(r);
        expect(r.runner.cam, sala);
        expect(marks, hasLength(1));
        await r.until(() => marks.length == 2);
        expect(marks[1].F - marks[0].F, n ?? 9);
        expect(marks[1].cam, sala);
      });
    }

    test('zoom 1, 2 and 3 are cuts', () async {
      final (r, marks) = await _rig([
        _mark,
        {'cam': 'casa.puerta'},
        _mark,
        {'cam': 'casa.llave', 'n': 5},
        _mark,
        {'cam': 'casa.wide'},
        _mark,
      ]);
      await r.start();
      for (final (i, cam) in [puerta, llave, wide].indexed) {
        await r.until(() => marks.length == i + 1);
        await _frame(r);
        expect(r.runner.cam, cam, reason: 'the first frame of move $i');
      }
      await r.until(() => marks.length == 4);
      expect(
        [for (var i = 1; i < 4; i++) marks[i].F - marks[i - 1].F],
        [9, 5, 9],
      );
    });

    for (final n in [null, 12]) {
      test(
        'a pan inside a space, ${n == null ? 'its own length' : '$n frames'}, '
        'in whole pixels',
        () async {
          final frames = n ?? CamSlide.panFrames(puerta, ventana);
          expect(CamSlide.panFrames(puerta, ventana), 16);
          final (r, marks) = await _rig([
            {'cam': 'casa.puerta'},
            _mark,
            {'cam': 'ventana', 'n': ?n},
            _mark,
          ]);
          await r.start();
          await r.until(() => marks.length == 1);
          final cams = <List<num>>[];
          while (marks.length == 1) {
            await _frame(r);
            cams.add(List<num>.of(r.runner.cam));
          }
          expect(marks[1].F - marks[0].F, frames);
          expect(cams.length, frames);
          expect(cams.last, ventana);
          var x = puerta[0] as num, y = puerta[1] as num;
          for (final c in cams) {
            expect(c, everyElement(isA<int>()));
            expect([c[2], c[3]], [108, 192]);
            expect(c[0], greaterThanOrEqualTo(x));
            expect(c[1], greaterThanOrEqualTo(y));
            (x, y) = (c[0], c[1]);
          }
          // it slides: it is not there at the first frame
          expect(cams.first, isNot(ventana));
          expect(cams[frames ~/ 2], isNot(ventana));
        },
      );
    }

    test(
      'a bare name is a view of the current space; else an old name',
      () async {
        final (r, marks) = await _rig([
          {'cam': 'llave'}, // casa's own
          _mark,
          {'cam': 'sala.wide'},
          _mark,
          {'cam': 'wide'}, // sala's own, not casa's: no move
          _mark,
          {'cam': 'puerta'}, // sala has none: the old name
          _mark,
          {'cam': 'wide'}, // casa's again
          _mark,
        ]);
        await r.finish((_) => null);
        expect(
          [for (final m in marks) m.space],
          ['casa', 'sala', 'sala', 'casa', 'casa'],
        );
        expect(
          [for (final m in marks) m.cam],
          [llave, sala, sala, puerta, wide],
        );
        // a step to the view the camera is at waits nothing
        expect(marks[2].F, marks[1].F);
      },
    );

    test('a step before the next frame starts in the new space', () async {
      final (r, _) = await _rig([]);
      unawaited(r.runner.camGo('sala.wide'));
      expect(r.runner.W['space'], 'sala');
      expect(r.runner.cam, sala);
      expect(r.runner.at('sala.wide'), isTrue);
      // a view of the first space again: a cut from sala's, not a slide from where it was
      var back = false;
      unawaited(r.runner.camGo('casa.puerta').then((_) => back = true));
      expect(r.runner.cam, puerta);
      for (var i = 0; i < 9; i++) {
        await _frame(r);
        expect(r.runner.cam, puerta);
      }
      expect(back, isTrue);
    });

    test('a name no view has is the sheet\'s own error', () async {
      final (r, _) = await _rig([]);
      expect(() => r.runner.camGo('techo'), throwsA(isA<SheetError>()));
      expect(() => r.runner.camGo('sala.puerta'), throwsA(isA<SheetError>()));
      expect(() => r.runner.at('techo'), throwsA(isA<SheetError>()));
    });
  });

  group('the screen\'s frame', () {
    test(
      'a new one cuts to the current view in it, and ends the move',
      () async {
        final (r, marks) = await _rig([
          {'cam': 'casa.puerta'},
          _mark,
          {'cam': 'ventana'},
          _mark,
        ]);
        await r.start();
        await r.until(() => marks.length == 1);
        await _frame(r);
        await _frame(r);
        expect(r.runner.cam, isNot(ventana));
        const small = StoryFrame(180, 312, 6);
        final at = r.runner.F;
        r.runner.setFrame(small);
        final space = frame2Sheet().spaces!;
        final want = space
            .space('casa')
            .camOf(space.view('casa.ventana'), small);
        expect(r.runner.frame, small);
        expect([r.runner.DW, r.runner.DH], [180, 312]);
        expect(r.runner.cam, want);
        await r.drain();
        expect(marks, hasLength(2), reason: 'whoever waited for it goes on');
        expect(marks[1].F, at);
        await _frame(r);
        expect(r.runner.cam, want, reason: 'the old move is gone');
      },
    );

    test('the same frame changes nothing', () async {
      final (r, marks) = await _rig([
        {'cam': 'casa.puerta'},
        _mark,
        {'cam': 'ventana'},
        _mark,
      ]);
      await r.start();
      await r.until(() => marks.length == 1);
      await _frame(r);
      final cam = List<num>.of(r.runner.cam);
      r.runner.setFrame(r.runner.frame);
      await r.drain();
      expect(r.runner.cam, cam);
      expect(marks, hasLength(1));
    });

    test('an old scene keeps today\'s frame', () async {
      final r = await Rig.make(story(), scene: StandInScene());
      expect(r.runner.isFrame2, isFalse);
      r.runner.setFrame(const StoryFrame(180, 312, 6));
      expect(r.runner.frame, StoryFrame.old);
      expect([r.runner.DW, r.runner.DH], [196, 216]);
      expect([r.runner.SW, r.runner.SH], [240, 216]);
      expect(r.runner.cam, [0, 0, 196, 216]);
      expect(r.runner.bandTopOn(400), isNull);
    });
  });
}
