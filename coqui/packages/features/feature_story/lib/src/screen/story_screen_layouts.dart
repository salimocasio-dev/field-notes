/// Portrait and landscape layouts for non-frame-2 scenes in [StoryScreen].
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show displayH, displayW;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_story/src/motion.dart';
import 'package:feature_story/src/runner/story_runner.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/screen/frame_renderer.dart';
import 'package:feature_story/src/screen/story_header.dart';
import 'package:feature_story/src/screen/story_lesson_text.dart';
import 'package:feature_story/src/screen/story_picture.dart';
import 'package:material_ui/material_ui.dart';

/// Portrait layout for a standard story scene.
Widget buildStoryPortraitLayout({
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
  required double sceneHeight,
  required double endSceneHeight,
  required double controlsBottom,
}) {
  final v = runner.view;
  final isEnd = v.screen == StoryScreenState.end;
  final dpr =
      MediaQuery.maybeDevicePixelRatioOf(context) ??
      View.of(context).devicePixelRatio;
  final showBubble = mic == null && !isEnd;

  return ColoredBox(
    color: NocheColors.lessonGround,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, viewport) {
          final viewW = viewport.maxWidth.isFinite
              ? viewport.maxWidth
              : displayW.toDouble();
          final playSceneH = viewport.maxHeight.isFinite
              ? math.min(
                  sceneHeight,
                  math.max(
                    180.0,
                    viewport.maxHeight - StoryHeader.height - 200,
                  ),
                )
              : sceneHeight;
          final endSceneH = math.min(endSceneHeight, playSceneH);
          final maxW = math.min(viewW, playSceneH * displayW / displayH);
          final picSize = storyPictureSize(
            availableWidth: maxW,
            devicePixelRatio: dpr,
          );
          final windowTag = StoryMotion.storyWindowTag(storyId);

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Play text & controls area (fades out in quick on exit at end)
              PositionedDirectional(
                key: const ValueKey('story_play_body_slot'),
                start: 0,
                end: 0,
                top: StoryHeader.height + playSceneH,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: isEnd,
                  child: AnimatedOpacity(
                    key: const ValueKey('story_play_body_opacity'),
                    opacity: isEnd ? 0.0 : 1.0,
                    duration: motion.quick,
                    curve: motion.exit,
                    child: Column(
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
                        if (controls != null)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              bottom: controlsBottom,
                            ),
                            child: Center(child: controls),
                          ),
                      ],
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

              // 3. 64-high header (holds across turns; fades in quick at end)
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

              // 4. Shared NocheWindow (400 under header -> 296 at top in pageIn,
              //    same whole-number PixelView scale throughout; keyed so the
              //    picture never remounts when entering the end screen)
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
                    availableWidth: maxW,
                    onSize: onStageSize,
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

/// Landscape layout for a standard story scene.
Widget buildStoryLandscapeLayout({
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
  final width = MediaQuery.sizeOf(context).width;
  final windowTag = StoryMotion.storyWindowTag(storyId);

  return ColoredBox(
    color: NocheColors.lessonGround,
    child: SafeArea(
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.5),
              child: LayoutBuilder(
                builder: (context, c) {
                  final maxW = c.maxHeight.isFinite
                      ? math.min(c.maxWidth, c.maxHeight * displayW / displayH)
                      : c.maxWidth;
                  final picSize = storyPictureSize(
                    availableWidth: maxW,
                    devicePixelRatio: dpr,
                  );
                  return Center(
                    child: SizedBox(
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
                              availableWidth: maxW,
                              onSize: onStageSize,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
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
                      : Column(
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
                            if (controls != null)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  bottom: 16,
                                ),
                                child: Center(child: controls),
                              ),
                          ],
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
