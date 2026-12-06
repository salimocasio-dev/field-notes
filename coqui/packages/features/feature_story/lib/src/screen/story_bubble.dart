/// The speech bubble over the picture (index.html `#bub`), styled with Noche tokens.
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_story/src/motion.dart';
import 'package:feature_story/src/runner/bubble_place.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_story/src/runner/bubble_place.dart' show bubbleMaxWidth;

const EdgeInsetsDirectional _bubblePadding = EdgeInsetsDirectional.fromSTEB(
  11,
  5,
  11,
  6,
);
const double _bubblePadH = 22.0;
const double _bubblePadV = 11.0;
const double _bubbleBorderWidth = 3.0;
const double _bubbleChromeW = _bubblePadH + 2 * _bubbleBorderWidth;
const double _bubbleChromeH = _bubblePadV + 2 * _bubbleBorderWidth;
const double _bubbleIconSize = 28.0;
const double _bubbleTickGap = 8.0;
const double _bubbleTurnMinWidth = 56.0;
const double _bubbleTurnMinHeight = 44.0;

/// The bubble's text: bold 18 px on a line of 24, centred, dark ink on light surface.
final TextStyle bubbleTextStyle = NocheType.row.copyWith(
  fontWeight: FontWeight.w700,
  color: NocheColors.lessonGround,
);

/// The text style a speech bubble uses for [language].
TextStyle bubbleTextStyleFor(Language? language) {
  final lang = language ?? Language.spanish;
  return NocheType.forScript(bubbleTextStyle, lang.script);
}

/// Measures the text inside a speech bubble using the exact [TextStyle],
/// direction, locale, alignment and width constraint that [StoryBubbleBody]
/// lays out with.
Size measureBubbleText(
  String text, {
  required double maxWidth,
  Language? language,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final lang = language ?? Language.spanish;
  final painter = TextPainter(
    text: TextSpan(text: text, style: bubbleTextStyleFor(lang)),
    textAlign: TextAlign.center,
    textDirection: lang.uiTextDirection,
    locale: lang.uiLocale,
    textScaler: textScaler,
  )..layout(maxWidth: math.max(0.0, maxWidth));
  final size = painter.size;
  painter.dispose();
  return size;
}

/// Measures a speech bubble's outer box (`bw × bh`) for [kind] and [text]
/// under [maxWidth], matching [StoryBubbleBody] exactly.
Size measureStoryBubble({
  required BubbleKind kind,
  required String text,
  required double maxWidth,
  Language? language,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final cap = maxWidth.isFinite ? math.max(0.0, maxWidth) : double.infinity;
  switch (kind) {
    case BubbleKind.words:
      final textSize = measureBubbleText(
        text,
        maxWidth: math.max(0.0, cap - _bubbleChromeW),
        language: language,
        textScaler: textScaler,
      );
      final w = math.min(cap, textSize.width + _bubbleChromeW);
      return Size(w, textSize.height + _bubbleChromeH);
    case BubbleKind.mic:
    case BubbleKind.dots:
      final w = math.min(
        cap,
        math.max(_bubbleTurnMinWidth, _bubbleIconSize + _bubbleChromeW),
      );
      final h = math.max(
        _bubbleTurnMinHeight,
        _bubbleIconSize + _bubbleChromeH,
      );
      return Size(w, h);
    case BubbleKind.tick:
      if (text.isEmpty) {
        final w = math.min(
          cap,
          math.max(_bubbleTurnMinWidth, _bubbleIconSize + _bubbleChromeW),
        );
        final h = math.max(
          _bubbleTurnMinHeight,
          _bubbleIconSize + _bubbleChromeH,
        );
        return Size(w, h);
      }
      final textMaxW = math.max(
        0.0,
        cap - _bubbleChromeW - _bubbleIconSize - _bubbleTickGap,
      );
      final textSize = measureBubbleText(
        text,
        maxWidth: textMaxW,
        language: language,
        textScaler: textScaler,
      );
      final contentW = _bubbleIconSize + _bubbleTickGap + textSize.width;
      final contentH = math.max(_bubbleIconSize, textSize.height);
      final w = math.min(
        cap,
        math.max(_bubbleTurnMinWidth, contentW + _bubbleChromeW),
      );
      final h = math.max(_bubbleTurnMinHeight, contentH + _bubbleChromeH);
      return Size(w, h);
  }
}

/// A bubble's body: `NocheColors.text` surface, 3 px `NocheColors.lessonGround`
/// border, 12 px corners, 5/11/6 px padding. The tail is drawn by the caller.
class StoryBubbleBody extends StatefulWidget {
  const StoryBubbleBody({
    super.key,
    required this.kind,
    required this.text,
    required this.estate,
    this.reduceMotion = false,
    this.language,
  });

  final BubbleKind kind;
  final String text;

  /// `data-e`: the mic's state while a turn is on.
  final String estate;
  final bool reduceMotion;

  /// Course language for text direction, script font, and locale.
  final Language? language;

  @override
  State<StoryBubbleBody> createState() => _StoryBubbleBodyState();
}

class _StoryBubbleBodyState extends State<StoryBubbleBody>
    with TickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: StoryMotion.bubbleLoopCycle,
  );

  bool get _moves =>
      !widget.reduceMotion &&
      ((widget.kind == BubbleKind.mic && widget.estate == 'listening') ||
          widget.kind == BubbleKind.dots);

  @override
  void initState() {
    super.initState();
    if (_moves) _a.repeat();
  }

  @override
  void didUpdateWidget(StoryBubbleBody old) {
    super.didUpdateWidget(old);
    if (_moves) {
      if (!_a.isAnimating) _a.repeat();
    } else {
      _a.stop();
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  Language get _lang => widget.language ?? Language.spanish;

  TextStyle get _textStyle => bubbleTextStyleFor(_lang);

  Widget _content() {
    switch (widget.kind) {
      case BubbleKind.words:
        return Text(
          widget.text,
          textAlign: TextAlign.center,
          textDirection: _lang.uiTextDirection,
          locale: _lang.uiLocale,
          style: _textStyle,
        );
      case BubbleKind.mic:
        final listening = widget.estate == 'listening';
        return AnimatedBuilder(
          animation: _a,
          builder: (context, _) => Transform.scale(
            scale: listening && !widget.reduceMotion
                ? 1 + .25 * (1 - (2 * _a.value - 1).abs())
                : 1,
            child: NocheIcon(
              NocheIcons.mic,
              size: _bubbleIconSize,
              color: listening
                  ? NocheColors.listening
                  : NocheColors.lessonGround,
            ),
          ),
        );
      case BubbleKind.dots:
        return AnimatedBuilder(
          animation: _a,
          builder: (context, _) => SizedBox(
            width: _bubbleIconSize,
            height: _bubbleIconSize,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Opacity(
                    opacity: widget.reduceMotion
                        ? 1
                        : (.3 + .7 * _dotLevel(i * .15)).clamp(.3, 1),
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: NocheColors.lessonGround,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      case BubbleKind.tick:
        return Directionality(
          textDirection: _lang.uiTextDirection,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NocheIcon(
                NocheIcons.check,
                size: _bubbleIconSize,
                strokeWidth: 3,
                color: NocheColors.right,
              ),
              if (widget.text.isNotEmpty) ...[
                const SizedBox(width: _bubbleTickGap),
                Flexible(
                  child: Text(
                    widget.text,
                    textAlign: TextAlign.center,
                    textDirection: _lang.uiTextDirection,
                    locale: _lang.uiLocale,
                    style: _textStyle,
                  ),
                ),
              ],
            ],
          ),
        );
    }
  }

  double _dotLevel(double delay) {
    final c = (_a.value * 1.2 / .9 - delay / .9) % 1;
    return c < .35
        ? c / .35
        : c < .7
        ? 1 - (c - .35) / .35
        : 0;
  }

  @override
  Widget build(BuildContext context) {
    final turn = widget.kind != BubbleKind.words;
    final textScaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = measureStoryBubble(
          kind: widget.kind,
          text: widget.text,
          maxWidth: constraints.maxWidth,
          language: widget.language,
          textScaler: textScaler,
        );
        return SizedBox(
          width: constraints.constrainWidth(size.width),
          height: constraints.constrainHeight(size.height),
          child: Container(
            constraints: turn
                ? const BoxConstraints(
                    minWidth: _bubbleTurnMinWidth,
                    minHeight: _bubbleTurnMinHeight,
                  )
                : null,
            padding: _bubblePadding,
            alignment: turn ? AlignmentDirectional.center : null,
            decoration: BoxDecoration(
              color: NocheColors.text,
              border: Border.all(
                color: NocheColors.lessonGround,
                width: _bubbleBorderWidth,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _content(),
          ),
        );
      },
    );
  }
}

/// A tail: the light triangle with its dark edge, as the `::before` and `::after` of `#bub` draw it.
class _TailPainter extends CustomPainter {
  const _TailPainter(this.mode);

  final BubbleSideMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = Paint()..color = NocheColors.lessonGround;
    final surface = Paint()..color = NocheColors.text;
    switch (mode) {
      case BubbleSideMode.above:
        canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(16, 0)
            ..lineTo(8, 9)
            ..close(),
          dark,
        );
        canvas.drawPath(
          Path()
            ..moveTo(3, 0)
            ..lineTo(13, 0)
            ..lineTo(8, 6)
            ..close(),
          surface,
        );
      case BubbleSideMode.right:
        canvas.drawPath(
          Path()
            ..moveTo(9, 0)
            ..lineTo(9, 16)
            ..lineTo(0, 8)
            ..close(),
          dark,
        );
        canvas.drawPath(
          Path()
            ..moveTo(9, 3)
            ..lineTo(9, 13)
            ..lineTo(3, 8)
            ..close(),
          surface,
        );
      case BubbleSideMode.left:
        canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(0, 16)
            ..lineTo(9, 8)
            ..close(),
          dark,
        );
        canvas.drawPath(
          Path()
            ..moveTo(0, 3)
            ..lineTo(0, 13)
            ..lineTo(6, 8)
            ..close(),
          surface,
        );
    }
  }

  @override
  bool shouldRepaint(_TailPainter old) => old.mode != mode;
}

/// Where a bubble stands and the bubble itself, over a stage of [stage] size.
///
/// The bubble takes no touch: a finger on it goes through to the picture under it,
/// as in the old page (`#bub{pointer-events:none}`).
class StoryBubbleLayer extends StatelessWidget {
  const StoryBubbleLayer({
    super.key,
    required this.visible,
    required this.kind,
    required this.text,
    required this.estate,
    required this.placementFor,
    this.reduceMotion = false,
    this.language,
  });

  final bool visible;
  final BubbleKind kind;
  final String text;
  final String estate;

  /// Where it stands, given its measured size; null hides it (the speaker cannot be seen).
  final BubblePlacement? Function(Size bubble) placementFor;
  final bool reduceMotion;

  /// Course language for the text inside the bubble.
  final Language? language;

  @override
  Widget build(BuildContext context) {
    final first = placementFor(const Size(0, 0));
    if (!visible || first == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomSingleChildLayout(
        delegate: _BubbleDelegate(placementFor, first.maxWidth),
        child: AnimatedOpacity(
          opacity: 1,
          duration: StoryMotion.bubbleFade,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              StoryBubbleBody(
                kind: kind,
                text: text,
                estate: estate,
                reduceMotion: reduceMotion,
                language: language,
              ),
              Positioned.fill(child: _TailAnchor(placementFor: placementFor)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tail, placed from the bubble's own size in physical scene coordinates
/// (unmirrored pixel scene).
class _TailAnchor extends StatelessWidget {
  const _TailAnchor({required this.placementFor});

  final BubblePlacement? Function(Size bubble) placementFor;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: LayoutBuilder(
      builder: (context, c) {
        final p = placementFor(Size(c.maxWidth, c.maxHeight));
        if (p == null) return const SizedBox.shrink();
        switch (p.mode) {
          case BubbleSideMode.above:
            return Stack(
              clipBehavior: Clip.none,
              children: [
                PositionedDirectional(
                  start: (p.tail ?? c.maxWidth / 2) - 8,
                  bottom: -11,
                  child: const CustomPaint(
                    size: Size(16, 9),
                    painter: _TailPainter(BubbleSideMode.above),
                  ),
                ),
              ],
            );
          case BubbleSideMode.right:
            return Stack(
              clipBehavior: Clip.none,
              children: [
                PositionedDirectional(
                  start: -11,
                  top: c.maxHeight / 2 - 8,
                  child: const CustomPaint(
                    size: Size(9, 16),
                    painter: _TailPainter(BubbleSideMode.right),
                  ),
                ),
              ],
            );
          case BubbleSideMode.left:
            return Stack(
              clipBehavior: Clip.none,
              children: [
                PositionedDirectional(
                  end: -11,
                  top: c.maxHeight / 2 - 8,
                  child: const CustomPaint(
                    size: Size(9, 16),
                    painter: _TailPainter(BubbleSideMode.left),
                  ),
                ),
              ],
            );
        }
      },
    ),
  );
}

class _BubbleDelegate extends SingleChildLayoutDelegate {
  _BubbleDelegate(this.placementFor, this.sideMax);

  final BubblePlacement? Function(Size bubble) placementFor;
  final double? sideMax;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: sideMax ?? constraints.maxWidth * .72);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final p = placementFor(childSize);
    if (p == null) return Offset(-10000, -10000);
    switch (p.mode) {
      case BubbleSideMode.above:
        return Offset(
          p.left - childSize.width / 2,
          p.top - childSize.height - 10,
        );
      case BubbleSideMode.right:
        return Offset(p.left, p.top - childSize.height / 2);
      case BubbleSideMode.left:
        return Offset(p.left - childSize.width, p.top - childSize.height / 2);
    }
  }

  @override
  bool shouldRelayout(_BubbleDelegate old) => true;
}
