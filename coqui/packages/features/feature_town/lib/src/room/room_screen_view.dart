import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_bottom_overlay.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/room/room_goal_ring.dart';
import 'package:feature_town/src/room/room_hud_layer.dart';
import 'package:feature_town/src/room/room_keyboard.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/room/room_stage_pan.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

/// The room on screen: the stage, the HUD over it, and what sits at its foot.
///
/// The root view of the room screen, so it reads the screen's [parts]. The
/// widgets under it take what they show.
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

  /// The quest the goal ring shows, in a scripted room with an open quest.
  QuestCard? get _activeQuestCard {
    final roomHost = parts.session.roomHost;
    return roomHost == null
        ? null
        : RoomGoalRing.primaryOf(roomHost.script.quests, roomHost.pack);
  }

  @override
  Widget build(BuildContext context) {
    final session = parts.session;
    final prompts = parts.prompts;
    final renderer = parts.renderer;
    final camera = parts.camera;
    final companion = parts.companion;
    final titles = parts.titles;
    final host = parts.host;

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
          final availW = maxW;
          final availH = maxH;

          renderer.ensureFrameForStage(
            availW: availW,
            availH: availH,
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
              ? (pad.top + 8 + topHudHeight + 4 + (displayH - availH) * 0.5) /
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
          final hasRecheckDue =
              kidMode &&
              TownA1Layer.nextSessionRecheckItem(
                    pack: pack,
                    progress: services.progress,
                    localRecheckIds: prompts.sessionRecheckIds,
                    snapshot: snapshot,
                    currentRoomId: snapshot.currentRoomId,
                  ) !=
                  null;
          final hasDueReview =
              kidMode &&
              TownA1Layer.nextDueReview(
                    pack: pack,
                    progress: services.progress,
                    nowMs: nowMs,
                    learnerLevel: snapshot.learnerLevel,
                    snapshot: snapshot,
                    currentRoomId: snapshot.currentRoomId,
                  ) !=
                  null;
          final isA1GraduationReady =
              kidMode &&
              services.progress.a1Done &&
              TownA1Layer.isA1GraduationReady(
                pack: pack,
                progress: services.progress,
              );
          final showDueCue =
              kidMode &&
              host.activeCompanionId == null &&
              prompt == null &&
              (hasDueReview || hasRecheckDue);
          final showGrowUpCue =
              kidMode &&
              prompt == null &&
              isA1GraduationReady &&
              onRequestGrowUp != null;

          final roomHost = session.roomHost;
          final presentNpcs = TownA1Layer.npcsForRoom(
            pack: pack,
            snapshot: snapshot,
            layout: bundle.layout,
            isA1KidMode: kidMode,
            lifeStage: host.resolvedLifeStage(),
            worldFlags: host.worldFlags,
          );
          final presentIds = {for (final n in presentNpcs) n.id};
          final extraGuests = companion.scriptGuestIds
              .where((id) => !presentIds.contains(id))
              .length;
          final speakingNpcCount =
              presentNpcs
                  .where(
                    (n) =>
                        n.role != 'mascot' &&
                        !n.appearance.bodyId.startsWith('ani_'),
                  )
                  .length +
              extraGuests;

          final speakerId =
              prompt?.speakerId ??
              (companion.isWarmReactionActive
                  ? host.activeCompanionId
                  : session.lastDialogueSpeakerId);
          final rawSpeakerName = speakerId != null
              ? pack.npcs[speakerId]?.name
              : null;
          final speakerName = roomHost != null && rawSpeakerName != null
              ? rawSpeakerName.split(' (').first.trim()
              : rawSpeakerName;

          final held = roomHost?.script.heldItem;

          final foot = RoomBottomOverlay.measure(
            bundle: bundle,
            snapshot: snapshot,
            prompt: prompt,
            cam: renderer.cam,
            frame: renderer.frame,
            corner: camera.corner,
            availH: availH,
            displayH: displayH,
            maxH: maxH,
            padBottom: pad.bottom,
            isHome: isHome,
            lastTappedClosetProp: session.lastTappedClosetProp,
            onOpenCloset: onOpenCloset,
            itemsDrawerOpen: session.itemsDrawerOpen,
            holdingItem: held != null,
            quietMode: session.quietMode,
            freeTapLabel: session.freeTapLabel,
            dialogueText: session.dialogueText,
            speechFeedbackText: session.speechFeedbackText,
            companionWarmReaction: companion.isWarmReactionActive,
            companionWarmText: session.companionPokeText,
            lockedInteractionHint: session.lockedInteractionHint,
            captionVisible: titles.captionVisible,
            captionMounted: titles.captionMounted,
          );

          final maxPanX = math.max(0.0, (displayW - availW) * 0.5);
          final isListeningPrompt = prompt?.kind == TownPromptKind.listening;

          double panXFor(double maxPanX) => computeRoomPanX(
            bundle: bundle,
            maxPanX: maxPanX,
            isListeningPrompt: isListeningPrompt,
            playerX: parts.actors.playerX,
            hasManualPan: session.hasManualPan,
            manualPanX: session.manualPanX,
          );

          final stageWidget = _buildStage(
            scene: RoomStageScene(
              snapshot: snapshot,
              pack: pack,
              bundle: bundle,
              locale: locale,
              isListeningPrompt: isListeningPrompt,
              topNeed: renderer.displayedTopNeed,
            ),
            geometry: RoomStageGeometry(
              availW: availW,
              availH: availH,
              displayW: displayW,
              displayH: displayH,
              padTop: pad.top,
              bottomOverlayClearY: foot.clearY,
              topHudClearPicY: topHudClearPicY,
            ),
            panXFor: panXFor,
          );

          final cues = RoomHudCues(
            hasArrivalPlan: session.activeArrivalPlan != null,
            showDueCue: showDueCue,
            showGrowUpCue: showGrowUpCue,
          );

          return RoomKeyboard(
            onReplay: parts.homeActions.handleRepeat,
            onOpenMap: onOpenMap,
            onTurn: bundle.is3dRoom && bundle.supportsCornerTurn
                ? (step) => parts.corner.cycleRoomCorner(step: step)
                : null,
            onEscape: () {
              if (session.itemsDrawerOpen) {
                parts.homeActions.closeItemsDrawer();
              } else if (parts.wordMeaning.selectedWordMeaning != null) {
                host.update(parts.wordMeaning.clearSelectedWordMeaning);
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RoomStagePan(
                  availW: availW,
                  availH: availH,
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
                RoomHudLayer(
                  padTop: pad.top,
                  reduceMotion: services.reduceMotion,
                  scripted: roomHost != null,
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
                        : RoomGoalRing.button(
                            card: _activeQuestCard,
                            justDone: session.questJustDone,
                            pack: pack,
                            icons: bundle.itemSprites,
                            onPressed: parts.bridge.handleOpenQuestSheet,
                          ),
                  ),
                  cues: cues,
                  text: RoomHudText(
                    pack: pack,
                    dir: dir,
                    locale: locale,
                    roomTitleText: titles.roomTitleText,
                    roomTitleVisible: titles.roomTitleVisible,
                    roomTitleMounted: titles.roomTitleMounted,
                  ),
                  actions: RoomHudActions(
                    onTapNeedBadge: parts.guidance.handleTapNeedBadge,
                    onToggleItemsDrawer: parts.homeActions.toggleItemsDrawer,
                    onOpenMap: onOpenMap,
                    onStartDueReview: parts.teacher.handleStartA1DueReview,
                    onGrowUp: onRequestGrowUp,
                    onRoomTitleFadeEnd: titles.handleRoomTitleFadeEnd,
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
                    maxWidth: maxW >= desktopWidth ? desktopCaptionWidth : null,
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
                    ),
                    lines: RoomSubtitleLines(
                      prompt: prompt,
                      speakerName: speakerName,
                      showInlineSpeaker: speakingNpcCount >= 2,
                      freeTapLabel: session.freeTapLabel,
                      dialogueText: session.dialogueText,
                      speechFeedbackText: session.speechFeedbackText,
                      companionWarmReaction: companion.isWarmReactionActive,
                      companionWarmText: session.companionPokeText,
                      lockedInteractionHint: session.lockedInteractionHint,
                      selectedWordMeaning:
                          parts.wordMeaning.selectedWordMeaning,
                      fallbackListeningOptions: foot.fallbackListeningOptions,
                    ),
                    actions: RoomSubtitleActions(
                      onCaptionFadeEnd: titles.handleCaptionFadeEnd,
                      onTapWord: parts.wordMeaning.handleTapSubtitleWord,
                      onWalkAway: parts.homeActions.handleWalkAway,
                      onListeningPick: parts.answers.handleListeningPick,
                      onMicPressed:
                          (session.micState == NocheMicState.ready ||
                              session.micState == NocheMicState.notYet)
                          ? parts.speech.handleMicPressed
                          : null,
                      onToggleQuietMode: parts.speech.toggleQuietMode,
                      onPreviewQuietOption: parts.speech.previewQuietOption,
                      onConfirmQuietOption: parts.speech.confirmQuietOption,
                      onOpenCloset: onOpenCloset,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildStage({
    required RoomStageScene scene,
    required RoomStageGeometry geometry,
    required double Function(double maxPanX) panXFor,
  }) {
    final renderer = parts.renderer;
    return RoomStageView(
      scene: scene,
      geometry: geometry,
      picture: RoomStagePicture(
        pixels: renderer.displayPixels,
        frame: renderer.frame,
        cam: renderer.cam,
        repaint: renderer.repaint,
        cornerFadeOpacity: parts.corner.fadeOpacity,
        reduceMotion: services.reduceMotion,
      ),
      live: RoomStageLive(
        frame: () => renderer.frame,
        cam: () => renderer.cam,
        corner: () => parts.camera.corner,
        panX: panXFor,
        topHudHeight: () => topHudHeight,
        npcHitRects: () => renderer.npcHitRects,
        npcDrawn: (id) => renderer.npcDrawn[id],
        playerRect: () => renderer.playerHitRect,
        hideTownMapDoorways: () {
          final quests = parts.session.roomHost?.script.quests;
          return quests != null && quests.isNotEmpty && !quests.first.isDone;
        },
        hiddenDoorwayIds: () =>
            parts.session.roomHost?.script.hiddenDoorwayIds ?? const <String>{},
        guidedDoorwayId: () => parts.companion.guidedDoorwayId,
        excludedTouchAreaIds: () =>
            RoomTouchFeedback.excludedTouchAreaIdsForScript(
              parts.session.roomHost?.script,
            ),
      ),
      taps: RoomStageTaps(
        onTapPixel: parts.stageTaps.handleTapPixel,
        onPointerDownPixel: parts.stageTaps.handlePointerDownPixel,
        onNpcTapDown: (at) => renderer.pendingNpcOverlayTap = at,
        takeNpcTapDown: () {
          final at = renderer.pendingNpcOverlayTap;
          renderer.pendingNpcOverlayTap = null;
          return at;
        },
        onRoomTap: (tap) => parts.stageTaps.handleRoomTap(tap, scene.bundle),
      ),
      canOpenMap: onOpenMap != null,
      sleepTransitionActive: parts.session.sleepTransitionActive,
    );
  }
}
