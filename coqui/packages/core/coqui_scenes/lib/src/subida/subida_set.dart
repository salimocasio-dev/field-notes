// Port of docs/proyecto/pixel/subida-set.html: El camino al fuerte's set (place 10, El fuerte, scene 1: `subida`),
// call for call (order 74). Built on El fuerte's kit (lib/src/fuerte/fuerte_base.dart), La plaza's painters
// (lib/src/plaza/plaza_base.dart), and La calle's leaf colours (lib/src/calle/calle_base.dart). The page's names are
// kept, capitals included (page 12, section 6): the lints on names are off in this file.
// ignore_for_file: non_constant_identifier_names, constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/calle/calle_base.dart';
import 'package:coqui_scenes/src/fuerte/fuerte_base.dart';
import 'package:coqui_scenes/src/plaza/plaza_base.dart';
import 'package:coqui_scenes/src/set_kit.dart';

/// subida-set.html: ORIGIN.
const List<double> SUBIDA_ORIGIN = [0, -4];

/// The engine El camino al fuerte's set is built on (`window.PP_SCENE`): 240 × 216, S 26, origin (0, -4), shadows (.9, -.1).
PpEngine subidaEngine({bool still = false}) => PpEngine(
  w: 240,
  h: 216,
  s: 26,
  originX: SUBIDA_ORIGIN[0],
  originY: SUBIDA_ORIGIN[1],
  shadowX: .9,
  shadowY: -.1,
  still: still,
);

/// The baked states of El camino al fuerte's set (subida-set.html `SET = { hora, fiesta }`:
/// `hora` tarde | ocaso | noche, `fiesta` 0 | 1).
class SubidaState {
  const SubidaState({this.hora = 'tarde', this.fiesta = false});

  /// Parses `hora=tarde|ocaso|noche&fiesta=0|1`, falling back to defaults.
  factory SubidaState.fromQuery(String query) {
    final q = Uri.splitQueryString(
      query.startsWith('?') ? query.substring(1) : query,
    );
    final h = q['hora'];
    return SubidaState(
      hora: h == 'tarde' || h == 'ocaso' || h == 'noche' ? h! : 'tarde',
      fiesta: q['fiesta'] == '1',
    );
  }

  /// Accepts `"<hora>-<0|1>"` (e.g., `"tarde-0"`, `"noche-1"`).
  factory SubidaState.fromKey(String key) {
    final m = RegExp(r'^(tarde|ocaso|noche)-([01])$').firstMatch(key);
    if (m == null) {
      throw ArgumentError.value(
        key,
        'key',
        "not a key of El camino al fuerte's set",
      );
    }
    return SubidaState(hora: m[1]!, fiesta: m[2] == '1');
  }

  final String hora;
  final bool fiesta;

  bool get isNight => hora == 'noche';

  String get key => '$hora-${fiesta ? 1 : 0}';

  /// The page's query for this state.
  String get query => '?hora=$hora&fiesta=${fiesta ? 1 : 0}';
}

/// subida-set.html: E, the set's places (wall, gate, lamps, pole, sentry box, sea/horizon, path, tree, stone, table, hammock, grass).
abstract final class SubidaE {
  static const ({double u0, double u1, double h, double walk}) WALL = (
    u0: -4.7,
    u1: 4.7,
    h: 2.5,
    walk: 2.16,
  );
  static const List<double> GATE = [-.72, .72, 0, 1.85];
  static const List<List<double>> LAMPS = [
    [-1.12, 1.25],
    [1.12, 1.25],
  ];
  static const ({double u, double v, double z1}) POLE = (u: 0, v: -.3, z1: 4.3);
  static const ({double u, double v, double z0, double hw, double h}) BOX = (
    u: 3.0,
    v: -.28,
    z0: 2.16,
    hw: .42,
    h: 1.05,
  );
  static const double EDGE = -.75;
  static const double HOR = -5.9;
  static const ({double mid, double hw}) PATH = (mid: 0, hw: .62);
  static const List<double> TREE = [-2.55, 1.9, 2.5, 1.15];
  static const List<double> STONE = [-1.25, 3.9];
  static const ({double u, double v, double hw, double hd}) TABLE = (
    u: 2.25,
    v: 2.3,
    hw: 1.2,
    hd: .45,
  );
  static const ({double u0, double u1, double v, double h}) HAMMOCK = (
    u0: -3.4,
    u1: -1.4,
    v: 6.4,
    h: 1.25,
  );
  static const List<double> GRASS = [.9, 4.6, 3.5, 8.0];
}

/// Port of subida-set.html: builds the baked set into [e] and draws wind-animated leaves each frame.
class SubidaSet {
  SubidaSet(this.e, this.b) : k = SetKit(e, b) {
    PZ = PlazaBase(k);
    FT = FuerteBase(PZ);
  }

  final PpEngine e;
  final PpBuild b;
  final SetKit k;
  late final PlazaBase PZ;
  late final FuerteBase FT;

  int get W => e.W;
  int get H => e.H;
  double get R2 => e.R2;
  double get COS => e.COS;
  int rgb(num r, num g, num bl) => e.rgb(r, g, bl);

  // subida-set.html: groundAt
  ({int color, int kind})? groundAt(num x, num y, int ix, int iy) {
    final uv = PZ.uv(x, y);
    final u = uv[0], v = uv[1];
    if (v < SubidaE.HOR) return null;
    if (v < SubidaE.EDGE) {
      final crest = jsMod(
        v * 1.1 + math.sin(u * 1.3 + (v * 1.1).floor() * 2.1) * .2 + 80,
        1,
      );
      if (crest < .1 && e.hash(ix >> 1, (v * 7).floor()) < .7) {
        return (color: rgb(206, 232, 246), kind: KIND_WATER);
      }
      final t = e.clamp<double>(
        (SubidaE.EDGE - v) / (SubidaE.EDGE - SubidaE.HOR),
        0,
        1,
      );
      final d = (e.bayerAt(ix, iy) - .5) * 12;
      return (
        color: rgb(40 + t * 30 + d, 120 + t * 40 + d, 190 + t * 20 + d * .6),
        kind: KIND_WATER,
      );
    }
    if (v < 0 && u.abs() < SubidaE.GATE[1] + .1) {
      return (color: rgb(150, 130, 110), kind: KIND_ROAD);
    }
    if (v >= 0 && FT.onPath(u, v, SubidaE.PATH.mid, SubidaE.PATH.hw)) {
      return (color: FT.pathStone(u, v, ix, iy), kind: KIND_ROAD);
    }
    return (color: FT.grass(u, v, ix, iy), kind: e.KIND_GRASS);
  }

  // subida-set.html: fort
  void fort(bool night) {
    const W = SubidaE.WALL, G = SubidaE.GATE, P = SubidaE.POLE, B = SubidaE.BOX;
    PZ.wall(G[0] - .2, G[1] + .2, -.55, 0, G[3] + .05, (u, z) {
      final d = jsHypot(u * .9, (z - .7) * .8);
      return rgb(64 - d * 14, 52 - d * 12, 56 - d * 8);
    });
    PZ.flat(
      W.u0,
      -.62,
      W.u1,
      0,
      W.walk,
      (u, v) => FT.flags(u, v * 2, 0, 0, const [176, 156, 124]),
    );
    PZ.wall(W.u0, W.u1, 0, 0, W.h, (u, z) {
      if (!FT.solid(u, z, W.h) || FT.inArch(u, z, G)) return 0;
      if (z > W.walk - .1 && z < W.walk - .02) {
        return rgb(
          FuerteBase.STONE_L[0],
          FuerteBase.STONE_L[1],
          FuerteBase.STONE_L[2],
        );
      }
      final ar = FT.archRing(u, z, G);
      return ar != 0 ? ar : FT.stone(u, z);
    });
    for (final l in SubidaE.LAMPS) {
      FT.wallLamp(l[0], 0, l[1], night);
    }
    final poleXy = PZ.xy(P.u, P.v);
    k.drum(poleXy[0], poleXy[1], W.walk, P.z1, .035, const [236, 236, 230]);
    PZ.ball(P.u, P.v, P.z1 + .04, .07, const [240, 206, 110], 'smooth');
    PZ.box(
      B.u,
      B.v,
      B.z0,
      B.z0 + B.h,
      B.hw,
      .34,
      FuerteBase.STONE,
      (s, t, z, face) => face == 'front'
          ? ((s.abs() < .09 && z > B.z0 + .4 && z < B.z0 + .8)
                ? rgb(50, 44, 60)
                : FT.stone(s + B.u, z))
          : 0,
    );
    PZ.box(
      B.u,
      B.v,
      B.z0 + B.h,
      B.z0 + B.h + .1,
      B.hw + .06,
      .4,
      FuerteBase.STONE_L,
    );
    FT.cap(B.u, B.v, B.z0 + B.h + .1, B.hw - .06);
  }

  // subida-set.html: lawn
  void lawn(bool fiesta) {
    final tu = SubidaE.TREE[0],
        tv = SubidaE.TREE[1],
        th = SubidaE.TREE[2],
        tr = SubidaE.TREE[3];
    PZ.tree(tu, tv, th, tr, CalleBase.LEAF, CalleBase.LEAF_L);
    final su = SubidaE.STONE[0], sv = SubidaE.STONE[1];
    PZ.box(
      su,
      sv,
      0,
      .2,
      .34,
      .24,
      const [176, 170, 160],
      (s, t, z, face) => face == 'top'
          ? b.shade(const [200, 194, 184], 3, s * 4, t * 4, .2)
          : 0,
    );
    PZ.shadow(su, sv, .2, .4);
    if (!fiesta) return;
    const T = SubidaE.TABLE;
    FT.table(T.u, T.v, T.hw, T.hd);
    const Hm = SubidaE.HAMMOCK;
    for (final u in [Hm.u0, Hm.u1]) {
      PZ.post(u, Hm.v, 0, Hm.h, .06, const [150, 104, 62]);
      PZ.ball(u, Hm.v, Hm.h + .03, .08, const [120, 84, 52], 'smooth');
    }
  }

  // subida-set.html: skyOf
  int skyOf(int ix, int iy, String hora) {
    final hz = e.OY + SubidaE.HOR * 13;
    return hora == 'noche'
        ? FT.night(ix, iy, hz, const [152, 15, 9])
        : FT.day(hora, ix, iy, hz);
  }

  // subida-set.html: buildSet
  /// Builds the baked set for [state] into [e].
  void buildSet(SubidaState state) {
    final night = state.isNight;
    e.zb.fillRange(0, e.zb.length, -1e9);
    e.pix.fillRange(0, e.pix.length, 0);
    e.kinds.fillRange(0, e.kinds.length, 0);
    e.ground.fillRange(0, e.ground.length, 0);
    e.shadowMask.fillRange(0, e.shadowMask.length, 0);
    e.staticShadow.fillRange(0, e.staticShadow.length, 0);
    e.tufts.clear();
    e.leaves.clear();
    e.pendingShadows.clear();
    k.slabTops.clear();
    k.glowReset();
    for (var iy = 0; iy < H; iy++) {
      for (var ix = 0; ix < W; ix++) {
        final g = e.unproject(ix + .5, iy + .5);
        final i = iy * W + ix;
        final c = groundAt(g.x, g.y, ix, iy);
        if (c == null) continue;
        e.pix[i] = c.color;
        e.ground[i] = 1;
        e.zb[i] = (g.x + g.y) / R2 * COS;
        e.kinds[i] = c.kind;
      }
    }
    e.groundZ.setAll(0, e.zb);
    k.part('fuerte', () => fort(night));
    k.part('grama', () => lawn(state.fiesta));
    e.flushShadows();
    e.pendingShadows.clear();
    e.bakeOcclusion();
    k.joinSlabs();
    e.staticShadow.setAll(0, e.shadowMask);
    e.applyShadows(e.groundZ);
    e.shadeEdges();
    if (state.hora == 'ocaso') {
      k.lightPass(const [1.0, .9, .84], const [10, 0, -4], false);
    }
    if (night) {
      k.lightPass(const [.52, .56, .82], const [-6, -4, 18], false);
    }
    k.skyFill((ix, iy) => skyOf(ix, iy, state.hora));
    e.bakedPix.setAll(0, e.pix);
    e.bakedZ.setAll(0, e.zb);
  }

  // subida-set.html: frame
  /// Restores the baked set, draws swaying tree leaves at [t], and casts [casts].
  void frame(double t, [List<List<num>> casts = const []]) {
    e.pix.setAll(0, e.bakedPix);
    e.zb.setAll(0, e.bakedZ);
    final windT = e.STILL ? 0.0 : (t * e.WIND_FPS).floor() / e.WIND_FPS;
    e.drawLeaves(windT);
    for (final c in casts) {
      e.castShadow(c[0], c[1], c[2], c[3]);
    }
    e.applyShadows(e.groundZ);
  }
}
