import 'dart:math' as math;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/first_quest_tip.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _Edge { start, end, top, bottom }

/// A note painted behind two hit targets. Its text, background and pointer
/// deliberately let taps fall through to the room.
abstract final class FirstQuestCard {
  static Widget? place({
    required BuildContext context,
    required FirstQuestTip? tip,
    required String name,
    required Rect target,
    required Rect viewport,
    required List<Rect> avoid,
    required VoidCallback skip,
    required VoidCallback close,
  }) {
    final (before, accent, after) = switch (tip) {
      FirstQuestTip.greeting => TownWording.greetTip(name),
      FirstQuestTip.microphone => TownWording.micTip(name),
      FirstQuestTip.word || FirstQuestTip.wordRetry => TownWording.wordTip,
      FirstQuestTip.need => TownWording.needTip(name),
      FirstQuestTip.ring => TownWording.ringTip,
      FirstQuestTip.ownNeed => TownWording.ownNeedTip,
      FirstQuestTip.useHeld => TownWording.useHeldTip,
      FirstQuestTip.cleanup => TownWording.cleanupTip,
      FirstQuestTip.bed => TownWording.bedTip,
      null => (TownWording.tipsOff, '', ''),
    };
    final ideal = switch (tip) {
      FirstQuestTip.greeting => 180.0,
      FirstQuestTip.microphone => 250.0,
      FirstQuestTip.need => 210.0,
      FirstQuestTip.ring => 130.0,
      FirstQuestTip.ownNeed => 150.0,
      FirstQuestTip.useHeld => 172.0,
      FirstQuestTip.cleanup => 140.0,
      FirstQuestTip.bed => 220.0,
      _ => 222.0,
    };
    final note = tip == null;
    final scaler = MediaQuery.textScalerOf(context);
    // Leave both map and ring exposed when the note shares their row.
    final freeLeft = target.left - viewport.left;
    final freeRight = viewport.right - target.right;
    final noteEdge = freeLeft >= freeRight ? _Edge.end : _Edge.start;
    final maxWidth = note ? math.max(freeLeft, freeRight) - 68 : viewport.width;
    final width = math.min(maxWidth, math.max(ideal, scaler.scale(130)));
    if (width < 130) return null;
    // The bundled font lacks the arrow. Keep this note fully offline.
    final arrowSize = scaler.scale(14);
    final span = TextSpan(
      style: NocheType.button.copyWith(
        height: 19 / 14,
        color: NocheColors.text,
      ),
      children: [
        if (note) ...[
          TextSpan(text: before.split('→').first),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: NocheIcon(
              const NocheIconData([
                NocheIconShape('M3 12H21M14 5L21 12L14 19'),
              ]),
              size: arrowSize,
              color: NocheColors.text,
            ),
          ),
          TextSpan(text: before.split('→').last),
        ] else
          TextSpan(
            text: tip == FirstQuestTip.ownNeed
                ? '${before.trimRight()}\n'
                : before,
          ),
        if (!note)
          TextSpan(
            text: accent,
            style: const TextStyle(
              color: NocheColors.next,
              fontWeight: FontWeight.w800,
            ),
          ),
        TextSpan(text: after),
        if (tip == FirstQuestTip.microphone)
          TextSpan(
            text: '\n${TownWording.quietTip}',
            style: NocheType.bodySmall.copyWith(
              height: 1.55,
              color: NocheColors.label,
            ),
          ),
      ],
    );
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    );
    if (note) {
      painter.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: Size.square(arrowSize),
          alignment: PlaceholderAlignment.middle,
        ),
      ]);
    }
    painter.layout(maxWidth: width - 26);
    final height = painter.height.ceilToDouble() + (note ? 16 : 52);
    painter.dispose();
    if (height > viewport.height) return null;
    final directions = switch (tip) {
      FirstQuestTip.greeting ||
      FirstQuestTip.ownNeed ||
      FirstQuestTip.cleanup => [_Edge.end, _Edge.start, _Edge.bottom],
      FirstQuestTip.useHeld => [
        _Edge.top,
        target.center.dx > viewport.center.dx ? _Edge.end : _Edge.start,
      ],
      FirstQuestTip.ring => [_Edge.top],
      FirstQuestTip.need => [_Edge.bottom, _Edge.end, _Edge.start, _Edge.top],
      null => [noteEdge],
      _ => [_Edge.bottom],
    };
    for (final edge in directions) {
      final center = target.center;
      var dx = switch (edge) {
        _Edge.end => target.left - 12 - width,
        _Edge.start => target.right + 12,
        _ => (center.dx - width / 2).clamp(
          viewport.left,
          viewport.right - width,
        ),
      };
      var dy = switch (edge) {
        _Edge.top => target.bottom + 10,
        _Edge.bottom => target.top - 12 - height,
        _ when tip == FirstQuestTip.useHeld => target.top.clamp(
          viewport.top,
          viewport.bottom - height,
        ),
        _ => (center.dy - height / 2).clamp(
          viewport.top,
          viewport.bottom - height,
        ),
      };
      // A narrow phone may need the row below the room title.
      if (tip == FirstQuestTip.ring &&
          edge == _Edge.top &&
          dx < viewport.center.dx + scaler.scale(54)) {
        dy += NocheSize.touch + 4;
      }
      // If neither side fits, point down from above the bubble and actors.
      if (edge == _Edge.bottom &&
          (tip == FirstQuestTip.ownNeed || tip == FirstQuestTip.greeting)) {
        for (final rect in avoid) {
          if (Rect.fromLTWH(dx, dy, width, height).overlaps(rect.inflate(3))) {
            dy = rect.top - 10 - height;
          }
        }
      }
      if (edge == _Edge.bottom && tip == FirstQuestTip.cleanup) {
        final lo = math.max(viewport.left, center.dx - (width - 16));
        final hi = math.min(viewport.right - width, center.dx - 16);
        bool free(double x) => !avoid.any(
          (r) => Rect.fromLTWH(x, dy, width, height).overlaps(r.inflate(3)),
        );
        final places =
            [
                dx,
                for (final r in avoid) ...[r.right + 3, r.left - 3 - width],
              ].where((x) => x >= lo && x <= hi && free(x)).toList()
              ..sort((a, b) => (a - dx).abs().compareTo((b - dx).abs()));
        if (places.isEmpty) continue;
        dx = places.first;
      }
      dx = dx.roundToDouble().clamp(viewport.left, viewport.right - width);
      dy = dy.roundToDouble().clamp(viewport.top, viewport.bottom - height);
      final box = Rect.fromLTWH(dx, dy, width, height);
      if (box.intersect(viewport) != box ||
          avoid.any((r) => box.overlaps(r.inflate(3)))) {
        continue;
      }
      final vertical = edge == _Edge.top || edge == _Edge.bottom;
      final offset = vertical
          ? (center.dx - dx).clamp(16.0, width - 16)
          : (center.dy - dy).clamp(16.0, height - 16);
      return PositionedDirectional(
        start: dx,
        top: dy,
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            IgnorePointer(
              child: CustomPaint(
                painter: _NoteBackground(edge, offset, note),
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    13,
                    note ? 8 : 11,
                    13,
                    0,
                  ),
                  child: Semantics(
                    label: note ? TownWording.tipsOff : null,
                    excludeSemantics: note,
                    child: RichText(text: span, textScaler: scaler),
                  ),
                ),
              ),
            ),
            if (!note)
              Align(
                alignment: AlignmentDirectional.bottomCenter,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _button(
                      TownWording.skipTips,
                      skip,
                      width - 46,
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 13),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              TownWording.skipTips,
                              style: NocheType.tabLabel.copyWith(
                                color: NocheColors.label,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _button(
                      TownWording.closeTip,
                      close,
                      44,
                      const Center(
                        child: NocheIcon(
                          NocheIcons.close,
                          size: 18,
                          color: NocheColors.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    return null;
  }

  static Widget _button(
    String label,
    VoidCallback tap,
    double width,
    Widget child,
  ) => Semantics(
    button: true,
    label: label,
    onTap: tap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: SizedBox(height: 40, width: math.min(width, 84), child: child),
    ),
  );
}

class _NoteBackground extends CustomPainter {
  const _NoteBackground(this.edge, this.offset, this.note);
  final _Edge edge;
  final double offset;
  final bool note;

  @override
  void paint(Canvas canvas, Size size) {
    final body = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      );
    final center = switch (edge) {
      _Edge.top => Offset(offset, 0),
      _Edge.bottom => Offset(offset, size.height),
      _Edge.end => Offset(size.width, offset),
      _Edge.start => Offset(0, offset),
    };
    final arrow = Path()
      ..moveTo(center.dx, center.dy - 8)
      ..relativeLineTo(8, 8)
      ..relativeLineTo(-8, 8)
      ..relativeLineTo(-8, -8)
      ..close();
    final path = Path.combine(PathOperation.union, body, arrow);
    canvas.drawShadow(path, NocheColors.ground, 8, true);
    canvas.drawPath(
      path,
      Paint()..color = note ? NocheColors.chip : NocheColors.ground,
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = note ? 1 : 1.5
        ..color = note ? NocheColors.line : NocheColors.next,
    );
  }

  @override
  bool shouldRepaint(_NoteBackground old) =>
      old.edge != edge || old.offset != offset || old.note != note;
}
