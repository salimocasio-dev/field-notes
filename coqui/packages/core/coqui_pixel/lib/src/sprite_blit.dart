import 'dart:math' as math;

import 'package:coqui_pixel/src/pp_engine.dart';
import 'package:coqui_pixel/src/sprite.dart';

/// Blits [sprite] directly into [engine]'s `pix` (and `zb` when [depth] is given) at top-left `([x], [y])`.
void blitSpriteToEngine(
  PpEngine engine,
  Sprite sprite,
  int x,
  int y, {
  int alpha = 255,
  double? depth,
  bool flipX = false,
}) {
  final layerAlpha = alpha < 0 ? 0 : (alpha > 255 ? 255 : alpha);
  if (layerAlpha == 0 || sprite.w <= 0 || sprite.h <= 0) return;

  final w = engine.W;
  final h = engine.H;
  final xStart = math.max(0, x);
  final xEnd = math.min(w, x + sprite.w);
  final yStart = math.max(0, y);
  final yEnd = math.min(h, y + sprite.h);
  if (xStart >= xEnd || yStart >= yEnd) return;

  final pix = engine.pix;
  final zb = engine.zb;
  final srcPx = sprite.px;
  final sw = sprite.w;
  final hasDepth = depth != null;
  final dVal = depth ?? 0.0;

  for (var dy = yStart; dy < yEnd; dy++) {
    final sy = dy - y;
    final srcRow = sy * sw;
    final dstRow = dy * w;
    for (var dx = xStart; dx < xEnd; dx++) {
      final sx = flipX ? (sw - 1 - (dx - x)) : (dx - x);
      final src = srcPx[srcRow + sx];
      final srcA = (src >> 24) & 0xFF;
      if (srcA == 0) continue;

      final sa = layerAlpha == 255 ? srcA : (srcA * layerAlpha + 127) ~/ 255;
      if (sa == 0) continue;

      final dstIdx = dstRow + dx;
      if (hasDepth) {
        if (dVal <= zb[dstIdx]) continue;
        zb[dstIdx] = dVal;
      }

      if (sa == 255) {
        pix[dstIdx] = (0xFF000000 | (src & 0x00FFFFFF)) & 0xFFFFFFFF;
        continue;
      }

      final sr = src & 0xFF;
      final sg = (src >> 8) & 0xFF;
      final sb = (src >> 16) & 0xFF;
      final dst = pix[dstIdx];
      final da = (dst >> 24) & 0xFF;
      if (da == 0) {
        pix[dstIdx] = ((sa << 24) | (src & 0x00FFFFFF)) & 0xFFFFFFFF;
      } else if (da == 255) {
        final inv = 255 - sa;
        final r = (sr * sa + (dst & 0xFF) * inv + 127) ~/ 255;
        final g = (sg * sa + ((dst >> 8) & 0xFF) * inv + 127) ~/ 255;
        final b = (sb * sa + ((dst >> 16) & 0xFF) * inv + 127) ~/ 255;
        pix[dstIdx] = (0xFF000000 | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
      } else {
        final inv = 255 - sa;
        final daScaled = (da * inv + 127) ~/ 255;
        final oa = sa + daScaled;
        if (oa <= 0) {
          pix[dstIdx] = 0;
          continue;
        }
        final half = oa >> 1;
        final r = math.min(
          255,
          (sr * sa + (dst & 0xFF) * daScaled + half) ~/ oa,
        );
        final g = math.min(
          255,
          (sg * sa + ((dst >> 8) & 0xFF) * daScaled + half) ~/ oa,
        );
        final b = math.min(
          255,
          (sb * sa + ((dst >> 16) & 0xFF) * daScaled + half) ~/ oa,
        );
        pix[dstIdx] = ((oa << 24) | (b << 16) | (g << 8) | r) & 0xFFFFFFFF;
      }
    }
  }
}
