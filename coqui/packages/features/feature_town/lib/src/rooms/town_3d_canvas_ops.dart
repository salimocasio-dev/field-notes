import 'dart:typed_data';
import 'dart:ui' show Color, Offset, Rect;

import 'package:feature_town/src/town_sprite.dart' show Sprite;

/// Rendering layer buckets for a 3D Town room scene.
enum Town3dDrawLayer { slab, floor, shadow, backWall, interior, overlay }

/// Cached CPU-sampled UV texture for custom patterned `planeFace` surfaces.
final class Town3dUvTexture {
  const Town3dUvTexture({
    required this.key,
    required this.width,
    required this.height,
    required this.pixels,
  });

  final String key;
  final int width;
  final int height;
  final Uint32List pixels;
}

/// Base GPU canvas draw operation with camera-space AABB and screen bounds
/// for deterministic isometric topological sorting.
sealed class Town3dDrawOp {
  const Town3dDrawOp({
    required this.layer,
    required this.minCx,
    required this.maxCx,
    required this.minCy,
    required this.maxCy,
    required this.minZ,
    required this.maxZ,
    required this.minSx,
    required this.maxSx,
    required this.minSy,
    required this.maxSy,
    required this.sortDepth,
    required this.order,
  });

  final Town3dDrawLayer layer;
  final double minCx, maxCx, minCy, maxCy, minZ, maxZ;
  final double minSx, maxSx, minSy, maxSy;
  final double sortDepth;
  final int order;
}

/// Smooth anti-aliased solid or 2-stop linear-gradient quad.
final class Town3dQuadOp extends Town3dDrawOp {
  const Town3dQuadOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.p0,
    required this.p1,
    required this.p2,
    required this.p3,
    this.color,
    this.gradientColors,
    this.gradStart,
    this.gradEnd,
  });

  final Offset p0, p1, p2, p3;
  final Color? color;
  final List<Color>? gradientColors;
  final Offset? gradStart;
  final Offset? gradEnd;
}

/// Pure GPU vector floor with checkerboard tiles or outdoor stone path.
final class Town3dTiledFloorOp extends Town3dDrawOp {
  const Town3dTiledFloorOp({
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.floorCorners,
    required this.baseColor,
    required this.overlays,
    this.groutLines = const [],
    this.groutColor,
    this.groutWidth = 0.9,
  }) : super(layer: Town3dDrawLayer.floor);

  final List<Offset> floorCorners;
  final Color baseColor;
  final List<({List<Offset> corners, Color color})> overlays;
  final List<({Offset a, Offset b})> groutLines;
  final Color? groutColor;
  final double groutWidth;
}

/// Three camera-facing anti-aliased isometric quads (top, sideA, sideB).
final class Town3dBoxOp extends Town3dDrawOp {
  const Town3dBoxOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    this.topQuad,
    this.sideAQuad,
    this.sideBQuad,
    required this.topColor,
    required this.sideAColor,
    required this.sideBColor,
  });

  final List<Offset>? topQuad;
  final List<Offset>? sideAQuad;
  final List<Offset>? sideBQuad;
  final Color topColor;
  final Color sideAColor;
  final Color sideBColor;
}

/// Smooth anti-aliased GPU cylinder with oval top and 3-stop horizontal gradient.
final class Town3dDrumOp extends Town3dDrawOp {
  const Town3dDrumOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.topCenter,
    required this.botCenter,
    required this.rx,
    required this.ry,
    required this.topColor,
    required this.sideGradientColors,
  });

  final Offset topCenter;
  final Offset botCenter;
  final double rx;
  final double ry;
  final Color topColor;
  final List<Color> sideGradientColors;
}

/// Smooth anti-aliased GPU sphere with off-center specular radial gradient.
final class Town3dSphereOp extends Town3dDrawOp {
  const Town3dSphereOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.center,
    required this.radius,
    required this.gradientColors,
    this.stops,
  });

  final Offset center;
  final double radius;
  final List<Color> gradientColors;
  final List<double>? stops;
}

/// Smooth elliptical radial-gradient soft shadow on floor or elevated surface.
final class Town3dShadowOvalOp extends Town3dDrawOp {
  const Town3dShadowOvalOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.center,
    required this.rx,
    required this.ry,
    required this.strength,
    this.sprite,
  });

  final Offset center;
  final double rx;
  final double ry;
  final double strength;
  final Town3dSpriteOp? sprite;
}

/// Soft-edged projected directional polygon shadow on the floor.
final class Town3dShadowPolyOp extends Town3dDrawOp {
  const Town3dShadowPolyOp({
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.corners,
    required this.strength,
    this.blurSigma = 4.0,
    this.gradStart,
    this.gradEnd,
  }) : super(layer: Town3dDrawLayer.shadow);

  final List<Offset> corners;
  final double strength;
  final double blurSigma;
  final Offset? gradStart;
  final Offset? gradEnd;
}

/// Custom patterned parallelogram textured via 2D affine transform.
final class Town3dTexturedQuadOp extends Town3dDrawOp {
  const Town3dTexturedQuadOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.texture,
    required this.s0,
    required this.s1,
    required this.s2,
  });

  final Town3dUvTexture texture;
  final Offset s0, s1, s2;
}

/// HD angled prop, character, or window-guest sprite drawn via GPU cache.
final class Town3dSpriteOp extends Town3dDrawOp {
  const Town3dSpriteOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.cacheKey,
    required this.sprite,
    required this.sx,
    required this.sy,
    required this.anchorX,
    required this.anchorY,
    required this.dstW,
    required this.dstH,
    this.alpha = 255,
    this.flipX = false,
    this.clipQuad,
    this.srcRect,
    this.verticalStretch,
    this.sortAtFoot = false,
    this.slotKey,
  });

  final String cacheKey;
  final Sprite sprite;
  final double sx, sy, anchorX, anchorY, dstW, dstH;
  final int alpha;
  final bool flipX;
  final List<Offset>? clipQuad;
  final Rect? srcRect;

  /// Source and destination fractions at the start of a stretched lower band.
  final ({double source, double destination})? verticalStretch;
  final bool sortAtFoot;

  /// Optional semantic slot identity (e.g. `'actor:player'`, `'prop:chair'`)
  /// used to partition the GPU image cache and retain a fallback frame while
  /// new animation frames decode asynchronously.
  final String? slotKey;
}

/// Soft radial light pool overlay.
final class Town3dLightPoolOp extends Town3dDrawOp {
  const Town3dLightPoolOp({
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.center,
    required this.rx,
    required this.ry,
    required this.color,
    required this.strength,
  }) : super(layer: Town3dDrawLayer.overlay);

  final Offset center;
  final double rx;
  final double ry;
  final Color color;
  final double strength;
}

/// Smooth rising steam puffs above a stove or hot pot.
final class Town3dSteamOp extends Town3dDrawOp {
  const Town3dSteamOp({
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.cx,
    required this.topY,
    required this.animTime,
    this.scale = 1.0,
  }) : super(layer: Town3dDrawLayer.overlay);

  final double cx;
  final double topY;
  final double animTime;
  final double scale;
}

/// Smooth spinning electric fan blades.
final class Town3dFanBladesOp extends Town3dDrawOp {
  const Town3dFanBladesOp({
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.cx,
    required this.cy,
    required this.len,
    required this.angle,
  }) : super(layer: Town3dDrawLayer.overlay);

  final double cx;
  final double cy;
  final double len;
  final double angle;
}

/// Animated water surface sparkles inside a fountain or basin.
final class Town3dWaterGlintsOp extends Town3dDrawOp {
  const Town3dWaterGlintsOp({
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.animTime,
  }) : super(layer: Town3dDrawLayer.overlay);

  final double x, y, w, h, animTime;
}

/// Smooth water droplet / soap sud oval in 3D space (e.g. bathroom sink/shower).
final class Town3dWaterDropOp extends Town3dDrawOp {
  const Town3dWaterDropOp({
    required super.layer,
    required super.minCx,
    required super.maxCx,
    required super.minCy,
    required super.maxCy,
    required super.minZ,
    required super.maxZ,
    required super.minSx,
    required super.maxSx,
    required super.minSy,
    required super.maxSy,
    required super.sortDepth,
    required super.order,
    required this.center,
    required this.rx,
    required this.ry,
    required this.color,
    this.highlightColor,
  });

  final Offset center;
  final double rx;
  final double ry;
  final Color color;
  final Color? highlightColor;
}

/// Room-wide multiplicative RGB dim (e.g. power outage).
final class Town3dDimOp extends Town3dDrawOp {
  const Town3dDimOp({
    required super.order,
    required this.r,
    required this.g,
    required this.b,
  }) : super(
         layer: Town3dDrawLayer.overlay,
         minCx: 0,
         maxCx: 0,
         minCy: 0,
         maxCy: 0,
         minZ: 0,
         maxZ: 0,
         minSx: 0,
         maxSx: 0,
         minSy: 0,
         maxSy: 0,
         sortDepth: 0,
       );

  final double r;
  final double g;
  final double b;
}
