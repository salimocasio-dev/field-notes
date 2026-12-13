import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart' show TownLight;
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart'
    show TownSpriteFacing;

/// Immutable street centerline segment in both isometric `(u, v)` and world `(x, y)`.
final class TownMapStreetSegment {
  const TownMapStreetSegment({
    required this.au,
    required this.av,
    required this.bu,
    required this.bv,
    required this.ax,
    required this.ay,
    required this.bx,
    required this.by,
    required this.len,
    required this.du,
    required this.dv,
    required this.isCrosswalkZone,
  });

  final double au;
  final double av;
  final double bu;
  final double bv;
  final double ax;
  final double ay;
  final double bx;
  final double by;
  final double len;
  final double du;
  final double dv;
  final bool isCrosswalkZone;
}

/// Immutable paved entryway apron connecting a building door to its street node.
final class TownMapApron {
  const TownMapApron({
    required this.au,
    required this.av,
    required this.bu,
    required this.bv,
    required this.ax,
    required this.ay,
    required this.bx,
    required this.by,
    required this.len,
  });

  final double au;
  final double av;
  final double bu;
  final double bv;
  final double ax;
  final double ay;
  final double bx;
  final double by;
  final double len;
}

/// Static geometry specification for a Town Map building or landmark.
final class TownMapBuildingSpec {
  const TownMapBuildingSpec({
    required this.building,
    required this.lot,
    required this.isOpen,
    required this.archetype,
    required this.hitRect,
    this.doorGlowWorld,
  });

  final TownBuilding building;
  final ({double x, double y, double u, double v}) lot;
  final bool isOpen;
  final TownRoomArchetype archetype;
  final TownPicRect hitRect;
  final ({double x, double y, double u, double v})? doorGlowWorld;
}

/// Procedural foliage species scattered across open Town island grounds.
enum TownMapFoliageKind { palm, tree, bush }

/// Static decorative foliage element in isometric world coordinates.
final class TownMapFoliage {
  const TownMapFoliage({
    required this.x,
    required this.y,
    required this.u,
    required this.v,
    required this.kind,
    required this.size,
    required this.seed,
    required this.accentVariant,
  });

  final double x;
  final double y;
  final double u;
  final double v;
  final TownMapFoliageKind kind;
  final double size;
  final int seed;
  final int accentVariant;
}

/// Static street lamp post with pre-projected ground base and lantern head.
final class TownMapLamp {
  const TownMapLamp({
    required this.x,
    required this.y,
    required this.u,
    required this.v,
    required this.baseSx,
    required this.baseSy,
    required this.headSx,
    required this.headSy,
  });

  final double x;
  final double y;
  final double u;
  final double v;
  final double baseSx;
  final double baseSy;
  final double headSx;
  final double headSy;
}

/// Palette tone for a curbside parked vehicle's vector fallback.
enum TownMapVehicleTone { orange, teal, yellow }

/// Static curbside parked vehicle or vendor cart.
final class TownMapParkedVehicle {
  const TownMapParkedVehicle({
    required this.spriteId,
    required this.facing,
    required this.targetHeight,
    required this.x,
    required this.y,
    required this.u,
    required this.v,
    required this.fallbackTone,
  });

  final String spriteId;
  final TownSpriteFacing facing;
  final int targetHeight;
  final double x;
  final double y;
  final double u;
  final double v;
  final TownMapVehicleTone fallbackTone;
}

/// Pure-Dart immutable static Town Map scene graph for GPU Canvas rendering.
final class BakedMapEntry {
  const BakedMapEntry({
    required this.projection,
    required this.block,
    required this.light,
    required this.horizonY,
    required this.beachV,
    required this.beachUv,
    required this.squareUv,
    required this.parkUv,
    required this.nodeUvs,
    required this.streetSegments,
    required this.aprons,
    required this.buildings,
    required this.hitRects,
    required this.foliage,
    required this.lamps,
    required this.parkedVehicles,
    required this.fountainTops,
    required this.openDoorGlows,
    required this.hasOcean,
  });

  final TownLayoutProjection projection;
  final TownTimeBlock block;
  final TownLight light;
  final double horizonY;
  final double? beachV;
  final ({double u, double v, double x, double y})? beachUv;
  final ({double u, double v, double x, double y})? squareUv;
  final ({double u, double v, double x, double y})? parkUv;
  final Map<String, ({double u, double v, double x, double y})> nodeUvs;
  final List<TownMapStreetSegment> streetSegments;
  final List<TownMapApron> aprons;
  final List<TownMapBuildingSpec> buildings;
  final Map<String, TownPicRect> hitRects;
  final List<TownMapFoliage> foliage;
  final List<TownMapLamp> lamps;
  final List<TownMapParkedVehicle> parkedVehicles;
  final List<({double x, double y, double z})> fountainTops;
  final List<({double x, double y, double u, double v})> openDoorGlows;
  final bool hasOcean;
}

/// Pure-Dart static scene builder for the GPU Canvas Town Map.
abstract final class TownMapBake {
  /// Deterministic pure-Dart `[0, 1)` hash identical on VM and Web.
  static double hash2d(num a, num b) {
    final v =
        math.sin(a.toDouble() * 127.1 + b.toDouble() * 311.7) * 43758.5453123;
    return v - v.floorToDouble();
  }

  /// Deterministic pure-Dart 2D smooth value noise in `[0, 1]`.
  static double noise2d(double x, double y) {
    final ix = x.floorToDouble();
    final iy = y.floorToDouble();
    final fx = x - ix;
    final fy = y - iy;
    final ux = fx * fx * (3.0 - 2.0 * fx);
    final uy = fy * fy * (3.0 - 2.0 * fy);
    final a = hash2d(ix, iy);
    final b = hash2d(ix + 1.0, iy);
    final c = hash2d(ix, iy + 1.0);
    final d = hash2d(ix + 1.0, iy + 1.0);
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy;
  }

  /// Northern coastal shoreline `v(u)` curve in isometric coordinates.
  static double coastV(double u, double? beachV) {
    if (beachV == null) {
      return -34.0 + math.sin(u * 0.2) * 1.6;
    }
    return beachV -
        3.6 +
        math.sin(u * 0.24) * 2.1 +
        (u > 2.0 ? (u - 2.0) * 0.55 : 0.0);
  }

  /// Builds a static immutable [BakedMapEntry] in pure Dart.
  static BakedMapEntry bake({
    required TownLayout layout,
    required TownLayoutProjection projection,
    required TownTimeBlock block,
    required Set<String> openBuildingIds,
    TownPack? pack,
  }) {
    layout = TownStreetRouter.mapLayout(layout);
    final light = TownLight.of(block);
    final w = projection.canvasW.toDouble();
    final h = projection.canvasH.toDouble();
    final horizonY = math.min(h - 16.0, h * 0.14);

    // 1. Project street nodes, degrees, and street segments.
    final nodeUvs = <String, ({double u, double v, double x, double y})>{};
    final degreeByNode = <String, int>{};
    for (final s in layout.streets) {
      degreeByNode[s.fromNodeId] = (degreeByNode[s.fromNodeId] ?? 0) + 1;
      degreeByNode[s.toNodeId] = (degreeByNode[s.toNodeId] ?? 0) + 1;
    }
    for (final n in layout.nodes) {
      nodeUvs[n.id] = projection.layoutToWorld((x: n.x, y: n.y));
    }

    final segs = <TownMapStreetSegment>[];
    for (final s in layout.streets) {
      final pts = <({double u, double v, double x, double y})>[];
      final from = layout.nodeById(s.fromNodeId);
      if (from != null) {
        pts.add(projection.layoutToWorld((x: from.x, y: from.y)));
      }
      for (final wp in s.waypoints) {
        pts.add(projection.layoutToWorld(wp));
      }
      final to = layout.nodeById(s.toNodeId);
      if (to != null) {
        pts.add(projection.layoutToWorld((x: to.x, y: to.y)));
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
        segs.add(
          TownMapStreetSegment(
            au: a.u,
            av: a.v,
            bu: b.u,
            bv: b.v,
            ax: a.x,
            ay: a.y,
            bx: b.x,
            by: b.y,
            len: len,
            du: du / len,
            dv: dv / len,
            isCrosswalkZone: isCrosswalk,
          ),
        );
      }
    }

    final beachUv = nodeUvs['node_town_beach'];
    final squareUv = nodeUvs['node_town_square'];
    final parkUv = nodeUvs['node_town_park'];

    // 2. Building lots & entryway aprons.
    final buildingLots = <String, ({double x, double y, double u, double v})>{};
    for (final b in layout.buildings) {
      buildingLots[b.id] = projection.buildingLotWorld(b, layout);
    }

    final aprons = <TownMapApron>[];
    for (final b in layout.buildings) {
      if (b.id == 'town_park' ||
          b.id == 'town_beach' ||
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
      aprons.add(
        TownMapApron(
          au: luv.u,
          av: luv.v,
          bu: nuv.u,
          bv: nuv.v,
          ax: luv.x,
          ay: luv.y,
          bx: nuv.x,
          by: nuv.y,
          len: len,
        ),
      );
    }

    // 3. Buildings sorted back-to-front by lot.v, tie-break building.id.
    final sortedBuildings = [...layout.buildings]
      ..sort((a, b) {
        final va = buildingLots[a.id]!.v;
        final vb = buildingLots[b.id]!.v;
        final cmp = va.compareTo(vb);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final buildingSpecs = <TownMapBuildingSpec>[];
    final hitRects = <String, TownPicRect>{};
    final fountainTops = <({double x, double y, double z})>[];
    final openDoorGlows = <({double x, double y, double u, double v})>[];

    for (final b in sortedBuildings) {
      final lot = buildingLots[b.id]!;
      final isOpen = openBuildingIds.contains(b.id);
      final archetype = _classifyBuildingKind(b, pack);
      final hitRect = _computeHitRect(
        projection: projection,
        buildingId: b.id,
        archetype: archetype,
        lot: lot,
      );
      final doorGlow = _doorGlowFor(b.id, archetype, lot);
      if (isOpen && doorGlow != null) {
        openDoorGlows.add(doorGlow);
      }
      if (isOpen && b.id == 'town_square') {
        fountainTops.add((x: lot.x, y: lot.y, z: 1.55));
      }
      hitRects[b.id] = hitRect;
      buildingSpecs.add(
        TownMapBuildingSpec(
          building: b,
          lot: lot,
          isOpen: isOpen,
          archetype: archetype,
          hitRect: hitRect,
          doorGlowWorld: doorGlow,
        ),
      );
    }

    // 4. Foliage, street lamps, and curbside parked vehicles.
    final foliage = _scatterFoliage(
      projection: projection,
      nodeUvs: nodeUvs,
      segs: segs,
      buildingLots: buildingLots,
      beachV: beachUv?.v,
    );

    final lamps = _placeStreetLamps(
      projection: projection,
      layout: layout,
      nodeUvs: nodeUvs,
      degreeByNode: degreeByNode,
    );

    final parkedVehicles = _placeParkedVehicles(
      projection: projection,
      layout: layout,
      nodeUvs: nodeUvs,
    );

    // 5. Check whether any point below horizon lies north of coastV(u, beachV).
    var hasOcean = false;
    final beachV = beachUv?.v;
    for (double sy = horizonY + 1.0; sy < h && !hasOcean; sy += 6.0) {
      for (double sx = 0.0; sx <= w; sx += 6.0) {
        final uv = projection.unprojectCanvas(sx, sy);
        if (coastV(uv.u, beachV) - uv.v > 0.0) {
          hasOcean = true;
          break;
        }
      }
    }

    return BakedMapEntry(
      projection: projection,
      block: block,
      light: light,
      horizonY: horizonY,
      beachV: beachV,
      beachUv: beachUv,
      squareUv: squareUv,
      parkUv: parkUv,
      nodeUvs: Map.unmodifiable(nodeUvs),
      streetSegments: List.unmodifiable(segs),
      aprons: List.unmodifiable(aprons),
      buildings: List.unmodifiable(buildingSpecs),
      hitRects: Map.unmodifiable(hitRects),
      foliage: List.unmodifiable(foliage),
      lamps: List.unmodifiable(lamps),
      parkedVehicles: List.unmodifiable(parkedVehicles),
      fountainTops: List.unmodifiable(fountainTops),
      openDoorGlows: List.unmodifiable(openDoorGlows),
      hasOcean: hasOcean,
    );
  }

  static TownPicRect _computeHitRect({
    required TownLayoutProjection projection,
    required String buildingId,
    required TownRoomArchetype archetype,
    required ({double x, double y, double u, double v}) lot,
  }) {
    final cx = lot.x;
    final cy = lot.y;
    final (
      double x0,
      double x1,
      double y0,
      double y1,
      double z0,
      double z1,
    ) = switch (buildingId) {
      'family_house' => (cx - 1.60, cx + 1.60, cy - 1.30, cy + 1.80, 0.0, 2.95),
      'home' => (cx - 1.30, cx + 1.75, cy - 1.05, cy + 1.50, 0.0, 2.05),
      'grocery_store' ||
      'corner_shop' => (cx - 1.50, cx + 1.50, cy - 1.15, cy + 1.85, 0.0, 2.15),
      'diner' => (cx - 1.45, cx + 1.45, cy - 1.10, cy + 1.95, 0.0, 2.05),
      'town_square' => (cx - 2.15, cx + 2.15, cy - 1.85, cy + 1.05, 0.0, 1.75),
      'town_park' => (cx - 1.75, cx + 1.75, cy - 1.95, cy + 1.20, 0.0, 2.50),
      'bus_stop' => (cx - 1.00, cx + 1.45, cy - 0.75, cy + 0.65, 0.0, 1.70),
      'town_beach' => (cx - 1.80, cx + 1.70, cy - 1.60, cy + 1.40, 0.0, 2.80),
      'clothing_shop' => (
        cx - 1.35,
        cx + 1.35,
        cy - 1.05,
        cy + 1.65,
        0.0,
        2.15,
      ),
      'pharmacy' => (cx - 1.35, cx + 1.35, cy - 1.05, cy + 1.15, 0.0, 2.15),
      'clinic' => (cx - 1.50, cx + 1.50, cy - 1.10, cy + 1.55, 0.0, 2.65),
      'bank' => (cx - 1.50, cx + 1.50, cy - 1.10, cy + 1.55, 0.0, 2.55),
      'garage' => (cx - 1.45, cx + 1.45, cy - 1.15, cy + 1.25, 0.0, 2.05),
      'workplace' => (cx - 1.45, cx + 1.45, cy - 1.10, cy + 1.20, 0.0, 3.65),
      _ => switch (archetype) {
        TownRoomArchetype.plaza => (
          cx - 1.45,
          cx + 1.45,
          cy - 1.05,
          cy + 0.95,
          0.0,
          1.35,
        ),
        TownRoomArchetype.home => (
          cx - 1.50,
          cx + 1.50,
          cy - 1.20,
          cy + 1.20,
          0.0,
          2.85,
        ),
        TownRoomArchetype.shop => (
          cx - 1.40,
          cx + 1.40,
          cy - 1.05,
          cy + 1.60,
          0.0,
          2.10,
        ),
      },
    };

    var minSx = double.infinity;
    var maxSx = double.negativeInfinity;
    var minSy = double.infinity;
    var maxSy = double.negativeInfinity;
    for (final wx in [x0, x1]) {
      for (final wy in [y0, y1]) {
        for (final wz in [z0, z1]) {
          final p = projection.projectWorld(wx, wy, wz);
          if (p.x < minSx) minSx = p.x;
          if (p.x > maxSx) maxSx = p.x;
          if (p.y < minSy) minSy = p.y;
          if (p.y > maxSy) maxSy = p.y;
        }
      }
    }

    var x = minSx - 2.0;
    var y = minSy - 2.0;
    var rw = (maxSx - minSx) + 4.0;
    var rh = (maxSy - minSy) + 4.0;
    if (rw < 26.0) {
      x -= (26.0 - rw) * 0.5;
      rw = 26.0;
    }
    if (rh < 26.0) {
      y -= (26.0 - rh) * 0.5;
      rh = 26.0;
    }
    final maxW = projection.canvasW.toDouble();
    final maxH = projection.canvasH.toDouble();
    rw = math.min(rw, maxW);
    rh = math.min(rh, maxH);
    x = TownRoomArt.clampDouble(x, 0.0, maxW - rw);
    y = TownRoomArt.clampDouble(y, 0.0, maxH - rh);
    return (x: x, y: y, w: rw, h: rh);
  }

  static ({double x, double y, double u, double v})? _doorGlowFor(
    String buildingId,
    TownRoomArchetype archetype,
    ({double x, double y, double u, double v}) lot,
  ) {
    final cx = lot.x;
    final cy = lot.y;
    final ({double x, double y})? pt = switch (buildingId) {
      'family_house' => (x: cx + 0.25, y: cy + 1.1 + 0.75),
      'home' => (x: cx + 0.05, y: cy + 1.05 + 0.55),
      'grocery_store' || 'corner_shop' => (x: cx, y: cy + 1.15 + 0.75),
      'diner' => (x: cx - 0.5, y: cy + 1.1 + 0.6),
      'clothing_shop' || 'pharmacy' => (x: cx - 0.45, y: cy + 1.05 + 0.65),
      'clinic' || 'workplace' => (x: cx, y: cy + 1.1 + 0.6),
      'bank' => (x: cx, y: cy + 1.1 + 0.65),
      'garage' => (x: cx, y: cy + 1.15 + 0.6),
      'town_square' || 'town_park' || 'bus_stop' || 'town_beach' => null,
      _ => switch (archetype) {
        TownRoomArchetype.plaza => null,
        TownRoomArchetype.home => (x: cx + 0.25, y: cy + 1.05 + 0.6),
        TownRoomArchetype.shop => (x: cx, y: cy + 1.05 + 0.6),
      },
    };
    if (pt == null) return null;
    final uv = TownLayoutProjection.worldToUv(pt.x, pt.y);
    return (x: pt.x, y: pt.y, u: uv.u, v: uv.v);
  }

  static List<TownMapFoliage> _scatterFoliage({
    required TownLayoutProjection projection,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
    required List<TownMapStreetSegment> segs,
    required Map<String, ({double x, double y, double u, double v})>
    buildingLots,
    required double? beachV,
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
    if (!minU.isFinite) return const [];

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

    final result = <TownMapFoliage>[];
    final w = projection.canvasW.toDouble();
    final h = projection.canvasH.toDouble();

    for (var k = 0; k < 140; k++) {
      final u = (minU - 6.0) + hash2d(k, 17) * ((maxU - minU) + 12.0);
      final v = (minV - 5.0) + hash2d(k, 31) * ((maxV - minV) + 13.0);
      final coast = coastV(u, beachV);
      final sd = coast - v;
      if (sd > -0.8) continue;
      if (!isClearSpot(u, v)) continue;

      final wp = TownLayoutProjection.uvToWorld(u, v);
      final p = projection.projectWorld(wp.x, wp.y, 0.0);
      if (p.x < 8.0 || p.x > w - 8.0 || p.y < 24.0 || p.y > h - 8.0) {
        continue;
      }

      if (sd > -3.9) {
        if (hash2d(k, 43) < 0.36) {
          result.add(
            TownMapFoliage(
              x: wp.x,
              y: wp.y,
              u: u,
              v: v,
              kind: TownMapFoliageKind.palm,
              size: 2.2 + hash2d(k, 47) * 0.7,
              seed: k,
              accentVariant: 0,
            ),
          );
        }
      } else if (hash2d(k, 53) < 0.24) {
        result.add(
          TownMapFoliage(
            x: wp.x,
            y: wp.y,
            u: u,
            v: v,
            kind: TownMapFoliageKind.tree,
            size: 0.42 + hash2d(k, 59) * 0.14,
            seed: k * 13,
            accentVariant: 0,
          ),
        );
      } else if (hash2d(k, 61) < 0.48) {
        result.add(
          TownMapFoliage(
            x: wp.x,
            y: wp.y,
            u: u,
            v: v,
            kind: TownMapFoliageKind.bush,
            size: 0.26 + hash2d(k, 67) * 0.18,
            seed: k,
            accentVariant: hash2d(k, 71) > 0.5 ? 1 : 0,
          ),
        );
      }
    }
    return result;
  }

  static List<TownMapLamp> _placeStreetLamps({
    required TownLayoutProjection projection,
    required TownLayout layout,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
    required Map<String, int> degreeByNode,
  }) {
    final sortedNodes = [...layout.nodes]
      ..sort((a, b) {
        final da = degreeByNode[a.id] ?? 0;
        final db = degreeByNode[b.id] ?? 0;
        final cmp = db.compareTo(da);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final lamps = <TownMapLamp>[];
    final w = projection.canvasW.toDouble();
    final h = projection.canvasH.toDouble();

    for (final node in sortedNodes) {
      if (lamps.length >= 7) break;
      final nuv = nodeUvs[node.id];
      if (nuv == null) continue;
      final lu = nuv.u + 1.15;
      final lv = nuv.v + 0.85;
      var tooClose = false;
      for (final existing in lamps) {
        final du = lu - existing.u;
        final dv = lv - existing.v;
        if (du * du + dv * dv < 6.0 * 6.0) {
          tooClose = true;
          break;
        }
      }
      if (tooClose) continue;

      final wp = TownLayoutProjection.uvToWorld(lu, lv);
      final pBase = projection.projectWorld(wp.x, wp.y, 0.0);
      if (pBase.x < 8.0 ||
          pBase.x > w - 8.0 ||
          pBase.y < 24.0 ||
          pBase.y > h - 6.0) {
        continue;
      }
      final pHead = projection.projectWorld(wp.x, wp.y, 1.62);
      lamps.add(
        TownMapLamp(
          x: wp.x,
          y: wp.y,
          u: lu,
          v: lv,
          baseSx: pBase.x,
          baseSy: pBase.y,
          headSx: pHead.x,
          headSy: pHead.y,
        ),
      );
    }
    return lamps;
  }

  static List<TownMapParkedVehicle> _placeParkedVehicles({
    required TownLayoutProjection projection,
    required TownLayout layout,
    required Map<String, ({double u, double v, double x, double y})> nodeUvs,
  }) {
    final ids = {for (final b in layout.buildings) b.id};
    final result = <TownMapParkedVehicle>[];
    final w = projection.canvasW.toDouble();
    final h = projection.canvasH.toDouble();

    void parkAt(
      String buildingId,
      String spriteId,
      TownSpriteFacing facing,
      int height,
      double du,
      double dv,
      TownMapVehicleTone fallbackTone,
    ) {
      final b = layout.buildingById(buildingId);
      if (b == null) return;
      final nuv = nodeUvs[b.nodeId];
      if (nuv == null) return;
      final pu = nuv.u + du;
      final pv = nuv.v + dv;
      final wp = TownLayoutProjection.uvToWorld(pu, pv);
      final p = projection.projectWorld(wp.x, wp.y, 0.0);
      if (p.x < 10.0 || p.x > w - 10.0 || p.y < 24.0 || p.y > h - 6.0) {
        return;
      }
      result.add(
        TownMapParkedVehicle(
          spriteId: spriteId,
          facing: facing,
          targetHeight: height,
          x: wp.x,
          y: wp.y,
          u: pu,
          v: pv,
          fallbackTone: fallbackTone,
        ),
      );
    }

    if (ids.contains('town_square')) {
      parkAt(
        'town_square',
        'veh_food_cart',
        TownSpriteFacing.front,
        15,
        1.75,
        -0.55,
        TownMapVehicleTone.orange,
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
        TownMapVehicleTone.teal,
      );
    } else if (ids.contains('home')) {
      parkAt(
        'home',
        'veh_car_sedan',
        TownSpriteFacing.back,
        13,
        1.35,
        0.55,
        TownMapVehicleTone.teal,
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
        TownMapVehicleTone.yellow,
      );
    }
    return result;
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
}
