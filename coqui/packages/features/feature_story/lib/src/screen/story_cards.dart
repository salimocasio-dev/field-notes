/// Landscape answer cards in the end half for frame-2 scenes.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart' show Ctx;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show PixelView, pixelViewScale;
import 'package:feature_story/src/runner/band_signs.dart';
import 'package:feature_story/src/runner/story_runner.dart';
import 'package:material_ui/material_ui.dart';

class _CardRepaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Renders a frame-2 scene's answer cards (`W['resp']`) in the end half when
/// playing in landscape, each drawn at a whole-number pixel scale with no
/// smoothing.
class StoryLandscapeCards extends StatefulWidget {
  const StoryLandscapeCards({
    super.key,
    required this.runner,
    required this.cards,
    required this.repaint,
    required this.onTapCard,
    required this.maxCardHeight,
  });

  final StoryRunner runner;
  final List<String> cards;
  final Listenable repaint;
  final void Function(String card) onTapCard;
  final double maxCardHeight;

  @override
  State<StoryLandscapeCards> createState() => _StoryLandscapeCardsState();
}

class _StoryLandscapeCardsState extends State<StoryLandscapeCards> {
  static const double _cardGap = 12.0;
  static const double _borderWidth = 3.0;

  final Map<String, ({Uint32List pixels, Ctx ctx})> _buffers = {};
  final _CardRepaint _cardRepaint = _CardRepaint();

  @override
  void initState() {
    super.initState();
    widget.repaint.addListener(_onRepaint);
    _syncAndDraw();
  }

  @override
  void didUpdateWidget(StoryLandscapeCards old) {
    super.didUpdateWidget(old);
    if (widget.repaint != old.repaint) {
      old.repaint.removeListener(_onRepaint);
      widget.repaint.addListener(_onRepaint);
    }
    if (!_listEquals(widget.cards, old.cards) || widget.runner != old.runner) {
      _syncAndDraw();
    }
  }

  @override
  void dispose() {
    widget.repaint.removeListener(_onRepaint);
    _cardRepaint.dispose();
    super.dispose();
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onRepaint() {
    _syncAndDraw();
    _cardRepaint.ping();
  }

  void _syncAndDraw() {
    final active = widget.cards.toSet();
    _buffers.removeWhere((k, _) => !active.contains(k));
    const side = BandSigns.cardPictureSide;
    for (final k in widget.cards) {
      final buf = _buffers.putIfAbsent(k, () {
        final pixels = Uint32List(side * side);
        return (pixels: pixels, ctx: Ctx(pixels, side, side));
      });
      buf.pixels.fillRange(0, buf.pixels.length, 0);
      widget.runner.drawAnswerCard(k, buf.ctx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.cards;
    if (cards.isEmpty) return const SizedBox.shrink();
    final dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.of(context).devicePixelRatio;
    return LayoutBuilder(
      builder: (context, constraints) {
        final n = cards.length;
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : (BandSigns.cardPictureSide.toDouble() + _borderWidth * 2) * n +
                  _cardGap * (n - 1);
        final perCardW = (maxW - (n - 1) * _cardGap) / n;
        final sideLimit = math.max(
          0.0,
          math.min(perCardW, widget.maxCardHeight) - _borderWidth * 2,
        );
        final scale = pixelViewScale(
          availableWidth: sideLimit,
          devicePixelRatio: dpr,
          width: BandSigns.cardPictureSide,
        );
        final cardSidePt = BandSigns.cardPictureSide * scale / dpr;

        return Center(
          child: ListenableBuilder(
            listenable: _cardRepaint,
            builder: (context, _) {
              final spottedCard = widget.runner.spottedAnswerCard;
              return KeyedSubtree(
                key: const ValueKey('story_landscape_cards'),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: _cardGap),
                      _buildCard(cards[i], cardSidePt, spottedCard == cards[i]),
                    ],
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildCard(String k, double cardSidePt, bool spotted) {
    final buf = _buffers[k]!;
    return Semantics(
      key: ValueKey('story_landscape_card_$k'),
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onTapCard(k),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NocheSize.grid),
            border: spotted
                ? Border.all(color: NocheColors.next, width: _borderWidth)
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(_borderWidth),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: cardSidePt,
                height: cardSidePt,
                child: PixelView(
                  pixels: buf.pixels,
                  width: BandSigns.cardPictureSide,
                  height: BandSigns.cardPictureSide,
                  repaint: _cardRepaint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
