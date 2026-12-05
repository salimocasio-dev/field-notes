import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_plan.dart';

/// One baked (room, time block): the picture and everything a frame needs from it.
final class TownBakedRoom {
  TownBakedRoom({
    required this.roomId,
    required this.block,
    required this.baked,
    required this.pix,
    required this.cutouts,
    required this.doorways,
    required this.chevrons,
    required this.obstacles,
    required this.light,
    required this.bakeMs,
    required this.ground,
    required this.groundZ,
    required this.zb,
  });

  final String roomId;
  final TownTimeBlock block;

  /// The engine's baked state (picture, depth, ground, shadow masks).
  final BakedSet baked;

  /// The final picture, 216 x 384, `0xAABBGGRR`.
  final Uint32List pix;
  final Float32List zb;
  final Uint8List ground;
  final Float32List groundZ;

  /// Floor-standing pieces cut out of the picture, nearest-last, to draw y-sorted with the characters.
  final List<TownCutout> cutouts;
  final List<TownDoorway> doorways;
  final List<({String? doorwayId, double x, double y, int dir})> chevrons;
  final List<TownObstacleRect> obstacles;
  final TownLight light;
  final int bakeMs;
}

/// Bakes rooms: the 3D shell, then the sprites back to front, then the light of the hour.
abstract final class TownRoomBaker {
  /// Bakes [plan] for [block].
  static TownBakedRoom bake(TownRoomPlan plan, TownTimeBlock block) {
    final spec = plan.spec;
    final sw = Stopwatch()..start();
    final k = TownRoomKit(
      block,
      y0: spec.y0,
      xl: spec.xl,
      xr: spec.xr,
      vpY: spec.vpY,
      topY: spec.topY,
    );
    spec.shell(k);
    k.shellDone();
    final placed =
        [
          for (final it in plan.items)
            if (it.times == null || it.times!.contains(block)) it,
        ]..sort(
          (a, b) =>
              (a.onWall ? -1000.0 : a.y).compareTo(b.onWall ? -1000.0 : b.y),
        );
    for (final it in placed) {
      if (it.shadow && it.surface == 0) {
        k.contactShadow(
          it.x,
          it.y,
          it.sprite.w.toDouble(),
          heightPx: it.sprite.h.toDouble(),
        );
      }
      k.blit(
        it.sprite,
        it.x,
        it.y,
        surfacePx: it.surface,
        part: it.on,
        cutout: it.on == null && it.cut && !it.onWall
            ? (it.spriteId ?? 'item')
            : null,
        glowAll: it.glow,
        depthBias: it.depthBias ?? (it.surface > 0 ? .08 : 0),
      );
    }
    spec.overlay?.call(k);
    k.lightPass();
    spec.lights?.call(k);
    k.cutAll();
    final baked = k.capture();
    sw.stop();
    return TownBakedRoom(
      roomId: spec.id,
      block: block,
      baked: baked,
      pix: Uint32List.fromList(k.e.pix),
      zb: Float32List.fromList(k.e.zb),
      ground: Uint8List.fromList(k.e.ground),
      groundZ: Float32List.fromList(k.e.groundZ),
      cutouts: List.unmodifiable(k.cutouts),
      doorways: List.unmodifiable(k.doorways),
      chevrons: List.unmodifiable(k.chevrons),
      obstacles: List.unmodifiable(k.obstacles),
      light: k.light,
      bakeMs: sw.elapsedMilliseconds,
    );
  }
}
