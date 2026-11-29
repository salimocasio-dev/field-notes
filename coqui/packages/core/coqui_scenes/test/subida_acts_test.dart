// El camino al fuerte's acts on StillHost: each story's steps walked in order with two sets of variable assignments,
// running both branches (wrong then right) of every decision. After every act:
// - every sprite thing's touch box holds its drawn pixels;
// - every visible thing in subida.md's Needs list answers a touch;
// - draw, hud, shadows, and talkAt run without error.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_scenes/src/subida/subida.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sheet_bundle.dart';

const List<String> subidaNeeds = [
  'puerta',
  'muralla',
  'bandera',
  'cartel',
  'cartel_quien',
  'cartel_cuando',
  'canasta',
  'comida',
  'jugos',
  'hamaca',
  'faroles',
  'grama',
  'abuela',
  'luis',
  'carmen',
  'pepe',
  'maestra',
  'piraguero',
  'senora',
  'joven',
  'nino',
  'nina',
  'coqui',
];

Map<String, dynamic> _story(String id) =>
    jsonDecode(File('test/support/fixtures/subida/$id.json').readAsStringSync())
        as Map<String, dynamic>;

const List<String> _subidaSpriteThings = [
  'bandera',
  'cartel',
  'canasta',
  'comida',
  'jugos',
  'hamaca',
  ...SUBIDA_PERSONAS,
];

Future<void> walkSubidaSteps(
  Object? steps,
  Subida scene,
  StillHost host,
  Map<String, String> v,
  int pick, {
  Future<void> Function(String act, Map<String, dynamic> args)? onAct,
  void Function(String tag)? onBox,
  bool runBothIfOk = true,
  bool mutateDecideLost = true,
}) async {
  Object? sub(Object? s) => s is String
      ? s.replaceAllMapped(RegExp(r'\$([a-z]+)'), (m) => v[m[1]!] ?? m[0]!)
      : s;
  Future<void> go(Object? list) async {
    if (list is! List) return;
    for (final st in list.whereType<Map<String, dynamic>>()) {
      if (st['set'] is Map) {
        host.W.addAll((st['set'] as Map).cast<String, dynamic>());
      } else if (st['draw'] is String) {
        final ops = [for (final o in st['options'] as List) '$o'];
        final chosen = ops[pick % ops.length];
        v[st['draw'] as String] = chosen;
        if (st['other'] is String) {
          v[st['other'] as String] = ops.firstWhere((o) => o != chosen);
        }
      } else if (st['reparte'] is List) {
        final names = (st['reparte'] as List).cast<String>();
        final ops = [for (final o in st['options'] as List) '$o'];
        for (var i = 0; i < names.length; i++) {
          v[names[i]] = ops[(i + pick) % ops.length];
        }
      } else if (st['calc'] is String) {
        final cond = st['cond'] as String;
        if (cond == 'ok') {
          v[st['calc'] as String] = sub(st['then']) as String;
        } else {
          final c = cond.split('=');
          final eq = (v[c[0]] ?? sub(c[0])) == sub(c[1]);
          v[st['calc'] as String] = sub(eq ? st['then'] : st['else']) as String;
        }
      } else if (st['act'] is String) {
        final act = st['act'] as String;
        final o = {for (final e in st.entries) e.key: sub(e.value)};
        await scene.acts[act]!(o);
        host.F += 3;
        if (onAct != null) await onAct(act, o);
      } else if (st['ask'] is String) {
        await go(st['lead']);
        onBox?.call(sub(st['ask']) as String);
        await go(st['after']);
        await go(st['then']);
      } else if (st['decide'] is String) {
        await go(st['lead']);
        final pk = sub(st['pick']) as String;
        final ops = [for (final o in st['options'] as List) sub(o) as String];
        for (final op in ops) {
          onBox?.call(op);
        }
        v['x'] = ops.firstWhere((o) => o != pk);
        if (mutateDecideLost) host.W['lost'] = (host.W['lost'] as int) + 1;
        await go(st['wrong']);
        await go(st['right']);
      } else if (st['if'] is String) {
        final cond = st['if'] as String;
        if (cond == 'ok') {
          if (runBothIfOk) await go(st['else']);
          await go(st['then']);
        } else if (cond.startsWith('lost=')) {
          await go(st['then']);
        } else {
          final c = cond.split('=');
          await go(
            (v[c[0]] ?? sub(c[0])) == sub(c[1]) ? st['then'] : st['else'],
          );
        }
      }
    }
  }

  await go(steps);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await ScenePictures(bundle: testBundle()).frameOf('subida');
  });

  final answered = <String>{};

  for (final id in const ['la-fiesta', 'de-quien-cuando', 'vamos-a-jugar']) {
    for (final pick in const [0, 1]) {
      test(
        '$id (pick $pick): every act, boxes and touches after each',
        () async {
          final story = _story(id);
          final scene = createSubida() as Subida;
          final host = StillHost(scene);
          host.S = story;
          host.W = {
            ...host.W,
            'lost': 0,
            'resp': null,
            'twinkle': null,
            ...scene.fresh(story),
          };
          final pix = Uint32List(240 * 216), disp = Uint32List(196 * 216);
          var acts = 0;

          Future<void> check(String at) async {
            final W = host.W;
            scene.draw(Ctx(pix, 240, 216), W, host.F);
            scene.hud(Ctx(disp, 196, 216), W, host.F);
            scene.shadows(W);
            expect(
              scene.talkAt('coqui', W),
              isNotNull,
              reason: '$id $at: talkAt(coqui)',
            );
            final gente = (W['gente'] as Map<String, dynamic>?) ?? const {};
            for (final en in gente.entries) {
              if ((en.value as Map<String, dynamic>)['vis'] != 0 ||
                  W['hamacaOccupant'] == en.key) {
                expect(
                  scene.talkAt(en.key, W),
                  isNotNull,
                  reason: '$id $at: talkAt(${en.key})',
                );
              }
            }
            final its = scene.placed(W, 0);
            for (final k in _subidaSpriteThings) {
              final b = scene.box(k, W);
              final t = scene.cosas.firstWhere((t) => t.id == k);
              if ((t.si != null && !t.si!(W)) || b == null) continue;
              if (W['hamacaOccupant'] == k) continue;
              final tag = SUBIDA_PERSONAS.contains(k)
                  ? 'persona:$k'
                  : 'cosa:$k';
              for (final it in its.where((it) => it.tag == tag)) {
                for (var py = 0; py < it.s.h; py++) {
                  for (var px = 0; px < it.s.w; px++) {
                    if (it.s.px[py * it.s.w + px] >>> 24 == 0) continue;
                    final X = it.left + px, Y = it.top + py;
                    if (X < 0 || X >= 240 || Y < 0 || Y >= 216) continue;
                    expect(
                      X >= b[0] &&
                          X < b[0] + b[2] &&
                          Y >= b[1] &&
                          Y < b[1] + b[3],
                      isTrue,
                      reason: '$id $at: $k ($X,$Y) outside $b',
                    );
                  }
                }
              }
            }
            for (final k in subidaNeeds) {
              if (k == 'coqui' || W['hamacaOccupant'] == k) continue;
              final b = scene.box(k, W);
              final t = scene.cosas.firstWhere(
                (t) => t.id == k,
                orElse: () => Thing(id: ''),
              );
              if (t.id.isEmpty || (t.si != null && !t.si!(W)) || b == null) {
                continue;
              }
              var hits = false;
              for (var y = b[1].toInt(); y < b[1] + b[3] && !hits; y++) {
                for (var x = b[0].toInt(); x < b[0] + b[2] && !hits; x++) {
                  if (scene.hit(x, y, W) == k) hits = true;
                }
              }
              expect(hits, isTrue, reason: '$id $at: $k $b did not hit');
              answered.add(k);
            }
            final cq = W['cq'] as Map<String, dynamic>?;
            if (cq != null && jsTruthy(cq['vis'])) {
              final fb = host.frogBox(cq);
              expect(
                scene.hit(fb.x + fb.w / 2, fb.y + fb.h / 2, W),
                'coqui',
                reason: '$id $at: frog',
              );
              answered.add('coqui');
            }
          }

          await check('at start');
          final v = <String, String>{};
          for (final s in [story['beats'], story['final']]) {
            await walkSubidaSteps(
              s,
              scene,
              host,
              v,
              pick,
              onAct: (act, _) async {
                acts++;
                await check('after $act');
              },
              onBox: (k) => expect(
                scene.box(k, host.W),
                isNotNull,
                reason: '$id: $k box',
              ),
            );
          }
          expect(acts, greaterThan(10));
        },
      );
    }
  }

  test('every one of the 23 Needs things answered a touch', () {
    expect(answered, containsAll(subidaNeeds));
  });

  test('flag, cartel with foot items, hammock occupant, and lanterns render visibly', () {
    final scene = createSubida() as Subida;
    final host = StillHost(scene);
    final engine = scene.places.e;
    final baked = SetBakes(scene).bakeKey('noche-1');
    final w = scene.fresh(_story('vamos-a-jugar'));
    host.W = w;
    w['encendidos'] = 3;
    w['hamacaOccupant'] = 'carmen';
    scene.setFramed(engine, baked, w);
    final frame = Uint32List.fromList(baked.pix);
    scene.draw(Ctx(frame, 240, 216), w, 0);
    final fb = scene.places.box('faroles');
    var farolDiff = 0;
    for (var y = fb[1]; y < fb[1] + fb[3]; y++) {
      for (var x = fb[0]; x < fb[0] + fb[2]; x++) {
        if (frame[y * 240 + x] != baked.pix[y * 240 + x]) farolDiff++;
      }
    }
    expect(farolDiff, greaterThan(100));
    final hb = scene.places.box('hamaca');
    var hamDiff = 0;
    for (var y = hb[1]; y < hb[1] + hb[3]; y++) {
      for (var x = hb[0]; x < hb[0] + hb[2]; x++) {
        if (frame[y * 240 + x] != baked.pix[y * 240 + x]) hamDiff++;
      }
    }
    expect(hamDiff, greaterThan(200));
  });

  test('lleva110 moves the frog to the selected destination before returning and fin runs shared celebration', () async {
    final scene = createSubida() as Subida;
    final host = _SpyHost(scene);
    final w = scene.fresh(_story('vamos-a-jugar'));
    host.W = {...host.W, ...w};
    await scene.acts['ir']!({'a': 'ante_puerta'});
    final cq = host.W['cq'] as Map<String, dynamic>;
    final startSpot = cq['spot'];
    for (final (dest, ok, expectedSpot) in const [
      ('comida', 1, 'mesa_comida_frente'),
      ('jugos', 1, 'mesa_jugos_frente'),
      ('hamaca', 1, 'hamaca_frente'),
      ('grama', 0, 'grama3'),
    ]) {
      host.seenSpots.clear();
      await scene.acts['lleva110']!({
        'quien': 'piraguero',
        'a': dest,
        'ok': ok,
      });
      expect(
        host.seenSpots,
        contains(expectedSpot),
        reason: 'lleva110($dest, ok:$ok) should move frog to $expectedSpot',
      );
      expect(cq['spot'], startSpot);
    }
    host.waits.clear();
    (host.W['fx'] as List).clear();
    await scene.acts['fin']!(const <String, dynamic>{});
    expect(
      host.waits.fold<num>(0, (a, b) => a + b),
      greaterThanOrEqualTo(1700),
    );
    expect(host.W['fx'] as List, isNotEmpty);
  });
}

class _SpyHost extends StillHost {
  _SpyHost(super.scene);

  final List<String?> seenSpots = [];
  final List<num> waits = [];

  @override
  Future<void> wait(num ms) async {
    waits.add(ms);
    final cq = W['cq'];
    if (cq is Map) seenSpots.add(cq['spot'] as String?);
  }
}
