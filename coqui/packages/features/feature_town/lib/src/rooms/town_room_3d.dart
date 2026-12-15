import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_engine.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_ops.dart';
import 'package:feature_town/src/rooms/town_3d_frame_cache.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_3d_projection.dart';
import 'package:feature_town/src/rooms/town_3d_renderer.dart';
import 'package:feature_town/src/rooms/town_3d_room_spec.dart';
import 'package:feature_town/src/rooms/town_3d_types.dart';
import 'package:feature_town/src/rooms/town_light.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_floor_navigation.dart'
    show TownObstacleRect;
import 'package:feature_town/src/town_frame.dart' show StoryFrame;
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:flutter/foundation.dart' show protected, visibleForTesting;

export 'package:feature_town/src/rooms/town_3d_canvas_engine.dart';
export 'package:feature_town/src/rooms/town_3d_canvas_ops.dart';
export 'package:feature_town/src/rooms/town_3d_portraits.dart';
export 'package:feature_town/src/rooms/town_3d_projection.dart';
export 'package:feature_town/src/rooms/town_3d_renderer.dart';
export 'package:feature_town/src/rooms/town_3d_room_scene.dart';
export 'package:feature_town/src/rooms/town_3d_room_spec.dart';
export 'package:feature_town/src/rooms/town_3d_types.dart';

/// Pre-baked 3D room GPU scene, projection, and hit targets for one corner and time block.
final class Town3dCornerBake {
  const Town3dCornerBake({
    required this.corner,
    required this.block,
    required this.projection,
    required this.canvasScene,
    required this.floorSpace,
    required this.hitTargets,
    required this.doorwayRects,
    required this.touchRects,
    required this.itemRects,
    required this.light,
  });

  final TownRoomCorner corner;
  final TownTimeBlock block;
  final Town3dProjection projection;
  final Town3dCanvasScene canvasScene;
  final Town3dFloorSpace floorSpace;
  final List<Town3dHitTarget> hitTargets;
  final Map<String, TownPicRect> doorwayRects;
  final Map<String, TownPicRect> touchRects;
  final Map<String, TownPicRect> itemRects;
  final TownLight light;

  int get width => projection.W;
  int get height => projection.H;
  double get scale => projection.S;

  /// Resolves front-to-back 3D bounding-box hit-testing at picture coordinates `([px], [py])`.
  Town3dHitTarget? hitTest(
    double px,
    double py, {
    Set<String>? allowedItemIds,
    Set<String>? excludedTouchAreaIds,
    bool includeDoorways = true,
    List<Town3dHitTarget>? overrideHitTargets,
    String? preferredTargetId,
  }) {
    final targets = overrideHitTargets ?? hitTargets;
    bool accepts(Town3dHitTarget t) {
      if (!includeDoorways && t.doorwayId != null) return false;
      if (excludedTouchAreaIds != null &&
          t.touchAreaId != null &&
          excludedTouchAreaIds.contains(t.touchAreaId)) {
        return false;
      }
      if (allowedItemIds != null &&
          (t.itemId == null || !allowedItemIds.contains(t.itemId))) {
        return false;
      }
      return true;
    }

    Town3dHitTarget? bestExact;
    var bestDepth = double.negativeInfinity;

    for (final t in targets) {
      if (!accepts(t)) continue;
      final d = t.box.frontDepthAt(px, py);
      if (d == null) continue;
      if (d > bestDepth) {
        bestDepth = d;
        bestExact = t;
      }
    }

    // Soft pad around small props (tableware, shelf jars, fruits) so taps stay forgiving.
    final pad = 4.0 * (projection.S / 46.0);
    Town3dHitTarget? bestElevatedSmall;
    var bestElevatedDepth = double.negativeInfinity;
    var bestElevatedDistSq = double.infinity;
    Town3dHitTarget? bestSmall;
    var bestSmallDepth = double.negativeInfinity;
    var bestDistSq = double.infinity;

    for (final t in targets) {
      if (!t.isSmall || !accepts(t)) continue;
      final isPreferred =
          preferredTargetId != null &&
          (t.id == preferredTargetId ||
              t.touchAreaId == preferredTargetId ||
              t.itemId == preferredTargetId);
      final isElevated = t.worldCenter.z > 0.3 || isPreferred;
      final effPad = isElevated ? pad * 1.75 : pad;
      final r = t.screenRect(projection.W, projection.H);
      if (px < r.x - effPad ||
          px > r.x + r.w + effPad ||
          py < r.y - effPad ||
          py > r.y + r.h + effPad) {
        continue;
      }
      final cx = r.x + r.w * 0.5;
      final cy = r.y + r.h * 0.5;
      final distSq = (px - cx) * (px - cx) + (py - cy) * (py - cy);
      final depth = t.box.maxDepth;

      if (isElevated &&
          (bestExact == null ||
              (isPreferred &&
                  bestExact.doorwayId == null &&
                  !bestExact.isSmall &&
                  bestExact.id != t.id))) {
        if (depth > bestElevatedDepth + 1e-6 ||
            ((depth - bestElevatedDepth).abs() <= 1e-6 &&
                distSq < bestElevatedDistSq)) {
          bestElevatedDepth = depth;
          bestElevatedDistSq = distSq;
          bestElevatedSmall = t;
        }
      }
      if (bestExact == null &&
          px >= r.x - pad &&
          px <= r.x + r.w + pad &&
          py >= r.y - pad &&
          py <= r.y + r.h + pad) {
        if (depth > bestSmallDepth + 1e-6 ||
            ((depth - bestSmallDepth).abs() <= 1e-6 && distSq < bestDistSq)) {
          bestSmallDepth = depth;
          bestDistSq = distSq;
          bestSmall = t;
        }
      }
    }

    if (bestExact != null) {
      if (bestExact.isSmall && bestExact.worldCenter.z > 0.3) return bestExact;
      if (bestElevatedSmall != null) return bestElevatedSmall;
      return bestExact;
    }
    return bestElevatedSmall ?? bestSmall;
  }

  /// Projects a 3D world point `([wx], [wy], [wz])` into picture coordinates and depth.
  ({double x, double y, double d}) projectWorld(
    double wx,
    double wy, [
    double wz = 0.0,
  ]) {
    final p = projection.project(wx, wy, wz);
    return (x: p.sx, y: p.sy, d: p.d);
  }

  /// Projects a canonical layout floor position `(lx, ly)` into picture coordinates and depth.
  ({double x, double y, double d}) projectFloor(double lx, double ly) {
    final w = floorSpace.toWorld(lx, ly);
    final p = projection.project(w.x, w.y, 0);
    return (x: p.sx, y: p.sy, d: p.d);
  }

  /// Unprojects a picture point `(px, py)` onto `z = 0` and maps back to canonical layout coordinates.
  TownPoint unprojectFloor(double px, double py) {
    final u = projection.unproject(px, py);
    final l = floorSpace.toLayout(u.x, u.y);
    return (x: l.x, y: l.y);
  }
}

/// Shared native-resolution (1260x1080) 4-corner 3D diorama room builder & LRU cache.
abstract class Town3dRoomScene {
  Town3dRoomScene({this.angledPropPack});

  static const int defaultWidth = 1260;
  static const int defaultHeight = 1080;
  static const double defaultScale = 138.0;
  static const double defaultOriginX = 0.0;
  static const double defaultOriginY = 150.0;
  static const int defaultRoomMarginX = 0;
  static const int defaultRoomMarginY = 72;
  static const int maxCachedCorners = 4;

  final TownAngledPropPack? angledPropPack;
  final Town3dDynamicOpsCache _preOpsCache = Town3dDynamicOpsCache();
  final Town3dDynamicOpsCache _postOpsCache = Town3dDynamicOpsCache();
  Sprite? _windowGuestSprite;
  String? _windowGuestCacheKey;

  int get width => defaultWidth;
  int get height => defaultHeight;
  double get scale => defaultScale;
  double get originX => defaultOriginX;
  double get originY => defaultOriginY;
  int get marginX => defaultRoomMarginX;
  int get marginY => defaultRoomMarginY;

  String get roomId;
  bool get supportsCornerTurn => true;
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

  /// Transient guest sprite to draw inside the window opening.
  @protected
  Sprite? get windowGuestSprite => _windowGuestSprite;

  /// Cache key for [windowGuestSprite].
  @protected
  String? get windowGuestCacheKey => _windowGuestCacheKey;

  /// Supplies a transient guest sprite to draw inside the window opening.
  void setWindowGuestSprite(Sprite? sprite, {String? cacheKey}) {
    _windowGuestSprite = sprite;
    _windowGuestCacheKey = cacheKey;
  }

  /// Script target aliases mapping quest/script IDs to room touchArea/item IDs.
  Map<String, String> get highlightTargetAliases => const {};

  /// Builds floor, walls, architectural fixtures, props, and hit targets for [corner] and [block].
  void buildRoomGeometry(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
    TownRoomCorner corner,
    TownTimeBlock block,
    List<Town3dHitTarget> hitTargets,
  );

  /// Optional 3D-aligned threshold override in canonical floor coordinates for [doorwayId].
  TownPoint? doorwayThresholdPoint(String doorwayId) => null;

  /// Optional 1-step-inside arrival spot in canonical floor coordinates for [doorwayId].
  TownPoint? doorwayArrivalPoint(String doorwayId) => null;

  /// Whether [layoutPoint] lies in a tight furniture pocket companions avoid.
  bool isDisfavoredApproachPoint(TownPoint layoutPoint) => false;

  /// Resolves effective hit targets for [bake], applying dynamic [propStates] when supported.
  List<Town3dHitTarget> resolveHitTargets(
    Town3dCornerBake bake, {
    Map<String, String> propStates = const {},
  }) => bake.hitTargets;

  /// Dynamic pre-actor overlays rendered before shadows & character sprites.
  void drawDynamicPreActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {}

  /// Dynamic post-actor overlays rendered after character sprites.
  void drawDynamicPostActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick,
  ) {}

  /// Polymorphic pre-actor pass receiving optional declarative [propStates].
  void renderDynamicPreActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) => drawDynamicPreActors(e, bake, activeFlags, animTick);

  /// Polymorphic post-actor pass receiving optional declarative [propStates].
  void renderDynamicPostActors(
    Town3dCanvasEngine e,
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    Map<String, String> propStates = const {},
  }) => drawDynamicPostActors(e, bake, activeFlags, animTick);

  String? get _effectiveGuestKey {
    final guest = _windowGuestSprite;
    if (guest == null) return null;
    return _windowGuestCacheKey ?? spritePixelHash(guest);
  }

  /// Resolves cached dynamic pre-actor draw ops for one frame.
  List<Town3dDrawOp> resolveDynamicPreOps(
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    double animTimeSeconds = 0.0,
    Map<String, String> propStates = const {},
  }) => _preOpsCache.resolve(
    bake: bake,
    activeFlags: activeFlags,
    propStates: propStates,
    guestKey: _effectiveGuestKey,
    animTick: animTick,
    animTime: animTimeSeconds,
    build: (e) => renderDynamicPreActors(
      e,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    ),
  );

  /// Resolves cached dynamic post-actor draw ops for one frame.
  List<Town3dDrawOp> resolveDynamicPostOps(
    Town3dCornerBake bake,
    Set<String> activeFlags,
    int animTick, {
    double animTimeSeconds = 0.0,
    Map<String, String> propStates = const {},
  }) => _postOpsCache.resolve(
    bake: bake,
    activeFlags: activeFlags,
    propStates: propStates,
    guestKey: _effectiveGuestKey,
    animTick: animTick,
    animTime: animTimeSeconds,
    build: (e) => renderDynamicPostActors(
      e,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    ),
  );

  /// Whether either dynamic pass resolved for the frame read animation time.
  bool get dynamicOpsDependOnTime =>
      _preOpsCache.dependsOnTime || _postOpsCache.dependsOnTime;

  /// Optional floor sunlight patch during daytime blocks.
  ({double centerX, double centerY, double radiusX, double radiusY})?
  get floorSunPatch => null;

  /// Optional ceiling lamp pool during evening/night blocks.
  ({double wx, double wy})? get ceilingLampPool => const (wx: 0.0, wy: -0.1);

  /// Computes the 3D picture-space camera view `(w, h)` for a viewport.
  static ({int w, int h}) cameraViewForViewport({
    required double availW,
    required double availH,
    required int pictureW,
    required int pictureH,
    required int cameraZoom,
  }) {
    int roundDown6(int v) => math.max(6, (v ~/ 6) * 6);
    if (cameraZoom <= 1) {
      return (w: pictureW, h: pictureH);
    }
    final safeW = math.max(1.0, availW);
    final safeH = math.max(1.0, availH);
    if (safeH >= safeW) {
      final fit1x = math.min(safeW / pictureW, safeH / pictureH);
      final targetZoom = ((0.63 * safeH) / (pictureH * fit1x)).clamp(
        1.50,
        1.65,
      );
      final camW = roundDown6((pictureW / targetZoom).round())
          .clamp(12, roundDown6(pictureW));
      final camH = roundDown6(pictureH);
      return (w: camW, h: camH);
    }
    return (w: roundDown6(pictureW), h: roundDown6(pictureH));
  }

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
    int roundDown6(int v) => math.max(6, (v ~/ 6) * 6);
    final maxPicW = roundDown6(pictureW);
    final maxPicH = roundDown6(pictureH);
    if (cameraZoom > 1) {
      final view = cameraViewForViewport(
        availW: availW,
        availH: availH,
        pictureW: pictureW,
        pictureH: pictureH,
        cameraZoom: cameraZoom,
      );
      final fit = math.min(devW / view.w, devH / view.h);
      final dispWDev = view.w * fit;
      final dispHDev = view.h * fit;
      final k = math.max(
        1,
        math.max((dispWDev / maxPicW).ceil(), (dispHDev / maxPicH).ceil()),
      );
      final fw = math.min(
        maxPicW,
        math.max(12, roundDown6((dispWDev / k).round())),
      );
      final fh = math.min(
        maxPicH,
        math.max(12, roundDown6((dispHDev / k).round())),
      );
      return StoryFrame(fw, fh, k);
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

  final Map<TownRoomCorner, Town3dProjection> _projections = {};
  final Map<(TownTimeBlock, TownRoomCorner), Town3dCornerBake> _cache = {};
  int _bakeCount = 0;

  /// Total number of full corner bakes performed by this scene instance.
  @visibleForTesting
  int get debugBakeCount => _bakeCount;

  /// Number of corner bakes currently retained in the LRU cache.
  int get cachedBakeCount => _cache.length;

  /// Returns the cached pure-Dart [Town3dProjection] for [corner].
  Town3dProjection projectionFor(TownRoomCorner corner) =>
      _projections.putIfAbsent(
        corner,
        () => Town3dProjection(
          w: width,
          h: height,
          s: scale,
          originX: originX,
          originY: originY,
          yaw: corner.yaw,
        ),
      );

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

  /// Places a prop using `angledPropPack` (falling back to `turnedBox`)
  /// and optionally registers a [Town3dHitTarget] in [out].
  @protected
  void placeProp(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b,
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
    final angled = angledPropPack;
    TownAngledPropSprite? angledSprite;
    if (angled != null && angled.contains(propId)) {
      final propCorner = TownAngledPropCorner.fromWorldYaw(
        propFacingYaw: facingYaw,
        cameraCornerYaw: corner.yaw,
      );
      angledSprite = angled.sprite(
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
          cacheKey: 'angled|$propId|${propCorner.name}|${xSlice ?? ''}',
          slotKey: xSlice == null
              ? 'prop:$id'
              : 'prop:$id:slice:${xSlice.$1}-${xSlice.$2}',
        );
      }
    }
    if (angledSprite == null) {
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
        e.projection,
        wx,
        wy,
        floorZ,
        yaw: yaw,
        fallbackSize: fallbackSize,
        angledSprite: angledSprite,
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

  Town3dCornerBake _bake(TownTimeBlock block, TownRoomCorner corner) {
    _bakeCount++;
    final proj = projectionFor(corner);
    final e = Town3dCanvasEngine(proj);
    final b = Town3dCanvasBuilder(e);

    final hitTargets = <Town3dHitTarget>[];
    buildRoomGeometry(e, b, corner, block, hitTargets);
    final canvasScene = e.buildScene();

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
      projection: proj,
      canvasScene: canvasScene,
      floorSpace: roomFloorSpace,
      hitTargets: List.unmodifiable(hitTargets),
      doorwayRects: Map.unmodifiable(doorwayRects),
      touchRects: Map.unmodifiable(touchRects),
      itemRects: Map.unmodifiable(itemRects),
      light: TownLight.of(block),
    );
  }
}
