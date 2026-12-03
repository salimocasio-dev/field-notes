import 'dart:math' as math;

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
    required this.light,
  });

  final BakedSet set;
  final TownLayoutProjection projection;
  final Map<String, TownPicRect> hitRects;
  final List<({int x, int y})> lampHeads;
  final TownLight light;
}

typedef _ProjSeg = ({
  double ax,
  double ay,
  double bx,
  double by,
  double len,
  double ux,
  double uy,
  double minX,
  double maxX,
  double minY,
  double maxY,
});

typedef _TintProfile = ({
  double roofR,
  double roofG,
  double roofB,
  double wallR,
  double wallG,
  double wallB,
});

typedef _PlacedSprite = ({
  Sprite sprite,
  int cx,
  int baseY,
  bool isBuilding,
  bool hasWindows,
  bool isOpen,
  bool isLamp,
  _TintProfile? tint,
  String? padlockId,
});

enum _ZoneKind { grass, plaza, civic, sand }

/// Static 3D/pixel bake pipeline for the exterior Town Map.
abstract final class TownMapBake {
  static final int _windowLit = hexColour('#FFD166');
  static final int _lanternCore = hexColour('#FFE27A');

  /// Bakes the static Town Map (sky, hills, 3D perspective ground/streets/coast,
  /// 3D landmarks, shadows, grass tufts, Y-sorted Meshy sprites, street lamps,
  /// and evening/night lamp pools) into [engine] and captures a [BakedSet].
  static BakedMapEntry bake({
    required PpEngine engine,
    required TownLayout layout,
    required TownLayoutProjection projection,
    required TownTimeBlock block,
    required Set<String> openBuildingIds,
    TownWorldSpritePack? worldSprites,
    TownPack? pack,
  }) {
    _resetEngine(engine);
    final build = PpBuild(engine);
    final light = TownLight.of(block);
    final isDark =
        block == TownTimeBlock.evening || block == TownTimeBlock.night;
    final h = engine.H;
    final skyH = math.min(h - 16, projection.skyHeight);

    // 1. Sky + horizon hills (zb stays -1e9 so 3D geometry & sprites stand over them).
    _paintSkyAndHills(
      engine: engine,
      build: build,
      light: light,
      skyH: skyH,
      block: block,
    );

    // 2. Projected street & node geometry.
    final nodePts = <String, ({double x, double y, int degree})>{};
    final degreeByNode = <String, int>{};
    for (final s in layout.streets) {
      degreeByNode[s.fromNodeId] = (degreeByNode[s.fromNodeId] ?? 0) + 1;
      degreeByNode[s.toNodeId] = (degreeByNode[s.toNodeId] ?? 0) + 1;
    }
    for (final n in layout.nodes) {
      final p = projection.layoutToCanvas((x: n.x, y: n.y));
      nodePts[n.id] = (x: p.x, y: p.y, degree: degreeByNode[n.id] ?? 0);
    }

    final segs = <_ProjSeg>[];
    for (final s in layout.streets) {
      final pts = <TownPoint>[];
      final from = layout.nodeById(s.fromNodeId);
      if (from != null) {
        pts.add(projection.layoutToCanvas((x: from.x, y: from.y)));
      }
      for (final wp in s.waypoints) {
        pts.add(projection.layoutToCanvas(wp));
      }
      final to = layout.nodeById(s.toNodeId);
      if (to != null) {
        pts.add(projection.layoutToCanvas((x: to.x, y: to.y)));
      }
      for (var i = 0; i < pts.length - 1; i++) {
        final a = pts[i];
        final b = pts[i + 1];
        final dx = b.x - a.x;
        final dy = b.y - a.y;
        final len = math.sqrt(dx * dx + dy * dy);
        if (len <= 1e-4) continue;
        segs.add((
          ax: a.x,
          ay: a.y,
          bx: b.x,
          by: b.y,
          len: len,
          ux: dx / len,
          uy: dy / len,
          minX: math.min(a.x, b.x) - 12.0,
          maxX: math.max(a.x, b.x) + 12.0,
          minY: math.min(a.y, b.y) - 12.0,
          maxY: math.max(a.y, b.y) + 12.0,
        ));
      }
    }

    // 3. 3D ground plane, streets, raised curbs, plaza, grass & coastal sea.
    _paintGroundPlane(
      engine: engine,
      build: build,
      layout: layout,
      projection: projection,
      skyH: skyH,
      nodePts: nodePts,
      segs: segs,
    );

    // 4. Compute building hit rects and gather sprite / 3D landmark placements.
    final hitRects = <String, TownPicRect>{};
    final buildings = [...layout.buildings]
      ..sort((a, b) {
        final ra = projection.buildingRect(a, layout);
        final rb = projection.buildingRect(b, layout);
        return (ra.y + ra.h).compareTo(rb.y + rb.h);
      });
    for (final b in buildings) {
      hitRects[b.id] = projection.buildingRect(b, layout);
    }

    final placedSprites = <_PlacedSprite>[];
    final lampHeads = <({int x, int y})>[];
    final occupied = <({double x, double y, double r})>[];

    bool tryReserve(double x, double y, double r) {
      for (final o in occupied) {
        final dx = x - o.x;
        final dy = y - o.y;
        final minDist = r + o.r;
        if (dx * dx + dy * dy < minDist * minDist) return false;
      }
      occupied.add((x: x, y: y, r: r));
      return true;
    }

    // Reserve building doorway centers first so parked vehicles never block doors.
    for (final b in buildings) {
      if (b.id == 'town_park' || b.id == 'bus_stop' || b.id == 'town_beach') {
        continue;
      }
      final rect = hitRects[b.id]!;
      final cx = rect.x + rect.w * 0.5;
      final baseY = rect.y + rect.h - 2.0;
      occupied.add((x: cx, y: baseY, r: 10.0));
    }

    // 3D PpBuild landmarks (palms at beach, stone fort at fort, bushes at park/homes).
    _placeLandmarksAndFallbacks(
      engine: engine,
      build: build,
      layout: layout,
      buildings: buildings,
      hitRects: hitRects,
      openBuildingIds: openBuildingIds,
      isDark: isDark,
      worldSprites: worldSprites,
      pack: pack,
      nodePts: nodePts,
      skyH: skyH,
    );

    if (worldSprites != null) {
      // Populate Meshy ext_* buildings & building-adjacent props.
      for (final b in buildings) {
        final rect = hitRects[b.id]!;
        final cx = (rect.x + rect.w * 0.5).round();
        final baseY = (rect.y + rect.h - 2.0).round();
        final isOpen = openBuildingIds.contains(b.id);

        _collectBuildingMeshySprites(
          building: b,
          cx: cx,
          baseY: baseY,
          isOpen: isOpen,
          worldSprites: worldSprites,
          pack: pack,
          engine: engine,
          skyH: skyH,
          out: placedSprites,
          tryReserve: tryReserve,
        );
      }

      // Station parked veh_* sprites along streets/curbs without blocking doors.
      _collectParkedVehicles(
        layout: layout,
        buildings: buildings,
        hitRects: hitRects,
        nodePts: nodePts,
        worldSprites: worldSprites,
        engine: engine,
        skyH: skyH,
        out: placedSprites,
        tryReserve: tryReserve,
      );

      // Place up to 5-6 spaced ext_street_lamp at key street corners.
      _collectStreetLamps(
        layout: layout,
        nodePts: nodePts,
        worldSprites: worldSprites,
        engine: engine,
        skyH: skyH,
        out: placedSprites,
        tryReserve: tryReserve,
      );
      for (final item in placedSprites) {
        if (item.isLamp) {
          lampHeads.add((x: item.cx, y: item.baseY - item.sprite.h + 3));
        }
      }
    }

    // Cast ground shadows for every building, landmark, lamp & vehicle before applyShadows.
    _castSceneShadows(
      engine: engine,
      buildings: buildings,
      hitRects: hitRects,
      placedSprites: placedSprites,
    );

    engine.flushShadows();
    engine.staticShadow.setAll(0, engine.shadowMask);
    engine.applyShadows(engine.groundZ, fullScan: true);
    engine.shadeEdges();
    engine.growGrass();
    if (block == TownTimeBlock.night || block == TownTimeBlock.evening) {
      final updatedTufts = <Tuft>[
        for (final t in engine.tufts)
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
      engine.tufts
        ..clear()
        ..addAll(updatedTufts);
    }

    // Tint tufts from base GRASS using the time-block light (avoiding double-tint).
    for (var i = 0; i < engine.GRASS.length; i++) {
      final g = engine.GRASS[i];
      final litBase = engine.rgb(g[0], g[1], g[2]);
      final darkBase = engine.rgb(g[0] * 0.54, g[1] * 0.52, g[2] * 0.72);
      engine.tuftLit[i] = light.apply(litBase);
      engine.tuftDark[i] = light.apply(darkBase);
    }

    // Apply time-block lighting to ground & 3D PpBuild pixels (skipping sky where zb <= -1e8).
    for (var i = 0; i < engine.pix.length; i++) {
      if (engine.zb[i] <= -1e8) continue;
      engine.pix[i] = light.apply(engine.pix[i]);
    }

    // 5. Y-sort and blit Meshy exterior sprites, padlocks & street lamps.
    if (placedSprites.isNotEmpty) {
      placedSprites.sort((a, b) => a.baseY.compareTo(b.baseY));
      for (final item in placedSprites) {
        _blitBakeSprite(
          engine: engine,
          item: item,
          light: light,
          isDark: isDark,
        );
        if (item.padlockId != null && worldSprites != null) {
          final lock = worldSprites.sprite(item.padlockId!, height: 11);
          if (lock != null) {
            _blitLitSprite(
              engine: engine,
              sprite: lock,
              left: item.cx - lock.w ~/ 2,
              top: item.baseY - lock.h - 2,
              light: light,
            );
          }
        }
      }
    } else if (worldSprites == null) {
      // Fallback padlock indicator for locked 3D fallback buildings.
      for (final b in buildings) {
        if (openBuildingIds.contains(b.id)) continue;
        final rect = hitRects[b.id]!;
        final cx = (rect.x + rect.w * 0.5).round();
        final cy = (rect.y + rect.h - 8.0).round();
        final lockSprite = TownRoomArt.buildHighlightBracketSprite(
          8,
          8,
          color: engine.rgb(230, 159, 0),
        );
        _blitLitSprite(
          engine: engine,
          sprite: lockSprite,
          left: cx - 4,
          top: cy - 4,
          light: light,
        );
      }
    }

    // Padlocks for locked landmark buildings (beach / fort).
    if (worldSprites != null) {
      for (final b in buildings) {
        if (openBuildingIds.contains(b.id)) continue;
        if (!_isLandmarkBuilding(b.id)) continue;
        final lock = worldSprites.sprite('prop_padlock', height: 11);
        if (lock == null) continue;
        final rect = hitRects[b.id]!;
        _blitLitSprite(
          engine: engine,
          sprite: lock,
          left: (rect.x + rect.w * 0.5).round() - lock.w ~/ 2,
          top: (rect.y + rect.h - 4).round() - lock.h,
          light: light,
        );
      }
    }

    // 6. Evening/night warm street-lamp ground pools and glowing lantern globes.
    if (isDark && lampHeads.isNotEmpty) {
      for (final head in lampHeads) {
        _paintLampPool(
          engine: engine,
          cx: head.x.toDouble(),
          cy: (head.y + 16).toDouble(),
          radius: 24.0,
        );
        _brightenLanternGlobe(engine: engine, lx: head.x, ly: head.y);
      }
    }

    engine.bakedPix.setAll(0, engine.pix);
    engine.bakedZ.setAll(0, engine.zb);
    final set = BakedSet.capture(engine);

    return BakedMapEntry(
      set: set,
      projection: projection,
      hitRects: Map.unmodifiable(hitRects),
      lampHeads: List.unmodifiable(lampHeads),
      light: light,
    );
  }

  static void _resetEngine(PpEngine engine) {
    engine.pix.fillRange(0, engine.pix.length, 0);
    engine.zb.fillRange(0, engine.zb.length, -1e9);
    engine.ground.fillRange(0, engine.ground.length, 0);
    engine.groundZ.fillRange(0, engine.groundZ.length, -1e9);
    engine.kinds.fillRange(0, engine.kinds.length, 0);
    engine.shadowMask.fillRange(0, engine.shadowMask.length, 0);
    engine.staticShadow.fillRange(0, engine.staticShadow.length, 0);
    engine.tufts.clear();
    engine.leaves.clear();
    engine.glints.clear();
    engine.glintColour = 0;
    engine.pendingShadows.clear();
    for (var i = 0; i < engine.GRASS.length; i++) {
      final g = engine.GRASS[i];
      engine.tuftLit[i] = engine.rgb(g[0], g[1], g[2]);
      engine.tuftDark[i] = engine.rgb(g[0] * 0.54, g[1] * 0.52, g[2] * 0.72);
    }
  }

  static void _paintSkyAndHills({
    required PpEngine engine,
    required PpBuild build,
    required TownLight light,
    required int skyH,
    required TownTimeBlock block,
  }) {
    final w = engine.W;
    final (List<int> hi, List<int> lo) = switch (block) {
      TownTimeBlock.morning => (const [118, 176, 226], const [252, 224, 190]),
      TownTimeBlock.midday => (const [64, 146, 222], const [176, 218, 246]),
      TownTimeBlock.afternoon => (const [92, 156, 212], const [250, 214, 150]),
      TownTimeBlock.evening => (const [66, 58, 126], const [244, 150, 112]),
      TownTimeBlock.night => (const [12, 14, 44], const [44, 48, 104]),
    };
    final double sunX = switch (block) {
      TownTimeBlock.morning => w * 0.22,
      TownTimeBlock.midday => w * 0.50,
      TownTimeBlock.afternoon => w * 0.76,
      TownTimeBlock.evening => w * 0.78,
      TownTimeBlock.night => w * 0.80,
    };
    final double sunY = switch (block) {
      TownTimeBlock.morning => skyH * 0.34,
      TownTimeBlock.midday => skyH * 0.26,
      TownTimeBlock.afternoon => skyH * 0.38,
      TownTimeBlock.evening => math.max(12.0, skyH - 16.0),
      TownTimeBlock.night => math.max(12.0, skyH * 0.32),
    };

    const steps = 7;
    for (var iy = 0; iy < skyH; iy++) {
      final t = ((iy + 0.5) / math.max(1, skyH)).clamp(0.0, 1.0);
      for (var ix = 0; ix < w; ix++) {
        final q =
            (t * steps + (engine.bayerAt(ix, iy) - 0.5) * 0.9).floor().clamp(
              0,
              steps,
            ) /
            steps;
        var c = engine.rgb(
          hi[0] + (lo[0] - hi[0]) * q,
          hi[1] + (lo[1] - hi[1]) * q,
          hi[2] + (lo[2] - hi[2]) * q,
        );

        if (block == TownTimeBlock.night) {
          final h = engine.hash(ix * 3.0, iy * 7.0);
          if (h > 0.990) c = engine.rgb(220, 224, 250);
          if (h > 0.996) c = engine.rgb(255, 255, 255);
        }

        final dx = ix + 0.5 - sunX;
        final dy = iy + 0.5 - sunY;
        final r2 = dx * dx + dy * dy;
        if (block == TownTimeBlock.night) {
          if (r2 < 36) {
            final bx = dx + 3.0;
            final by = dy + 2.0;
            if (bx * bx + by * by > 28) {
              c = engine.rgb(246, 244, 226);
            }
          } else if (r2 < 74 && engine.bayerAt(ix, iy) > 0.62) {
            c = _mixColor(engine, c, engine.rgb(150, 156, 210), 0.38);
          }
        } else if (block == TownTimeBlock.evening) {
          if (r2 < 34) {
            c = engine.rgb(255, 224, 152);
          } else if (r2 < 86 && engine.bayerAt(ix, iy) > 0.48) {
            c = _mixColor(engine, c, engine.rgb(252, 168, 114), 0.5);
          }
        } else {
          if (r2 < 28) {
            c = engine.rgb(255, 250, 220);
          } else if (r2 < 68 && engine.bayerAt(ix, iy) > 0.52) {
            c = _mixColor(engine, c, engine.rgb(255, 242, 192), 0.46);
          }
        }

        // Soft layered pixel clouds in day & evening.
        if (block != TownTimeBlock.night && iy > 5 && iy < skyH - 12) {
          final n = engine.noise(ix * 0.045 + 3.0, iy * 0.16);
          if (n > 0.61) {
            final lit = engine.noise(ix * 0.09, iy * 0.28) > 0.48;
            final cloudCol = block == TownTimeBlock.evening
                ? engine.rgb(250, 190, 170)
                : engine.rgb(252, 253, 255);
            c = _mixColor(engine, c, cloudCol, lit ? 0.72 : 0.46);
          }
        }

        // Layered Caribbean horizon hills.
        final farTop =
            skyH -
            13.5 +
            engine.noise(ix * 0.032 + 2.0, 1.5) * 9.0 +
            engine.noise(ix * 0.11, 4.0) * 2.5;
        final nearTop =
            skyH -
            8.5 +
            engine.noise(ix * 0.048 + 9.0, 3.2) * 7.5 +
            engine.noise(ix * 0.14, 7.0) * 2.0;

        if (iy >= nearTop) {
          final ramp = engine.rampOf(const [66, 118, 88]);
          final t =
              (2.1 +
                      engine.noise(ix * 0.26, iy * 0.4) * 0.8 +
                      (engine.bayerAt(ix, iy) - 0.5) * 0.45)
                  .floor()
                  .clamp(0, 4);
          c = light.apply(ramp[t]);
        } else if (iy >= farTop) {
          final ramp = engine.rampOf(const [94, 138, 124]);
          final t =
              (2.2 +
                      engine.noise(ix * 0.22, iy * 0.35) * 0.6 +
                      (engine.bayerAt(ix, iy) - 0.5) * 0.45)
                  .floor()
                  .clamp(0, 4);
          c = light.apply(ramp[t]);
        }

        engine.pix[iy * w + ix] = c;
      }
    }
  }

  static void _paintGroundPlane({
    required PpEngine engine,
    required PpBuild build,
    required TownLayout layout,
    required TownLayoutProjection projection,
    required int skyH,
    required Map<String, ({double x, double y, int degree})> nodePts,
    required List<_ProjSeg> segs,
  }) {
    final w = engine.W;
    final h = engine.H;

    final squarePt = nodePts['node_town_square'];
    final parkPt = nodePts['node_town_park'];

    // Determine if layout has eastern coastal nodes (beach/fort).
    final beachPt = nodePts['node_town_beach'];
    final fortPt = nodePts['node_town_fort'];
    final hasCoast = beachPt != null || fortPt != null;
    var inlandMaxX = 0.0;
    for (final entry in nodePts.entries) {
      if (entry.key.contains('beach') || entry.key.contains('fort')) continue;
      if (entry.value.x > inlandMaxX) inlandMaxX = entry.value.x;
    }
    final coastNodeX = (beachPt?.x ?? fortPt?.x ?? (w - 20.0));
    final sandStartBase = hasCoast
        ? (inlandMaxX + coastNodeX) * 0.5 - 3.0
        : w + 100.0;

    // Precompute building/node zone hints for civic vs residential/park ground.
    final zonePoints = <({double x, double y, _ZoneKind kind})>[];
    for (final b in layout.buildings) {
      final np = nodePts[b.nodeId];
      if (np == null) continue;
      final kind = switch (b.id) {
        'town_square' => _ZoneKind.plaza,
        'town_park' || 'family_house' || 'home' => _ZoneKind.grass,
        'town_beach' => _ZoneKind.sand,
        _ => _ZoneKind.civic,
      };
      zonePoints.add((x: np.x, y: np.y, kind: kind));
    }

    final laneMarkCol = engine.rgb(232, 206, 128);
    final crosswalkCol = engine.rgb(238, 232, 216);
    engine.glintColour = engine.rgb(240, 252, 255);

    for (var iy = skyH; iy < h; iy++) {
      final row = iy * w;
      final persp = ((iy - skyH) / math.max(1, h - skyH)).clamp(0.0, 1.0);
      final roadHalfW = 4.2 + persp * 1.8;
      final curbW = 2.6 + persp * 1.1;

      // Coastal shoreline curve east of inland streets.
      final double sandEdgeX;
      final double shoreX;
      if (hasCoast) {
        final wave = engine.noise(iy * 0.045, 2.3) * 8.0;
        final fortY = fortPt?.y ?? (skyH + (h - skyH) * 0.42);
        final beachY = beachPt?.y ?? (skyH + (h - skyH) * 0.65);
        final inBayTop = iy < fortY - 14.0;
        final inBayBot = iy > beachY + 14.0;
        final covePull = (inBayTop || inBayBot) ? -11.0 : 4.0;
        sandEdgeX = sandStartBase + wave * 0.65;
        shoreX = math.max(sandEdgeX + 6.0, coastNodeX + 2.0 + covePull + wave);
      } else {
        sandEdgeX = w + 100.0;
        shoreX = w + 100.0;
      }

      for (var ix = 0; ix < w; ix++) {
        final i = row + ix;
        final px = ix + 0.5;
        final py = iy + 0.5;

        final wpt = engine.unproject(px, py);
        final d = engine.project(wpt.x, wpt.y, 0).d;
        engine.ground[i] = 1;
        engine.groundZ[i] = d;
        engine.zb[i] = d;

        // Distance to nearest node and nearest street segment.
        var minNodeDist = double.infinity;
        for (final np in nodePts.values) {
          final dx = px - np.x;
          final dy = py - np.y;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist < minNodeDist) {
            minNodeDist = dist;
          }
        }

        var minSegDist = double.infinity;
        var nearestAlong = 0.0;
        var nearestSegLen = 1.0;
        var nearestPerp = 0.0;
        for (final seg in segs) {
          if (px < seg.minX ||
              px > seg.maxX ||
              py < seg.minY ||
              py > seg.maxY) {
            continue;
          }
          final rx = px - seg.ax;
          final ry = py - seg.ay;
          final proj = (rx * seg.ux + ry * seg.uy).clamp(0.0, seg.len);
          final cx = seg.ax + seg.ux * proj;
          final cy = seg.ay + seg.uy * proj;
          final dx = px - cx;
          final dy = py - cy;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist < minSegDist) {
            minSegDist = dist;
            nearestAlong = proj;
            nearestSegLen = seg.len;
            nearestPerp = rx * (-seg.uy) + ry * seg.ux;
          }
        }

        final roadDist = math.min(minSegDist, minNodeDist);

        if (roadDist <= roadHalfW) {
          // Asphalt road surface.
          var col = build.toneOf(
            build.C.asphalt,
            0.25 + engine.noise(ix * 0.28, iy * 0.28) * 0.5,
            ix,
            iy,
          );
          final nearNodeEdge =
              minNodeDist > roadHalfW + 0.7 &&
              minNodeDist < roadHalfW + 4.2 &&
              minSegDist <= roadHalfW - 0.9;
          if (nearNodeEdge && (nearestPerp.floor().abs() % 2 == 0)) {
            col = crosswalkCol;
          } else if (minNodeDist > roadHalfW + 2.4 &&
              minSegDist < 0.72 &&
              nearestAlong > 4.0 &&
              nearestAlong < nearestSegLen - 4.0 &&
              ((nearestAlong ~/ 4) % 2 == 0)) {
            col = laneMarkCol;
          }
          engine.pix[i] = col;
          continue;
        }

        if (roadDist <= roadHalfW + curbW) {
          // Raised concrete sidewalk with curb shadow & bright lip.
          if (roadDist <= roadHalfW + 0.95) {
            engine.pix[i] = build.toneOf(build.C.pave, 0.08, ix, iy);
          } else if (roadDist <= roadHalfW + 1.85) {
            engine.pix[i] = build.toneOf(build.C.pave, 0.88, ix, iy);
          } else {
            final seam = ((ix + iy) % 10 == 0) ? -0.14 : 0.0;
            engine.pix[i] = build.toneOf(
              build.C.pave,
              0.46 + engine.noise(ix * 0.22, iy * 0.22) * 0.34 + seam,
              ix,
              iy,
            );
          }
          continue;
        }

        // Coastal Eastern Beach & Sea.
        if (hasCoast && px >= shoreX) {
          final waterDepth = px - shoreX;
          if (waterDepth < 3.0) {
            // Pale surf foam.
            final foam =
                waterDepth < 1.4 ||
                (engine.noise(ix * 0.25, iy * 0.25) +
                        engine.bayerAt(ix, iy) * 0.4) >
                    0.82;
            engine.pix[i] = foam
                ? engine.rgb(212, 240, 238)
                : build.toneOf(build.C.sea, 0.85, ix, iy);
          } else {
            final depthT =
                (0.78 -
                        (waterDepth / 26.0).clamp(0.0, 0.65) +
                        (engine.noise(ix * 0.14, iy * 0.18) - 0.5) * 0.22)
                    .clamp(0.05, 0.92);
            engine.pix[i] = build.toneOf(build.C.sea, depthT, ix, iy);
            if (waterDepth > 4.5 && engine.hash(ix * 3.0, iy * 5.0) > 0.962) {
              engine.glints.add(
                Glint(
                  i: i,
                  ix: ix,
                  iy: iy,
                  phase: engine.hash(ix * 7.0, iy * 11.0) * 6.283,
                ),
              );
            }
          }
          continue;
        }

        if (hasCoast && px >= sandEdgeX) {
          // Warm golden sandy beach.
          final sandT =
              0.45 +
              engine.noise(ix * 0.16, iy * 0.2) * 0.42 +
              (px > shoreX - 4.0 ? -0.12 : 0.0);
          engine.pix[i] = build.toneOf(build.C.sand, sandT, ix, iy);
          continue;
        }

        // Town Square circular cobblestone plaza centered slightly north of node.
        if (squarePt != null) {
          final sdx = (px - squarePt.x) / 22.0;
          final sdy = (py - (squarePt.y - 7.0)) / 17.0;
          final sqDist = sdx * sdx + sdy * sdy;
          if (sqDist <= 1.0) {
            if (sqDist > 0.78) {
              engine.pix[i] = build.toneOf(
                build.C.path,
                0.55 + engine.noise(ix * 0.3, iy * 0.3) * 0.28,
                ix,
                iy,
              );
            } else {
              final tile = ((ix ~/ 4 + iy ~/ 3) % 2 == 0) ? 0.52 : 0.36;
              engine.pix[i] = build.toneOf(
                build.C.pave,
                tile + (engine.noise(ix * 0.35, iy * 0.35) - 0.5) * 0.22,
                ix,
                iy,
              );
            }
            continue;
          }
        }

        // Determine nearest building zone for civic paving vs park/residential grass.
        ({double x, double y, _ZoneKind kind})? nearestZonePoint;
        var bestZoneDist = double.infinity;
        for (final zp in zonePoints) {
          final dx = px - zp.x;
          final dy = py - zp.y;
          final dist = dx * dx + dy * dy;
          if (dist < bestZoneDist) {
            bestZoneDist = dist;
            nearestZonePoint = zp;
          }
        }

        final nearPark =
            parkPt != null &&
            ((px - parkPt.x) * (px - parkPt.x) +
                    (py - parkPt.y) * (py - parkPt.y)) <
                26.0 * 26.0;

        final isBusStop =
            nearestZonePoint != null &&
            (px - nearestZonePoint.x).abs() <= 16.5 &&
            py >= nearestZonePoint.y - 16.0 &&
            py <= nearestZonePoint.y + 4.0;
        final isCivicPad =
            nearestZonePoint != null &&
            nearestZonePoint.kind == _ZoneKind.civic &&
            ((px - nearestZonePoint.x).abs() <= 17.5 &&
                py >= nearestZonePoint.y - 20.0 &&
                py <= nearestZonePoint.y + 4.0) &&
            (zonePoints.every(
                  (z) =>
                      z.x != nearestZonePoint!.x ||
                      z.y != nearestZonePoint.y ||
                      layout.buildings
                          .where((b) => b.id == 'bus_stop')
                          .every(
                            (b) =>
                                nodePts[b.nodeId]?.x != z.x ||
                                nodePts[b.nodeId]?.y != z.y,
                          ),
                ) ||
                isBusStop);
        if (!nearPark && isCivicPad) {
          // Warm paved stone lot apron directly beneath commercial/civic buildings.
          final joint = (ix % 6 == 0 || iy % 5 == 0) ? -0.15 : 0.0;
          engine.pix[i] = build.toneOf(
            build.C.pave,
            0.38 + engine.noise(ix * 0.25, iy * 0.25) * 0.26 + joint,
            ix,
            iy,
          );
          continue;
        }

        // Textured grass with KIND_GRASS so engine.growGrass() sprouts tufts & flowers.
        engine.kinds[i] = engine.KIND_GRASS;
        final n = engine.noise(ix * 0.14, iy * 0.18);
        final gIdx = ((n * 3.4) + (engine.bayerAt(ix, iy) - 0.5) * 0.9)
            .floor()
            .clamp(0, engine.GRASS.length - 1);
        final gCol = engine.GRASS[gIdx];
        engine.pix[i] = engine.rgb(gCol[0], gCol[1], gCol[2]);
      }
    }
  }

  static void _placeLandmarksAndFallbacks({
    required PpEngine engine,
    required PpBuild build,
    required TownLayout layout,
    required List<TownBuilding> buildings,
    required Map<String, TownPicRect> hitRects,
    required Set<String> openBuildingIds,
    required bool isDark,
    required TownWorldSpritePack? worldSprites,
    required TownPack? pack,
    required Map<String, ({double x, double y, int degree})> nodePts,
    required int skyH,
  }) {
    // 3D palms on sandy shore at town_beach (nudged ~6px east onto the sand).
    final beachPt = nodePts['node_town_beach'];
    if (beachPt != null) {
      final p1 = engine.unproject(
        TownRoomArt.clampDouble(beachPt.x + 3, 8.0, engine.W - 6.0),
        TownRoomArt.clampDouble(beachPt.y - 5, skyH + 12.0, engine.H - 6.0),
      );
      build.palm(p1.x, p1.y, 1.25, 0.30, 1.2);
      final p2 = engine.unproject(
        TownRoomArt.clampDouble(beachPt.x + 15, 8.0, engine.W - 4.0),
        TownRoomArt.clampDouble(beachPt.y + 9, skyH + 12.0, engine.H - 4.0),
      );
      build.palm(p2.x, p2.y, 1.05, -0.20, 3.8);
    }

    // 3D stone fort parapet at town_fort (nudged ~3px left inside right margin) with merlons.
    final fortPt = nodePts['node_town_fort'];
    if (fortPt != null) {
      final fortBuilding = layout.buildingById('town_fort');
      final fortOpen =
          fortBuilding == null || openBuildingIds.contains(fortBuilding.id);
      final fortColor = fortOpen ? build.C.fort : build.C.grey;
      final wp = engine.unproject(
        TownRoomArt.clampDouble(fortPt.x - 3.0, 12.0, engine.W - 15.0),
        TownRoomArt.clampDouble(fortPt.y - 2.0, skyH + 14.0, engine.H - 8.0),
      );
      build.block(
        wp.x - 0.36,
        wp.y - 0.36,
        0,
        wp.x + 0.36,
        wp.y + 0.36,
        0.54,
        fortColor,
      );
      build.flatRoof(
        wp.x - 0.36,
        wp.y - 0.36,
        wp.x + 0.36,
        wp.y + 0.36,
        0.54,
        fortColor,
      );
      // Parapet crenellations (merlons) along front, sea-facing, and side walls.
      for (final mx in [-0.36, -0.06, 0.24]) {
        build.block(
          mx + wp.x,
          wp.y + 0.28,
          0.86,
          mx + wp.x + 0.14,
          wp.y + 0.42,
          0.99,
          fortColor,
        );
      }
      for (final my in [-0.04, 0.22]) {
        build.block(
          wp.x + 0.28,
          my + wp.y,
          0.86,
          wp.x + 0.42,
          my + wp.y + 0.14,
          0.99,
          fortColor,
        );
      }
      build.block(
        wp.x - 0.42,
        wp.y - 0.38,
        0.86,
        wp.x - 0.26,
        wp.y - 0.24,
        0.99,
        fortColor,
      );
      // Corner sentry garita overlooking the Caribbean sea.
      build.block(
        wp.x + 0.10,
        wp.y - 0.36,
        0.54,
        wp.x + 0.36,
        wp.y - 0.10,
        0.94,
        fortColor,
      );
      build.onWall(
        'y',
        wp.y + 0.36,
        wp.x - 0.11,
        wp.x + 0.11,
        0.0,
        0.32,
        engine.rgb(58, 42, 32),
      );
      build.shadowBox(wp.x - 0.36, wp.y - 0.36, wp.x + 0.36, wp.y + 0.36, 0.99);
    }

    // Subtle 3D bushes around town_park and residential lawns.
    for (final b in buildings) {
      if (b.id != 'town_park' && b.id != 'family_house' && b.id != 'home') {
        continue;
      }
      final rect = hitRects[b.id]!;
      final bx = TownRoomArt.clampDouble(rect.x - 3, 6.0, engine.W - 6.0);
      final by = TownRoomArt.clampDouble(
        rect.y + rect.h - 3,
        skyH + 10.0,
        engine.H - 6.0,
      );
      final wb = engine.unproject(bx, by);
      build.bush(wb.x, wb.y, 0.19);
    }

    // Volumetric 3D PpBuild fallback when worldSprites == null.
    if (worldSprites == null) {
      for (final b in buildings) {
        if (_isLandmarkBuilding(b.id)) continue;
        final rect = hitRects[b.id]!;
        final cx = rect.x + rect.w * 0.5;
        final cy = rect.y + rect.h - 4.0;
        final wp = engine.unproject(cx, cy);
        final isOpen = openBuildingIds.contains(b.id);
        final kind = _classifyBuildingKind(b, pack);

        if (!isOpen) {
          build.block(
            wp.x - 0.42,
            wp.y - 0.42,
            0,
            wp.x + 0.42,
            wp.y + 0.42,
            0.72,
            build.C.grey,
          );
          build.flatRoof(
            wp.x - 0.42,
            wp.y - 0.42,
            wp.x + 0.42,
            wp.y + 0.42,
            0.72,
            build.C.grey,
          );
          build.onWall(
            'y',
            wp.y + 0.42,
            wp.x - 0.24,
            wp.x - 0.08,
            0.22,
            0.48,
            engine.rgb(66, 46, 30),
          );
          build.shadowBox(
            wp.x - 0.42,
            wp.y - 0.42,
            wp.x + 0.42,
            wp.y + 0.42,
            0.9,
          );
        } else if (kind == TownRoomArchetype.plaza) {
          build.block(
            wp.x - 0.35,
            wp.y - 0.35,
            0,
            wp.x + 0.35,
            wp.y + 0.35,
            0.22,
            build.C.stone,
            build.C.pond.last,
          );
          build.bush(wp.x - 0.46, wp.y - 0.12, 0.22);
          build.bush(wp.x + 0.46, wp.y - 0.12, 0.22);
        } else if (kind == TownRoomArchetype.home) {
          build.block(
            wp.x - 0.42,
            wp.y - 0.42,
            0,
            wp.x + 0.42,
            wp.y + 0.42,
            0.66,
            build.C.stone,
          );
          build.gable(
            wp.x - 0.46,
            wp.y - 0.46,
            wp.x + 0.46,
            wp.y + 0.46,
            0.66,
            0.34,
            build.C.peach,
            build.C.stone,
          );
          build.windowOn(
            'y',
            wp.y + 0.42,
            wp.x - 0.18,
            0.38,
            0.18,
            0.18,
            null,
            null,
            isDark,
          );
          build.shadowBox(
            wp.x - 0.42,
            wp.y - 0.42,
            wp.x + 0.42,
            wp.y + 0.42,
            0.95,
          );
        } else {
          build.block(
            wp.x - 0.44,
            wp.y - 0.40,
            0,
            wp.x + 0.44,
            wp.y + 0.40,
            0.70,
            build.C.white,
          );
          build.flatRoof(
            wp.x - 0.44,
            wp.y - 0.40,
            wp.x + 0.44,
            wp.y + 0.40,
            0.70,
            build.C.teal,
          );
          build.windowOn(
            'y',
            wp.y + 0.40,
            wp.x - 0.16,
            0.38,
            0.22,
            0.20,
            null,
            null,
            isDark,
          );
          build.shadowBox(
            wp.x - 0.44,
            wp.y - 0.40,
            wp.x + 0.44,
            wp.y + 0.40,
            0.95,
          );
        }
      }
    }
  }

  static void _collectBuildingMeshySprites({
    required TownBuilding building,
    required int cx,
    required int baseY,
    required bool isOpen,
    required TownWorldSpritePack worldSprites,
    required TownPack? pack,
    required PpEngine engine,
    required int skyH,
    required List<_PlacedSprite> out,
    required bool Function(double x, double y, double r) tryReserve,
  }) {
    void addProp(
      String id, {
      required int height,
      required int px,
      required int py,
      TownSpriteFacing facing = TownSpriteFacing.front,
      bool isBuilding = false,
      bool hasWindows = false,
      bool isLamp = false,
      _TintProfile? tint,
      String? padlockId,
    }) {
      final s = worldSprites.sprite(id, facing: facing, height: height);
      if (s == null) return;
      final clampedX = TownRoomArt.clampInt(
        px,
        s.w ~/ 2 + 1,
        engine.W - s.w ~/ 2 - 1,
      );
      final clampedY = TownRoomArt.clampInt(py, skyH + 6, engine.H - 2);
      out.add((
        sprite: s,
        cx: clampedX,
        baseY: clampedY,
        isBuilding: isBuilding,
        hasWindows: hasWindows,
        isOpen: isOpen,
        isLamp: isLamp,
        tint: tint,
        padlockId: padlockId,
      ));
    }

    final padlock = isOpen ? null : 'prop_padlock';

    switch (building.id) {
      case 'family_house':
        addProp(
          'ext_apartment_home',
          height: 34,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          padlockId: padlock,
        );
        if (tryReserve(cx - 17.0, baseY + 1.0, 5.0)) {
          addProp(
            'ext_sidewalk_planter',
            height: 11,
            px: cx - 17,
            py: baseY + 1,
          );
        }
        if (tryReserve(cx + 18.0, baseY - 2.0, 6.0)) {
          addProp('ext_tree_shade', height: 24, px: cx + 18, py: baseY - 2);
        }
      case 'home':
        addProp(
          'ext_apartment_home',
          height: 34,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 1.14,
            roofG: 0.90,
            roofB: 0.78,
            wallR: 0.96,
            wallG: 1.03,
            wallB: 0.94,
          ),
          padlockId: padlock,
        );
        if (tryReserve(cx + 15.0, baseY + 1.0, 5.0)) {
          addProp(
            'ext_sidewalk_planter',
            height: 11,
            px: cx + 15,
            py: baseY + 1,
          );
        }
      case 'workplace':
        addProp(
          'ext_apartment_home',
          height: 34,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 0.80,
            roofG: 0.88,
            roofB: 1.08,
            wallR: 0.88,
            wallG: 0.92,
            wallB: 1.02,
          ),
          padlockId: padlock,
        );
      case 'grocery_store':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          padlockId: padlock,
        );
        if (tryReserve(cx - 17.0, baseY + 1.0, 5.0)) {
          addProp(
            'ext_sidewalk_planter',
            height: 10,
            px: cx - 17,
            py: baseY + 1,
          );
        }
      case 'diner':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 1.24,
            roofG: 0.76,
            roofB: 0.72,
            wallR: 1.05,
            wallG: 0.97,
            wallB: 0.90,
          ),
          padlockId: padlock,
        );
        if (tryReserve(cx + 15.0, baseY + 2.0, 6.0)) {
          addProp('ext_street_set', height: 11, px: cx + 15, py: baseY + 2);
        }
      case 'clothing_shop':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 0.84,
            roofG: 1.05,
            roofB: 1.18,
            wallR: 0.96,
            wallG: 0.94,
            wallB: 1.08,
          ),
          padlockId: padlock,
        );
      case 'bank':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 0.76,
            roofG: 0.84,
            roofB: 1.08,
            wallR: 0.90,
            wallG: 0.92,
            wallB: 1.00,
          ),
          padlockId: padlock,
        );
        if (tryReserve(cx - 15.0, baseY + 2.0, 6.0)) {
          addProp('ext_street_set', height: 10, px: cx - 15, py: baseY + 2);
        }
      case 'clinic':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 0.90,
            roofG: 1.06,
            roofB: 1.22,
            wallR: 1.02,
            wallG: 1.05,
            wallB: 1.08,
          ),
          padlockId: padlock,
        );
      case 'pharmacy':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 0.80,
            roofG: 1.14,
            roofB: 0.96,
            wallR: 0.96,
            wallG: 1.06,
            wallB: 1.00,
          ),
          padlockId: padlock,
        );
      case 'garage':
        addProp(
          'ext_corner_shop',
          height: 31,
          px: cx,
          py: baseY,
          isBuilding: true,
          hasWindows: true,
          tint: (
            roofR: 1.14,
            roofG: 0.86,
            roofB: 0.76,
            wallR: 0.86,
            wallG: 0.92,
            wallB: 1.04,
          ),
          padlockId: padlock,
        );
      case 'town_square':
        addProp(
          'ext_plaza_fountain',
          height: 24,
          px: cx,
          py: baseY - 6,
          isBuilding: true,
          padlockId: padlock,
        );
        if (tryReserve(cx - 15.0, baseY - 9.0, 5.0)) {
          addProp('ext_park_bench', height: 12, px: cx - 15, py: baseY - 9);
        }
        if (tryReserve(cx + 15.0, baseY - 9.0, 6.0)) {
          addProp('veh_food_cart', height: 18, px: cx + 15, py: baseY - 9);
        }
      case 'town_park':
        addProp(
          'ext_tree_shade',
          height: 25,
          px: cx - 3,
          py: baseY - 10,
          isBuilding: true,
          padlockId: padlock,
        );
        if (tryReserve(cx + 12.0, baseY - 8.0, 4.0)) {
          addProp('ext_park_bench', height: 12, px: cx + 12, py: baseY - 8);
        }
      case 'bus_stop':
        addProp(
          'ext_park_bench',
          height: 11,
          px: cx + 6,
          py: baseY - 11,
          isBuilding: true,
          padlockId: padlock,
        );
        if (tryReserve(cx - 16.0, baseY - 18.0, 5.0)) {
          addProp('ext_tree_shade', height: 20, px: cx - 16, py: baseY - 18);
        }
        if (tryReserve(cx + 16.0, baseY - 10.0, 4.0)) {
          addProp(
            'ext_sidewalk_planter',
            height: 10,
            px: cx + 16,
            py: baseY - 10,
          );
        }
        if (tryReserve(cx - 5.0, baseY - 11.0, 3.0)) {
          addProp(
            'ext_street_lamp',
            height: 21,
            px: cx - 5,
            py: baseY - 11,
            isLamp: true,
          );
        }
      case 'town_beach':
        if (tryReserve(cx - 12.0, baseY + 1.0, 5.0)) {
          addProp('ext_park_bench', height: 11, px: cx - 12, py: baseY + 1);
        }
      case 'town_fort':
        // 3D stone fort handled in _placeLandmarksAndFallbacks; lamp placed in _collectStreetLamps.
        break;
      default:
        final kind = _classifyBuildingKind(building, pack);
        if (kind == TownRoomArchetype.home) {
          addProp(
            'ext_apartment_home',
            height: 34,
            px: cx,
            py: baseY,
            isBuilding: true,
            hasWindows: true,
            padlockId: padlock,
          );
        } else if (kind == TownRoomArchetype.plaza) {
          addProp(
            'ext_plaza_fountain',
            height: 24,
            px: cx,
            py: baseY - 2,
            isBuilding: true,
            padlockId: padlock,
          );
          if (tryReserve(cx - 14.0, baseY + 2.0, 5.0)) {
            addProp('ext_park_bench', height: 12, px: cx - 14, py: baseY + 2);
          }
        } else {
          addProp(
            'ext_corner_shop',
            height: 31,
            px: cx,
            py: baseY,
            isBuilding: true,
            hasWindows: true,
            padlockId: padlock,
          );
        }
    }
  }

  static void _collectParkedVehicles({
    required TownLayout layout,
    required List<TownBuilding> buildings,
    required Map<String, TownPicRect> hitRects,
    required Map<String, ({double x, double y, int degree})> nodePts,
    required TownWorldSpritePack worldSprites,
    required PpEngine engine,
    required int skyH,
    required List<_PlacedSprite> out,
    required bool Function(double x, double y, double r) tryReserve,
  }) {
    final ids = {for (final b in buildings) b.id};

    void parkNear(
      String buildingId,
      String spriteId,
      TownSpriteFacing facing,
      int height,
      double dx,
      double dy,
    ) {
      final b = layout.buildingById(buildingId);
      if (b == null) return;
      final np = nodePts[b.nodeId];
      if (np == null) return;
      final s = worldSprites.sprite(spriteId, facing: facing, height: height);
      if (s == null) return;
      final px = TownRoomArt.clampDouble(
        np.x + dx,
        s.w * 0.5 + 2.0,
        engine.W - s.w * 0.5 - 2.0,
      );
      final py = TownRoomArt.clampDouble(
        np.y + dy,
        skyH + 14.0,
        engine.H - 2.0,
      );
      if (!tryReserve(px, py, 4.0)) return;
      out.add((
        sprite: s,
        cx: px.round(),
        baseY: py.round(),
        isBuilding: false,
        hasWindows: false,
        isOpen: true,
        isLamp: false,
        tint: null,
        padlockId: null,
      ));
    }

    if (ids.contains('bus_stop')) {
      parkNear('bus_stop', 'veh_bus', TownSpriteFacing.back, 15, -13, -5);
    }
    if (ids.contains('garage')) {
      parkNear('garage', 'veh_car_sedan', TownSpriteFacing.back, 14, 19, 7);
    } else if (ids.contains('home')) {
      parkNear('home', 'veh_car_sedan', TownSpriteFacing.back, 14, 17, 15);
    }
    if (ids.contains('town_park')) {
      parkNear('town_park', 'veh_bicycle', TownSpriteFacing.back, 13, -1, -4);
    } else if (ids.contains('family_house')) {
      parkNear(
        'family_house',
        'veh_bicycle',
        TownSpriteFacing.back,
        13,
        -15,
        -8,
      );
    }
    if (ids.contains('grocery_store')) {
      parkNear(
        'grocery_store',
        'veh_delivery_van',
        TownSpriteFacing.front,
        16,
        17,
        11,
      );
    } else if (ids.contains('workplace')) {
      parkNear(
        'workplace',
        'veh_delivery_van',
        TownSpriteFacing.front,
        16,
        -16,
        8,
      );
    }
    if (ids.contains('diner')) {
      parkNear('diner', 'veh_moto_red', TownSpriteFacing.back, 13, 16, 12);
    } else if (ids.contains('garage')) {
      parkNear('garage', 'veh_moto_red', TownSpriteFacing.back, 13, -15, 8);
    }
    if (ids.contains('clothing_shop')) {
      parkNear(
        'clothing_shop',
        'veh_moto_smooth',
        TownSpriteFacing.front,
        13,
        16,
        8,
      );
    } else if (ids.contains('workplace')) {
      parkNear(
        'workplace',
        'veh_moto_smooth',
        TownSpriteFacing.front,
        13,
        16,
        8,
      );
    }
  }

  static void _collectStreetLamps({
    required TownLayout layout,
    required Map<String, ({double x, double y, int degree})> nodePts,
    required TownWorldSpritePack worldSprites,
    required PpEngine engine,
    required int skyH,
    required List<_PlacedSprite> out,
    required bool Function(double x, double y, double r) tryReserve,
  }) {
    final lamp = worldSprites.sprite('ext_street_lamp', height: 20);
    if (lamp == null) return;

    final sortedNodes = [...layout.nodes]
      ..sort((a, b) {
        final da = nodePts[a.id]?.degree ?? 0;
        final db = nodePts[b.id]?.degree ?? 0;
        final cmp = db.compareTo(da);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final placedLamps = <({double x, double y})>[];
    for (final node in sortedNodes) {
      if (placedLamps.length >= 6) break;
      if (node.id == 'node_bus_stop') {
        continue; // Already has a lamp at height 21.
      }
      final np = nodePts[node.id];
      if (np == null) continue;
      final offset = node.id.contains('fort') ? -15.0 : 14.0;
      final lx = TownRoomArt.clampDouble(np.x + offset, 4.0, engine.W - 4.0);
      final ly = TownRoomArt.clampDouble(
        np.y + 4.0,
        skyH + 14.0,
        engine.H - 2.0,
      );
      var tooClose = false;
      for (final existing in placedLamps) {
        final dx = lx - existing.x;
        final dy = ly - existing.y;
        if (dx * dx + dy * dy < 52.0 * 52.0) {
          tooClose = true;
          break;
        }
      }
      if (tooClose) continue;
      if (!tryReserve(lx, ly, 4.0)) continue;
      placedLamps.add((x: lx, y: ly));
      final ilx = lx.round();
      final ily = ly.round();
      out.add((
        sprite: lamp,
        cx: ilx,
        baseY: ily,
        isBuilding: false,
        hasWindows: false,
        isOpen: true,
        isLamp: true,
        tint: null,
        padlockId: null,
      ));
    }
  }

  static void _castSceneShadows({
    required PpEngine engine,
    required List<TownBuilding> buildings,
    required Map<String, TownPicRect> hitRects,
    required List<_PlacedSprite> placedSprites,
  }) {
    for (final b in buildings) {
      final rect = hitRects[b.id]!;
      final wp = engine.unproject(rect.x + rect.w * 0.5, rect.y + rect.h - 3.0);
      engine.castShadow(wp.x, wp.y, 0.55, 0.48, 1, 0.45);
    }
    for (final item in placedSprites) {
      if (item.isBuilding) continue;
      final wp = engine.unproject(item.cx.toDouble(), item.baseY.toDouble());
      final r = item.isLamp ? 0.14 : (item.sprite.w / 52.0).clamp(0.16, 0.36);
      engine.castShadow(wp.x, wp.y, item.isLamp ? 0.45 : 0.28, r, 1, 0.45);
    }
  }

  static void _blitBakeSprite({
    required PpEngine engine,
    required _PlacedSprite item,
    required TownLight light,
    required bool isDark,
  }) {
    final s = item.sprite;
    final left = item.cx - s.w ~/ 2;
    final top = item.baseY - s.h;
    final wp = engine.unproject(item.cx.toDouble(), item.baseY.toDouble());
    final dFoot = engine.project(wp.x, wp.y, 0).d + 0.04;

    for (var sy = 0; sy < s.h; sy++) {
      final iy = top + sy;
      if (iy < 0 || iy >= engine.H) continue;
      final d = dFoot + (s.h - sy) * 0.04;
      for (var sx = 0; sx < s.w; sx++) {
        final ix = left + sx;
        if (ix < 0 || ix >= engine.W) continue;
        final raw = s.px[sy * s.w + sx];
        if (((raw >> 24) & 0xFF) < 128) continue;

        var c = raw;
        if (item.isBuilding) {
          c = _transformBuildingPixel(
            c: raw,
            sx: sx,
            sy: sy,
            w: s.w,
            h: s.h,
            iy: iy,
            hasWindows: item.hasWindows,
            isOpen: item.isOpen,
            isDark: isDark,
            tint: item.tint,
            engine: engine,
          );
        }

        // Glow windows on open buildings stay warmly lit at evening/night.
        final isLitWindow =
            item.isBuilding &&
            item.hasWindows &&
            item.isOpen &&
            isDark &&
            c == _windowLit;
        final finalCol = isLitWindow ? _windowLit : light.apply(c);
        final i = iy * engine.W + ix;
        engine.pix[i] = finalCol;
        if (d > engine.zb[i]) {
          engine.zb[i] = d;
        }
      }
    }
  }

  static int _transformBuildingPixel({
    required int c,
    required int sx,
    required int sy,
    required int w,
    required int h,
    required int iy,
    required bool hasWindows,
    required bool isOpen,
    required bool isDark,
    required _TintProfile? tint,
    required PpEngine engine,
  }) {
    final r = c & 0xFF;
    final g = (c >> 8) & 0xFF;
    final b = (c >> 16) & 0xFF;
    final lum = (r * 77 + g * 150 + b * 29) >> 8;

    if (lum < 48) return c; // Preserve crisp dark outlines & crevices.

    final inFacadeBand =
        sy >= (h * 0.24).round() &&
        sy <= (h * 0.84).round() &&
        sx >= (w * 0.14).round() &&
        sx <= (w * 0.86).round();
    final isGlass =
        hasWindows &&
        inFacadeBand &&
        b > r + 4 &&
        b >= g - 8 &&
        lum >= 45 &&
        lum <= 220;

    if (!isOpen) {
      if (isGlass) {
        // Dark wooden shutter slats over locked building windows.
        return (iy % 2 == 0) ? engine.rgb(78, 54, 36) : engine.rgb(52, 34, 22);
      }
      // Desaturated cool-muted plaster/roof for locked buildings.
      final gray = r * 0.30 + g * 0.58 + b * 0.12;
      return engine.rgb(
        gray * 0.68 + r * 0.18,
        gray * 0.72 + g * 0.18,
        gray * 0.84 + b * 0.18 + 8,
      );
    }

    if (isDark && isGlass) {
      return _windowLit;
    }

    if (tint != null) {
      final sat = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
      final isRoofOrTrim = sy < (h * 0.44).round() || sat > 28;
      final mr = isRoofOrTrim ? tint.roofR : tint.wallR;
      final mg = isRoofOrTrim ? tint.roofG : tint.wallG;
      final mb = isRoofOrTrim ? tint.roofB : tint.wallB;
      return engine.rgb(r * mr, g * mg, b * mb);
    }

    return c;
  }

  static void _blitLitSprite({
    required PpEngine engine,
    required Sprite sprite,
    required int left,
    required int top,
    required TownLight light,
  }) {
    for (var sy = 0; sy < sprite.h; sy++) {
      final iy = top + sy;
      if (iy < 0 || iy >= engine.H) continue;
      for (var sx = 0; sx < sprite.w; sx++) {
        final ix = left + sx;
        if (ix < 0 || ix >= engine.W) continue;
        final c = sprite.px[sy * sprite.w + sx];
        if (((c >> 24) & 0xFF) < 128) continue;
        final i = iy * engine.W + ix;
        engine.pix[i] = light.apply(c);
        engine.zb[i] = math.max(engine.zb[i], engine.groundZ[i] + 0.5);
      }
    }
  }

  static void _paintLampPool({
    required PpEngine engine,
    required double cx,
    required double cy,
    required double radius,
  }) {
    const squash = 0.68;
    final ry = radius * squash;
    for (
      var iy = math.max(0, (cy - ry).floor());
      iy <= math.min(engine.H - 1, (cy + ry).ceil());
      iy++
    ) {
      for (
        var ix = math.max(0, (cx - radius).floor());
        ix <= math.min(engine.W - 1, (cx + radius).ceil());
        ix++
      ) {
        final i = iy * engine.W + ix;
        if (engine.ground[i] == 0 || engine.zb[i] != engine.groundZ[i]) {
          continue;
        }
        final nx = (ix + 0.5 - cx) / radius;
        final ny = (iy + 0.5 - cy) / ry;
        final q = nx * nx + ny * ny;
        if (q >= 1.0) continue;
        final f = (1.0 - q) * 1.0;
        if (f < engine.bayerAt(ix, iy) * 0.78) continue;
        final k = f.clamp(0.0, 1.0);
        final c = engine.pix[i];
        engine.pix[i] = engine.rgb(
          (c & 255) * (1.0 + k * 1.15) + 255 * k * 0.08,
          ((c >> 8) & 255) * (1.0 + k * 0.85) + 206 * k * 0.06,
          ((c >> 16) & 255) * (1.0 + k * 0.30) + 108 * k * 0.02,
        );
      }
    }
  }

  static void _brightenLanternGlobe({
    required PpEngine engine,
    required int lx,
    required int ly,
  }) {
    for (var dy = -2; dy <= 2; dy++) {
      final iy = ly + dy;
      if (iy < 0 || iy >= engine.H) continue;
      for (var dx = -2; dx <= 2; dx++) {
        final ix = lx + dx;
        if (ix < 0 || ix >= engine.W) continue;
        if (dx * dx + dy * dy <= 4) {
          engine.pix[iy * engine.W + ix] = (dx * dx + dy * dy <= 1)
              ? _lanternCore
              : _windowLit;
        }
      }
    }
  }

  static bool _isLandmarkBuilding(String id) =>
      id == 'town_beach' || id == 'town_fort';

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
