// El camino al fuerte's rules (subida-sheet.json's rules and checks, and page 13's "The sheet's rules hold in the
// scene"), checked on the real scene's frame at every act's end and at the story's end:
// - frog-seen: when cq.vis is truthy, a `coqui` item exists with 0 px hidden by the live set (drawLeaves(0)),
//   outside [22, 218) x [0, 216), or under a nearer sprite;
// - spots-in-view: every visible person, frog, and interactive cosa:* sprite lies inside [22, 218) x [0, 216);
// - heads-clear: Carmen by the tree (`arbol` in 108, top 14 drawn rows) and the occupied hammock sprite
//   (`cosa:hamaca` when `hamacaOccupant != null` in 110, which embeds the occupant's head per `subida-sheet.json`)
//   are whole in view with 0 hid, 0 cov, 0 out;
// - hooks-flag: `cosa:bandera` and any visible `cosa:gancho_*` in 108 have 0 hid (live depth t = 0), 0 cov, 0 out;
// - cartel-clear: in 109, `cosa:cartel` has 0 hid (live depth t = 0), 0 cov, 0 out, and no frog/person px covers
//   `cartel_quien` or `cartel_cuando` boxes;
// - faroles-clear: in 110, `cosa:faroles1..3` have 0 hid, 0 cov, 0 out;
// - mesa-clear: in 110, `cosa:comida` and `cosa:jugos` have 0 hid, 0 cov, 0 out;
// - frog-muro: when frog is at `muro_coqui`, 0 hid, 0 cov, 0 out;
// - mesa-waist: in 110, anyone at `mesa_comida` or `mesa_jugos` shows from the waist up (top 36 rows of the sprite,
//   above waist row `sy - 17`) with 0 hid by the set and 0 cov by people (table items `comida`/`jugos` allowed);
// - sprites-apart: no two visible characters overlap sideways (`24 px` across people, `28 px` with frog) unless feet
//   are `12 px` or more apart vertically.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/coqui_scenes.dart';

const List<String> _subidaPersonas = [
  'abuela',
  'abuelo',
  'luis',
  'carmen',
  'pepe',
  'maestra',
  'piraguero',
  'senora',
  'joven',
  'nino',
  'nina',
];

const Set<String> _inViewTags = {
  'coqui',
  'cosa:bandera',
  'cosa:gancho_muralla',
  'cosa:gancho_puerta',
  'cosa:gancho_bandera',
  'cosa:canasta',
  'cosa:cartel',
  'cosa:comida',
  'cosa:jugos',
  'cosa:hamaca',
  'cosa:bola',
  'cosa:faroles1',
  'cosa:faroles2',
  'cosa:faroles3',
  'persona:abuela',
  'persona:abuelo',
  'persona:luis',
  'persona:carmen',
  'persona:pepe',
  'persona:maestra',
  'persona:piraguero',
  'persona:senora',
  'persona:joven',
  'persona:nino',
  'persona:nina',
};

/// What went against a rule: when, which rule, the details.
typedef SubidaBreach = ({String at, String rule, String what});

final double _t30 = math.tan(math.pi / 6);

/// Watches a real El camino al fuerte while a story plays: [wrap] its acts, then read [breaches] and [checked].
class SubidaRules {
  SubidaRules(this.scene) : _m = scene {
    if (scene.id != 'subida') {
      throw StateError('SubidaRules expects scene "subida", got "${scene.id}"');
    }
  }

  final SetScene scene;
  final dynamic _m;

  static final Map<String, Float32List> _zb = {};
  static final Map<String, SetBakes> _bakes = {};

  /// Live depth after `drawLeaves(0)` (subida-sheet.json `front.how`: `window.DEPTH.live()`).
  Float32List _zbOf(String key) => _zb['${scene.id}:$key'] ??= () {
    final bakes = _bakes[scene.id] ??= SetBakes(scene);
    final baked = bakes.bakeKey(key);
    baked.restoreInto(bakes.engine);
    bakes.engine.drawLeaves(0);
    return Float32List.fromList(bakes.engine.zb);
  }();

  final List<SubidaBreach> breaches = [];
  int checked = 0;

  void wrap() {
    final acts = scene.acts;
    for (final k in acts.keys.toList()) {
      final f = acts[k]!;
      acts[k] = (o) async {
        await f(o);
        if (!jsTruthy(o['suelto'])) check('after ${o['act'] ?? k}');
      };
    }
  }

  static final Expando<List<int>> _inkCache = Expando<List<int>>();

  static List<int>? _inkOf(Sprite s) {
    final had = _inkCache[s];
    if (had != null) return had.isEmpty ? null : had;
    var x0 = s.w, y0 = s.h, x1 = -1, y1 = -1;
    for (var y = 0; y < s.h; y++) {
      for (var x = 0; x < s.w; x++) {
        if (s.px[y * s.w + x] >>> 24 == 0) continue;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
    final res = x1 < 0 ? const <int>[] : [x0, y0, x1, y1];
    _inkCache[s] = res;
    return res.isEmpty ? null : res;
  }

  double? _cachedS;
  double? _cachedBias;
  int? _cachedX0;

  static final Expando<int> _spriteIds = Expando<int>();
  static int _nextSpriteId = 1;
  static int _spriteId(Sprite s) => _spriteIds[s] ??= _nextSpriteId++;

  static const int _maxCacheEntries = 4096;
  static final Map<String, List<({String rule, String what})>> _frameCache = {};

  void check(String at) {
    final w = scene.host.W;
    checked++;
    final rawStory = w['story'];
    if (rawStory is! num) {
      breaches.add((
        at: at,
        rule: 'scene-state',
        what: 'missing story ($rawStory) in W',
      ));
      return;
    }
    final story = rawStory.toInt();
    final key = scene.setKey(w);
    final S = _cachedS ??= scene.projection.S;
    final bias = _cachedBias ??= _m.places.bias as double;
    final x0 = _cachedX0 ??= ((_m.places.view('wide') as List)[0] as num)
        .toInt();
    final x1 = x0 + 196;

    final list = (_m.placed(w, 0) as List);
    final gente = (w['gente'] as Map?) ?? const {};
    final cq = (w['cq'] as Map?)?.cast<String, dynamic>();
    final cqVis = cq != null && jsTruthy(cq['vis']);
    final cqSpot = (cq?['spot'] as String?) ?? '';

    final keyBuf = StringBuffer()
      ..write(key)
      ..write('|')
      ..write(story)
      ..write('|')
      ..write(w['hamacaOccupant'] ?? '')
      ..write('|')
      ..write(cqVis ? '$cqSpot:${cq['x']},${cq['y']},${cq['dy']}' : '0');
    for (final k in _subidaPersonas) {
      final p = gente[k] as Map?;
      if (p == null) continue;
      keyBuf
        ..write('|')
        ..write(k)
        ..write('=')
        ..write(p['vis'])
        ..write(':')
        ..write(p['spot'])
        ..write(':')
        ..write(p['pose'])
        ..write(':')
        ..write(p['x'])
        ..write(',')
        ..write(p['y'])
        ..write(',')
        ..write(p['z']);
    }
    for (final dynamic it in list) {
      keyBuf
        ..write(';')
        ..write(it.tag ?? '')
        ..write('@')
        ..write(_spriteId(it.s as Sprite))
        ..write(',')
        ..write(it.left)
        ..write(',')
        ..write(it.top)
        ..write(',')
        ..write(it.sy)
        ..write(',')
        ..write((it.d as double).toStringAsFixed(4))
        ..write(',')
        ..write((it.overlay as bool) ? '1' : '0');
    }
    final cacheKey = keyBuf.toString();
    final cached = _frameCache[cacheKey];
    if (cached != null) {
      for (final b in cached) {
        breaches.add((at: at, rule: b.rule, what: b.what));
      }
      return;
    }

    final frameBreaches = <({String rule, String what})>[];
    void fail(String rule, String what) =>
        frameBreaches.add((rule: rule, what: what));

    final zb = _zbOf(key);
    const w0 = 240, h0 = 216;
    final topZ = Float32List(w0 * h0)..fillRange(0, w0 * h0, -1e9);
    final topIdx = Int32List(w0 * h0)..fillRange(0, w0 * h0, -1);

    for (var idx = 0; idx < list.length; idx++) {
      final dynamic it = list[idx];
      final sp = it.s as Sprite;
      final left = it.left as int, top = it.top as int;
      final sy = it.sy as num;
      final d = it.d as double;
      final overlay = it.overlay as bool;
      for (var py = 0; py < sp.h; py++) {
        final Y = top + py;
        if (Y < 0 || Y >= h0) continue;
        final plane = overlay ? d : d + (sy - (Y + .5)) * _t30 / S;
        final row = Y * w0, srow = py * sp.w;
        for (var px = 0; px < sp.w; px++) {
          if (sp.px[srow + px] >>> 24 == 0) continue;
          final X = left + px;
          if (X < 0 || X >= w0) continue;
          final i = row + X;
          if (!overlay && zb[i] > plane + bias) continue;
          if (topZ[i] <= plane + .001) {
            topZ[i] = plane;
            topIdx[i] = idx;
          }
        }
      }
    }

    ({int hid, int cov, int out, String by, int count}) covOf(
      int idx, {
      int? maxRowsFromTop,
      bool Function(String? tag)? ignore,
    }) {
      final dynamic it = list[idx];
      final sp = it.s as Sprite;
      final left = it.left as int, top = it.top as int;
      final sy = it.sy as num;
      final d = it.d as double;
      final overlay = it.overlay as bool;
      final ink = _inkOf(sp);
      if (ink == null) return (hid: 0, cov: 0, out: 0, by: '', count: 0);
      final pyEnd = maxRowsFromTop == null
          ? sp.h
          : math.min(sp.h, ink[1] + maxRowsFromTop);
      var hid = 0, cov = 0, out = 0, count = 0;
      final by = <String, int>{};
      for (var py = ink[1]; py < pyEnd; py++) {
        final Y = top + py;
        final plane = overlay ? d : d + (sy - (Y + .5)) * _t30 / S;
        for (var px = ink[0]; px <= ink[2]; px++) {
          if (sp.px[py * sp.w + px] >>> 24 == 0) continue;
          final X = left + px;
          count++;
          if (X < x0 || X >= x1 || Y < 0 || Y >= h0) {
            out++;
            continue;
          }
          final i = Y * w0 + X;
          if (!overlay && zb[i] > plane + bias) {
            hid++;
          } else if (topIdx[i] != idx) {
            final wIdx = topIdx[i];
            final wt = wIdx >= 0 ? list[wIdx].tag as String? : null;
            if (ignore != null && ignore(wt)) continue;
            cov++;
            by['$wt'] = (by['$wt'] ?? 0) + 1;
          }
        }
      }
      return (hid: hid, cov: cov, out: out, by: '$by', count: count);
    }

    // 1. frog-seen (and frog-muro when at muro_coqui)
    if (cqVis) {
      final fIdx = list.indexWhere((it) => it.tag == 'coqui');
      if (fIdx < 0) {
        fail('frog-seen', 'cq.vis is truthy but no coqui item placed');
      } else {
        final r = covOf(fIdx, ignore: (t) => t == 'fx:frog_farol');
        if (r.hid > 0 || r.cov > 0 || r.out > 0) {
          final rule = cqSpot == 'muro_coqui' ? 'frog-muro' : 'frog-seen';
          fail(
            rule,
            'coqui at $cqSpot: hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
          );
        }
      }
    }

    // 2. spots-in-view
    for (var idx = 0; idx < list.length; idx++) {
      final dynamic it = list[idx];
      final tag = it.tag as String?;
      if (tag == null || !_inViewTags.contains(tag)) continue;
      final ink = _inkOf(it.s as Sprite);
      if (ink == null) continue;
      final l = (it.left as int) + ink[0], r = (it.left as int) + ink[2];
      final t = (it.top as int) + ink[1], b = (it.top as int) + ink[3];
      if (l < x0 || r >= x1 || t < 0 || b >= h0) {
        fail(
          'spots-in-view',
          '$tag [$l..$r, $t..$b] outside [$x0..${x1 - 1}, 0..215]',
        );
      }
    }

    // 3. heads-clear (Carmen at arbol in 108; hammock occupant in 110)
    if (story == 108) {
      final cp = gente['carmen'] as Map?;
      if (cp != null && jsTruthy(cp['vis']) && cp['spot'] == 'arbol') {
        final idx = list.indexWhere((it) => it.tag == 'persona:carmen');
        if (idx >= 0) {
          final r = covOf(idx, maxRowsFromTop: 14);
          if (r.hid > 0 || r.cov > 0 || r.out > 0) {
            fail(
              'heads-clear',
              'carmen at arbol head hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
            );
          }
        }
      }
    }
    if (story == 110 && w['hamacaOccupant'] != null) {
      final idx = list.indexWhere((it) => it.tag == 'cosa:hamaca');
      if (idx >= 0) {
        final r = covOf(idx);
        if (r.hid > 0 || r.cov > 0 || r.out > 0) {
          fail(
            'heads-clear',
            'hamaca (${w['hamacaOccupant']}) hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
          );
        }
      }
    }

    // 4. hooks-flag (story 108: bandera and visible hook lanterns against live depth t = 0)
    if (story == 108) {
      for (final tag in const [
        'cosa:bandera',
        'cosa:gancho_muralla',
        'cosa:gancho_puerta',
        'cosa:gancho_bandera',
      ]) {
        final idx = list.indexWhere((it) => it.tag == tag);
        if (idx < 0) continue;
        final r = covOf(idx, ignore: (t) => t == 'fx:hook_shine');
        if (r.hid > 0 || r.cov > 0 || r.out > 0) {
          fail(
            'hooks-flag',
            '$tag hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
          );
        }
      }
    }

    // 5. cartel-clear (story 109)
    if (story == 109 && jsTruthy(w['cartelVis'])) {
      final cIdx = list.indexWhere((it) => it.tag == 'cosa:cartel');
      if (cIdx < 0) {
        fail('cartel-clear', 'missing cosa:cartel in story 109');
      } else {
        final r = covOf(cIdx);
        if (r.hid > 0 || r.cov > 0 || r.out > 0) {
          fail(
            'cartel-clear',
            'cartel hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
          );
        }
      }
      for (final boxId in const ['cartel_quien', 'cartel_cuando']) {
        final b = (_m.places.box(boxId) as List).cast<int>();
        var cov = 0;
        for (var y = math.max(0, b[1]); y < math.min(h0, b[1] + b[3]); y++) {
          for (var x = math.max(x0, b[0]); x < math.min(x1, b[0] + b[2]); x++) {
            final wIdx = topIdx[y * w0 + x];
            if (wIdx >= 0) {
              final wt = list[wIdx].tag as String?;
              if (wt != null && (wt == 'coqui' || wt.startsWith('persona:'))) {
                cov++;
              }
            }
          }
        }
        if (cov > 0) {
          fail('cartel-clear', '$boxId covered by $cov character px');
        }
      }
    }

    // 6. faroles-clear & 7. mesa-clear & 8. mesa-waist (story 110)
    if (story == 110) {
      for (final tag in const [
        'cosa:faroles1',
        'cosa:faroles2',
        'cosa:faroles3',
      ]) {
        final idx = list.indexWhere((it) => it.tag == tag);
        if (idx < 0) {
          fail('faroles-clear', 'missing $tag in story 110');
        } else {
          final r = covOf(idx);
          if (r.hid > 0 || r.cov > 0 || r.out > 0) {
            fail(
              'faroles-clear',
              '$tag hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
            );
          }
        }
      }

      for (final tag in const ['cosa:comida', 'cosa:jugos']) {
        final idx = list.indexWhere((it) => it.tag == tag);
        if (idx < 0) {
          fail('mesa-clear', 'missing $tag in story 110');
        } else {
          final r = covOf(idx);
          if (r.hid > 0 || r.cov > 0 || r.out > 0) {
            fail(
              'mesa-clear',
              '$tag hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
            );
          }
        }
      }

      for (final k in _subidaPersonas) {
        final p = gente[k] as Map?;
        if (p == null || !jsTruthy(p['vis'])) continue;
        final sp = p['spot'] as String?;
        if (sp != 'mesa_comida' && sp != 'mesa_jugos') continue;
        final idx = list.indexWhere((it) => it.tag == 'persona:$k');
        if (idx < 0) continue;
        // Waist is 36 drawn rows down from head top (subida-sheet.json mesa-waist: canvas row 38).
        final r = covOf(
          idx,
          maxRowsFromTop: 36,
          ignore: (t) => t == 'cosa:comida' || t == 'cosa:jugos',
        );
        if (r.hid > 0 || r.cov > 0 || r.out > 0) {
          fail(
            'mesa-waist',
            '$k at $sp waist-up hid=${r.hid} cov=${r.cov} (${r.by}) out=${r.out}',
          );
        }
      }
    }

    // 9. sprites-apart
    final chars = <({String id, int sx, int sy, bool frog})>[];
    for (var idx = 0; idx < list.length; idx++) {
      final dynamic it = list[idx];
      final tag = it.tag as String?;
      if (tag == null) continue;
      if (tag == 'coqui') {
        final b = scene.host.frogBox(cq!);
        chars.add((
          id: 'coqui',
          sx: (b.x + b.w / 2).round(),
          sy: (b.y + b.h).round(),
          frog: true,
        ));
      } else if (tag.startsWith('persona:')) {
        final who = tag.substring(8);
        final ax = _m.anchorX(who) as int;
        chars.add((
          id: who,
          sx: (it.left as int) + ax,
          sy: (it.sy as num).round(),
          frog: false,
        ));
      }
    }
    for (var i = 0; i < chars.length; i++) {
      for (var j = i + 1; j < chars.length; j++) {
        final a = chars[i], b = chars[j];
        final across = (a.sx - b.sx).abs();
        final down = (a.sy - b.sy).abs();
        final need = (a.frog || b.frog) ? 28 : 24;
        if (across < need && down < 12) {
          fail(
            'sprites-apart',
            '${a.id} (${a.sx},${a.sy}) vs ${b.id} (${b.sx},${b.sy}): across=$across < $need, down=$down < 12',
          );
        }
      }
    }

    if (_frameCache.length < _maxCacheEntries) {
      _frameCache[cacheKey] = List.unmodifiable(frameBreaches);
    }
    for (final b in frameBreaches) {
      breaches.add((at: at, rule: b.rule, what: b.what));
    }
  }
}
