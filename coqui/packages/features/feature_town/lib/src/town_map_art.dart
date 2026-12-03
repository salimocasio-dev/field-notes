import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_street_router.dart';

/// Pixel-art exterior Town Map renderer using `coqui_pixel` primitives.
abstract final class TownMapArt {
  static const int _charSpriteW = 48;
  static const int _charSpriteH = 64;

  static final int _outline = hexColour('#10182A');

  // Time-block sky top/bottom & ground palettes.
  static final int _skyMorningTop = hexColour('#6BAED6');
  static final int _skyMorningBot = hexColour('#CBE8F8');
  static final int _grassMorningA = hexColour('#5DA95A');
  static final int _grassMorningB = hexColour('#519B4F');

  static final int _skyMiddayTop = hexColour('#3D94DC');
  static final int _skyMiddayBot = hexColour('#9AD4F8');
  static final int _grassMiddayA = hexColour('#67B95D');
  static final int _grassMiddayB = hexColour('#59AA51');

  static final int _skyAfternoonTop = hexColour('#B88B4A');
  static final int _skyAfternoonBot = hexColour('#F3C184');
  static final int _grassAfternoonA = hexColour('#6E9D48');
  static final int _grassAfternoonB = hexColour('#5F8D3D');

  static final int _skyEveningTop = hexColour('#332C5C');
  static final int _skyEveningBot = hexColour('#9E6B94');
  static final int _grassEveningA = hexColour('#3A654A');
  static final int _grassEveningB = hexColour('#31563F');

  static final int _skyNightTop = hexColour('#111830');
  static final int _skyNightBot = hexColour('#23325A');
  static final int _grassNightA = hexColour('#1D3633');
  static final int _grassNightB = hexColour('#172C2A');

  // Street & lamp colours.
  static final int _curbDay = hexColour('#2C3647');
  static final int _roadDay = hexColour('#556072');
  static final int _stripeDay = hexColour('#E3D7BD');
  static final int _curbNight = hexColour('#1A2230');
  static final int _roadNight = hexColour('#364052');
  static final int _stripeNight = hexColour('#8F8776');
  static final int _routeGlow = hexColour('#FFD166');
  static final int _routeEdge = hexColour('#56B4E9');

  // Building palettes.
  static final int _wallWarm = hexColour('#EFE2CC');
  static final int _wallWarmShade = hexColour('#D7C5AA');
  static final int _wallShop = hexColour('#E6ECE2');
  static final int _wallShopShade = hexColour('#C8D4C2');
  static final int _wallLocked = hexColour('#7E848E');
  static final int _wallLockedShade = hexColour('#636973');
  static final int _roofHome = hexColour('#C48A47');
  static final int _roofHomeLight = hexColour('#DCA864');
  static final int _roofShop = hexColour('#3B8B88');
  static final int _roofShopStripe = hexColour('#F0B84C');
  static final int _roofPlaza = hexColour('#5A8C5E');
  static final int _roofGeneric = hexColour('#4C729E');
  static final int _roofLocked = hexColour('#3A4150');
  static final int _shutterWood = hexColour('#4E3624');
  static final int _shutterSlat = hexColour('#382518');
  static final int _windowDay = hexColour('#7DC4E6');
  static final int _windowLit = hexColour('#FFD166');
  static final int _sunCore = hexColour('#FFE27A');
  static final int _sunHalo = hexColour('#F2A640');
  static final int _moonCream = hexColour('#F6EED9');
  static final int _starWhite = hexColour('#FFF8E7');
  static final int _cloudWhite = hexColour('#F4F8FB');
  static final int _treeDark = hexColour('#2E6636');
  static final int _treeMid = hexColour('#428749');
  static final int _fountainStone = hexColour('#AEB9C4');
  static final int _fountainWater = hexColour('#56B4E9');
  static final int _steamWhite = hexColour('#F5F2EA');
  static final int _amber = hexColour('#E69F00');
  static final int _cream = hexColour('#F7F1E3');
  static final int _skin = hexColour('#C98F6B');

  static int _accentColourFor(String id) => switch (id) {
    'accent_navy' => hexColour('#2C3C60'),
    'accent_charcoal' => hexColour('#404452'),
    'accent_khaki' => hexColour('#B0986E'),
    'accent_plum' => hexColour('#743C66'),
    'accent_olive' => hexColour('#5C6C44'),
    _ => hexColour('#2C3C60'),
  };

  /// Renders a coherent Town Map frame for [layout] and [snapshot] into
  /// [display] and returns building hit rectangles in picture coordinates.
  static Map<String, TownPicRect> renderTownFrame({
    required PpEngine engine,
    required Uint32List display,
    required TownLayout layout,
    required TownSnapshot snapshot,
    required int animTick,
    CreatorSpritePack? spritePack,
    TownRoutePath? activeRoute,
    double travelProgress = 0.0,
    TownPack? pack,
  }) {
    final w = engine.W;
    final h = engine.H;
    final projection = TownLayoutProjection.fromLayout(
      layout,
      canvasW: w,
      canvasH: h,
    );
    final block = snapshot.timeBlock;
    final isDark =
        block == TownTimeBlock.evening || block == TownTimeBlock.night;

    // 1. Sky + horizon + ground per time block.
    _paintSkyAndGround(
      engine: engine,
      skyH: projection.skyHeight,
      block: block,
      animTick: animTick,
    );

    // 2. Streets + intersections.
    _paintStreets(
      engine: engine,
      layout: layout,
      projection: projection,
      isDark: isDark,
      activeRoute: activeRoute,
    );

    // 3. Street lamps at intersections.
    _paintStreetLamps(
      engine: engine,
      layout: layout,
      projection: projection,
      isDark: isDark,
      animTick: animTick,
    );

    // 4. Buildings (open vs locked) + live 14fps need animations on open ones.
    final unlocked = snapshot.unlockedBuildingIds;
    final hitRects = <String, TownPicRect>{};
    final buildings = [...layout.buildings]
      ..sort((a, b) {
        final ra = projection.buildingRect(a, layout);
        final rb = projection.buildingRect(b, layout);
        return (ra.y + ra.h).compareTo(rb.y + rb.h);
      });

    for (final b in buildings) {
      final rect = projection.buildingRect(b, layout);
      hitRects[b.id] = rect;
      final isOpen = unlocked.isEmpty
          ? b.id == snapshot.currentBuildingId
          : unlocked.contains(b.id);
      final isCurrent =
          activeRoute == null && b.id == snapshot.currentBuildingId;
      _paintBuilding(
        engine: engine,
        building: b,
        rect: rect,
        isOpen: isOpen,
        isDark: isDark,
        isCurrent: isCurrent,
        animTick: animTick,
        pack: pack,
      );
      if (isOpen) {
        final needs = snapshot.buildingNeeds[b.id];
        if (needs != null && needs.isNotEmpty) {
          _paintBuildingNeedCues(
            engine: engine,
            rect: rect,
            needs: needs,
            animTick: animTick,
          );
        }
      }
    }

    // 5. Travel vehicle / rider / walker along the street polyline.
    if (activeRoute != null && activeRoute.waypoints.isNotEmpty) {
      final layoutPos = activeRoute.sampleAt(travelProgress);
      final canvasPos = projection.layoutToCanvas(layoutPos);
      final dir = activeRoute.directionAt(travelProgress);
      _paintTraveller(
        engine: engine,
        pos: canvasPos,
        dir: dir,
        mode: activeRoute.mode,
        appearance: snapshot.appearance,
        spritePack: spritePack,
        animTick: animTick,
        isDark: isDark,
      );
    }

    final count = math.min(display.length, engine.pix.length);
    display.setRange(0, count, engine.pix, 0);
    return hitRects;
  }

  static void _paintSkyAndGround({
    required PpEngine engine,
    required int skyH,
    required TownTimeBlock block,
    required int animTick,
  }) {
    final w = engine.W;
    final h = engine.H;
    final (skyTop, skyBot, grassA, grassB) = switch (block) {
      TownTimeBlock.morning => (
        _skyMorningTop,
        _skyMorningBot,
        _grassMorningA,
        _grassMorningB,
      ),
      TownTimeBlock.midday => (
        _skyMiddayTop,
        _skyMiddayBot,
        _grassMiddayA,
        _grassMiddayB,
      ),
      TownTimeBlock.afternoon => (
        _skyAfternoonTop,
        _skyAfternoonBot,
        _grassAfternoonA,
        _grassAfternoonB,
      ),
      TownTimeBlock.evening => (
        _skyEveningTop,
        _skyEveningBot,
        _grassEveningA,
        _grassEveningB,
      ),
      TownTimeBlock.night => (
        _skyNightTop,
        _skyNightBot,
        _grassNightA,
        _grassNightB,
      ),
    };

    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if (y < skyH) {
          final grad =
              (y / math.max(1, skyH)) + (engine.bayerAt(x, y) - 0.5) * 0.35;
          engine.pix[row + x] = grad > 0.52 ? skyBot : skyTop;
        } else {
          final patch = (((x ~/ 8) + (y ~/ 8)) & 1) == 0;
          final dither = engine.bayerAt(x, y) > 0.65;
          engine.pix[row + x] = (patch ^ dither) ? grassA : grassB;
        }
      }
    }

    // Horizon ridge & distant shrubs.
    for (var x = 0; x < w; x++) {
      final wave = ((math.sin(x * 0.14) + 1) * 2).round();
      final treeTop = math.max(0, skyH - 4 - wave);
      for (var y = treeTop; y < skyH; y++) {
        engine.pix[y * w + x] = (y == treeTop) ? _treeDark : _treeMid;
      }
    }

    if (block == TownTimeBlock.night) {
      // Twinkling stars + crescent moon.
      final phase = (animTick ~/ 4) % 3;
      for (var i = 0; i < 16; i++) {
        final maxX = math.max(8, w - 8);
        final maxY = math.max(8, skyH - 12);
        final sx = (i * 37 + 11) % maxX;
        final sy = 4 + (i * 19 + 5) % maxY;
        if ((i + phase) % 3 != 0) {
          _fillRect(engine, sx, sy, 1, 1, _starWhite);
        }
      }
      final moonX = w - 28;
      const moonY = 16;
      for (var dy = -6; dy <= 6; dy++) {
        for (var dx = -6; dx <= 6; dx++) {
          if (dx * dx + dy * dy <= 36 &&
              (dx - 3) * (dx - 3) + (dy + 2) * (dy + 2) > 22) {
            final px = moonX + dx;
            final py = moonY + dy;
            if (px >= 0 && px < w && py >= 0 && py < skyH) {
              engine.pix[py * w + px] = _moonCream;
            }
          }
        }
      }
    } else if (block == TownTimeBlock.evening) {
      // Sunset orb near horizon.
      final sunX = (w * 0.78).round();
      final sunY = math.max(10, skyH - 12);
      _paintDisc(engine, sunX, sunY, 9, _sunHalo);
      _paintDisc(engine, sunX, sunY, 6, _sunCore);
    } else {
      // Daytime sun + drifting clouds.
      final sunX = switch (block) {
        TownTimeBlock.morning => (w * 0.22).round(),
        TownTimeBlock.midday => (w * 0.50).round(),
        _ => (w * 0.76).round(),
      };
      final sunY = switch (block) {
        TownTimeBlock.morning => 18,
        TownTimeBlock.midday => 13,
        _ => 20,
      };
      _paintDisc(engine, sunX, sunY, 8, _sunHalo);
      _paintDisc(engine, sunX, sunY, 5, _sunCore);
      final drift = (animTick ~/ 6) % w;
      _paintCloud(engine, (24 + drift) % w, 12);
      _paintCloud(engine, (128 + drift) % w, 16);
    }
  }

  static void _paintCloud(PpEngine engine, int x, int y) {
    _paintDisc(engine, x, y, 5, _cloudWhite);
    _paintDisc(engine, x + 6, y - 2, 6, _cloudWhite);
    _paintDisc(engine, x + 13, y, 5, _cloudWhite);
  }

  static void _paintDisc(PpEngine engine, int cx, int cy, int r, int color) {
    final r2 = r * r;
    for (var dy = -r; dy <= r; dy++) {
      final py = cy + dy;
      if (py < 0 || py >= engine.H) continue;
      for (var dx = -r; dx <= r; dx++) {
        final px = cx + dx;
        if (px < 0 || px >= engine.W) continue;
        if (dx * dx + dy * dy <= r2) {
          engine.pix[py * engine.W + px] = color;
        }
      }
    }
  }

  static void _paintStreets({
    required PpEngine engine,
    required TownLayout layout,
    required TownLayoutProjection projection,
    required bool isDark,
    TownRoutePath? activeRoute,
  }) {
    final curb = isDark ? _curbNight : _curbDay;
    final road = isDark ? _roadNight : _roadDay;
    final stripe = isDark ? _stripeNight : _stripeDay;

    // 1. Curb pass.
    for (final street in layout.streets) {
      final pts = _projectedStreetPoints(street, layout, projection);
      for (var i = 0; i < pts.length - 1; i++) {
        _paintThickSegment(engine, pts[i], pts[i + 1], 7, curb);
      }
    }
    for (final node in layout.nodes) {
      final pt = projection.layoutToCanvas((x: node.x, y: node.y));
      _paintDisc(engine, pt.x.round(), pt.y.round(), 8, curb);
    }

    // 2. Asphalt pass.
    for (final street in layout.streets) {
      final pts = _projectedStreetPoints(street, layout, projection);
      for (var i = 0; i < pts.length - 1; i++) {
        _paintThickSegment(engine, pts[i], pts[i + 1], 5, road);
      }
    }
    for (final node in layout.nodes) {
      final pt = projection.layoutToCanvas((x: node.x, y: node.y));
      _paintDisc(engine, pt.x.round(), pt.y.round(), 6, road);
    }

    // 3. Dashed center lines.
    for (final street in layout.streets) {
      final pts = _projectedStreetPoints(street, layout, projection);
      for (var i = 0; i < pts.length - 1; i++) {
        _paintDashedSegment(engine, pts[i], pts[i + 1], stripe);
      }
    }

    // 4. Active travel route highlight.
    if (activeRoute != null && activeRoute.waypoints.length >= 2) {
      final routePts = [
        for (final wp in activeRoute.waypoints) projection.layoutToCanvas(wp),
      ];
      for (var i = 0; i < routePts.length - 1; i++) {
        _paintThickSegment(engine, routePts[i], routePts[i + 1], 2, _routeEdge);
        _paintDashedSegment(engine, routePts[i], routePts[i + 1], _routeGlow);
      }
    }
  }

  static List<TownPoint> _projectedStreetPoints(
    TownStreet street,
    TownLayout layout,
    TownLayoutProjection projection,
  ) {
    final pts = <TownPoint>[];
    final from = layout.nodeById(street.fromNodeId);
    if (from != null) {
      pts.add(projection.layoutToCanvas((x: from.x, y: from.y)));
    }
    for (final wp in street.waypoints) {
      pts.add(projection.layoutToCanvas(wp));
    }
    final to = layout.nodeById(street.toNodeId);
    if (to != null) {
      pts.add(projection.layoutToCanvas((x: to.x, y: to.y)));
    }
    return pts;
  }

  static void _paintThickSegment(
    PpEngine engine,
    TownPoint a,
    TownPoint b,
    int radius,
    int color,
  ) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final steps = math.max(1, math.sqrt(dx * dx + dy * dy).ceil());
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      _paintDisc(
        engine,
        (a.x + dx * t).round(),
        (a.y + dy * t).round(),
        radius,
        color,
      );
    }
  }

  static void _paintDashedSegment(
    PpEngine engine,
    TownPoint a,
    TownPoint b,
    int color,
  ) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final steps = math.max(1, math.sqrt(dx * dx + dy * dy).ceil());
    for (var i = 2; i <= steps - 2; i++) {
      if ((i ~/ 4) % 2 == 0) {
        final t = i / steps;
        final px = (a.x + dx * t).round();
        final py = (a.y + dy * t).round();
        if (px >= 0 && px < engine.W && py >= 0 && py < engine.H) {
          engine.pix[py * engine.W + px] = color;
        }
      }
    }
  }

  static void _paintStreetLamps({
    required PpEngine engine,
    required TownLayout layout,
    required TownLayoutProjection projection,
    required bool isDark,
    required int animTick,
  }) {
    for (final node in layout.nodes) {
      final pt = projection.layoutToCanvas((x: node.x, y: node.y));
      final lx = TownRoomArt.clampInt(pt.x.round() + 10, 4, engine.W - 6);
      final ly = TownRoomArt.clampInt(
        pt.y.round() + 2,
        projection.skyHeight + 4,
        engine.H - 4,
      );
      _fillRect(engine, lx, ly - 8, 2, 8, _curbDay);
      if (isDark) {
        final haloR = (animTick % 6 < 3) ? 4 : 3;
        _paintDisc(engine, lx + 1, ly - 9, haloR, _amber);
        _fillRect(engine, lx, ly - 10, 2, 2, _windowLit);
      } else {
        _fillRect(engine, lx, ly - 10, 2, 2, _cream);
      }
    }
  }

  static void _paintBuilding({
    required PpEngine engine,
    required TownBuilding building,
    required TownPicRect rect,
    required bool isOpen,
    required bool isDark,
    required bool isCurrent,
    required int animTick,
    TownPack? pack,
  }) {
    final x = rect.x.round();
    final y = rect.y.round();
    final w = math.max(12, rect.w.round());
    final h = math.max(12, rect.h.round());

    final bool isHome;
    final bool isPlaza;
    final bool isShop;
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
        final archetype = TownRoomArt.classifyArchetype(
          layout: roomLayout,
          isHomeBuilding: homeByCache,
          building: building,
        );
        isHome = archetype == TownRoomArchetype.home;
        isPlaza = archetype == TownRoomArchetype.plaza;
        isShop = archetype == TownRoomArchetype.shop;
      } else {
        isHome = homeByCache || building.primaryArea == NeedArea.tired;
        isPlaza = !isHome && building.primaryArea == NeedArea.lonely;
        isShop = !isHome && !isPlaza && building.primaryArea == NeedArea.hungry;
      }
    } else {
      isHome = building.primaryArea == NeedArea.tired || building.id == 'home';
      isPlaza = !isHome && building.primaryArea == NeedArea.lonely;
      isShop = !isHome && !isPlaza && building.primaryArea == NeedArea.hungry;
    }

    final b = Buf(w, h);

    if (!isOpen) {
      // Locked building: muted plaster, dark roof, shuttered windows, locked door.
      final wallH = math.max(1, h - 12);
      final shutterW = math.min(7, math.max(2, (w - 14) ~/ 2));
      b.rect(3, 2, math.max(1, w - 6), 8, _roofLocked);
      b.rect(1, 7, math.max(1, w - 2), 4, _roofLocked);
      b.rect(3, 11, math.max(1, w - 6), wallH, _wallLocked);
      b.rect(
        math.max(3, w - 9),
        11,
        math.min(6, math.max(1, w - 6)),
        wallH,
        _wallLockedShade,
      );
      // Closed wooden shutters.
      b.rect(6, 14, shutterW, 7, _shutterWood);
      b.rect(6, 17, shutterW, 1, _shutterSlat);
      b.rect(math.max(6, w - 6 - shutterW), 14, shutterW, 7, _shutterWood);
      b.rect(math.max(6, w - 6 - shutterW), 17, shutterW, 1, _shutterSlat);
      // Locked door.
      b.rect(
        math.max(3, w ~/ 2 - 4),
        math.max(11, h - 11),
        math.min(8, math.max(2, w - 6)),
        math.min(10, math.max(1, h - 12)),
        _shutterWood,
      );
      b.rect(math.max(3, w ~/ 2 + 1), math.max(11, h - 7), 2, 2, _amber);
    } else if (isPlaza) {
      // Open-air plaza with trees, cobblestone base, gazebo & fountain.
      final gazeboW = math.min(16, math.max(4, w - 8));
      final postH = math.min(8, math.max(1, h - 11));
      b.rect(
        2,
        math.max(1, h - 12),
        math.max(1, w - 4),
        math.min(11, math.max(1, h - 2)),
        _fountainStone,
      );
      b.ell(7, 14, 5, 6, [_treeDark, _treeMid]);
      b.ell(math.max(7, w - 7), 14, 5, 6, [_treeDark, _treeMid]);
      b.rect(math.max(2, w ~/ 2 - gazeboW ~/ 2), 3, gazeboW, 6, _roofPlaza);
      b.rect(math.max(2, w ~/ 2 - 6), 9, 2, postH, _cream);
      b.rect(math.min(w - 4, w ~/ 2 + 4), 9, 2, postH, _cream);
      b.ell(w ~/ 2, math.max(6, h - 7), math.min(6, math.max(2, w ~/ 4)), 4, [
        _fountainStone,
        _fountainWater,
      ]);
      if ((animTick % 4) < 2) {
        b.px(w ~/ 2, math.max(1, h - 10), _cream);
      }
    } else if (isHome) {
      // Home / family house: pitched roof, warm walls, open door, lit window.
      for (var ry = 0; ry < 9; ry++) {
        final inset = (8 - ry) ~/ 2 + 1;
        b.rect(
          inset,
          2 + ry,
          math.max(1, w - inset * 2),
          1,
          ry < 4 ? _roofHomeLight : _roofHome,
        );
      }
      final wallH = math.max(1, h - 12);
      final winW = math.min(6, math.max(2, (w - 16) ~/ 2));
      b.rect(3, 11, math.max(1, w - 6), wallH, _wallWarm);
      b.rect(
        math.max(3, w - 8),
        11,
        math.min(5, math.max(1, w - 6)),
        wallH,
        _wallWarmShade,
      );
      final winColor = isDark ? _windowLit : _windowDay;
      b.rect(6, 14, winW, 6, winColor);
      b.rect(math.max(6, w - 6 - winW), 14, winW, 6, winColor);
      b.rect(
        math.max(3, w ~/ 2 - 4),
        math.max(11, h - 10),
        math.min(8, math.max(2, w - 6)),
        math.min(9, math.max(1, h - 11)),
        _roofHome,
      );
    } else if (isShop) {
      // Shop / colmado: awning stripes, storefront window, doorway.
      final wallH = math.max(1, h - 11);
      b.rect(2, 3, math.max(1, w - 4), 7, _roofShop);
      b.rect(3, 10, math.max(1, w - 6), wallH, _wallShop);
      b.rect(
        math.max(3, w - 8),
        10,
        math.min(5, math.max(1, w - 6)),
        wallH,
        _wallShopShade,
      );
      for (var sx = 2; sx < w - 4; sx += 4) {
        b.rect(
          sx,
          9,
          math.min(2, math.max(1, w - 2 - sx)),
          4,
          (sx ~/ 4) % 2 == 0 ? _roofShopStripe : _cream,
        );
      }
      final winColor = isDark ? _windowLit : _windowDay;
      b.rect(
        6,
        15,
        math.min(10, math.max(2, w - 18)),
        math.min(7, math.max(1, h - 16)),
        winColor,
      );
      b.rect(
        math.max(4, w - 13),
        math.max(10, h - 12),
        math.min(7, math.max(2, w - 8)),
        math.min(11, math.max(1, h - 11)),
        _shutterWood,
      );
    } else {
      // Generic open town building.
      final wallH = math.max(1, h - 12);
      final winW = math.min(6, math.max(2, (w - 16) ~/ 2));
      b.rect(2, 3, math.max(1, w - 4), 8, _roofGeneric);
      b.rect(3, 11, math.max(1, w - 6), wallH, _wallShop);
      final winColor = isDark ? _windowLit : _windowDay;
      b.rect(6, 14, winW, 6, winColor);
      b.rect(math.max(6, w - 6 - winW), 14, winW, 6, winColor);
      b.rect(
        math.max(3, w ~/ 2 - 4),
        math.max(11, h - 10),
        math.min(8, math.max(2, w - 6)),
        math.min(9, math.max(1, h - 11)),
        _shutterWood,
      );
    }

    final sprite = b.outline(_outline).done();
    TownRoomArt.blitSprite(engine, sprite, x, y);

    if (isCurrent) {
      final ring = TownRoomArt.buildHighlightBracketSprite(
        w + 4,
        h + 4,
        color: (animTick % 4) < 2 ? _routeGlow : _routeEdge,
      );
      TownRoomArt.blitSprite(
        engine,
        ring,
        TownRoomArt.clampInt(x - 2, 0, engine.W - ring.w),
        TownRoomArt.clampInt(y - 2, 0, engine.H - ring.h),
      );
    }
  }

  static void _paintBuildingNeedCues({
    required PpEngine engine,
    required TownPicRect rect,
    required Set<NeedArea> needs,
    required int animTick,
  }) {
    final x = rect.x.round();
    final y = rect.y.round();
    final w = rect.w.round();
    final h = rect.h.round();

    for (final area in NeedArea.values) {
      if (!needs.contains(area)) continue;
      switch (area) {
        case NeedArea.hungry:
          // Rising steam wisps above roof.
          final rise = animTick % 6;
          final sx1 = TownRoomArt.clampInt(x + 10, 1, engine.W - 4);
          final sx2 = TownRoomArt.clampInt(x + 18, 1, engine.W - 4);
          final sy = TownRoomArt.clampInt(y - 2 - rise, 1, engine.H - 4);
          _fillRect(engine, sx1, sy, 2, 3, _steamWhite);
          _fillRect(engine, sx2, math.max(1, sy - 2), 2, 3, _cream);
        case NeedArea.lonely:
          // Waving neighbour beside building.
          final nx = TownRoomArt.clampInt(x + w + 2, 2, engine.W - 9);
          final ny = TownRoomArt.clampInt(y + h - 12, 6, engine.H - 12);
          final waveUp = (animTick ~/ 3) % 2 == 0;
          _fillRect(engine, nx + 2, ny, 3, 3, _skin);
          _fillRect(engine, nx + 1, ny + 3, 5, 5, _roofShopStripe);
          _fillRect(engine, nx + 6, waveUp ? ny + 1 : ny + 4, 2, 2, _skin);
        case NeedArea.bills:
          // Street-side mailbox with raised animated amber flag.
          final mx = TownRoomArt.clampInt(x - 7, 1, engine.W - 7);
          final my = TownRoomArt.clampInt(y + h - 9, 4, engine.H - 9);
          _fillRect(engine, mx, my + 2, 5, 4, _curbDay);
          _fillRect(engine, mx + 2, my + 6, 1, 3, _shutterWood);
          final flagColor = (animTick % 4) < 2 ? TownRoomArt.amberSoft : _amber;
          _fillRect(engine, mx + 4, my - 2, 2, 4, flagColor);
        case NeedArea.tired:
          // Pulsing rest shimmer over the roof.
          final shimmer = (animTick % 4) < 2 ? _routeGlow : _routeEdge;
          _fillRect(
            engine,
            TownRoomArt.clampInt(x + w ~/ 2 - 2, 1, engine.W - 4),
            TownRoomArt.clampInt(y - 3, 1, engine.H - 3),
            3,
            2,
            shimmer,
          );
        case NeedArea.messyHome:
          // Fluttering dust puffs near doorway.
          final dx = (animTick % 4 < 2) ? 0 : 2;
          _fillRect(
            engine,
            TownRoomArt.clampInt(x + w ~/ 2 + 4 + dx, 1, engine.W - 4),
            TownRoomArt.clampInt(y + h - 4, 1, engine.H - 4),
            3,
            2,
            _cream,
          );
      }
    }
  }

  static void _paintTraveller({
    required PpEngine engine,
    required TownPoint pos,
    required CreatorDirection dir,
    required TownTravelMode mode,
    required CharacterAppearance appearance,
    required CreatorSpritePack? spritePack,
    required int animTick,
    required bool isDark,
  }) {
    final accent = _accentColourFor(appearance.accentColorId);
    final bob = (animTick ~/ 2) % 2;
    final cx = pos.x.round();
    final cy = pos.y.round();

    if (mode == TownTravelMode.drive) {
      final b = Buf(22, 16);
      // Ground shadow.
      b.rect(3, 13, 16, 2, _outline);
      final horizontal =
          dir == CreatorDirection.left || dir == CreatorDirection.right;
      if (horizontal) {
        b.rect(2, 6 - bob, 18, 6, accent);
        b.rect(5, 3 - bob, 11, 4, _cream);
        b.rect(7, 4 - bob, 7, 3, _windowDay);
        // Player head visible inside car window.
        b.rect(9, 4 - bob, 3, 2, _skin);
        // Wheels.
        b.rect(4, 11, 4, 3, _outline);
        b.rect(14, 11, 4, 3, _outline);
        if (isDark) {
          final lampX = dir == CreatorDirection.right ? 20 : 0;
          b.rect(lampX, 8 - bob, 2, 2, _windowLit);
        }
      } else {
        b.rect(5, 2 - bob, 12, 11, accent);
        b.rect(6, 4 - bob, 10, 4, _windowDay);
        b.rect(9, 4 - bob, 4, 3, _skin);
        b.rect(4, 11, 3, 3, _outline);
        b.rect(15, 11, 3, 3, _outline);
        if (isDark) {
          b.rect(6, dir == CreatorDirection.front ? 12 : 1, 2, 2, _windowLit);
          b.rect(14, dir == CreatorDirection.front ? 12 : 1, 2, 2, _windowLit);
        }
      }
      final car = b.outline(_outline).done();
      TownRoomArt.blitSprite(
        engine,
        car,
        TownRoomArt.clampInt(cx - 11, 0, engine.W - car.w),
        TownRoomArt.clampInt(cy - 12, 0, engine.H - car.h),
      );
      return;
    }

    if (mode == TownTravelMode.ride) {
      final b = Buf(16, 16);
      b.rect(3, 10 - bob, 3, 4, _outline);
      b.rect(10, 10 - bob, 3, 4, _outline);
      b.rect(4, 8 - bob, 8, 3, accent);
      b.rect(6, 3 - bob, 4, 5, accent);
      b.rect(6, 1 - bob, 4, 3, _skin);
      final bike = b.outline(_outline).done();
      TownRoomArt.blitSprite(
        engine,
        bike,
        TownRoomArt.clampInt(cx - 8, 0, engine.W - bike.w),
        TownRoomArt.clampInt(cy - 14, 0, engine.H - bike.h),
      );
      return;
    }

    // Walk: 2x downsampled 48x64 composited player sprite -> 24x32.
    final fullPx = TownRoomArt.composeCharacter(
      spritePack: spritePack,
      appearance: appearance,
      direction: dir,
      pose: CreatorPose.walk,
      frameIndex: (animTick ~/ 2) % 6,
    );
    assert(fullPx.length == _charSpriteW * _charSpriteH);
    const sw = _charSpriteW ~/ 2;
    const sh = _charSpriteH ~/ 2;
    final mini = Uint32List(sw * sh);
    for (var py = 0; py < sh; py++) {
      for (var px = 0; px < sw; px++) {
        final srcIdx = (py * 2) * _charSpriteW + (px * 2);
        if (srcIdx < fullPx.length) {
          mini[py * sw + px] = fullPx[srcIdx];
        }
      }
    }
    final walkSprite = Sprite(sw, sh, mini);
    TownRoomArt.blitSprite(
      engine,
      walkSprite,
      TownRoomArt.clampInt(cx - sw ~/ 2, 0, engine.W - sw),
      TownRoomArt.clampInt(cy - sh + 4, 0, engine.H - sh),
    );
  }
}

/// Fills a clamped rectangle in [engine.pix] (the map's own helper until its story replaces it).
void _fillRect(PpEngine engine, int x, int y, int w, int h, int color) {
  final x0 = math.max(0, x);
  final y0 = math.max(0, y);
  final x1 = math.min(engine.W, x + w);
  final y1 = math.min(engine.H, y + h);
  for (var py = y0; py < y1; py++) {
    final row = py * engine.W;
    for (var px = x0; px < x1; px++) {
      engine.pix[row + px] = color;
    }
  }
}
