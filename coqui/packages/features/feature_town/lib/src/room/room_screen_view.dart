import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_bottom_overlay.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/room/room_goal_ring.dart';
import 'package:feature_town/src/room/room_hud_layer.dart';
import 'package:feature_town/src/room/room_keyboard.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/room/room_stage_builder.dart';
import 'package:feature_town/src/room/room_stage_pan.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The room on screen: the stage, the HUD over it, and what sits at its foot.
class RoomScreenView extends StatelessWidget {
  const RoomScreenView({
    super.key,
    required this.parts,
    required this.services,
    required this.snapshot,
    required this.pack,
    required this.bundle,
    required this.onOpenMap,
    required this.onOpenCloset,
    required this.onRequestGrowUp,
    required this.closetActionOuterKey,
  });

  final RoomScreenParts parts;
  final Services services;
  final TownSnapshot snapshot;
  final TownPack pack;
  final TownRoomVisualBundle bundle;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenCloset;
  final VoidCallback? onRequestGrowUp;
  final Key closetActionOuterKey;

  /// The screen width from which the HUD sits in a centred column.
  static const double desktopWidth = 840;

  /// The caption's widest on a desktop screen.
  static const double desktopCaptionWidth = 560;

  /// Height of the top HUD: one row of 48 px hit areas.
  static const double topHudHeight = NocheSize.touch;

  @override
  Widget build(BuildContext context) {
    final session = parts.session;
    final prompts = parts.prompts;
    final renderer = parts.renderer;
    final camera = parts.camera;
    final companion = parts.companion;
    final titles = parts.titles;
    final host = parts.host;
    final id = host.audio.currentClipId;
    final clip = id == null ? null : host.services.course.clip(id);
    final durationMs = clip == null ? null : clip.endMs - clip.startMs;
    final line = session.dialogueText ?? '';
    final dash = line.indexOf('—');
    final modelDuration = durationMs != null && durationMs > 0
        ? Duration(milliseconds: durationMs) // non-motion
        : dash < 0 ||
              session.activeScript?.speechPrompt?.highlightSyllables != true
        ? null
        : line.substring(0, dash).trim().contains(' ')
        ? TownMotion.houseModelWithLead
        : TownMotion.houseModelRetry;

    final isHome = host.isHomeBuilding(snapshot, pack);
    final dir = pack.language.uiTextDirection;
    final locale = Locale(pack.language.code);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final pad = MediaQuery.paddingOf(context);

    return ColoredBox(
      color: NocheColors.ground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 390.0;
          final maxH = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 844.0;

          renderer.ensureFrameForStage(
            availW: maxW,
            availH: maxH,
            dpr: dpr,
            bundle: bundle,
          );

          final isPortrait = maxH >= maxW;
          final stageScale = bundle.is3dRoom
              ? renderer.frame.scale / dpr
              : (isPortrait
                    ? math.max(maxW / renderer.frame.w, maxH / renderer.frame.h)
                    : math.min(
                        maxW / renderer.frame.w,
                        maxH / renderer.frame.h,
                      ));
          final displayW = renderer.frame.w * stageScale;
          final displayH = renderer.frame.h * stageScale;
          final topHudClearPicY = pad.top > 0
              ? (pad.top + 8 + topHudHeight + 4 + (displayH - maxH) * 0.5) /
                    stageScale
              : 0.0;

          final prompt = host.effectiveActivePrompt;
          final kidMode = host.isA1KidMode;
          final nowMs = services.clock.nowMs();
          final actionableNeedBadges = TownA1Layer.actionableNeedBadges(
            pack: pack,
            snapshot: snapshot,
            progress: services.progress,
            nowMs: nowMs,
            localRecheckIds: prompts.sessionRecheckIds,
            unlockedStages: host.unlockedStages,
            suppressBillsNeed: kidMode,
          );
          final hudCues = RoomHudCues.resolve(
            hasActiveScript: session.hasActiveScript,
            hasArrivalPlan: session.activeArrivalPlan != null,
            kidMode: kidMode,
            activeCompanionId: host.activeCompanionId,
            hasActivePrompt: prompt != null,
            pack: pack,
            snapshot: snapshot,
            progress: services.progress,
            nowMs: nowMs,
            localRecheckIds: prompts.sessionRecheckIds,
            onRequestGrowUp: onRequestGrowUp,
          );

          final roomHost = session.roomHost;
          final activeScript = session.activeScript;
          final speakerId =
              prompt?.speakerId ??
              (companion.isWarmReactionActive
                  ? host.activeCompanionId
                  : session.lastDialogueSpeakerId);
          final speakerName = switch (speakerId != null
              ? pack.npcs[speakerId]?.name
              : null) {
            final name? when session.hasActiveScript =>
              name.split(' (').first.trim(),
            final name => name,
          };

          final held = RoomHeldItemBridge.resolveHeldView(
            script: activeScript,
            save: session.cachedSave,
            pack: pack,
            roomId: bundle.layout.id,
          );
          final handBadge = RoomHeldItemBridge.buildHandBadge(
            held: held,
            script: activeScript,
            bridge: parts.bridge,
            bundle: bundle,
            pack: pack,
          );
          final foot = RoomBottomOverlay.measure(
            bundle: bundle,
            snapshot: snapshot,
            prompt: prompt,
            cam: renderer.cam,
            frame: renderer.frame,
            corner: camera.corner,
            availH: maxH,
            displayH: displayH,
            maxH: maxH,
            padBottom: pad.bottom,
            isHome: isHome,
            lastTappedClosetProp: session.lastTappedClosetProp,
            onOpenCloset: onOpenCloset,
            itemsDrawerOpen: session.itemsDrawerOpen,
            holdingItem: held != null,
            scriptSpeechPrompt: activeScript?.speechPrompt,
            hasChoiceDock: activeScript?.hasChoiceDock ?? false,
            quietMode: session.quietMode,
            freeTapLabel: session.freeTapLabel,
            dialogueText: session.dialogueText,
            speechFeedbackText: session.speechFeedbackText,
            companionWarmReaction: companion.isWarmReactionActive,
            companionWarmText: session.companionPokeText,
            lockedInteractionHint: session.lockedInteractionHint,
            captionVisible: titles.captionVisible,
            captionMounted: titles.captionMounted,
            compactViewport: maxH <= 700.0,
            selection: parts.wordMeaning.selection,
          );
          final visibleWordSelection = foot.wordSelection;

          final maxPanX = math.max(0.0, (displayW - maxW) * 0.5);
          final isListeningPrompt = prompt?.kind == TownPromptKind.listening;
          final showFloorPlan =
              HouseFloorPlan.isHouseRoom(bundle.layout.id) &&
              !isListeningPrompt;
          final shiftBubbleAboveChoices =
              (activeScript?.speechPrompt?.bubbleChoices.isNotEmpty ?? false) ||
              (session.quietMode && (prompt?.options.isNotEmpty ?? false));

          double panXFor(double maxPanX) => computeRoomPanX(
            bundle: bundle,
            maxPanX: maxPanX,
            isListeningPrompt: isListeningPrompt,
            playerX: parts.actors.playerX,
            hasManualPan: session.hasManualPan,
            manualPanX: session.manualPanX,
          );

          final stageWidget = buildRoomStage(
            parts: parts,
            topHudHeight: topHudHeight,
            reduceMotion: services.reduceMotion,
            canOpenMap: onOpenMap != null,
            scene: RoomStageScene(
              snapshot: snapshot,
              pack: pack,
              bundle: bundle,
              locale: locale,
              isListeningPrompt: isListeningPrompt,
              topNeed: renderer.displayedTopNeed,
            ),
            geometry: RoomStageGeometry(
              availW: maxW,
              availH: maxH,
              displayW: displayW,
              displayH: displayH,
              padTop: pad.top,
              bottomOverlayClearY: foot.clearY,
              topHudClearPicY: topHudClearPicY,
            ),
            panXFor: panXFor,
          );

          void track(VoidCallback fn) {
            host.recordPlayActivity();
            fn();
          }

          return RoomKeyboard(
            onReplay: () => track(parts.homeActions.handleRepeat),
            onOpenMap: onOpenMap == null ? null : () => track(onOpenMap!),
            onTurn: bundle.is3dRoom && bundle.supportsCornerTurn
                ? (step) =>
                      track(() => parts.corner.cycleRoomCorner(step: step))
                : null,
            onEscape: () => track(() {
              if (parts.tray.openSurfaceId != null &&
                  parts.wordMeaning.selectedWordMeaning == null) {
                parts.tray.close();
              } else {
                parts.homeActions.handleEscape();
              }
            }),
            child: Stack(
              fit: StackFit.expand,
              children: [
                RoomStagePan(
                  availW: maxW,
                  availH: maxH,
                  displayW: displayW,
                  displayH: displayH,
                  repaint: renderer.repaint,
                  panX: () => panXFor(maxPanX),
                  onDragSideways: maxPanX > 0.5 && !bundle.is3dRoom
                      ? (dx) {
                          final currentPanX = panXFor(maxPanX);
                          host.update(() {
                            session.manualPanX = (currentPanX + dx).clamp(
                              -maxPanX,
                              maxPanX,
                            );
                            session.hasManualPan = true;
                          });
                        }
                      : null,
                  onPan3d: bundle.is3dRoom && camera.zoom == 2
                      ? (delta) {
                          camera.dragBy(
                            screenDx: delta.dx,
                            screenDy: delta.dy,
                            displayW: displayW,
                            cam: renderer.cam,
                          );
                          // The sign overlay is placed at build time.
                          host.update(() => host.render());
                        }
                      : null,
                  onTurn3d: bundle.is3dRoom && bundle.supportsCornerTurn
                      ? (step) => parts.corner.cycleRoomCorner(step: step)
                      : null,
                  stage: stageWidget,
                ),
                if (visibleWordSelection != null)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: () => host.update(
                        parts.wordMeaning.clearSelectedWordMeaning,
                      ),
                    ),
                  ),
                RoomHudLayer(
                  padTop: pad.top,
                  reduceMotion: services.reduceMotion,
                  scripted: session.hasActiveScript,
                  desktop: maxW >= desktopWidth,
                  status: RoomHudStatus(
                    snapshot: snapshot,
                    isHome: isHome,
                    itemsDrawerOpen: session.itemsDrawerOpen,
                    actionableNeeds: [
                      for (final b in actionableNeedBadges)
                        (area: b.area, severity: b.severity),
                    ],
                    selectedNeed: prompts.guidanceBeat?.activeNeed,
                    goalRing: roomHost == null
                        ? null
                        : RoomGoalRing.buttonForHost(
                            roomHost: roomHost,
                            justDone: session.questJustDone,
                            icons: bundle.itemSprites,
                            onPressed: parts.bridge.handleOpenQuestSheet,
                          ),
                    handBadge: handBadge,
                  ),
                  cues: hudCues,
                  text: RoomHudText(
                    pack: pack,
                    dir: dir,
                    locale: locale,
                    roomTitleText: titles.roomTitleText,
                    roomTitleVisible: titles.roomTitleVisible,
                    roomTitleMounted: titles.roomTitleMounted,
                    showFloorPlanToggle: showFloorPlan,
                    floorPlanOpen: session.floorPlanOpen && !isListeningPrompt,
                  ),
                  actions: RoomHudActions(
                    onTapNeedBadge: parts.guidance.handleTapNeedBadge,
                    onToggleItemsDrawer: parts.homeActions.toggleItemsDrawer,
                    onOpenMap: onOpenMap,
                    onStartDueReview: parts.teacher.handleStartA1DueReview,
                    onGrowUp: onRequestGrowUp,
                    onRoomTitleFadeEnd: titles.handleRoomTitleFadeEnd,
                    onToggleFloorPlan: showFloorPlan
                        ? parts.homeActions.toggleFloorPlan
                        : null,
                  ),
                ),
                if (session.itemsDrawerOpen)
                  RoomItemsDrawerLayer(
                    bottom: pad.bottom + 12,
                    maxHeight: maxH * 0.42,
                    snapshot: snapshot,
                    pack: pack,
                    isHome: isHome,
                    dir: dir,
                    locale: locale,
                    activeHomeItemToggles: session.activeHomeItemToggles,
                    shopFeedbackText: session.shopFeedbackText,
                    onBuyItem: parts.homeActions.handleBuyItem,
                    onPlaceHomeItem: parts.homeActions.handlePlaceHomeItem,
                    onUseHomeItem: parts.homeActions.handleUseHomeItem,
                    onClose: parts.homeActions.closeItemsDrawer,
                  )
                else
                  RoomSubtitleLayer(
                    bottom: foot.subtitleBottom,
                    pack: pack,
                    dir: dir,
                    locale: locale,
                    captionMaxWidth: maxW >= desktopWidth
                        ? desktopCaptionWidth
                        : null,
                    status: RoomSubtitleStatus(
                      learnerLevel: snapshot.learnerLevel,
                      quietMode: session.quietMode,
                      micState: session.micState,
                      previewedQuietOptionId: session.previewedQuietOptionId,
                      captionVisible: titles.captionVisible,
                      captionMounted: titles.captionMounted,
                      captionFadeDuration: services.reduceMotion
                          ? Duration.zero
                          : TownMotion.captionFade,
                      showClosetAction: foot.showClosetAction,
                      closetActionOuterKey: closetActionOuterKey,
                      scriptSpeechPrompt: activeScript?.speechPrompt,
                      hasChoiceDock: activeScript?.hasChoiceDock ?? false,
                      reduceMotion: services.reduceMotion,
                      compactViewport: maxH <= 700.0,
                    ),
                    lines: RoomSubtitleLines(
                      playGeneration: host.audio.generation,
                      clipDuration: modelDuration,
                      prompt: prompt,
                      speakerName: speakerName,
                      freeTapLabel: session.freeTapLabel,
                      dialogueText: session.dialogueText,
                      speechFeedbackText: session.speechFeedbackText,
                      companionWarmReaction: companion.isWarmReactionActive,
                      companionWarmText: session.companionPokeText,
                      lockedInteractionHint: session.lockedInteractionHint,
                      captionTargetWordIds: session.captionTargetWordIds,
                      selectedWordIndex: visibleWordSelection?.index,
                      fallbackListeningOptions: foot.fallbackListeningOptions,
                    ),
                    actions: RoomSubtitleActions(
                      onReplay: parts.homeActions.handleRepeat,
                      onCaptionChipTap: () {
                        titles.reopen();
                        parts.homeActions.handleRepeat();
                      },
                      onTapWord:
                          (
                            word, {
                            required fullSubtitle,
                            required wordIndex,
                            required anchor,
                          }) => parts.wordMeaning.handleTapSubtitleWord(
                            word,
                            fullSubtitle: fullSubtitle,
                            wordIndex: wordIndex,
                            anchor: RoomCaptionCard.localRect(context, anchor),
                          ),
                      onWalkAway: parts.homeActions.handleWalkAway,
                      onListeningPick: parts.answers.handleListeningPick,
                      onMicPressed:
                          (session.micState == NocheMicState.ready ||
                              session.micState == NocheMicState.notYet ||
                              (session.micState == NocheMicState.right &&
                                  activeScript?.speechPrompt != null))
                          ? parts.speech.handleMicPressed
                          : null,
                      onToggleQuietMode: parts.speech.toggleQuietMode,
                      onPreviewQuietOption: parts.speech.previewQuietOption,
                      onConfirmQuietOption: parts.speech.confirmQuietOption,
                      onPickScriptBubble: parts.speech.pickScriptBubble,
                      onPickChoice: parts.bridge.handlePickChoice,
                      onOpenCloset: onOpenCloset,
                    ),
                  ),
                ?parts.tray.layer(
                  pack: pack,
                  bundle: bundle,
                  anchor: parts.tray.anchorRect(
                    bundle: bundle,
                    corner: camera.corner,
                    block: snapshot.timeBlock,
                    cam: renderer.cam,
                    availW: maxW,
                    availH: maxH,
                    displayW: displayW,
                    displayH: displayH,
                    panX: panXFor(maxPanX),
                  ),
                ),
                if (visibleWordSelection?.anchor case final anchor?)
                  Positioned.fill(
                    child: TownWordMeaningBubble(
                      anchor: shiftBubbleAboveChoices
                          ? anchor.translate(
                              0,
                              math.max(pad.top + 64.0, anchor.top - 56.0) -
                                  anchor.top,
                            )
                          : anchor,
                      word: visibleWordSelection!.word,
                      meaning: visibleWordSelection.meaning,
                      onReplay: parts.wordMeaning.replaySelectedWord,
                      replaySemanticLabel: TownWording.wordBubbleReplaySemantic,
                      textDirection: dir,
                      script: pack.language.script,
                      locale: locale,
                    ),
                  ),
                if (session.floorPlanOpen &&
                    !isListeningPrompt &&
                    HouseFloorPlan.isHouseRoom(bundle.layout.id))
                  HouseFloorPlan.buildOverlay(
                    host: host,
                    session: session,
                    actors: parts.actors,
                    bundle: bundle,
                    pack: pack,
                  ),
                if (activeScript?.showMicUnavailable == true)
                  RoomHudLayer.micNotice(pad.top),
                if (activeScript?.isDimmed == true)
                  RoomBedtimeDimOverlay(onReturnToMap: onOpenMap),
              ],
            ),
          );
        },
      ),
    );
  }
}
