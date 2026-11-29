// El camino al fuerte (place 10, El fuerte, scene 1: `subida`; stories 108 to 110): a NEW scene, written from its
// script's "Needs" list (historia/notas/guiones/subida.md) on its set (subida_set.dart) and its sheet
// (subida-sheet.json, read by SceneSheet). Every act is in subida_acts.dart; where the sheet leaves a detail open
// or two sprites would collide, the code keeps the story playing clearly and marks it `OPEN:`.
//
// Drawing rules (the sheet's `front` & `rules`):
// - The set's tree leaves sway: `setFramed` captures the live `engine.zb` (after `drawLeaves`), so tree leaves
//   hide sprites behind them accurately.
// - Every sprite pixel is hidden where `setZ[i] > plane + bias`, with `plane = d + (sy - (Y + 0.5)) * tan(30) / S`.
// - Between two sprites the nearer pixel wins (`lz[i] > plane + 0.001` skips; ties go to the later item).
// - Anchors: `mkPersona` (`PX = 24, inkBottom`), `mkAbuela` (`30, inkBottom`), `coqui` (`16, 25`), bottom-middle
//   (`canasta`, `comida`, `jugos`, `bola`), top-middle (`farol`, `cartel`), left-middle (`bandera`: `0, 5`),
//   centre (`hamaca`: `25, 6`).
// ignore_for_file: non_constant_identifier_names, constant_identifier_names

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/scene_set.dart';
import 'package:coqui_scenes/src/sheet_cache.dart';
import 'package:coqui_scenes/src/subida/subida_places.dart';
import 'package:coqui_scenes/src/subida/subida_set.dart';
import 'package:coqui_scenes/src/subida/subida_sprites.dart';

part 'subida_acts.dart';

/// The scene "El camino al fuerte", made from its sheet (read first: `loadScene`).
Scene createSubida() => Subida(sceneSheetOf('subida'));

int _round(num v) => (v + 0.5).floor();

int _n(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

/// One sprite placed on the 240 × 216 picture.
class SubidaItem {
  SubidaItem(
    this.s,
    this.left,
    this.top,
    this.sy,
    this.d, {
    this.tag,
    this.overlay = false,
  });

  final Sprite s;
  final int left, top;
  final num sy;
  final double d;
  final String? tag;
  final bool overlay;
}

/// Every cast key in El camino al fuerte.
const List<String> SUBIDA_PERSONAS = [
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

const Set<String> _childKeys = {'luis', 'carmen', 'nino', 'nina'};

/// Touchable things in `subida.md` Needs (`coqui` is handled directly in [hit]).
const List<String> SUBIDA_COSAS = [
  'puerta',
  'muralla',
  'bandera',
  'cartel_quien',
  'cartel_cuando',
  'cartel',
  'canasta',
  'comida',
  'jugos',
  'hamaca',
  'faroles',
  'grama',
  ...SUBIDA_PERSONAS,
];

/// El camino al fuerte scene (place 10, El fuerte, scene 1, order 74).
class Subida extends Escena implements SetScene, SetOverSprites {
  static const int abuelaAnchorX = 30;
  int anchorX(String who) => who == 'abuela' ? abuelaAnchorX : PX;

  Subida(this.ss) : sheet = ss.legacy() {
    places = SubidaPlaces(ss);
    _p = places;
    CAM = {'wide': _p.view('wide')};
    LUGAR = {
      for (final en in ss.spots.entries)
        if (en.value.world != null) en.key: _frogAt(_p.at(en.key)),
    };
    cosas = _things();
  }

  /// The new scene's sheet (SceneSheet).
  final SceneSheet ss;

  @override
  final Sheet sheet;

  /// The scene's typed places.
  late final SubidaPlaces places;
  late final SubidaPlaces _p;

  @override
  String get id => 'subida';

  String get setId => 'subida';

  @override
  late final Map<String, List<num>> CAM;

  @override
  Map<String, List<num>> get lugar => LUGAR;
  late final Map<String, List<num>> LUGAR;

  @override
  late final List<Thing> cosas;

  @override
  PpEngine newEngine({bool still = false}) => subidaEngine(still: still);

  @override
  PpEngine get projection => _p.e;

  PpEngine setEngine() => subidaEngine();

  @override
  bool get frogShadow => false;

  Map<String, dynamic> get W => host.W;
  int get F => host.F;
  int get TICK => host.TICK;
  Future<void> wait(num ms) => host.wait(ms);

  @override
  String setKey(Map<String, dynamic> W) {
    final h = W['hora'];
    final hora = h == 'ocaso' || h == 'noche' ? h as String : 'tarde';
    final fiesta = jsTruthy(W['fiesta']) ? 1 : 0;
    return '$hora-$fiesta';
  }

  @override
  void buildSet(PpEngine e, PpBuild b, Map<String, dynamic> W) =>
      buildSetFor(e, b, setKey(W));

  final Map<PpEngine, SubidaSet> _sets = {};

  @override
  void buildSetFor(PpEngine e, PpBuild b, String key) =>
      _setFor(e, b).buildSet(SubidaState.fromKey(key));

  SubidaSet _setFor(PpEngine e, PpBuild b) =>
      _sets.putIfAbsent(e, () => SubidaSet(e, b));

  List<num> view(Map<String, dynamic> W) => _p.view('wide');

  @override
  List<num> remap(List<num> xy) => xy;

  @override
  Future<void> stake(int lost, int max, String en) async {}

  @override
  Map<String, Act> get ownActs => _buildOwnActs();

  @override
  List<ShadowCast> shadows(Map<String, dynamic> W) {
    final out = <ShadowCast>[];
    final gente = (W['gente'] as Map<String, dynamic>?) ?? const {};
    for (final en in gente.entries) {
      final p = en.value as Map<String, dynamic>;
      if (!jsTruthy(p['vis'])) continue;
      final spot = p['spot'] as String?;
      if (spot != null && _p.noShadow(spot)) continue;
      if (((p['z'] as num?) ?? 0) > 0.001) continue;
      final r = _p.radius(en.key, isChild: _childKeys.contains(en.key));
      if (r == null) continue;
      out.add((
        x: (p['x'] as num).toDouble(),
        y: (p['y'] as num).toDouble(),
        z: 0.0,
        r: r,
      ));
    }
    final q = W['cq'] as Map<String, dynamic>?;
    if (q != null && jsTruthy(q['vis'])) {
      final qs = q['s'];
      final qspot = q['spot'] as String?;
      final onFloor =
          qspot != null &&
          !_p.noShadow(qspot) &&
          ((q['z'] as num?) ?? 0) <= 0.001;
      if (qs is num && onFloor) {
        final at = _frogPoint(q);
        final r = _p.radius('coqui');
        if (r != null) out.add((x: at.x, y: at.y, z: 0.0, r: r));
      }
    }
    return out;
  }

  @override
  Map<String, dynamic> fresh([Map<String, dynamic>? story]) {
    final gente = <String, dynamic>{
      for (final who in SUBIDA_PERSONAS)
        who: {
          'vis': 0,
          'x': 0.0,
          'y': 0.0,
          'z': 0.0,
          'spot': null,
          'pose': 'idle',
          'dx': 0,
          'dy': 0,
        },
    };
    final storyId = story?['id'] as String? ?? '';
    final storyNum = switch (storyId) {
      'la-fiesta' => 108,
      'de-quien-cuando' => 109,
      'vamos-a-jugar' => 110,
      _ => _storyNumFromBeats(story),
    };
    final hora = storyNum == 110 ? 'noche' : 'tarde';
    final fiesta = storyNum == 110 ? 1 : 0;
    final startSpot = switch (storyNum) {
      109 => 'piedra',
      110 => 'junto_puerta',
      _ => 'ante_puerta',
    };
    if (storyNum == 109) {
      final atL = _p.at('luis_cartel');
      gente['luis'] = {
        'vis': 1,
        'x': atL.x,
        'y': atL.y,
        'z': atL.z,
        'spot': 'luis_cartel',
        'pose': 'idle',
        'dx': 0,
        'dy': 0,
      };
    }
    final sat = storyNum == 110 ? _p.atUv(-1.25, 1.5, 0.0) : _p.at(startSpot);
    final sq = _frogAt(sat);
    return {
      'story': storyNum,
      'hora': hora,
      'fiesta': fiesta,
      'gente': gente,
      'cq': <String, dynamic>{
        'vis': 1,
        's': 1,
        'dx': 0,
        'dy': 0,
        'al': 1,
        'x': sq[0],
        'y': sq[1],
        'z': sat.z,
        'spot': storyNum == 110 ? 'junto_puerta_clear' : startSpot,
        'bub': null,
      },
      // Story 108
      'flagWave': 0,
      'canastaLanterns': storyNum == 108 ? 3 : 0,
      'canastaAt': storyNum == 108 ? 'carmen' : null,
      'carmenLantern': 0,
      'hookShine': null,
      'farolHung': <String, int>{},
      'farolLit': 0,
      'frogLantern': 0,
      'gustLantern': null,
      'final108': 0,
      // Story 109
      'cartelVis': storyNum == 109 ? 1 : 0,
      'cartelJugo': 0,
      'cartelHielo': 0,
      'cartelShine': null,
      'invitados109': 0,
      'final109': 0,
      'piraguaFx': 0,
      // Story 110
      'hamacaOccupant': null,
      'bolaSpot': 'bola',
      'abuelaMatch': storyNum == 110 ? 1 : 0,
      'encendidos': 0,
      'final110': 0,
      // Shared HUD / speech
      'tarjeta': null,
      'marcas': null,
      'talkAt': <String, dynamic>{},
    };
  }

  int _storyNumFromBeats(Map<String, dynamic>? story) {
    final beats = story?['beats'];
    if (beats is List) {
      for (final b in beats) {
        if (b is Map && b['set'] is Map && (b['set'] as Map)['fiesta'] == 1) {
          return 110;
        }
        if (b is Map && b['act'] == 'ir' && b['a'] == 'piedra') {
          return 109;
        }
      }
    }
    return 108;
  }

  /* ---------- Host / frog helpers ---------- */

  Map<String, dynamic> get _gente =>
      (W['gente'] ??= <String, dynamic>{}) as Map<String, dynamic>;

  Map<String, dynamic> _person(String who) =>
      (_gente[who] ??= <String, dynamic>{}) as Map<String, dynamic>;

  List<double> _frogAt(SubidaAt at) => [
    _round(at.sx) - 16.0,
    _round(at.sy) - 25.0,
    1.0,
  ];

  void _setFrogAt(String spot, SubidaAt at) {
    final L = _frogAt(at);
    final q = W['cq'] as Map<String, dynamic>;
    q['vis'] = 1;
    q['x'] = L[0];
    q['y'] = L[1];
    q['z'] = at.z;
    q['spot'] = spot;
    q['s'] = 1;
    q['dx'] = 0;
    q['dy'] = 0;
  }

  SubidaAt _frogPoint(Map<String, dynamic> q) {
    final spot = q['spot'];
    if (spot is String) {
      if (spot == 'gancho_bandera_merlon') {
        return _p.atUv(-0.9, 0.02, 2.5);
      }
      if (spot == 'junto_puerta_clear') {
        return _p.atUv(-1.25, 1.5, 0.0);
      }
      if (spot == 'ante_puerta_derecha') {
        return _p.atUv(1.15, 0.9, 0.0);
      }
      if (spot == 'mesa_comida_frente') {
        return _p.atUv(1.6, 3.1, 0.0);
      }
      if (_p.has(spot)) {
        final at = _p.at(spot);
        final L = _frogAt(at);
        if (q['x'] == L[0] && q['y'] == L[1]) return at;
      }
    }
    final b = host.frogBox(q);
    return _p.fromScreen(
      b.x + b.w / 2,
      (q['y'] as num) + 25,
      (q['z'] as num?) ?? 0,
    );
  }

  SubidaAt _atOf(Map<String, dynamic> p) =>
      _p.atWorld(p['x'] as num, p['y'] as num, p['z'] as num);

  /* ---------- sprites ---------- */

  static final Map<String, Sprite> _sprites = {};
  static Sprite _spr(String key, Sprite Function() make) =>
      _sprites[key] ??= make();

  ({Sprite s, int ax, int ay}) _personSprite(
    String id,
    Map<String, dynamic> p,
    bool open,
    int storyNum,
    int a, {
    Map<String, dynamic>? w,
  }) {
    final stateW = w ?? W;
    final pose = (p['pose'] as String?) ?? 'idle';
    if (id == 'abuela') {
      final abPose = switch (pose) {
        'saluda0' || 'saluda1' => 'saluda0',
        'senala' => 'tu',
        'rie' => 'yo',
        'mano' => 'offer',
        _ => 'idle',
      };
      var s = _spr('su_ab_${abPose}_$open', () => mkAbuela(abPose, open));
      final list = storyNum == 109;
      final match = storyNum == 110 && _n(stateW['abuelaMatch']) == 1;
      if (list || match) {
        s = _spr(
          'su_ab_ex_${abPose}_${open}_${list}_$match',
          () => mkPersonaSubidaExtra(s, list: list, match: match),
        );
      }
      return (s: s, ax: abuelaAnchorX, ay: subidaInkBottom(s));
    }

    final who = SUBIDA_WHO[id] ?? SUBIDA_WHO['abuelo']!;
    final kp = switch (pose) {
      'saluda0' => 'wave0',
      'saluda1' => 'wave1',
      'senala' => 'tu',
      'rie' || 'hombros' => 'yo',
      'mano' => 'offer',
      _ => 'idle',
    };
    final cap = id == 'piraguero';
    final dog = id == 'nino' && storyNum == 108;
    final roll = id == 'luis' && storyNum == 108;
    final list = id == 'luis' && storyNum == 109;
    final belly = pose == 'barriga';
    final fan = pose == 'abanico';
    final yawn = pose == 'bosteza';
    final shrug = pose == 'hombros';
    final s = _spr(
      'su_${id}_${kp}_${open}_${cap}_${dog}_${roll}_${list}_${belly}_${fan ? a % 2 : -1}_${yawn}_$shrug',
      () => mkPersonaSubidaExtra(
        mkPersona(who, kp, open, false),
        cap: cap,
        dog: dog,
        roll: roll,
        list: list,
        belly: belly,
        fan: fan,
        fanPhase: a % 2,
        yawn: yawn,
        shrug: shrug,
      ),
    );
    return (s: s, ax: PX, ay: subidaInkBottom(s));
  }

  String? _talker() {
    try {
      return host.TALK;
    } catch (_) {
      return null;
    }
  }

  /// Every sprite of frame [w] as placed on screen. `SubidaRules` inspects this list; [draw] renders it.
  List<SubidaItem> items(Map<String, dynamic> w, int a) {
    final out = <SubidaItem>[];
    final talk = _talker();
    final storyNum = _n(w['story']);
    final gente = (w['gente'] as Map<String, dynamic>?) ?? const {};

    // 1. Flag on its pole (always present; waves continuously or harder in `bandera108`)
    final bat = _p.at('bandera');
    final fwave = _n(w['flagWave']) != 0
        ? _n(w['flagWave'])
        : (a == 0 ? 0 : (a % 3));
    final fspr = _spr('su_bandera_$fwave', () => mkBandera(wave: fwave));
    out.add(
      SubidaItem(
        fspr,
        _round(bat.sx),
        _round(bat.sy) - 5,
        _round(bat.sy),
        bat.d,
        tag: 'cosa:bandera',
      ),
    );

    // 2. Story 108: hooks' lanterns, Carmen's basket, hook shine
    if (storyNum == 108) {
      final hung = (w['farolHung'] as Map?) ?? const {};
      final lit = _n(w['farolLit']) == 1;
      for (final (k, sp) in const [
        ('muralla', 'gancho_muralla'),
        ('puerta', 'gancho_puerta'),
        ('bandera', 'gancho_bandera'),
      ]) {
        if (_n(hung[k]) == 1) {
          final at = _p.at(sp);
          final spr = _spr('su_farol_$lit', () => mkFarolSubida(lit: lit));
          final sx = _round(at.sx), sy = _round(at.sy);
          out.add(SubidaItem(spr, sx - 4, sy, sy, at.d, tag: 'cosa:$sp'));
        }
      }

      final shineHook = w['hookShine'] as String?;
      if (shineHook != null && _p.has(shineHook)) {
        final at = _p.at(shineHook);
        final sspr = _spr('su_gancho_brilla', mkGanchoBrilla);
        final sx = _round(at.sx), sy = _round(at.sy);
        out.add(
          SubidaItem(
            sspr,
            sx - 5,
            sy,
            sy,
            at.d + 0.05,
            tag: 'fx:hook_shine',
            overlay: true,
          ),
        );
      }

      final cAt = w['canastaAt'] as String?;
      final lanterns = _n(w['canastaLanterns']).clamp(0, 3);
      final cspr = _spr(
        'su_canasta_$lanterns',
        () => mkCanasta(lanterns: lanterns),
      );
      if (cAt == 'canasta') {
        final at = _p.at('canasta');
        final sx = _round(at.sx), sy = _round(at.sy);
        out.add(
          SubidaItem(cspr, sx - 6, sy - cspr.h, sy, at.d, tag: 'cosa:canasta'),
        );
      } else {
        final carmen = gente['carmen'] as Map<String, dynamic>?;
        if (carmen != null && jsTruthy(carmen['vis'])) {
          final at = _atOf(carmen);
          final sx = _round(at.sx) + 18, sy = _round(at.sy);
          out.add(
            SubidaItem(
              cspr,
              sx - 6,
              sy - cspr.h,
              sy,
              at.d + 0.001,
              tag: 'cosa:canasta',
            ),
          );
        }
      }
    }

    // 3. Story 109: Luis's paper on the tree (`cartel`) & piragua
    if (storyNum == 109 && _n(w['cartelVis']) == 1) {
      final at = _p.at('cartel');
      final j = _n(w['cartelJugo']) == 1;
      final h = _n(w['cartelHielo']) == 1;
      final shine = w['cartelShine'] as String?;
      final cspr = _spr(
        'su_cartel_${j}_${h}_$shine',
        () => mkCartel(jugo: j, hielo: h, shine: shine),
      );
      final sx = _round(at.sx), sy = _round(at.sy);
      out.add(SubidaItem(cspr, sx - 15, sy, sy, at.d, tag: 'cosa:cartel'));
      if (_n(w['piraguaFx']) == 1) {
        final pat = _p.at('piedra');
        final pspr = _spr('su_piragua', mkPiraguaSubida);
        final px = _round(pat.sx) - 20, py = _round(pat.sy);
        out.add(
          SubidaItem(pspr, px - 4, py - pspr.h, py, pat.d, tag: 'fx:piragua'),
        );
      }
    }

    // 4. Story 110: party table food & jugs, hammock, ball, and 3 gate lanterns (`faroles1..3`)
    if (storyNum == 110) {
      final comAt = _p.at('comida');
      final comSpr = _spr('su_comida', mkComida);
      final comSx = _round(comAt.sx), comSy = _round(comAt.sy);
      out.add(
        SubidaItem(
          comSpr,
          comSx - 10,
          comSy - comSpr.h,
          comSy,
          comAt.d,
          tag: 'cosa:comida',
        ),
      );

      final jugAt = _p.at('jugos');
      final jugSpr = _spr('su_jugos', mkJugos);
      final jugSx = _round(jugAt.sx), jugSy = _round(jugAt.sy);
      out.add(
        SubidaItem(
          jugSpr,
          jugSx - 8,
          jugSy - jugSpr.h,
          jugSy,
          jugAt.d,
          tag: 'cosa:jugos',
        ),
      );

      final hamAt = _p.at('hamaca');
      final occ = w['hamacaOccupant'] as String?;
      final hamSpr = _spr('su_hamaca_$occ', () => mkHamaca(occupant: occ));
      final hamSx = _round(hamAt.sx), hamSy = _round(hamAt.sy);
      out.add(
        SubidaItem(
          hamSpr,
          hamSx - 25,
          hamSy - 6,
          hamSy,
          hamAt.d,
          tag: 'cosa:hamaca',
        ),
      );

      final bSpot = (w['bolaSpot'] as String?) ?? 'bola';
      final bAt = _p.has(bSpot) ? _p.at(bSpot) : _p.at('bola');
      final bSpr = _spr('su_bola', mkBola);
      final bSx = _round(bAt.sx), bSy = _round(bAt.sy);
      out.add(
        SubidaItem(
          bSpr,
          bSx - 4,
          bSy - bSpr.h,
          bSy,
          bAt.d + 0.01,
          tag: 'cosa:bola',
        ),
      );

      final litCount = _n(w['encendidos']).clamp(0, 3);
      for (var i = 1; i <= 3; i++) {
        final sp = 'faroles$i';
        final at = _p.at(sp);
        final lit = i <= litCount;
        final spr = _spr('su_farol_$lit', () => mkFarolSubida(lit: lit));
        final sx = _round(at.sx), sy = _round(at.sy);
        out.add(SubidaItem(spr, sx - 4, sy, sy, at.d, tag: 'cosa:$sp'));
      }
    }

    // 5. People
    for (final en in gente.entries) {
      final p = en.value as Map<String, dynamic>;
      if (p['vis'] == 0) continue;
      final open = talk == en.key && a % 2 == 1;
      final at = _atOf(p);
      final sx = _round(at.sx) + _n(p['dx']);
      final sy = _round(at.sy) + _n(p['dy']);
      final sp = _personSprite(en.key, p, open, storyNum, a, w: w);
      out.add(
        SubidaItem(
          sp.s,
          sx - sp.ax,
          sy - sp.ay,
          sy,
          at.d,
          tag: 'persona:${en.key}',
        ),
      );
    }

    // 6. Transient gusted lantern & celebration stars/heart
    final gust = w['gustLantern'];
    if (gust is Map) {
      final gx = _n(gust['x']), gy = _n(gust['y']);
      final gspr = _spr('su_farol_false', () => mkFarolSubida(lit: false));
      out.add(
        SubidaItem(
          gspr,
          gx - 4,
          gy,
          gy,
          9.0,
          tag: 'fx:gust_farol',
          overlay: true,
        ),
      );
    }

    if (_n(w['final108']) == 3 ||
        _n(w['final109']) == 3 ||
        _n(w['final110']) == 3) {
      final est = _spr('su_estrellas', mkEstrellasSubida);
      final cor = _spr('su_corazon', mkCorazonSubida);
      out.add(
        SubidaItem(est, 168, 12, 22, 9.0, tag: 'fx:estrellas', overlay: true),
      );
      out.add(
        SubidaItem(cor, 188, 12, 23, 9.0, tag: 'fx:corazon', overlay: true),
      );
    }

    return out;
  }

  /// [items] plus the frog (placed per subida-preview.html `placeAll` & `host.frog`), for [draw] & `SubidaRules`.
  List<SubidaItem> placed(Map<String, dynamic> w, int a) {
    final out = items(w, a);
    final q = w['cq'] as Map<String, dynamic>?;
    if (q != null && jsTruthy(q['vis'])) {
      final b = host.frogBox(q);
      final at = _frogPoint(q);
      final fsy = _round(at.sy);
      final ox = b.x.toInt() - 16;
      final oy = b.y.toInt() - 24;
      final talk = _talker();
      final blink = _tryTickBlink() ? 1 : 0;
      final open = (q['bub'] == 'hola' || talk == 'coqui') && a % 2 != 0;
      final fk =
          '${q['s']}_${b.x - ox}_${b.y - oy}_${(q['y'] as num) - oy}_${((q['dy'] as num) + .5).floor()}_${blink}_${open ? 1 : 0}';
      final spr = _spr('su_frog_$fk', () {
        final px = Uint32List(64 * 64);
        final g = Ctx(px, 64, 64)..translate(-ox.toDouble(), -oy.toDouble());
        host.frog(g, q, a);
        return Sprite(64, 64, px);
      });
      out.add(SubidaItem(spr, ox, oy, fsy, at.d, tag: 'coqui'));
      if (_n(w['frogLantern']) == 1) {
        final fs = _spr('su_farol_false', () => mkFarolSubida(lit: false));
        out.add(
          SubidaItem(
            fs,
            _round(at.sx) + 7,
            fsy - 18,
            fsy,
            at.d + 0.01,
            tag: 'fx:frog_farol',
          ),
        );
      }
    }
    return out;
  }

  bool _tryTickBlink() {
    try {
      return host.F % 47 < 2;
    } catch (_) {
      return false;
    }
  }

  /* ---------- SetOverSprites & draw ---------- */

  Float32List? _setZ;
  bool _framed = false;
  Uint32List? _layer;
  Float32List? _layerZ;

  @override
  void setFramed(PpEngine engine, BakedSet baked, Map<String, dynamic> W) {
    _framed = true;
    // Live depth (after engine.drawLeaves) so swaying tree leaves hide sprites behind them (subida-sheet.json front.how).
    _setZ = engine.zb;
  }

  static final double _t30 = math.tan(math.pi / 6);

  void _put(
    SubidaItem it,
    int w0,
    int h0,
    Float32List? setZ,
    double bias,
    double S,
  ) {
    final layer = _layer!, lz = _layerZ!, sp = it.s;
    final sw = sp.w, sh = sp.h;
    final spx = sp.px;
    for (var py = 0; py < sh; py++) {
      final Y = it.top + py;
      if (Y < 0 || Y >= h0) continue;
      final plane = it.overlay ? it.d : it.d + (it.sy - (Y + .5)) * _t30 / S;
      final row = Y * w0;
      final srow = py * sw;
      for (var px = 0; px < sw; px++) {
        final c = spx[srow + px];
        if (c >>> 24 == 0) continue;
        final X = it.left + px;
        if (X < 0 || X >= w0) continue;
        final i = row + X;
        if (!it.overlay && setZ != null && setZ[i] > plane + bias) continue;
        if (lz[i] > plane + .001) continue;
        lz[i] = plane;
        layer[i] = c;
      }
    }
  }

  @override
  void draw(Ctx c, Map<String, dynamic> w, int a) {
    if (!_framed) return;
    const w0 = 240, h0 = 216;
    final layer = _layer ??= Uint32List(w0 * h0);
    final lz = _layerZ ??= Float32List(w0 * h0);
    final setZ = _setZ, bias = _p.bias, S = _p.e.S;
    final all = placed(w, a);
    var x0 = w0, y0 = h0, x1 = 0, y1 = 0;
    for (final it in all) {
      x0 = math.min(x0, math.max(0, it.left));
      y0 = math.min(y0, math.max(0, it.top));
      x1 = math.max(x1, math.min(w0, it.left + it.s.w));
      y1 = math.max(y1, math.min(h0, it.top + it.s.h));
    }
    if (x1 > x0 && y1 > y0) {
      for (var y = y0; y < y1; y++) {
        layer.fillRange(y * w0 + x0, y * w0 + x1, 0);
        lz.fillRange(y * w0 + x0, y * w0 + x1, -1e9);
      }
      for (final it in all) {
        _put(it, w0, h0, setZ, bias, S);
      }
      c.drawImageRect(
        Sprite(w0, h0, layer),
        x0,
        y0,
        x1 - x0,
        y1 - y0,
        x0,
        y0,
        x1 - x0,
        y1 - y0,
      );
    }
  }

  /* ---------- the corner card: the two rounds ---------- */

  @override
  void hud(Ctx c, Map<String, dynamic> W, int a) {
    if (!_framed || !jsTruthy(W['tarjeta'])) return;
    final marcas = W['marcas'] is List ? W['marcas'] as List : const [];
    const x0 = 3;
    tarjeta(c, x0, 3, 6 + 20 * marcas.length, 24);
    for (var i = 0; i < marcas.length; i++) {
      final m = marcas[i], x = x0 + 7 + i * 20, y = 6;
      if (m == 'ok') {
        const st = [
          '......#......',
          '.....###.....',
          '.....###.....',
          '#############',
          '.###########.',
          '..#########..',
          '...#######...',
          '..#########..',
          '..####.####..',
          '.###.....###.',
          '.#.........#.',
        ];
        final col = hexColour('#F8C838');
        for (var r = 0; r < st.length; r++) {
          for (var colI = 0; colI < st[r].length; colI++) {
            if (st[r][colI] == '#') fr(c, x + colI, y + 3 + r, 1, 1, col);
          }
        }
      } else if (m == 'x') {
        const cr = [
          '###.......###',
          '####.....####',
          '.####...####.',
          '..####.####..',
          '...#######...',
          '....#####....',
          '...#######...',
          '..####.####..',
          '.####...####.',
          '####.....####',
          '###.......###',
        ];
        final col = hexColour('#E05040');
        for (var r = 0; r < cr.length; r++) {
          for (var colI = 0; colI < cr[r].length; colI++) {
            if (cr[r][colI] == '#') fr(c, x + colI, y + 3 + r, 1, 1, col);
          }
        }
      } else {
        final col = hexColour('#C8B8A0');
        fr(c, x + 2, y + 12, 9, 2, col);
      }
    }
  }

  /* ---------- touches & talking mouths ---------- */

  @override
  List<num>? talkAt(String who, Map<String, dynamic> W) {
    if (who == 'coqui') {
      final q = W['cq'] as Map<String, dynamic>?;
      if (q == null) return null;
      final b = host.frogBox(q);
      return [_round(b.x + b.w / 2), _round(b.y) - 6];
    }
    if (W['hamacaOccupant'] == who) {
      final hAt = _p.at('hamaca');
      return [_round(hAt.sx) - 16, _round(hAt.sy) - 12];
    }
    final p = (W['gente'] as Map<String, dynamic>?)?[who];
    if (p is Map<String, dynamic>) {
      final at = _atOf(p);
      final sx = _round(at.sx) + _n(p['dx']);
      final sy = _round(at.sy) + _n(p['dy']);
      return [sx, sy - 48];
    }
    return null;
  }

  List<num>? _itemBox(
    List<SubidaItem> list,
    bool Function(SubidaItem it) test,
  ) {
    var x0 = 240, y0 = 216, x1 = -1, y1 = -1;
    for (final it in list) {
      if (!test(it)) continue;
      final sp = it.s;
      for (var py = 0; py < sp.h; py++) {
        for (var px = 0; px < sp.w; px++) {
          if (sp.px[py * sp.w + px] >>> 24 == 0) continue;
          final X = it.left + px, Y = it.top + py;
          if (X < 0 || X >= 240 || Y < 0 || Y >= 216) continue;
          if (X < x0) x0 = X;
          if (X > x1) x1 = X;
          if (Y < y0) y0 = Y;
          if (Y > y1) y1 = Y;
        }
      }
    }
    if (x1 < 0) return null;
    return [x0, y0, x1 - x0 + 1, y1 - y0 + 1];
  }

  List<num>? _spriteBox(Map<String, dynamic> w, String tag) =>
      _itemBox(placed(w, 0), (it) => it.tag == tag);

  List<Thing> _things() => [
    Thing(
      id: 'bandera',
      box: (w) => _spriteBox(w, 'cosa:bandera') ?? _p.box('bandera'),
    ),
    Thing(
      id: 'cartel_quien',
      si: (w) => _n(w['story']) == 109 && _n(w['cartelVis']) == 1,
      box: (w) => _p.box('cartel_quien'),
    ),
    Thing(
      id: 'cartel_cuando',
      si: (w) => _n(w['story']) == 109 && _n(w['cartelVis']) == 1,
      box: (w) => _p.box('cartel_cuando'),
    ),
    Thing(
      id: 'cartel',
      si: (w) => _n(w['story']) == 109 && _n(w['cartelVis']) == 1,
      box: (w) => _spriteBox(w, 'cosa:cartel') ?? _p.box('cartel'),
    ),
    Thing(
      id: 'canasta',
      si: (w) {
        if (_n(w['story']) != 108) return false;
        if (w['canastaAt'] == 'canasta') return true;
        final c = (w['gente'] as Map?)?['carmen'] as Map?;
        return c != null && jsTruthy(c['vis']);
      },
      box: (w) => _spriteBox(w, 'cosa:canasta') ?? _p.box('canasta'),
    ),
    Thing(
      id: 'comida',
      si: (w) => _n(w['story']) == 110,
      box: (w) => _spriteBox(w, 'cosa:comida') ?? _p.box('comida'),
    ),
    Thing(
      id: 'jugos',
      si: (w) => _n(w['story']) == 110,
      box: (w) => _spriteBox(w, 'cosa:jugos') ?? _p.box('jugos'),
    ),
    Thing(
      id: 'hamaca',
      si: (w) => _n(w['story']) == 110,
      box: (w) => _spriteBox(w, 'cosa:hamaca') ?? _p.box('hamaca'),
    ),
    Thing(
      id: 'faroles',
      si: (w) => _n(w['story']) == 110,
      box: (w) =>
          _itemBox(
            placed(w, 0),
            (it) =>
                it.tag == 'cosa:faroles1' ||
                it.tag == 'cosa:faroles2' ||
                it.tag == 'cosa:faroles3',
          ) ??
          _p.box('faroles'),
    ),
    // People
    for (final who in SUBIDA_PERSONAS)
      Thing(
        id: who,
        si: (w) {
          if (w['hamacaOccupant'] == who) return true;
          final p = (w['gente'] as Map?)?[who];
          return p is Map && jsTruthy(p['vis']);
        },
        box: (w) => w['hamacaOccupant'] == who
            ? (_spriteBox(w, 'cosa:hamaca') ?? _p.box('hamaca'))
            : _spriteBox(w, 'persona:$who'),
      ),
    // Set surfaces
    Thing(id: 'puerta', box: (w) => _p.box('puerta')),
    Thing(id: 'muralla', box: (w) => _p.box('muralla')),
    Thing(id: 'grama', box: (w) => _p.box('grama')),
  ];

  @override
  String? hit(num x, num y, Map<String, dynamic> w) {
    final q = w['cq'] as Map<String, dynamic>?;
    if (q != null && jsTruthy(q['vis'])) {
      final fb = host.frogBox(q);
      if (x >= fb.x && x < fb.x + fb.w && y >= fb.y && y < fb.y + fb.h) {
        return 'coqui';
      }
    }
    for (final t in cosas) {
      if (t.si != null && !t.si!(w)) continue;
      final b = box(t.id, w);
      if (b == null) continue;
      if (x >= b[0] && x < b[0] + b[2] && y >= b[1] && y < b[1] + b[3]) {
        return t.id;
      }
    }
    return null;
  }

  /* ---------- loose acts (`suelto: 1` / `ya`) ---------- */

  final List<Future<void>> _loose = [];

  Future<void> _run(Map<String, dynamic> o, Future<void> Function() body) {
    if (jsTruthy(o['suelto'])) {
      final f = body();
      _loose.add(f);
      return Future<void>.value();
    }
    return body();
  }
}
