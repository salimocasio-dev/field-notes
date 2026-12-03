import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show Sprite;
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/rooms/town_room_spec.dart';
import 'package:feature_town/src/town_frame_art.dart';
import 'package:feature_town/src/town_item_art.dart';
import 'package:feature_town/src/town_item_sprites.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_prop_catalog.dart';
import 'package:feature_town/src/town_sprite_scaler.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// A picture rectangle in the 216 x 384 picture.
typedef TownRect = ({double x, double y, double w, double h});

/// One sprite the bake draws, with where and what it belongs to.
final class TownBakeItem {
  const TownBakeItem({
    required this.sprite,
    required this.x,
    required this.y,
    this.surface = 0,
    this.on,
    this.cut = true,
    this.glow = false,
    this.depthBias,
    this.shadow = true,
    this.onWall = false,
    this.flag,
    this.animation,
    this.touchIds = const [],
    this.itemIds = const [],
    this.spriteId,
    this.times,
  });

  final Sprite sprite;
  final double x, y, surface;
  final String? on;
  final bool cut, glow, shadow, onWall;
  final double? depthBias;
  final String? flag, animation, spriteId;
  final List<String> touchIds;
  final List<String> itemIds;
  final Set<TownTimeBlock>? times;

  /// The same sprite standing for exactly the words and touch areas given.
  TownBakeItem withWords(List<String> itemIds, List<String> touchIds) =>
      TownBakeItem(
        sprite: sprite,
        x: x,
        y: y,
        surface: surface,
        on: on,
        cut: cut,
        glow: glow,
        depthBias: depthBias,
        shadow: shadow,
        onWall: onWall,
        flag: flag,
        animation: animation,
        touchIds: touchIds,
        itemIds: itemIds,
        spriteId: spriteId,
        times: times,
      );

  /// The picture rectangle the sprite covers.
  TownRect get rect => (
    x: x - sprite.w / 2,
    y: y - sprite.h,
    w: sprite.w.toDouble(),
    h: sprite.h.toDouble(),
  );
}

/// A room resolved against a layout: the authored sprites plus a visible thing for every touch area.
final class TownRoomPlan {
  TownRoomPlan._(
    this.spec,
    this.items,
    this.flagged,
    this.touchRects,
    this.doorHotspots,
    this.hotspotRects, [
    this.overflowCount = 0,
    this.aliasOnly = const {},
  ]);

  final TownRoomSpec spec;

  /// How many things had no place of their own and went to the fallback (rows of loose things or pictures).
  final int overflowCount;

  /// Everything that is baked (sprites on the floor and on things, framed pictures, loose items).
  final List<TownBakeItem> items;

  /// Sprites that show only while their flag is on (dishes, bills, a broom): drawn each frame.
  final List<TownBakeItem> flagged;

  /// Item ids a sprite could stand for (its aliases) that no touch area took: the only way left to find what shows them.
  final Map<String, TownBakeItem> aliasOnly;

  /// The ONE baked sprite that shows [key], a touch area id or an item id: the one it was assigned, never another
  /// word's. Null when it is a hotspot or a doorway (see [touchRects]) or nothing shows it.
  TownBakeItem? itemFor(String key) {
    for (final it in items) {
      if (it.touchIds.contains(key)) return it;
    }
    for (final it in items) {
      if (it.itemIds.contains(key)) return it;
    }
    return aliasOnly[key];
  }

  /// Touch area id -> the rectangle of what shows it (hotspots on doorways are filled by [withDoorways]).
  final Map<String, TownRect> touchRects;
  final Map<String, ({String doorwayId, List<String> touchIds})> doorHotspots;
  final Map<String, TownRect> hotspotRects;

  /// The same plan with the rectangles of the hotspots that sit on doorways, taken from the bake.
  TownRoomPlan withDoorways(List<TownDoorway> doorways) {
    final rects = Map<String, TownRect>.of(touchRects);
    for (final h in doorHotspots.values) {
      for (final d in doorways) {
        if (d.id != h.doorwayId) continue;
        for (final t in h.touchIds) {
          rects[t] = (
            x: d.x.toDouble(),
            y: d.y.toDouble(),
            w: d.w.toDouble(),
            h: d.h.toDouble(),
          );
        }
      }
    }
    return TownRoomPlan._(
      spec,
      items,
      flagged,
      rects,
      doorHotspots,
      hotspotRects,
      overflowCount,
      aliasOnly,
    );
  }

  /// Resolves [spec] for [layout]. [world] may be null (the pack has not loaded): then nothing is placed, the plan
  /// has no rectangles (empty [touchRects]) and the bundle falls back to the layout's own touch areas until it loads.
  static TownRoomPlan resolve({
    required TownRoomSpec spec,
    required TownRoomLayout layout,
    required TownWorldSpritePack? world,
    Map<String, TownItem> items = const {},
  }) {
    final baked = <TownBakeItem>[];
    final flagged = <TownBakeItem>[];
    final touchRects = <String, TownRect>{};
    final doorHot = <String, ({String doorwayId, List<String> touchIds})>{};
    final hotRects = <String, TownRect>{};
    if (world == null) {
      return TownRoomPlan._(
        spec,
        const [],
        const [],
        touchRects,
        doorHot,
        hotRects,
      );
    }

    Sprite? spriteFor(String id, TownPlacement p) {
      final c = p.crop;
      if (c != null) {
        final whole = world.sprite(id, facing: p.facing);
        return whole == null ? null : _crop(whole, c, p.height ?? 14);
      }
      final size = TownPropCatalog.sizeOf(id, p.facing);
      return world.sprite(
        id,
        facing: p.facing,
        height: p.height ?? (p.width == null ? size.height : null),
        width: p.width ?? (p.height == null ? size.width : null),
      );
    }

    // the authored sprites
    final authored = <TownBakeItem>[];
    final explicitIds = <TownBakeItem, Set<String>>{};
    final claimedBy = <TownBakeItem, String>{};
    final assignedTouch = <TownBakeItem, List<String>>{};
    for (final p in spec.placements) {
      final s = spriteFor(p.spriteId, p);
      if (s == null) continue;
      final it = TownBakeItem(
        sprite: s,
        x: p.x,
        y: p.y,
        surface: p.surface,
        on: p.on,
        cut: p.cut,
        glow: p.glow,
        depthBias: p.depthBias,
        shadow: p.shadow,
        flag: p.flag,
        animation: p.animation,
        spriteId: p.spriteId,
        itemIds: [...p.itemIds, ...TownItemArt.itemsFor(p.spriteId)],
        touchIds: [if (p.touchId != null) p.touchId!],
        times: p.times,
      );
      if (p.flag != null) {
        flagged.add(it);
      } else {
        authored.add(it);
        explicitIds[it] = {...p.itemIds};
      }
    }

    // match the layout's touch areas to what is drawn
    final unmatched = <TownTouchArea>[];
    for (final ta in layout.touchAreas) {
      TownRect? r;
      for (final it in authored) {
        if (it.touchIds.contains(ta.id)) {
          r = it.rect;
          if (ta.itemId != null) claimedBy.putIfAbsent(it, () => ta.itemId!);
          assignedTouch.putIfAbsent(it, () => []).add(ta.id);
          break;
        }
      }
      // a sprite shows one word: the first word to ask takes it (an item named by the spec before an alias of the
      // sprite), the next word gets its own art
      final want = ta.itemId;
      if (r == null && want != null) {
        for (final explicitOnly in const [true, false]) {
          for (final it in authored) {
            final ok = explicitOnly
                ? explicitIds[it]!.contains(want)
                : it.itemIds.contains(want);
            final held = claimedBy[it];
            if (!ok || (held != null && held != want)) continue;
            claimedBy[it] = want;
            assignedTouch.putIfAbsent(it, () => []).add(ta.id);
            r = it.rect;
            break;
          }
          if (r != null) break;
        }
      }
      if (r == null) {
        for (final h in spec.hotspots) {
          if (h.touchId == ta.id ||
              (ta.itemId != null && h.itemIds.contains(ta.itemId))) {
            if (h.doorwayId != null) {
              doorHot[ta.id] = (doorwayId: h.doorwayId!, touchIds: [ta.id]);
              r = (x: 0, y: 0, w: 0, h: 0);
            } else {
              r = (x: h.x, y: h.y, w: h.w, h: h.h);
            }
            break;
          }
        }
      }
      if (r == null) {
        unmatched.add(ta);
      } else {
        touchRects[ta.id] = r;
      }
    }

    // loose things and framed pictures for the rest
    final usedSlots = <int>{};
    final usedFrames = <int>{};
    final byItem = <String, TownRect>{};
    var overflowLoose = 0,
        overflowFrame = 0,
        overflowFrames = 0,
        overflowLoosed = 0;
    final extra = <TownBakeItem>[];
    for (final ta in unmatched) {
      final id = ta.itemId ?? ta.id;
      final known = byItem[id];
      if (known != null) {
        touchRects[ta.id] = known;
        continue;
      }
      var choice = TownItemArt.choose(
        id,
        has: world.contains,
        tags: items[id]?.tags ?? const {},
      );
      if (choice.kind == TownItemArtKind.frame &&
          TownFrameArt.kindOf(id) == TownFrameKind.landscape) {
        final raw = TownRoomArt.classifyProp(
          id: ta.id,
          itemId: ta.itemId,
          item: items[id],
        );
        // a room word in the touch area's id ("bedroom") must not make a bed of an unrelated word: a bed needs the
        // `bed` tag or the whole English word `bed` in an id
        final tokens = '${ta.id}_${id}_${ta.itemId ?? ''}'.toLowerCase().split(
          RegExp('[^a-z]+'),
        );
        final plausible =
            raw != TownPropKind.bed ||
            (items[id]?.tags.contains('bed') ?? false) ||
            tokens.contains('bed');
        final kindSprite = plausible
            ? TownItemSprites.forKindName(raw.name)
            : null;
        if (kindSprite != null && world.contains(kindSprite)) {
          choice = TownItemArtChoice(
            TownItemArtKind.meshy,
            spriteId: kindSprite,
          );
        }
      }
      Sprite? sprite;
      var isFrame =
          choice.kind == TownItemArtKind.frame ||
          choice.kind == TownItemArtKind.hotspot;
      if (choice.kind == TownItemArtKind.meshy) {
        final sid = choice.spriteId!;
        final size = TownPropCatalog.sizeOf(sid);
        sprite = world.sprite(sid, height: size.height, width: size.width);
      } else if (choice.kind == TownItemArtKind.drawn) {
        sprite = choice.drawn;
      }
      if (sprite == null &&
          choice.kind != TownItemArtKind.frame &&
          choice.kind != TownItemArtKind.hotspot) {
        isFrame = true;
      }
      if (isFrame) {
        final fs = choice.drawn ?? TownFrameArt.forItem(id);
        var idx = -1;
        for (var i = 0; i < spec.frames.length; i++) {
          if (!usedFrames.contains(i) &&
              (spec.frames[i].only?.contains(id) ?? false)) {
            idx = i;
            break;
          }
        }
        if (idx < 0) {
          for (var i = 0; i < spec.frames.length; i++) {
            if (!usedFrames.contains(i) && spec.frames[i].only == null) {
              idx = i;
              break;
            }
          }
        }
        late final double fx, hb;
        double? frontY;
        if (idx >= 0) {
          usedFrames.add(idx);
          fx = spec.frames[idx].x;
          hb = spec.frames[idx].hb;
          frontY = spec.frames[idx].y;
        } else {
          // more pictures than places: rows on the back wall's upper band
          final per = math.max(1, ((spec.xr - spec.xl - 16) / 22).floor());
          final row = overflowFrame ~/ per, col = overflowFrame % per;
          fx = spec.xl + 18 + col * 22.0;
          hb = 100.0 + row * 26;
          overflowFrame++;
          overflowFrames++;
        }
        final it = TownBakeItem(
          sprite: fs,
          x: fx,
          y: frontY ?? spec.y0 - hb,
          surface: frontY != null ? 0 : hb,
          onWall: frontY == null,
          cut: false,
          shadow: false,
          touchIds: [ta.id],
          itemIds: [id],
        );
        extra.add(it);
        byItem[id] = it.rect;
        touchRects[ta.id] = it.rect;
      } else {
        var idx = -1;
        for (var i = 0; i < spec.slots.length; i++) {
          if (!usedSlots.contains(i) &&
              (spec.slots[i].only?.contains(id) ?? false)) {
            idx = i;
            break;
          }
        }
        if (idx < 0) {
          for (var i = 0; i < spec.slots.length; i++) {
            if (!usedSlots.contains(i) && spec.slots[i].only == null) {
              idx = i;
              break;
            }
          }
        }
        late final double lx, ly, ls;
        String? on;
        int? cap;
        if (idx >= 0) {
          usedSlots.add(idx);
          final sl = spec.slots[idx];
          lx = sl.x;
          ly = sl.y;
          ls = sl.surface;
          on = sl.on;
          cap = sl.maxH;
        } else {
          final poly = spec.floorPolygon();
          final bottom = poly.map((p) => p.y).reduce(math.max);
          final top = poly.map((p) => p.y).reduce(math.min);
          final left = poly.map((p) => p.x).reduce(math.min);
          lx = left + 30 + (overflowLoose % 7) * 20.0;
          ly = top + (bottom - top) * .62 - (overflowLoose ~/ 7) * 18;
          ls = 0;
          overflowLoose++;
          overflowLoosed++;
        }
        var sp = sprite!;
        if (cap != null && sp.h > cap) {
          final f = cap / sp.h;
          final sc = TownSpriteScaler.scale(
            TownPixels(sp.w, sp.h, sp.px),
            math.max(1, (sp.w * f).round()),
            cap,
          );
          sp = Sprite(sc.w, sc.h, sc.px);
        }
        final it = TownBakeItem(
          sprite: sp,
          x: lx,
          y: ly,
          surface: ls,
          on: on,
          cut: ls == 0,
          shadow: ls == 0,
          spriteId: choice.spriteId,
          touchIds: [ta.id],
          itemIds: [id],
        );
        extra.add(it);
        byItem[id] = it.rect;
        touchRects[ta.id] = it.rect;
      }
    }
    // an authored sprite keeps only the words and touch areas it was assigned (plus the ones the spec names): its
    // alias list must not leak into what a highlight, a cue or a standing check finds
    final aliasOnly = <String, TownBakeItem>{};
    for (final it in authored) {
      final words = <String>{...explicitIds[it]!};
      final held = claimedBy[it];
      if (held != null) words.add(held);
      final fin = it.withWords(words.toList(), [
        ...it.touchIds,
        ...?assignedTouch[it],
      ]);
      baked.add(fin);
      if (held == null) {
        for (final w in it.itemIds) {
          if (!words.contains(w)) aliasOnly.putIfAbsent(w, () => fin);
        }
      }
    }
    baked.addAll(extra);
    for (final h in spec.hotspots) {
      if (h.doorwayId == null) {
        hotRects['${h.x},${h.y}'] = (x: h.x, y: h.y, w: h.w, h: h.h);
      }
    }
    return TownRoomPlan._(
      spec,
      baked,
      flagged,
      touchRects,
      doorHot,
      hotRects,
      overflowFrames + overflowLoosed,
      aliasOnly,
    );
  }

  /// The columns [c] of [whole] (fractions of its width), trimmed to what is opaque, scaled to [height] px tall.
  static Sprite _crop(Sprite whole, (double, double) c, int height) {
    final x0 = (c.$1 * whole.w).round().clamp(0, whole.w);
    final x1 = (c.$2 * whole.w).round().clamp(x0, whole.w);
    var minX = x1, maxX = x0 - 1, minY = whole.h, maxY = -1;
    for (var y = 0; y < whole.h; y++) {
      for (var x = x0; x < x1; x++) {
        if ((whole.px[y * whole.w + x] >> 24) == 0) continue;
        minX = math.min(minX, x);
        maxX = math.max(maxX, x);
        minY = math.min(minY, y);
        maxY = math.max(maxY, y);
      }
    }
    if (maxX < minX) return whole;
    final w = maxX - minX + 1, h = maxY - minY + 1;
    final px = Uint32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        px[y * w + x] = whole.px[(minY + y) * whole.w + minX + x];
      }
    }
    final tw = math.max(1, (w * height / h).round());
    final out = TownSpriteScaler.scale(TownPixels(w, h, px), tw, height);
    return Sprite(out.w, out.h, out.px);
  }
}
