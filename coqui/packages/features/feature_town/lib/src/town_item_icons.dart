import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:feature_town/src/town_item_art.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_sprite_scaler.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// 18 x 18 item icons, made when first asked for and kept: a room asks for the held or the counter item only. The cache
/// is shared by every bundle that uses the same world sprites.
class TownItemIcons {
  TownItemIcons(this._items, this._world);

  final Map<String, TownItem> _items;
  final TownWorldSpritePack? _world;

  static final Expando<Map<String, Sprite>> _shared =
      Expando<Map<String, Sprite>>('town_item_icons');
  static final Map<String, Sprite> _noWorld = {};

  /// How many icons exist for these world sprites (for tests).
  int get madeCount => _cache.length;

  Map<String, Sprite> get _cache {
    final w = _world;
    if (w == null) return _noWorld;
    return _shared[w] ??= <String, Sprite>{};
  }

  /// The icon of [id], or null for an unknown item.
  Sprite? operator [](String id) {
    final item = _items[id];
    if (item == null) return null;
    return _cache.putIfAbsent(
      '$id|${item.lemma}|${item.tags.length}',
      () => _make(item, _world),
    );
  }

  /// Fit the visible pixels, leaving one light keyline around dark edges.
  Sprite? goalIcon(String id) {
    final s = this[id];
    if (s == null) return null;
    final box = 18;
    var l = s.w, r = -1, t = s.h, b = -1;
    for (var i = 0; i < s.px.length; i++) {
      if (s.px[i] >>> 24 == 0) continue;
      final x = i % s.w, y = i ~/ s.w;
      l = math.min(l, x);
      r = math.max(r, x);
      t = math.min(t, y);
      b = math.max(b, y);
    }
    if (r < l) return s;
    final dst = Uint32List(box * box);
    final f = (box - 2) / math.max(r - l + 1, b - t + 1);
    final w = ((r - l + 1) * f).round(), h = ((b - t + 1) * f).round();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final color = s.px[(t + (y / f).floor()) * s.w + l + (x / f).floor()];
        if (color >>> 24 == 0) continue;
        final i = ((box - h) ~/ 2 + y) * box + (box - w) ~/ 2 + x;
        dst[i] = color;
        if ((color & 255) + ((color >> 8) & 255) + ((color >> 16) & 255) <
            330) {
          for (final j in [i - 1, i + 1, i - box, i + box]) {
            if (dst[j] == 0) {
              dst[j] = (TownRoomArt.cream & 0xffffff) | 0x99000000;
            }
          }
        }
      }
    }
    return Sprite(box, box, dst);
  }

  static Sprite _make(TownItem item, TownWorldSpritePack? world) {
    if (world != null) {
      final choice = TownItemArt.choose(
        item.id,
        has: world.contains,
        tags: item.tags,
      );
      Sprite? s;
      if (choice.kind == TownItemArtKind.meshy) {
        s = world.sprite(choice.spriteId!);
      } else if (choice.kind == TownItemArtKind.drawn) {
        s = choice.drawn;
      }
      if (s != null) {
        const box = 16;
        final f = math.min(box / s.w, box / s.h);
        final tw = math.max(1, (s.w * f).round()),
            th = math.max(1, (s.h * f).round());
        final scaledPx = TownSpriteScaler.scale(
          TownPixels(s.w, s.h, s.px),
          tw,
          th,
        );
        final out = Uint32List(18 * 18);
        final ox = (18 - tw) ~/ 2, oy = (18 - th) ~/ 2;
        for (var y = 0; y < th; y++) {
          for (var x = 0; x < tw; x++) {
            out[(oy + y) * 18 + ox + x] = scaledPx.px[y * tw + x];
          }
        }
        return Sprite(18, 18, out);
      }
    }
    return TownRoomArt.buildItemIconSprite(item);
  }
}
