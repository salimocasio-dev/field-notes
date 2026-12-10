import 'dart:math' as math;

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';

/// Pixel-art thought bubbles painted above 3D room actors (e.g. wanted items).
abstract final class Town3dBubbles {
  static final Map<String, Sprite> _cache = {};

  /// Builds a crisp rounded pixel-art thought cloud containing [itemIcon],
  /// nearest-neighbor scaled by [scale].
  static Sprite buildThoughtBubbleSprite({
    required Sprite itemIcon,
    int scale = 3,
    bool gold = false,
  }) {
    final key =
        '${itemIcon.w}x${itemIcon.h}|$scale|$gold|${Object.hashAll(itemIcon.px)}';
    final cached = _cache[key];
    if (cached != null) return cached;

    final w = math.max(26, itemIcon.w + 8);
    final h = math.max(30, itemIcon.h + 13);
    final cx = w * 0.5;
    final b = Buf(w, h);
    final fill = gold ? TownRoomArt.amberSoft : TownRoomArt.cream;
    final shade = gold ? TownRoomArt.amber : TownRoomArt.creamShade;
    final edge = gold ? TownRoomArt.amber : TownRoomArt.outline;

    // Main thought cloud body with overlapping lobes and soft lower shade.
    final cloudCy = (h - 11) * 0.5 + 1.0;
    b.ell(cx, cloudCy, w * 0.43, cloudCy - 1.5, [shade, fill]);
    b.ell(cx - w * 0.22, cloudCy - 1.5, w * 0.23, cloudCy * 0.52, [fill]);
    b.ell(cx + w * 0.22, cloudCy - 1.5, w * 0.23, cloudCy * 0.52, [fill]);
    b.ell(cx, cloudCy - 2.5, w * 0.26, cloudCy * 0.48, [fill]);

    // Two trailing thought dots below the cloud (separated for clean 1px outlines).
    b.ell(cx - 2.0, h - 7.0, 2.0, 1.5, [fill]);
    b.rect(cx - 5.0, h - 3.0, 2, 2, fill);
    b.outline(edge);

    final base = b.done();
    final ox = (w - itemIcon.w) ~/ 2;
    final oy = math.max(2, cloudCy.round() - (itemIcon.h ~/ 2));
    for (var y = 0; y < itemIcon.h; y++) {
      final dy = oy + y;
      if (dy < 0 || dy >= h) continue;
      final srcRow = y * itemIcon.w;
      final dstRow = dy * w;
      for (var x = 0; x < itemIcon.w; x++) {
        final dx = ox + x;
        if (dx < 0 || dx >= w) continue;
        final c = itemIcon.px[srcRow + x];
        final a = (c >>> 24) & 0xFF;
        if (a == 0) continue;
        if (a >= 250) {
          base.px[dstRow + dx] = 0xFF000000 | (c & 0xFFFFFF);
        } else {
          final dst = base.px[dstRow + dx];
          final inv = 255 - a;
          final r = (((c & 0xFF) * a) + ((dst & 0xFF) * inv)) ~/ 255;
          final g =
              ((((c >> 8) & 0xFF) * a) + (((dst >> 8) & 0xFF) * inv)) ~/ 255;
          final bl =
              ((((c >> 16) & 0xFF) * a) + (((dst >> 16) & 0xFF) * inv)) ~/ 255;
          base.px[dstRow + dx] =
              (0xFF000000 | (bl << 16) | (g << 8) | r) & 0xFFFFFFFF;
        }
      }
    }

    final scaled = TownRoomFx.scaleNearest(base, scale);
    if (_cache.length > 128) _cache.clear();
    _cache[key] = scaled;
    return scaled;
  }

  /// Paints thought bubbles above actors listed in [wantItemByActor] when both
  /// an actor rect and an item icon sprite exist.
  static void paintThoughtBubbles(
    PpEngine engine, {
    required Map<String, String> wantItemByActor,
    required Map<String, TownPicRect> actorRects,
    required Map<String, Sprite> itemSprites,
    required int animTick,
    int scale = 3,
    Set<String> goldActorIds = const {},
  }) {
    if (wantItemByActor.isEmpty) return;
    final bob = animTick == 0
        ? 0.0
        : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * scale.toDouble();
    for (final entry in wantItemByActor.entries) {
      final rect = actorRects[entry.key];
      final icon = itemSprites[entry.value];
      if (rect == null || icon == null) continue;
      final bubble = buildThoughtBubbleSprite(
        itemIcon: icon,
        scale: scale,
        gold: goldActorIds.contains(entry.key),
      );
      final bx = TownRoomArt.clampDouble(
        rect.x + rect.w * 0.5 - bubble.w * 0.5,
        3.0,
        math.max(3.0, (engine.W - bubble.w - 3).toDouble()),
      );
      final by = TownRoomArt.clampDouble(
        rect.y - bubble.h - 14.0 + bob,
        3.0,
        math.max(3.0, (engine.H - bubble.h - 3).toDouble()),
      );
      TownRoomFx.blit(engine, bubble, bx.round(), by.round());
    }
  }
}
