import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// Cached static bake result for one Town Map state.
final class BakedMapEntry {
  const BakedMapEntry({
    required this.set,
    required this.projection,
    required this.hitRects,
    required this.lampHeads,
    required this.lampWorlds,
    required this.waterPix,
    required this.fortFlagPoles,
    required this.fountainTops,
    required this.light,
    required this.horizonY,
  });

  final BakedSet set;
  final TownLayoutProjection projection;
  final Map<String, TownPicRect> hitRects;
  final List<({int x, int y})> lampHeads;
  final List<({double x, double y, double u, double v})> lampWorlds;
  final List<num> waterPix;
  final List<({double x, double y, double z})> fortFlagPoles;
  final List<({double x, double y, double z})> fountainTops;
  final TownLight light;
  final int horizonY;
}

typedef _UvSeg = ({
  double au,
  double av,
  double bu,
  double bv,
  double len,
  double du,
  double dv,
  double minU,
  double maxU,
  double minV,
  double maxV,
  bool isCrosswalkZone,
});

/// Static true-3D isometric `PpEngine` + `PpBuild` bake pipeline for the Town Map.
abstract final class TownMapBake {
  static const int kindWater = 1;
  static const int kindSand = 2;
  static const int kindRoad = 4;

  static final int _windowLit = hexColour('#FFD166');
  static final int _lanternCore = hexColour('#FFE27A');

  /// Bakes the static Town Map natively in 3D isometric `PpEngine` world space
  /// using [projection.createIsoEngine()] and captures a [BakedSet].
  static BakedMapEntry bake({
    required PpEngine engine,
    required TownLayout layout,
    required TownLayoutProjection projection,
    required TownTimeBlock block,
    required Set<String> openBuildingIds,
    TownWorldSpritePack? worldSprites,
    TownPack? pack,
  }) {
    final iso = projection.createIsoEngine(still: engine.STILL);
    _resetEngine(iso);
    final build = PpBuild(iso);
    final light = TownLight.of(block);
    final isDark =
        block == TownTimeBlock.evening || block == TownTimeBlock.night;
    final w = iso.W;
    final h = iso.H;
    final horizonY = math.min(h - 16, (h * 0.14).round());
    final glowMask = Uint8List(w * h);
    final waterPix = <num>[];

    // 1. Sky & distant headland horizon (zb stays -1e9).
    _paintSkyAndHorizon(
      iso: iso,
      light: light,
      horizonY: horizonY,
      block: block,
      glowMask: glowMask,
    );

    // 2. Compute world (u, v) street segments, nodes, and building lots.
    final nodeUvs = <String, ({double u, double v, double x, double y})>{};
    final degreeByNode = <String, int>{};
    for (final s in layout.streets) {
      degreeByNode[s.fromNodeId] = (degreeByNode[s.fromNodeId] ?? 0) + 1;
      degreeByNode[s.toNodeId] = (degreeByNode[s.toNodeId] ?? 0) + 1;
    }
    for (final n in layout.nodes) {
      final lw = projection.layoutToWorld((x: n.x, y: n.y));
      nodeUvs[n.id] = lw;
    }

    final segs = <_UvSeg>[];
    for (final s in layout.streets) {
      final pts = <({double u, double v})>[];
      final from = layout.nodeById(s.fromNodeId);
      if (from != null) {
        final wpt = projection.layoutToWorld((x: from.x, y: from.y));
        pts.add((u: wpt.u, v: wpt.v));
      }
      for (final wp in s.waypoints) {
        final wpt = projection.layoutToWorld(wp);
        pts.add((u: wpt.u, v: wpt.v));
      }
      final to = layout.nodeById(s.toNodeId);
      if (to != null) {
        final wpt = projection.layoutToWorld((x: to.x, y: to.y));
        pts.add((u: wpt.u, v: wpt.v));
      }
      final isCrosswalk =
          s.fromNodeId.contains('square') ||
          s.toNodeId.contains('square') ||
          s.fromNodeId.contains('grocery') ||
          s.toNodeId.contains('grocery') ||
          s.fromNodeId.contains('bus_stop') ||
          s.toNodeId.contains('bus_stop');

      for (var i = 0; i < pts.length - 1; i++) {
        final a = pts[i];
        final b = pts[i + 1];
        final du = b.u - a.u;
        final dv = b.v - a.v;
        final len = math.sqrt(du * du + dv * dv);
        if (len <= 1e-4) continue;
        segs.add((
          au: a.u,
          av: a.v,
          bu: b.u,
          bv: b.v,
          len: len,
          du: du / len,
          dv: dv / len,
          minU: math.min(a.u, b.u) - 2.6,
          maxU: math.max(a.u, b.u) + 2.6,
          minV: math.min(a.v, b.v) - 2.6,
          maxV: math.max(a.v, b.v) + 2.6,
          isCrosswalkZone: isCrosswalk,
        ));
      }
    }

    final buildingLots = <String, ({double x, double y, double u, double v})>{};
    for (final b in layout.buildings) {
      buildingLots[b.id] = projection.buildingLotWorld(b, layout);
    }

    // 3. True 3D ground plane: ocean, coastline, beaches, plaza, streets, curbs, grass.
    _paintGroundPlane(
      iso: iso,
      build: build,
      layout: layout,
      horizonY: horizonY,
      nodeUvs: nodeUvs,
      segs: segs,
      buildingLots: buildingLots,
      waterPix: waterPix,
    );

    iso.growGrass();
    iso.groundZ.setAll(0, iso.zb);

    // 4. Real 3D PpBuild buildings & landmarks sorted back-to-front by lot.v.
    final buildings = [...layout.buildings]
      ..sort((a, b) {
        final va = buildingLots[a.id]!.v;
        final vb = buildingLots[b.id]!.v;
        final cmp = va.compareTo(vb);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final hitRects = <String, TownPicRect>{};
    final fortFlagPoles = <({double x, double y, double z})>[];
    final fountainTops = <({double x, double y, double z})>[];
    final openDoorGlows = <({double x, double y, double u, double v})>[];

    for (final b in buildings) {
      final lot = buildingLots[b.id]!;
      final isOpen = openBuildingIds.contains(b.id);
      final zBefore = Float32List.fromList(iso.zb);
      final leafStart = iso.leaves.length;

      _build3dBuilding(
        iso: iso,
        build: build,
        building: b,
        lot: lot,
        isOpen: isOpen,
        isDark: isDark,
        worldSprites: worldSprites,
        pack: pack,
        glowMask: glowMask,
        fortFlagPoles: fortFlagPoles,
        fountainTops: fountainTops,
        openDoorGlows: openDoorGlows,
      );

      for (var li = leafStart; li < iso.leaves.length; li++) {
        iso.leaves[li].owner = isOpen ? 1 : 0;
      }

      hitRects[b.id] = _captureBuildingHitRect(
        iso: iso,
        zBefore: zBefore,
        fallback: projection.buildingRect(b, layout),
      );
    }

    // 5. Town foliage, 3D street lamps & curbside parked vehicles.
    _scatterFoliage(
      iso: iso,
      build: build,
      layout: layout,
      nodeUvs: nodeUvs,
      segs: segs,
      buildingLots: buildingLots,
    );

    final lampHeads = <({int x, int y})>[];
    final lampWorlds = <({double x, double y, double u, double v})>[];
    _place3dStreetLamps(
      iso: iso,
      build: build,
      layout: layout,
      nodeUvs: nodeUvs,
      degreeByNode: degreeByNode,
      isDark: isDark,
      glowMask: glowMask,
      lampHeads: lampHeads,
      lampWorlds: lampWorlds,
    );

    _placeParkedVehicles(
      iso: iso,
      build: build,
      layout: layout,
      nodeUvs: nodeUvs,
      buildingLots: buildingLots,
      worldSprites: worldSprites,
    );

    // 6. Cast shadows, AO, edge shading, and time-of-day lighting.
    iso.flushShadows();
    iso.bakeOcclusion();
    iso.staticShadow.setAll(0, iso.shadowMask);
    iso.applyShadows(iso.groundZ, fullScan: true);
    iso.shadeEdges();

    _applyTimeLighting(
      iso: iso,
      block: block,
      light: light,
      isDark: isDark,
      glowMask: glowMask,
      lampWorlds: lampWorlds,
      openDoorGlows: openDoorGlows,
    );

    iso.bakedPix.setAll(0, iso.pix);
    iso.bakedZ.setAll(0, iso.zb);
    final set = BakedSet.capture(iso);

    if (engine.pix.length == iso.pix.length) {
      engine.pix.setAll(0, iso.pix);
      engine.zb.setAll(0, iso.zb);
      engine.bakedPix.setAll(0, iso.bakedPix);
      engine.bakedZ.setAll(0, iso.bakedZ);
    }

    return BakedMapEntry(
      set: set,
      projection: projection,
      hitRects: Map.unmodifiable(hitRects),
      lampHeads: List.unmodifiable(lampHeads),
      lampWorlds: List.unmodifiable(lampWorlds),
      waterPix: List.unmodifiable(waterPix),
      fortFlagPoles: List.unmodifiable(fortFlagPoles),
      fountainTops: List.unmodifiable(fountainTops),
      light: light,
      horizonY: horizonY,
    );
  }

  static void _resetEngine(PpEngine e) {
    e.pix.fillRange(0, e.pix.length, 0);
    e.zb.fillRange(0, e.zb.length, -1e9);
    e.ground.fillRange(0, e.ground.length, 0);
    e.groundZ.fillRange(0, e.groundZ.length, -1e9);
    e.kinds.fillRange(0, e.kinds.length, 0);
    e.shadowMask.fillRange(0, e.shadowMask.length, 0);
    e.staticShadow.fillRange(0, e.staticShadow.length, 0);
    e.tufts.clear();
    e.leaves.clear();
    e.glints.clear();
    e.glintColour = 0;
    e.pendingShadows.clear();
    for (var i = 0; i < e.GRASS.length; i++) {
      final g = e.GRASS[i];
      e.tuftLit[i] = e.rgb(g[0], g[1], g[2]);
      e.tuftDark[i] = e.rgb(g[0] * 0.54, g[1] * 0.52, g[2] * 0.72);
    }
  }

  static void _paintSkyAndHorizon({
    required PpEngine iso,
    required TownLight light,
    required int horizonY,
    required TownTimeBlock block,
    required Uint8List glowMask,
  }) {
    final w = iso.W;
    final (List<int> hi, List<int> lo) = switch (block) {
      TownTimeBlock.morning => (const [114, 174, 224], const [252, 222, 184]),
      TownTimeBlock.midday => (const [58, 142, 220], const [174, 218, 246]),
      TownTimeBlock.afternoon => (const [88, 154, 212], const [248, 210, 146]),
      TownTimeBlock.evening => (const [62, 54, 122], const [242, 148, 108]),
      TownTimeBlock.night => (const [12, 16, 46], const [42, 48, 104]),
    };

    final double sunX = switch (block) {
      TownTimeBlock.morning => w * 0.20,
      TownTimeBlock.midday => w * 0.50,
      TownTimeBlock.afternoon => w * 0.78,
      TownTimeBlock.evening => w * 0.80,
      TownTimeBlock.night => w * 0.82,
    };
    final double sunY = switch (block) {
      TownTimeBlock.morning => horizonY * 0.34,
      TownTimeBlock.midday => horizonY * 0.28,
      TownTimeBlock.afternoon => horizonY * 0.36,
      TownTimeBlock.evening => math.max(10.0, horizonY - 12.0),
      TownTimeBlock.night => math.max(10.0, horizonY * 0.34),
    };

    const steps = 7;
    for (var iy = 0; iy < horizonY; iy++) {
      final t = ((iy + 0.5) / math.max(1, horizonY)).clamp(0.0, 1.0);
      for (var ix = 0; ix < w; ix++) {
        final i = iy * w + ix;
        final q =
            (t * steps + (iso.bayerAt(ix, iy) - 0.5) * 0.9).floor().clamp(
              0,
              steps,
            ) /
            steps;
        var c = iso.rgb(
          hi[0] + (lo[0] - hi[0]) * q,
          hi[1] + (lo[1] - hi[1]) * q,
          hi[2] + (lo[2] - hi[2]) * q,
        );

        if (block == TownTimeBlock.night) {
          final h = iso.hash(ix * 3.0, iy * 7.0);
          if (h > 0.990) c = iso.rgb(220, 224, 250);
          if (h > 0.996) c = iso.rgb(255, 255, 255);
        }

        final dx = ix + 0.5 - sunX;
        final dy = iy + 0.5 - sunY;
        final r2 = dx * dx + dy * dy;
        if (block == TownTimeBlock.night) {
          if (r2 < 28) {
            final bx = dx + 2.5;
            final by = dy + 1.8;
            if (bx * bx + by * by > 22) {
              c = iso.rgb(246, 244, 226);
            }
          } else if (r2 < 60 && iso.bayerAt(ix, iy) > 0.62) {
            c = _mixColor(iso, c, iso.rgb(150, 156, 210), 0.38);
          }
        } else if (block == TownTimeBlock.evening) {
          if (r2 < 26) {
            c = iso.rgb(255, 224, 152);
          } else if (r2 < 72 && iso.bayerAt(ix, iy) > 0.48) {
            c = _mixColor(iso, c, iso.rgb(252, 168, 114), 0.5);
          }
        } else {
          if (r2 < 22) {
            c = iso.rgb(255, 250, 220);
          } else if (r2 < 56 && iso.bayerAt(ix, iy) > 0.52) {
            c = _mixColor(iso, c, iso.rgb(255, 242, 192), 0.46);
          }
        }

        if (block != TownTimeBlock.night && iy > 4 && iy < horizonY - 10) {
          final n = iso.noise(ix * 0.045 + 3.0, iy * 0.18);
          if (n > 0.60) {
            final lit = iso.noise(ix * 0.09, iy * 0.30) > 0.48;
            final cloudCol = block == TownTimeBlock.evening
                ? iso.rgb(250, 190, 170)
                : iso.rgb(252, 253, 255);
            c = _mixColor(iso, c, cloudCol, lit ? 0.72 : 0.46);
          }
        }

        // Distant Caribbean headland / mountain silhouette along the western horizon.
        final farTop =
            horizonY -
            10.5 +
            iso.noise(ix * 0.032 + 2.0, 1.5) * 7.5 +
            iso.noise(ix * 0.11, 4.0) * 2.0;
        final nearTop =
            horizonY -
            6.0 +
            iso.noise(ix * 0.048 + 9.0, 3.2) * 6.0 +
            iso.noise(ix * 0.14, 7.0) * 1.5;

        if (iy >= nearTop && ix < w * 0.68) {
          final ramp = iso.rampOf(const [72, 120, 92]);
          final idx =
              (2.1 +
                      iso.noise(ix * 0.26, iy * 0.4) * 0.8 +
                      (iso.bayerAt(ix, iy) - 0.5) * 0.45)
                  .floor()
                  .clamp(0, 4);
          c = light.apply(ramp[idx]);
        } else if (iy >= farTop && ix < w * 0.82) {
          final ramp = iso.rampOf(const [96, 138, 126]);
          final idx =
              (2.2 +
                      iso.noise(ix * 0.22, iy * 0.35) * 0.6 +
                      (iso.bayerAt(ix, iy) - 0.5) * 0.45)
                  .floor()
                  .clamp(0, 4);
          c = light.apply(ramp[idx]);
        }

        iso.pix[i] = c;
        glowMask[i] = 1;
      }
    }
  }

  static double _coastV(
    double u, {
    required bool hasCoast,
    required double minCoastalNodeV,
  }) {
    if (!hasCoast) {
      return -34.0 + math.sin(u * 0.2) * 1.6;
    }
    return minCoastalNodeV -
        3.6 +
        math.sin(u * 0.24) * 2.1 +
        (u > 2.0 ? (u - 2.0) * 0.55 : 0.0);
  }

  static void _paintGroundPlane({
    required PpEngine iso,
    required PpBuild build,
    required TownLayout layout,
    required int horizonY,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
    required List<_UvSeg> segs,
    required Map<String, ({double x, double y, double u, double v})>
    buildingLots,
    required List<num> waterPix,
  }) {
    final w = iso.W;
    final h = iso.H;
    final beachUv = nodeUvs['node_town_beach'];
    final fortUv = nodeUvs['node_town_fort'];
    final squareUv = nodeUvs['node_town_square'];
    final parkUv = nodeUvs['node_town_park'];

    final hasCoast = beachUv != null || fortUv != null;
    final minCoastalNodeV = math.min(
      fortUv?.v ?? double.infinity,
      beachUv?.v ?? double.infinity,
    );

    final laneMarkCol = iso.rgb(232, 206, 128);
    final crosswalkCol = iso.rgb(238, 232, 216);
    iso.glintColour = iso.rgb(240, 252, 255);

    // Precompute building aprons connecting doors to nearest street node.
    final aprons =
        <
          ({
            double au,
            double av,
            double bu,
            double bv,
            double len,
            double du,
            double dv,
          })
        >[];
    for (final b in layout.buildings) {
      if (b.id == 'town_park' ||
          b.id == 'town_beach' ||
          b.id == 'town_fort' ||
          b.id == 'town_square') {
        continue;
      }
      final nuv = nodeUvs[b.nodeId];
      final luv = buildingLots[b.id];
      if (nuv == null || luv == null) continue;
      final du = nuv.u - luv.u;
      final dv = nuv.v - luv.v;
      final len = math.sqrt(du * du + dv * dv);
      if (len <= 1e-4) continue;
      aprons.add((
        au: luv.u,
        av: luv.v,
        bu: nuv.u,
        bv: nuv.v,
        len: len,
        du: du / len,
        dv: dv / len,
      ));
    }

    for (var iy = horizonY; iy < h; iy++) {
      final row = iy * w;
      for (var ix = 0; ix < w; ix++) {
        final i = row + ix;
        final g = iso.unproject(ix + 0.5, iy + 0.5);
        final uv = TownLayoutProjection.worldToUv(g.x, g.y);
        final u = uv.u;
        final v = uv.v;

        final d = (g.x + g.y) / iso.R2 * iso.COS;
        iso.ground[i] = 1;
        iso.zb[i] = d;
        iso.groundZ[i] = d;

        final coast = _coastV(
          u,
          hasCoast: hasCoast,
          minCoastalNodeV: minCoastalNodeV,
        );
        final sd = coast - v;

        if (sd > 0) {
          iso.kinds[i] = kindWater;
          waterPix.addAll([i, u, v, sd]);
          final depthT =
              (0.84 -
                      (sd / 10.5).clamp(0.0, 0.72) +
                      (iso.noise(u * 0.45, v * 0.45) - 0.5) * 0.24)
                  .clamp(0.05, 0.95);
          iso.pix[i] = build.toneOf(build.C.sea, depthT, ix, iy);
          if (sd > 1.2 && iso.hash(ix * 3.0, iy * 5.0) > 0.964) {
            iso.glints.add(
              Glint(
                i: i,
                ix: ix,
                iy: iy,
                phase: iso.hash(ix * 7.0, iy * 11.0) * 6.283,
              ),
            );
          }
          continue;
        }

        // Streets & intersections in world (u, v).
        var minNodeDist = double.infinity;
        for (final np in nodeUvs.values) {
          final du = u - np.u;
          final dv = v - np.v;
          final dist = math.sqrt(du * du + dv * dv);
          if (dist < minNodeDist) minNodeDist = dist;
        }

        var minSegDist = double.infinity;
        var nearestAlong = 0.0;
        var nearestSegLen = 1.0;
        var nearestPerp = 0.0;
        var nearestCrosswalk = false;
        for (final seg in segs) {
          if (u < seg.minU || u > seg.maxU || v < seg.minV || v > seg.maxV) {
            continue;
          }
          final ru = u - seg.au;
          final rv = v - seg.av;
          final proj = (ru * seg.du + rv * seg.dv).clamp(0.0, seg.len);
          final cu = seg.au + seg.du * proj;
          final cv = seg.av + seg.dv * proj;
          final du = u - cu;
          final dv = v - cv;
          final dist = math.sqrt(du * du + dv * dv);
          if (dist < minSegDist) {
            minSegDist = dist;
            nearestAlong = proj;
            nearestSegLen = seg.len;
            nearestPerp = ru * (-seg.dv) + rv * seg.du;
            nearestCrosswalk = seg.isCrosswalkZone;
          }
        }

        final rd = math.min(minSegDist, minNodeDist);
        if (rd < 0.88) {
          iso.kinds[i] = kindRoad;
          var col = build.toneOf(
            build.C.asphalt,
            0.25 + iso.noise(u * 1.4, v * 1.4) * 0.5,
            ix,
            iy,
          );
          final inCrosswalk =
              nearestCrosswalk &&
              minNodeDist > 1.0 &&
              minNodeDist < 1.9 &&
              minSegDist < 0.68;
          if (inCrosswalk && ((nearestPerp * 5.0).floor().abs() % 2 == 0)) {
            col = crosswalkCol;
          } else if (minNodeDist > 1.15 &&
              minSegDist < 0.14 &&
              nearestAlong > 1.0 &&
              nearestAlong < nearestSegLen - 1.0 &&
              ((nearestAlong * 1.6).floor() % 2 == 0)) {
            col = laneMarkCol;
          }
          iso.pix[i] = col;
          continue;
        }
        if (rd < 1.06) {
          iso.kinds[i] = kindRoad;
          iso.pix[i] = iso.rgb(
            build.C.stone[0] * 0.88,
            build.C.stone[1] * 0.88,
            build.C.stone[2] * 0.88,
          );
          continue;
        }
        if (rd < 1.58) {
          iso.kinds[i] = kindRoad;
          final seam = ((u * 1.6).floor() + (v * 1.6).floor()) % 4 == 0
              ? -0.14
              : 0.0;
          iso.pix[i] = build.toneOf(
            build.C.pave,
            0.46 + iso.noise(u * 1.6, v * 1.6) * 0.34 + seam,
            ix,
            iy,
          );
          continue;
        }

        // Cobblestone Central Plaza around node_town_square.
        if (squareUv != null) {
          final su = (u - squareUv.u).abs();
          final sv = (v - (squareUv.v - 0.5)).abs();
          final plazaR = math.max(su / 4.2, sv / 3.9);
          if (plazaR <= 1.0) {
            iso.kinds[i] = kindRoad;
            if (plazaR > 0.88) {
              iso.pix[i] = build.toneOf(build.C.path, 0.45, ix, iy);
            } else {
              final tile = ((u * 2.0).floor() + (v * 2.0).floor()).isEven
                  ? 0.58
                  : 0.38;
              iso.pix[i] = build.toneOf(
                build.C.pave,
                tile + (iso.noise(u * 2.2, v * 2.2) - 0.5) * 0.24,
                ix,
                iy,
              );
            }
            continue;
          }
        }

        // Rocky limestone fort bluff around node_town_fort.
        if (fortUv != null) {
          final fu = u - fortUv.u;
          final fv = v - (fortUv.v - 0.3);
          final fd = math.sqrt(fu * fu + fv * fv);
          if (fd < 4.6) {
            iso.kinds[i] = kindRoad;
            iso.pix[i] = build.toneOf(
              build.C.pave,
              0.30 + iso.noise(u * 1.8, v * 1.8) * 0.36,
              ix,
              iy,
            );
            continue;
          }
        }

        // Golden sandy beach strip & cove around node_town_beach.
        final nearBeachCove =
            beachUv != null &&
            ((u - beachUv.u) * (u - beachUv.u) +
                    (v - beachUv.v) * (v - beachUv.v)) <
                6.2 * 6.2;
        if (sd > -4.2 || nearBeachCove) {
          iso.kinds[i] = kindSand;
          final sandT =
              0.38 +
              iso.noise(u * 1.2, v * 1.2) * 0.52 +
              (sd > -0.9 ? -0.14 : 0.0);
          iso.pix[i] = build.toneOf(build.C.sand, sandT, ix, iy);
          continue;
        }

        // Paved entryway apron under each building lot.
        var onApron = false;
        for (final ap in aprons) {
          final ru = u - ap.au;
          final rv = v - ap.av;
          final proj = (ru * ap.du + rv * ap.dv).clamp(0.0, ap.len);
          final du = u - (ap.au + ap.du * proj);
          final dv = v - (ap.av + ap.dv * proj);
          if (du * du + dv * dv < 0.72 * 0.72) {
            onApron = true;
            break;
          }
        }
        if (onApron) {
          iso.kinds[i] = kindRoad;
          iso.pix[i] = build.toneOf(
            build.C.pave,
            0.42 + iso.noise(u * 2.0, v * 2.0) * 0.28,
            ix,
            iy,
          );
          continue;
        }

        // Winding sandy footpath inside town_park.
        if (parkUv != null) {
          final pu = u - parkUv.u;
          final pv = v - (parkUv.v - 0.6);
          if (pu * pu + pv * pv < 3.6 * 3.6 &&
              (pu - math.sin(pv * 1.2) * 0.9).abs() < 0.55) {
            iso.kinds[i] = kindSand;
            iso.pix[i] = build.toneOf(
              build.C.path,
              0.42 + iso.noise(u * 2.0, v * 2.0) * 0.35,
              ix,
              iy,
            );
            continue;
          }
        }

        // Tropical park & yard grass with KIND_GRASS for iso.growGrass().
        iso.kinds[i] = iso.KIND_GRASS;
        final n = iso.noise(u * 0.5, v * 0.5);
        final gIdx = ((n * 3.4) + (iso.bayerAt(ix, iy) - 0.5) * 0.9)
            .floor()
            .clamp(0, iso.GRASS.length - 1);
        final gCol = iso.GRASS[gIdx];
        iso.pix[i] = iso.rgb(gCol[0], gCol[1], gCol[2]);
      }
    }
  }

  static void _build3dBuilding({
    required PpEngine iso,
    required PpBuild build,
    required TownBuilding building,
    required ({double x, double y, double u, double v}) lot,
    required bool isOpen,
    required bool isDark,
    required TownWorldSpritePack? worldSprites,
    required TownPack? pack,
    required Uint8List glowMask,
    required List<({double x, double y, double z})> fortFlagPoles,
    required List<({double x, double y, double z})> fountainTops,
    required List<({double x, double y, double u, double v})> openDoorGlows,
  }) {
    final cx = lot.x;
    final cy = lot.y;
    final litWin = isOpen && isDark;

    List<num> toneWall(List<num> c) =>
        isOpen ? c : [c[0] * 0.60 + 62, c[1] * 0.62 + 64, c[2] * 0.68 + 70];

    void drawWindow(
      String face,
      double at,
      double ca,
      double cz,
      double ww,
      double wh,
    ) {
      if (!isOpen) {
        // Closed dark wooden slatted shutters.
        final shutter = iso.rgb(82, 56, 36);
        final slat = iso.rgb(54, 36, 22);
        build.onWall(
          face,
          at,
          ca - ww * 0.5,
          ca + ww * 0.5,
          cz - wh * 0.5,
          cz + wh * 0.5,
          shutter,
        );
        build.onWall(
          face,
          at + 0.01,
          ca - ww * 0.45,
          ca + ww * 0.45,
          cz - 0.06,
          cz + 0.04,
          slat,
        );
        return;
      }
      final zSnap = litWin ? Float32List.fromList(iso.zb) : null;
      build.windowOn(
        face,
        at,
        ca,
        cz,
        ww,
        wh,
        build.C.white,
        build.C.glass,
        litWin,
      );
      if (zSnap != null) {
        _markGlowFromDiff(iso, zSnap, glowMask);
      }
    }

    void drawDoor(String face, double at, double ca, double dw, double dh) {
      final doorCol = isOpen
          ? iso.rampOf(build.C.wood)[2]
          : iso.rampOf(build.C.woodD)[1];
      build.onWall(face, at, ca - dw * 0.5, ca + dw * 0.5, 0.0, dh, doorCol);
      if (isOpen) {
        build.onWall(
          face,
          at + 0.01,
          ca + dw * 0.25,
          ca + dw * 0.35,
          dh * 0.44,
          dh * 0.52,
          iso.rgb(240, 208, 96),
        );
      }
    }

    void drawAwning(
      double x0,
      double x1,
      double yAt,
      double depth,
      double zTop,
      List<num> stripeA,
      List<num> stripeB,
    ) {
      final step = build.ST;
      for (num a = x0; a <= x1; a += step) {
        for (num t = 0; t <= depth; t += step) {
          final stripe = ((a - x0) * 3.2).floor().isEven ? stripeA : stripeB;
          iso.plot(
            a,
            yAt + t,
            zTop - t * 0.55,
            iso.rampOf(toneWall(stripe))[t > depth * 0.85 ? 2 : 3],
          );
        }
      }
      for (num a = x0; a <= x1; a += 0.35) {
        iso.castShadow(a, yAt + depth * 0.5, zTop - 0.2, 0.25);
      }
    }

    void addPadlock(double px, double py, double pz) {
      if (isOpen) return;
      if (worldSprites != null) {
        final lock = worldSprites.sprite('prop_padlock', height: 7);
        if (lock != null) {
          final p = iso.project(px, py, pz);
          _blitWorldSprite(
            iso: iso,
            sprite: lock,
            cx: p.sx.round(),
            baseY: p.sy.round() + 2,
            depth: p.d + 0.6,
          );
          return;
        }
      }
      // Crisp 3D brass padlock fallback.
      build.block(
        px - 0.22,
        py - 0.14,
        pz,
        px + 0.22,
        py + 0.14,
        pz + 0.36,
        const [230, 168, 36],
      );
      iso.sphere(px, py, pz + 0.42, 0.14, const [210, 210, 218], 'solid');
    }

    void recordDoorGlow(double dx, double dy) {
      if (!isOpen) return;
      final uv = TownLayoutProjection.worldToUv(dx, dy);
      openDoorGlows.add((x: dx, y: dy, u: uv.u, v: uv.v));
    }

    switch (building.id) {
      case 'family_house':
        const hx = 1.4, hy = 1.1, hz = 2.0;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.peach),
        );
        build.gable(
          cx - hx - 0.18,
          cy - hy - 0.18,
          cx + hx + 0.18,
          cy + hy + 0.18,
          hz,
          0.95,
          toneWall(const [204, 134, 72]),
          toneWall(build.C.peach),
        );
        // Covered front wooden porch with 2 posts & railing.
        build.fastBlock(
          cx - 1.1,
          cy + hy,
          0,
          cx + 1.1,
          cy + hy + 0.65,
          0.16,
          toneWall(build.C.wood),
        );
        build.fastBlock(
          cx - 1.15,
          cy + hy,
          1.25,
          cx + 1.15,
          cy + hy + 0.68,
          1.38,
          toneWall(const [204, 134, 72]),
        );
        for (final px in [cx - 0.95, cx + 0.95]) {
          build.fastBlock(
            px - 0.07,
            cy + hy + 0.52,
            0.16,
            px + 0.07,
            cy + hy + 0.64,
            1.25,
            toneWall(build.C.woodD),
          );
        }
        drawDoor('y', cy + hy, cx + 0.25, 0.62, 1.15);
        drawWindow('y', cy + hy, cx - 0.65, 1.05, 0.55, 0.55);
        drawWindow('x', cx + hx, cy - 0.2, 1.05, 0.55, 0.55);
        build.bush(cx - hx - 0.45, cy + 0.5, 0.34, const [242, 194, 78]);
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.8);
        recordDoorGlow(cx + 0.25, cy + hy + 0.75);
        addPadlock(cx + 0.25, cy + hy + 0.85, 0.2);

      case 'home':
        const hx = 1.3, hy = 1.05, hz = 1.9;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.teal),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.white),
        );
        build.fastBlock(
          cx - 0.35,
          cy + hy,
          0,
          cx + 0.45,
          cy + hy + 0.45,
          0.14,
          build.C.stone,
        );
        drawDoor('y', cy + hy, cx + 0.05, 0.60, 1.18);
        drawWindow('y', cy + hy, cx - 0.72, 1.05, 0.52, 0.55);
        drawWindow('x', cx + hx, cy - 0.15, 1.05, 0.52, 0.55);
        build.bush(cx + hx + 0.4, cy - 0.35, 0.32, const [96, 156, 72]);
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx + 0.05, cy + hy + 0.55);
        addPadlock(cx + 0.05, cy + hy + 0.65, 0.2);

      case 'grocery_store':
      case 'corner_shop':
        const hx = 1.5, hy = 1.15, hz = 2.0;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.yellow),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.white),
        );
        build.onWall(
          'y',
          cy + hy,
          cx - 1.25,
          cx + 1.25,
          1.62,
          1.92,
          iso.rampOf(toneWall(build.C.orange))[3],
        );
        drawDoor('y', cy + hy, cx, 0.68, 1.22);
        drawWindow('y', cy + hy, cx - 0.92, 1.02, 0.62, 0.58);
        drawWindow('y', cy + hy, cx + 0.92, 1.02, 0.62, 0.58);
        drawAwning(
          cx - 1.45,
          cx + 1.45,
          cy + hy,
          0.62,
          1.52,
          build.C.orange,
          build.C.white,
        );
        // Fruit crates outside.
        build.fastBlock(
          cx - 1.35,
          cy + hy + 0.28,
          0,
          cx - 0.85,
          cy + hy + 0.72,
          0.32,
          toneWall(build.C.wood),
        );
        iso.sphere(cx - 1.1, cy + hy + 0.5, 0.38, 0.11, const [
          242,
          148,
          42,
        ], 'solid');
        build.fastBlock(
          cx + 0.75,
          cy + hy + 0.28,
          0,
          cx + 1.25,
          cy + hy + 0.72,
          0.32,
          toneWall(build.C.wood),
        );
        iso.sphere(cx + 1.0, cy + hy + 0.5, 0.38, 0.11, const [
          124,
          186,
          62,
        ], 'solid');
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx, cy + hy + 0.75);
        addPadlock(cx, cy + hy + 0.85, 0.2);

      case 'diner':
        const hx = 1.45, hy = 1.1, hz = 1.9;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(const [232, 178, 118]),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.white),
        );
        drawDoor('y', cy + hy, cx - 0.5, 0.62, 1.2);
        drawWindow('y', cy + hy, cx + 0.55, 1.04, 0.86, 0.62);
        drawAwning(
          cx - 1.35,
          cx + 1.35,
          cy + hy,
          0.56,
          1.48,
          build.C.teal,
          build.C.yellow,
        );
        // Sidewalk cafe table + umbrella.
        iso.capsule(
          [cx + 0.85, cy + hy + 0.8, 0],
          [cx + 0.85, cy + hy + 0.8, 0.55],
          0.05,
          0.05,
          (_) => build.C.dark,
          'solid',
        );
        iso.sphere(
          cx + 0.85,
          cy + hy + 0.8,
          0.58,
          0.32,
          toneWall(build.C.white),
          'solid',
        );
        iso.sphere(
          cx + 0.85,
          cy + hy + 0.8,
          1.25,
          0.52,
          toneWall(build.C.orange),
          'solid',
        );
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx - 0.5, cy + hy + 0.6);
        addPadlock(cx - 0.5, cy + hy + 0.85, 0.2);

      case 'town_square':
        // Tiered 3D octagonal stone fountain at center + 2 benches + 2 shade trees.
        build.fastBlock(
          cx - 0.85,
          cy - 0.85,
          0,
          cx + 0.85,
          cy + 0.85,
          0.36,
          toneWall(build.C.stone),
          isOpen ? build.C.pond.last : build.C.grey,
        );
        build.fastBlock(
          cx - 0.32,
          cy - 0.32,
          0.36,
          cx + 0.32,
          cy + 0.32,
          1.05,
          toneWall(build.C.stone),
        );
        build.fastBlock(
          cx - 0.45,
          cy - 0.45,
          1.05,
          cx + 0.45,
          cy + 0.45,
          1.22,
          toneWall(build.C.white),
        );
        iso.sphere(
          cx,
          cy,
          1.38,
          0.20,
          isOpen ? build.C.pond.last : build.C.grey,
          'gloss',
        );
        if (isOpen) {
          fountainTops.add((x: cx, y: cy, z: 1.55));
        }
        // 2 wooden plaza benches.
        build.fastBlock(
          cx - 1.9,
          cy + 0.4,
          0.24,
          cx - 1.15,
          cy + 0.75,
          0.34,
          toneWall(build.C.wood),
        );
        build.fastBlock(
          cx + 1.15,
          cy + 0.4,
          0.24,
          cx + 1.9,
          cy + 0.75,
          0.34,
          toneWall(build.C.wood),
        );
        // 2 corner shade trees with captured swaying leaves.
        iso.growTree(cx - 1.75, cy - 1.45, 0.46, 120, 401);
        iso.growTree(cx + 1.75, cy - 1.35, 0.42, 110, 809);
        build.shadowBox(cx - 0.85, cy - 0.85, cx + 0.85, cy + 0.85, 1.4);
        addPadlock(cx, cy + 1.0, 0.15);

      case 'town_park':
        // 3 layered tropical trees (including flamboyan) + park bench + flowering bushes.
        iso.growTree(cx - 1.2, cy - 1.0, 0.50, 140, 211);
        iso.growTree(cx + 1.3, cy - 0.9, 0.44, 120, 523);
        // Flamboyan red-orange crown tree.
        iso.capsule(
          [cx + 0.1, cy - 1.5, 0],
          [cx + 0.1, cy - 1.5, 1.35],
          0.16,
          0.11,
          (_) => iso.BARK,
          'rough',
        );
        iso.sphere(
          cx + 0.1,
          cy - 1.5,
          1.75,
          0.72,
          toneWall(const [240, 172, 62]),
          'rough',
        );
        build.fastBlock(
          cx - 0.55,
          cy + 0.75,
          0.22,
          cx + 0.45,
          cy + 1.1,
          0.32,
          toneWall(build.C.wood),
        );
        build.bush(cx - 1.35, cy + 0.85, 0.34, const [188, 148, 224]);
        build.bush(cx + 1.25, cy + 0.75, 0.30, build.C.leaf);
        iso.castShadow(cx + 0.1, cy - 1.5, 1.5, 0.75);
        addPadlock(cx, cy + 1.2, 0.15);

      case 'bus_stop':
        // 3D coastal bus stop shelter + slanted teal canopy + bench + yellow sign.
        build.fastBlock(
          cx - 0.9,
          cy - 0.65,
          0,
          cx + 0.9,
          cy - 0.50,
          1.35,
          toneWall(const [160, 200, 224]),
        );
        build.fastBlock(
          cx - 1.0,
          cy - 0.75,
          1.35,
          cx + 1.0,
          cy + 0.35,
          1.50,
          toneWall(build.C.teal),
        );
        for (final px in [cx - 0.85, cx + 0.80]) {
          build.fastBlock(
            px,
            cy + 0.22,
            0,
            px + 0.08,
            cy + 0.30,
            1.35,
            build.C.dark,
          );
        }
        build.fastBlock(
          cx - 0.7,
          cy - 0.42,
          0.28,
          cx + 0.7,
          cy - 0.10,
          0.38,
          toneWall(build.C.wood),
        );
        // Yellow bus-stop signpost.
        iso.capsule(
          [cx + 1.25, cy + 0.35, 0],
          [cx + 1.25, cy + 0.35, 1.45],
          0.06,
          0.05,
          (_) => build.C.dark,
          'solid',
        );
        iso.sphere(
          cx + 1.25,
          cy + 0.35,
          1.52,
          0.18,
          toneWall(build.C.yellow),
          'solid',
        );
        build.shadowBox(cx - 1.0, cy - 0.75, cx + 1.0, cy + 0.35, 1.5);
        addPadlock(cx, cy + 0.55, 0.15);

      case 'town_beach':
        // 3 leaning coconut palms + 2 colorful striped umbrellas + beach towels.
        build.palm(cx - 1.4, cy - 0.8, 2.5, 0.65, 3);
        build.palm(cx + 1.35, cy - 0.5, 2.1, -0.45, 7);
        build.palm(cx + 0.1, cy - 1.35, 2.3, 0.35, 11);
        for (final umb in [
          (ux: cx - 0.45, uy: cy + 0.45, col: build.C.orange),
          (ux: cx + 0.85, uy: cy + 0.65, col: build.C.teal),
        ]) {
          iso.capsule(
            [umb.ux, umb.uy, 0],
            [umb.ux, umb.uy, 1.2],
            0.05,
            0.05,
            (_) => build.C.white,
            'solid',
          );
          iso.sphere(umb.ux, umb.uy, 1.28, 0.55, toneWall(umb.col), 'solid');
          iso.castShadow(umb.ux, umb.uy, 1.0, 0.55);
          // Beach towel on sand.
          build.fastBlock(
            umb.ux - 0.35,
            umb.uy + 0.35,
            0,
            umb.ux + 0.25,
            umb.uy + 0.95,
            0.05,
            toneWall(build.C.yellow),
          );
        }
        addPadlock(cx, cy + 0.95, 0.15);

      case 'town_fort':
        // Old San Juan / El Morro sandstone fort: thick walls, merlons, garita, gate, flag pole.
        const hx = 1.6, hy = 1.3, hz = 2.05;
        final fortCol = toneWall(build.C.fort);
        build.fastBlock(cx - hx, cy - hy, 0, cx + hx, cy + hy, hz, fortCol);
        // Merlons along +y and +x parapets.
        for (var a = cx - hx; a <= cx + hx - 0.35; a += 0.65) {
          build.fastBlock(
            a,
            cy + hy - 0.24,
            hz,
            a + 0.32,
            cy + hy,
            hz + 0.36,
            fortCol,
          );
        }
        for (var b = cy - hy; b <= cy + hy - 0.35; b += 0.65) {
          build.fastBlock(
            cx + hx - 0.24,
            b,
            hz,
            cx + hx,
            b + 0.32,
            hz + 0.36,
            fortCol,
          );
        }
        // Cylindrical corner garita (sentry turret) overlooking the sea.
        final gx = cx + hx - 0.12;
        final gy = cy - hy + 0.12;
        iso.capsule(
          [gx, gy, hz],
          [gx, gy, hz + 0.92],
          0.42,
          0.40,
          (_) => fortCol,
          'rough',
        );
        iso.sphere(gx, gy, hz + 1.02, 0.42, fortCol, 'rough');
        // Arched wooden gate on +y wall.
        build.onWall(
          'y',
          cy + hy,
          cx - 0.40,
          cx + 0.40,
          0,
          1.15,
          iso.rampOf(build.C.woodD)[1],
        );
        // Flagpole on fort roof.
        final fpX = cx - 0.45;
        final fpY = cy - 0.35;
        iso.capsule(
          [fpX, fpY, hz],
          [fpX, fpY, hz + 1.85],
          0.05,
          0.04,
          (_) => build.C.white,
          'solid',
        );
        if (isOpen) {
          fortFlagPoles.add((x: fpX, y: fpY, z: hz + 1.85));
        }
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.45);
        addPadlock(cx, cy + hy + 0.4, 0.2);

      case 'clothing_shop':
        const hx = 1.35, hy = 1.05, hz = 2.0;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.lilac),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.white),
        );
        drawDoor('y', cy + hy, cx - 0.45, 0.58, 1.2);
        drawWindow('y', cy + hy, cx + 0.55, 1.05, 0.65, 0.62);
        drawAwning(
          cx - 1.25,
          cx + 1.25,
          cy + hy,
          0.55,
          1.52,
          build.C.pink,
          build.C.white,
        );
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx - 0.45, cy + hy + 0.65);
        addPadlock(cx - 0.45, cy + hy + 0.85, 0.2);

      case 'pharmacy':
        const hx = 1.35, hy = 1.05, hz = 2.0;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(const [222, 240, 226]),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.green),
        );
        drawDoor('y', cy + hy, cx - 0.45, 0.58, 1.18);
        drawWindow('y', cy + hy, cx + 0.55, 0.96, 0.62, 0.56);
        // Green cross emblem.
        final crossCol = iso.rampOf(toneWall(build.C.green))[3];
        build.onWall('y', cy + hy, cx - 0.14, cx + 0.14, 1.48, 1.62, crossCol);
        build.onWall('y', cy + hy, cx - 0.06, cx + 0.06, 1.36, 1.74, crossCol);
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx - 0.45, cy + hy + 0.65);
        addPadlock(cx - 0.45, cy + hy + 0.85, 0.2);

      case 'clinic':
        const hx = 1.5, hy = 1.1, hz = 2.5;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.white),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(const [126, 186, 226]),
        );
        // Entrance portico columns.
        build.fastBlock(
          cx - 0.65,
          cy + hy,
          1.25,
          cx + 0.65,
          cy + hy + 0.45,
          1.42,
          toneWall(const [126, 186, 226]),
        );
        for (final px in [cx - 0.55, cx + 0.48]) {
          build.fastBlock(
            px,
            cy + hy + 0.35,
            0,
            px + 0.1,
            cy + hy + 0.44,
            1.25,
            toneWall(build.C.white),
          );
        }
        drawDoor('y', cy + hy, cx, 0.62, 1.15);
        drawWindow('y', cy + hy, cx - 0.95, 1.82, 0.48, 0.48);
        drawWindow('y', cy + hy, cx + 0.95, 1.82, 0.48, 0.48);
        // Teal medical cross emblem.
        final medCol = iso.rampOf(toneWall(build.C.teal))[3];
        build.onWall('y', cy + hy, cx - 0.16, cx + 0.16, 1.82, 1.98, medCol);
        build.onWall('y', cy + hy, cx - 0.07, cx + 0.07, 1.68, 2.12, medCol);
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx, cy + hy + 0.6);
        addPadlock(cx, cy + hy + 0.85, 0.2);

      case 'bank':
        const hx = 1.5, hy = 1.1, hz = 2.4;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.stone),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.pave.first),
        );
        // Front steps & 3 columns.
        build.fastBlock(
          cx - 0.95,
          cy + hy,
          0,
          cx + 0.95,
          cy + hy + 0.45,
          0.18,
          toneWall(build.C.stone),
        );
        for (final px in [cx - 0.78, cx, cx + 0.78]) {
          build.fastBlock(
            px - 0.08,
            cy + hy + 0.22,
            0.18,
            px + 0.08,
            cy + hy + 0.38,
            1.95,
            toneWall(build.C.white),
          );
        }
        drawDoor('y', cy + hy, cx, 0.56, 1.25);
        drawWindow('x', cx + hx, cy - 0.35, 1.35, 0.48, 0.85);
        drawWindow('x', cx + hx, cy + 0.35, 1.35, 0.48, 0.85);
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx, cy + hy + 0.65);
        addPadlock(cx, cy + hy + 0.85, 0.2);

      case 'garage':
        const hx = 1.45, hy = 1.15, hz = 1.9;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(const [188, 194, 204]),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.grey),
        );
        // Orange/yellow service stripe.
        build.onWall(
          'y',
          cy + hy,
          cx - hx + 0.06,
          cx + hx - 0.06,
          1.45,
          1.66,
          iso.rampOf(toneWall(build.C.orange))[3],
        );
        // Wide dark roll-up bay door.
        build.onWall(
          'y',
          cy + hy,
          cx - 0.85,
          cx + 0.85,
          0,
          1.22,
          iso.rgb(48, 52, 62),
        );
        for (var rz = 0.25; rz < 1.15; rz += 0.28) {
          build.onWall(
            'y',
            cy + hy + 0.01,
            cx - 0.82,
            cx + 0.82,
            rz,
            rz + 0.06,
            iso.rgb(74, 78, 92),
          );
        }
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
        recordDoorGlow(cx, cy + hy + 0.6);
        addPadlock(cx, cy + hy + 0.85, 0.2);

      case 'workplace':
        const hx = 1.45, hy = 1.1, hz = 3.1;
        build.fastBlock(
          cx - hx,
          cy - hy,
          0,
          cx + hx,
          cy + hy,
          hz,
          toneWall(const [174, 184, 198]),
        );
        build.flatRoof(
          cx - hx,
          cy - hy,
          cx + hx,
          cy + hy,
          hz,
          toneWall(build.C.stone),
        );
        // Rooftop AC unit.
        build.fastBlock(
          cx - 0.5,
          cy - 0.4,
          hz + 0.14,
          cx + 0.3,
          cy + 0.3,
          hz + 0.56,
          toneWall(build.C.grey),
        );
        drawDoor('y', cy + hy, cx, 0.62, 1.15);
        for (final wz in [1.45, 2.35]) {
          drawWindow('y', cy + hy, cx - 0.72, wz, 0.46, 0.48);
          drawWindow('y', cy + hy, cx + 0.72, wz, 0.46, 0.48);
          drawWindow('x', cx + hx, cy - 0.2, wz, 0.46, 0.48);
        }
        build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.4);
        recordDoorGlow(cx, cy + hy + 0.6);
        addPadlock(cx, cy + hy + 0.85, 0.2);

      default:
        final kind = _classifyBuildingKind(building, pack);
        if (kind == TownRoomArchetype.plaza) {
          build.fastBlock(
            cx - 0.85,
            cy - 0.85,
            0,
            cx + 0.85,
            cy + 0.85,
            0.34,
            toneWall(build.C.stone),
            build.C.pond.last,
          );
          build.bush(cx - 1.2, cy - 0.4, 0.35);
          build.bush(cx + 1.2, cy - 0.4, 0.35);
          addPadlock(cx, cy + 0.95, 0.15);
        } else if (kind == TownRoomArchetype.home) {
          const hx = 1.35, hy = 1.05, hz = 1.95;
          build.fastBlock(
            cx - hx,
            cy - hy,
            0,
            cx + hx,
            cy + hy,
            hz,
            toneWall(build.C.peach),
          );
          build.gable(
            cx - hx - 0.16,
            cy - hy - 0.16,
            cx + hx + 0.16,
            cy + hy + 0.16,
            hz,
            0.88,
            toneWall(const [204, 134, 72]),
            toneWall(build.C.peach),
          );
          drawDoor('y', cy + hy, cx + 0.25, 0.56, 1.12);
          drawWindow('y', cy + hy, cx - 0.6, 1.02, 0.52, 0.52);
          build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.6);
          recordDoorGlow(cx + 0.25, cy + hy + 0.6);
          addPadlock(cx + 0.25, cy + hy + 0.8, 0.2);
        } else {
          const hx = 1.4, hy = 1.05, hz = 1.95;
          build.fastBlock(
            cx - hx,
            cy - hy,
            0,
            cx + hx,
            cy + hy,
            hz,
            toneWall(build.C.yellow),
          );
          build.flatRoof(
            cx - hx,
            cy - hy,
            cx + hx,
            cy + hy,
            hz,
            toneWall(build.C.white),
          );
          drawDoor('y', cy + hy, cx, 0.60, 1.15);
          drawWindow('y', cy + hy, cx - 0.8, 1.0, 0.50, 0.50);
          drawAwning(
            cx - 1.3,
            cx + 1.3,
            cy + hy,
            0.52,
            1.48,
            build.C.teal,
            build.C.white,
          );
          build.shadowBox(cx - hx, cy - hy, cx + hx, cy + hy, hz + 0.35);
          recordDoorGlow(cx, cy + hy + 0.6);
          addPadlock(cx, cy + hy + 0.8, 0.2);
        }
    }
  }

  static void _markGlowFromDiff(
    PpEngine iso,
    Float32List zBefore,
    Uint8List glowMask,
  ) {
    for (var i = 0; i < iso.zb.length; i++) {
      if (iso.zb[i] != zBefore[i]) {
        glowMask[i] = 1;
      }
    }
  }

  static TownPicRect _captureBuildingHitRect({
    required PpEngine iso,
    required Float32List zBefore,
    required TownPicRect fallback,
  }) {
    var minX = iso.W;
    var maxX = -1;
    var minY = iso.H;
    var maxY = -1;
    final w = iso.W;
    final h = iso.H;
    for (var iy = 0; iy < h; iy++) {
      final row = iy * w;
      for (var ix = 0; ix < w; ix++) {
        final i = row + ix;
        if (iso.zb[i] != zBefore[i]) {
          if (ix < minX) minX = ix;
          if (ix > maxX) maxX = ix;
          if (iy < minY) minY = iy;
          if (iy > maxY) maxY = iy;
        }
      }
    }
    if (maxX < minX || maxY < minY) {
      return fallback;
    }
    var x = (minX - 2).toDouble();
    var y = (minY - 2).toDouble();
    var rw = (maxX - minX + 5).toDouble();
    var rh = (maxY - minY + 5).toDouble();
    if (rw < 26.0) {
      x -= (26.0 - rw) * 0.5;
      rw = 26.0;
    }
    if (rh < 26.0) {
      y -= (26.0 - rh) * 0.5;
      rh = 26.0;
    }
    final maxW = w.toDouble();
    final maxH = h.toDouble();
    rw = math.min(rw, maxW);
    rh = math.min(rh, maxH);
    x = TownRoomArt.clampDouble(x, 0.0, maxW - rw);
    y = TownRoomArt.clampDouble(y, 0.0, maxH - rh);
    return (x: x, y: y, w: rw, h: rh);
  }

  static void _scatterFoliage({
    required PpEngine iso,
    required PpBuild build,
    required TownLayout layout,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
    required List<_UvSeg> segs,
    required Map<String, ({double x, double y, double u, double v})>
    buildingLots,
  }) {
    var minU = double.infinity;
    var maxU = double.negativeInfinity;
    var minV = double.infinity;
    var maxV = double.negativeInfinity;
    for (final np in nodeUvs.values) {
      if (np.u < minU) minU = np.u;
      if (np.u > maxU) maxU = np.u;
      if (np.v < minV) minV = np.v;
      if (np.v > maxV) maxV = np.v;
    }
    if (!minU.isFinite) return;

    final beachUv = nodeUvs['node_town_beach'];
    final fortUv = nodeUvs['node_town_fort'];
    final hasCoast = beachUv != null || fortUv != null;
    final minCoastalNodeV = math.min(
      fortUv?.v ?? double.infinity,
      beachUv?.v ?? double.infinity,
    );

    bool isClearSpot(double u, double v) {
      for (final seg in segs) {
        final ru = u - seg.au;
        final rv = v - seg.av;
        final proj = (ru * seg.du + rv * seg.dv).clamp(0.0, seg.len);
        final du = u - (seg.au + seg.du * proj);
        final dv = v - (seg.av + seg.dv * proj);
        if (du * du + dv * dv < 2.2 * 2.2) return false;
      }
      for (final lot in buildingLots.values) {
        final du = u - lot.u;
        final dv = v - lot.v;
        if (du * du + dv * dv < 2.6 * 2.6) return false;
      }
      for (final np in nodeUvs.values) {
        final du = u - np.u;
        final dv = v - np.v;
        if (du * du + dv * dv < 2.3 * 2.3) return false;
      }
      return true;
    }

    for (var k = 0; k < 140; k++) {
      final u = (minU - 6.0) + iso.hash(k, 17) * ((maxU - minU) + 12.0);
      final v = (minV - 5.0) + iso.hash(k, 31) * ((maxV - minV) + 13.0);
      final coast = _coastV(
        u,
        hasCoast: hasCoast,
        minCoastalNodeV: minCoastalNodeV,
      );
      final sd = coast - v;
      if (sd > -0.8) continue;
      if (!isClearSpot(u, v)) continue;

      final wp = TownLayoutProjection.uvToWorld(u, v);
      final p = iso.project(wp.x, wp.y, 0.0);
      if (p.sx < 8 || p.sx > iso.W - 8 || p.sy < 24 || p.sy > iso.H - 8) {
        continue;
      }

      if (sd > -3.9) {
        if (iso.hash(k, 43) < 0.36) {
          build.palm(wp.x, wp.y, 2.2 + iso.hash(k, 47) * 0.7, 0.4, k);
        }
      } else if (iso.hash(k, 53) < 0.24) {
        iso.growTree(wp.x, wp.y, 0.42 + iso.hash(k, 59) * 0.14, 90, k * 13);
      } else if (iso.hash(k, 61) < 0.48) {
        build.bush(
          wp.x,
          wp.y,
          0.26 + iso.hash(k, 67) * 0.18,
          iso.hash(k, 71) > 0.5 ? build.C.leaf : const [96, 150, 70],
        );
      }
    }
  }

  static void _place3dStreetLamps({
    required PpEngine iso,
    required PpBuild build,
    required TownLayout layout,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
    required Map<String, int> degreeByNode,
    required bool isDark,
    required Uint8List glowMask,
    required List<({int x, int y})> lampHeads,
    required List<({double x, double y, double u, double v})> lampWorlds,
  }) {
    final sortedNodes = [...layout.nodes]
      ..sort((a, b) {
        final da = degreeByNode[a.id] ?? 0;
        final db = degreeByNode[b.id] ?? 0;
        final cmp = db.compareTo(da);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    for (final node in sortedNodes) {
      if (lampWorlds.length >= 7) break;
      final nuv = nodeUvs[node.id];
      if (nuv == null) continue;
      final lu = nuv.u + 1.15;
      final lv = nuv.v + 0.85;
      var tooClose = false;
      for (final existing in lampWorlds) {
        final du = lu - existing.u;
        final dv = lv - existing.v;
        if (du * du + dv * dv < 6.0 * 6.0) {
          tooClose = true;
          break;
        }
      }
      if (tooClose) continue;

      final wp = TownLayoutProjection.uvToWorld(lu, lv);
      final pBase = iso.project(wp.x, wp.y, 0.0);
      if (pBase.sx < 8 ||
          pBase.sx > iso.W - 8 ||
          pBase.sy < 24 ||
          pBase.sy > iso.H - 6) {
        continue;
      }

      iso.capsule(
        [wp.x, wp.y, 0.0],
        [wp.x, wp.y, 1.55],
        0.05,
        0.04,
        (_) => build.C.dark,
        'solid',
      );
      final zBefore = isDark ? Float32List.fromList(iso.zb) : null;
      iso.sphere(wp.x, wp.y, 1.62, 0.14, build.C.lamp, 'gloss');
      if (zBefore != null) {
        _markGlowFromDiff(iso, zBefore, glowMask);
      }
      for (num z = 0.25; z < 1.55; z += 0.35) {
        iso.castShadow(wp.x, wp.y, z, 0.09);
      }

      final pHead = iso.project(wp.x, wp.y, 1.62);
      lampHeads.add((x: pHead.sx.round(), y: pHead.sy.round()));
      lampWorlds.add((x: wp.x, y: wp.y, u: lu, v: lv));
    }
  }

  static void _placeParkedVehicles({
    required PpEngine iso,
    required PpBuild build,
    required TownLayout layout,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
    required Map<String, ({double x, double y, double u, double v})>
    buildingLots,
    required TownWorldSpritePack? worldSprites,
  }) {
    final ids = {for (final b in layout.buildings) b.id};

    void parkAt(
      String buildingId,
      String spriteId,
      TownSpriteFacing facing,
      int height,
      double du,
      double dv,
      List<num> fallbackColor,
    ) {
      final b = layout.buildingById(buildingId);
      if (b == null) return;
      final nuv = nodeUvs[b.nodeId];
      if (nuv == null) return;
      final pu = nuv.u + du;
      final pv = nuv.v + dv;
      final wp = TownLayoutProjection.uvToWorld(pu, pv);
      final p = iso.project(wp.x, wp.y, 0.0);
      if (p.sx < 10 || p.sx > iso.W - 10 || p.sy < 24 || p.sy > iso.H - 6) {
        return;
      }

      if (worldSprites != null) {
        final s = worldSprites.sprite(spriteId, facing: facing, height: height);
        if (s != null) {
          iso.castShadow(wp.x, wp.y, 0.35, 0.42);
          _blitWorldSprite(
            iso: iso,
            sprite: s,
            cx: p.sx.round(),
            baseY: p.sy.round(),
            depth: p.d + 0.12,
          );
          return;
        }
      }

      // Crisp 3D PpBuild parked car/cart fallback.
      build.fastBlock(
        wp.x - 0.55,
        wp.y - 0.35,
        0.10,
        wp.x + 0.55,
        wp.y + 0.35,
        0.46,
        fallbackColor,
      );
      build.fastBlock(
        wp.x - 0.28,
        wp.y - 0.28,
        0.46,
        wp.x + 0.28,
        wp.y + 0.28,
        0.74,
        build.C.glass,
        fallbackColor,
      );
      build.shadowBox(wp.x - 0.55, wp.y - 0.35, wp.x + 0.55, wp.y + 0.35, 0.74);
    }

    if (ids.contains('town_square')) {
      parkAt(
        'town_square',
        'veh_food_cart',
        TownSpriteFacing.front,
        15,
        1.75,
        -0.55,
        build.C.orange,
      );
    }
    if (ids.contains('garage')) {
      parkAt(
        'garage',
        'veh_car_sedan',
        TownSpriteFacing.back,
        13,
        1.25,
        0.55,
        build.C.teal,
      );
    } else if (ids.contains('home')) {
      parkAt(
        'home',
        'veh_car_sedan',
        TownSpriteFacing.back,
        13,
        1.35,
        0.55,
        build.C.teal,
      );
    }
    if (ids.contains('bus_stop')) {
      parkAt(
        'bus_stop',
        'veh_bus',
        TownSpriteFacing.back,
        15,
        -1.45,
        0.45,
        build.C.yellow,
      );
    }
  }

  static void _blitWorldSprite({
    required PpEngine iso,
    required Sprite sprite,
    required int cx,
    required int baseY,
    required double depth,
  }) {
    final left = cx - sprite.w ~/ 2;
    final top = baseY - sprite.h;
    final zSlope = iso.SIN / (iso.COS * iso.S);
    for (var sy = 0; sy < sprite.h; sy++) {
      final iy = top + sy;
      if (iy < 0 || iy >= iso.H) continue;
      final d = depth + (sprite.h - sy) * zSlope;
      for (var sx = 0; sx < sprite.w; sx++) {
        final ix = left + sx;
        if (ix < 0 || ix >= iso.W) continue;
        final c = sprite.px[sy * sprite.w + sx];
        if (((c >> 24) & 0xFF) < 128) continue;
        final i = iy * iso.W + ix;
        if (d >= iso.zb[i]) {
          iso.zb[i] = d;
          iso.pix[i] = 0xFF000000 | (c & 0x00FFFFFF);
        }
      }
    }
  }

  static void _applyTimeLighting({
    required PpEngine iso,
    required TownTimeBlock block,
    required TownLight light,
    required bool isDark,
    required Uint8List glowMask,
    required List<({double x, double y, double u, double v})> lampWorlds,
    required List<({double x, double y, double u, double v})> openDoorGlows,
  }) {
    if (block == TownTimeBlock.night || block == TownTimeBlock.evening) {
      final updatedTufts = <Tuft>[
        for (final t in iso.tufts)
          Tuft(
            ix: t.ix,
            iy: t.iy,
            i: t.i,
            height: t.height,
            base: t.base,
            phase: t.phase,
            bloom: block == TownTimeBlock.night
                ? 0
                : (t.bloom != 0 ? light.apply(t.bloom) : 0),
          ),
      ];
      iso.tufts
        ..clear()
        ..addAll(updatedTufts);
    }

    for (var i = 0; i < iso.GRASS.length; i++) {
      final g = iso.GRASS[i];
      final litBase = iso.rgb(g[0], g[1], g[2]);
      final darkBase = iso.rgb(g[0] * 0.54, g[1] * 0.52, g[2] * 0.72);
      iso.tuftLit[i] = light.apply(litBase);
      iso.tuftDark[i] = light.apply(darkBase);
    }

    for (final leaf in iso.leaves) {
      final isOpen = leaf.owner != 0;
      final px = leaf.pixels;
      for (var n = 3; n < px.length; n += 4) {
        var col = px[n] as int;
        if (!isOpen) {
          final r = col & 255;
          final g = (col >> 8) & 255;
          final b = (col >> 16) & 255;
          final l = r * 0.30 + g * 0.55 + b * 0.15;
          col = iso.rgb(l * 0.72 + 38, l * 0.74 + 42, l * 0.8 + 56);
        }
        px[n] = light.apply(col);
      }
    }

    for (var i = 0; i < iso.pix.length; i++) {
      if (glowMask[i] != 0 || iso.zb[i] <= -1e8) continue;
      iso.pix[i] = light.apply(iso.pix[i]);
    }

    if (isDark) {
      for (final lamp in lampWorlds) {
        final p = iso.project(lamp.x, lamp.y, 0.0);
        _paintWarmGroundPool(
          iso: iso,
          cx: p.sx,
          cy: p.sy,
          radius: 22.0,
          strength: 1.0,
        );
        final head = iso.project(lamp.x, lamp.y, 1.62);
        _brightenLanternGlobe(
          iso: iso,
          lx: head.sx.round(),
          ly: head.sy.round(),
        );
      }
      for (final door in openDoorGlows) {
        final p = iso.project(door.x, door.y, 0.0);
        _paintWarmGroundPool(
          iso: iso,
          cx: p.sx,
          cy: p.sy,
          radius: 13.0,
          strength: 0.65,
        );
      }
    }
  }

  static void _paintWarmGroundPool({
    required PpEngine iso,
    required double cx,
    required double cy,
    required double radius,
    required double strength,
  }) {
    const squash = 0.62;
    final ry = radius * squash;
    for (
      var iy = math.max(0, (cy - ry).floor());
      iy <= math.min(iso.H - 1, (cy + ry).ceil());
      iy++
    ) {
      for (
        var ix = math.max(0, (cx - radius).floor());
        ix <= math.min(iso.W - 1, (cx + radius).ceil());
        ix++
      ) {
        final i = iy * iso.W + ix;
        if (iso.ground[i] == 0 || iso.zb[i] != iso.groundZ[i]) continue;
        final nx = (ix + 0.5 - cx) / radius;
        final ny = (iy + 0.5 - cy) / ry;
        final q = nx * nx + ny * ny;
        if (q >= 1.0) continue;
        final f = (1.0 - q) * strength;
        if (f < iso.bayerAt(ix, iy) * 0.78) continue;
        final k = f.clamp(0.0, 1.0);
        final c = iso.pix[i];
        iso.pix[i] = iso.rgb(
          (c & 255) * (1.0 + k * 1.15) + 255 * k * 0.08,
          ((c >> 8) & 255) * (1.0 + k * 0.85) + 206 * k * 0.06,
          ((c >> 16) & 255) * (1.0 + k * 0.30) + 108 * k * 0.02,
        );
      }
    }
  }

  static void _brightenLanternGlobe({
    required PpEngine iso,
    required int lx,
    required int ly,
  }) {
    for (var dy = -2; dy <= 2; dy++) {
      final iy = ly + dy;
      if (iy < 0 || iy >= iso.H) continue;
      for (var dx = -2; dx <= 2; dx++) {
        final ix = lx + dx;
        if (ix < 0 || ix >= iso.W) continue;
        if (dx * dx + dy * dy <= 4) {
          iso.pix[iy * iso.W + ix] = (dx * dx + dy * dy <= 1)
              ? _lanternCore
              : _windowLit;
        }
      }
    }
  }

  static TownRoomArchetype _classifyBuildingKind(
    TownBuilding building,
    TownPack? pack,
  ) {
    if (pack != null) {
      final homeByCache = TownRoomVisualCache.isHomeBuildingFor(
        pack,
        building.id,
      );
      final roomLayout = TownRoomVisualCache.resolveRoomLayout(
        pack,
        building.id,
        roomId: building.entryRoomId,
      );
      if (roomLayout != null) {
        return TownRoomArt.classifyArchetype(
          layout: roomLayout,
          isHomeBuilding: homeByCache,
          building: building,
        );
      }
      if (homeByCache) return TownRoomArchetype.home;
    }
    if (building.primaryArea == NeedArea.tired ||
        building.id == 'home' ||
        building.id == 'family_house') {
      return TownRoomArchetype.home;
    }
    if (building.primaryArea == NeedArea.lonely ||
        building.id.contains('plaza') ||
        building.id.contains('square') ||
        building.id.contains('park')) {
      return TownRoomArchetype.plaza;
    }
    return TownRoomArchetype.shop;
  }

  static int _mixColor(PpEngine engine, int c1, int c2, double t) {
    final inv = 1.0 - t;
    return engine.rgb(
      (c1 & 255) * inv + (c2 & 255) * t,
      ((c1 >> 8) & 255) * inv + ((c2 >> 8) & 255) * t,
      ((c1 >> 16) & 255) * inv + ((c2 >> 16) & 255) * t,
    );
  }
}
