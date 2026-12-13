import 'dart:math' as math;

import 'package:coqui_ui/coqui_ui.dart' show NocheColors;
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:material_ui/material_ui.dart';

/// Smooth GPU vector painters and badge placement for the 7 wordless
/// house-loop need icons ([RoomNeedIcon]) and microphone cue.
abstract final class TownNeedIcons {
  static const Color _gold = NocheColors.next;
  static final Color _goldSoft = Color.lerp(
    NocheColors.next,
    NocheColors.text,
    0.42,
  )!;
  static const Color _sky = NocheColors.listening;
  static const Color _cream = NocheColors.sepiaPage;
  static const Color _outline = NocheColors.sepiaText;
  static const Color _woodDark = NocheColors.sepiaLabel;
  static const Color _rose = NocheColors.other;
  static final Color _waterBlue = Color.lerp(
    NocheColors.listening,
    NocheColors.bar,
    0.35,
  )!;
  static final Color _waterLight = Color.lerp(
    NocheColors.listening,
    NocheColors.text,
    0.45,
  )!;
  static final Color _juiceOrange = Color.lerp(
    NocheColors.next,
    NocheColors.sepiaPage,
    0.08,
  )!;
  static const Color _ceramic = NocheColors.dayLit;
  static const Color _ceramicShade = NocheColors.dayRule;

  /// Paints a smooth vector microphone icon fitted inside [rect].
  static void paintMicIcon(Canvas canvas, Rect rect) {
    final cx = rect.center.dx;
    final cy = rect.center.dy;
    final s = math.min(rect.width, rect.height) / 18.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, cy - 2.5 * s),
          width: 5.5 * s,
          height: 8.5 * s,
        ),
        Radius.circular(2.7 * s),
      ),
      Paint()..color = _sky,
    );
    final cradle = Path()
      ..addArc(
        Rect.fromCenter(
          center: Offset(cx, cy - 1.5 * s),
          width: 9.0 * s,
          height: 8.0 * s,
        ),
        0,
        math.pi,
      )
      ..moveTo(cx, cy + 2.5 * s)
      ..lineTo(cx, cy + 5.8 * s)
      ..moveTo(cx - 3.5 * s, cy + 5.8 * s)
      ..lineTo(cx + 3.5 * s, cy + 5.8 * s);
    canvas.drawPath(
      cradle,
      Paint()
        ..color = _woodDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * s
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Paints a smooth vector need [icon] fitted inside [rect].
  static void paintNeedIcon(Canvas canvas, RoomNeedIcon icon, Rect rect) {
    final cx = rect.center.dx;
    final cy = rect.center.dy;
    final s = math.min(rect.width, rect.height) / 18.0;

    switch (icon) {
      case RoomNeedIcon.talk:
        final bubble = Rect.fromCenter(
          center: Offset(cx, cy - 1.0 * s),
          width: 13.0 * s,
          height: 10.0 * s,
        );
        canvas.drawOval(bubble, Paint()..color = _cream);
        canvas.drawOval(
          bubble,
          Paint()
            ..color = _outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        final heart = Path()
          ..moveTo(cx, cy + 1.8 * s)
          ..cubicTo(
            cx - 4.2 * s,
            cy - 1.0 * s,
            cx - 3.6 * s,
            cy - 4.0 * s,
            cx,
            cy - 1.8 * s,
          )
          ..cubicTo(
            cx + 3.6 * s,
            cy - 4.0 * s,
            cx + 4.2 * s,
            cy - 1.0 * s,
            cx,
            cy + 1.8 * s,
          )
          ..close();
        canvas.drawPath(heart, Paint()..color = _rose);
      case RoomNeedIcon.thirstWater:
        _paintGlass(canvas, cx, cy, s, _waterBlue, _waterLight);
      case RoomNeedIcon.thirstJuice:
        _paintGlass(canvas, cx, cy, s, _juiceOrange, _goldSoft);
      case RoomNeedIcon.thirstGrey:
        _paintGlass(canvas, cx, cy, s, _ceramicShade, _ceramic);
      case RoomNeedIcon.hungry:
        final fork = Paint()
          ..color = _ceramicShade
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * s
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(cx - 5.6 * s, cy - 5.0 * s),
          Offset(cx - 5.6 * s, cy - 1.5 * s),
          fork,
        );
        canvas.drawLine(
          Offset(cx - 3.8 * s, cy - 5.0 * s),
          Offset(cx - 3.8 * s, cy - 1.5 * s),
          fork,
        );
        canvas.drawLine(
          Offset(cx - 4.7 * s, cy - 1.5 * s),
          Offset(cx - 4.7 * s, cy + 5.5 * s),
          fork,
        );
        final plateCenter = Offset(cx + 2.5 * s, cy + 0.5 * s);
        canvas.drawCircle(plateCenter, 5.2 * s, Paint()..color = _cream);
        canvas.drawCircle(
          plateCenter,
          5.2 * s,
          Paint()
            ..color = _ceramicShade
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        canvas.drawCircle(
          plateCenter,
          2.8 * s,
          Paint()
            ..color = _ceramicShade
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0 * s,
        );
      case RoomNeedIcon.tired:
        canvas.drawCircle(Offset(cx, cy), 6.2 * s, Paint()..color = _goldSoft);
        canvas.drawCircle(
          Offset(cx, cy),
          6.2 * s,
          Paint()
            ..color = _gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * s,
        );
        final eye = Paint()
          ..color = _woodDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 * s
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(cx - 3.6 * s, cy - 1.5 * s),
          Offset(cx - 1.2 * s, cy - 1.5 * s),
          eye,
        );
        canvas.drawLine(
          Offset(cx + 1.2 * s, cy - 1.5 * s),
          Offset(cx + 3.6 * s, cy - 1.5 * s),
          eye,
        );
        canvas.drawCircle(
          Offset(cx, cy + 2.4 * s),
          2.0 * s,
          Paint()..color = _rose,
        );
      case RoomNeedIcon.messy:
        canvas.save();
        canvas.translate(cx - 1.5 * s, cy - 1.5 * s);
        canvas.rotate(0.45);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: 6.0 * s,
              height: 5.0 * s,
            ),
            Radius.circular(1.0 * s),
          ),
          Paint()..color = _ceramic,
        );
        canvas.restore();
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx + 2.5 * s, cy + 4.2 * s),
            width: 7.0 * s,
            height: 3.0 * s,
          ),
          Paint()..color = _waterBlue,
        );
        canvas.drawCircle(
          Offset(cx + 3.5 * s, cy + 1.0 * s),
          1.4 * s,
          Paint()..color = _waterLight,
        );
    }
  }

  static void _paintGlass(
    Canvas canvas,
    double cx,
    double cy,
    double s,
    Color fill,
    Color glint,
  ) {
    final outer = Rect.fromCenter(
      center: Offset(cx, cy),
      width: 8.5 * s,
      height: 11.5 * s,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(outer, Radius.circular(1.5 * s)),
      Paint()..color = _cream,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(
        outer.left + 1.2 * s,
        outer.top + 4.2 * s,
        outer.right - 1.2 * s,
        outer.bottom - 1.2 * s,
        Radius.circular(1.0 * s),
      ),
      Paint()..color = fill,
    );
    canvas.drawLine(
      Offset(outer.left + 1.6 * s, outer.top + 4.8 * s),
      Offset(outer.right - 1.6 * s, outer.top + 4.8 * s),
      Paint()
        ..color = glint
        ..strokeWidth = 1.4 * s,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(outer, Radius.circular(1.5 * s)),
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3 * s,
    );
  }

  /// Places a floating badge of size `w` × `h` inside `width` × `height`
  /// near `(x, y)` while avoiding [avoid] rectangles.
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
