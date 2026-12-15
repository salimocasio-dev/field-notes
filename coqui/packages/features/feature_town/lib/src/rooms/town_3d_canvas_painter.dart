import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_town/src/town_3d_canvas_feedback.dart'
    show Town3dFeedbackState, Town3dFrameState;

/// Direct GPU Flutter [CustomPainter] for all 25 Town 3D rooms.
///
/// Renders smooth anti-aliased isometric vectors, continuous shading/gradients,
/// depth-sorted actors and props, time-of-day color grading via GPU
/// [ui.ColorFilter], and crisp vector stage coaching feedback at 60 fps.
final class Town3dRoomCanvasPainter extends CustomPainter {
  Town3dRoomCanvasPainter({
    required this.frame3d,
    required this.imageCache,
    super.repaint,
  });

  final Town3dFrameState? Function() frame3d;
  final Town3dGpuImageCache imageCache;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final frame = frame3d();
    if (frame == null) return;

    final cam = frame.cam;
    final camX = (cam.isNotEmpty ? cam[0] : 0).toDouble();
    final camY = (cam.length > 1 ? cam[1] : 0).toDouble();
    final camW = math.max(
      1.0,
      (cam.length > 2 ? cam[2] : frame.bake.width).toDouble(),
    );
    final camH = math.max(
      1.0,
      (cam.length > 3 ? cam[3] : frame.bake.height).toDouble(),
    );

    final light = _resolveLightTransform(frame);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / camW, size.height / camH);
    canvas.translate(-camX, -camY);

    final scene = frame.bake.canvasScene;
    final shuttersClosed = _isWindowShuttersClosed(frame);
    imageCache.paintBackground(
      canvas,
      (
        frame.bake,
        camX,
        camY,
        camW,
        camH,
        frame.scene3d.floorSunPatch,
        frame.scene3d.windowOpening,
        shuttersClosed,
        light.key,
      ),
      (background) {
        _paintBackdrop(background, frame, camX, camY, camW, camH, light);
        for (final op in scene.slab) {
          _paintOp(background, op, light);
        }
        for (final op in scene.floor) {
          _paintOp(background, op, light);
        }
        _paintFloorSunPatch(
          background,
          frame,
          scene,
          light,
          shuttersClosed: shuttersClosed,
        );
        final floorClip = _floorClipPath(scene);
        final fallbackRect = floorClip == null ? scene.floorBounds : null;
        final canClip = floorClip != null || fallbackRect != null;
        var isClipped = false;
        for (final op in scene.shadow) {
          final shouldClip = canClip && op.minZ <= 0.05;
          if (shouldClip != isClipped) {
            if (isClipped) {
              background.restore();
              isClipped = false;
            } else {
              background.save();
              if (floorClip != null) {
                background.clipPath(floorClip);
              } else {
                background.clipRect(fallbackRect!);
              }
              isClipped = true;
            }
          }
          _paintOp(background, op, light);
        }
        if (isClipped) {
          background.restore();
        }
      },
    );
    // Dynamic floor effects and actor shadows follow the static background.
    for (final op in frame.dynamicPreOps) {
      if (op.layer == Town3dDrawLayer.shadow ||
          op.layer == Town3dDrawLayer.floor ||
          op.layer == Town3dDrawLayer.slab) {
        _paintOp(canvas, op, light);
      }
    }

    // 5. Pre-sorted interior geometry, dynamic props & actors.
    for (final op in frame.sortedInteriorOps) {
      _paintOp(canvas, op, light);
    }

    // 6. Smooth evening/night warm ceiling lamp pool & overlay effects.
    _paintCeilingLampPool(canvas, frame, light);
    for (final op in scene.overlay) {
      _paintOp(canvas, op, light);
    }
    for (final op in frame.dynamicPreOps) {
      if (op.layer == Town3dDrawLayer.overlay) _paintOp(canvas, op, light);
    }
    for (final op in frame.dynamicPostOps) {
      if (op.layer == Town3dDrawLayer.overlay) _paintOp(canvas, op, light);
    }

    // 7. Un-tinted crisp vector coaching feedback, thought bubbles & highlights.
    Town3dCanvasFeedback.paint(canvas, frame, imageCache);

    canvas.restore();
  }

  _CombinedLight _resolveLightTransform(Town3dFrameState frame) {
    final l = frame.bake.light;
    var mr = l.m[0];
    var mg = l.m[1];
    var mb = l.m[2];
    if (frame.dimLonely) {
      mr *= 0.72;
      mg *= 0.76;
      mb *= 0.88;
    }
    for (final op in frame.bake.canvasScene.overlay) {
      if (op is Town3dDimOp) {
        mr *= op.r;
        mg *= op.g;
        mb *= op.b;
      }
    }
    for (final op in frame.dynamicPreOps) {
      if (op is Town3dDimOp) {
        mr *= op.r;
        mg *= op.g;
        mb *= op.b;
      }
    }
    for (final op in frame.dynamicPostOps) {
      if (op is Town3dDimOp) {
        mr *= op.r;
        mg *= op.g;
        mb *= op.b;
      }
    }
    final dimR = mr / math.max(1e-6, l.m[0]);
    final dimG = mg / math.max(1e-6, l.m[1]);
    final dimB = mb / math.max(1e-6, l.m[2]);
    return _CombinedLight(
      mr: mr,
      mg: mg,
      mb: mb,
      ar: l.a[0] * dimR,
      ag: l.a[1] * dimG,
      ab: l.a[2] * dimB,
    );
  }

  void _paintBackdrop(
    Canvas canvas,
    Town3dFrameState frame,
    double camX,
    double camY,
    double camW,
    double camH,
    _CombinedLight light,
  ) {
    final block = frame.bake.block;
    final (topRaw, midRaw, botRaw, glowRaw) = switch (block) {
      TownTimeBlock.night => (
        const Color.fromARGB(255, 12, 14, 22),
        const Color.fromARGB(255, 16, 18, 28),
        const Color.fromARGB(255, 9, 10, 18),
        const Color.fromARGB(85, 22, 24, 38),
      ),
      TownTimeBlock.evening => (
        const Color.fromARGB(255, 17, 15, 22),
        const Color.fromARGB(255, 24, 21, 28),
        const Color.fromARGB(255, 13, 12, 18),
        const Color.fromARGB(85, 32, 28, 38),
      ),
      _ => (
        const Color.fromARGB(255, 22, 19, 25),
        const Color.fromARGB(255, 29, 25, 31),
        const Color.fromARGB(255, 16, 14, 20),
        const Color.fromARGB(85, 38, 33, 36),
      ),
    };

    final rect = Rect.fromLTWH(camX - 2, camY - 2, camW + 4, camH + 4);
    final vertPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(camX, camY),
        Offset(camX, camY + camH),
        [light.tint(topRaw), light.tint(midRaw), light.tint(botRaw)],
        const [0.0, 0.48, 1.0],
      );
    canvas.drawRect(rect, vertPaint);

    final center = Offset(frame.bake.width * 0.5, frame.bake.height * 0.46);
    final radius = math.max(frame.bake.width, frame.bake.height) * 0.62;
    final glowColor = light.tint(glowRaw);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [glowColor, glowColor.withAlpha(0)],
          const [0.0, 1.0],
        ),
    );
  }

  bool _isWindowShuttersClosed(Town3dFrameState frame) {
    final win = frame.scene3d.windowOpening;
    if (win == null) return false;
    return frame.windowShuttersClosed ||
        win.areShuttersClosed(frame.propStates, const {});
  }

  void _paintFloorSunPatch(
    Canvas canvas,
    Town3dFrameState frame,
    Town3dCanvasScene scene,
    _CombinedLight light, {
    required bool shuttersClosed,
  }) {
    final block = frame.bake.block;
    if (block == TownTimeBlock.evening || block == TownTimeBlock.night) return;
    final win = frame.scene3d.windowOpening;
    if (win != null && shuttersClosed) return;
    final sun = frame.scene3d.floorSunPatch;
    if (win == null && sun == null) return;

    final proj = frame.bake.projection;
    final clipPath = _floorClipPath(scene);

    canvas.save();
    if (clipPath != null) {
      canvas.clipPath(clipPath);
    } else if (scene.floorBounds != null) {
      canvas.clipRect(scene.floorBounds!);
    }

    if (win != null) {
      final double inX, inY;
      final ({double x, double y}) u0, u1;
      if ((win.maxY - win.minY) <= (win.maxX - win.minX)) {
        final midY = (win.minY + win.maxY) * 0.5;
        inX = 0.0;
        inY = midY <= 0.0 ? 1.0 : -1.0;
        u0 = (x: win.minX + win.glassInset, y: midY);
        u1 = (x: win.maxX - win.glassInset, y: midY);
      } else {
        final midX = (win.minX + win.maxX) * 0.5;
        inX = midX <= 0.0 ? 1.0 : -1.0;
        inY = 0.0;
        u0 = (x: midX, y: win.minY + win.glassInset);
        u1 = (x: midX, y: win.maxY - win.glassInset);
      }
      final tanX = -inY;
      final tanY = inX;
      final z0 = math.max(0.05, win.minZ + win.glassInset);
      final z1 = math.max(z0 + 0.1, win.maxZ - win.glassInset);
      final (inward, lateral, rawSun) = switch (block) {
        TownTimeBlock.morning => (
          1.05,
          0.42,
          const Color.fromARGB(70, 255, 226, 150),
        ),
        TownTimeBlock.afternoon => (
          1.15,
          -0.45,
          const Color.fromARGB(80, 255, 196, 108),
        ),
        _ => (0.62, 0.05, const Color.fromARGB(58, 255, 240, 192)),
      };
      final dxPerZ = inX * inward + tanX * lateral;
      final dyPerZ = inY * inward + tanY * lateral;
      Offset projFloor(double wx, double wy) {
        final p = proj.project(wx, wy, 0.0);
        return Offset(p.sx, p.sy);
      }

      final q00 = projFloor(u0.x + dxPerZ * z0, u0.y + dyPerZ * z0);
      final q10 = projFloor(u1.x + dxPerZ * z0, u1.y + dyPerZ * z0);
      final q11 = projFloor(u1.x + dxPerZ * z1, u1.y + dyPerZ * z1);
      final q01 = projFloor(u0.x + dxPerZ * z1, u0.y + dyPerZ * z1);
      Offset bilerp(double u, double v) {
        final near = Offset.lerp(q00, q10, u)!;
        final far = Offset.lerp(q01, q11, u)!;
        return Offset.lerp(near, far, v)!;
      }

      final sunColor = light.tint(rawSun);
      final sunAlpha = (sunColor.a * 255.0).round().clamp(0, 255);
      final center = bilerp(0.5, 0.5);
      final bounceRadius = math.max(
        32.0,
        math.max((q10 - q00).distance, (q01 - q00).distance) * 0.9,
      );
      final bounceColor = sunColor.withAlpha((sunAlpha * 0.30).round());
      canvas.drawCircle(
        center,
        bounceRadius,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            bounceRadius,
            [bounceColor, bounceColor.withAlpha(0)],
            const [0.0, 1.0],
          ),
      );

      final gradStart = bilerp(0.5, 0.0);
      final gradEnd = bilerp(0.5, 1.0);
      final panePaint = Paint()
        ..isAntiAlias = true
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 4.0);
      if ((gradEnd - gradStart).distance > 1.0) {
        panePaint.shader = ui.Gradient.linear(gradStart, gradEnd, [
          sunColor,
          sunColor.withAlpha((sunAlpha * 0.42).round()),
        ]);
      } else {
        panePaint.color = sunColor;
      }

      const uRanges = [(0.0, 0.475), (0.525, 1.0)];
      const vRanges = [(0.0, 0.47), (0.53, 1.0)];
      for (final (uStart, uEnd) in uRanges) {
        for (final (vStart, vEnd) in vRanges) {
          canvas.drawPath(
            _buildPolygon([
              bilerp(uStart, vStart),
              bilerp(uEnd, vStart),
              bilerp(uEnd, vEnd),
              bilerp(uStart, vEnd),
            ]),
            panePaint,
          );
        }
      }
    } else if (sun != null) {
      final (shiftX, shiftY, rawSun) = switch (block) {
        TownTimeBlock.morning => (
          -0.22,
          -0.06,
          const Color.fromARGB(58, 255, 226, 154),
        ),
        TownTimeBlock.afternoon => (
          0.24,
          0.08,
          const Color.fromARGB(72, 255, 198, 110),
        ),
        _ => (0.0, 0.0, const Color.fromARGB(48, 255, 238, 184)),
      };
      final cx = sun.centerX + shiftX;
      final cy = sun.centerY + shiftY;
      final c = proj.project(cx, cy, 0.0);
      final rxProj = (proj.project(cx + sun.radiusX, cy, 0.0).sx - c.sx).abs();
      final ryProj = (proj.project(cx, cy + sun.radiusY, 0.0).sy - c.sy).abs();
      final rx = math.max(40.0, rxProj + proj.S * sun.radiusX * 0.35);
      final ry = math.max(24.0, ryProj + proj.S * sun.radiusY * 0.30);
      final sunColor = light.tint(rawSun);

      canvas.translate(c.sx, c.sy);
      canvas.scale(rx, ry);
      canvas.drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            [sunColor, sunColor.withAlpha(0)],
            const [0.0, 1.0],
          ),
      );
    }
    canvas.restore();
  }

  void _paintCeilingLampPool(
    Canvas canvas,
    Town3dFrameState frame,
    _CombinedLight light,
  ) {
    final block = frame.bake.block;
    if (block != TownTimeBlock.evening && block != TownTimeBlock.night) return;
    final pool = frame.scene3d.ceilingLampPool;
    if (pool == null) return;

    final proj = frame.bake.projection;
    final p = proj.project(pool.wx, pool.wy, 0.35);
    final rx = proj.S * 2.45;
    final ry = proj.S * 1.55;
    final rawGlow = block == TownTimeBlock.night
        ? const Color.fromARGB(72, 255, 200, 118)
        : const Color.fromARGB(46, 255, 210, 136);
    final glow = light.tint(rawGlow);

    canvas.save();
    canvas.translate(p.sx, p.sy);
    canvas.scale(rx, ry);
    canvas.drawCircle(
      Offset.zero,
      1.0,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1.0,
          [glow, glow.withAlpha(glow.a * 0.45 ~/ 1.0), glow.withAlpha(0)],
          const [0.0, 0.48, 1.0],
        ),
    );
    canvas.restore();
  }

  void _paintOp(Canvas canvas, Town3dDrawOp op, _CombinedLight light) {
    switch (op) {
      case Town3dQuadOp():
        final path = _quadPaths[op] ??= _quadPath(op);
        final paint = Paint()..isAntiAlias = true;
        if (op.gradientColors != null && op.gradientColors!.length >= 2) {
          final tinted = [for (final c in op.gradientColors!) light.tint(c)];
          paint.shader = ui.Gradient.linear(
            op.gradStart ?? op.p0,
            op.gradEnd ?? op.p2,
            tinted,
          );
        } else {
          paint.color = light.tint(
            op.color ?? const Color.fromARGB(255, 0, 0, 0),
          );
        }
        canvas.drawPath(path, paint);

      case Town3dTiledFloorOp():
        if (op.floorCorners.length >= 3) {
          canvas.drawPath(
            _polyPath(op.floorCorners),
            Paint()
              ..isAntiAlias = true
              ..color = light.tint(op.baseColor),
          );
        }
        for (final ov in op.overlays) {
          if (ov.corners.length < 3) continue;
          canvas.drawPath(
            _polyPath(ov.corners),
            Paint()
              ..isAntiAlias = true
              ..color = light.tint(ov.color),
          );
        }
        if (op.groutLines.isNotEmpty && op.groutColor != null) {
          final groutPath = _groutPaths[op] ??= _buildGroutPath(op.groutLines);
          canvas.save();
          if (op.floorCorners.length >= 3) {
            canvas.clipPath(_polyPath(op.floorCorners));
          }
          canvas.drawPath(
            groutPath,
            Paint()
              ..isAntiAlias = true
              ..style = PaintingStyle.stroke
              ..strokeWidth = op.groutWidth
              ..color = light.tint(op.groutColor!),
          );
          canvas.restore();
        }

      case Town3dBoxOp():
        final hull = (_boxHulls[op] ??= (path: _boxHullPath(op))).path;
        if (hull != null) {
          canvas.save();
          canvas.clipPath(hull);
        }
        if (op.topQuad != null && op.topQuad!.length >= 3) {
          canvas.drawPath(
            _polyPath(op.topQuad!),
            Paint()
              ..isAntiAlias = hull == null
              ..color = light.tint(op.topColor),
          );
        }
        if (op.sideAQuad != null && op.sideAQuad!.length >= 3) {
          canvas.drawPath(
            _polyPath(op.sideAQuad!),
            Paint()
              ..isAntiAlias = hull == null
              ..color = light.tint(op.sideAColor),
          );
        }
        if (op.sideBQuad != null && op.sideBQuad!.length >= 3) {
          canvas.drawPath(
            _polyPath(op.sideBQuad!),
            Paint()
              ..isAntiAlias = hull == null
              ..color = light.tint(op.sideBColor),
          );
        }
        if (hull != null) {
          if (op.topQuad != null &&
              (op.sideAQuad != null || op.sideBQuad != null) &&
              (op.maxSx - op.minSx) >= 10.0 &&
              (op.maxSy - op.minSy) >= 8.0) {
            final edgePaint = Paint()
              ..isAntiAlias = true
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0
              ..strokeCap = StrokeCap.round;
            if (op.sideAQuad != null &&
                op.sideAQuad!.length >= 4 &&
                (op.sideAQuad![3] - op.sideAQuad![2]).distance >= 4.0) {
              edgePaint.color = light.tint(
                const Color.fromARGB(54, 255, 244, 214),
              );
              canvas.drawLine(op.sideAQuad![3], op.sideAQuad![2], edgePaint);
            }
            if (op.sideBQuad != null &&
                op.sideBQuad!.length >= 4 &&
                (op.sideBQuad![3] - op.sideBQuad![2]).distance >= 4.0) {
              edgePaint.color = light.tint(
                const Color.fromARGB(34, 255, 244, 214),
              );
              canvas.drawLine(op.sideBQuad![3], op.sideBQuad![2], edgePaint);
            }
          }
          canvas.restore();
        }

      case Town3dDrumOp():
        final top = op.topCenter;
        final rx = op.rx;
        final ry = op.ry;
        if (rx > 0 && ry > 0) {
          final bodyPath = _drumPaths[op] ??= _drumPath(op);
          final tinted = [for (final c in op.sideGradientColors) light.tint(c)];
          final stops = tinted.length == 3
              ? const [0.0, 0.35, 1.0]
              : List<double>.generate(
                  tinted.length,
                  (i) => i / math.max(1, tinted.length - 1),
                );
          canvas.drawPath(
            bodyPath,
            Paint()
              ..isAntiAlias = true
              ..shader = ui.Gradient.linear(
                Offset(top.dx - rx, top.dy),
                Offset(top.dx + rx, top.dy),
                tinted,
                stops,
              ),
          );
          canvas.drawOval(
            Rect.fromCenter(center: top, width: rx * 2, height: ry * 2),
            Paint()
              ..isAntiAlias = true
              ..color = light.tint(op.topColor),
          );
        }

      case Town3dSphereOp():
        if (op.radius > 0 && op.gradientColors.isNotEmpty) {
          final tinted = [for (final c in op.gradientColors) light.tint(c)];
          final hiCenter =
              op.center + Offset(-op.radius * 0.28, -op.radius * 0.28);
          canvas.drawCircle(
            op.center,
            op.radius,
            Paint()
              ..isAntiAlias = true
              ..shader = ui.Gradient.radial(
                hiCenter,
                op.radius * 1.32,
                tinted,
                op.stops,
              ),
          );
        }

      case Town3dShadowOvalOp():
        final actor = op.sprite;
        if (actor != null && _spriteImage(actor) == null) return;
        if (op.rx > 0 && op.ry > 0 && op.strength > 0) {
          final alpha = (op.strength * 255).round().clamp(0, 220);
          final dark = light.tint(Color.fromARGB(alpha, 14, 16, 28));
          canvas.save();
          canvas.translate(op.center.dx, op.center.dy);
          canvas.scale(op.rx, op.ry);
          canvas.drawCircle(
            Offset.zero,
            1.0,
            Paint()
              ..shader = ui.Gradient.radial(
                Offset.zero,
                1.0,
                [dark, dark.withAlpha(0)],
                const [0.0, 1.0],
              ),
          );
          canvas.restore();
        }

      case Town3dShadowPolyOp():
        if (op.corners.length >= 3 && op.strength > 0) {
          final alpha = (op.strength * 255).round().clamp(0, 220);
          final dark = light.tint(Color.fromARGB(alpha, 14, 16, 28));
          final paint = Paint()..isAntiAlias = true;
          if (op.blurSigma > 0) {
            paint.maskFilter = ui.MaskFilter.blur(
              ui.BlurStyle.normal,
              op.blurSigma,
            );
          }
          if (op.gradStart != null &&
              op.gradEnd != null &&
              (op.gradEnd! - op.gradStart!).distance > 1.0) {
            paint.shader = ui.Gradient.linear(op.gradStart!, op.gradEnd!, [
              dark,
              dark.withAlpha((alpha * 0.48).round()),
            ]);
          } else {
            paint.color = dark;
          }
          canvas.drawPath(_polyPath(op.corners), paint);
        }

      case Town3dTexturedQuadOp():
        final tex = op.texture;
        final img = imageCache.imageFor(
          tex.key,
          tex.width,
          tex.height,
          tex.pixels,
        );
        if (img == null) return;
        final ux = op.s1.dx - op.s0.dx;
        final uy = op.s1.dy - op.s0.dy;
        final vx = op.s2.dx - op.s0.dx;
        final vy = op.s2.dy - op.s0.dy;
        if ((ux * vy - uy * vx).abs() < 1e-6) return;
        final w = tex.width.toDouble();
        final h = tex.height.toDouble();
        final matrix = Float64List.fromList([
          ux / w,
          uy / w,
          0.0,
          0.0,
          vx / h,
          vy / h,
          0.0,
          0.0,
          0.0,
          0.0,
          1.0,
          0.0,
          op.s0.dx,
          op.s0.dy,
          0.0,
          1.0,
        ]);
        canvas.save();
        canvas.transform(matrix);
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, w, h),
          Rect.fromLTWH(0, 0, w, h),
          Paint()
            ..isAntiAlias = true
            ..filterQuality = FilterQuality.medium
            ..colorFilter = light.colorFilter,
        );
        canvas.restore();

      case Town3dSpriteOp():
        final img = _spriteImage(op);
        if (img == null) return;
        final dst = Rect.fromLTWH(
          op.sx - op.anchorX,
          op.sy - op.anchorY,
          op.dstW,
          op.dstH,
        );
        final imgW = img.width.toDouble();
        final imgH = img.height.toDouble();
        final rawSrc = op.srcRect;
        final Rect src;
        if (rawSrc == null ||
            img.width != op.sprite.w ||
            img.height != op.sprite.h) {
          if (rawSrc != null && op.sprite.w > 0 && op.sprite.h > 0) {
            final scaleX = imgW / op.sprite.w;
            final scaleY = imgH / op.sprite.h;
            src = Rect.fromLTRB(
              (rawSrc.left * scaleX).clamp(0.0, imgW),
              (rawSrc.top * scaleY).clamp(0.0, imgH),
              (rawSrc.right * scaleX).clamp(0.0, imgW),
              (rawSrc.bottom * scaleY).clamp(0.0, imgH),
            );
          } else {
            src = Rect.fromLTWH(0, 0, imgW, imgH);
          }
        } else {
          src = Rect.fromLTRB(
            rawSrc.left.clamp(0.0, imgW),
            rawSrc.top.clamp(0.0, imgH),
            rawSrc.right.clamp(0.0, imgW),
            rawSrc.bottom.clamp(0.0, imgH),
          );
        }
        canvas.save();
        if (op.clipQuad != null && op.clipQuad!.length >= 3) {
          canvas.clipPath(_polyPath(op.clipQuad!), doAntiAlias: false);
        }
        if (op.flipX) {
          canvas.translate(dst.left + dst.right, 0);
          canvas.scale(-1.0, 1.0);
        }
        final paint = Paint()
          ..isAntiAlias = op.clipQuad == null
          ..filterQuality = FilterQuality.medium
          ..colorFilter = light.colorFilter;
        if (op.alpha < 255) {
          paint.color = Color.fromARGB(op.alpha.clamp(0, 255), 255, 255, 255);
        }
        final stretch = op.verticalStretch;
        if (stretch == null) {
          canvas.drawImageRect(img, src, dst, paint);
        } else {
          final sourceY = src.top + src.height * stretch.source;
          final destY = dst.top + dst.height * stretch.destination;
          canvas.drawImageRect(
            img,
            Rect.fromLTRB(src.left, src.top, src.right, sourceY),
            Rect.fromLTRB(dst.left, dst.top, dst.right, destY),
            paint,
          );
          canvas.drawImageRect(
            img,
            Rect.fromLTRB(src.left, sourceY, src.right, src.bottom),
            Rect.fromLTRB(dst.left, destY, dst.right, dst.bottom),
            paint,
          );
        }
        canvas.restore();

      case Town3dLightPoolOp():
        if (op.rx > 0 && op.ry > 0 && op.strength > 0) {
          final base = light.tint(op.color);
          final alpha = (op.strength * 255).round().clamp(0, 255);
          final centerColor = base.withAlpha(alpha);
          canvas.save();
          canvas.translate(op.center.dx, op.center.dy);
          canvas.scale(op.rx, op.ry);
          canvas.drawCircle(
            Offset.zero,
            1.0,
            Paint()
              ..shader = ui.Gradient.radial(
                Offset.zero,
                1.0,
                [centerColor, centerColor.withAlpha(0)],
                const [0.0, 1.0],
              ),
          );
          canvas.restore();
        }

      case Town3dSteamOp():
        final s = op.scale;
        for (var i = 0; i < 3; i++) {
          final phase = (op.animTime * 0.55 + i * 0.33) % 1.0;
          final py = op.topY - phase * 28.0 * s;
          final px =
              op.cx + math.sin(phase * math.pi * 2.0 + i * 1.4) * 5.0 * s;
          final r = (3.5 + phase * 6.5) * s;
          final alpha = ((1.0 - phase) * 115).round().clamp(0, 255);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(px, py),
              width: r * 2.2,
              height: r * 1.5,
            ),
            Paint()
              ..isAntiAlias = true
              ..color = light.tint(Color.fromARGB(alpha, 248, 250, 255)),
          );
        }

      case Town3dFanBladesOp():
        final hub = Offset(op.cx, op.cy);
        final bladeColor = light.tint(const Color.fromARGB(210, 214, 222, 232));
        final hubColor = light.tint(const Color.fromARGB(255, 76, 84, 98));
        for (var i = 0; i < 3; i++) {
          final a = op.angle + i * (math.pi * 2.0 / 3.0);
          final ex = op.cx + math.cos(a) * op.len;
          final ey = op.cy + math.sin(a) * op.len * 0.56;
          canvas.drawLine(
            hub,
            Offset(ex, ey),
            Paint()
              ..color = bladeColor
              ..strokeWidth = math.max(2.0, op.len * 0.24)
              ..strokeCap = StrokeCap.round
              ..isAntiAlias = true,
          );
        }
        canvas.drawCircle(
          hub,
          math.max(2.0, op.len * 0.18),
          Paint()
            ..isAntiAlias = true
            ..color = hubColor,
        );

      case Town3dWaterGlintsOp():
        for (var i = 0; i < 4; i++) {
          final pulse = 0.5 + 0.5 * math.sin(op.animTime * 2.6 + i * 1.7);
          if (pulse < 0.25) continue;
          final gx = op.x + op.w * (0.20 + 0.20 * i);
          final gy = op.y + op.h * (0.28 + ((i * 37) % 5) * 0.10);
          final alpha = (pulse * 185).round().clamp(0, 255);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(gx, gy),
              width: math.max(4.0, op.w * 0.14 * pulse),
              height: math.max(2.0, op.h * 0.08),
            ),
            Paint()
              ..isAntiAlias = true
              ..color = light.tint(Color.fromARGB(alpha, 235, 248, 255)),
          );
        }

      case Town3dWaterDropOp():
        final rect = Rect.fromCenter(
          center: op.center,
          width: op.rx * 2,
          height: op.ry * 2,
        );
        canvas.drawOval(
          rect,
          Paint()
            ..isAntiAlias = true
            ..color = light.tint(op.color),
        );
        if (op.highlightColor != null) {
          canvas.drawOval(
            Rect.fromCenter(
              center: op.center + Offset(-op.rx * 0.28, -op.ry * 0.28),
              width: math.max(1.5, op.rx * 0.6),
              height: math.max(1.0, op.ry * 0.6),
            ),
            Paint()
              ..isAntiAlias = true
              ..color = light.tint(op.highlightColor!),
          );
        }

      case Town3dDimOp():
        break;
    }
  }

  static final _quadPaths = Expando<Path>();
  static final _drumPaths = Expando<Path>();
  static final _polygons = Expando<Path>();
  static final _boxHulls = Expando<({Path? path})>();
  static final _groutPaths = Expando<Path>();
  static final _floorClips = Expando<({Path? path})>();

  static Path? _floorClipPath(Town3dCanvasScene scene) =>
      (_floorClips[scene] ??= (path: _computeFloorClipPath(scene))).path;

  static Path? _computeFloorClipPath(Town3dCanvasScene scene) {
    Town3dDrawOp? bestOp;
    var bestArea = -1.0;
    for (final op in scene.floor) {
      final bool isFloorPoly = switch (op) {
        Town3dTiledFloorOp() => op.floorCorners.length >= 3,
        Town3dTexturedQuadOp() => true,
        Town3dQuadOp() => true,
        _ => false,
      };
      if (!isFloorPoly) continue;
      final area = (op.maxSx - op.minSx) * (op.maxSy - op.minSy);
      if (area > bestArea) {
        bestArea = area;
        bestOp = op;
      }
    }
    return switch (bestOp) {
      Town3dTiledFloorOp op => _polyPath(op.floorCorners),
      Town3dTexturedQuadOp op => _buildPolygon([
        op.s0,
        op.s1,
        Offset(op.s1.dx + op.s2.dx - op.s0.dx, op.s1.dy + op.s2.dy - op.s0.dy),
        op.s2,
      ]),
      Town3dQuadOp op => _quadPath(op),
      _ => null,
    };
  }

  static Path _buildGroutPath(List<({Offset a, Offset b})> lines) {
    final p = Path();
    for (final line in lines) {
      p.moveTo(line.a.dx, line.a.dy);
      p.lineTo(line.b.dx, line.b.dy);
    }
    return p;
  }

  static Path _quadPath(Town3dQuadOp op) => Path()
    ..moveTo(op.p0.dx, op.p0.dy)
    ..lineTo(op.p1.dx, op.p1.dy)
    ..lineTo(op.p2.dx, op.p2.dy)
    ..lineTo(op.p3.dx, op.p3.dy)
    ..close();

  static Path _drumPath(Town3dDrumOp op) => Path()
    ..moveTo(op.topCenter.dx - op.rx, op.topCenter.dy)
    ..lineTo(op.botCenter.dx - op.rx, op.botCenter.dy)
    ..arcToPoint(
      Offset(op.botCenter.dx + op.rx, op.botCenter.dy),
      radius: Radius.elliptical(op.rx, op.ry),
      clockwise: false,
    )
    ..lineTo(op.topCenter.dx + op.rx, op.topCenter.dy)
    ..close();

  static Path _polyPath(List<Offset> pts) =>
      _polygons[pts] ??= _buildPolygon(pts);

  static Path _buildPolygon(List<Offset> pts) {
    final p = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 1; i < pts.length; i++) {
      p.lineTo(pts[i].dx, pts[i].dy);
    }
    p.close();
    return p;
  }

  static Path? _boxHullPath(Town3dBoxOp op) {
    final pts = <Offset>[
      if (op.topQuad != null) ...op.topQuad!,
      if (op.sideAQuad != null) ...op.sideAQuad!,
      if (op.sideBQuad != null) ...op.sideBQuad!,
    ];
    if (pts.length < 3) return null;
    pts.sort((a, b) {
      final cmpX = a.dx.compareTo(b.dx);
      return cmpX != 0 ? cmpX : a.dy.compareTo(b.dy);
    });
    double cross(Offset o, Offset a, Offset b) =>
        (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
    final hull = <Offset>[];
    for (final p in pts) {
      while (hull.length >= 2 &&
          cross(hull[hull.length - 2], hull[hull.length - 1], p) <= 0) {
        hull.removeLast();
      }
      hull.add(p);
    }
    final lowerSize = hull.length + 1;
    for (var i = pts.length - 2; i >= 0; i--) {
      final p = pts[i];
      while (hull.length >= lowerSize &&
          cross(hull[hull.length - 2], hull[hull.length - 1], p) <= 0) {
        hull.removeLast();
      }
      hull.add(p);
    }
    if (hull.length > 1) hull.removeLast();
    return hull.length >= 3 ? _buildPolygon(hull) : null;
  }

  ui.Image? _spriteImage(Town3dSpriteOp op) => imageCache.imageFor(
    op.cacheKey,
    op.sprite.w,
    op.sprite.h,
    op.sprite.px,
    slotKey: op.slotKey,
  );

  @override
  bool shouldRepaint(covariant Town3dRoomCanvasPainter oldDelegate) =>
      oldDelegate.imageCache != imageCache || oldDelegate.frame3d != frame3d;
}

final class _CombinedLight {
  _CombinedLight({
    required this.mr,
    required this.mg,
    required this.mb,
    required this.ar,
    required this.ag,
    required this.ab,
  });

  final double mr, mg, mb, ar, ag, ab;

  (double, double, double, double, double, double) get key =>
      (mr, mg, mb, ar, ag, ab);

  late final ui.ColorFilter colorFilter = ui.ColorFilter.matrix(<double>[
    mr, 0, 0, 0, ar, //
    0, mg, 0, 0, ag, //
    0, 0, mb, 0, ab, //
    0, 0, 0, 1, 0, //
  ]);

  Color tint(Color c) {
    final a = (c.a * 255.0).round().clamp(0, 255);
    if (a == 0) return const Color.fromARGB(0, 0, 0, 0);
    final r = ((c.r * 255.0) * mr + ar).round().clamp(0, 255);
    final g = ((c.g * 255.0) * mg + ag).round().clamp(0, 255);
    final b = ((c.b * 255.0) * mb + ab).round().clamp(0, 255);
    return Color.fromARGB(a, r, g, b);
  }
}

/// Rasterizes a [Town3dFrameState] offscreen to RGBA `Uint32List` for unit tests.
@visibleForTesting
Future<Uint32List> rasterize3dFrameForTest(
  Town3dFrameState frame, {
  int? width,
  int? height,
  List<num>? cam,
}) async {
  final w = math.max(1, width ?? frame.bake.width);
  final h = math.max(1, height ?? frame.bake.height);
  final effectiveFrame = cam == null
      ? frame
      : Town3dFrameState(
          bake: frame.bake,
          scene3d: frame.scene3d,
          cam: cam,
          propStates: frame.propStates,
          windowGuestNpcId: frame.windowGuestNpcId,
          windowShuttersClosed: frame.windowShuttersClosed,
          dynamicPreOps: frame.dynamicPreOps,
          actorOps: frame.actorOps,
          dynamicPostOps: frame.dynamicPostOps,
          sortedInteriorOps: frame.sortedInteriorOps,
          dimLonely: frame.dimLonely,
          feedback: frame.feedback,
          dynamicOpsDependOnTime: frame.dynamicOpsDependOnTime,
          hasIdleNpcFrames: frame.hasIdleNpcFrames,
          hasAnimalHops: frame.hasAnimalHops,
        );
  final cache = Town3dGpuImageCache();
  ui.Picture? picture;
  ui.Image? image;
  try {
    await cache.prewarm(effectiveFrame.requiredGpuImages);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    );
    Town3dRoomCanvasPainter(
      frame3d: () => effectiveFrame,
      imageCache: cache,
    ).paint(canvas, Size(w.toDouble(), h.toDouble()));
    picture = recorder.endRecording();
    image = await picture.toImage(w, h);
    final bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return Uint32List(w * h);
    final bytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    final copy = Uint8List.fromList(bytes);
    return copy.buffer.asUint32List(0, w * h);
  } finally {
    image?.dispose();
    picture?.dispose();
    cache.dispose();
  }
}

/// Convenience helper to rasterize a static [Town3dCornerBake] offscreen for tests.
@visibleForTesting
Future<Uint32List> rasterize3dBakeForTest(
  Town3dCornerBake bake,
  Town3dRoomScene scene, {
  int? width,
  int? height,
  List<num>? cam,
  Set<String> activeFlags = const {},
  Map<String, String> propStates = const {},
  int animTick = 0,
  bool includeDynamic = true,
}) {
  final preE = Town3dCanvasEngine(bake.projection);
  if (includeDynamic) {
    scene.renderDynamicPreActors(
      preE,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );
  }
  final postE = Town3dCanvasEngine(bake.projection);
  if (includeDynamic) {
    scene.renderDynamicPostActors(
      postE,
      bake,
      activeFlags,
      animTick,
      propStates: propStates,
    );
  }
  final preOps = preE.ops;
  final postOps = postE.ops;
  final dynamicInterior = <Town3dDrawOp>[
    for (final op in preOps)
      if (op.layer != Town3dDrawLayer.shadow &&
          op.layer != Town3dDrawLayer.floor &&
          op.layer != Town3dDrawLayer.slab &&
          op.layer != Town3dDrawLayer.overlay)
        op,
    for (final op in postOps)
      if (op.layer != Town3dDrawLayer.overlay) op,
  ];
  final frame = Town3dFrameState(
    bake: bake,
    scene3d: scene,
    cam: cam ?? [0, 0, bake.width, bake.height],
    propStates: propStates,
    windowShuttersClosed:
        scene.windowOpening?.areShuttersClosed(propStates, activeFlags) ??
        false,
    dynamicPreOps: preOps,
    actorOps: const [],
    dynamicPostOps: postOps,
    sortedInteriorOps: mergeDynamicOpsIntoSorted(
      bake.canvasScene.interior,
      dynamicInterior,
    ),
    dimLonely: activeFlags.contains('need_lonely'),
    feedback: const Town3dFeedbackState(
      itemSprites: {},
      needSprites: {},
      topNeed: null,
      playerProjX: 0,
      playerProjY: 0,
      playerSpriteH: 0,
      slumpOffsetY: 0,
      lockedRects: [],
      listeningRects: [],
      guidedRect: null,
      guidedPoolCenter: null,
      guidedPoolRadius: 0,
      guidedIsDoorway: false,
      guidedIsGable: false,
      guidedChevron: null,
      tappedRect: null,
      tappedIsGable: false,
      softOutlineRects: [],
      softOutlineGable: false,
      sparkleRect: null,
      tapBounceRect: null,
      tapBounceProgress: 0,
      tapRingPos: null,
      tapRingIsInteractive: false,
      tapRingProgress: 0,
      musicNoteRect: null,
      actorWants: [],
      activeNeedCueBubble: null,
      kidMicBubbleBounds: null,
      heldCorrection: null,
      counterPlaced: null,
      reduceMotion: false,
      idleEscalationStage: 0,
      animTick: 0,
      animTimeSeconds: 0,
    ),
  );
  return rasterize3dFrameForTest(frame, width: width, height: height, cam: cam);
}
