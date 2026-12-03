import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_sprite_scaler.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

final class _BakeCacheKey {
  const _BakeCacheKey({
    required this.w,
    required this.h,
    required this.layoutKey,
    required this.timeBlock,
    required this.unlockedKey,
    required this.worldSprites,
  });

  final int w;
  final int h;
  final String layoutKey;
  final TownTimeBlock timeBlock;
  final String unlockedKey;
  final TownWorldSpritePack? worldSprites;

  @override
  bool operator ==(Object other) =>
      other is _BakeCacheKey &&
      other.w == w &&
      other.h == h &&
      other.layoutKey == layoutKey &&
      other.timeBlock == timeBlock &&
      other.unlockedKey == unlockedKey &&
      identical(other.worldSprites, worldSprites);

  @override
  int get hashCode => Object.hash(
    w,
    h,
    layoutKey,
    timeBlock,
    unlockedKey,
    identityHashCode(worldSprites),
  );
}

/// 3D pixel-art exterior Town Map renderer backed by `coqui_pixel` and Meshy
/// exterior/vehicle sprites with LRU `BakedSet` caching.
abstract final class TownMapArt {
  static const int _maxCachedBakes = 8;
  static const int _charSpriteW = 48;
  static const int _charSpriteH = 64;

  static final int _routeGlow = hexColour('#FFD166');
  static final int _routeEdge = hexColour('#56B4E9');
  static final int _amber = hexColour('#E69F00');
  static final int _starWhite = hexColour('#FFF8E7');
  static final int _cream = hexColour('#F7F1E3');
  static final int _dustWarm = hexColour('#D8C8AE');

  static final LinkedHashMap<_BakeCacheKey, BakedMapEntry> _bakeCache =
      LinkedHashMap<_BakeCacheKey, BakedMapEntry>();
  static final LinkedHashMap<String, Sprite> _miniNpcCache =
      LinkedHashMap<String, Sprite>();
  static int _bakeCount = 0;

  /// Clears cached [BakedSet] entries (for unit tests).
  @visibleForTesting
  static void clearCacheForTest() {
    _bakeCache.clear();
    _miniNpcCache.clear();
    _bakeCount = 0;
  }

  /// Number of static map bakes performed since startup or [clearCacheForTest].
  @visibleForTesting
  static int get bakeCountForTest => _bakeCount;

  /// Renders a coherent Town Map frame for [layout] and [snapshot] into
  /// [display] and returns building hit rectangles in picture coordinates.
  static Map<String, TownPicRect> renderTownFrame({
    required PpEngine engine,
    required Uint32List display,
    required TownLayout layout,
    required TownSnapshot snapshot,
    required int animTick,
    CreatorSpritePack? spritePack,
    TownWorldSpritePack? worldSprites,
    TownRoutePath? activeRoute,
    double travelProgress = 0.0,
    TownPack? pack,
    String? travelVehicleOverride,
  }) {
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
      w: engine.W,
      h: engine.H,
      layoutKey: _computeLayoutKey(layout, pack),
      timeBlock: snapshot.timeBlock,
      unlockedKey: openList.join(','),
      worldSprites: resolvedWorld,
    );

    var baked = _bakeCache.remove(cacheKey);
    if (baked != null) {
      _bakeCache[cacheKey] = baked;
    } else {
      final projection = TownLayoutProjection.fromLayout(
        layout,
        canvasW: engine.W,
        canvasH: engine.H,
      );
      baked = TownMapBake.bake(
        engine: engine,
        layout: layout,
        projection: projection,
        block: snapshot.timeBlock,
        openBuildingIds: openBuildingIds,
        worldSprites: resolvedWorld,
        pack: pack,
      );
      _bakeCount++;
      if (_bakeCache.length >= _maxCachedBakes) {
        _bakeCache.remove(_bakeCache.keys.first);
      }
      _bakeCache[cacheKey] = baked;
    }

    // 1. Fast BakedSet restore.
    baked.set.restoreInto(engine);

    // 2. Swaying grass tufts & shimmering coastal water glints.
    final windT = engine.STILL
        ? 0.0
        : (animTick / 14.0 * engine.WIND_FPS).floor() / engine.WIND_FPS;
    engine.drawTufts(windT);
    if (engine.glints.isNotEmpty) {
      drawGlints(
        engine,
        engine.glints,
        windT,
        engine.bakedZ,
        engine.glintColour,
      );
    }

    // 3. Subtle sky/ambient animation (stars, lamp-halo shimmer, cloud shimmer).
    final block = snapshot.timeBlock;
    final isDark =
        block == TownTimeBlock.evening || block == TownTimeBlock.night;
    _paintAmbientSkyAndLamps(
      engine: engine,
      skyH: baked.projection.skyHeight,
      block: block,
      lampHeads: baked.lampHeads,
      animTick: animTick,
    );

    // 4. Active route golden-amber highlight or current-building brackets.
    if (activeRoute != null && activeRoute.waypoints.length >= 2) {
      _paintActiveRoute(
        engine: engine,
        route: activeRoute,
        projection: baked.projection,
        animTick: animTick,
      );
    } else {
      final curRect = baked.hitRects[snapshot.currentBuildingId];
      if (curRect != null) {
        final bw = math.max(12, curRect.w.round());
        final bh = math.max(12, curRect.h.round());
        final ring = TownRoomArt.buildHighlightBracketSprite(
          bw + 4,
          bh + 4,
          color: (animTick % 4) < 2 ? _routeGlow : _routeEdge,
        );
        TownRoomArt.blitSprite(
          engine,
          ring,
          TownRoomArt.clampInt(curRect.x.round() - 2, 0, engine.W - ring.w),
          TownRoomArt.clampInt(curRect.y.round() - 2, 0, engine.H - ring.h),
        );
      }
    }

    // 5. Wordless 14fps need cues on open buildings.
    for (final b in layout.buildings) {
      if (!openBuildingIds.contains(b.id)) continue;
      final needs = snapshot.buildingNeeds[b.id];
      if (needs == null || needs.isEmpty) continue;
      final rect = baked.hitRects[b.id];
      if (rect == null) continue;
      _paintBuildingNeedCues(
        engine: engine,
        rect: rect,
        needs: needs,
        animTick: animTick,
        light: baked.light,
        spritePack: spritePack,
        worldSprites: resolvedWorld,
      );
    }

    // 6. Active traveller (vehicle / rider / scaled walker) along street route.
    if (activeRoute != null && activeRoute.waypoints.isNotEmpty) {
      final layoutPos = activeRoute.sampleAt(travelProgress);
      final canvasPos = baked.projection.layoutToCanvas(layoutPos);
      final dir = activeRoute.directionAt(travelProgress);
      _paintTraveller(
        engine: engine,
        pos: canvasPos,
        dir: dir,
        route: activeRoute,
        snapshot: snapshot,
        spritePack: spritePack,
        worldSprites: resolvedWorld,
        light: baked.light,
        animTick: animTick,
        isDark: isDark,
        travelVehicleOverride: travelVehicleOverride,
      );
    }

    final count = math.min(display.length, engine.pix.length);
    display.setRange(0, count, engine.pix, 0);
    return baked.hitRects;
  }

  static String _computeLayoutKey(TownLayout layout, TownPack? pack) {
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
    if (pack != null) {
      buf.write('|${identityHashCode(pack)}:${pack.rooms.keys.length}');
    }
    return buf.toString();
  }

  static void _paintAmbientSkyAndLamps({
    required PpEngine engine,
    required int skyH,
    required TownTimeBlock block,
    required List<({int x, int y})> lampHeads,
    required int animTick,
  }) {
    final w = engine.W;
    if (block == TownTimeBlock.night) {
      final phase = (animTick ~/ 3) % 3;
      final maxX = math.max(8, w - 8);
      final maxY = math.max(8, skyH - 12);
      for (var i = 0; i < 14; i++) {
        final sx = (i * 37 + 11) % maxX;
        final sy = 4 + (i * 19 + 5) % maxY;
        final idx = sy * w + sx;
        if (engine.zb[idx] > -1e8) continue;
        if ((i + phase) % 3 != 0) {
          engine.pix[idx] = _starWhite;
        }
      }
    } else if (block != TownTimeBlock.evening) {
      // Gentle daytime sky cloud shimmer.
      final phase = (animTick ~/ 4) % 4;
      final cloudW = math.max<int>(12, w - 12);
      final cloudH = math.max<int>(6, skyH - 18);
      for (var i = 0; i < 8; i++) {
        final sx = (i * 29 + 14 + phase * 2) % cloudW;
        final sy = 6 + (i * 7) % cloudH;
        final idx = sy * w + sx;
        if (engine.zb[idx] <= -1e8) {
          engine.pix[idx] = _cream;
        }
      }
    }

    if ((block == TownTimeBlock.evening || block == TownTimeBlock.night) &&
        lampHeads.isNotEmpty) {
      final pulse = 0.28 + 0.14 * math.sin(animTick * 0.45);
      for (final head in lampHeads) {
        for (var dy = -2; dy <= 2; dy++) {
          final iy = head.y + dy;
          if (iy < 0 || iy >= engine.H) continue;
          for (var dx = -2; dx <= 2; dx++) {
            final ix = head.x + dx;
            if (ix < 0 || ix >= engine.W) continue;
            final dist2 = dx * dx + dy * dy;
            if (dist2 > 4) continue;
            final idx = iy * engine.W + ix;
            if (dist2 <= 1) {
              engine.pix[idx] = (animTick % 8 < 4) ? _routeGlow : _amber;
            } else {
              final c = engine.pix[idx];
              final k = pulse * (1.0 - dist2 / 5.0);
              engine.pix[idx] = engine.rgb(
                (c & 255) * (1.0 - k) + 255 * k,
                ((c >> 8) & 255) * (1.0 - k) + 206 * k,
                ((c >> 16) & 255) * (1.0 - k) + 102 * k,
              );
            }
          }
        }
      }
    }
  }

  static void _paintActiveRoute({
    required PpEngine engine,
    required TownRoutePath route,
    required TownLayoutProjection projection,
    required int animTick,
  }) {
    final pts = [
      for (final wp in route.waypoints) projection.layoutToCanvas(wp),
    ];
    for (var i = 0; i < pts.length - 1; i++) {
      _drawRouteSegment(
        engine,
        pts[i],
        pts[i + 1],
        radius: 2,
        color: _routeEdge,
      );
    }
    final shift = (animTick ~/ 2) % 4;
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final steps = math.max(1, math.sqrt(dx * dx + dy * dy).ceil());
      for (var s = 1; s < steps; s++) {
        if (((s - shift) % 4).abs() > 1) continue;
        final t = s / steps;
        final px = (a.x + dx * t).round();
        final py = (a.y + dy * t).round();
        if (px >= 0 && px < engine.W && py >= 0 && py < engine.H) {
          final idx = py * engine.W + px;
          if (engine.ground[idx] != 0 &&
              engine.zb[idx] == engine.groundZ[idx]) {
            engine.pix[idx] = _routeGlow;
          }
        }
      }
    }
  }

  static void _drawRouteSegment(
    PpEngine engine,
    TownPoint a,
    TownPoint b, {
    required int radius,
    required int color,
  }) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final steps = math.max(1, math.sqrt(dx * dx + dy * dy).ceil());
    final r2 = radius * radius;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final cx = (a.x + dx * t).round();
      final cy = (a.y + dy * t).round();
      for (var oy = -radius; oy <= radius; oy++) {
        final py = cy + oy;
        if (py < 0 || py >= engine.H) continue;
        for (var ox = -radius; ox <= radius; ox++) {
          final px = cx + ox;
          if (px < 0 || px >= engine.W) continue;
          if (ox * ox + oy * oy <= r2) {
            final idx = py * engine.W + px;
            if (engine.ground[idx] != 0 &&
                engine.zb[idx] == engine.groundZ[idx]) {
              engine.pix[idx] = color;
            }
          }
        }
      }
    }
  }

  static void _paintBuildingNeedCues({
    required PpEngine engine,
    required TownPicRect rect,
    required Set<NeedArea> needs,
    required int animTick,
    required TownLight light,
    CreatorSpritePack? spritePack,
    TownWorldSpritePack? worldSprites,
  }) {
    final x = rect.x.round();
    final y = rect.y.round();
    final w = rect.w.round();
    final h = rect.h.round();

    for (final area in NeedArea.values) {
      if (!needs.contains(area)) continue;
      switch (area) {
        case NeedArea.hungry:
          TownRoomFx.steam(engine, x + w * 0.5, y + 4.0, animTick);
        case NeedArea.bills:
          final mx = TownRoomArt.clampInt(x - 2, 2, engine.W - 8);
          final my = TownRoomArt.clampInt(y + h - 2, 14, engine.H - 1);
          final mailbox = worldSprites?.sprite('prop_mailbox', height: 13);
          if (mailbox != null) {
            TownRoomArt.blitSprite(
              engine,
              TownRoomFx.lit(mailbox, light),
              mx - mailbox.w ~/ 2,
              my - mailbox.h,
            );
          } else {
            final fallback = TownRoomArt.buildNeedIconSprite(NeedArea.bills);
            TownRoomArt.blitSprite(
              engine,
              fallback,
              mx - fallback.w ~/ 2,
              my - fallback.h,
            );
          }
          final flagCol = (animTick % 4) < 2 ? _routeGlow : _amber;
          for (var dy = 0; dy < 3; dy++) {
            final fx = TownRoomArt.clampInt(mx + 2, 0, engine.W - 1);
            final fy = TownRoomArt.clampInt(my - 11 + dy, 0, engine.H - 1);
            engine.pix[fy * engine.W + fx] = flagCol;
          }
        case NeedArea.lonely:
          final waveFrame = (animTick ~/ 4) % 2;
          final npc = _getMiniWavingNeighbor(spritePack, waveFrame);
          final nx = TownRoomArt.clampInt(x + w - 4, 1, engine.W - npc.w - 1);
          final ny = TownRoomArt.clampInt(
            y + h - npc.h,
            1,
            engine.H - npc.h - 1,
          );
          TownRoomArt.blitSprite(engine, TownRoomFx.lit(npc, light), nx, ny);
        case NeedArea.tired:
          final moon = TownRoomFx.moonGlint();
          final pulseOffset = (animTick % 6) < 3 ? 0 : -1;
          final mx = TownRoomArt.clampInt(
            x + w ~/ 2 - moon.w ~/ 2,
            1,
            engine.W - moon.w - 1,
          );
          final my = TownRoomArt.clampInt(
            y - 5 + pulseOffset,
            1,
            engine.H - moon.h - 1,
          );
          if ((animTick % 6) < 5) {
            TownRoomArt.blitSprite(engine, moon, mx, my);
          }
        case NeedArea.messyHome:
          final baseX = TownRoomArt.clampInt(x + w ~/ 2 + 5, 2, engine.W - 6);
          final baseY = TownRoomArt.clampInt(y + h - 4, 2, engine.H - 3);
          for (var m = 0; m < 4; m++) {
            final phase = (animTick + m * 3) % 8;
            final dx = (phase < 4 ? phase : 8 - phase) - 1;
            final dy = ((m * 2 + animTick ~/ 2) % 3) - 1;
            final px = TownRoomArt.clampInt(
              baseX + dx + m * 2 - 3,
              0,
              engine.W - 1,
            );
            final py = TownRoomArt.clampInt(
              baseY + dy - (m % 2),
              0,
              engine.H - 1,
            );
            engine.pix[py * engine.W + px] = (m % 2 == 0) ? _cream : _dustWarm;
          }
      }
    }
  }

  static Sprite _getMiniWavingNeighbor(
    CreatorSpritePack? spritePack,
    int waveFrame,
  ) {
    final packId = spritePack == null ? 0 : identityHashCode(spritePack);
    final key = '$packId|$waveFrame';
    final hit = _miniNpcCache.remove(key);
    if (hit != null) {
      _miniNpcCache[key] = hit;
      return hit;
    }
    final full = TownRoomArt.composeNpcSprite(
      spritePack: spritePack,
      appearance: CreatorCatalog.defaultAppearance,
      frameIndex: waveFrame,
      direction: CreatorDirection.front,
      pose: TownNpcPose.waving,
    );
    final scaled = TownSpriteScaler.scale(
      TownPixels(full.w, full.h, full.px),
      14,
      19,
    );
    final sprite = Sprite(scaled.w, scaled.h, scaled.px);
    if (_miniNpcCache.length >= 8) {
      _miniNpcCache.remove(_miniNpcCache.keys.first);
    }
    _miniNpcCache[key] = sprite;
    return sprite;
  }

  static void _paintTraveller({
    required PpEngine engine,
    required TownPoint pos,
    required CreatorDirection dir,
    required TownRoutePath route,
    required TownSnapshot snapshot,
    required CreatorSpritePack? spritePack,
    required TownWorldSpritePack? worldSprites,
    required TownLight light,
    required int animTick,
    required bool isDark,
    String? travelVehicleOverride,
  }) {
    final bob = (animTick ~/ 2) % 2;
    final cx = pos.x.round();
    final cy = pos.y.round();

    // Critical 90-degree vehicle facing mapping verified on town_world_sprites.bin.
    final vehFacing = switch (dir) {
      CreatorDirection.left => TownSpriteFacing.front,
      CreatorDirection.right => TownSpriteFacing.back,
      CreatorDirection.front => TownSpriteFacing.right,
      CreatorDirection.back => TownSpriteFacing.left,
    };

    final String? vehicleId;
    if (travelVehicleOverride != null) {
      vehicleId = travelVehicleOverride;
    } else if (route.mode == TownTravelMode.drive) {
      vehicleId =
          (snapshot.learnerLevel == CefrLevel.a1 &&
              route.nodeIds.contains('node_bus_stop'))
          ? 'veh_bus'
          : 'veh_car_sedan';
    } else if (route.mode == TownTravelMode.ride) {
      vehicleId = snapshot.appearance.gearIds.any((g) => g.contains('moto'))
          ? 'veh_moto_red'
          : 'veh_bicycle';
    } else {
      vehicleId = null;
    }

    if (vehicleId != null) {
      final targetH = switch (vehicleId) {
        'veh_bus' => 17,
        'veh_car_sedan' || 'veh_delivery_van' => 15,
        _ => 14,
      };
      final raw = worldSprites?.sprite(
        vehicleId,
        facing: vehFacing,
        height: targetH,
      );
      if (raw != null) {
        _paintGroundShadow(
          engine,
          cx,
          cy + 2,
          rx: (raw.w * 0.45).round(),
          ry: 3,
        );
        if (isDark) {
          _paintHeadlights(engine, cx: cx, cy: cy + 1 - bob, dir: dir);
        }
        final lit = TownRoomFx.lit(raw, light);
        TownRoomArt.blitSprite(
          engine,
          lit,
          TownRoomArt.clampInt(cx - lit.w ~/ 2, 0, engine.W - lit.w),
          TownRoomArt.clampInt(cy + 2 - lit.h - bob, 0, engine.H - lit.h),
        );
        return;
      }

      // 3D PpBuild vehicle fallback when worldSprites == null or sprite missing.
      _paintGroundShadow(engine, cx, cy + 2, rx: 8, ry: 3);
      if (isDark) {
        _paintHeadlights(engine, cx: cx, cy: cy + 1 - bob, dir: dir);
      }
      _paint3dFallbackVehicle(
        engine: engine,
        cx: cx,
        cy: cy + 2 - bob,
        dir: dir,
        isRide: route.mode == TownTravelMode.ride,
      );
      return;
    }

    // Walk (or vehicle pack unavailable): 18x24 TownSpriteScaler character sprite.
    _paintGroundShadow(engine, cx, cy + 2, rx: 6, ry: 2);
    final fullPx = TownRoomArt.composeCharacter(
      spritePack: spritePack,
      appearance: snapshot.appearance,
      direction: dir,
      pose: CreatorPose.walk,
      frameIndex: (animTick ~/ 2) % 6,
    );
    assert(fullPx.length == _charSpriteW * _charSpriteH);
    final scaled = TownSpriteScaler.scale(
      TownPixels(_charSpriteW, _charSpriteH, fullPx),
      18,
      24,
    );
    final walkSprite = TownRoomFx.lit(
      Sprite(scaled.w, scaled.h, scaled.px),
      light,
    );
    TownRoomArt.blitSprite(
      engine,
      walkSprite,
      TownRoomArt.clampInt(cx - walkSprite.w ~/ 2, 0, engine.W - walkSprite.w),
      TownRoomArt.clampInt(
        cy + 2 - walkSprite.h - bob,
        0,
        engine.H - walkSprite.h,
      ),
    );
  }

  static void _paint3dFallbackVehicle({
    required PpEngine engine,
    required int cx,
    required int cy,
    required CreatorDirection dir,
    required bool isRide,
  }) {
    final build = PpBuild(engine);
    final wp = engine.unproject(cx.toDouble(), cy.toDouble());
    final horizontal =
        dir == CreatorDirection.left || dir == CreatorDirection.right;
    final rx = isRide ? 0.14 : (horizontal ? 0.26 : 0.18);
    final ry = isRide ? 0.14 : (horizontal ? 0.18 : 0.26);
    final bodyColor = isRide ? build.C.orange : build.C.teal;

    build.block(
      wp.x - rx,
      wp.y - ry,
      0.06,
      wp.x + rx,
      wp.y + ry,
      isRide ? 0.20 : 0.26,
      bodyColor,
    );
    if (isRide) {
      engine.sphere(wp.x, wp.y, 0.30, 0.11, build.C.peach);
    } else {
      build.block(
        wp.x - rx * 0.58,
        wp.y - ry * 0.58,
        0.26,
        wp.x + rx * 0.58,
        wp.y + ry * 0.58,
        0.44,
        build.C.glass,
        build.C.white,
      );
    }
    engine.sphere(wp.x - rx * 0.65, wp.y + ry * 0.75, 0.08, 0.08, build.C.dark);
    engine.sphere(wp.x + rx * 0.65, wp.y + ry * 0.75, 0.08, 0.08, build.C.dark);
  }

  static void _paintGroundShadow(
    PpEngine engine,
    int cx,
    int cy, {
    required int rx,
    required int ry,
  }) {
    final safeRx = math.max(2, rx);
    final safeRy = math.max(1, ry);
    for (var dy = -safeRy; dy <= safeRy; dy++) {
      final iy = cy + dy;
      if (iy < 0 || iy >= engine.H) continue;
      for (var dx = -safeRx; dx <= safeRx; dx++) {
        final ix = cx + dx;
        if (ix < 0 || ix >= engine.W) continue;
        final nx = dx / safeRx;
        final ny = dy / safeRy;
        final q = nx * nx + ny * ny;
        if (q > 1.0) continue;
        if (q > 0.45 && engine.bayerAt(ix, iy) < (q - 0.45) * 1.2) continue;
        final i = iy * engine.W + ix;
        if (engine.ground[i] == 0) continue;
        engine.tint(i, 0.60, 0.58, 0.74);
      }
    }
  }

  static void _paintHeadlights(
    PpEngine engine, {
    required int cx,
    required int cy,
    required CreatorDirection dir,
  }) {
    final (int dx, int dy) = switch (dir) {
      CreatorDirection.left => (-1, 0),
      CreatorDirection.right => (1, 0),
      CreatorDirection.front => (0, 1),
      CreatorDirection.back => (0, -1),
    };
    for (var step = 5; step <= 18; step++) {
      final spread = 1 + step ~/ 5;
      final bx = cx + dx * step;
      final by = cy + dy * step;
      for (var w = -spread; w <= spread; w++) {
        final ix = bx + (dx == 0 ? w : 0);
        final iy = by + (dy == 0 ? w : 0);
        if (ix < 0 || iy < 0 || ix >= engine.W || iy >= engine.H) continue;
        final i = iy * engine.W + ix;
        if (engine.ground[i] == 0) continue;
        final fade = 1.0 - (step - 5) / 15.0;
        if (fade < engine.bayerAt(ix, iy) * 0.85) continue;
        final c = engine.pix[i];
        engine.pix[i] = engine.rgb(
          (c & 255) * (1.0 + 0.7 * fade) + 28 * fade,
          ((c >> 8) & 255) * (1.0 + 0.55 * fade) + 22 * fade,
          ((c >> 16) & 255) * (1.0 + 0.2 * fade) + 6 * fade,
        );
      }
    }
  }
}
