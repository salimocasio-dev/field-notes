// Frame-2 sheets (page 26, section 2, approved Nov 29 2026): `frame: 2`, `spaces` (kind, size, origin, s, views),
// `start`, `old_views`, and per space its spots, things, front and shadows, read by both readers (Sheet for the old
// scenes as they move over, SceneSheet for the new ones); the checker (a view's safe box inside its space, a space at
// least 216 x 384, every old view mapped); and a sheet without `frame: 2` read exactly as today. The sheets are made
// here (the page's own example, and El camino's real sheet moved into spaces), so the file runs on the vm and in chrome.
import 'dart:convert';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:test/test.dart';

import 'support/fixtures/camino_sheet.dart';

/// Page 26's example: the house outside (four views), the living room, a close-up of a hand. The living room's view
/// is centred on (0.5, 1.3, 0) so its safe box fits (the page's own (3.5, 4.6, 0) is tested below: it does not).
Map<String, dynamic> _page26({Map<String, dynamic>? sala}) => {
  'scene': 'prueba',
  'made': 'frame2_sheet_test.dart, from page 26 section 2',
  'frame': 2,
  'rules': {'project': 'pp-engine.js project'},
  'setKey': {'params': <String, dynamic>{}, 'key': '', 'baked': <dynamic>[]},
  'spaces': {
    'casa': {
      'kind': 'set',
      'size': [240, 384],
      'origin': [-2, 60],
      's': 26,
      'views': {
        'wide': {
          'world': [0.5, 0, 1.2],
          'zoom': 1,
          'what': 'the house, the path toward you',
        },
        'puerta': {
          'world': [1.475, 0.3, 1.2],
          'zoom': 2,
          'what': 'the door at 2x, abuela in it',
        },
        'ventana': {
          'world': [-0.86, 0.3, 1],
          'zoom': 2,
          'what': 'the window at 2x',
        },
        'cuadro': {
          'world': [-0.86, 0, 2.55],
          'zoom': 2,
          'what': 'abuela and Coqui in the window, the heart over it',
        },
      },
      'spots': {
        'coqui.puerta': {
          'world': [1.4, 0.6, 0],
          'screen': [137.2, 263.2],
          'depth': 1.4,
          'scale': 1,
          'kind': 'person',
        },
      },
      'things': {
        'puerta': {
          'set': true,
          'world': [1.2, 0.2, 0, 1.75, 0.4, 1.6],
          'box': [126, 210, 20, 50],
          'what': 'the door',
        },
        'luis': 'sprite',
      },
      'front': {'how': 'depth test', 'bias': 0.3},
      'shadows': {
        'radius': {'coqui': 0.45},
        'byCharacter': {'coqui': 0.45, 'abuela': 0.35},
      },
    },
    'sala':
        sala ??
        {
          'kind': 'set',
          'size': [216, 384],
          'origin': [20, 30],
          's': 26,
          'views': {
            'wide': {
              'world': [0.5, 1.3, 0],
              'zoom': 1,
              'what': 'the room, the door to the porch',
            },
          },
          'spots': {
            'abuela.sofa': {
              'world': [3, 3.5, 0],
              'screen': [119, 285],
              'kind': 'person',
            },
          },
        },
    'mano': {
      'kind': 'close',
      'size': [216, 384],
      'views': {
        'moneda': {
          'screen': [108, 150],
          'zoom': 1,
          'what': 'the kid\'s hand, a coin in it',
        },
      },
    },
  },
  'start': 'casa.wide',
  'old_views': {
    'wide': 'casa.wide',
    'casa': 'casa.wide',
    'puerta': 'casa.puerta',
    'ventana': 'casa.ventana',
    'cuadro': 'casa.cuadro',
  },
};

Map<String, dynamic> _copy(Map<String, dynamic> m) =>
    jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

/// El camino's real sheet with its one picture moved into a space `parque` (its spots, things, front and shadows), a
/// nearer space `arco` and a close-up `mano`; its old views stay at the top level, in the old shape, mapped by
/// `old_views`.
Map<String, dynamic> _caminoFrame2() {
  final d = jsonDecode(caminoSheetJson) as Map<String, dynamic>;
  final parque = <String, dynamic>{
    'kind': 'set',
    'size': [240, 384],
    'origin': [0, 0],
    's': d['S'],
    'views': {
      'wide': {
        'world': [2.0669, 2.0669, 0],
        'zoom': 1,
        'what': 'the park',
      },
      'banco': {
        'world': [3, 2.5, 0.4],
        'zoom': 3,
        'what': 'the bench at 3x',
      },
    },
    for (final k in ['spots', 'things', 'front', 'shadows']) k: d.remove(k),
  };
  for (final k in ['S', 'origin', 'picture', 'view']) {
    d.remove(k);
  }
  return d
    ..['frame'] = 2
    ..['spaces'] = {
      'parque': parque,
      'arco': {
        'kind': 'near',
        'size': [216, 384],
        'origin': [0, -40],
        's': 52,
        'views': {
          'arco': {
            'world': [1, 1, 1],
            'zoom': 1,
            'what': 'the arch, near',
          },
        },
        'spots': {
          'coqui.arco': {
            'world': [1, 1.4, 0],
            'screen': [97, 210],
          },
        },
      },
      'mano': {
        'kind': 'close',
        'size': [216, 384],
        'views': {
          'piedra': {
            'screen': [108, 192],
            'zoom': 2,
            'what': 'a stone in his hand',
          },
        },
      },
    }
    ..['start'] = 'parque.wide'
    ..['old_views'] = {'wide': 'parque.wide'};
}

void main() {
  group('a sheet without frame: 2 reads exactly as today', () {
    test('El camino, as it is: frame 1, no spaces, nothing new', () {
      final s = Sheet.parse(caminoSheetJson);
      expect(s.frame, 1);
      expect(s.spaces, isNull);
      expect(s.frameProblems(), isEmpty);
      expect(() => s.space('parque'), throwsA(isA<SheetError>()));
    });
    test('spaces without frame: 2 are not read: kept as an unknown part', () {
      final d = _caminoFrame2()..['frame'] = 1;
      // put the old top-level parts back, as an old sheet has them
      final old = jsonDecode(caminoSheetJson) as Map<String, dynamic>;
      for (final k in [
        'S',
        'origin',
        'picture',
        'view',
        'spots',
        'things',
        'front',
        'shadows',
      ]) {
        d[k] = old[k];
      }
      final s = Sheet.fromJson(d), before = Sheet.parse(caminoSheetJson);
      expect(s.frame, 1);
      expect(s.spaces, isNull);
      expect(s.unknown.keys, containsAll(['frame', 'spaces', 'start']));
      expect(s.spots.keys, before.spots.keys);
      expect(s.pictureH, 216);
      final n = SceneSheet.fromJson(
        _copy(_page26())
          ..remove('frame')
          ..addAll({
            'S': 26,
            'origin': {'originX': 0, 'originY': 0},
            'picture': [240, 216],
            'view': [196, 216],
            'things': <String, dynamic>{},
            'spots': <String, dynamic>{},
            'views': <String, dynamic>{},
            'front': <String, dynamic>{},
            'shadows': <String, dynamic>{},
          }),
      );
      expect((n.pictureW, n.pictureH), (240, 216));
      expect(n.frame, 1);
      expect(n.spaces, isNull);
      expect(n.extras.keys, containsAll(['spaces', 'start', 'old_views']));
    });
  });

  group('SceneSheet reads a frame-2 sheet (page 26\'s example)', () {
    final s = SceneSheet.fromJson(_page26());
    test('its spaces, start and old views', () {
      expect(s.frame, 2);
      final sp = s.spaces!;
      expect(sp.spaces.keys, ['casa', 'sala', 'mano']);
      expect(sp.start, 'casa.wide');
      expect(sp.oldViews['puerta'], 'casa.puerta');
      final casa = sp.space('casa');
      expect(casa.kind, 'set');
      expect((casa.w, casa.h), (240, 384));
      expect((casa.originX, casa.originY, casa.s), (-2.0, 60.0, 26.0));
      expect(casa.views.keys, ['wide', 'puerta', 'ventana', 'cuadro']);
      expect(casa.view('puerta').zoom, 2);
      expect(casa.view('puerta').id, 'casa.puerta');
      final mano = sp.space('mano');
      expect(mano.built, isFalse);
      expect(mano.s, isNull);
      expect(mano.view('moneda').screen, [108.0, 150.0]);
      // the new parts are not extras
      expect(s.extras.keys, isNot(contains('spaces')));
      expect(s.raw['spaces'], isA<Map<String, dynamic>>());
    });
    test('the sheet as a whole is its start space', () {
      expect((s.pictureW, s.pictureH), (240, 384));
      expect((s.viewW, s.viewH), (216, 384));
      expect((s.S, s.originX, s.originY), (26.0, -2.0, 60.0));
      expect(s.spots.keys, ['coqui.puerta']);
      expect(s.things.keys, ['puerta', 'luis']);
      expect(s.front.bias, 0.3);
      expect(s.radiusOf('abuela'), 0.35);
      expect(s.views, isEmpty);
      final e = s.engine();
      expect((e.W, e.H), (240, 384));
    });
    test('each space has its own spots, things, front and shadows', () {
      final sala = s.space('sala');
      expect((sala.pictureW, sala.pictureH), (216, 384));
      expect((sala.originX, sala.originY), (20.0, 30.0));
      expect(sala.spots.keys, ['abuela.sofa']);
      expect(sala.things, isEmpty);
      // a space that gives no front or shadows has the sheet's top-level ones; this sheet gives none (they are casa's)
      expect(sala.front.bias, 0);
      expect(sala.radiusOf('coqui'), isNull);
      final top = SceneSheet.fromJson(
        _page26()
          ..['shadows'] = {
            'byCharacter': {'coqui': 0.4},
          },
      );
      expect(top.space('sala').radiusOf('coqui'), 0.4);
      expect(top.space('casa').radiusOf('coqui'), 0.45);
      // the sheet's own top-level part wins over its start space's
      expect(top.radiusOf('coqui'), 0.4);
      expect(sala.spaces, same(s.spaces));
      final mano = s.space('mano');
      expect(mano.spots, isEmpty);
      expect(() => s.space('cocina'), throwsA(isA<SheetError>()));
    });
    test('views by their names: space.view, bare in a space, old names', () {
      final sp = s.spaces!;
      expect(sp.view('casa.puerta').id, 'casa.puerta');
      expect(sp.view('wide', inSpace: 'sala').id, 'sala.wide');
      expect(sp.view('puerta').id, 'casa.puerta');
      expect(sp.view('cuadro', inSpace: 'sala').id, 'casa.cuadro');
      expect(sp.startView.id, 'casa.wide');
      expect(sp.startSpace.name, 'casa');
      for (final bad in ['casa.nada', 'nada.wide', 'nada']) {
        expect(() => sp.view(bad), throwsA(isA<SheetError>()), reason: bad);
      }
    });
    test('a view\'s centre is its world point projected by its space', () {
      final casa = s.spaces!.space('casa');
      final e = PpEngine(w: 240, h: 384, s: 26, originX: -2, originY: 60);
      for (final v in casa.views.values) {
        final p = e.project(v.world![0], v.world![1], v.world![2]);
        final c = casa.centreOf(v);
        expect(c.x, closeTo(p.sx, 1e-9));
        expect(c.y, closeTo(p.sy, 1e-9));
      }
      const f = StoryFrame(216, 324, 3);
      final w = casa.view('wide'), c = casa.centreOf(w);
      expect(
        casa.camOf(w, f),
        viewAt(c.x, c.y, 1, picW: 240, picH: 384, frameW: 216, frameH: 324),
      );
      expect(casa.camOf(casa.view('puerta'), f).sublist(2), [108, 162]);
      expect(s.spaces!.space('mano').camOf(s.spaces!.view('mano.moneda'), f), [
        0,
        0,
        216,
        324,
      ]);
    });
    test('the page\'s example passes the checker', () {
      expect(
        s.frameProblems(oldNames: ['wide', 'casa', 'puerta', 'ventana']),
        isEmpty,
      );
    });
  });

  group('the checker', () {
    List<String> problems(
      Map<String, dynamic> m, {
      Iterable<String> old = const [],
    }) => SheetSpaces.read(m)!.problems(oldNames: old);

    test('a space smaller than 216 x 384 fails', () {
      final m = _page26();
      (m['spaces']['mano'] as Map)['size'] = [216, 383];
      (m['spaces']['sala'] as Map)['size'] = [215, 384];
      final p = problems(m);
      expect(p, hasLength(2));
      expect(p[0], contains('space sala is 215 x 384'));
      expect(p[1], contains('space mano is 216 x 383'));
    });
    test('a view whose safe box is not inside its space fails', () {
      // the page's own living-room view: its safe box runs 57 rows past the floor
      final m = _page26(
        sala: {
          'kind': 'set',
          'size': [216, 384],
          'origin': [20, 30],
          's': 26,
          'views': {
            'wide': {
              'world': [3.5, 4.6, 0],
              'zoom': 1,
            },
          },
        },
      );
      final p = problems(m);
      expect(p, hasLength(1));
      expect(p.single, startsWith('view sala.wide: its safe box, 180 x 288'));
      // a close-up's point near its edge: 180 wide at zoom 1 does not fit, 60 wide at zoom 3 does
      final c = _page26();
      final moneda = (c['spaces']['mano']['views'] as Map)['moneda'] as Map;
      moneda['screen'] = [40, 150];
      expect(problems(c).single, startsWith('view mano.moneda'));
      moneda['zoom'] = 3;
      expect(problems(c), isEmpty);
      // exactly at the edge is inside
      moneda
        ..['zoom'] = 1
        ..['screen'] = [90, 144];
      expect(problems(c), isEmpty);
      moneda['screen'] = [89, 144];
      expect(problems(c), hasLength(1));
      moneda['screen'] = [126, 240];
      expect(problems(c), isEmpty);
      moneda['screen'] = [127, 241];
      expect(problems(c), hasLength(1));
    });
    test('an old view left unmapped fails', () {
      final m = _page26();
      expect(problems(m, old: ['wide', 'puerta', 'sofa']), [
        'old view "sofa" is not mapped in old_views',
      ]);
      (m['old_views'] as Map)['sofa'] = 'sala.sofa';
      (m['old_views'] as Map)['casa'] = 'wide';
      final p = problems(m, old: ['sofa']);
      expect(p, [
        'old view "sofa" is mapped to "sala.sofa", which names no view',
        'old view "casa" is mapped to "wide", which names no view',
      ]);
      // a start that names no view fails too
      m['start'] = 'casa.lejos';
      expect(problems(m).first, contains('start "casa.lejos"'));
    });
    test('check throws them as one SheetError', () {
      final m = _page26();
      (m['spaces']['mano'] as Map)['size'] = [100, 100];
      expect(
        () => SheetSpaces.read(m)!.check(),
        throwsA(
          isA<SheetError>().having(
            (e) => e.message,
            'message',
            contains('space mano'),
          ),
        ),
      );
      expect(() => SheetSpaces.read(_page26())!.check(), returnsNormally);
    });
    test('a part of another shape is refused as the sheet is read', () {
      void bad(void Function(Map<String, dynamic> m) change, String says) {
        final m = _page26();
        change(m);
        expect(
          () => SceneSheet.fromJson(m),
          throwsA(
            isA<SheetError>().having(
              (e) => e.message,
              'message',
              contains(says),
            ),
          ),
          reason: says,
        );
      }

      Map<String, dynamic> casa(Map<String, dynamic> m) =>
          m['spaces']['casa'] as Map<String, dynamic>;
      Map<String, dynamic> wide(Map<String, dynamic> m) =>
          casa(m)['views']['wide'] as Map<String, dynamic>;
      bad((m) => wide(m)['zoom'] = 4, 'zoom: 1, 2 or 3');
      bad((m) => wide(m)['zoom'] = 1.5, 'zoom: a whole number');
      bad((m) => casa(m)['kind'] = 'far', 'kind: set, near or close');
      bad((m) => casa(m)['size'] = [240.5, 384], 'size[0]: a whole number');
      bad((m) => casa(m).remove('origin'), 'casa.origin');
      bad((m) => casa(m).remove('s'), 'casa.s');
      bad((m) {
        wide(m)
          ..remove('world')
          ..['screen'] = [10, 10];
      }, 'centred on a world point');
      bad((m) {
        final v = (m['spaces']['mano']['views'] as Map)['moneda'] as Map;
        v
          ..remove('screen')
          ..['world'] = [0, 0, 0];
      }, 'centred on a screen point');
      bad((m) => casa(m)['views'] = <String, dynamic>{}, 'casa.views: no view');
      bad((m) => m.remove('spaces'), 'a frame-2 sheet has "spaces"');
      bad((m) => m['start'] = 3, 'start');
    });
  });

  group('Sheet reads a frame-2 sheet (El camino moved into spaces)', () {
    final before = Sheet.parse(caminoSheetJson);
    final s = Sheet.fromJson(_caminoFrame2());
    test('the sheet as a whole is its start space, its old views kept', () {
      expect(s.frame, 2);
      expect(s.spaces!.start, 'parque.wide');
      expect((s.pictureW, s.pictureH), (240, 384));
      expect((s.viewW, s.viewH), (216, 384));
      expect((s.originX, s.originY), (0.0, 0.0));
      expect(s.S, before.S);
      expect(s.spots.keys, before.spots.keys);
      expect(s.things.keys, before.things.keys);
      expect(s.front, before.front);
      expect(s.frontParts.keys, before.frontParts.keys);
      expect(s.shadows.keys, before.shadows.keys);
      // today's views, in the old shape, are kept: the remap and the old code still find them
      expect(s.views.keys, before.views.keys);
      expect(s.lugar.keys, before.lugar.keys);
      expect(s.unknown.keys, isNot(contains('spaces')));
      expect(s.unknown.keys, isNot(contains('frame')));
      expect(s.unknown.keys.toSet(), before.unknown.keys.toSet());
    });
    test('each space as a sheet of its own', () {
      final arco = s.space('arco');
      expect(arco.S, 52);
      expect((arco.pictureW, arco.pictureH), (216, 384));
      expect((arco.originX, arco.originY), (0.0, -40.0));
      expect(arco.spots.keys, ['coqui.arco']);
      expect(arco.things, isEmpty);
      expect(arco.views, isEmpty);
      expect(arco.lugar, isEmpty);
      // the space gives no front and no shadows, and the sheet has none of its own (they are parque's)
      expect(arco.front, isEmpty);
      expect(arco.shadows, isEmpty);
      final parque = s.space('parque');
      expect(parque.spots.keys, before.spots.keys);
      expect(parque.things.keys, before.things.keys);
      final mano = s.space('mano');
      expect(mano.spots, isEmpty);
      expect(mano.S, 26);
      expect(() => s.space('lago'), throwsA(isA<SheetError>()));
    });
    test('the checker: passes, and names an old view left unmapped', () {
      expect(s.frameProblems(), isEmpty);
      final d = _caminoFrame2()..['old_views'] = <String, dynamic>{};
      expect(Sheet.fromJson(d).frameProblems(), [
        'old view "wide" is not mapped in old_views',
      ]);
    });
  });
}
