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

/// True-3D isometric Town Map renderer backed by `coqui_pixel` (`PpEngine` +
/// `PpBuild`) with z-buffer depth occlusion and LRU `BakedSet` caching.
abstract final class TownMapArt {
  static const int _maxCachedBakes = 8;
  static const int _maxCachedIsoEngines = 4;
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
  static final LinkedHashMap<String, PpEngine> _isoPool =
      LinkedHashMap<String, PpEngine>();
  static final LinkedHashMap<String, Sprite> _miniNpcCache =
      LinkedHashMap<String, Sprite>();
  static int _bakeCount = 0;

  /// Clears cached [BakedSet] entries and pooled isometric engines (for tests).
  @visibleForTesting
  static void clearCacheForTest() {
    _bakeCache.clear();
    _isoPool.clear();
    _miniNpcCache.clear();
    _bakeCount = 0;
  }

  /// Number of static map bakes performed since startup or [clearCacheForTest].
  @visibleForTesting
  static int get bakeCountForTest => _bakeCount;

  static PpEngine _acquireIsoEngine(
    TownLayoutProjection projection, {
    required bool still,
  }) {
    final key =
        '${projection.canvasW}x${projection.canvasH}|${projection.mapScale}|${projection.originX},${projection.originY}|$still';
    final hit = _isoPool.remove(key);
    if (hit != null) {
      _isoPool[key] = hit;
      return hit;
    }
    final created = projection.createIsoEngine(still: still);
    if (_isoPool.length >= _maxCachedIsoEngines) {
      _isoPool.remove(_isoPool.keys.first);
    }
    _isoPool[key] = created;
    return created;
  }

  /// Renders a coherent 3D isometric Town Map frame for [layout] and [snapshot]
  /// into [display] and returns building hit rectangles in picture coordinates.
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

    final iso = _acquireIsoEngine(baked.projection, still: engine.STILL);

    // 1. Fast BakedSet restore into pooled isometric PpEngine.
    baked.set.restoreInto(iso);
    iso.pendingShadows.clear();

    // 2. Animated water, surf foam, grass tufts, tree leaves, flag & fountain.
    final windT = iso.STILL ? 0.0 : animTick / 14.0;
    final steppedWindT = iso.STILL
        ? 0.0
        : (windT * iso.WIND_FPS).floor() / iso.WIND_FPS;

    _drawSea(iso, baked.waterPix, windT, baked.light);
    if (iso.glints.isNotEmpty) {
      drawGlints(
        iso,
        iso.glints,
        steppedWindT,
        iso.bakedZ,
        baked.light.apply(iso.glintColour),
      );
    }
    iso.drawTufts(steppedWindT);
    iso.drawLeaves(steppedWindT);

    for (final pole in baked.fortFlagPoles) {
      _drawWavingFlag(iso, pole.x, pole.y, pole.z, windT, baked.light);
    }
    for (final fount in baked.fountainTops) {
      _drawFountainJet(iso, fount.x, fount.y, fount.z, windT, baked.light);
    }

    // 3. Sky stars & evening/night street-lamp halo shimmer.
    final block = snapshot.timeBlock;
    final isDark =
        block == TownTimeBlock.evening || block == TownTimeBlock.night;
    _paintAmbientSkyAndLamps(
      iso: iso,
      horizonY: baked.horizonY,
      block: block,
      lampHeads: baked.lampHeads,
      animTick: animTick,
    );

    // 4. Active 3D street route highlight or current-building selection brackets.
    if (activeRoute != null && activeRoute.waypoints.length >= 2) {
      _paintActiveRoute(
        iso: iso,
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
          iso,
          ring,
          TownRoomArt.clampInt(curRect.x.round() - 2, 0, iso.W - ring.w),
          TownRoomArt.clampInt(curRect.y.round() - 2, 0, iso.H - ring.h),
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
        iso: iso,
        rect: rect,
        needs: needs,
        animTick: animTick,
        light: baked.light,
        spritePack: spritePack,
        worldSprites: resolvedWorld,
      );
    }

    // 6. Traveller in motion OR idle player (+ Mamá for A1) with 3D z-buffer occlusion.
    if (activeRoute != null && activeRoute.waypoints.isNotEmpty) {
      _paintTraveller(
        iso: iso,
        projection: baked.projection,
        route: activeRoute,
        travelProgress: travelProgress,
        snapshot: snapshot,
        spritePack: spritePack,
        worldSprites: resolvedWorld,
        pack: pack,
        light: baked.light,
        animTick: animTick,
        isDark: isDark,
        travelVehicleOverride: travelVehicleOverride,
      );
    } else {
      _paintIdleCharacters(
        iso: iso,
        layout: layout,
        projection: baked.projection,
        snapshot: snapshot,
        spritePack: spritePack,
        pack: pack,
        light: baked.light,
        animTick: animTick,
        windT: windT,
      );
    }

    // 7. Flush dynamic shadows onto the ground plane.
    iso.flushShadows();
    iso.applyShadows(iso.groundZ);

    final count = math.min(display.length, iso.pix.length);
    display.setRange(0, count, iso.pix, 0);
    assert(iso.pix.length == engine.pix.length);
    engine.pix.setAll(0, iso.pix);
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

  static void _drawSea(
    PpEngine iso,
    List<num> waterPix,
    double t,
    TownLight light,
  ) {
    if (waterPix.isEmpty) return;
    final lit = light.apply(iso.rgb(176, 226, 218));
    final soft = light.apply(iso.rgb(120, 190, 186));
    final foam = light.apply(iso.rgb(242, 248, 244));
    final w = iso.W;
    for (var n = 0; n < waterPix.length; n += 4) {
      final i = waterPix[n].toInt();
      if (iso.zb[i] != iso.groundZ[i]) continue;
      final u = waterPix[n + 1].toDouble();
      final v = waterPix[n + 2].toDouble();
      final sd = waterPix[n + 3].toDouble();
      if (sd > 0 && sd < 0.55 && math.sin(u * 1.4 + v * 0.9 + t * 2.6) > -0.1) {
        iso.pix[i] = foam;
        continue;
      }
      final ph = (v * 0.75 + math.sin(u * 0.55) * 1.3 + t * 0.9).remainder(3.0);
      if (ph > 0 && ph < 0.24 && iso.hash(i.remainder(w) >> 1, i ~/ w) > 0.38) {
        iso.pix[i] = iso.staticShadow[i] != 0 ? soft : lit;
      }
    }
  }

  static void _drawWavingFlag(
    PpEngine iso,
    double x,
    double y,
    double z,
    double t,
    TownLight light,
  ) {
    const flagColors = [244, 206, 96];
    final ramp = iso.rampOf(flagColors);
    for (var a = 0.0; a <= 0.85; a += 0.045) {
      final wave = math.sin(a * 6.0 - t * 6.0) * 0.10 * a;
      final shadeIdx = (3 + math.sin(a * 6.0 - t * 6.0)).round().clamp(1, 4);
      final col = light.apply(ramp[shadeIdx]);
      for (var b = 0.0; b <= 0.44; b += 0.045) {
        iso.plot(x + a * 0.7, y - a * 0.7 + wave, z - b, col);
      }
    }
  }

  static void _drawFountainJet(
    PpEngine iso,
    double x,
    double y,
    double z,
    double t,
    TownLight light,
  ) {
    final spout = light.apply(iso.rgb(228, 248, 255));
    final drop = light.apply(iso.rgb(138, 214, 240));
    for (var k = 0; k < 5; k++) {
      final phase = (t * 2.2 + k * 0.2) % 1.0;
      final angle = k * 1.256 + t * 0.7;
      final r = phase * 0.42;
      final dz = phase * (1.0 - phase) * 1.4;
      iso.plot(
        x + math.cos(angle) * r,
        y + math.sin(angle) * r,
        z + dz,
        phase < 0.45 ? spout : drop,
      );
    }
  }

  static void _paintAmbientSkyAndLamps({
    required PpEngine iso,
    required int horizonY,
    required TownTimeBlock block,
    required List<({int x, int y})> lampHeads,
    required int animTick,
  }) {
    final w = iso.W;
    if (block == TownTimeBlock.night) {
      final phase = (animTick ~/ 3) % 3;
      final maxX = math.max(8, w - 8);
      final maxY = math.max(8, horizonY - 10);
      for (var i = 0; i < 14; i++) {
        final sx = (i * 37 + 11) % maxX;
        final sy = 4 + (i * 19 + 5) % maxY;
        final idx = sy * w + sx;
        if (iso.zb[idx] > -1e8) continue;
        if ((i + phase) % 3 != 0) {
          iso.pix[idx] = _starWhite;
        }
      }
    }

    if ((block == TownTimeBlock.evening || block == TownTimeBlock.night) &&
        lampHeads.isNotEmpty) {
      final pulse = 0.28 + 0.14 * math.sin(animTick * 0.45);
      for (final head in lampHeads) {
        for (var dy = -2; dy <= 2; dy++) {
          final iy = head.y + dy;
          if (iy < 0 || iy >= iso.H) continue;
          for (var dx = -2; dx <= 2; dx++) {
            final ix = head.x + dx;
            if (ix < 0 || ix >= iso.W) continue;
            final dist2 = dx * dx + dy * dy;
            if (dist2 > 4) continue;
            final idx = iy * iso.W + ix;
            if (dist2 <= 1) {
              iso.pix[idx] = (animTick % 8 < 4) ? _routeGlow : _amber;
            } else {
              final c = iso.pix[idx];
              final k = pulse * (1.0 - dist2 / 5.0);
              iso.pix[idx] = iso.rgb(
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
    required PpEngine iso,
    required TownRoutePath route,
    required TownLayoutProjection projection,
    required int animTick,
  }) {
    final pts = <({double x, double y, double u, double v})>[
      for (final wp in route.waypoints) projection.layoutToWorld(wp),
    ];

    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final pa = iso.project(a.x, a.y, 0.08);
      final pb = iso.project(b.x, b.y, 0.08);
      final steps = math.max(
        1,
        math
            .sqrt(
              (pb.sx - pa.sx) * (pb.sx - pa.sx) +
                  (pb.sy - pa.sy) * (pb.sy - pa.sy),
            )
            .ceil(),
      );
      for (var s = 0; s <= steps; s++) {
        final t = s / steps;
        final wx = a.x + (b.x - a.x) * t;
        final wy = a.y + (b.y - a.y) * t;
        final p = iso.project(wx, wy, 0.08);
        final cx = p.sx.round();
        final cy = p.sy.round();
        final isPulse = (((s - (animTick ~/ 2)) % 4).abs() <= 1);
        final col = isPulse ? _routeGlow : _routeEdge;
        for (var oy = -1; oy <= 1; oy++) {
          final py = cy + oy;
          if (py < 0 || py >= iso.H) continue;
          for (var ox = -1; ox <= 1; ox++) {
            final px = cx + ox;
            if (px < 0 || px >= iso.W) continue;
            if (!isPulse && (ox.abs() + oy.abs() > 1)) continue;
            final idx = py * iso.W + px;
            if (p.d >= iso.zb[idx] - 0.35) {
              iso.pix[idx] = col;
            }
          }
        }
      }
    }
  }

  static void _paintBuildingNeedCues({
    required PpEngine iso,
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
          TownRoomFx.steam(iso, x + w * 0.5, y + 4.0, animTick);
        case NeedArea.bills:
          final mx = TownRoomArt.clampInt(x - 2, 2, iso.W - 8);
          final my = TownRoomArt.clampInt(y + h - 2, 14, iso.H - 1);
          final mailbox = worldSprites?.sprite('prop_mailbox', height: 12);
          if (mailbox != null) {
            TownRoomArt.blitSprite(
              iso,
              TownRoomFx.lit(mailbox, light),
              mx - mailbox.w ~/ 2,
              my - mailbox.h,
            );
          } else {
            final fallback = TownRoomArt.buildNeedIconSprite(NeedArea.bills);
            TownRoomArt.blitSprite(
              iso,
              fallback,
              mx - fallback.w ~/ 2,
              my - fallback.h,
            );
          }
          final flagCol = (animTick % 4) < 2 ? _routeGlow : _amber;
          for (var dy = 0; dy < 3; dy++) {
            final fx = TownRoomArt.clampInt(mx + 2, 0, iso.W - 1);
            final fy = TownRoomArt.clampInt(my - 10 + dy, 0, iso.H - 1);
            iso.pix[fy * iso.W + fx] = flagCol;
          }
        case NeedArea.lonely:
          final waveFrame = (animTick ~/ 4) % 2;
          final npc = _getMiniWavingNeighbor(spritePack, waveFrame);
          final nx = TownRoomArt.clampInt(x + w - 4, 1, iso.W - npc.w - 1);
          final ny = TownRoomArt.clampInt(y + h - npc.h, 1, iso.H - npc.h - 1);
          TownRoomArt.blitSprite(iso, TownRoomFx.lit(npc, light), nx, ny);
        case NeedArea.tired:
          final moon = TownRoomFx.moonGlint();
          final pulseOffset = (animTick % 6) < 3 ? 0 : -1;
          final mx = TownRoomArt.clampInt(
            x + w ~/ 2 - moon.w ~/ 2,
            1,
            iso.W - moon.w - 1,
          );
          final my = TownRoomArt.clampInt(
            y - 5 + pulseOffset,
            1,
            iso.H - moon.h - 1,
          );
          if ((animTick % 6) < 5) {
            TownRoomArt.blitSprite(iso, moon, mx, my);
          }
        case NeedArea.messyHome:
          final baseX = TownRoomArt.clampInt(x + w ~/ 2 + 5, 2, iso.W - 6);
          final baseY = TownRoomArt.clampInt(y + h - 4, 2, iso.H - 3);
          for (var m = 0; m < 4; m++) {
            final phase = (animTick + m * 3) % 8;
            final dx = (phase < 4 ? phase : 8 - phase) - 1;
            final dy = ((m * 2 + animTick ~/ 2) % 3) - 1;
            final px = TownRoomArt.clampInt(
              baseX + dx + m * 2 - 3,
              0,
              iso.W - 1,
            );
            final py = TownRoomArt.clampInt(baseY + dy - (m % 2), 0, iso.H - 1);
            iso.pix[py * iso.W + px] = (m % 2 == 0) ? _cream : _dustWarm;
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
      appearance: CreatorCatalog.defaultAdultAppearance,
      frameIndex: waveFrame,
      direction: CreatorDirection.front,
      pose: TownNpcPose.waving,
    );
    final scaled = TownSpriteScaler.scale(
      TownPixels(full.w, full.h, full.px),
      13,
      18,
    );
    final sprite = Sprite(scaled.w, scaled.h, scaled.px);
    if (_miniNpcCache.length >= 12) {
      _miniNpcCache.remove(_miniNpcCache.keys.first);
    }
    _miniNpcCache[key] = sprite;
    return sprite;
  }

  static CreatorDirection _screenDirectionAt(
    TownLayoutProjection projection,
    PpEngine iso,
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
    final p0 = iso.project(w0.x, w0.y, 0.0);
    final p1 = iso.project(w1.x, w1.y, 0.0);
    final dsx = p1.sx - p0.sx;
    final dsy = p1.sy - p0.sy;
    if (dsx.abs() < 1e-4 && dsy.abs() < 1e-4) {
      return route.directionAt(t);
    }
    if (dsx.abs() >= dsy.abs()) {
      return dsx >= 0 ? CreatorDirection.right : CreatorDirection.left;
    }
    return dsy >= 0 ? CreatorDirection.front : CreatorDirection.back;
  }

  static void _paintTraveller({
    required PpEngine iso,
    required TownLayoutProjection projection,
    required TownRoutePath route,
    required double travelProgress,
    required TownSnapshot snapshot,
    required CreatorSpritePack? spritePack,
    required TownWorldSpritePack? worldSprites,
    required TownPack? pack,
    required TownLight light,
    required int animTick,
    required bool isDark,
    String? travelVehicleOverride,
  }) {
    final bob = (animTick ~/ 2) % 2;
    final posLayout = route.sampleAt(travelProgress);
    final world = projection.layoutToWorld(posLayout);
    final proj = iso.project(world.x, world.y, 0.0);
    final cx = proj.sx.round();
    final cy = proj.sy.round();
    final dir = _screenDirectionAt(projection, iso, route, travelProgress);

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
        iso.castShadow(world.x, world.y, 0.45, 0.55);
        if (isDark) {
          _paintHeadlights(iso, cx: cx, cy: cy + 1 - bob, dir: dir);
        }
        final lit = TownRoomFx.lit(raw, light);
        _blitSpriteWithDepth(
          iso: iso,
          sprite: lit,
          left: TownRoomArt.clampInt(cx - lit.w ~/ 2, 0, iso.W - lit.w),
          top: TownRoomArt.clampInt(cy + 2 - lit.h - bob, 0, iso.H - lit.h),
          dFoot: proj.d + 0.14,
        );
        return;
      }

      // True 3D PpBuild vehicle fallback when worldSprites == null or missing.
      iso.castShadow(world.x, world.y, 0.45, 0.55);
      if (isDark) {
        _paintHeadlights(iso, cx: cx, cy: cy + 1 - bob, dir: dir);
      }
      _paint3dFallbackVehicle(
        iso: iso,
        wx: world.x,
        wy: world.y,
        dir: dir,
        isRide: route.mode == TownTravelMode.ride,
        light: light,
      );
      return;
    }

    // Walk: trailing Mamá for A1, then player walker with z-buffer depth test.
    if (snapshot.learnerLevel == CefrLevel.a1) {
      final ({double x, double y, double u, double v}) mamaWorld;
      final CreatorDirection mamaDir;
      if (travelProgress >= 0.06) {
        final mamaT = travelProgress - 0.06;
        final mamaLayout = route.sampleAt(mamaT);
        mamaWorld = projection.layoutToWorld(mamaLayout);
        mamaDir = _screenDirectionAt(projection, iso, route, mamaT);
      } else {
        final aheadLayout = route.sampleAt(
          math.min(1.0, travelProgress + 0.04),
        );
        final aheadWorld = projection.layoutToWorld(aheadLayout);
        final dx = aheadWorld.x - world.x;
        final dy = aheadWorld.y - world.y;
        final len = math.sqrt(dx * dx + dy * dy);
        final nx = len > 1e-6 ? dx / len : 1.0;
        final ny = len > 1e-6 ? dy / len : 0.0;
        final bx = world.x - nx * 0.6;
        final by = world.y - ny * 0.6;
        final buv = TownLayoutProjection.worldToUv(bx, by);
        mamaWorld = (x: bx, y: by, u: buv.u, v: buv.v);
        mamaDir = dir;
      }
      final mamaProj = iso.project(mamaWorld.x, mamaWorld.y, 0.0);
      final mamaAppearance =
          pack?.npcs['mama']?.appearance ??
          CreatorCatalog.defaultAdultAppearance;
      _paintWalkerSprite(
        iso: iso,
        wx: mamaWorld.x,
        wy: mamaWorld.y,
        proj: mamaProj,
        dir: mamaDir,
        appearance: mamaAppearance,
        spritePack: spritePack,
        light: light,
        animTick: animTick + 2,
        bob: bob,
        targetW: 17,
        targetH: 23,
      );
    }

    _paintWalkerSprite(
      iso: iso,
      wx: world.x,
      wy: world.y,
      proj: proj,
      dir: dir,
      appearance: snapshot.appearance,
      spritePack: spritePack,
      light: light,
      animTick: animTick,
      bob: bob,
      targetW: snapshot.learnerLevel == CefrLevel.a1 ? 15 : 18,
      targetH: snapshot.learnerLevel == CefrLevel.a1 ? 20 : 24,
    );
  }

  static void _paintIdleCharacters({
    required PpEngine iso,
    required TownLayout layout,
    required TownLayoutProjection projection,
    required TownSnapshot snapshot,
    required CreatorSpritePack? spritePack,
    required TownPack? pack,
    required TownLight light,
    required int animTick,
    required double windT,
  }) {
    final curBuilding = layout.buildingById(snapshot.currentBuildingId);
    final node = curBuilding != null
        ? layout.nodeById(curBuilding.nodeId)
        : null;
    if (node == null) return;

    final nw = projection.layoutToWorld((x: node.x, y: node.y));
    final sidewalkUv = (u: nw.u + 0.35, v: nw.v - 0.95);
    final sw = TownLayoutProjection.uvToWorld(sidewalkUv.u, sidewalkUv.v);
    final proj = iso.project(sw.x, sw.y, 0.0);

    if (snapshot.learnerLevel == CefrLevel.a1) {
      final mamaWorld = TownLayoutProjection.uvToWorld(
        sidewalkUv.u - 1.1,
        sidewalkUv.v - 0.15,
      );
      final mamaProj = iso.project(mamaWorld.x, mamaWorld.y, 0.0);
      final mamaAppearance =
          pack?.npcs['mama']?.appearance ??
          CreatorCatalog.defaultAdultAppearance;
      _paintWalkerSprite(
        iso: iso,
        wx: mamaWorld.x,
        wy: mamaWorld.y,
        proj: mamaProj,
        dir: CreatorDirection.front,
        appearance: mamaAppearance,
        spritePack: spritePack,
        light: light,
        animTick: 0,
        bob: 0,
        targetW: 16,
        targetH: 22,
        pose: CreatorPose.idle,
      );
    }

    _paintWalkerSprite(
      iso: iso,
      wx: sw.x,
      wy: sw.y,
      proj: proj,
      dir: CreatorDirection.front,
      appearance: snapshot.appearance,
      spritePack: spritePack,
      light: light,
      animTick: 0,
      bob: 0,
      targetW: snapshot.learnerLevel == CefrLevel.a1 ? 14 : 17,
      targetH: snapshot.learnerLevel == CefrLevel.a1 ? 19 : 23,
      pose: CreatorPose.idle,
    );

    iso.drawArrow(proj.sx, proj.sy - 21.0, windT);
  }

  static void _paintWalkerSprite({
    required PpEngine iso,
    required double wx,
    required double wy,
    required Projected proj,
    required CreatorDirection dir,
    required CharacterAppearance appearance,
    required CreatorSpritePack? spritePack,
    required TownLight light,
    required int animTick,
    required int bob,
    required int targetW,
    required int targetH,
    CreatorPose pose = CreatorPose.walk,
  }) {
    iso.castShadow(wx, wy, 0.35, 0.32);
    final frameIdx = pose == CreatorPose.walk ? (animTick ~/ 2) % 6 : 0;
    final fullPx = TownRoomArt.composeCharacter(
      spritePack: spritePack,
      appearance: appearance,
      direction: dir,
      pose: pose,
      frameIndex: frameIdx,
    );
    assert(fullPx.length == _charSpriteW * _charSpriteH);
    final scaled = TownSpriteScaler.scale(
      TownPixels(_charSpriteW, _charSpriteH, fullPx),
      targetW,
      targetH,
    );
    final walkSprite = TownRoomFx.lit(
      Sprite(scaled.w, scaled.h, scaled.px),
      light,
    );
    final cx = proj.sx.round();
    final cy = proj.sy.round();
    _blitSpriteWithDepth(
      iso: iso,
      sprite: walkSprite,
      left: TownRoomArt.clampInt(
        cx - walkSprite.w ~/ 2,
        0,
        iso.W - walkSprite.w,
      ),
      top: TownRoomArt.clampInt(
        cy + 2 - walkSprite.h - bob,
        0,
        iso.H - walkSprite.h,
      ),
      dFoot: proj.d + 0.14,
    );
  }

  static void _blitSpriteWithDepth({
    required PpEngine iso,
    required Sprite sprite,
    required int left,
    required int top,
    required double dFoot,
  }) {
    final zSlope = iso.SIN / (iso.COS * iso.S);
    for (var sy = 0; sy < sprite.h; sy++) {
      final iy = top + sy;
      if (iy < 0 || iy >= iso.H) continue;
      final entityD = dFoot + (sprite.h - sy) * zSlope;
      for (var sx = 0; sx < sprite.w; sx++) {
        final ix = left + sx;
        if (ix < 0 || ix >= iso.W) continue;
        final c = sprite.px[sy * sprite.w + sx];
        if (((c >> 24) & 0xFF) < 128) continue;
        final i = iy * iso.W + ix;
        if (entityD >= iso.zb[i]) {
          iso.zb[i] = entityD;
          iso.pix[i] = 0xFF000000 | (c & 0x00FFFFFF);
        }
      }
    }
  }

  static void _paint3dFallbackVehicle({
    required PpEngine iso,
    required double wx,
    required double wy,
    required CreatorDirection dir,
    required bool isRide,
    required TownLight light,
  }) {
    final build = PpBuild(iso);
    final horizontal =
        dir == CreatorDirection.left || dir == CreatorDirection.right;
    final rx = isRide ? 0.35 : (horizontal ? 0.72 : 0.46);
    final ry = isRide ? 0.35 : (horizontal ? 0.46 : 0.72);
    final bodyColor = isRide ? build.C.orange : build.C.teal;

    final centerProj = iso.project(wx, wy, 0.45);
    final x0 = (centerProj.sx - 24).floor().clamp(0, iso.W - 1);
    final x1 = (centerProj.sx + 24).ceil().clamp(0, iso.W - 1);
    final y0 = (centerProj.sy - 24).floor().clamp(0, iso.H - 1);
    final y1 = (centerProj.sy + 18).ceil().clamp(0, iso.H - 1);
    final bw = x1 - x0 + 1;
    final bh = y1 - y0 + 1;
    final localZb = Float32List(bw * bh);
    for (var row = 0; row < bh; row++) {
      final srcOff = (y0 + row) * iso.W + x0;
      localZb.setRange(row * bw, row * bw + bw, iso.zb, srcOff);
    }

    build.fastBlock(
      wx - rx,
      wy - ry,
      0.12,
      wx + rx,
      wy + ry,
      isRide ? 0.44 : 0.54,
      bodyColor,
    );
    if (isRide) {
      iso.sphere(wx, wy, 0.72, 0.24, build.C.peach, 'solid');
    } else {
      build.fastBlock(
        wx - rx * 0.56,
        wy - ry * 0.56,
        0.54,
        wx + rx * 0.56,
        wy + ry * 0.56,
        0.92,
        build.C.glass,
        bodyColor,
      );
    }
    iso.sphere(
      wx - rx * 0.65,
      wy + ry * 0.75,
      0.16,
      0.16,
      build.C.dark,
      'solid',
    );
    iso.sphere(
      wx + rx * 0.65,
      wy + ry * 0.75,
      0.16,
      0.16,
      build.C.dark,
      'solid',
    );

    for (var row = 0; row < bh; row++) {
      final rowOff = (y0 + row) * iso.W + x0;
      final locOff = row * bw;
      for (var col = 0; col < bw; col++) {
        final i = rowOff + col;
        if (iso.zb[i] != localZb[locOff + col]) {
          iso.pix[i] = light.apply(iso.pix[i]);
        }
      }
    }
  }

  static void _paintHeadlights(
    PpEngine iso, {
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
        if (ix < 0 || iy < 0 || ix >= iso.W || iy >= iso.H) continue;
        final i = iy * iso.W + ix;
        if (iso.ground[i] == 0 || iso.zb[i] != iso.groundZ[i]) continue;
        final fade = 1.0 - (step - 5) / 15.0;
        if (fade < iso.bayerAt(ix, iy) * 0.85) continue;
        final c = iso.pix[i];
        iso.pix[i] = iso.rgb(
          (c & 255) * (1.0 + 0.7 * fade) + 28 * fade,
          ((c >> 8) & 255) * (1.0 + 0.55 * fade) + 22 * fade,
          ((c >> 16) & 255) * (1.0 + 0.2 * fade) + 6 * fade,
        );
      }
    }
  }
}
