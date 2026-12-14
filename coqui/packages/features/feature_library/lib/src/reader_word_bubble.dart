import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_page.dart' show SelectedWord;
import 'package:feature_library/src/reader_word_keeper.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

typedef WordBubblePlacement = ({
  double bubbleWidth,
  double bubbleHeight,
  double bubbleStart,
  double bubbleTop,
  double pointerOffsetFromBubbleStart,
  double pointerOffsetFromBubbleTop,
  bool placeAbove,
  bool placeBeside,
  bool pointerOnStartEdge,
  bool hasClip,
  String meaningText,
  bool hasMeaning,
  String? noAudioText,
  bool showLearnButton,
  String? statusText,
  TextStyle wordStyle,
  TextStyle meaningStyle,
  TextStyle noAudioStyle,
  TextStyle statusStyle,
  TextDirection wordDirection,
  Locale locale,
});

class ReaderWordBubbleOverlay extends StatefulWidget {
  const ReaderWordBubbleOverlay({
    super.key,
    required this.selected,
    required this.viewportSize,
    required this.settings,
    this.palette,
    required this.language,
    required this.onReplay,
    this.keepState,
    this.onLearnWord,
  });

  final SelectedWord? selected;
  final Size viewportSize;
  final ReaderSettings settings;
  final ReaderPalette? palette;
  final Language language;
  final ValueChanged<SelectedWord>? onReplay;
  final ReaderKeepState? keepState;
  final VoidCallback? onLearnWord;

  @override
  State<ReaderWordBubbleOverlay> createState() =>
      _ReaderWordBubbleOverlayState();
}

class _ReaderWordBubbleOverlayState extends State<ReaderWordBubbleOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this)
    ..addStatusListener(_handleStatus);

  SelectedWord? _displayed;
  bool _exiting = false;

  static bool _sameWord(SelectedWord a, SelectedWord b) =>
      a.chapterIndex == b.chapterIndex &&
      a.paragraphIndex == b.paragraphIndex &&
      a.charOffset == b.charOffset &&
      a.token == b.token;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        _exiting &&
        widget.selected == null &&
        mounted) {
      setState(() {
        _displayed = null;
        _exiting = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _displayed = widget.selected;
    if (_displayed != null) {
      _controller.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(ReaderWordBubbleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.selected;
    final motion = NocheMotion.of(context);
    if (next != null) {
      if (_displayed == null || _exiting || !_sameWord(_displayed!, next)) {
        _displayed = next;
        _exiting = false;
        _controller.duration = motion.quick;
        _controller.forward(from: 0.0);
      } else {
        _displayed = next;
      }
    } else if (oldWidget.viewportSize != widget.viewportSize) {
      _displayed = null;
      _exiting = false;
      _controller.stop();
      _controller.value = 0.0;
    } else if (_displayed != null && !_exiting) {
      if (_controller.value <= 0.0) {
        _displayed = null;
        _exiting = false;
        _controller.stop();
      } else {
        _exiting = true;
        _controller.reverseDuration = motion.press;
        _controller.reverse(from: _controller.value);
      }
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayed = _displayed;
    if (displayed == null) {
      return const SizedBox.shrink();
    }
    final activePalette = widget.palette ?? widget.settings.palette;
    final effectiveKeepState = _exiting ? null : widget.keepState;
    final effectiveLearnWord = _exiting ? null : widget.onLearnWord;
    final placement = ReaderWordBubble.computePlacement(
      context,
      selected: displayed,
      viewportSize: widget.viewportSize,
      language: widget.language,
      color: activePalette.bubbleText,
      keepState: effectiveKeepState,
      hasLearnCallback: effectiveLearnWord != null,
    );

    final bubble = ReaderWordBubble(
      selected: displayed,
      viewportSize: widget.viewportSize,
      settings: widget.settings,
      palette: activePalette,
      language: widget.language,
      positioned: false,
      onTap: _exiting || displayed.clipId == null || widget.onReplay == null
          ? null
          : () => widget.onReplay!(displayed),
      keepState: effectiveKeepState,
      onLearnWord: effectiveLearnWord,
    );

    return PositionedDirectional(
      start: placement.bubbleStart,
      top: placement.bubbleTop,
      child: AnimatedBuilder(
        animation: _controller,
        child: _exiting
            ? IgnorePointer(child: ExcludeSemantics(child: bubble))
            : bubble,
        builder: (context, child) {
          final motion = NocheMotion.of(context);
          final double opacity;
          final double dy;
          if (_exiting) {
            final u = (1.0 - _controller.value).clamp(0.0, 1.0);
            final easedExit = motion.exit.transform(u);
            opacity = (1.0 - easedExit).clamp(0.0, 1.0);
            dy = motion.row * easedExit;
          } else {
            final t = motion.enter.transform(_controller.value.clamp(0.0, 1.0));
            opacity = t.clamp(0.0, 1.0);
            dy = motion.row * (1.0 - t);
          }
          return Transform.translate(
            key: const Key('reader-word-bubble-motion'),
            offset: Offset(0, dy),
            child: Opacity(
              key: const Key('reader-word-bubble-opacity'),
              opacity: opacity,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class ReaderWordBubble extends StatelessWidget {
  const ReaderWordBubble({
    super.key,
    required this.selected,
    required this.viewportSize,
    required this.settings,
    this.palette,
    required this.language,
    required this.onTap,
    this.positioned = true,
    this.keepState,
    this.onLearnWord,
  });

  final SelectedWord selected;
  final Size viewportSize;
  final ReaderSettings settings;
  final ReaderPalette? palette;
  final Language language;
  final VoidCallback? onTap;
  final bool positioned;
  final ReaderKeepState? keepState;
  final VoidCallback? onLearnWord;

  static WordBubblePlacement computePlacement(
    BuildContext context, {
    required SelectedWord selected,
    required Size viewportSize,
    required Language language,
    required Color color,
    ReaderKeepState? keepState,
    bool hasLearnCallback = false,
  }) {
    final hasClip = selected.clipId != null;
    final trimmedMeaning = selected.meaning?.trim();
    final hasMeaning = trimmedMeaning != null && trimmedMeaning.isNotEmpty;
    final meaningText = hasMeaning
        ? trimmedMeaning
        : (selected.meaningPending ? '' : LibraryWording.wordNoMeaning);
    final noAudioText = hasClip ? null : LibraryWording.wordNoRecording;
    final showLearnButton =
        !selected.meaningPending &&
        keepState == ReaderKeepState.notKept &&
        hasLearnCallback;
    final statusText = switch (keepState) {
      ReaderKeepState.inRepasoToday => LibraryWording.inRepasoToday,
      ReaderKeepState.inRepaso => LibraryWording.inRepaso,
      _ => null,
    };
    final wordStyle = NocheType.forScript(
      NocheType.primarySmall,
      language.script,
    ).copyWith(color: color);
    final meaningStyle = NocheType.body.copyWith(
      color: hasMeaning ? color : color.withValues(alpha: 0.75),
    );
    final noAudioStyle = NocheType.bodySmall.copyWith(
      color: color.withValues(alpha: 0.75),
    );
    final statusStyle = NocheType.bodySmall.copyWith(
      fontWeight: FontWeight.w600,
      color: color,
    );
    final stackDirection = Directionality.of(context);
    final wordDirection = language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final locale = Locale(language.code);
    final textScaler = MediaQuery.textScalerOf(context);
    const pointerGap = 8.0;
    const minInset = 16.0;
    const pageEdgeInset = 24.0;
    const padTop = 10.0;
    const padBottom = 10.0;
    const rowGap = 4.0;
    const actionGap = 8.0;
    const padEnd = 14.0;
    final padStart = hasClip ? 12.0 : 14.0;
    final maxBubbleWidth = math.max(96.0, viewportSize.width - minInset * 2);
    final speakerWidth = hasClip ? 20.0 + 8.0 : 0.0;

    ({double bubbleWidth, double bubbleHeight}) measureForMaxWidth(
      double widthLimit,
    ) {
      final maxContentWidth = math.max(40.0, widthLimit - padStart - padEnd);
      final wordTp = TextPainter(
        text: TextSpan(text: selected.token, style: wordStyle),
        textDirection: wordDirection,
        locale: locale,
        maxLines: 1,
        ellipsis: '…',
        textScaler: textScaler,
      )..layout(maxWidth: math.max(16.0, maxContentWidth - speakerWidth));

      final meaningTp = meaningText.isEmpty
          ? null
          : (TextPainter(
              text: TextSpan(text: meaningText, style: meaningStyle),
              textDirection: TextDirection.ltr,
              locale: const Locale('en'),
              maxLines: 3,
              ellipsis: '…',
              textScaler: textScaler,
            )..layout(maxWidth: maxContentWidth));

      final noAudioTp = noAudioText == null
          ? null
          : (TextPainter(
              text: TextSpan(text: noAudioText, style: noAudioStyle),
              textDirection: TextDirection.ltr,
              locale: const Locale('en'),
              maxLines: 2,
              ellipsis: '…',
              textScaler: textScaler,
            )..layout(maxWidth: maxContentWidth));

      var actionWidth = 0.0;
      var actionHeight = 0.0;
      if (showLearnButton) {
        final learnTp = TextPainter(
          text: TextSpan(
            text: LibraryWording.learnThisWord,
            style: NocheType.button,
          ),
          textDirection: TextDirection.ltr,
          locale: const Locale('en'),
          maxLines: 2,
          ellipsis: '…',
          textScaler: textScaler,
        )..layout(maxWidth: math.max(16.0, maxContentWidth - 24.0));
        actionWidth = math.min(
          maxContentWidth,
          learnTp.width.ceilToDouble() + 24.0,
        );
        actionHeight =
            actionGap + math.max(40.0, learnTp.height.ceilToDouble() + 16.0);
      } else if (statusText != null) {
        final statusTp = TextPainter(
          text: TextSpan(text: statusText, style: statusStyle),
          textDirection: TextDirection.ltr,
          locale: const Locale('en'),
          maxLines: 2,
          ellipsis: '…',
          textScaler: textScaler,
        )..layout(maxWidth: maxContentWidth);
        actionWidth = statusTp.width.ceilToDouble();
        actionHeight = actionGap + statusTp.height;
      }

      final topRowWidth = speakerWidth + wordTp.width.ceilToDouble();
      final topRowHeight = math.max(hasClip ? 20.0 : 0.0, wordTp.height);
      final meaningWidth = meaningTp == null
          ? 0.0
          : meaningTp.width.ceilToDouble();
      final meaningHeight = meaningTp == null ? 0.0 : rowGap + meaningTp.height;
      final noAudioWidth = noAudioTp == null
          ? 0.0
          : noAudioTp.width.ceilToDouble();
      final noAudioHeight = noAudioTp == null ? 0.0 : rowGap + noAudioTp.height;
      final contentWidth = math.max(
        math.max(topRowWidth, meaningWidth),
        math.max(noAudioWidth, actionWidth),
      );
      final width = (contentWidth + padStart + padEnd + 2.0)
          .clamp(72.0, widthLimit)
          .toDouble();
      final height =
          (padTop +
                  topRowHeight +
                  meaningHeight +
                  noAudioHeight +
                  actionHeight +
                  padBottom)
              .ceilToDouble();
      return (bubbleWidth: width, bubbleHeight: height);
    }

    var metrics = measureForMaxWidth(maxBubbleWidth);
    var bubbleWidth = metrics.bubbleWidth;
    var bubbleHeight = metrics.bubbleHeight;

    final wordRect = selected.rectInViewport;
    final protectedRect = selected.avoidRect != null
        ? wordRect.expandToInclude(selected.avoidRect!)
        : wordRect;
    final wordCenterX = wordRect.center.dx;
    final double wordStart;
    final double wordEnd;
    final double wordCenterFromStart;
    final double protectedStart;
    final double protectedEnd;
    if (stackDirection == TextDirection.rtl) {
      wordStart = viewportSize.width - wordRect.right;
      wordEnd = viewportSize.width - wordRect.left;
      wordCenterFromStart = viewportSize.width - wordCenterX;
      protectedStart = viewportSize.width - protectedRect.right;
      protectedEnd = viewportSize.width - protectedRect.left;
    } else {
      wordStart = wordRect.left;
      wordEnd = wordRect.right;
      wordCenterFromStart = wordCenterX;
      protectedStart = protectedRect.left;
      protectedEnd = protectedRect.right;
    }

    final fitsAbove = protectedRect.top >= bubbleHeight + pointerGap + 8.0;
    final fitsBelow =
        protectedRect.bottom + pointerGap + bubbleHeight <=
        viewportSize.height - 8.0;

    final spaceAfter =
        viewportSize.width - minInset - (protectedEnd + pointerGap);
    final spaceBefore = (protectedStart - pointerGap) - minInset;
    final maxSideSpace = math.max(spaceAfter, spaceBefore);

    var bubbleStart = 0.0;
    var bubbleTop = 0.0;
    var placeAbove = false;
    var placeBeside = false;
    var pointerOnStartEdge = false;
    var pointerOffsetFromBubbleStart = 0.0;
    var pointerOffsetFromBubbleTop = 0.0;

    if (!fitsAbove && !fitsBelow && maxSideSpace >= 140.0) {
      if (maxSideSpace < bubbleWidth) {
        metrics = measureForMaxWidth(maxSideSpace);
        bubbleWidth = metrics.bubbleWidth;
        bubbleHeight = metrics.bubbleHeight;
      }
      if (maxSideSpace >= bubbleWidth) {
        placeBeside = true;
        placeAbove = false;
        final maxStart = math.max(
          minInset,
          viewportSize.width - minInset - bubbleWidth,
        );
        if (spaceAfter >= bubbleWidth) {
          bubbleStart = (protectedEnd + pointerGap)
              .clamp(minInset, maxStart)
              .toDouble();
          pointerOnStartEdge = true;
        } else {
          bubbleStart = (protectedStart - pointerGap - bubbleWidth)
              .clamp(minInset, maxStart)
              .toDouble();
          pointerOnStartEdge = false;
        }
        bubbleTop = (wordRect.center.dy - bubbleHeight / 2)
            .clamp(8.0, math.max(8.0, viewportSize.height - bubbleHeight - 8.0))
            .toDouble();
        pointerOffsetFromBubbleTop = (wordRect.center.dy - bubbleTop - 6.0)
            .clamp(16.0, math.max(16.0, bubbleHeight - 28.0))
            .toDouble();
      }
    }

    if (!placeBeside) {
      final maxStart = math.max(
        minInset,
        viewportSize.width - minInset - bubbleWidth,
      );
      final centered = wordCenterFromStart - bubbleWidth / 2;
      final double rawStart;
      if (centered < pageEdgeInset) {
        rawStart = wordStart - 4.0;
      } else if (centered + bubbleWidth > viewportSize.width - pageEdgeInset) {
        rawStart = wordEnd + 4.0 - bubbleWidth;
      } else {
        rawStart = centered;
      }
      bubbleStart = rawStart.clamp(minInset, maxStart).toDouble();

      if (fitsAbove || fitsBelow) {
        placeAbove = fitsAbove;
        final rawTop = placeAbove
            ? (protectedRect.top - bubbleHeight - pointerGap)
            : (protectedRect.bottom + pointerGap);
        bubbleTop = rawTop
            .clamp(8.0, math.max(8.0, viewportSize.height - bubbleHeight - 8.0))
            .toDouble();
      } else {
        placeAbove = wordRect.top >= bubbleHeight + pointerGap + 8.0;
        final rawTop = placeAbove
            ? (wordRect.top - bubbleHeight - pointerGap)
            : (wordRect.bottom + pointerGap);
        var clampedTop = rawTop
            .clamp(8.0, math.max(8.0, viewportSize.height - bubbleHeight - 8.0))
            .toDouble();

        if (!placeAbove && selected.avoidRect != null) {
          final bubbleLeft = stackDirection == TextDirection.rtl
              ? viewportSize.width - bubbleStart - bubbleWidth
              : bubbleStart;
          final candidateRect = Rect.fromLTWH(
            bubbleLeft,
            clampedTop,
            bubbleWidth,
            bubbleHeight,
          );
          if (candidateRect.overlaps(selected.avoidRect!)) {
            clampedTop = (selected.avoidRect!.bottom + pointerGap)
                .clamp(
                  8.0,
                  math.max(8.0, viewportSize.height - bubbleHeight - 8.0),
                )
                .toDouble();
          }
        }
        bubbleTop = clampedTop;
      }

      pointerOffsetFromBubbleStart = (wordCenterFromStart - bubbleStart - 6.0)
          .clamp(16.0, math.max(16.0, bubbleWidth - 28.0))
          .toDouble();
    }

    return (
      bubbleWidth: bubbleWidth,
      bubbleHeight: bubbleHeight,
      bubbleStart: bubbleStart,
      bubbleTop: bubbleTop,
      pointerOffsetFromBubbleStart: pointerOffsetFromBubbleStart,
      pointerOffsetFromBubbleTop: pointerOffsetFromBubbleTop,
      placeAbove: placeAbove,
      placeBeside: placeBeside,
      pointerOnStartEdge: pointerOnStartEdge,
      hasClip: hasClip,
      meaningText: meaningText,
      hasMeaning: hasMeaning,
      noAudioText: noAudioText,
      showLearnButton: showLearnButton,
      statusText: statusText,
      wordStyle: wordStyle,
      meaningStyle: meaningStyle,
      noAudioStyle: noAudioStyle,
      statusStyle: statusStyle,
      wordDirection: wordDirection,
      locale: locale,
    );
  }

  @override
  Widget build(BuildContext context) {
    final activePalette = palette ?? settings.palette;
    final p = computePlacement(
      context,
      selected: selected,
      viewportSize: viewportSize,
      language: language,
      color: activePalette.bubbleText,
      keepState: keepState,
      hasLearnCallback: onLearnWord != null,
    );
    final semanticParts = <String>[
      selected.token,
      if (p.meaningText.isNotEmpty) p.meaningText,
      if (p.noAudioText != null) p.noAudioText!,
    ];

    final replayableHeader = Semantics(
      key: const Key('reader-word-bubble-header'),
      container: true,
      button: p.hasClip,
      label: semanticParts.join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (p.hasClip) ...[
                  NocheIcon(
                    NocheIcons.speaker,
                    size: 20,
                    strokeWidth: 2.2,
                    color: activePalette.bubbleText,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    selected.token,
                    key: const Key('reader-word-bubble-word'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: p.wordDirection,
                    locale: p.locale,
                    style: p.wordStyle,
                  ),
                ),
              ],
            ),
            if (p.meaningText.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                p.meaningText,
                key: const Key('reader-word-bubble-meaning'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                locale: const Locale('en'),
                style: p.meaningStyle,
              ),
            ],
            if (p.noAudioText != null) ...[
              const SizedBox(height: 4),
              Text(
                p.noAudioText!,
                key: const Key('reader-word-bubble-no-audio'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                locale: const Locale('en'),
                style: p.noAudioStyle,
              ),
            ],
          ],
        ),
      ),
    );

    final bubbleBody = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () {},
      child: Container(
        key: const Key('reader-word-bubble-body'),
        width: p.bubbleWidth,
        constraints: BoxConstraints(minHeight: p.bubbleHeight),
        padding: EdgeInsetsDirectional.fromSTEB(
          p.hasClip ? 12 : 14,
          10,
          14,
          10,
        ),
        decoration: BoxDecoration(
          color: activePalette.bubbleFill,
          borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          boxShadow: [
            BoxShadow(
              color: activePalette.bubbleShadowColor.withValues(
                alpha: activePalette.bubbleShadowAlpha,
              ),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            replayableHeader,
            if (p.showLearnButton) ...[
              const SizedBox(height: 8),
              Pressable(
                key: const Key('reader-word-bubble-learn'),
                onPressed: onLearnWord,
                semanticLabel: LibraryWording.learnThisWord,
                builder: (context, _) => Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: activePalette.bubbleText,
                    borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                  ),
                  child: Text(
                    LibraryWording.learnThisWord,
                    textDirection: TextDirection.ltr,
                    locale: const Locale('en'),
                    style: NocheType.button.copyWith(
                      color: activePalette.bubbleFill,
                    ),
                  ),
                ),
              ),
            ] else if (p.statusText != null) ...[
              const SizedBox(height: 8),
              Semantics(
                key: const Key('reader-word-bubble-kept'),
                container: true,
                liveRegion: true,
                child: Text(
                  p.statusText!,
                  textDirection: TextDirection.ltr,
                  locale: const Locale('en'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: p.statusStyle,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final content = Stack(
      clipBehavior: Clip.none,
      children: [
        bubbleBody,
        PositionedDirectional(
          start: p.placeBeside
              ? (p.pointerOnStartEdge ? -5.0 : null)
              : p.pointerOffsetFromBubbleStart,
          end: p.placeBeside && !p.pointerOnStartEdge ? -5.0 : null,
          top: p.placeBeside
              ? p.pointerOffsetFromBubbleTop
              : (p.placeAbove ? null : -5.0),
          bottom: p.placeBeside ? null : (p.placeAbove ? -5.0 : null),
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 12,
              height: 12,
              color: activePalette.bubbleFill,
            ),
          ),
        ),
      ],
    );

    if (!positioned) return content;
    return PositionedDirectional(
      start: p.bubbleStart,
      top: p.bubbleTop,
      child: content,
    );
  }
}
