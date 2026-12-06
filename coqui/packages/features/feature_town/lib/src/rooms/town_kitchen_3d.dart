import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_room_art.dart';

/// True 3D 4-corner cutaway diorama builder and cache for `family_house_kitchen`.
final class TownKitchen3dScene {
  TownKitchen3dScene({this.pointPack, this.angledPropPack});

  final TownPointPack? pointPack;
  final TownAngledPropPack? angledPropPack;

  final int width = 1260;
  final int height = 1080;
  final double scale = 138.0;
  final double originX = 0.0;
  final double originY = 150.0;

  static const int roomMarginX = 48;
  static const int roomMarginY = 72;

  static const double halfW = 3.0;
  static const double halfD = 2.6;
  static const double wallH = 2.75;
  static const double wallT = 0.18;
  static const double stoveTopZ = 0.96;
  static const double tableTopZ = 0.86;

  /// Canonical 2D floor layout bounds mapped onto `[-3.0..+3.0] x [-2.6..+2.6]` meters.
  static const Town3dFloorSpace floorSpace = Town3dFloorSpace(
    minLx: 20.0,
    maxLx: 196.0,
    minLy: 196.0,
    maxLy: 364.0,
    minWx: -halfW,
    maxWx: halfW,
    minWy: -halfD,
    maxWy: halfD,
  );

  /// Walkable canonical spots for the kitchen cast.
  static const Map<String, TownPoint> safeSpots = {
    'spawn': (x: 112.0, y: 318.0),
    'mama_spot': (x: 84.0, y: 300.0),
    'abuela': (x: 102.0, y: 244.0),
    'papa': (x: 68.0, y: 286.0),
  };

  /// Computes the integer-scaled [StoryFrame] for a 3D kitchen viewport.
  static StoryFrame stageFrameForViewport({
    required double availW,
    required double availH,
    required double dpr,
    required int pictureW,
    required int pictureH,
    required int cameraZoom,
  }) {
    final devW = math.max(1.0, availW * dpr);
    final devH = math.max(1.0, availH * dpr);
    int roundUp6(int v) => ((v + 5) ~/ 6) * 6;
    int roundDown6(int v) => math.max(6, (v ~/ 6) * 6);
    final maxPicW = roundDown6(pictureW);
    final maxPicH = roundDown6(pictureH);
    if (cameraZoom > 1) {
      final maxPlayH = math.max(306.0, (pictureH - 2 * roomMarginY).toDouble());
      final k = math.max(1, (devH / maxPlayH).ceil());
      final w = math.min(maxPicW, math.max(12, roundUp6((devW / k).ceil())));
      final h = math.min(maxPicH, math.max(12, roundUp6((devH / k).ceil())));
      return StoryFrame(w, h, k);
    }
    final fit = math.min(devW / pictureW, devH / pictureH);
    if (fit >= 1.0) {
      final k = math.max(1, fit.floor());
      return StoryFrame(maxPicW, maxPicH, k);
    }
    final w = math.min(
      maxPicW,
      math.max(12, roundDown6((pictureW * fit).floor())),
    );
    final h = math.min(
      maxPicH,
      math.max(12, roundDown6((pictureH * fit).floor())),
    );
    return StoryFrame(w, h, 1);
  }

  /// Solid floor footprints matching the 3D kitchen furniture placements.
  late final List<TownObstacleRect> obstacles = List.unmodifiable([
    floorSpace.obstacleRect(-1.89, -2.60, -1.05, -1.58, 'counter_l'),
    floorSpace.obstacleRect(0.05, -2.60, 2.75, -1.58, 'counter_r'),
    floorSpace.obstacleRect(-0.92, -2.60, -0.08, -1.58, 'prop_stove'),
    floorSpace.obstacleRect(-2.94, -1.77, -1.90, -1.09, 'prop_fridge'),
    floorSpace.obstacleRect(0.49, -0.01, 1.87, 1.37, 'prop_dining_table'),
    floorSpace.obstacleRect(1.95, 0.39, 2.53, 0.97, 'prop_bistro_chair'),
    floorSpace.obstacleRect(-2.68, 1.27, -2.16, 1.69, 'prop_trash_bin'),
    floorSpace.obstacleRect(2.09, -1.03, 2.83, -0.33, 'prop_houseplant'),
  ]);

  /// Maximum number of `(timeBlock, corner)` bakes held simultaneously.
  static const int maxCachedCorners = 4;

  final Map<TownRoomCorner, PpEngine> _engines = {};
  final Map<(TownTimeBlock, TownRoomCorner), Town3dCornerBake> _cache = {};

  /// Number of corner bakes currently retained in the LRU cache.
  int get cachedBakeCount => _cache.length;

  /// Returns the lazily baked 3D corner state for `([block], [corner])`.
  ///
  /// Retains at most [maxCachedCorners] LRU entries and reuses one [PpEngine]
  /// per [TownRoomCorner] across time-block changes.
  Town3dCornerBake bakeFor(TownTimeBlock block, TownRoomCorner corner) {
    final key = (block, corner);
    final existing = _cache.remove(key);
    if (existing != null) {
      _cache[key] = existing;
      return existing;
    }
    _cache.removeWhere((k, _) => k.$2 == corner);
    final baked = _bake(block, corner);
    _cache[key] = baked;
    while (_cache.length > maxCachedCorners) {
      _cache.remove(_cache.keys.first);
    }
    return baked;
  }

  /// Projects a canonical layout floor position `(lx, ly)` in [corner] view.
  ({double x, double y, double d}) projectFloor(
    double lx,
    double ly,
    TownRoomCorner corner, {
    TownTimeBlock block = TownTimeBlock.morning,
  }) => bakeFor(block, corner).projectFloor(lx, ly);

  /// Hysteresis-guarded corner suggestion from the player's canonical floor position `(lx, ly)`.
  TownRoomCorner suggestCornerForPlayer(
    double lx,
    double ly,
    TownRoomCorner current,
  ) {
    final w = floorSpace.toWorld(lx, ly);
    final wx = w.x;
    final wy = w.y;

    if (wx.abs() < 1.45 && wy > -1.45 && wy < 1.65) {
      return current;
    }

    final keepCurrent = switch (current) {
      TownRoomCorner.se => wx < 1.75 && wy < 1.95,
      TownRoomCorner.sw => wx > -1.75 && wy < 1.95,
      TownRoomCorner.nw => wx > -1.75 && wy > -1.25,
      TownRoomCorner.ne => wx < 1.75 && wy > -1.25,
    };
    if (keepCurrent) return current;

    if (wy >= 1.95) {
      return wx >= 0 ? TownRoomCorner.nw : TownRoomCorner.ne;
    }
    return wx <= 0 ? TownRoomCorner.se : TownRoomCorner.sw;
  }

  Town3dCornerBake _bake(TownTimeBlock block, TownRoomCorner corner) {
    final e = _engines.putIfAbsent(
      corner,
      () => PpEngine(
        w: width,
        h: height,
        s: scale,
        originX: originX,
        originY: originY,
        yaw: corner.yaw,
      ),
    );
    final b = PpBuild(e);
    final (centerRgb, edgeRgb) = switch (block) {
      TownTimeBlock.evening => (const [26, 23, 30], const [17, 15, 22]),
      TownTimeBlock.night => (const [18, 20, 30], const [12, 14, 22]),
      _ => (const [38, 33, 36], const [24, 21, 26]),
    };
    final cxBg = width * 0.5;
    final cyBg = height * 0.46;
    for (var py = 0; py < height; py++) {
      final dy = (py - cyBg) / (height * 0.58);
      final vert = 1.0 - (py / math.max(1, height - 1)) * 0.25;
      final rowOff = py * width;
      for (var px = 0; px < width; px++) {
        final dx = (px - cxBg) / (width * 0.58);
        final r2 = (dx * dx + dy * dy).clamp(0.0, 1.0);
        final t = ((1.0 - r2) * vert).clamp(0.0, 1.0);
        e.pix[rowOff + px] = e.rgb(
          e.lerp(edgeRgb[0], centerRgb[0], t),
          e.lerp(edgeRgb[1], centerRgb[1], t),
          e.lerp(edgeRgb[2], centerRgb[2], t),
        );
      }
    }
    e.zb.fillRange(0, e.zb.length, -100.0);
    e.ground.fillRange(0, e.ground.length, 0);
    e.groundZ.fillRange(0, e.groundZ.length, -100.0);
    e.kinds.fillRange(0, e.kinds.length, 0);
    e.staticShadow.fillRange(0, e.staticShadow.length, 0);
    e.shadowMask.fillRange(0, e.shadowMask.length, 0);

    // 1. Floor checkerboard terracotta & cream tiles, then mark exact ground pixels.
    b.planeFace(
      [-halfW, -halfD, 0.0],
      [halfW * 2, 0.0, 0.0],
      [0.0, halfD * 2, 0.0],
      (u, v, _, _) {
        final wx = -halfW + u * (halfW * 2);
        final wy = -halfD + v * (halfD * 2);
        const tile = 0.75;
        final tx = ((wx + halfW) / tile).floor();
        final ty = ((wy + halfD) / tile).floor();
        final fx = ((wx + halfW) / tile) - tx;
        final fy = ((wy + halfD) / tile) - ty;
        if (fx < 0.035 || fy < 0.035) {
          return e.rgb(156, 126, 102);
        }
        final isTerracotta = ((tx + ty) & 1) == 0;
        final base = isTerracotta
            ? const [214, 128, 92]
            : const [244, 230, 196];
        final n = (e.noise(wx * 2.5, wy * 2.5) - 0.5) * 14.0;
        return e.rgb(base[0] + n, base[1] + n, base[2] + n);
      },
    );
    TownRoom3dRenderer.markFloorGround(e);

    // 2. Architectural cutaway floor slab sides along all 4 outer room edges.
    _drawSlabSides(e, b);

    // 3. Four walls with automatic camera-facing cutaway.
    _drawWalls(e, b, block);

    // 4. South doorway threshold mat (always drawn in all 4 corners) + doorway frame when South is visible.
    _drawSouthDoorway(e, b, block);

    // 5. Built-in kitchen counters, sink, faucet, and oak wall shelves.
    _drawCountersAndShelves(e, b);

    // 6. High-res angled props (with TPP1 / procedural fallback) + ceramic canisters + hit targets.
    final hitTargets = <Town3dHitTarget>[];
    _placePropsAndTargets(e, b, corner, block, hitTargets);

    // 7. Apply shadows onto the 3D floor only, then time grading and light pools.
    e.applyShadows(e.groundZ);
    TownRoom3dRenderer.applyFloorSunPatch(
      e,
      centerX: 0.55,
      centerY: -0.95,
      radiusX: 1.55,
      radiusY: 1.25,
      block: block,
    );
    TownRoom3dRenderer.applyTimeGrading(e, block);
    TownRoom3dRenderer.applyCeilingLampPool(e, wx: 0.0, wy: -0.1, block: block);

    e.bakedPix.setRange(0, e.pix.length, e.pix);
    e.bakedZ.setRange(0, e.zb.length, e.zb);
    final baked = BakedSet.capture(e);

    final doorwayRects = <String, TownPicRect>{};
    final touchRects = <String, TownPicRect>{};
    final itemRects = <String, TownPicRect>{};
    for (final t in hitTargets) {
      final r = t.screenRect(width, height);
      if (t.doorwayId != null) doorwayRects[t.doorwayId!] = r;
      if (t.touchAreaId != null) touchRects[t.touchAreaId!] = r;
      if (t.itemId != null) itemRects[t.itemId!] = r;
    }

    return Town3dCornerBake(
      corner: corner,
      block: block,
      baked: baked,
      engine: e,
      floorSpace: floorSpace,
      hitTargets: List.unmodifiable(hitTargets),
      doorwayRects: Map.unmodifiable(doorwayRects),
      touchRects: Map.unmodifiable(touchRects),
      itemRects: Map.unmodifiable(itemRects),
      light: TownLight.of(block),
    );
  }

  void _drawSlabSides(PpEngine e, PpBuild b) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
    const slabZ = -0.22;
    const slabH = 0.22;

    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace([-outerW, outerD, slabZ], [outerW * 2, 0.0, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => b.shade(const [118, 72, 54], 1.8, u * 6, v));
    }
    if (e.cameraFacing(0, -1) > 0) {
      b.planeFace([-outerW, -outerD, slabZ], [outerW * 2, 0.0, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => b.shade(const [118, 72, 54], 1.4, u * 6, v));
    }
    if (e.cameraFacing(1, 0) > 0) {
      b.planeFace([outerW, -outerD, slabZ], [0.0, outerD * 2, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => b.shade(const [104, 64, 48], 1.3, u * 6, v));
    }
    if (e.cameraFacing(-1, 0) > 0) {
      b.planeFace([-outerW, -outerD, slabZ], [0.0, outerD * 2, 0.0], [
        0.0,
        0.0,
        slabH,
      ], (u, v, _, _) => b.shade(const [104, 64, 48], 1.5, u * 6, v));
    }

    // Top margin ring under cutaway wall zones so outer perimeter reads solid.
    const marginTone = [92, 62, 48];
    b.planeFace([-outerW, -outerD, -0.004], [outerW * 2, 0.0, 0.0], [
      0.0,
      wallT,
      0.0,
    ], (u, v, _, _) => b.shade(marginTone, 2.2, u, v));
    b.planeFace([-outerW, halfD, -0.004], [outerW * 2, 0.0, 0.0], [
      0.0,
      wallT,
      0.0,
    ], (u, v, _, _) => b.shade(marginTone, 2.2, u, v));
    b.planeFace([-outerW, -halfD, -0.004], [wallT, 0.0, 0.0], [
      0.0,
      halfD * 2,
      0.0,
    ], (u, v, _, _) => b.shade(marginTone, 2.2, u, v));
    b.planeFace([halfW, -halfD, -0.004], [wallT, 0.0, 0.0], [
      0.0,
      halfD * 2,
      0.0,
    ], (u, v, _, _) => b.shade(marginTone, 2.2, u, v));
  }

  int _wallSurfaceColor(
    PpEngine e,
    PpBuild b,
    double along,
    double z,
    double shadeBias,
  ) {
    if (z <= 0.16) {
      return b.shade(const [236, 232, 214], 2.5 + shadeBias, along, z, 0.08);
    }
    if (z <= 1.18) {
      const tileSize = 0.24;
      final gx = (along / tileSize) - (along / tileSize).floor();
      final gz = ((z - 0.16) / tileSize) - ((z - 0.16) / tileSize).floor();
      if (gx < 0.06 || gz < 0.06) {
        return e.rgb(188, 212, 224);
      }
      return b.shade(const [150, 196, 222], 2.7 + shadeBias, along, z, 0.10);
    }
    if (z <= 2.62) {
      return b.shade(const [244, 232, 200], 2.50 + shadeBias, along, z, 0.08);
    }
    return b.shade(const [180, 134, 88], 2.4 + shadeBias, along, z, 0.08);
  }

  void _drawWalls(PpEngine e, PpBuild b, TownTimeBlock block) {
    const outerW = halfW + wallT;
    const outerD = halfD + wallT;
    const capColor = [164, 126, 94];
    const curbH = 0.10;

    final northVisible = e.cameraFacing(0, 1) > 0;
    final southVisible = e.cameraFacing(0, -1) > 0;
    final westVisible = e.cameraFacing(1, 0) > 0;
    final eastVisible = e.cameraFacing(-1, 0) > 0;

    // North wall (y = -halfD, thickness outward to -outerD)
    if (northVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2);
          final z = v * wallH;
          // Cut window opening x in [0.18, 1.52], z in [1.18, 2.34]
          if (wx >= 0.18 && wx <= 1.52 && z >= 1.18 && z <= 2.34) return 0;
          return _wallSurfaceColor(e, b, wx, z, 0.05);
        },
      );
      b.planeFace([-outerW, -outerD, wallH], [outerW * 2, 0.0, 0.0], [
        0.0,
        wallT,
        0.0,
      ], (u, v, _, _) => b.shade(capColor, 3.0, u, v));
      _drawNorthWindow(e, b, block);
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, outerW, -halfD, curbH, capColor);
    }

    // South wall (y = +halfD, thickness outward to +outerD)
    if (southVisible) {
      b.planeFace(
        [-halfW, halfD, 0.0],
        [halfW * 2, 0.0, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wx = -halfW + u * (halfW * 2);
          final z = v * wallH;
          if (wx >= -0.72 && wx <= 0.72 && z <= 2.12) return 0;
          return _wallSurfaceColor(e, b, wx, z, -0.10);
        },
      );
      b.planeFace([-outerW, halfD, wallH], [outerW * 2, 0.0, 0.0], [
        0.0,
        wallT,
        0.0,
      ], (u, v, _, _) => b.shade(capColor, 3.0, u, v));
    } else {
      // Split cutaway curb on either side of door_to_living (-0.72..+0.72).
      b.fastBlock(-outerW, halfD, 0.0, -0.72, outerD, curbH, capColor);
      b.fastBlock(0.72, halfD, 0.0, outerW, outerD, curbH, capColor);
    }

    // West wall (x = -halfW, thickness outward to -outerW)
    if (westVisible) {
      b.planeFace(
        [-halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wy = -halfD + u * (halfD * 2);
          final z = v * wallH;
          return _wallSurfaceColor(e, b, wy, z, -0.25);
        },
      );
      b.planeFace([-outerW, -outerD, wallH], [wallT, 0.0, 0.0], [
        0.0,
        outerD * 2,
        0.0,
      ], (u, v, _, _) => b.shade(capColor, 2.9, u, v));
    } else {
      b.fastBlock(-outerW, -outerD, 0.0, -halfW, outerD, curbH, capColor);
    }

    // East wall (x = +halfW, thickness outward to +outerW)
    if (eastVisible) {
      b.planeFace(
        [halfW, -halfD, 0.0],
        [0.0, halfD * 2, 0.0],
        [0.0, 0.0, wallH],
        (u, v, _, _) {
          final wy = -halfD + u * (halfD * 2);
          final z = v * wallH;
          return _wallSurfaceColor(e, b, wy, z, -0.30);
        },
      );
      b.planeFace([halfW, -outerD, wallH], [wallT, 0.0, 0.0], [
        0.0,
        outerD * 2,
        0.0,
      ], (u, v, _, _) => b.shade(capColor, 2.9, u, v));
    } else {
      b.fastBlock(halfW, -outerD, 0.0, outerW, outerD, curbH, capColor);
    }
  }

  void _drawNorthWindow(PpEngine e, PpBuild b, TownTimeBlock block) {
    const wx0 = 0.18;
    const wx1 = 1.52;
    const wz0 = 1.18;
    const wz1 = 2.34;
    const wyGlass = -halfD - 0.12;
    final isNight = block == TownTimeBlock.night;
    final isEvening = block == TownTimeBlock.evening;

    // Exterior sky & tropical foliage vista behind the recessed window.
    b.planeFace(
      [wx0, wyGlass, wz0],
      [wx1 - wx0, 0.0, 0.0],
      [0.0, 0.0, wz1 - wz0],
      (u, v, _, _) {
        if (isNight) {
          final star = e.hash((u * 40).truncate(), (v * 32).truncate()) > 0.96;
          return star ? e.rgb(245, 240, 210) : e.rgb(24, 38, 72);
        }
        if (isEvening) {
          return e.rgb(
            e.lerp(186, 86, v),
            e.lerp(116, 78, v),
            e.lerp(132, 138, v),
          );
        }
        // Sunlit tropical sky with leafy garden silhouette along bottom third.
        final leafLine =
            0.24 + 0.10 * math.sin(u * 9.0) + 0.06 * math.cos(u * 17);
        if (v < leafLine) {
          return b.shade(const [72, 134, 68], 2.6, u * 4, v * 4, 0.4);
        }
        return e.rgb(
          e.lerp(184, 118, v),
          e.lerp(232, 198, v),
          e.lerp(248, 238, v),
        );
      },
    );

    // Window wooden frame & cross muntins at y = -halfD - 0.03.
    const frameC = [238, 230, 212];
    b.fastBlock(
      wx0 - 0.05,
      -halfD - 0.08,
      wz0 - 0.05,
      wx1 + 0.05,
      -halfD + 0.02,
      wz0 + 0.04,
      frameC,
    );
    b.fastBlock(
      wx0 - 0.05,
      -halfD - 0.08,
      wz1 - 0.03,
      wx1 + 0.05,
      -halfD + 0.02,
      wz1 + 0.05,
      frameC,
    );
    b.fastBlock(
      wx0 - 0.05,
      -halfD - 0.08,
      wz0,
      wx0 + 0.04,
      -halfD + 0.02,
      wz1,
      frameC,
    );
    b.fastBlock(
      wx1 - 0.04,
      -halfD - 0.08,
      wz0,
      wx1 + 0.05,
      -halfD + 0.02,
      wz1,
      frameC,
    );
    // Cross muntins.
    final cx = (wx0 + wx1) * 0.5;
    final cz = (wz0 + wz1) * 0.5;
    b.fastBlock(
      cx - 0.025,
      -halfD - 0.08,
      wz0,
      cx + 0.025,
      -halfD - 0.02,
      wz1,
      frameC,
    );
    b.fastBlock(
      wx0,
      -halfD - 0.08,
      cz - 0.025,
      wx1,
      -halfD - 0.02,
      cz + 0.025,
      frameC,
    );
  }

  void _drawSouthDoorway(PpEngine e, PpBuild b, TownTimeBlock block) {
    // Warm woven terracotta/wood 3D floor threshold mat right inside South doorway.
    b.planeFace([-0.72, 2.24, 0.02], [1.44, 0.0, 0.0], [0.0, 0.36, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final border = u < 0.06 || u > 0.94 || v < 0.10 || v > 0.90;
      if (border) return e.rgb(142, 88, 56);
      final stripe = ((u * 12).floor() + (v * 4).floor()).isEven;
      return stripe ? e.rgb(198, 120, 78) : e.rgb(218, 152, 98);
    });
    b.fastBlock(-0.72, 2.24, 0.0, 0.72, 2.60, 0.02, const [134, 84, 52]);

    if (e.cameraFacing(0, -1) > 0) {
      // Clean warm living-room interior glimpse + wooden door jambs & header.
      final isNight = block == TownTimeBlock.night;
      final floorRgb = isNight ? const [54, 46, 56] : const [176, 132, 88];
      final wallRgb = isNight ? const [48, 52, 74] : const [184, 156, 122];
      b.planeFace(
        [-0.72, halfD + 0.14, 0.0],
        [1.44, 0.0, 0.0],
        [0.0, 0.0, 2.12],
        (u, v, _, _) {
          if (v < 0.18) {
            return e.rgb(floorRgb[0], floorRgb[1], floorRgb[2]);
          }
          final grad = 0.94 + 0.08 * v;
          return e.rgb(wallRgb[0] * grad, wallRgb[1] * grad, wallRgb[2] * grad);
        },
      );
      const jamb = [148, 100, 62];
      b.fastBlock(-0.78, halfD - 0.04, 0.0, -0.68, halfD + 0.16, 2.16, jamb);
      b.fastBlock(0.68, halfD - 0.04, 0.0, 0.78, halfD + 0.16, 2.16, jamb);
      b.fastBlock(-0.78, halfD - 0.04, 2.08, 0.78, halfD + 0.16, 2.18, jamb);
    }
  }

  void _drawCountersAndShelves(PpEngine e, PpBuild b) {
    const cabBody = [226, 224, 206];
    const woodTop = [196, 146, 98];

    void drawCabinetRun(double x0, double x1) {
      b.fastBlock(x0, -2.60, 0.0, x1, -1.78, 0.84, cabBody);
      b.planeFace([x0, -1.768, 0.0], [x1 - x0, 0.0, 0.0], [0.0, 0.0, 0.84], (
        u,
        v,
        _,
        _,
      ) {
        final s = x0 + u * (x1 - x0);
        final z = v * 0.84;
        if (z < 0.08) return e.rgb(138, 126, 108);
        if ((z - 0.62).abs() < 0.02) return e.rgb(164, 158, 140);
        final panelSep = ((s + 1.5) % 0.52).abs();
        if (panelSep < 0.02) return e.rgb(174, 168, 150);
        if (z > 0.70 && z < 0.76 && (panelSep - 0.26).abs() < 0.05) {
          return e.rgb(142, 134, 122);
        }
        return b.shade(cabBody, 1.5 + v * 0.4, u, v);
      });
      b.fastBlock(x0 - 0.02, -2.60, 0.84, x1 + 0.02, -1.74, 0.92, woodTop);
      b.planeFace(
        [x0 - 0.02, -2.60, 0.926],
        [x1 - x0 + 0.04, 0.0, 0.0],
        [0.0, 0.86, 0.0],
        (u, v, _, _) {
          final grain = (e.noise(u * 6.0, v * 14.0) - 0.5) * 18.0;
          return e.rgb(196 + grain, 146 + grain * 0.8, 98 + grain * 0.6);
        },
      );
      b.shadowBox(x0, -2.60, x1, -1.78, 0.92, 0.26);
    }

    drawCabinetRun(-2.05, -1.05);
    drawCabinetRun(0.05, 2.75);

    // Inset stainless-steel sink basin & chrome faucet on right counter.
    b.planeFace([0.62, -2.44, 0.932], [0.66, 0.0, 0.0], [0.0, 0.50, 0.0], (
      u,
      v,
      _,
      _,
    ) {
      final rim = u < 0.08 || u > 0.92 || v < 0.10 || v > 0.90;
      if (rim) return e.rgb(198, 206, 212);
      final deep = 0.65 + 0.25 * (1.0 - v);
      return e.rgb(130 * deep, 144 * deep, 156 * deep);
    });
    const chrome = [204, 212, 220];
    _fastDrum(e, b, 0.95, -2.48, 0.92, 1.24, 0.04, chrome);
    b.fastBlock(0.92, -2.50, 1.22, 0.98, -2.26, 1.28, chrome);
    _fastDrum(e, b, 0.95, -2.28, 1.14, 1.24, 0.025, chrome);

    // Open oak wall shelves on North edge with grounded hutch uprights down to counter height.
    const shelfWood = [176, 128, 82];
    const bracketWood = [126, 86, 52];
    b.fastBlock(-2.02, -2.58, 0.92, -1.94, -2.48, 2.06, bracketWood);
    b.fastBlock(-0.26, -2.58, 0.92, -0.18, -2.48, 2.06, bracketWood);
    for (final z0 in const [1.48, 1.98]) {
      b.fastBlock(-2.02, -2.60, z0, -0.18, -2.18, z0 + 0.08, shelfWood);
      b.fastBlock(-1.94, -2.58, z0 - 0.12, -1.86, -2.30, z0, bracketWood);
      b.fastBlock(-0.34, -2.58, z0 - 0.12, -0.26, -2.30, z0, bracketWood);
    }
  }

  void _fastDrum(
    PpEngine e,
    PpBuild b,
    double cx,
    double cy,
    double z0,
    double z1,
    double r,
    List<num> color,
  ) {
    final top = e.project(cx, cy, z1);
    final bot = e.project(cx, cy, z0);
    final rx = r * e.S;
    final ry = r * e.S * e.SIN;
    if (rx < 0.25) return;

    final ramp = e.rampOf(color);
    final topColor = ramp[3];
    final xStart = math.max(0, (top.sx - rx).floor());
    final xEnd = math.min(e.W - 1, (top.sx + rx).ceil());

    // Top ellipse (z = z1)
    final topY0 = math.max(0, (top.sy - ry).floor());
    final topY1 = math.min(e.H - 1, (top.sy + ry).ceil());
    for (var iy = topY0; iy <= topY1; iy++) {
      final ny = (iy + 0.5 - top.sy) / ry;
      final ny2 = ny * ny;
      if (ny2 > 1.0) continue;
      final rowOff = iy * e.W;
      final d = top.d + ny * r * e.COS;
      for (var ix = xStart; ix <= xEnd; ix++) {
        final nx = (ix + 0.5 - top.sx) / rx;
        if (nx * nx + ny2 > 1.0) continue;
        final idx = rowOff + ix;
        if (d > e.zb[idx]) {
          e.zb[idx] = d;
          e.pix[idx] = topColor;
        }
      }
    }

    // Front curved wall (z from z1 down to z0)
    final zDenom = e.S * e.COS;
    for (var ix = xStart; ix <= xEnd; ix++) {
      final nx = (ix + 0.5 - top.sx) / rx;
      final nx2 = nx * nx;
      if (nx2 > 1.0) continue;
      final ny = math.sqrt(1.0 - nx2);
      final yTop = top.sy + ny * ry;
      final yBot = bot.sy + ny * ry;
      final iyStart = math.max(0, (yTop - 0.5).ceil());
      final iyEnd = math.min(e.H - 1, (yBot - 0.5).floor());
      if (iyStart > iyEnd) continue;

      final t = (2.15 - 0.95 * nx + 0.25 * ny).clamp(0.0, 4.0);
      final idx0 = t.floor();
      final idx1 = math.min(4, idx0 + 1);
      final frac = t - idx0;
      final c0 = ramp[idx0];
      final c1 = ramp[idx1];
      final sideColor = frac <= 1e-4
          ? c0
          : e.rgb(
              (c0 & 0xFF) + ((c1 & 0xFF) - (c0 & 0xFF)) * frac,
              ((c0 >> 8) & 0xFF) +
                  (((c1 >> 8) & 0xFF) - ((c0 >> 8) & 0xFF)) * frac,
              ((c0 >> 16) & 0xFF) +
                  (((c1 >> 16) & 0xFF) - ((c0 >> 16) & 0xFF)) * frac,
            );

      final dFrontBase = bot.d + ny * r * e.COS;
      for (var iy = iyStart; iy <= iyEnd; iy++) {
        final z = z1 - (iy + 0.5 - yTop) / zDenom;
        final d = dFrontBase + (z - z0) * e.SIN;
        final idx = iy * e.W + ix;
        if (d > e.zb[idx]) {
          e.zb[idx] = d;
          e.pix[idx] = sideColor;
        }
      }
    }
  }

  void _placePropsAndTargets(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> out,
  ) {
    final pack = pointPack;
    final angled = angledPropPack;
    final smallThreshold = 22.0 * (e.S / 46.0);

    void placeProp({
      required String id,
      String? touchAreaId,
      String? itemId,
      required String propId,
      required double wx,
      required double wy,
      required double floorZ,
      required double propScale,
      required int angledHeightPx,
      double yaw = 0.0,
      double facingYaw = math.pi / 2,
      bool castShadow = true,
      bool surfaceContactShadow = true,
      TownPoint? standPoint,
      ({double w, double d, double h})? fallbackSize,
      List<num> fallbackColor = const [184, 154, 122],
      (double, double)? xSlice,
    }) {
      final prop = pack?[propId];
      if (angled != null && angled.contains(propId)) {
        final propCorner = TownAngledPropCorner.fromWorldYaw(
          propFacingYaw: facingYaw,
          cameraCornerYaw: corner.yaw,
        );
        final angledSprite = angled.sprite(
          propId,
          corner: propCorner,
          height: angledHeightPx,
          xSlice: xSlice,
        );
        if (angledSprite != null) {
          TownRoom3dRenderer.drawAngledProp(
            e,
            angledSprite,
            wx,
            wy,
            floorZ,
            castShadow: floorZ <= 0.01 ? castShadow : surfaceContactShadow,
            shadowRadius: floorZ <= 0.01
                ? math.max(0.18, propScale * 0.42)
                : 0.0,
          );
        }
      } else if (prop != null) {
        TownRoom3dRenderer.drawPointPropSolid(
          e,
          prop,
          wx,
          wy,
          floorZ,
          yaw: yaw,
          scale: propScale,
          castShadow: castShadow,
          xSlice: xSlice,
        );
      } else {
        final fb = fallbackSize ?? (w: 0.35, d: 0.35, h: 0.35);
        b.turnedBox(
          wx,
          wy,
          floorZ,
          floorZ + fb.h,
          fb.w * 0.5,
          fb.d * 0.5,
          yaw,
          fallbackColor,
        );
      }
      if (touchAreaId != null || itemId != null) {
        final box = TownRoom3dRenderer.propBox(
          e,
          prop,
          wx,
          wy,
          floorZ,
          scale: propScale,
          yaw: yaw,
          fallbackSize: fallbackSize,
          xSlice: xSlice,
        );
        out.add(
          Town3dHitTarget(
            id: id,
            touchAreaId: touchAreaId,
            itemId: itemId,
            box: box,
            worldCenter: (x: wx, y: wy, z: floorZ),
            standPoint: standPoint,
            smallThreshold: smallThreshold,
          ),
        );
      }
    }

    TownPoint standAtWorld(double wx, double wy) {
      final l = floorSpace.toLayout(wx, wy);
      return (x: l.x, y: l.y);
    }

    // Large appliances & furniture (solid crisp PpBuild architecture)
    _draw3dFridge(e, b, out, standAtWorld(-1.55, -1.20));
    _draw3dStove(e, b);

    placeProp(
      id: 'ta_fh_kitchen_pot',
      touchAreaId: 'ta_fh_kitchen_pot',
      itemId: 'item_pot',
      propId: 'prop_cooking_pot',
      wx: -0.72,
      wy: -2.12,
      floorZ: stoveTopZ,
      yaw: 0.3,
      facingYaw: math.pi / 2,
      propScale: 0.44,
      angledHeightPx: 54,
      castShadow: false,
      standPoint: standAtWorld(-0.62, -1.35),
      fallbackSize: (w: 0.34, d: 0.34, h: 0.30),
      fallbackColor: const [160, 168, 178],
    );

    placeProp(
      id: 'decor_pan',
      propId: 'prop_frying_pan',
      wx: -0.26,
      wy: -2.14,
      floorZ: stoveTopZ,
      yaw: 2.3,
      facingYaw: math.pi / 2,
      propScale: 0.46,
      angledHeightPx: 42,
      castShadow: false,
      fallbackSize: (w: 0.38, d: 0.28, h: 0.14),
      fallbackColor: const [74, 76, 84],
    );

    final tableStand = standAtWorld(1.18, 1.68);
    _draw3dDiningTable(e, b, out, tableStand);
    _draw3dBistroChair(e, b);

    // Tabletop items
    placeProp(
      id: 'ta_fh_kitchen_plate',
      touchAreaId: 'ta_fh_kitchen_plate',
      itemId: 'item_plate',
      propId: 'prop_plate',
      wx: 0.92,
      wy: 0.44,
      floorZ: tableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 30,
      castShadow: false,
      surfaceContactShadow: true,
      standPoint: tableStand,
      fallbackSize: (w: 0.34, d: 0.34, h: 0.06),
      fallbackColor: const [240, 238, 228],
    );
    placeProp(
      id: 'ta_fh_kitchen_cup',
      touchAreaId: 'ta_fh_kitchen_cup',
      itemId: 'item_cup',
      propId: 'prop_mug',
      wx: 0.84,
      wy: 0.88,
      floorZ: tableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.28,
      angledHeightPx: 36,
      castShadow: false,
      standPoint: tableStand,
      fallbackSize: (w: 0.24, d: 0.24, h: 0.24),
      fallbackColor: const [236, 220, 190],
    );
    placeProp(
      id: 'ta_fh_kitchen_fork',
      touchAreaId: 'ta_fh_kitchen_fork',
      itemId: 'item_fork',
      propId: 'prop_cutlery',
      wx: 0.66,
      wy: 0.54,
      floorZ: tableTopZ,
      yaw: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.32,
      angledHeightPx: 30,
      castShadow: false,
      standPoint: tableStand,
      fallbackSize: (w: 0.10, d: 0.12, h: 0.24),
      fallbackColor: const [196, 202, 210],
      xSlice: const (0.00, 0.31),
    );
    placeProp(
      id: 'ta_fh_kitchen_knife',
      touchAreaId: 'ta_fh_kitchen_knife',
      itemId: 'item_knife',
      propId: 'prop_cutlery',
      wx: 1.22,
      wy: 0.48,
      floorZ: tableTopZ,
      yaw: math.pi / 2,
      facingYaw: math.pi / 2,
      propScale: 0.32,
      angledHeightPx: 30,
      castShadow: false,
      standPoint: tableStand,
      fallbackSize: (w: 0.10, d: 0.12, h: 0.24),
      fallbackColor: const [196, 202, 210],
      xSlice: const (0.31, 0.65),
    );
    placeProp(
      id: 'ta_fh_kitchen_spoon',
      touchAreaId: 'ta_fh_kitchen_spoon',
      itemId: 'item_spoon',
      propId: 'prop_cutlery',
      wx: 1.24,
      wy: 0.96,
      floorZ: tableTopZ,
      yaw: math.pi,
      facingYaw: math.pi / 2,
      propScale: 0.32,
      angledHeightPx: 30,
      castShadow: false,
      standPoint: tableStand,
      fallbackSize: (w: 0.10, d: 0.12, h: 0.24),
      fallbackColor: const [196, 202, 210],
      xSlice: const (0.65, 1.00),
    );
    placeProp(
      id: 'ta_fh_kitchen_bread',
      touchAreaId: 'ta_fh_kitchen_bread',
      itemId: 'item_bread',
      propId: 'prop_bread',
      wx: 1.48,
      wy: 0.46,
      floorZ: tableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.36,
      angledHeightPx: 40,
      castShadow: false,
      standPoint: tableStand,
      fallbackSize: (w: 0.36, d: 0.24, h: 0.18),
      fallbackColor: const [212, 148, 72],
    );
    placeProp(
      id: 'ta_fh_kitchen_butter',
      touchAreaId: 'ta_fh_kitchen_butter',
      itemId: 'item_butter',
      propId: 'prop_butter',
      wx: 1.46,
      wy: 0.88,
      floorZ: tableTopZ,
      facingYaw: math.pi / 2,
      propScale: 0.28,
      angledHeightPx: 34,
      castShadow: false,
      standPoint: tableStand,
      fallbackSize: (w: 0.28, d: 0.28, h: 0.18),
      fallbackColor: const [246, 218, 108],
    );

    // Left counter (floorZ = 0.92)
    final leftCounterStand = standAtWorld(-1.55, -1.35);
    placeProp(
      id: 'ta_fh_kitchen_milk',
      touchAreaId: 'ta_fh_kitchen_milk',
      itemId: 'item_milk',
      propId: 'prop_milk_carton',
      wx: -1.86,
      wy: -2.12,
      floorZ: 0.92,
      yaw: math.pi,
      facingYaw: math.pi / 2,
      propScale: 0.42,
      angledHeightPx: 58,
      castShadow: false,
      standPoint: leftCounterStand,
      fallbackSize: (w: 0.24, d: 0.24, h: 0.42),
      fallbackColor: const [240, 244, 248],
    );
    placeProp(
      id: 'ta_fh_kitchen_cheese',
      touchAreaId: 'ta_fh_kitchen_cheese',
      itemId: 'item_cheese',
      propId: 'prop_cheese',
      wx: -1.52,
      wy: -2.12,
      floorZ: 0.92,
      yaw: 0.4,
      facingYaw: math.pi / 2,
      propScale: 0.36,
      angledHeightPx: 44,
      castShadow: false,
      standPoint: leftCounterStand,
      fallbackSize: (w: 0.30, d: 0.24, h: 0.24),
      fallbackColor: const [246, 204, 74],
    );
    placeProp(
      id: 'ta_fh_kitchen_chicken',
      touchAreaId: 'ta_fh_kitchen_chicken',
      itemId: 'item_chicken',
      propId: 'prop_serving_tray',
      wx: -1.20,
      wy: -2.12,
      floorZ: 0.92,
      yaw: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.42,
      angledHeightPx: 40,
      castShadow: false,
      standPoint: leftCounterStand,
      fallbackSize: (w: 0.36, d: 0.36, h: 0.16),
      fallbackColor: const [204, 146, 86],
    );

    // Right counter (floorZ = 0.92)
    placeProp(
      id: 'ta_fh_kitchen_food',
      touchAreaId: 'ta_fh_kitchen_food',
      itemId: 'item_food',
      propId: 'prop_soup_bowl',
      wx: 0.34,
      wy: -2.12,
      floorZ: 0.92,
      yaw: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.40,
      angledHeightPx: 46,
      castShadow: false,
      standPoint: standAtWorld(0.34, -1.35),
      fallbackSize: (w: 0.34, d: 0.34, h: 0.32),
      fallbackColor: const [224, 152, 72],
    );
    final fruitStand = standAtWorld(1.86, -1.35);
    placeProp(
      id: 'ta_fh_kitchen_fruit',
      touchAreaId: 'ta_fh_kitchen_fruit',
      itemId: 'item_fruit',
      propId: 'prop_avocado',
      wx: 1.62,
      wy: -2.18,
      floorZ: 0.92,
      yaw: 0.2,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 38,
      castShadow: false,
      standPoint: fruitStand,
      fallbackSize: (w: 0.28, d: 0.24, h: 0.28),
      fallbackColor: const [94, 146, 62],
    );
    placeProp(
      id: 'ta_fh_kitchen_banana',
      touchAreaId: 'ta_fh_kitchen_banana',
      itemId: 'item_banana',
      propId: 'prop_banana',
      wx: 1.94,
      wy: -2.26,
      floorZ: 0.92,
      yaw: 0.6,
      facingYaw: math.pi / 2,
      propScale: 0.40,
      angledHeightPx: 44,
      castShadow: false,
      standPoint: fruitStand,
      fallbackSize: (w: 0.34, d: 0.34, h: 0.30),
      fallbackColor: const [246, 214, 62],
    );
    placeProp(
      id: 'ta_fh_kitchen_apple',
      touchAreaId: 'ta_fh_kitchen_apple',
      itemId: 'item_apple',
      propId: 'prop_apple',
      wx: 2.24,
      wy: -2.02,
      floorZ: 0.92,
      yaw: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 36,
      castShadow: false,
      standPoint: fruitStand,
      fallbackSize: (w: 0.26, d: 0.26, h: 0.30),
      fallbackColor: const [176, 98, 72],
    );
    placeProp(
      id: 'ta_fh_kitchen_orange',
      touchAreaId: 'ta_fh_kitchen_orange',
      itemId: 'item_orange',
      propId: 'prop_orange',
      wx: 2.52,
      wy: -2.18,
      floorZ: 0.92,
      yaw: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.34,
      angledHeightPx: 34,
      castShadow: false,
      standPoint: fruitStand,
      fallbackSize: (w: 0.26, d: 0.26, h: 0.30),
      fallbackColor: const [242, 144, 42],
    );

    // Wall Shelf Lower (floorZ = 1.56)
    final shelfStand = standAtWorld(-1.10, -1.35);
    placeProp(
      id: 'ta_fh_kitchen_rice',
      touchAreaId: 'ta_fh_kitchen_rice',
      itemId: 'item_rice',
      propId: 'prop_rice_bag',
      wx: -1.80,
      wy: -2.38,
      floorZ: 1.56,
      yaw: math.pi,
      facingYaw: math.pi / 2,
      propScale: 0.40,
      angledHeightPx: 54,
      castShadow: false,
      standPoint: shelfStand,
      fallbackSize: (w: 0.32, d: 0.32, h: 0.36),
      fallbackColor: const [236, 224, 198],
    );
    placeProp(
      id: 'ta_fh_kitchen_coffee',
      touchAreaId: 'ta_fh_kitchen_coffee',
      itemId: 'item_coffee',
      propId: 'prop_coffee_bag',
      wx: -1.34,
      wy: -2.38,
      floorZ: 1.56,
      yaw: math.pi,
      facingYaw: math.pi / 2,
      propScale: 0.38,
      angledHeightPx: 52,
      castShadow: false,
      standPoint: shelfStand,
      fallbackSize: (w: 0.28, d: 0.28, h: 0.36),
      fallbackColor: const [122, 76, 48],
    );

    // Ceramic sugar jar via _fastDrum
    _fastDrum(e, b, -0.88, -2.38, 1.56, 1.84, 0.14, const [242, 232, 212]);
    _fastDrum(e, b, -0.88, -2.38, 1.84, 1.89, 0.10, const [198, 108, 72]);
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_kitchen_sugar',
        touchAreaId: 'ta_fh_kitchen_sugar',
        itemId: 'item_sugar',
        box: e.projectBox(
          (x: -1.02, y: -2.52, z: 1.56),
          (x: -0.74, y: -2.24, z: 1.89),
        ),
        worldCenter: const (x: -0.88, y: -2.38, z: 1.56),
        standPoint: shelfStand,
        smallThreshold: smallThreshold,
      ),
    );

    // Ceramic salt canister via _fastDrum
    _fastDrum(e, b, -0.44, -2.38, 1.56, 1.80, 0.12, const [136, 188, 218]);
    _fastDrum(e, b, -0.44, -2.38, 1.80, 1.85, 0.09, const [176, 128, 82]);
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_kitchen_salt',
        touchAreaId: 'ta_fh_kitchen_salt',
        itemId: 'item_salt',
        box: e.projectBox(
          (x: -0.56, y: -2.50, z: 1.56),
          (x: -0.32, y: -2.26, z: 1.85),
        ),
        worldCenter: const (x: -0.44, y: -2.38, z: 1.56),
        standPoint: shelfStand,
        smallThreshold: smallThreshold,
      ),
    );

    // Wall Shelf Upper (floorZ = 2.06)
    placeProp(
      id: 'ta_fh_kitchen_beans',
      touchAreaId: 'ta_fh_kitchen_beans',
      itemId: 'item_beans',
      propId: 'prop_canned_food',
      wx: -1.62,
      wy: -2.38,
      floorZ: 2.06,
      yaw: math.pi,
      facingYaw: math.pi / 2,
      propScale: 0.38,
      angledHeightPx: 52,
      castShadow: false,
      standPoint: shelfStand,
      fallbackSize: (w: 0.32, d: 0.32, h: 0.36),
      fallbackColor: const [168, 102, 74],
    );
    placeProp(
      id: 'ta_fh_kitchen_egg',
      touchAreaId: 'ta_fh_kitchen_egg',
      itemId: 'item_egg',
      propId: 'prop_egg_carton',
      wx: -1.04,
      wy: -2.38,
      floorZ: 2.06,
      yaw: math.pi,
      facingYaw: math.pi / 2,
      propScale: 0.42,
      angledHeightPx: 54,
      castShadow: false,
      standPoint: shelfStand,
      fallbackSize: (w: 0.38, d: 0.38, h: 0.32),
      fallbackColor: const [226, 206, 174],
    );

    // Floor Decor
    placeProp(
      id: 'decor_trash',
      propId: 'prop_trash_bin',
      wx: -2.42,
      wy: 1.48,
      floorZ: 0.0,
      yaw: math.pi / 2,
      facingYaw: 0.0,
      propScale: 0.68,
      angledHeightPx: 92,
      castShadow: true,
      fallbackSize: (w: 0.50, d: 0.42, h: 0.68),
      fallbackColor: const [122, 134, 146],
    );
    placeProp(
      id: 'decor_plant',
      propId: 'prop_houseplant',
      wx: 2.46,
      wy: -0.68,
      floorZ: 0.0,
      yaw: 0.0,
      facingYaw: math.pi / 2,
      propScale: 0.84,
      angledHeightPx: 116,
      castShadow: true,
      fallbackSize: (w: 0.68, d: 0.64, h: 0.84),
      fallbackColor: const [68, 128, 66],
    );

    // North Window (ta_fh_kitchen_kitchen / item_kitchen) — emitted only when North wall is visible.
    if (e.cameraFacing(0, 1) > 0) {
      out.add(
        Town3dHitTarget(
          id: 'ta_fh_kitchen_kitchen',
          touchAreaId: 'ta_fh_kitchen_kitchen',
          itemId: 'item_kitchen',
          box: e.projectBox(
            (x: 0.18, y: -halfD - 0.12, z: 1.18),
            (x: 1.52, y: -halfD + 0.04, z: 2.34),
          ),
          worldCenter: const (x: 0.85, y: -halfD, z: 1.18),
          standPoint: standAtWorld(0.85, -1.35),
          smallThreshold: smallThreshold,
        ),
      );
    }

    // South Doorway (door_to_living)
    final southVisible = e.cameraFacing(0, -1) > 0;
    out.add(
      Town3dHitTarget(
        id: 'door_to_living',
        doorwayId: 'door_to_living',
        box: southVisible
            ? e.projectBox(
                (x: -0.72, y: halfD - 0.08, z: 0.0),
                (x: 0.72, y: halfD + 0.14, z: 2.12),
              )
            : e.projectBox(
                (x: -0.72, y: 2.18, z: 0.0),
                (x: 0.72, y: 2.66, z: 0.28),
              ),
        worldCenter: const (x: 0.0, y: 2.42, z: 0.0),
        standPoint: standAtWorld(0.0, 2.29),
        smallThreshold: smallThreshold,
      ),
    );
  }

  void _draw3dFridge(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const plinth = [92, 108, 104];
    const body = [178, 216, 206];
    const cap = [192, 224, 214];
    const freezerDoor = [194, 228, 218];
    const fridgeDoor = [190, 224, 214];
    const seam = [84, 102, 98];
    const handle = [220, 228, 234];

    // Dark plinth base & pastel mint-cream body with rounded top cap.
    b.fastBlock(-2.84, -1.99, 0.0, -2.00, -1.13, 0.08, plinth);
    b.fastBlock(-2.84, -1.99, 0.08, -2.02, -1.13, 1.74, body);
    b.fastBlock(-2.82, -1.97, 1.74, -2.02, -1.15, 1.82, cap);

    // Proud upper freezer door, horizontal seam, lower fridge door, and silver handles.
    b.fastBlock(-2.02, -1.97, 1.22, -1.98, -1.15, 1.72, freezerDoor);
    b.fastBlock(-2.02, -1.97, 1.18, -1.98, -1.15, 1.22, seam);
    b.fastBlock(-2.02, -1.97, 0.10, -1.98, -1.15, 1.18, fridgeDoor);
    b.fastBlock(-1.98, -1.26, 1.30, -1.94, -1.20, 1.58, handle);
    b.fastBlock(-1.98, -1.26, 0.78, -1.94, -1.20, 1.10, handle);

    b.shadowBox(-2.84, -1.99, -2.00, -1.13, 1.82, 0.28);
    out.add(
      Town3dHitTarget(
        id: 'ta_fh_kitchen_fridge',
        touchAreaId: 'ta_fh_kitchen_fridge',
        itemId: 'item_fridge',
        box: e.projectBox(
          const (x: -2.84, y: -1.99, z: 0.0),
          const (x: -2.00, y: -1.13, z: 1.82),
        ),
        worldCenter: const (x: -2.42, y: -1.56, z: 0.0),
        standPoint: standPoint,
        smallThreshold: 22.0 * (e.S / 46.0),
      ),
    );
  }

  void _draw3dStove(PpEngine e, PpBuild b) {
    const kick = [78, 76, 74];
    const body = [234, 228, 214];
    const cooktop = [56, 58, 62];
    const backguard = [224, 218, 204];
    const silver = [216, 222, 228];
    const knob = [44, 46, 50];
    const burner = [46, 48, 52];

    // Dark base kick, cream enamel body, dark cooktop (z = 0.94), and raised backguard.
    b.fastBlock(-0.94, -2.58, 0.0, -0.06, -1.76, 0.08, kick);
    b.fastBlock(-0.94, -2.58, 0.08, -0.06, -1.76, 0.90, body);
    b.fastBlock(-0.94, -2.58, 0.90, -0.06, -1.76, 0.94, cooktop);
    b.fastBlock(-0.94, -2.58, 0.94, -0.06, -2.48, 1.16, backguard);

    // Smooth dark charcoal oven glass window + brushed frame + control panel strip on +Y face.
    b.planeFace([-0.82, -1.748, 0.20], [0.64, 0.0, 0.0], [0.0, 0.0, 0.70], (
      u,
      v,
      _,
      _,
    ) {
      if (v > 0.82) {
        return e.rgb(206, 200, 188);
      }
      if (v < 0.66) {
        final rim = u < 0.06 || u > 0.94 || v < 0.05 || v > 0.61;
        if (rim) return e.rgb(156, 152, 144);
        final sheen = (u - v).abs() < 0.08;
        return sheen ? e.rgb(62, 70, 80) : e.rgb(42, 48, 56);
      }
      return b.shade(body, 2.2, u, v, 0.04);
    });

    // Horizontal silver oven handle & 4 crisp dark control knobs.
    b.fastBlock(-0.78, -1.76, 0.68, -0.22, -1.71, 0.72, silver);
    for (final kx in const [-0.78, -0.60, -0.40, -0.22]) {
      b.fastBlock(kx - 0.025, -1.76, 0.81, kx + 0.025, -1.72, 0.87, knob);
    }

    // 4 circular gas burners rising cleanly from z = 0.94 to stoveTopZ = 0.96.
    for (final bx in const [-0.72, -0.28]) {
      for (final by in const [-2.34, -1.98]) {
        _fastDrum(e, b, bx, by, 0.94, stoveTopZ, 0.11, burner);
      }
    }
    b.shadowBox(-0.94, -2.58, -0.06, -1.76, 1.16, 0.26);
  }

  void _draw3dDiningTable(
    PpEngine e,
    PpBuild b,
    List<Town3dHitTarget> out,
    TownPoint standPoint,
  ) {
    const legOak = [136, 90, 52];
    const apronOak = [148, 98, 58];
    const topOak = [184, 130, 82];
    const topSurface = [198, 144, 94];

    for (final lx in const [1.18 - 0.36, 1.18 + 0.36]) {
      for (final ly in const [0.68 - 0.36, 0.68 + 0.36]) {
        _fastDrum(e, b, lx, ly, 0.0, tableTopZ - 0.08, 0.055, legOak);
      }
    }
    _fastDrum(
      e,
      b,
      1.18,
      0.68,
      tableTopZ - 0.14,
      tableTopZ - 0.06,
      0.56,
      apronOak,
    );
    _fastDrum(e, b, 1.18, 0.68, tableTopZ - 0.06, tableTopZ, 0.68, topOak);
    _fastDrum(e, b, 1.18, 0.68, tableTopZ - 0.015, tableTopZ, 0.64, topSurface);
    b.shadowBox(0.56, 0.06, 1.80, 1.30, tableTopZ, 0.24);

    out.add(
      Town3dHitTarget(
        id: 'ta_fh_kitchen_table',
        touchAreaId: 'ta_fh_kitchen_table',
        itemId: 'item_table',
        box: e.projectBox(
          const (x: 0.50, y: 0.00, z: 0.0),
          const (x: 1.86, y: 1.36, z: tableTopZ),
        ),
        worldCenter: const (x: 1.18, y: 0.68, z: 0.0),
        standPoint: standPoint,
        smallThreshold: 22.0 * (e.S / 46.0),
      ),
    );
  }

  void _draw3dBistroChair(PpEngine e, PpBuild b) {
    const iron = [52, 56, 64];
    const seatWood = [176, 124, 78];
    const seatBevel = [192, 138, 90];

    for (final lx in const [2.24 - 0.19, 2.24 + 0.19]) {
      for (final ly in const [0.68 - 0.19, 0.68 + 0.19]) {
        b.fastBlock(
          lx - 0.025,
          ly - 0.025,
          0.0,
          lx + 0.025,
          ly + 0.025,
          0.48,
          iron,
        );
      }
    }
    // Iron side and cross stretchers
    b.fastBlock(2.025, 0.49, 0.16, 2.075, 0.87, 0.20, iron);
    b.fastBlock(2.405, 0.49, 0.16, 2.455, 0.87, 0.20, iron);
    b.fastBlock(2.05, 0.465, 0.16, 2.43, 0.515, 0.20, iron);
    b.fastBlock(2.05, 0.845, 0.16, 2.43, 0.895, 0.20, iron);

    // Warm wooden seat & top bevel
    _fastDrum(e, b, 2.24, 0.68, 0.46, 0.52, 0.26, seatWood);
    _fastDrum(e, b, 2.24, 0.68, 0.50, 0.52, 0.23, seatBevel);

    // Dark iron backrest on East (+X) side
    b.fastBlock(2.43, 0.47, 0.50, 2.49, 0.53, 0.96, iron);
    b.fastBlock(2.43, 0.83, 0.50, 2.49, 0.89, 0.96, iron);
    b.fastBlock(2.43, 0.47, 0.90, 2.49, 0.89, 0.96, iron);
    b.fastBlock(2.43, 0.47, 0.68, 2.49, 0.89, 0.73, iron);
    b.fastBlock(2.43, 0.65, 0.52, 2.49, 0.71, 0.92, iron);

    b.shadowBox(1.98, 0.42, 2.50, 0.94, 0.96, 0.18);
  }
}
