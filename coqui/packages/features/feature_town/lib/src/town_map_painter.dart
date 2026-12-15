import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/town_map_art.dart';
import 'package:feature_town/src/town_map_bake.dart';
import 'package:feature_town/src/town_map_buildings_painter.dart';
import 'package:feature_town/src/town_map_iso_primitives.dart';
import 'package:feature_town/src/town_map_terrain_painter.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:material_ui/material_ui.dart';

/// Direct GPU Flutter [Canvas] stage view for the Town Map.
///
/// Owns a bounded LRU [Town3dGpuImageCache] for world/character sprites and
/// repaints smoothly at 60 fps on [repaint] notifications without widget
/// rebuilds.
class TownMapCanvasView extends StatefulWidget {
  const TownMapCanvasView({
    super.key,
    required this.frameState,
    required this.width,
    required this.height,
    required this.logicalWidth,
    required this.logicalHeight,
    required this.repaint,
    required this.semanticLabel,
    this.onTapLogical,
  });

  final TownMapFrameState? Function() frameState;
  final double width;
  final double height;
  final double logicalWidth;
  final double logicalHeight;
  final Listenable repaint;
  final String semanticLabel;
  final void Function(double lx, double ly)? onTapLogical;

  @override
  State<TownMapCanvasView> createState() => _TownMapCanvasViewState();
}

class _TownMapCanvasViewState extends State<TownMapCanvasView> {
  final Town3dGpuImageCache _imageCache = Town3dGpuImageCache();
  late Listenable _mergedRepaint = Listenable.merge([
    widget.repaint,
    _imageCache,
  ]);
  int? _downPointer;
  Offset? _downPos;
  bool _tapHandled = false;

  @override
  void didUpdateWidget(covariant TownMapCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repaint, widget.repaint)) {
      _mergedRepaint = Listenable.merge([widget.repaint, _imageCache]);
    }
  }

  @override
  void dispose() {
    _imageCache.dispose();
    super.dispose();
  }

  void _dispatchLogicalTap(Offset localPosition) {
    final cb = widget.onTapLogical;
    if (cb == null || widget.width <= 0 || widget.height <= 0) return;
    final lx = (localPosition.dx / widget.width) * widget.logicalWidth;
    final ly = (localPosition.dy / widget.height) * widget.logicalHeight;
    cb(lx, ly);
  }

  void _handleTapUp(TapUpDetails details) {
    _tapHandled = true;
    _downPointer = null;
    _downPos = null;
    _dispatchLogicalTap(details.localPosition);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      image: true,
      label: widget.semanticLabel,
      hitTestBehavior: ui.SemanticsHitTestBehavior.transparent,
      child: RepaintBoundary(
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            _downPointer = event.pointer;
            _downPos = event.localPosition;
            _tapHandled = false;
          },
          onPointerMove: (event) {
            if (event.pointer != _downPointer || _downPos == null) return;
            if ((event.localPosition - _downPos!).distance > 12.0) {
              _downPos = null;
            }
          },
          onPointerUp: (event) {
            final down = _downPos;
            final same = event.pointer == _downPointer;
            _downPointer = null;
            _downPos = null;
            if (!_tapHandled &&
                same &&
                down != null &&
                (event.localPosition - down).distance <= 12.0) {
              _dispatchLogicalTap(event.localPosition);
            }
          },
          onPointerCancel: (_) {
            _downPointer = null;
            _downPos = null;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _handleTapUp,
            child: SizedBox(
              width: widget.width,
              height: widget.height,
              child: CustomPaint(
                isComplex: true,
                willChange: true,
                painter: TownMapCanvasPainter(
                  frameState: widget.frameState,
                  imageCache: _imageCache,
                  repaint: _mergedRepaint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Direct GPU Flutter [CustomPainter] for the Town Map.
final class TownMapCanvasPainter extends CustomPainter {
  TownMapCanvasPainter({
    required this.frameState,
    required this.imageCache,
    super.repaint,
  });

  static const int _maxCharCache = 48;

  static final LinkedHashMap<String, Uint32List> _charCpuCache =
      LinkedHashMap<String, Uint32List>();
  static final LinkedHashMap<String, ({int w, int h, Uint32List px})>
  _npcCpuCache = LinkedHashMap<String, ({int w, int h, Uint32List px})>();

  final TownMapFrameState? Function() frameState;
  final Town3dGpuImageCache imageCache;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final frame = frameState();
    if (frame == null) return;

    final baked = frame.baked;
    final proj = baked.projection;
    final logicalW = math.max(1.0, proj.canvasW.toDouble());
    final logicalH = math.max(1.0, proj.canvasH.toDouble());
    final t = frame.reduceMotion ? 0.0 : frame.animSeconds;
    final light = TownMapLightTransform(baked.light);
    final isDark =
        baked.block == TownTimeBlock.evening ||
        baked.block == TownTimeBlock.night;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / logicalW, size.height / logicalH);

    TownMapTerrainPainter.paintSkyAndHorizon(
      canvas,
      baked,
      light,
      logicalW,
      t,
      isRtl: frame.isRtl,
      minTopY: frame.minSunTopY,
    );
    if (baked.hasOcean) {
      TownMapTerrainPainter.paintOcean(
        canvas,
        baked,
        light,
        logicalW,
        logicalH,
        t,
      );
    }
    TownMapTerrainPainter.paintIslandTerrain(
      canvas,
      baked,
      light,
      logicalW,
      logicalH,
      t,
    );
    TownMapTerrainPainter.paintStreets(canvas, baked, light);
    TownMapTerrainPainter.paintShadowsAndPools(canvas, frame, light, isDark, t);
    _paintDepthSortedEntities(canvas, frame, light, isDark, t);
    _paintBuildingNeedCues(canvas, frame, light, t);

    canvas.restore();
  }

  void _paintDepthSortedEntities(
    Canvas canvas,
    TownMapFrameState frame,
    TownMapLightTransform light,
    bool isDark,
    double t,
  ) {
    final baked = frame.baked;
    final proj = baked.projection;
    final items = <({double v, int order, VoidCallback draw})>[];

    for (final spec in baked.buildings) {
      items.add((
        v: spec.lot.v,
        order: 0,
        draw: () => TownMapBuildingsPainter.drawBuilding(
          canvas,
          spec: spec,
          proj: proj,
          light: light,
          isDark: isDark,
          animSeconds: t,
          reduceMotion: frame.reduceMotion,
        ),
      ));
    }

    for (final f in baked.foliage) {
      items.add((
        v: f.v,
        order: 1,
        draw: () {
          switch (f.kind) {
            case TownMapFoliageKind.palm:
              TownMapIsoPrimitives.drawPalm(
                canvas,
                proj,
                light,
                x: f.x,
                y: f.y,
                height: f.size,
                lean: 0.4,
                seed: f.seed,
                animSeconds: t,
              );
            case TownMapFoliageKind.tree:
              TownMapIsoPrimitives.drawTropicalTree(
                canvas,
                proj,
                light,
                x: f.x,
                y: f.y,
                size: f.size,
                seed: f.seed,
                animSeconds: t,
              );
            case TownMapFoliageKind.bush:
              TownMapIsoPrimitives.drawBush(
                canvas,
                proj,
                light,
                x: f.x,
                y: f.y,
                size: f.size,
                color: f.accentVariant == 1
                    ? TownMapPalette.leaf
                    : TownMapPalette.leafLight,
              );
          }
        },
      ));
    }

    for (final lamp in baked.lamps) {
      items.add((
        v: lamp.v,
        order: 2,
        draw: () => TownMapIsoPrimitives.drawStreetLamp(
          canvas,
          lamp,
          proj,
          light,
          block: baked.block,
          animSeconds: t,
          reduceMotion: frame.reduceMotion,
        ),
      ));
    }

    for (final v in baked.parkedVehicles) {
      items.add((
        v: v.v,
        order: 3,
        draw: () => TownMapIsoPrimitives.drawParkedVehicle(
          canvas,
          v,
          proj,
          light,
          worldSprites: frame.worldSprites,
          imageCache: imageCache,
        ),
      ));
    }

    _enqueueActorItems(items, canvas, frame, light, isDark, t);

    items.sort((a, b) {
      final cmp = a.v.compareTo(b.v);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });
    for (final item in items) {
      item.draw();
    }
  }

  void _enqueueActorItems(
    List<({double v, int order, VoidCallback draw})> items,
    Canvas canvas,
    TownMapFrameState frame,
    TownMapLightTransform light,
    bool isDark,
    double t,
  ) {
    final proj = frame.baked.projection;
    final snap = frame.snapshot;
    final route = frame.activeRoute;
    final bob = frame.reduceMotion ? 0.0 : (math.sin(t * 14.0) * 0.8 + 0.8);

    if (route != null && route.waypoints.isNotEmpty) {
      final world = proj.layoutToWorld(route.sampleAt(frame.travelProgress));
      final dir = TownMapArt.screenDirectionAt(
        proj,
        route,
        frame.travelProgress,
      );
      final vehicleId = TownMapArt.resolveTravelVehicleId(
        route,
        snap,
        override: frame.travelVehicleOverride,
      );

      if (vehicleId != null) {
        final vehFacing = switch (dir) {
          CreatorDirection.left => TownSpriteFacing.front,
          CreatorDirection.right => TownSpriteFacing.back,
          CreatorDirection.front => TownSpriteFacing.right,
          CreatorDirection.back => TownSpriteFacing.left,
        };
        items.add((
          v: world.v + 0.05,
          order: 4,
          draw: () {
            final p = proj.projectWorld(world.x, world.y, 0.0);
            if (isDark) {
              _paintHeadlights(canvas, Offset(p.x, p.y + 1.0 - bob * 0.5), dir);
            }
            final pix = frame.worldSprites?.native(vehicleId, vehFacing);
            if (pix != null) {
              final key = 'world|$vehicleId|${vehFacing.id}|${pix.w}x${pix.h}';
              final img = imageCache.imageFor(key, pix.w, pix.h, pix.px);
              if (img != null) {
                final targetH = switch (vehicleId) {
                  'veh_bus' => 17.0,
                  'veh_car_sedan' || 'veh_delivery_van' => 15.0,
                  _ => 14.0,
                };
                final targetW = targetH * (pix.w / math.max(1, pix.h));
                canvas.drawImageRect(
                  img,
                  Rect.fromLTWH(0, 0, pix.w.toDouble(), pix.h.toDouble()),
                  Rect.fromLTWH(
                    p.x - targetW * 0.5,
                    p.y + 2.0 - targetH - bob * 0.5,
                    targetW,
                    targetH,
                  ),
                  Paint()
                    ..isAntiAlias = true
                    ..filterQuality = FilterQuality.medium
                    ..colorFilter = light.colorFilter,
                );
                return;
              }
            }
            TownMapIsoPrimitives.drawFallbackTravelVehicle(
              canvas,
              proj,
              light,
              wx: world.x,
              wy: world.y,
              dir: dir,
              isRide: route.mode == TownTravelMode.ride,
            );
          },
        ));
        return;
      }

      final walkCount = CreatorAnimationTiming.walkFrameCount(frame.spritePack);
      final walkFrameIdx = frame.reduceMotion
          ? 0
          : ((t * (walkCount >= 8 ? 11.0 : 7.0)).floor() % walkCount);
      if (snap.learnerLevel == CefrLevel.a1) {
        final ({double x, double y, double u, double v}) mamaWorld;
        final CreatorDirection mamaDir;
        if (frame.travelProgress >= 0.06) {
          final mamaT = frame.travelProgress - 0.06;
          mamaWorld = proj.layoutToWorld(route.sampleAt(mamaT));
          mamaDir = TownMapArt.screenDirectionAt(proj, route, mamaT);
        } else {
          final aheadWorld = proj.layoutToWorld(
            route.sampleAt(math.min(1.0, frame.travelProgress + 0.04)),
          );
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
        final mamaApp =
            frame.pack?.npcs['mama']?.appearance ??
            CreatorCatalog.defaultAdultAppearance;
        items.add((
          v: mamaWorld.v + 0.04,
          order: 4,
          draw: () => _drawCharacter(
            canvas,
            proj: proj,
            light: light,
            wx: mamaWorld.x,
            wy: mamaWorld.y,
            dir: mamaDir,
            appearance: mamaApp,
            spritePack: frame.spritePack,
            pose: CreatorPose.walk,
            frameIdx: (walkFrameIdx + 1) % walkCount,
            targetW: 17.0,
            targetH: 23.0,
            bob: bob,
            slotKey: 'map:mama',
          ),
        ));
      }

      items.add((
        v: world.v + 0.05,
        order: 5,
        draw: () => _drawCharacter(
          canvas,
          proj: proj,
          light: light,
          wx: world.x,
          wy: world.y,
          dir: dir,
          appearance: snap.appearance,
          spritePack: frame.spritePack,
          pose: CreatorPose.walk,
          frameIdx: walkFrameIdx,
          targetW: snap.learnerLevel == CefrLevel.a1 ? 15.0 : 18.0,
          targetH: snap.learnerLevel == CefrLevel.a1 ? 20.0 : 24.0,
          bob: bob,
          slotKey: 'map:player',
        ),
      ));
      return;
    }

    final curBuilding = frame.layout.buildingById(snap.currentBuildingId);
    final node = curBuilding != null
        ? frame.layout.nodeById(curBuilding.nodeId)
        : null;
    if (node == null) return;

    final nw = proj.layoutToWorld((x: node.x, y: node.y));
    final sidewalkUv = (u: nw.u + 0.35, v: nw.v - 0.95);
    final sw = TownLayoutProjection.uvToWorld(sidewalkUv.u, sidewalkUv.v);

    if (snap.learnerLevel == CefrLevel.a1) {
      final mamaUv = (u: sidewalkUv.u - 1.1, v: sidewalkUv.v - 0.15);
      final mamaWorld = TownLayoutProjection.uvToWorld(mamaUv.u, mamaUv.v);
      final mamaApp =
          frame.pack?.npcs['mama']?.appearance ??
          CreatorCatalog.defaultAdultAppearance;
      items.add((
        v: mamaUv.v + 0.04,
        order: 4,
        draw: () => _drawCharacter(
          canvas,
          proj: proj,
          light: light,
          wx: mamaWorld.x,
          wy: mamaWorld.y,
          dir: CreatorDirection.front,
          appearance: mamaApp,
          spritePack: frame.spritePack,
          pose: CreatorPose.idle,
          frameIdx: 0,
          targetW: 16.0,
          targetH: 22.0,
          bob: 0.0,
          slotKey: 'map:mama',
        ),
      ));
    }

    items.add((
      v: sidewalkUv.v + 0.05,
      order: 5,
      draw: () {
        _drawCharacter(
          canvas,
          proj: proj,
          light: light,
          wx: sw.x,
          wy: sw.y,
          dir: CreatorDirection.front,
          appearance: snap.appearance,
          spritePack: frame.spritePack,
          pose: CreatorPose.idle,
          frameIdx: 0,
          targetW: snap.learnerLevel == CefrLevel.a1 ? 14.0 : 17.0,
          targetH: snap.learnerLevel == CefrLevel.a1 ? 19.0 : 23.0,
          bob: 0.0,
          slotKey: 'map:player',
        );
        final p = proj.projectWorld(sw.x, sw.y, 0.0);
        final arrowY =
            p.y - 22.0 + (frame.reduceMotion ? 0.0 : math.sin(t * 4.5) * 1.6);
        _drawLocationArrow(canvas, Offset(p.x, arrowY));
      },
    ));
  }

  void _drawCharacter(
    Canvas canvas, {
    required TownLayoutProjection proj,
    required TownMapLightTransform light,
    required double wx,
    required double wy,
    required CreatorDirection dir,
    required CharacterAppearance appearance,
    required CreatorSpritePack? spritePack,
    required CreatorPose pose,
    required int frameIdx,
    required double targetW,
    required double targetH,
    required double bob,
    String? slotKey,
  }) {
    final p = proj.projectWorld(wx, wy, 0.0);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(p.x, p.y + 1.0),
        width: targetW * 0.72,
        height: targetW * 0.34,
      ),
      Paint()
        ..isAntiAlias = true
        ..color = light.tint(TownMapPalette.shadowInk.withValues(alpha: 0.33)),
    );

    final key = _charCacheKey(
      spritePack: spritePack,
      appearance: appearance,
      dir: dir,
      pose: pose,
      frameIdx: frameIdx,
    );
    final px = _composeCharCached(
      key: key,
      spritePack: spritePack,
      appearance: appearance,
      dir: dir,
      pose: pose,
      frameIdx: frameIdx,
    );
    final charW = spritePack?.cellWidth ?? 48;
    final charH = spritePack?.cellHeight ?? 64;
    final img = imageCache.imageFor(key, charW, charH, px, slotKey: slotKey);
    if (img == null) return;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(
        p.x - targetW * 0.5,
        p.y + 2.0 - targetH - bob,
        targetW,
        targetH,
      ),
      Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.medium
        ..colorFilter = light.colorFilter,
    );
  }

  void _paintHeadlights(Canvas canvas, Offset origin, CreatorDirection dir) {
    final (double dx, double dy) = switch (dir) {
      CreatorDirection.left => (-1.0, 0.0),
      CreatorDirection.right => (1.0, 0.0),
      CreatorDirection.front => (0.0, 1.0),
      CreatorDirection.back => (0.0, -1.0),
    };
    final perpX = -dy;
    final perpY = dx;
    final tip = origin + Offset(dx * 3.0, dy * 3.0);
    final far = origin + Offset(dx * 22.0, dy * 22.0);
    final cone = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(far.dx + perpX * 7.5, far.dy + perpY * 7.5)
      ..lineTo(far.dx - perpX * 7.5, far.dy - perpY * 7.5)
      ..close();
    canvas.drawPath(
      cone,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(tip, far, [
          TownMapPalette.goldBright.withValues(alpha: 0.57),
          TownMapPalette.goldGlow.withValues(alpha: 0.0),
        ]),
    );
  }

  void _drawLocationArrow(Canvas canvas, Offset tip) {
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - 3.6, tip.dy - 4.8)
      ..lineTo(tip.dx + 3.6, tip.dy - 4.8)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = TownMapPalette.goldBright.withValues(alpha: 0.96),
    );
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = TownMapPalette.darkInk.withValues(alpha: 0.96),
    );
  }

  void _paintBuildingNeedCues(
    Canvas canvas,
    TownMapFrameState frame,
    TownMapLightTransform light,
    double t,
  ) {
    final baked = frame.baked;
    final w = baked.projection.canvasW.toDouble();
    final h = baked.projection.canvasH.toDouble();

    for (final b in frame.layout.buildings) {
      if (!frame.openBuildingIds.contains(b.id)) continue;
      final needs = frame.snapshot.buildingNeeds[b.id];
      if (needs == null || needs.isEmpty) continue;
      final rect = baked.hitRects[b.id];
      if (rect == null) continue;

      for (final area in NeedArea.values) {
        if (!needs.contains(area)) continue;
        switch (area) {
          case NeedArea.hungry:
            for (var i = 0; i < 3; i++) {
              final phase = ((t * 0.75 + i * 0.33) % 1.0);
              final py = rect.y + 4.0 - phase * 11.0;
              final px =
                  rect.x +
                  rect.w * 0.5 +
                  math.sin(phase * math.pi * 2.0 + i * 1.4) * 2.8;
              canvas.drawOval(
                Rect.fromCenter(
                  center: Offset(px, py),
                  width: 3.0 + phase * 3.0,
                  height: 2.0 + phase * 2.0,
                ),
                Paint()
                  ..isAntiAlias = true
                  ..color = light.tint(
                    TownMapPalette.cream.withValues(
                      alpha: (1.0 - phase) * 0.72,
                    ),
                  ),
              );
            }

          case NeedArea.bills:
            final mx = (rect.x - 2.0).clamp(6.0, w - 8.0);
            final my = (rect.y + rect.h - 2.0).clamp(14.0, h - 2.0);
            final pix = frame.worldSprites?.native(
              'prop_mailbox',
              TownSpriteFacing.front,
            );
            if (pix != null) {
              final key = 'world|prop_mailbox|front|${pix.w}x${pix.h}';
              final img = imageCache.imageFor(key, pix.w, pix.h, pix.px);
              if (img != null) {
                const targetH = 12.0;
                final targetW = targetH * (pix.w / math.max(1, pix.h));
                canvas.drawImageRect(
                  img,
                  Rect.fromLTWH(0, 0, pix.w.toDouble(), pix.h.toDouble()),
                  Rect.fromLTWH(
                    mx - targetW * 0.5,
                    my - targetH,
                    targetW,
                    targetH,
                  ),
                  Paint()
                    ..isAntiAlias = true
                    ..filterQuality = FilterQuality.medium
                    ..colorFilter = light.colorFilter,
                );
              }
            } else {
              canvas.drawLine(
                Offset(mx, my),
                Offset(mx, my - 7.0),
                Paint()
                  ..isAntiAlias = true
                  ..strokeWidth = 1.4
                  ..color = light.tint(TownMapPalette.shutter),
              );
              canvas.drawRRect(
                RRect.fromRectAndRadius(
                  Rect.fromLTWH(mx - 3.5, my - 10.5, 7.0, 4.5),
                  const Radius.circular(1.5),
                ),
                Paint()
                  ..isAntiAlias = true
                  ..color = light.tint(TownMapPalette.mailboxBlue),
              );
            }
            final flagPulse = 0.5 + 0.5 * math.sin(t * 5.0);
            canvas.drawLine(
              Offset(mx + 2.5, my - 8.5),
              Offset(mx + 2.5, my - 12.0),
              Paint()
                ..isAntiAlias = true
                ..strokeWidth = 1.4
                ..strokeCap = StrokeCap.round
                ..color = TownMapPalette.mix(
                  TownMapPalette.goldGlow,
                  TownMapPalette.goldBright,
                  flagPulse,
                ),
            );

          case NeedArea.lonely:
            final idleCount = CreatorAnimationTiming.idleFrameCount(
              frame.spritePack,
            );
            final waveFrame = frame.reduceMotion
                ? 0
                : ((t * 3.5).floor() % idleCount);
            final key = _npcCacheKey(frame.spritePack, waveFrame);
            final npc = _composeWavingNpcCached(
              key: key,
              spritePack: frame.spritePack,
              waveFrame: waveFrame,
            );
            final img = imageCache.imageFor(
              key,
              npc.w,
              npc.h,
              npc.px,
              slotKey: 'map:npc',
            );
            if (img != null) {
              const targetW = 13.0;
              const targetH = 18.0;
              final nx = (rect.x + rect.w - 4.0).clamp(1.0, w - targetW - 1.0);
              final ny = (rect.y + rect.h - targetH).clamp(
                1.0,
                h - targetH - 1.0,
              );
              canvas.drawImageRect(
                img,
                Rect.fromLTWH(
                  0,
                  0,
                  img.width.toDouble(),
                  img.height.toDouble(),
                ),
                Rect.fromLTWH(nx, ny, targetW, targetH),
                Paint()
                  ..isAntiAlias = true
                  ..filterQuality = FilterQuality.medium
                  ..colorFilter = light.colorFilter,
              );
            }

          case NeedArea.tired:
            final bobY = frame.reduceMotion ? 0.0 : math.sin(t * 3.2) * 1.2;
            final center = Offset(
              (rect.x + rect.w * 0.5).clamp(6.0, w - 6.0),
              (rect.y - 4.0 + bobY).clamp(5.0, h - 5.0),
            );
            canvas.drawPath(
              Path.combine(
                PathOperation.difference,
                Path()..addOval(Rect.fromCircle(center: center, radius: 4.0)),
                Path()..addOval(
                  Rect.fromCircle(
                    center: center - const Offset(1.8, 1.2),
                    radius: 3.4,
                  ),
                ),
              ),
              Paint()
                ..isAntiAlias = true
                ..color = TownMapPalette.goldBright.withValues(alpha: 0.96),
            );

          case NeedArea.messyHome:
            final baseX = (rect.x + rect.w * 0.5 + 5.0).clamp(4.0, w - 6.0);
            final baseY = (rect.y + rect.h - 4.0).clamp(4.0, h - 4.0);
            for (var m = 0; m < 4; m++) {
              final dx = math.sin(t * 2.5 + m * 1.7) * 3.0 + m * 1.8 - 2.5;
              final dy = math.cos(t * 2.0 + m * 1.3) * 1.6 - (m % 2);
              canvas.drawCircle(
                Offset(baseX + dx, baseY + dy),
                1.1,
                Paint()
                  ..isAntiAlias = true
                  ..color =
                      (m.isEven ? TownMapPalette.cream : TownMapPalette.pave)
                          .withValues(alpha: 0.84),
              );
            }
        }
      }
    }
  }

  static String _charCacheKey({
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required CreatorDirection dir,
    required CreatorPose pose,
    required int frameIdx,
  }) {
    final packId = spritePack == null ? 0 : identityHashCode(spritePack);
    return 'char|$packId|${appearance.sex.name}|${appearance.bodyId}|'
        '${appearance.skinToneId}|${appearance.hairId}|${appearance.hairColorId}|'
        '${appearance.primaryColorId}|${appearance.accentColorId}|'
        '${appearance.gearIds.join(",")}|${dir.name}|${pose.name}|$frameIdx';
  }

  static Uint32List _composeCharCached({
    required String key,
    required CreatorSpritePack? spritePack,
    required CharacterAppearance appearance,
    required CreatorDirection dir,
    required CreatorPose pose,
    required int frameIdx,
  }) {
    final hit = _charCpuCache.remove(key);
    if (hit != null) {
      _charCpuCache[key] = hit;
      return hit;
    }
    final px = TownRoomArt.composeCharacter(
      spritePack: spritePack,
      appearance: appearance,
      direction: dir,
      pose: pose,
      frameIndex: frameIdx,
    );
    if (_charCpuCache.length >= _maxCharCache) {
      _charCpuCache.remove(_charCpuCache.keys.first);
    }
    _charCpuCache[key] = px;
    return px;
  }

  static String _npcCacheKey(CreatorSpritePack? spritePack, int waveFrame) {
    final packId = spritePack == null ? 0 : identityHashCode(spritePack);
    return 'npc|$packId|waving|$waveFrame';
  }

  static ({int w, int h, Uint32List px}) _composeWavingNpcCached({
    required String key,
    required CreatorSpritePack? spritePack,
    required int waveFrame,
  }) {
    final hit = _npcCpuCache.remove(key);
    if (hit != null) {
      _npcCpuCache[key] = hit;
      return hit;
    }
    final sp = TownRoomArt.composeNpcSprite(
      spritePack: spritePack,
      appearance: CreatorCatalog.defaultAdultAppearance,
      frameIndex: waveFrame,
      direction: CreatorDirection.front,
      pose: TownNpcPose.waving,
    );
    final entry = (w: sp.w, h: sp.h, px: sp.px);
    if (_npcCpuCache.length >= 16) {
      _npcCpuCache.remove(_npcCpuCache.keys.first);
    }
    _npcCpuCache[key] = entry;
    return entry;
  }

  /// Collects all sprite pixel buffers required by [frame] so headless tests
  /// can synchronously prewarm [Town3dGpuImageCache] before offscreen painting.
  static List<({String key, int width, int height, Uint32List pixels})>
  collectSpritesForPrewarm(TownMapFrameState frame) {
    final out = <({String key, int width, int height, Uint32List pixels})>[];
    final world = frame.worldSprites;
    final t = frame.reduceMotion ? 0.0 : frame.animSeconds;

    void addWorld(String id, TownSpriteFacing facing) {
      final pix = world?.native(id, facing);
      if (pix == null) return;
      out.add((
        key: 'world|$id|${facing.id}|${pix.w}x${pix.h}',
        width: pix.w,
        height: pix.h,
        pixels: pix.px,
      ));
    }

    if (world != null) {
      for (final v in frame.baked.parkedVehicles) {
        addWorld(v.spriteId, v.facing);
      }
      for (final b in frame.layout.buildings) {
        if (!frame.openBuildingIds.contains(b.id)) continue;
        if (frame.snapshot.buildingNeeds[b.id]?.contains(NeedArea.bills) ??
            false) {
          addWorld('prop_mailbox', TownSpriteFacing.front);
          break;
        }
      }
    }

    for (final b in frame.layout.buildings) {
      if (!frame.openBuildingIds.contains(b.id)) continue;
      if (frame.snapshot.buildingNeeds[b.id]?.contains(NeedArea.lonely) ??
          false) {
        final idleCount = CreatorAnimationTiming.idleFrameCount(
          frame.spritePack,
        );
        final waveFrame = frame.reduceMotion
            ? 0
            : ((t * 3.5).floor() % idleCount);
        final key = _npcCacheKey(frame.spritePack, waveFrame);
        final npc = _composeWavingNpcCached(
          key: key,
          spritePack: frame.spritePack,
          waveFrame: waveFrame,
        );
        out.add((key: key, width: npc.w, height: npc.h, pixels: npc.px));
        break;
      }
    }

    final charW = frame.spritePack?.cellWidth ?? 48;
    final charH = frame.spritePack?.cellHeight ?? 64;
    void addChar(
      CharacterAppearance app,
      CreatorDirection dir,
      CreatorPose pose,
      int idx,
    ) {
      final key = _charCacheKey(
        spritePack: frame.spritePack,
        appearance: app,
        dir: dir,
        pose: pose,
        frameIdx: idx,
      );
      final px = _composeCharCached(
        key: key,
        spritePack: frame.spritePack,
        appearance: app,
        dir: dir,
        pose: pose,
        frameIdx: idx,
      );
      out.add((key: key, width: charW, height: charH, pixels: px));
    }

    final route = frame.activeRoute;
    final proj = frame.baked.projection;
    final snap = frame.snapshot;
    if (route != null && route.waypoints.isNotEmpty) {
      final dir = TownMapArt.screenDirectionAt(
        proj,
        route,
        frame.travelProgress,
      );
      final vehicleId = TownMapArt.resolveTravelVehicleId(
        route,
        snap,
        override: frame.travelVehicleOverride,
      );
      if (vehicleId != null) {
        final vehFacing = switch (dir) {
          CreatorDirection.left => TownSpriteFacing.front,
          CreatorDirection.right => TownSpriteFacing.back,
          CreatorDirection.front => TownSpriteFacing.right,
          CreatorDirection.back => TownSpriteFacing.left,
        };
        addWorld(vehicleId, vehFacing);
      } else {
        final walkCount = CreatorAnimationTiming.walkFrameCount(
          frame.spritePack,
        );
        final idx = frame.reduceMotion
            ? 0
            : ((t * (walkCount >= 8 ? 11.0 : 7.0)).floor() % walkCount);
        addChar(snap.appearance, dir, CreatorPose.walk, idx);
        if (snap.learnerLevel == CefrLevel.a1) {
          final mamaDir = frame.travelProgress >= 0.06
              ? TownMapArt.screenDirectionAt(
                  proj,
                  route,
                  frame.travelProgress - 0.06,
                )
              : dir;
          final mamaApp =
              frame.pack?.npcs['mama']?.appearance ??
              CreatorCatalog.defaultAdultAppearance;
          addChar(mamaApp, mamaDir, CreatorPose.walk, (idx + 1) % walkCount);
        }
      }
    } else {
      addChar(snap.appearance, CreatorDirection.front, CreatorPose.idle, 0);
      if (snap.learnerLevel == CefrLevel.a1) {
        final mamaApp =
            frame.pack?.npcs['mama']?.appearance ??
            CreatorCatalog.defaultAdultAppearance;
        addChar(mamaApp, CreatorDirection.front, CreatorPose.idle, 0);
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant TownMapCanvasPainter oldDelegate) =>
      oldDelegate.imageCache != imageCache ||
      oldDelegate.frameState != frameState;
}
