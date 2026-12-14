import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_map_painter.dart';
import 'package:feature_town/src/town_room_art.dart' show TownPicRect;
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:material_ui/material_ui.dart';

final class _BakeCacheKey {
  const _BakeCacheKey({
    required this.w,
    required this.h,
    required this.layoutKey,
    required this.timeBlock,
    required this.unlockedKey,
  });

  final int w;
  final int h;
  final String layoutKey;
  final TownTimeBlock timeBlock;
  final String unlockedKey;

  @override
  bool operator ==(Object other) =>
      other is _BakeCacheKey &&
      other.w == w &&
      other.h == h &&
      other.layoutKey == layoutKey &&
      other.timeBlock == timeBlock &&
      other.unlockedKey == unlockedKey;

  @override
  int get hashCode => Object.hash(w, h, layoutKey, timeBlock, unlockedKey);
}

/// Complete immutable GPU render payload for one Town Map frame.
final class TownMapFrameState {
  const TownMapFrameState({
    required this.baked,
    required this.layout,
    required this.snapshot,
    required this.openBuildingIds,
    required this.animSeconds,
    required this.reduceMotion,
    this.spritePack,
    this.worldSprites,
    this.activeRoute,
    this.travelProgress = 0.0,
    this.pack,
    this.travelVehicleOverride,
    this.isRtl = false,
    this.minSunTopY = 0.0,
  });

  final BakedMapEntry baked;
  final TownLayout layout;
  final TownSnapshot snapshot;
  final Set<String> openBuildingIds;
  final double animSeconds;
  final bool reduceMotion;
  final CreatorSpritePack? spritePack;
  final TownWorldSpritePack? worldSprites;
  final TownRoutePath? activeRoute;
  final double travelProgress;
  final TownPack? pack;
  final String? travelVehicleOverride;
  final bool isRtl;
  final double minSunTopY;

  Map<String, TownPicRect> get hitRects => baked.hitRects;
  int get width => baked.projection.canvasW;
  int get height => baked.projection.canvasH;
}

/// GPU Canvas frame-state builder, LRU static-bake cache, and test rasterizer
/// for the Town Map.
abstract final class TownMapArt {
  static const int _maxCachedBakes = 8;

  static final Expando<String> _layoutKeyCache = Expando<String>(
    'townMapLayoutKey',
  );
  static final LinkedHashMap<_BakeCacheKey, BakedMapEntry> _bakeCache =
      LinkedHashMap<_BakeCacheKey, BakedMapEntry>();
  static int _bakeCount = 0;

  /// Clears cached [BakedMapEntry] bakes and resets the bake counter (for tests).
  @visibleForTesting
  static void clearCacheForTest() {
    _bakeCache.clear();
    _bakeCount = 0;
  }

  /// Number of static map bakes performed since startup or [clearCacheForTest].
  @visibleForTesting
  static int get bakeCountForTest => _bakeCount;

  /// Builds or reuses the static [BakedMapEntry] and returns an immutable
  /// [TownMapFrameState] for [TownMapCanvasPainter].
  static TownMapFrameState prepareFrame({
    required int width,
    required int height,
    required TownLayout layout,
    required TownSnapshot snapshot,
    double animSeconds = 0.0,
    bool reduceMotion = false,
    CreatorSpritePack? spritePack,
    TownWorldSpritePack? worldSprites,
    TownRoutePath? activeRoute,
    double travelProgress = 0.0,
    TownPack? pack,
    String? travelVehicleOverride,
    bool? isRtl,
    double minSunTopY = 0.0,
  }) {
    layout = TownStreetRouter.mapLayout(layout);
    final resolvedWorld = worldSprites ?? TownWorldSpritePack.loadedOrNull;
    final unlocked = snapshot.unlockedBuildingIds;
    final openBuildingIds = <String>{
      for (final b in layout.buildings)
        if (unlocked.isEmpty
            ? b.id == snapshot.currentBuildingId
            : unlocked.contains(b.id))
          b.id,
    };
    final openList = openBuildingIds.toList()..sort();

    final cacheKey = _BakeCacheKey(
      w: width,
      h: height,
      layoutKey: _computeLayoutKey(layout, pack),
      timeBlock: snapshot.timeBlock,
      unlockedKey: openList.join(','),
    );

    var baked = _bakeCache.remove(cacheKey);
    if (baked != null) {
      _bakeCache[cacheKey] = baked;
    } else {
      final projection = TownLayoutProjection.fromLayout(
        layout,
        canvasW: width,
        canvasH: height,
      );
      baked = TownMapBake.bake(
        layout: layout,
        projection: projection,
        block: snapshot.timeBlock,
        openBuildingIds: openBuildingIds,
        pack: pack,
      );
      _bakeCount++;
      if (_bakeCache.length >= _maxCachedBakes) {
        _bakeCache.remove(_bakeCache.keys.first);
      }
      _bakeCache[cacheKey] = baked;
    }

    return TownMapFrameState(
      baked: baked,
      layout: layout,
      snapshot: snapshot,
      openBuildingIds: Set.unmodifiable(openBuildingIds),
      animSeconds: animSeconds,
      reduceMotion: reduceMotion,
      spritePack: spritePack,
      worldSprites: resolvedWorld,
      activeRoute: activeRoute,
      travelProgress: travelProgress,
      pack: pack,
      travelVehicleOverride: travelVehicleOverride,
      isRtl: isRtl ?? (pack?.language.uiTextDirection == TextDirection.rtl),
      minSunTopY: minSunTopY,
    );
  }

  /// Screen-projected cardinal direction along [route] at normalized progress [t].
  static CreatorDirection screenDirectionAt(
    TownLayoutProjection projection,
    TownRoutePath route,
    double t,
  ) {
    final clamped = t.clamp(0.0, 1.0);
    final double t0;
    final double t1;
    if (clamped < 0.98) {
      t0 = clamped;
      t1 = (clamped + 0.02).clamp(0.0, 1.0);
    } else {
      t0 = (clamped - 0.02).clamp(0.0, 1.0);
      t1 = clamped;
    }
    final w0 = projection.layoutToWorld(route.sampleAt(t0));
    final w1 = projection.layoutToWorld(route.sampleAt(t1));
    final p0 = projection.projectWorld(w0.x, w0.y, 0.0);
    final p1 = projection.projectWorld(w1.x, w1.y, 0.0);
    final dsx = p1.x - p0.x;
    final dsy = p1.y - p0.y;
    if (dsx.abs() < 1e-4 && dsy.abs() < 1e-4) {
      return route.directionAt(t);
    }
    if (dsx.abs() >= dsy.abs()) {
      return dsx >= 0 ? CreatorDirection.right : CreatorDirection.left;
    }
    return dsy >= 0 ? CreatorDirection.front : CreatorDirection.back;
  }

  /// Resolves the vehicle sprite ID for [route] and [snapshot], or `null` for walking.
  static String? resolveTravelVehicleId(
    TownRoutePath route,
    TownSnapshot snapshot, {
    String? override,
  }) {
    if (override != null) return override;
    if (route.mode == TownTravelMode.drive) {
      return (snapshot.learnerLevel == CefrLevel.a1 &&
              route.nodeIds.contains('node_bus_stop'))
          ? 'veh_bus'
          : 'veh_car_sedan';
    }
    if (route.mode == TownTravelMode.ride) {
      return snapshot.appearance.gearIds.any((g) => g.contains('moto'))
          ? 'veh_moto_red'
          : 'veh_bicycle';
    }
    return null;
  }

  static String _computeLayoutKey(TownLayout layout, TownPack? pack) {
    var base = _layoutKeyCache[layout];
    if (base == null) {
      final buf = StringBuffer();
      for (final n in layout.nodes) {
        buf.write('${n.id}:${n.x},${n.y};');
      }
      buf.write('|');
      for (final s in layout.streets) {
        buf.write('${s.id}:${s.fromNodeId}->${s.toNodeId}:');
        for (final wp in s.waypoints) {
          buf.write('${wp.x},${wp.y},');
        }
        buf.write(';');
      }
      buf.write('|');
      for (final b in layout.buildings) {
        buf.write(
          '${b.id}@${b.nodeId}:${b.entryRoomId}:${b.primaryArea?.index};',
        );
      }
      base = buf.toString();
      _layoutKeyCache[layout] = base;
    }
    if (pack == null) return base;
    return '$base|${identityHashCode(pack)}:${pack.rooms.keys.length}';
  }

  /// Rasterizes [frame] offscreen via [TownMapCanvasPainter] to RGBA `Uint32List`
  /// for deterministic unit tests and headless verification.
  @visibleForTesting
  static Future<Uint32List> rasterizeFrameForTest(
    TownMapFrameState frame, {
    int? width,
    int? height,
  }) async {
    final w = math.max(1, width ?? frame.width);
    final h = math.max(1, height ?? frame.height);
    final cache = Town3dGpuImageCache();
    ui.Picture? picture;
    ui.Image? image;
    try {
      await cache.prewarm(TownMapCanvasPainter.collectSpritesForPrewarm(frame));
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      );
      TownMapCanvasPainter(
        frameState: () => frame,
        imageCache: cache,
      ).paint(canvas, Size(w.toDouble(), h.toDouble()));
      picture = recorder.endRecording();
      image = await picture.toImage(w, h);
      final bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) return Uint32List(w * h);
      final bytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      final copy = Uint8List.fromList(bytes);
      return copy.buffer.asUint32List(0, w * h);
    } finally {
      image?.dispose();
      picture?.dispose();
      cache.dispose();
    }
  }
}
