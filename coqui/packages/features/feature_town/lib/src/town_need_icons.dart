import 'dart:math' as math;

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/town_3d_bubbles.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_fx.dart';

/// Pixel-art sprites and floating thought-bubble painter for the 7 wordless
/// house-loop need icons ([RoomNeedIcon]).
abstract final class TownNeedIcons {
  static final Map<RoomNeedIcon, Sprite> _iconCache = {};
  static Sprite? _micIconCache;

  /// Builds (and caches) an 18×18 pixel-art microphone icon for plain turns.
  static Sprite buildMicIconSprite() {
    final hit = _micIconCache;
    if (hit != null) return hit;
    final b = Buf(18, 18);
    // Mic capsule.
    b.rect(7, 3, 4, 7, TownRoomArt.skyHighlight);
    b.rect(8, 4, 2, 5, TownRoomArt.cream);
    // Cradle & stand.
    b.rect(5, 8, 1, 3, TownRoomArt.woodDark);
    b.rect(12, 8, 1, 3, TownRoomArt.woodDark);
    b.rect(6, 11, 6, 1, TownRoomArt.woodDark);
    b.rect(8, 12, 2, 2, TownRoomArt.woodDark);
    b.rect(6, 14, 6, 1, TownRoomArt.woodDark);
    final sprite = b.outline(TownRoomArt.outline).done();
    _micIconCache = sprite;
    return sprite;
  }

  /// Builds (and caches) an 18×18 pixel-art icon for [icon].
  static Sprite buildNeedIconSprite(RoomNeedIcon icon) {
    final hit = _iconCache[icon];
    if (hit != null) return hit;

    final b = Buf(18, 18);
    switch (icon) {
      case RoomNeedIcon.talk:
        b.ell(9, 7.5, 6.8, 5.2, [TownRoomArt.creamShade, TownRoomArt.cream]);
        b.rect(4, 12, 3, 2, TownRoomArt.cream);
        b.px(3, 14, TownRoomArt.creamShade);
        // Rose heart inside the speech bubble.
        b.rect(6, 6, 2, 2, TownRoomArt.rose);
        b.rect(10, 6, 2, 2, TownRoomArt.rose);
        b.rect(6, 7, 6, 2, TownRoomArt.rose);
        b.rect(7, 9, 4, 1, TownRoomArt.rose);
        b.rect(8, 10, 2, 1, TownRoomArt.rose);
      case RoomNeedIcon.thirstWater:
        _drawGlass(
          b,
          fill: TownRoomArt.waterBlue,
          glint: TownRoomArt.waterLight,
        );
      case RoomNeedIcon.thirstJuice:
        _drawGlass(
          b,
          fill: TownRoomArt.juiceOrange,
          glint: TownRoomArt.juiceOrangeLight,
        );
      case RoomNeedIcon.thirstGrey:
        _drawGlass(
          b,
          fill: TownRoomArt.ceramicShade,
          glint: TownRoomArt.ceramic,
        );
      case RoomNeedIcon.hungry:
        // Fork on the left.
        b.rect(2, 4, 1, 3, TownRoomArt.ceramicShade);
        b.rect(4, 4, 1, 3, TownRoomArt.ceramicShade);
        b.rect(2, 7, 3, 2, TownRoomArt.creamShade);
        b.rect(3, 9, 1, 6, TownRoomArt.ceramicShade);
        // Ceramic plate on the right.
        b.ell(11, 9, 5.2, 5.2, [TownRoomArt.ceramicShade, TownRoomArt.cream]);
        b.ell(11, 9, 3.0, 3.0, [TownRoomArt.ceramic, TownRoomArt.creamShade]);
      case RoomNeedIcon.tired:
        // Warm sleepy face with closed eyes and an open yawning mouth.
        b.ell(9, 9, 6.4, 6.4, [TownRoomArt.amber, TownRoomArt.amberSoft]);
        b.rect(5, 7, 3, 1, TownRoomArt.woodDark);
        b.rect(10, 7, 3, 1, TownRoomArt.woodDark);
        b.px(5, 6, TownRoomArt.woodDark);
        b.px(12, 6, TownRoomArt.woodDark);
        b.ell(9, 12, 2.2, 2.2, [TownRoomArt.woodDark, TownRoomArt.rose]);
      case RoomNeedIcon.messy:
        // Tipped cup spilling blue droplets + 2 clean dust/sparkle pips.
        b.rect(4, 5, 5, 3, TownRoomArt.ceramicShade);
        b.rect(5, 6, 4, 2, TownRoomArt.cream);
        b.rect(7, 7, 3, 4, TownRoomArt.ceramicShade);
        b.rect(7, 8, 2, 2, TownRoomArt.cream);
        b.rect(9, 12, 5, 2, TownRoomArt.waterBlue);
        b.rect(10, 12, 3, 1, TownRoomArt.waterLight);
        b.rect(12, 9, 2, 2, TownRoomArt.waterLight);
        b.rect(13, 4, 2, 2, TownRoomArt.creamShade);
        b.rect(4, 12, 2, 2, TownRoomArt.creamShade);
    }
    final sprite = b.outline(TownRoomArt.outline).done();
    _iconCache[icon] = sprite;
    return sprite;
  }

  static void _drawGlass(Buf b, {required int fill, required int glint}) {
    b.rect(5, 3, 8, 12, TownRoomArt.creamShade);
    b.rect(6, 4, 6, 10, TownRoomArt.cream);
    b.rect(6, 7, 6, 7, fill);
    b.rect(6, 7, 6, 1, glint);
    b.px(7, 8, glint);
  }

  /// Wraps [icon] in a floating thought-cloud badge scaled by [scale].
  static Sprite buildFloatingNeedBadge(RoomNeedIcon icon, {int scale = 3}) =>
      Town3dBubbles.buildThoughtBubbleSprite(
        itemIcon: buildNeedIconSprite(icon),
        scale: scale,
      );

  /// Paints the single active [cue] centered directly above [targetRect].
  static void paintActiveNeedCue(
    PpEngine engine, {
    required RoomNeedCue cue,
    void Function(TownPicRect)? onBounds,
    List<TownPicRect> avoid = const [],
    required TownPicRect? targetRect,
    required int animTick,
    int scale = 3,
  }) => _paintBadgeAbove(
    engine,
    badge: buildFloatingNeedBadge(cue.icon, scale: scale),
    onBounds: onBounds,
    avoid: avoid,
    targetRect: targetRect,
    animTick: animTick,
    scale: scale,
  );

  /// Paints an empty thought bubble containing a mic icon over the kid.
  static void paintKidMicBubble(
    PpEngine engine, {
    required TownPicRect? targetRect,
    required int animTick,
    int scale = 3,
  }) => _paintBadgeAbove(
    engine,
    badge: Town3dBubbles.buildThoughtBubbleSprite(
      itemIcon: buildMicIconSprite(),
      scale: scale,
    ),
    targetRect: targetRect,
    animTick: animTick,
    scale: scale,
  );

  /// Paints [cue] when present, otherwise the empty kid mic thought bubble.
  static void paintRoomCueOrMic(
    PpEngine engine, {
    required RoomNeedCue? cue,
    required TownPicRect? targetRect,
    required int animTick,
  }) => cue != null
      ? paintActiveNeedCue(
          engine,
          cue: cue,
          targetRect: targetRect,
          animTick: animTick,
          scale: 1,
        )
      : paintKidMicBubble(
          engine,
          targetRect: targetRect,
          animTick: animTick,
          scale: 1,
        );

  static void _paintBadgeAbove(
    PpEngine engine, {
    required Sprite badge,
    void Function(TownPicRect)? onBounds,
    List<TownPicRect> avoid = const [],
    required TownPicRect? targetRect,
    required int animTick,
    required int scale,
  }) {
    if (targetRect == null) return;
    final bob = animTick == 0
        ? 0.0
        : const [0, -1, -2, -1][(animTick ~/ 3) % 4] * scale.toDouble();
    final bx = TownRoomArt.clampDouble(
      targetRect.x + targetRect.w * 0.5 - badge.w * 0.5,
      2.0,
      math.max(2.0, (engine.W - badge.w - 2).toDouble()),
    );
    final by = TownRoomArt.clampDouble(
      targetRect.y - badge.h - 14.0 + bob,
      2.0,
      math.max(2.0, (engine.H - badge.h - 2).toDouble()),
    );
    final bounds = placeBadge(
      bx,
      by,
      badge.w.toDouble(),
      badge.h.toDouble(),
      engine.W.toDouble(),
      engine.H.toDouble(),
      avoid,
    );
    onBounds?.call(bounds);
    TownRoomFx.blit(engine, badge, bounds.x.round(), bounds.y.round());
  }

  static TownPicRect placeBadge(
    double x,
    double y,
    double w,
    double h,
    double width,
    double height,
    List<TownPicRect> avoid,
  ) {
    for (final dy in [0.0, -h, h]) {
      for (final dx in [0.0, -w, w, -w * 1.5, w * 1.5]) {
        final px = (x + dx).clamp(2.0, math.max(2.0, width - w - 2));
        final py = (y + dy).clamp(2.0, math.max(2.0, height - h - 2));
        if (!avoid.any(
          (a) =>
              px < a.x + a.w &&
              px + w > a.x &&
              py < a.y + a.h * .4 &&
              py + h > a.y,
        )) {
          return (x: px.toDouble(), y: py.toDouble(), w: w, h: h);
        }
      }
    }
    return (x: x, y: y, w: w, h: h);
  }
}
