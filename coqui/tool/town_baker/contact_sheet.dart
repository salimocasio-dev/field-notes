import 'dart:math' as math;
import 'dart:typed_data';

import 'palette.dart';
import 'png_codec.dart';
import 'rasterizer.dart';
import 'skeleton.dart';

class BakedFrameData {
  const BakedFrameData({required this.indices, required this.anchors});

  final Uint8List indices;
  final FrameAnchors anchors;
}

class BakedAssetData {
  const BakedAssetData({
    required this.id,
    required this.category,
    required this.cellWidth,
    required this.cellHeight,
    required this.directions,
    required this.paletteRgba,
    required this.frames,
    this.hairBackFrames,
    this.hairFrontFrames,
    this.sourceInnerRadius = 0.136,
    this.adultHeadScale = 1.0,
    this.childHeadScale = 1.0,
  });

  final String id;
  final AssetCategory category;
  final int cellWidth;
  final int cellHeight;
  final List<BakeDirection> directions;
  final List<int> paletteRgba;

  /// Keyed by pose id -> direction -> frame list.
  final Map<String, Map<BakeDirection, List<BakedFrameData>>> frames;

  /// Present when [category] == AssetCategory.hair.
  final Map<BakeDirection, BakedFrameData>? hairBackFrames;
  final Map<BakeDirection, BakedFrameData>? hairFrontFrames;

  final double sourceInnerRadius;
  final double adultHeadScale;
  final double childHeadScale;
}

class RgbaCanvas {
  RgbaCanvas(this.width, this.height, {int bgColor = 0})
    : pixels = Uint8List(width * height * 4) {
    if (bgColor != 0) {
      final r = rgbaR(bgColor);
      final g = rgbaG(bgColor);
      final b = rgbaB(bgColor);
      final a = rgbaA(bgColor);
      for (var i = 0; i < pixels.length; i += 4) {
        pixels[i] = r;
        pixels[i + 1] = g;
        pixels[i + 2] = b;
        pixels[i + 3] = a;
      }
    }
  }

  final int width;
  final int height;
  final Uint8List pixels;

  void fillRect(int x, int y, int w, int h, int color) {
    final r = rgbaR(color);
    final g = rgbaG(color);
    final b = rgbaB(color);
    final a = rgbaA(color);
    final x0 = math.max(0, x);
    final y0 = math.max(0, y);
    final x1 = math.min(width, x + w);
    final y1 = math.min(height, y + h);
    for (var py = y0; py < y1; py++) {
      for (var px = x0; px < x1; px++) {
        blendPixel(px, py, r, g, b, a);
      }
    }
  }

  void blendPixel(int x, int y, int sr, int sg, int sb, int sa) {
    if (x < 0 || x >= width || y < 0 || y >= height || sa == 0) return;
    final i = (y * width + x) * 4;
    if (sa == 255) {
      pixels[i] = sr;
      pixels[i + 1] = sg;
      pixels[i + 2] = sb;
      pixels[i + 3] = 255;
      return;
    }
    final invA = 255 - sa;
    pixels[i] = ((sr * sa + pixels[i] * invA) ~/ 255).clamp(0, 255);
    pixels[i + 1] = ((sg * sa + pixels[i + 1] * invA) ~/ 255).clamp(0, 255);
    pixels[i + 2] = ((sb * sa + pixels[i + 2] * invA) ~/ 255).clamp(0, 255);
    pixels[i + 3] = math.min(255, sa + ((pixels[i + 3] * invA) ~/ 255));
  }

  void blitIndexedScaled(
    Uint8List indices,
    int srcW,
    int srcH,
    List<int> paletteRgba,
    int dstX,
    int dstY,
    int scale,
  ) {
    for (var sy = 0; sy < srcH; sy++) {
      for (var sx = 0; sx < srcW; sx++) {
        final idx = indices[sy * srcW + sx];
        if (idx == 0) continue;
        final c = idx < paletteRgba.length ? paletteRgba[idx] : 0;
        final cr = rgbaR(c);
        final cg = rgbaG(c);
        final cb = rgbaB(c);
        final ca = rgbaA(c);
        if (ca == 0) continue;
        for (var dy = 0; dy < scale; dy++) {
          for (var dx = 0; dx < scale; dx++) {
            blendPixel(
              dstX + sx * scale + dx,
              dstY + sy * scale + dy,
              cr,
              cg,
              cb,
              ca,
            );
          }
        }
      }
    }
  }

  void drawText(String text, int x, int y, int color, {int scale = 1}) {
    final upper = text.toUpperCase();
    final r = rgbaR(color);
    final g = rgbaG(color);
    final b = rgbaB(color);
    final a = rgbaA(color);
    var cursorX = x;
    for (var ci = 0; ci < upper.length; ci++) {
      final glyph = _font5x7[upper[ci]] ?? _font5x7[' ']!;
      for (var row = 0; row < 7; row++) {
        final bits = glyph[row];
        for (var col = 0; col < 5; col++) {
          if ((bits & (1 << (4 - col))) != 0) {
            for (var sy = 0; sy < scale; sy++) {
              for (var sx = 0; sx < scale; sx++) {
                blendPixel(
                  cursorX + col * scale + sx,
                  y + row * scale + sy,
                  r,
                  g,
                  b,
                  a,
                );
              }
            }
          }
        }
      }
      cursorX += 6 * scale;
    }
  }
}

/// Composites an indexed [overlay] onto a [dstW]x[dstH] RGBA buffer aligned via Head anchor.
void compositeHeadOverlay({
  required Uint8List dstRgba,
  required int dstW,
  required int dstH,
  required FrameAnchors bodyAnchors,
  required BakedFrameData overlay,
  required int overlayW,
  required int overlayH,
  required List<int> overlayPalette,
}) {
  final srcR = math.max(1.0, overlay.anchors.headRadiusPx);
  final dstR = math.max(1.0, bodyAnchors.headRadiusPx);
  final scale = dstR / srcR;

  final hx = bodyAnchors.head.x;
  final hy = bodyAnchors.head.y;
  final ox = overlay.anchors.head.x;
  final oy = overlay.anchors.head.y;

  for (var py = 0; py < dstH; py++) {
    final sy = ((py - hy) / scale + oy).round();
    if (sy < 0 || sy >= overlayH) continue;
    for (var px = 0; px < dstW; px++) {
      final sx = ((px - hx) / scale + ox).round();
      if (sx < 0 || sx >= overlayW) continue;
      final idx = overlay.indices[sy * overlayW + sx];
      if (idx == 0) continue;
      final c = idx < overlayPalette.length ? overlayPalette[idx] : 0;
      final sa = rgbaA(c);
      if (sa == 0) continue;
      final sr = rgbaR(c);
      final sg = rgbaG(c);
      final sb = rgbaB(c);
      final di = (py * dstW + px) * 4;
      if (sa == 255) {
        dstRgba[di] = sr;
        dstRgba[di + 1] = sg;
        dstRgba[di + 2] = sb;
        dstRgba[di + 3] = 255;
      } else {
        final invA = 255 - sa;
        dstRgba[di] = ((sr * sa + dstRgba[di] * invA) ~/ 255).clamp(0, 255);
        dstRgba[di + 1] = ((sg * sa + dstRgba[di + 1] * invA) ~/ 255).clamp(
          0,
          255,
        );
        dstRgba[di + 2] = ((sb * sa + dstRgba[di + 2] * invA) ~/ 255).clamp(
          0,
          255,
        );
        dstRgba[di + 3] = math.min(255, sa + ((dstRgba[di + 3] * invA) ~/ 255));
      }
    }
  }
}

/// Renders [body] + optional [hairBack]/[hairFront]/[glasses]/[helmet] into one RGBA cell.
Uint8List composeCharacterCell({
  required BakedFrameData bodyFrame,
  required int cellW,
  required int cellH,
  required List<int> bodyPalette,
  BakeDirection direction = BakeDirection.front,
  BakedFrameData? hairBack,
  BakedFrameData? hairFront,
  List<int>? hairPalette,
  int? hairW,
  int? hairH,
  BakedFrameData? glasses,
  List<int>? glassesPalette,
  int? glassesW,
  int? glassesH,
  BakedFrameData? helmet,
  List<int>? helmetPalette,
  int? helmetW,
  int? helmetH,
}) {
  final out = Uint8List(cellW * cellH * 4);
  if (direction == BakeDirection.back &&
      glasses != null &&
      glassesPalette != null &&
      glassesW != null &&
      glassesH != null) {
    compositeHeadOverlay(
      dstRgba: out,
      dstW: cellW,
      dstH: cellH,
      bodyAnchors: bodyFrame.anchors,
      overlay: glasses,
      overlayW: glassesW,
      overlayH: glassesH,
      overlayPalette: glassesPalette,
    );
  }
  if (hairBack != null &&
      hairPalette != null &&
      hairW != null &&
      hairH != null) {
    compositeHeadOverlay(
      dstRgba: out,
      dstW: cellW,
      dstH: cellH,
      bodyAnchors: bodyFrame.anchors,
      overlay: hairBack,
      overlayW: hairW,
      overlayH: hairH,
      overlayPalette: hairPalette,
    );
  }

  // Blend body over hairBack.
  final bodyRgba = materializeIndexedRgba(bodyFrame.indices, bodyPalette);
  for (var i = 0; i < cellW * cellH; i++) {
    final o = i * 4;
    final sa = bodyRgba[o + 3];
    if (sa == 0) continue;
    if (sa == 255) {
      out[o] = bodyRgba[o];
      out[o + 1] = bodyRgba[o + 1];
      out[o + 2] = bodyRgba[o + 2];
      out[o + 3] = 255;
    } else {
      final invA = 255 - sa;
      out[o] = ((bodyRgba[o] * sa + out[o] * invA) ~/ 255).clamp(0, 255);
      out[o + 1] = ((bodyRgba[o + 1] * sa + out[o + 1] * invA) ~/ 255).clamp(
        0,
        255,
      );
      out[o + 2] = ((bodyRgba[o + 2] * sa + out[o + 2] * invA) ~/ 255).clamp(
        0,
        255,
      );
      out[o + 3] = math.min(255, sa + ((out[o + 3] * invA) ~/ 255));
    }
  }

  if (hairFront != null &&
      hairPalette != null &&
      hairW != null &&
      hairH != null) {
    compositeHeadOverlay(
      dstRgba: out,
      dstW: cellW,
      dstH: cellH,
      bodyAnchors: bodyFrame.anchors,
      overlay: hairFront,
      overlayW: hairW,
      overlayH: hairH,
      overlayPalette: hairPalette,
    );
  }
  if (direction != BakeDirection.back &&
      glasses != null &&
      glassesPalette != null &&
      glassesW != null &&
      glassesH != null) {
    compositeHeadOverlay(
      dstRgba: out,
      dstW: cellW,
      dstH: cellH,
      bodyAnchors: bodyFrame.anchors,
      overlay: glasses,
      overlayW: glassesW,
      overlayH: glassesH,
      overlayPalette: glassesPalette,
    );
  }
  if (helmet != null &&
      helmetPalette != null &&
      helmetW != null &&
      helmetH != null) {
    compositeHeadOverlay(
      dstRgba: out,
      dstW: cellW,
      dstH: cellH,
      bodyAnchors: bodyFrame.anchors,
      overlay: helmet,
      overlayW: helmetW,
      overlayH: helmetH,
      overlayPalette: helmetPalette,
    );
  }
  return out;
}

Uint8List buildPosesContactSheet(BakedAssetData body) {
  const dirs = [BakeDirection.front, BakeDirection.right, BakeDirection.back];
  const scale = 2;
  final cellW = body.cellWidth * scale;
  final cellH = body.cellHeight * scale;
  const labelW = 112;
  const headerH = 40;
  const pad = 8;

  final rows = TownPoseId.values.length;
  final totalW = labelW + dirs.length * (cellW + pad) + pad;
  final totalH = headerH + rows * (cellH + pad) + pad;

  final canvas = RgbaCanvas(totalW, totalH, bgColor: rgba(24, 26, 36, 255));
  canvas.drawText(
    'POSES: ${body.id}',
    pad,
    8,
    rgba(240, 240, 248, 255),
    scale: 2,
  );
  for (var di = 0; di < dirs.length; di++) {
    final cx = labelW + di * (cellW + pad) + 12;
    canvas.drawText(
      dirs[di].id.toUpperCase(),
      cx,
      headerH - 12,
      rgba(180, 195, 220, 255),
    );
  }

  for (var ri = 0; ri < rows; ri++) {
    final pose = TownPoseId.values[ri];
    final ry = headerH + ri * (cellH + pad);
    canvas.fillRect(pad, ry, labelW - pad * 2, cellH, rgba(34, 38, 52, 255));
    canvas.drawText(
      pose.id.toUpperCase(),
      pad + 6,
      ry + cellH ~/ 2 - 4,
      rgba(230, 234, 245, 255),
    );

    final poseMap = body.frames[pose.id];
    for (var di = 0; di < dirs.length; di++) {
      final dir = dirs[di];
      final cx = labelW + di * (cellW + pad);
      canvas.fillRect(cx, ry, cellW, cellH, rgba(42, 46, 62, 255));
      final frameList = poseMap?[dir];
      if (frameList != null && frameList.isNotEmpty) {
        final frameIdx = pose == TownPoseId.walk || pose == TownPoseId.run
            ? math.min(1, frameList.length - 1)
            : 0;
        canvas.blitIndexedScaled(
          frameList[frameIdx].indices,
          body.cellWidth,
          body.cellHeight,
          body.paletteRgba,
          cx,
          ry,
          scale,
        );
      }
    }
  }

  return encodeRgbaPng(totalW, totalH, canvas.pixels);
}

Uint8List buildHairGearAlignmentSheet({
  required List<BakedAssetData> bodies,
  BakedAssetData? hair,
  BakedAssetData? glasses,
  BakedAssetData? helmet,
}) {
  const dirs = [BakeDirection.front, BakeDirection.right, BakeDirection.back];
  const scale = 2;
  const headerH = 38;
  const pad = 8;
  const labelW = 136;

  final selectedBodies = bodies.take(2).toList();
  final colDefs = [
    'BODY',
    if (hair != null) 'BODY+HAIR',
    if (hair != null && glasses != null) '+GLASSES',
    if (helmet != null) '+HELMET',
  ];

  final cellW =
      (selectedBodies.isNotEmpty ? selectedBodies.first.cellWidth : 48) * scale;
  final cellH =
      (selectedBodies.isNotEmpty ? selectedBodies.first.cellHeight : 64) *
      scale;

  final totalRows = math.max(1, selectedBodies.length) * dirs.length;
  final totalW = labelW + colDefs.length * (cellW + pad) + pad;
  final totalH = headerH + totalRows * (cellH + pad) + pad;

  final canvas = RgbaCanvas(totalW, totalH, bgColor: rgba(24, 26, 36, 255));
  canvas.drawText(
    'HAIR & GEAR ALIGNMENT',
    pad,
    8,
    rgba(240, 240, 248, 255),
    scale: 2,
  );
  for (var ci = 0; ci < colDefs.length; ci++) {
    canvas.drawText(
      colDefs[ci],
      labelW + ci * (cellW + pad) + 4,
      headerH - 12,
      rgba(180, 195, 220, 255),
    );
  }

  var row = 0;
  for (final body in selectedBodies) {
    final idleMap = body.frames[TownPoseId.idle.id];
    for (final dir in dirs) {
      final ry = headerH + row * (cellH + pad);
      canvas.fillRect(pad, ry, labelW - pad * 2, cellH, rgba(34, 38, 52, 255));
      canvas.drawText(
        body.id.replaceFirst('body_', '').toUpperCase(),
        pad + 6,
        ry + 18,
        rgba(230, 234, 245, 255),
      );
      canvas.drawText(
        dir.id.toUpperCase(),
        pad + 6,
        ry + 32,
        rgba(155, 195, 235, 255),
      );

      final bodyFrame = idleMap?[dir]?.first;
      if (bodyFrame != null) {
        final hBack = hair?.hairBackFrames?[dir];
        final hFront = hair?.hairFrontFrames?[dir];
        final gFrame = glasses?.frames['default']?[dir]?.first;
        final mFrame = helmet?.frames['default']?[dir]?.first;

        final combos = <Uint8List>[
          composeCharacterCell(
            bodyFrame: bodyFrame,
            cellW: body.cellWidth,
            cellH: body.cellHeight,
            bodyPalette: body.paletteRgba,
            direction: dir,
          ),
          if (hair != null)
            composeCharacterCell(
              bodyFrame: bodyFrame,
              cellW: body.cellWidth,
              cellH: body.cellHeight,
              bodyPalette: body.paletteRgba,
              direction: dir,
              hairBack: hBack,
              hairFront: hFront,
              hairPalette: hair.paletteRgba,
              hairW: hair.cellWidth,
              hairH: hair.cellHeight,
            ),
          if (hair != null && glasses != null)
            composeCharacterCell(
              bodyFrame: bodyFrame,
              cellW: body.cellWidth,
              cellH: body.cellHeight,
              bodyPalette: body.paletteRgba,
              direction: dir,
              hairBack: hBack,
              hairFront: hFront,
              hairPalette: hair.paletteRgba,
              hairW: hair.cellWidth,
              hairH: hair.cellHeight,
              glasses: gFrame,
              glassesPalette: glasses.paletteRgba,
              glassesW: glasses.cellWidth,
              glassesH: glasses.cellHeight,
            ),
          if (helmet != null)
            composeCharacterCell(
              bodyFrame: bodyFrame,
              cellW: body.cellWidth,
              cellH: body.cellHeight,
              bodyPalette: body.paletteRgba,
              direction: dir,
              helmet: mFrame,
              helmetPalette: helmet.paletteRgba,
              helmetW: helmet.cellWidth,
              helmetH: helmet.cellHeight,
            ),
        ];

        for (var ci = 0; ci < combos.length; ci++) {
          final cx = labelW + ci * (cellW + pad);
          canvas.fillRect(cx, ry, cellW, cellH, rgba(46, 52, 70, 255));
          final rgbaBuf = combos[ci];
          for (var py = 0; py < body.cellHeight; py++) {
            for (var px = 0; px < body.cellWidth; px++) {
              final o = (py * body.cellWidth + px) * 4;
              final sa = rgbaBuf[o + 3];
              if (sa == 0) continue;
              for (var dy = 0; dy < scale; dy++) {
                for (var dx = 0; dx < scale; dx++) {
                  canvas.blendPixel(
                    cx + px * scale + dx,
                    ry + py * scale + dy,
                    rgbaBuf[o],
                    rgbaBuf[o + 1],
                    rgbaBuf[o + 2],
                    sa,
                  );
                }
              }
            }
          }
        }
      }
      row++;
    }
  }

  return encodeRgbaPng(totalW, totalH, canvas.pixels);
}

Uint8List buildPaletteSwapsSheet({
  required BakedAssetData body,
  BakedAssetData? hair,
}) {
  const dirs = [BakeDirection.front, BakeDirection.right, BakeDirection.back];
  const scale = 2;
  const headerH = 38;
  const pad = 8;
  const labelW = 132;

  final presets = TownPalettes.curatedPresets;
  final cellW = body.cellWidth * scale;
  final cellH = body.cellHeight * scale;
  final totalW = labelW + dirs.length * (cellW + pad) + pad;
  final totalH = headerH + presets.length * (cellH + pad) + pad;

  final canvas = RgbaCanvas(totalW, totalH, bgColor: rgba(24, 26, 36, 255));
  canvas.drawText(
    'O(1) PALETTE SWAPS',
    pad,
    8,
    rgba(240, 240, 248, 255),
    scale: 2,
  );
  for (var di = 0; di < dirs.length; di++) {
    canvas.drawText(
      dirs[di].id.toUpperCase(),
      labelW + di * (cellW + pad) + 12,
      headerH - 12,
      rgba(180, 195, 220, 255),
    );
  }

  final idleMap = body.frames[TownPoseId.idle.id];
  for (var pi = 0; pi < presets.length; pi++) {
    final preset = presets[pi];
    final ry = headerH + pi * (cellH + pad);
    canvas.fillRect(pad, ry, labelW - pad * 2, cellH, rgba(34, 38, 52, 255));
    canvas.drawText(
      preset.name.toUpperCase(),
      pad + 6,
      ry + cellH ~/ 2 - 4,
      rgba(230, 234, 245, 255),
    );

    final swappedBodyPal = applyPaletteSwap(
      body.paletteRgba,
      skinRamp: preset.skinRamp,
      hairRamp: preset.hairRamp,
      primaryRamp: preset.primaryRamp,
      accentRamp: preset.accentRamp,
    );
    final swappedHairPal = hair != null
        ? applyPaletteSwap(hair.paletteRgba, hairRamp: preset.hairRamp)
        : null;

    for (var di = 0; di < dirs.length; di++) {
      final dir = dirs[di];
      final cx = labelW + di * (cellW + pad);
      canvas.fillRect(cx, ry, cellW, cellH, rgba(46, 52, 70, 255));
      final bodyFrame = idleMap?[dir]?.first;
      if (bodyFrame != null) {
        final composed = composeCharacterCell(
          bodyFrame: bodyFrame,
          cellW: body.cellWidth,
          cellH: body.cellHeight,
          bodyPalette: swappedBodyPal,
          hairBack: hair?.hairBackFrames?[dir],
          hairFront: hair?.hairFrontFrames?[dir],
          hairPalette: swappedHairPal,
          hairW: hair?.cellWidth,
          hairH: hair?.cellHeight,
        );
        for (var py = 0; py < body.cellHeight; py++) {
          for (var px = 0; px < body.cellWidth; px++) {
            final o = (py * body.cellWidth + px) * 4;
            final sa = composed[o + 3];
            if (sa == 0) continue;
            for (var dy = 0; dy < scale; dy++) {
              for (var dx = 0; dx < scale; dx++) {
                canvas.blendPixel(
                  cx + px * scale + dx,
                  ry + py * scale + dy,
                  composed[o],
                  composed[o + 1],
                  composed[o + 2],
                  sa,
                );
              }
            }
          }
        }
      }
    }
  }

  return encodeRgbaPng(totalW, totalH, canvas.pixels);
}

const Map<String, List<int>> _font5x7 = {
  ' ': [0, 0, 0, 0, 0, 0, 0],
  'A': [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
  'B': [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
  'C': [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E],
  'D': [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C],
  'E': [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
  'F': [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
  'G': [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F],
  'H': [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
  'I': [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E],
  'J': [0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C],
  'K': [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
  'L': [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
  'M': [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11],
  'N': [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
  'O': [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
  'P': [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
  'Q': [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D],
  'R': [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
  'S': [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
  'T': [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
  'U': [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
  'V': [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
  'W': [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11],
  'X': [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
  'Y': [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04],
  'Z': [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
  '0': [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
  '1': [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
  '2': [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F],
  '3': [0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E],
  '4': [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
  '5': [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
  '6': [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
  '7': [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
  '8': [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
  '9': [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
  '_': [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F],
  '-': [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
  '+': [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00],
  ':': [0x00, 0x04, 0x04, 0x00, 0x04, 0x04, 0x00],
  '.': [0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C],
  '/': [0x01, 0x01, 0x02, 0x04, 0x08, 0x10, 0x10],
  '(': [0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02],
  ')': [0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08],
  '&': [0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D],
};
