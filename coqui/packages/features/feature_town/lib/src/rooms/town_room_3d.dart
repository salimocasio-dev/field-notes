import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_3d_renderer.dart';
import 'package:feature_town/src/rooms/town_3d_room_spec.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:flutter/foundation.dart' show protected, visibleForTesting;

export 'package:feature_town/src/rooms/town_3d_portraits.dart';
export 'package:feature_town/src/rooms/town_3d_renderer.dart';
export 'package:feature_town/src/rooms/town_3d_room_scene.dart';
export 'package:feature_town/src/rooms/town_3d_room_spec.dart';

/// The four orthogonal isometric diorama corners a 3D room can be viewed from.
enum TownRoomCorner {
  /// Camera at +X, +Y looking into the North (-Y) and West (-X) walls.
  se(0.0),

  /// Camera at -X, +Y looking into the North (-Y) and East (+X) walls.
  sw(math.pi / 2),

  /// Camera at -X, -Y looking into the South (+Y) and East (+X) walls.
  nw(math.pi),

  /// Camera at +X, -Y looking into the South (+Y) and West (-X) walls.
  ne(3 * math.pi / 2);

  const TownRoomCorner(this.yaw);

  /// Camera rotation in radians passed to [PpEngine].
  final double yaw;

  /// Returns the corner rotated by [delta] quarter-turns.
  TownRoomCorner rotated(int delta) =>
      TownRoomCorner.values[((index + delta) % 4 + 4) % 4];
}

/// Bidirectional mapping between canonical 2D floor layout coordinates and 3D world meters.
final class Town3dFloorSpace {
  const Town3dFloorSpace({
    required this.minLx,
    required this.maxLx,
    required this.minLy,
    required this.maxLy,
    required this.minWx,
    required this.maxWx,
    required this.minWy,
    required this.maxWy,
  });

  final double minLx, maxLx, minLy, maxLy;
  final double minWx, maxWx, minWy, maxWy;

  /// Converts canonical layout floor coordinates `(lx, ly)` to world meters `(x, y)`.
  ({double x, double y}) toWorld(double lx, double ly) {
    final tx = (lx - minLx) / (maxLx - minLx);
    final ty = (ly - minLy) / (maxLy - minLy);
    return (x: minWx + tx * (maxWx - minWx), y: minWy + ty * (maxWy - minWy));
  }

  /// Converts world meters `(wx, wy)` back to canonical layout floor coordinates `(x, y)`.
  ({double x, double y}) toLayout(double wx, double wy) {
    final tx = (wx - minWx) / (maxWx - minWx);
    final ty = (wy - minWy) / (maxWy - minWy);
    return (x: minLx + tx * (maxLx - minLx), y: minLy + ty * (maxLy - minLy));
  }

  /// Builds a canonical-floor [TownObstacleRect] from 3D world-space bounds.
  TownObstacleRect obstacleRect(
    double minX,
    double minY,
    double maxX,
    double maxY,
    String id,
  ) {
    final tl = toLayout(minX, minY);
    final br = toLayout(maxX, maxY);
    return TownObstacleRect(
      left: math.min(tl.x, br.x),
      top: math.min(tl.y, br.y),
      right: math.max(tl.x, br.x),
      bottom: math.max(tl.y, br.y),
      id: id,
    );
  }
}

/// Interactive 3D bounding-box hit target in a baked corner view.
final class Town3dHitTarget {
  Town3dHitTarget({
    required this.id,
    required this.box,
    required this.worldCenter,
    this.touchAreaId,
    this.itemId,
    this.doorwayId,
    this.standPoint,
    double smallThreshold = 22.0,
  }) : isSmall =
           math.max(box.maxX - box.minX, box.maxY - box.minY) < smallThreshold;

  final String id;
  final String? touchAreaId;
  final String? itemId;
  final String? doorwayId;
  final PpProjectedBox box;
  final PpWorldPoint worldCenter;
  final TownPoint? standPoint;
  final bool isSmall;

  /// Clamped picture-space bounding rectangle covering [box] inside `[picW] x [picH]`.
  TownPicRect screenRect(int picW, int picH) {
    final maxW = math.max(1.0, picW.toDouble());
    final maxH = math.max(1.0, picH.toDouble());
    final x0 = box.minX.clamp(0.0, math.max(0.0, maxW - 1.0)).toDouble();
    final y0 = box.minY.clamp(0.0, math.max(0.0, maxH - 1.0)).toDouble();
    final x1 = box.maxX.clamp(x0 + 1.0, maxW).toDouble();
    final y1 = box.maxY.clamp(y0 + 1.0, maxH).toDouble();
    return (x: x0, y: y0, w: math.max(1.0, x1 - x0), h: math.max(1.0, y1 - y0));
  }
}

/// Pre-baked 3D room state, engine, and projected hit targets for one corner and time block.
final class Town3dCornerBake {
  const Town3dCornerBake({
    required this.corner,
    required this.block,
    required this.baked,
    required this.engine,
    required this.floorSpace,
    required this.hitTargets,
    required this.doorwayRects,
    required this.touchRects,
    required this.itemRects,
    required this.light,
  });

  final TownRoomCorner corner;
  final TownTimeBlock block;
  final BakedSet baked;
  final PpEngine engine;
  final Town3dFloorSpace floorSpace;
  final List<Town3dHitTarget> hitTargets;
  final Map<String, TownPicRect> doorwayRects;
  final Map<String, TownPicRect> touchRects;
  final Map<String, TownPicRect> itemRects;
  final TownLight light;

  /// Resolves front-to-back 3D bounding-box hit-testing at picture coordinates `([px], [py])`.
  Town3dHitTarget? hitTest(
    double px,
    double py, {
    Set<String>? allowedItemIds,
    bool includeDoorways = true,
  }) {
    Town3dHitTarget? bestExact;
    var bestDepth = double.negativeInfinity;

    for (final t in hitTargets) {
      if (!includeDoorways && t.doorwayId != null) continue;
      if (allowedItemIds != null &&
          (t.itemId == null || !allowedItemIds.contains(t.itemId))) {
        continue;
      }
      final d = t.box.frontDepthAt(px, py);
      if (d == null) continue;
      if (d > bestDepth) {
        bestDepth = d;
        bestExact = t;
      }
    }
    if (bestExact != null) return bestExact;

    // Soft pad around small props (tableware, shelf jars, fruits) so taps stay forgiving.
    final pad = 4.0 * (engine.S / 46.0);
    Town3dHitTarget? bestSmall;
    var bestSmallDepth = double.negativeInfinity;
    var bestDistSq = double.infinity;
    for (final t in hitTargets) {
      if (!t.isSmall) continue;
      if (!includeDoorways && t.doorwayId != null) continue;
      if (allowedItemIds != null &&
          (t.itemId == null || !allowedItemIds.contains(t.itemId))) {
        continue;
      }
      final r = t.screenRect(engine.W, engine.H);
      if (px < r.x - pad ||
          px > r.x + r.w + pad ||
          py < r.y - pad ||
          py > r.y + r.h + pad) {
        continue;
      }
      final cx = r.x + r.w * 0.5;
      final cy = r.y + r.h * 0.5;
      final distSq = (px - cx) * (px - cx) + (py - cy) * (py - cy);
      final depth = t.box.maxDepth;
      if (depth > bestSmallDepth + 1e-6 ||
          ((depth - bestSmallDepth).abs() <= 1e-6 && distSq < bestDistSq)) {
        bestSmallDepth = depth;
        bestDistSq = distSq;
        bestSmall = t;
      }
    }
    return bestSmall;
  }

  /// Projects a 3D world point `([wx], [wy], [wz])` into picture coordinates and depth.
  ({double x, double y, double d}) projectWorld(
    double wx,
    double wy, [
    double wz = 0.0,
  ]) {
    final p = engine.project(wx, wy, wz);
    return (x: p.sx, y: p.sy, d: p.d);
  }

  /// Projects a canonical layout floor position `(lx, ly)` into picture coordinates and depth.
  ({double x, double y, double d}) projectFloor(double lx, double ly) {
    final w = floorSpace.toWorld(lx, ly);
    final p = engine.project(w.x, w.y, 0);
    return (x: p.sx, y: p.sy, d: p.d);
  }

  /// Unprojects a picture point `(px, py)` onto `z = 0` and maps back to canonical layout coordinates.
  TownPoint unprojectFloor(double px, double py) {
    final u = engine.unproject(px, py);
    final l = floorSpace.toLayout(u.x, u.y);
    return (x: l.x, y: l.y);
  }
}

/// Shared native-resolution (1260x1080) 4-corner 3D diorama room builder & LRU cache.
abstract class Town3dRoomScene {
  Town3dRoomScene({this.pointPack, this.angledPropPack});

  static const int defaultWidth = 1260;
  static const int defaultHeight = 1080;
  static const double defaultScale = 138.0;
  static const double defaultOriginX = 0.0;
  static const double defaultOriginY = 150.0;
  static const int defaultRoomMarginX = 48;
  static const int defaultRoomMarginY = 72;
  static const int maxCachedCorners = 4;

  final TownPointPack? pointPack;
  final TownAngledPropPack? angledPropPack;

  int get width => defaultWidth;
  int get height => defaultHeight;
  double get scale => defaultScale;
  double get originX => defaultOriginX;
  double get originY => defaultOriginY;
  int get marginX => defaultRoomMarginX;
  int get marginY => defaultRoomMarginY;

  String get roomId;
  Town3dFloorSpace get roomFloorSpace;
  Map<String, TownPoint> get roomSafeSpots;
  List<TownObstacleRect> get obstacles;

  /// Elevated seats defined inside this 3D room.
  List<Town3dSeatSpec> get seats => const [];

  /// Looks up a seat by its `id` or `touchAreaId`.
  Town3dSeatSpec? seatById(String seatId) {
    for (final s in seats) {
      if (s.id == seatId || s.touchAreaId == seatId) return s;
    }
    return null;
  }

  /// Optional interactive window opening specification (for guest-in-window).
  Town3dWindowOpeningSpec? get windowOpening => null;

  /// Projected screen rectangle of this room's window glass opening, if visible.
  TownPicRect? windowOpeningScreenRect(Town3dCornerBake bake) => null;

  /// Supplies a transient guest sprite to draw inside the window opening.
  void setWindowGuestSprite(Sprite? sprite) {}

  /// Script target aliases mapping quest/script IDs to room touchArea/item IDs.
  Map<String, String> get highlightTargetAliases => const {};

  /// Builds floor, walls, architectural fixtures, props, and hit targets for [corner] and [block].
  void buildRoomGeometry(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  );

  /// Optional 3D-aligned threshold override in canonical floor coordinates for [doorwayId].
  TownPoint? doorwayThresholdPoint(String doorwayId) => null;

  /// Dynamic pre-actor overlays rendered before shadows & character sprites.
  void drawDynamicPreActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {}

  /// Dynamic post-actor overlays rendered after character sprites.
  void drawDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {}

  /// Polymorphic pre-actor pass receiving optional declarative [propStates].
  void renderDynamicPreActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) => drawDynamicPreActors(e, bake, activeFlags, animTick);

  /// Polymorphic post-actor pass receiving optional declarative [propStates].
  void renderDynamicPostActors(
    PpEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) => drawDynamicPostActors(e, bake, activeFlags, animTick);

  /// Optional floor sunlight patch during daytime blocks.
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch => null;

  /// Optional ceiling lamp pool during evening/night blocks.
  ({double wx, double wy})? get ceilingLampPool => const (wx: 0.0, wy: -0.1);

  /// Computes the integer-scaled [StoryFrame] for a 3D room viewport.
  static StoryFrame stageFrameForViewport({
    required double availW,
    required double availH,
    required double dpr,
    required int pictureW,
    required int pictureH,
    required int cameraZoom,
    int roomMarginY = defaultRoomMarginY,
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

  final Map<TownRoomCorner, PpEngine> _engines = {};
  final Map<(TownTimeBlock, TownRoomCorner), Town3dCornerBake> _cache = {};
  int _bakeCount = 0;

  /// Total number of full corner bakes performed by this scene instance.
  @visibleForTesting
  int get debugBakeCount => _bakeCount;

  /// Number of corner bakes currently retained in the LRU cache.
  int get cachedBakeCount => _cache.length;

  /// Returns the lazily baked 3D corner state for `([block], [corner])`.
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
    final w = roomFloorSpace.toWorld(lx, ly);
    final wx = w.x;
    final wy = w.y;

    if (wx.abs() < 1.45 && wy > -1.45 && wy < 1.65) return current;

    final keepCurrent = switch (current) {
      TownRoomCorner.se => wx < 1.75 && wy < 1.95,
      TownRoomCorner.sw => wx > -1.75 && wy < 1.95,
      TownRoomCorner.nw => wx > -1.75 && wy > -1.25,
      TownRoomCorner.ne => wx < 1.75 && wy > -1.25,
    };
    if (keepCurrent) return current;

    if (wy >= 1.95) return wx >= 0 ? TownRoomCorner.nw : TownRoomCorner.ne;
    return wx <= 0 ? TownRoomCorner.se : TownRoomCorner.sw;
  }

  /// Converts 3D world meters `(wx, wy)` to canonical floor layout coordinates.
  @protected
  TownPoint standAtWorld(double wx, double wy) {
    final l = roomFloorSpace.toLayout(wx, wy);
    return (x: l.x, y: l.y);
  }

  /// Small-prop threshold scaled for this scene's projection scale.
  @protected
  double get smallHitThreshold => 22.0 * (scale / 46.0);

  /// Places a prop using `angledPropPack` -> `pointPack` -> `turnedBox` fallback
  /// and optionally registers a [Town3dHitTarget] in [out].
  @protected
  void placeProp(
    PpEngine e,
    PpBuild b,
    TownRoomCorner corner,
    List<Town3dHitTarget> out, {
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
    final pack = pointPack;
    final angled = angledPropPack;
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
          shadowRadius: floorZ <= 0.01 ? math.max(0.18, propScale * 0.42) : 0.0,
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
          smallThreshold: smallHitThreshold,
        ),
      );
    }
  }

  static (int, int, int)? _cachedBackdropKey;
  static Uint32List? _cachedBackdropPix;

  /// Clears the static ambient backdrop pixel cache (for deterministic unit tests).
  @visibleForTesting
  static void resetBackdropCacheForTest() {
    _cachedBackdropKey = null;
    _cachedBackdropPix = null;
  }

  /// Fills the warm ambient charcoal vignette backdrop around the room stage.
  @protected
  void fillAmbientBackdrop(PpEngine e, TownTimeBlock block) {
    final paletteVariant = switch (block) {
      TownTimeBlock.evening => 1,
      TownTimeBlock.night => 2,
      _ => 0,
    };
    final key = (width, height, paletteVariant);
    final cached = _cachedBackdropPix;
    if (_cachedBackdropKey == key &&
        cached != null &&
        cached.length == e.pix.length) {
      e.pix.setRange(0, e.pix.length, cached);
      return;
    }

    final (centerRgb, edgeRgb) = switch (paletteVariant) {
      1 => (const [26, 23, 30], const [17, 15, 22]),
      2 => (const [18, 20, 30], const [12, 14, 22]),
      _ => (const [38, 33, 36], const [24, 21, 26]),
    };
    final edgeR = edgeRgb[0].toDouble();
    final edgeG = edgeRgb[1].toDouble();
    final edgeB = edgeRgb[2].toDouble();
    final dr = (centerRgb[0] - edgeRgb[0]).toDouble();
    final dg = (centerRgb[1] - edgeRgb[1]).toDouble();
    final db = (centerRgb[2] - edgeRgb[2]).toDouble();

    final cxBg = width * 0.5;
    final cyBg = height * 0.46;
    final invRx = 1.0 / (width * 0.58);
    final invRy = 1.0 / (height * 0.58);
    final invH = 0.25 / math.max(1, height - 1);

    final buf = Uint32List(width * height);
    for (var py = 0; py < height; py++) {
      final dy = (py - cyBg) * invRy;
      final dy2 = dy * dy;
      final vert = 1.0 - py * invH;
      final rowOff = py * width;
      for (var px = 0; px < width; px++) {
        final dx = (px - cxBg) * invRx;
        final rawR2 = dx * dx + dy2;
        final r2 = rawR2 < 0.0 ? 0.0 : (rawR2 > 1.0 ? 1.0 : rawR2);
        final rawT = (1.0 - r2) * vert;
        final t = rawT < 0.0 ? 0.0 : (rawT > 1.0 ? 1.0 : rawT);
        final r = (edgeR + dr * t).truncate();
        final g = (edgeG + dg * t).truncate();
        final b = (edgeB + db * t).truncate();
        buf[rowOff + px] = (0xFF000000 | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
    _cachedBackdropKey = key;
    _cachedBackdropPix = buf;
    e.pix.setRange(0, buf.length, buf);
  }

  Town3dCornerBake _bake(TownTimeBlock block, TownRoomCorner corner) {
    _bakeCount++;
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
    fillAmbientBackdrop(e, block);
    e.zb.fillRange(0, e.zb.length, -100.0);
    e.ground.fillRange(0, e.ground.length, 0);
    e.groundZ.fillRange(0, e.groundZ.length, -100.0);
    e.kinds.fillRange(0, e.kinds.length, 0);
    e.staticShadow.fillRange(0, e.staticShadow.length, 0);
    e.shadowMask.fillRange(0, e.shadowMask.length, 0);

    final hitTargets = <Town3dHitTarget>[];
    buildRoomGeometry(e, b, corner, block, hitTargets);

    e.applyShadows(e.groundZ);
    final sunPatch = floorSunPatch;
    if (sunPatch != null) {
      TownRoom3dRenderer.applyFloorSunPatch(
        e,
        centerX: sunPatch.centerX,
        centerY: sunPatch.centerY,
        radiusX: sunPatch.radiusX,
        radiusY: sunPatch.radiusY,
        block: block,
      );
    }
    TownRoom3dRenderer.applyTimeGrading(e, block);
    final lampPool = ceilingLampPool;
    if (lampPool != null) {
      TownRoom3dRenderer.applyCeilingLampPool(
        e,
        wx: lampPool.wx,
        wy: lampPool.wy,
        block: block,
      );
    }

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
      floorSpace: roomFloorSpace,
      hitTargets: List.unmodifiable(hitTargets),
      doorwayRects: Map.unmodifiable(doorwayRects),
      touchRects: Map.unmodifiable(touchRects),
      itemRects: Map.unmodifiable(itemRects),
      light: TownLight.of(block),
    );
  }
}
