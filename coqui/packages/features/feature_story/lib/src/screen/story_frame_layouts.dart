/// Portrait and landscape layouts for frame-2 scenes in [StoryScreen].
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show bandH, lineStripPt;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_story/src/motion.dart';
import 'package:feature_story/src/runner/story_runner.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/screen/frame_renderer.dart';
import 'package:feature_story/src/screen/story_cards.dart';
import 'package:feature_story/src/screen/story_header.dart';
import 'package:feature_story/src/screen/story_lesson_text.dart';
import 'package:feature_story/src/screen/story_picture.dart';
import 'package:material_ui/material_ui.dart';

/// A frame-2 scene's line strip under the frame (page 26, section 1): it
/// scrolls when its text is longer. While a speaking turn shows the words to
/// say it stands at its end, so that they are in view; else it starts at the
/// top.
class _FrameLineStrip extends StatefulWidget {
  const _FrameLineStrip({required this.turnText, required this.child});

  /// What the speaking turn on screen shows, the words to say among it; null
  /// when none are shown.
  final String? turnText;
  final Widget child;

  @override
  State<_FrameLineStrip> createState() => _FrameLineStripState();
}

class _FrameLineStripState extends State<_FrameLineStrip> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _placeAfterLayout();
  }

  @override
  void didUpdateWidget(_FrameLineStrip old) {
    super.didUpdateWidget(old);
    if (widget.turnText != old.turnText) _placeAfterLayout();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _placeAfterLayout() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _place());

  void _place() {
    if (!mounted || !_scroll.hasClients) return;
    _scroll.jumpTo(
      widget.turnText == null ? 0 : _scroll.position.maxScrollExtent,
    );
  }

  @override
  Widget build(BuildContext context) {
    // the text's height changes within a turn too (the TXT button, the turn
    // before fading out): told after the layout, back to the end
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        if (widget.turnText != null) _place();
        return false;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        physics: const ClampingScrollPhysics(),
        child: widget.child,
      ),
    );
  }
}

/// Where a frame-2 scene's mic and start disc stand on the frame (page 26,
/// section 1), centred. While the answer cards are up: over the stage,
/// [controlsRowsOverBand] rows above the band. Else over the band, their
/// bottom [controlsOverFrame] above the frame's bottom edge; lower, down to
/// [controlsOverFrameLeast], when their own height would take them over the
/// band's top; ones too tall even so reach over it.
class _FrameControlsPlace extends SingleChildLayoutDelegate {
  const _FrameControlsPlace({
    required this.pixel,
    required this.cardsUp,
    required this.controlsOverFrame,
    required this.controlsOverFrameLeast,
    required this.controlsRowsOverBand,
  });

  /// The side of one picture pixel of the frame, in points.
  final double pixel;
  final bool cardsUp;
  final double controlsOverFrame;
  final double controlsOverFrameLeast;
  final int controlsRowsOverBand;

  double _bottom(double height) => cardsUp
      ? (bandH + controlsRowsOverBand) * pixel
      : math.max(
          controlsOverFrameLeast,
          math.min(controlsOverFrame, bandH * pixel - height),
        );

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (size.width - childSize.width) / 2,
    size.height - _bottom(childSize.height) - childSize.height,
  );

  @override
  bool shouldRelayout(_FrameControlsPlace old) =>
      old.pixel != pixel ||
      old.cardsUp != cardsUp ||
      old.controlsOverFrame != controlsOverFrame ||
      old.controlsOverFrameLeast != controlsOverFrameLeast ||
      old.controlsRowsOverBand != controlsRowsOverBand;
}

/// A frame-2 scene held upright (page 26, section 1): the 64 header, the
/// frame right under it, the 64 strip for the line under the frame, and the
/// mic or the start disc over the frame: over the band, or over the stage
/// just above the band while the answer cards are up.
Widget buildStoryFramePortraitLayout({
  required BuildContext context,
  required StoryRunner runner,
  required FrameRenderer frame,
  required Language language,
  required String storyId,
  required bool reduceMotion,
  required Listenable repaint,
  required Animation<double> endWindowAnim,
  required GlobalKey stageKey,
  required int dotsLit,
  required ({String key, Widget child}) playText,
  required Widget? controls,
  required NocheMicState? mic,
  required NocheMotionData motion,
  required VoidCallback onClose,
  required ValueChanged<Size> onStageSize,
  required Widget Function() buildEndPanel,
  required double endSceneHeight,
  required double controlsOverFrame,
  required double controlsOverFrameLeast,
  required int controlsRowsOverBand,
}) {
  final v = runner.view;
  final isEnd = v.screen == StoryScreenState.end;
  final dpr =
      MediaQuery.maybeDevicePixelRatioOf(context) ??
      View.of(context).devicePixelRatio;
  final showBubble = mic == null && !isEnd;
  final picSize = storyFrameSize(runner.frame, dpr);
  final playSceneH = picSize.height;
  final endSceneH = math.min(endSceneHeight, playSceneH);
  final windowTag = StoryMotion.storyWindowTag(storyId);
  // what a speaking turn shows in the strip, when it has words to say
  final turnText = mic != null && !isEnd && v.turnPromptWords.isNotEmpty
      ? '${playText.key}|${v.turnPromptPrefix}'
      : null;

  return ColoredBox(
    color: NocheColors.lessonGround,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, viewport) {
          final viewW = viewport.maxWidth.isFinite
              ? viewport.maxWidth
              : picSize.width;

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. The line strip under the frame (fades out in quick at end)
              PositionedDirectional(
                key: const ValueKey('story_play_body_slot'),
                start: 0,
                end: 0,
                top: StoryHeader.height + playSceneH,
                height: lineStripPt.toDouble(),
                child: IgnorePointer(
                  ignoring: isEnd,
                  child: AnimatedOpacity(
                    key: const ValueKey('story_play_body_opacity'),
                    opacity: isEnd ? 0.0 : 1.0,
                    duration: motion.quick,
                    curve: motion.exit,
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: _FrameLineStrip(
                        turnText: turnText,
                        child: StoryTurnTransition(
                          turnKey: playText.key,
                          reduceMotion: reduceMotion,
                          child: playText.child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 2. End-of-story summary panel under the 296-high window
              if (isEnd)
                PositionedDirectional(
                  key: const ValueKey('story_end_panel_slot'),
                  start: 0,
                  end: 0,
                  top: endSceneH,
                  bottom: 0,
                  child: buildEndPanel(),
                )
              else
                const SizedBox.shrink(key: ValueKey('story_end_empty_slot')),

              // 3. 64-high header
              PositionedDirectional(
                key: const ValueKey('story_header_slot'),
                start: 0,
                end: 0,
                top: 0,
                height: StoryHeader.height,
                child: IgnorePointer(
                  ignoring: isEnd,
                  child: AnimatedOpacity(
                    key: const ValueKey('story_header_opacity'),
                    opacity: isEnd ? 0.0 : 1.0,
                    duration: motion.quick,
                    curve: motion.exit,
                    child: StoryHeader(
                      onClose: onClose,
                      language: language,
                      dots: v.dots,
                      dotsLit: dotsLit,
                      txtOn: v.txtOn,
                      onToggleTxt: runner.toggleTxt,
                      reduceMotion: reduceMotion,
                    ),
                  ),
                ),
              ),

              // 4. Shared NocheWindow (the frame under the header -> 296 at
              //    top in pageIn, at the frame's own scale throughout)
              AnimatedBuilder(
                key: const ValueKey('story_scene_window_slot'),
                animation: endWindowAnim,
                builder: (context, child) {
                  final p = motion.reduced
                      ? endWindowAnim.value
                      : motion.enter.transform(endWindowAnim.value);
                  final winTop = ui.lerpDouble(StoryHeader.height, 0.0, p)!;
                  final winH = ui.lerpDouble(playSceneH, endSceneH, p)!;
                  final offset = Offset(
                    (viewW - picSize.width) / 2,
                    (winH - picSize.height) / 2,
                  );
                  return PositionedDirectional(
                    start: 0,
                    end: 0,
                    top: winTop,
                    height: winH,
                    child: NocheLtr(
                      child: NocheWindow(
                        tag: windowTag,
                        borderRadius: 0,
                        pictureSize: picSize,
                        pictureOffset: offset,
                        child: child!,
                      ),
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: stageKey,
                  child: StoryPicture(
                    runner: runner,
                    pixels: frame.display,
                    repaint: repaint,
                    reduceMotion: reduceMotion,
                    language: language,
                    showBubble: showBubble,
                    onSize: onStageSize,
                  ),
                ),
              ),

              // 5. The mic or the start disc over the frame. Only they take
              //    a touch: beside them it goes through to the picture.
              PositionedDirectional(
                key: const ValueKey('story_frame_controls_slot'),
                start: 0,
                end: 0,
                top: StoryHeader.height,
                height: playSceneH,
                child: IgnorePointer(
                  ignoring: isEnd,
                  child: AnimatedOpacity(
                    opacity: isEnd ? 0.0 : 1.0,
                    duration: motion.quick,
                    curve: motion.exit,
                    // the cards come and go with a frame of the story
                    child: ListenableBuilder(
                      listenable: repaint,
                      builder: (context, _) => CustomSingleChildLayout(
                        delegate: _FrameControlsPlace(
                          pixel: runner.frame.scale / dpr,
                          cardsUp: runner.hasAnswerCards,
                          controlsOverFrame: controlsOverFrame,
                          controlsOverFrameLeast: controlsOverFrameLeast,
                          controlsRowsOverBand: controlsRowsOverBand,
                        ),
                        child: KeyedSubtree(
                          key: const ValueKey('story_frame_controls'),
                          child: controls ?? const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// A frame-2 scene held on its side (page 26, section 1): the frame at the
/// start, and the header, lines, answer cards and controls in the end half
/// (cards are NOT in the frame's band).
Widget buildStoryFrameLandscapeLayout({
  required BuildContext context,
  required StoryRunner runner,
  required FrameRenderer frame,
  required Language language,
  required String storyId,
  required bool reduceMotion,
  required Listenable repaint,
  required GlobalKey stageKey,
  required int dotsLit,
  required ({String key, Widget child}) playText,
  required Widget? controls,
  required NocheMicState? mic,
  required NocheMotionData motion,
  required VoidCallback onClose,
  required ValueChanged<Size> onStageSize,
  required Widget Function() buildEndPanel,
}) {
  final v = runner.view;
  final isEnd = v.screen == StoryScreenState.end;
  final dpr =
      MediaQuery.maybeDevicePixelRatioOf(context) ??
      View.of(context).devicePixelRatio;
  final showBubble = mic == null && !isEnd;
  final picSize = storyFrameSize(runner.frame, dpr);
  final windowTag = StoryMotion.storyWindowTag(storyId);

  return ColoredBox(
    color: NocheColors.lessonGround,
    child: SafeArea(
      child: Row(
        children: [
          SizedBox(
            width: picSize.width,
            height: picSize.height,
            child: NocheLtr(
              child: NocheWindow(
                tag: windowTag,
                borderRadius: 0,
                pictureSize: picSize,
                pictureOffset: Offset.zero,
                child: KeyedSubtree(
                  key: stageKey,
                  child: StoryPicture(
                    runner: runner,
                    pixels: frame.display,
                    repaint: repaint,
                    reduceMotion: reduceMotion,
                    language: language,
                    showBubble: showBubble,
                    onSize: onStageSize,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                IgnorePointer(
                  ignoring: isEnd,
                  child: AnimatedOpacity(
                    key: const ValueKey('story_header_opacity'),
                    opacity: isEnd ? 0.0 : 1.0,
                    duration: motion.quick,
                    curve: motion.exit,
                    child: StoryHeader(
                      onClose: onClose,
                      language: language,
                      dots: v.dots,
                      dotsLit: dotsLit,
                      txtOn: v.txtOn,
                      onToggleTxt: runner.toggleTxt,
                      reduceMotion: reduceMotion,
                    ),
                  ),
                ),
                Expanded(
                  child: isEnd
                      ? buildEndPanel()
                      : v.screen == StoryScreenState.start && controls != null
                      ? Center(child: controls)
                      : LayoutBuilder(
                          builder: (context, bodyConstraints) {
                            final cards = runner.answerCards;
                            final maxCardHeight = controls != null
                                ? math.min(
                                    84.0,
                                    math.max(
                                      58.0,
                                      bodyConstraints.maxHeight * 0.30,
                                    ),
                                  )
                                : math.min(
                                    112.0,
                                    math.max(
                                      58.0,
                                      bodyConstraints.maxHeight * 0.45,
                                    ),
                                  );
                            return Column(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.topStart,
                                    child: SingleChildScrollView(
                                      physics: const ClampingScrollPhysics(),
                                      padding: const EdgeInsetsDirectional.only(
                                        bottom: 8,
                                      ),
                                      child: StoryTurnTransition(
                                        turnKey: playText.key,
                                        reduceMotion: reduceMotion,
                                        child: playText.child,
                                      ),
                                    ),
                                  ),
                                ),
                                if (cards.isNotEmpty)
                                  Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                      16,
                                      4,
                                      16,
                                      controls != null ? 8 : 16,
                                    ),
                                    child: StoryLandscapeCards(
                                      runner: runner,
                                      cards: cards,
                                      repaint: repaint,
                                      maxCardHeight: maxCardHeight,
                                      onTapCard: (k) {
                                        runner.pump();
                                        runner.tapAnswerCard(k);
                                      },
                                    ),
                                  ),
                                if (controls != null)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      bottom: 16,
                                    ),
                                    child: Center(child: controls),
                                  ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
