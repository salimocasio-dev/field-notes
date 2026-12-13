import 'dart:math' as math;

import 'package:feature_town/src/rooms/town_3d_canvas_engine.dart';

/// Procedural 3D framed portrait painter for family and friend portraits.
abstract final class Town3dPortraits {
  /// Draws a crisp 3D wooden picture frame (wall-mounted or freestanding) with
  /// a recognizable stylized portrait inside for [itemId].
  static void drawFramedPortrait(
    Town3dCanvasEngine e,
    Town3dCanvasBuilder b, {
    required String itemId,
    required double cx,
    required double cy,
    required double z0,
    double width = 0.42,
    double height = 0.48,
    double depth = 0.05,
    bool freestanding = false,
    List<num> frameColor = const [122, 82, 48],
  }) {
    final hw = width * 0.5;
    final hd = depth * 0.5;
    b.fastBlock(
      cx - hw,
      cy - hd,
      z0,
      cx + hw,
      cy + hd,
      z0 + height,
      frameColor,
    );
    if (freestanding) {
      b.fastBlock(
        cx - hw * 0.88,
        cy - hd * 1.9,
        z0,
        cx + hw * 0.88,
        cy + hd * 1.9,
        z0 + 0.032,
        [
          (frameColor[0] * 0.72).round(),
          (frameColor[1] * 0.72).round(),
          (frameColor[2] * 0.72).round(),
        ],
      );
    }

    int paintPixel(double u, double v) =>
        _portraitPixel(e, itemId, u, v, frameColor);

    if (e.cameraFacing(0, 1) > 0) {
      b.planeFace([cx - hw, cy + hd + 0.006, z0], [width, 0.0, 0.0], [
        0.0,
        0.0,
        height,
      ], (u, v, _, _) => paintPixel(u, v));
    }
    if (freestanding && e.cameraFacing(0, -1) > 0) {
      b.planeFace([cx + hw, cy - hd - 0.006, z0], [-width, 0.0, 0.0], [
        0.0,
        0.0,
        height,
      ], (u, v, _, _) => paintPixel(u, v));
    }
  }

  static int _portraitPixel(
    Town3dCanvasEngine e,
    String itemId,
    double u,
    double v,
    List<num> frameColor,
  ) {
    if (u < 0.11 || u > 0.89 || v < 0.10 || v > 0.90) {
      final innerEdge = u > 0.09 && u < 0.91 && v > 0.08 && v < 0.92;
      final k = innerEdge ? 0.78 : (0.94 + 0.12 * v);
      return e.rgb(frameColor[0] * k, frameColor[1] * k, frameColor[2] * k);
    }
    if (u < 0.18 || u > 0.82 || v < 0.17 || v > 0.83) {
      return e.rgb(246, 238, 220);
    }
    final mx = (u - 0.18) / 0.64;
    final my = (v - 0.17) / 0.66;

    int paintSingle({
      required List<int> bgTop,
      required List<int> bgBot,
      required List<int> skin,
      required List<int> hair,
      required List<int> shirt,
      double cx = 0.50,
      double headY = 0.62,
      double headR = 0.20,
      double torsoW = 0.34,
      bool glasses = false,
      bool longHair = false,
      bool curly = false,
      bool bun = false,
      bool cap = false,
      bool bow = false,
      bool beard = false,
      bool baby = false,
    }) {
      var r = e.lerp(bgBot[0], bgTop[0], my);
      var g = e.lerp(bgBot[1], bgTop[1], my);
      var b = e.lerp(bgBot[2], bgTop[2], my);

      final shoulderTop = headY - headR * 0.88;
      if (my <= shoulderTop) {
        final ty = (shoulderTop - my) / math.max(0.1, shoulderTop);
        final halfSpan = torsoW * (0.58 + 0.42 * math.sqrt(ty.clamp(0.0, 1.0)));
        if ((mx - cx).abs() <= halfSpan) {
          r = shirt[0].toDouble();
          g = shirt[1].toDouble();
          b = shirt[2].toDouble();
          if (my > shoulderTop - 0.10 && (mx - cx).abs() < headR * 0.38) {
            r = skin[0] * 0.92;
            g = skin[1] * 0.92;
            b = skin[2] * 0.92;
          } else if (baby && my < shoulderTop - 0.08) {
            if (((mx * 10).floor() + (my * 10).floor()).isEven) {
              r = 248;
              g = 246;
              b = 236;
            }
          }
        }
      }

      if (longHair) {
        final inLong =
            (mx - cx).abs() <= headR * 1.18 &&
            my <= headY + headR * 0.55 &&
            my >= shoulderTop - 0.14;
        if (inLong) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }
      }
      if (bun) {
        final bx = (mx - cx) / (headR * 0.55);
        final by = (my - (headY + headR * 1.08)) / (headR * 0.45);
        if (bx * bx + by * by <= 1.0) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }
      }

      final hx = (mx - cx) / (headR * 0.92);
      final hy = (my - headY) / headR;
      final hq = hx * hx + hy * hy;
      if (hq <= 1.0) {
        r = skin[0].toDouble();
        g = skin[1].toDouble();
        b = skin[2].toDouble();

        if (beard && hy < -0.18 && hx.abs() < 0.72) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }

        final hairLine = baby ? 0.58 : 0.34;
        if (hy > hairLine ||
            (curly && hy > 0.18 && hx.abs() > 0.55) ||
            (hy > 0.15 && hx.abs() > 0.78)) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }

        if ((baby || bow) &&
            (hy + 0.14).abs() < 0.18 &&
            (hx.abs() - 0.52).abs() < 0.18) {
          r = 236;
          g = 148;
          b = 142;
        }

        final eyeY = headY + headR * 0.08;
        final eyeDx = (mx - cx).abs() - headR * 0.34;
        final eyeDy = my - eyeY;
        if (eyeDx * eyeDx + eyeDy * eyeDy <= (headR * 0.13) * (headR * 0.13)) {
          r = 34;
          g = 28;
          b = 26;
        }

        if (glasses) {
          final gx = ((mx - cx).abs() - headR * 0.34) / (headR * 0.25);
          final gy = (my - eyeY) / (headR * 0.22);
          final gq = gx * gx + gy * gy;
          if (gq >= 0.52 && gq <= 1.05 ||
              ((mx - cx).abs() <= headR * 0.12 &&
                  (my - eyeY).abs() <= headR * 0.05)) {
            r = 56;
            g = 48;
            b = 44;
          }
        }

        final smileY = headY - headR * 0.36;
        if ((my - smileY).abs() < headR * 0.09 &&
            (mx - cx).abs() < headR * 0.30) {
          r = 166;
          g = 72;
          b = 68;
        }
      }

      if (curly) {
        final cxp = (mx - cx) / (headR * 1.18);
        final cyp = (my - (headY + headR * 0.38)) / (headR * 0.92);
        if (cxp * cxp + cyp * cyp <= 1.0 && my > headY + headR * 0.26) {
          r = hair[0].toDouble();
          g = hair[1].toDouble();
          b = hair[2].toDouble();
        }
      }

      if (cap &&
          my >= headY + headR * 0.42 &&
          my <= headY + headR * 1.18 &&
          (mx - cx).abs() <= headR * 1.05) {
        r = 216;
        g = 74;
        b = 64;
      }

      if (bow &&
          (mx - (cx + headR * 0.65)).abs() < headR * 0.28 &&
          (my - (headY + headR * 0.72)).abs() < headR * 0.22) {
        r = 242;
        g = 104;
        b = 148;
      }

      return e.rgb(r, g, b);
    }

    switch (itemId) {
      case 'item_grandparent':
        const bgTop = [250, 224, 174];
        const bgBot = [226, 186, 128];
        if (mx < 0.50) {
          return paintSingle(
            bgTop: bgTop,
            bgBot: bgBot,
            skin: const [198, 146, 108],
            hair: const [226, 226, 230],
            shirt: const [212, 162, 68],
            cx: 0.29,
            headY: 0.60,
            headR: 0.16,
            torsoW: 0.24,
            glasses: true,
          );
        }
        return paintSingle(
          bgTop: bgTop,
          bgBot: bgBot,
          skin: const [204, 152, 114],
          hair: const [232, 232, 236],
          shirt: const [66, 148, 152],
          cx: 0.71,
          headY: 0.59,
          headR: 0.16,
          torsoW: 0.24,
          glasses: true,
          bun: true,
        );
      case 'item_mom':
        return paintSingle(
          bgTop: const [252, 214, 186],
          bgBot: const [236, 172, 142],
          skin: const [204, 150, 112],
          hair: const [74, 46, 32],
          shirt: const [228, 106, 92],
          longHair: true,
        );
      case 'item_dad':
        return paintSingle(
          bgTop: const [196, 226, 246],
          bgBot: const [148, 188, 222],
          skin: const [192, 138, 100],
          hair: const [52, 36, 28],
          shirt: const [54, 96, 136],
          beard: true,
        );
      case 'item_brother':
        return paintSingle(
          bgTop: const [192, 234, 218],
          bgBot: const [142, 202, 182],
          skin: const [200, 146, 108],
          hair: const [48, 34, 26],
          shirt: const [56, 136, 214],
          curly: true,
        );
      case 'item_sister':
        return paintSingle(
          bgTop: const [246, 212, 232],
          bgBot: const [222, 172, 204],
          skin: const [206, 152, 114],
          hair: const [64, 40, 28],
          shirt: const [238, 186, 68],
          longHair: true,
          bow: true,
        );
      case 'item_baby':
        return paintSingle(
          bgTop: const [252, 242, 198],
          bgBot: const [236, 218, 156],
          skin: const [214, 164, 128],
          hair: const [82, 54, 38],
          shirt: const [128, 196, 236],
          headY: 0.64,
          headR: 0.22,
          torsoW: 0.30,
          baby: true,
        );
      case 'item_family':
        const bgTop = [252, 224, 176];
        const bgBot = [228, 184, 128];
        if (my > 0.44) {
          if (mx < 0.50) {
            return paintSingle(
              bgTop: bgTop,
              bgBot: bgBot,
              skin: const [192, 138, 100],
              hair: const [52, 36, 28],
              shirt: const [54, 96, 136],
              cx: 0.30,
              headY: 0.72,
              headR: 0.14,
              torsoW: 0.22,
              beard: true,
            );
          }
          return paintSingle(
            bgTop: bgTop,
            bgBot: bgBot,
            skin: const [204, 150, 112],
            hair: const [74, 46, 32],
            shirt: const [228, 106, 92],
            cx: 0.70,
            headY: 0.72,
            headR: 0.14,
            torsoW: 0.22,
            longHair: true,
          );
        }
        if (mx < 0.50) {
          return paintSingle(
            bgTop: bgTop,
            bgBot: bgBot,
            skin: const [202, 148, 110],
            hair: const [52, 36, 28],
            shirt: const [66, 156, 216],
            cx: 0.33,
            headY: 0.42,
            headR: 0.12,
            torsoW: 0.18,
          );
        }
        return paintSingle(
          bgTop: bgTop,
          bgBot: bgBot,
          skin: const [206, 152, 114],
          hair: const [64, 40, 28],
          shirt: const [238, 186, 68],
          cx: 0.67,
          headY: 0.42,
          headR: 0.12,
          torsoW: 0.18,
          bow: true,
        );
      case 'item_boy':
        return paintSingle(
          bgTop: const [184, 230, 244],
          bgBot: const [132, 194, 216],
          skin: const [198, 144, 106],
          hair: const [48, 34, 26],
          shirt: const [72, 168, 98],
          cap: true,
        );
      case 'item_girl':
        return paintSingle(
          bgTop: const [252, 224, 206],
          bgBot: const [236, 186, 162],
          skin: const [204, 152, 114],
          hair: const [58, 36, 26],
          shirt: const [226, 102, 134],
          longHair: true,
          bow: true,
        );
      case 'item_friend':
      default:
        return paintSingle(
          bgTop: const [212, 238, 202],
          bgBot: const [162, 206, 152],
          skin: const [172, 118, 82],
          hair: const [40, 28, 22],
          shirt: const [242, 198, 66],
          curly: true,
        );
    }
  }
}
