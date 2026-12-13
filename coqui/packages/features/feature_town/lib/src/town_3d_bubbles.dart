import 'package:coqui_ui/coqui_ui.dart' show NocheColors;
import 'package:material_ui/material_ui.dart';

/// Smooth GPU vector thought cloud painter for 3D room actors and cues.
abstract final class Town3dBubbles {
  static const Color _gold = NocheColors.next;
  static final Color _goldSoft = Color.lerp(
    NocheColors.next,
    NocheColors.text,
    0.42,
  )!;
  static const Color _cream = NocheColors.sepiaPage;
  static const Color _creamShade = NocheColors.sepiaRule;
  static const Color _outline = NocheColors.sepiaText;

  /// Paints a smooth anti-aliased thought cloud inside [rect] with trailing dots
  /// and invokes [content] with the padded inner rectangle.
  static void paintThoughtCloud(
    Canvas canvas,
    Rect rect, {
    bool gold = false,
    void Function(Rect inner)? content,
  }) {
    final fill = gold ? _goldSoft : _cream;
    final shade = gold ? _gold : _creamShade;
    final border = gold ? _gold : _outline;
    final cx = rect.center.dx;
    final cloudBottom = rect.bottom - 16.0;
    final cloudRect = Rect.fromLTRB(
      rect.left + 2.0,
      rect.top + 2.0,
      rect.right - 2.0,
      cloudBottom,
    );
    final cloudCy = cloudRect.center.dy;
    final cw = cloudRect.width;
    final ch = cloudRect.height;

    final cloud = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx, cloudCy + 1.0),
          width: cw * 0.88,
          height: ch * 0.84,
        ),
      )
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx - cw * 0.24, cloudCy - 2.0),
          width: cw * 0.48,
          height: ch * 0.62,
        ),
      )
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx + cw * 0.24, cloudCy - 2.0),
          width: cw * 0.48,
          height: ch * 0.62,
        ),
      )
      ..addOval(
        Rect.fromCenter(
          center: Offset(cx, cloudCy - ch * 0.14),
          width: cw * 0.56,
          height: ch * 0.62,
        ),
      );
    final dot1 = Rect.fromCenter(
      center: Offset(cx - 5.0, rect.bottom - 10.0),
      width: 9.0,
      height: 7.0,
    );
    final dot2 = Rect.fromCenter(
      center: Offset(cx - 12.0, rect.bottom - 3.5),
      width: 5.5,
      height: 5.0,
    );

    final borderPaint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;
    canvas.drawPath(cloud, Paint()..color = shade);
    canvas.save();
    canvas.clipPath(cloud);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, cloudCy - 3.0),
        width: cw * 0.92,
        height: ch * 0.82,
      ),
      Paint()..color = fill,
    );
    canvas.restore();
    canvas.drawPath(cloud, borderPaint);

    for (final dot in [dot1, dot2]) {
      canvas.drawOval(dot, Paint()..color = fill);
      canvas.drawOval(dot, borderPaint);
    }

    content?.call(cloudRect.deflate(6.0));
  }
}
