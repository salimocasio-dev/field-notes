/// A tappable caption word, the bubble that shows its meaning, and where a
/// Town popover goes.
library;

import 'dart:math' as math;

import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:coqui_ui/src/town_hud_buttons.dart';
import 'package:material_ui/material_ui.dart';

/// Where a popover goes.
@immutable
class TownPopoverPlacement {
  const TownPopoverPlacement({
    required this.topLeft,
    required this.above,
    required this.tailX,
  });

  /// The popover's top left corner, in the area's coordinates.
  final Offset topLeft;

  /// Whether it is above the anchor (else below).
  final bool above;

  /// The tail's tip, from the popover's left edge.
  final double tailX;

  @override
  bool operator ==(Object other) =>
      other is TownPopoverPlacement &&
      other.topLeft == topLeft &&
      other.above == above &&
      other.tailX == tailX;

  @override
  int get hashCode => Object.hash(topLeft, above, tailX);

  @override
  String toString() =>
      'TownPopoverPlacement($topLeft, above: $above, tailX: $tailX)';
}

/// Places a [popover] by [anchor] inside [area]: centred on it and kept
/// [margin] from the sides, a [gap] from the anchor.
///
/// Above when it fits there, [margin] from the top; else below when it fits
/// there, [margin] from the bottom. When neither side fits, it takes the side
/// with more room (above on a tie) and is moved to stay [margin] from the top
/// and bottom, which may lay it over the anchor: staying whole and tappable
/// comes first. One taller than the area less both margins starts at [margin].
///
/// Physical coordinates, never mirrored: the anchor is where the thing really
/// is on screen, left to right or right to left.
TownPopoverPlacement townPopoverPlacementFor({
  required Rect anchor,
  required Size popover,
  required Size area,
  double gap = 8,
  double margin = TownHud.margin,
}) {
  final maxX = area.width - margin - popover.width;
  final x = maxX < margin
      ? margin
      : (anchor.center.dx - popover.width / 2).clamp(margin, maxX);
  final yAbove = anchor.top - gap - popover.height;
  final yBelow = anchor.bottom + gap;
  final maxY = area.height - margin - popover.height;
  final bool above;
  final double y;
  if (yAbove >= margin) {
    above = true;
    y = yAbove;
  } else if (yBelow <= maxY) {
    above = false;
    y = yBelow;
  } else {
    final roomAbove = anchor.top - gap - margin;
    final roomBelow = area.height - margin - anchor.bottom - gap;
    above = roomAbove >= roomBelow;
    y = maxY < margin ? margin : (above ? yAbove : yBelow).clamp(margin, maxY);
  }
  final tailX = popover.width < 32
      ? popover.width / 2
      : (anchor.center.dx - x).clamp(16.0, popover.width - 16);
  return TownPopoverPlacement(
    topLeft: Offset(x, y),
    above: above,
    tailX: tailX,
  );
}

/// A caption word that can be tapped: 44 tall at its natural width, with 3.5 px
/// at each side.
class TownCaptionWord extends StatelessWidget {
  const TownCaptionWord({
    super.key,
    required this.text,
    required this.onTap,
    this.selected = false,
    this.style,
    this.textDirection,
    this.script = 'Latn',
    this.locale,
    this.syllables = const [],
    this.litSyllables = const {},
  });

  /// The whole word, which a screen reader says.
  final String text;
  final VoidCallback? onTap;

  /// Whether this word's meaning is showing.
  final bool selected;
  final TextStyle? style;
  final TextDirection? textDirection;
  final String script;
  final Locale? locale;

  /// The word in syllables, for example `['Ma', 'mi?']`. With two or more they
  /// are drawn as one token that never wraps, joined by " — ", and [text] is
  /// not drawn (pass the whole word as [text]: it is what a screen reader
  /// says). With fewer than two, [text] is drawn as it is.
  final List<String> syllables;

  /// The indexes of [syllables] drawn in [NocheColors.next]: `{0}` lights
  /// "Ma". Pass every index to light the whole word.
  final Set<int> litSyllables;

  @override
  Widget build(BuildContext context) {
    final base =
        style ??
        NocheType.forScript(
          NocheType.bodyLarge,
          script,
        ).copyWith(color: NocheColors.text);
    final Widget word;
    if (syllables.length < 2) {
      word = Text(
        text,
        textDirection: textDirection,
        locale: locale,
        style: base,
      );
    } else {
      word = Text.rich(
        TextSpan(
          children: [
            for (var i = 0; i < syllables.length; i++) ...[
              if (i > 0)
                const TextSpan(
                  text: ' — ',
                  style: TextStyle(color: NocheColors.label),
                ),
              TextSpan(
                text: syllables[i],
                style: litSyllables.contains(i)
                    ? const TextStyle(color: NocheColors.next)
                    : null,
              ),
            ],
          ],
        ),
        textDirection: textDirection,
        locale: locale,
        softWrap: false,
        maxLines: 1,
        style: base,
      );
    }
    final label = Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 3.5),
      child: word,
    );
    return Pressable(
      onPressed: onTap,
      scaleOnPress: false,
      rimRadius: BorderRadius.circular(8),
      semanticLabel: text,
      selected: selected ? true : null,
      builder: (context, _) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: TownHud.captionWordHeight),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: selected
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: NocheColors.chip,
                      border: Border(
                        bottom: BorderSide(
                          color: NocheColors.listening,
                          width: 2,
                        ),
                      ),
                    ),
                    child: label,
                  ),
                )
              : label,
        ),
      ),
    );
  }
}

/// The meaning of a tapped caption word, in a dark popover over [anchor].
///
/// It fills its parent: place it last in the Stack that holds the caption, with
/// `Positioned.fill`. [anchor] is the word's rectangle in that Stack. Touches
/// outside the bubble go through.
class TownWordMeaningBubble extends StatelessWidget {
  const TownWordMeaningBubble({
    super.key,
    required this.anchor,
    required this.word,
    required this.meaning,
    this.onReplay,
    this.replaySemanticLabel = 'Play again',
    this.textDirection,
    this.script = 'Latn',
    this.locale,
    this.meaningScript = 'Latn',
    this.meaningTextDirection,
    this.meaningLocale,
  });

  /// On the bubble's box (the tail is drawn outside it).
  static const bubbleKey = ValueKey('nocheTownWordBubble');

  /// On the replay button.
  static const replayKey = ValueKey('nocheTownWordBubbleReplay');

  final Rect anchor;
  final String word;
  final String meaning;
  final VoidCallback? onReplay;
  final String replaySemanticLabel;
  final TextDirection? textDirection;
  final String script;
  final Locale? locale;
  final String meaningScript;
  final TextDirection? meaningTextDirection;
  final Locale? meaningLocale;

  @override
  Widget build(BuildContext context) {
    // Written by the layout, read when the tail is painted afterwards.
    final placed = _Placed();
    return CustomSingleChildLayout(
      delegate: _BubbleLayout(anchor, placed),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: '$word, $meaning',
        child: CustomPaint(
          foregroundPainter: _TailPainter(anchor, placed),
          child: Container(
            key: bubbleKey,
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
            decoration: BoxDecoration(
              color: NocheColors.chip,
              border: Border.all(color: NocheColors.bar),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          word,
                          textDirection: textDirection,
                          locale: locale,
                          style: NocheType.forScript(
                            NocheType.row,
                            script,
                          ).copyWith(color: NocheColors.text),
                        ),
                        Text(
                          meaning,
                          textDirection: meaningTextDirection,
                          locale: meaningLocale,
                          style: NocheType.forScript(
                            NocheType.body,
                            meaningScript,
                          ).copyWith(color: NocheColors.label),
                        ),
                      ],
                    ),
                  ),
                ),
                if (onReplay != null) ...[const SizedBox(width: 8), _replay()],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _replay() => Pressable(
    key: replayKey,
    onPressed: onReplay,
    disc: true,
    // The rim lies on the 44 px disc, 2 px in from the 48 px target.
    rimInset: 2,
    semanticLabel: replaySemanticLabel,
    builder: (context, _) => SizedBox.square(
      dimension: NocheSize.touch,
      child: Center(
        child: Container(
          width: TownHud.disc,
          height: TownHud.disc,
          alignment: AlignmentDirectional.center,
          decoration: BoxDecoration(
            color: NocheColors.panel,
            shape: BoxShape.circle,
            border: Border.all(color: NocheColors.bar),
          ),
          child: const NocheIcon(
            NocheIcons.speaker,
            size: 22,
            color: NocheColors.text,
          ),
        ),
      ),
    ),
  );
}

class _Placed {
  TownPopoverPlacement? value;
}

class _BubbleLayout extends SingleChildLayoutDelegate {
  _BubbleLayout(this.anchor, this.placed);

  final Rect anchor;
  final _Placed placed;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0, constraints.maxWidth - 2 * TownHud.margin),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final placement = townPopoverPlacementFor(
      anchor: anchor,
      popover: childSize,
      area: size,
    );
    placed.value = placement;
    return placement.topLeft;
  }

  // Always: each build hands the painter a new holder to fill.
  @override
  bool shouldRelayout(_BubbleLayout oldDelegate) => true;
}

/// The half of a 10 px square turned 45 degrees, pointing at the word.
class _TailPainter extends CustomPainter {
  _TailPainter(this.anchor, this.placed);

  static const double _reach = 5 * math.sqrt2;

  final Rect anchor;
  final _Placed placed;

  @override
  void paint(Canvas canvas, Size size) {
    final placement = placed.value;
    if (placement == null) return;
    final x = placement.tailX;
    final out = placement.above ? 1.0 : -1.0;
    final edge = placement.above ? size.height : 0.0;
    // The fill starts 1 px inside, to cover the bubble's border at the join.
    final inside = edge - out;
    final tip = edge + out * _reach;
    final fill = Path()
      ..moveTo(x - _reach - 1, inside)
      ..lineTo(x, tip)
      ..lineTo(x + _reach + 1, inside)
      ..close();
    canvas.drawPath(fill, Paint()..color = NocheColors.chip);
    final sides = Path()
      ..moveTo(x - _reach, edge - out * 0.5)
      ..lineTo(x, tip - out * 0.5)
      ..lineTo(x + _reach, edge - out * 0.5);
    canvas.drawPath(
      sides,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = NocheColors.bar,
    );
  }

  @override
  bool shouldRepaint(_TailPainter oldDelegate) => true;
}
