import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Shared widget keys for [TownRoomScreen] and its chrome sub-widgets.
abstract final class TownRoomKeys {
  static const Key stagePixelViewKey = ValueKey<String>('town_room_pixel_view');
  static const Key signOverlayKey = ValueKey<String>('town_room_sign_overlay');
  static const Key quietToggleKey = ValueKey<String>('town_room_quiet_toggle');
  static const Key repeatButtonKey = ValueKey<String>(
    'town_room_repeat_button',
  );
  static const Key walkAwayButtonKey = ValueKey<String>(
    'town_room_walk_away_button',
  );
  static const Key micButtonKey = ValueKey<String>('town_room_mic_button');
  static const Key dialogueBubbleKey = ValueKey<String>(
    'town_room_dialogue_bubble',
  );
  static const Key quietBubblesKey = ValueKey<String>(
    'town_room_quiet_bubbles',
  );
  static const Key itemsDrawerToggleKey = ValueKey<String>(
    'town_room_items_drawer_toggle',
  );
  static const Key freeTapEchoKey = ValueKey<String>('town_room_free_tap_echo');
  static const Key mapButtonKey = ValueKey<String>('town_room_map_button');
  static const Key sleepButtonKey = ValueKey<String>('town_room_sleep_button');
  static const Key sleepTransitionKey = ValueKey<String>(
    'town_room_sleep_transition',
  );
  static const Key timeBlockIndicatorKey = ValueKey<String>(
    'town_room_time_block',
  );
  static const Key planEncounterBannerKey = ValueKey<String>(
    'town_room_plan_encounter',
  );
  static const Key a1DueReviewButtonKey = ValueKey<String>(
    'town_a1_due_review_button',
  );
  static const Key a1ExtraIntroButtonKey = ValueKey<String>(
    'town_a1_extra_intro_button',
  );
  static const Key a1GrowUpButtonKey = ValueKey<String>(
    'town_a1_grow_up_button',
  );
  static const Key companionWarmBannerKey = ValueKey<String>(
    'town_companion_warm_banner',
  );
  static const Key lockedInteractionHintKey = ValueKey<String>(
    'town_locked_interaction_hint',
  );
  static const Key shopFeedbackKey = ValueKey<String>(
    'town_room_shop_feedback',
  );
  static const Key wordMeaningChipKey = ValueKey<String>(
    'town_room_word_meaning_chip',
  );
  static const Key closetActionButtonKey = ValueKey<String>(
    'town_room_closet_action_button',
  );
  static const Key returnDoorwayButtonKey = ValueKey<String>(
    'town_room_return_doorway_button',
  );
  static const Key roomTitlePlateKey = ValueKey<String>(
    'town_room_title_plate',
  );
  static const Key cameraOrbitButtonKey = ValueKey<String>(
    'town_room_camera_orbit_button',
  );
  static const Key cameraZoomButtonKey = ValueKey<String>(
    'town_room_camera_zoom_button',
  );
  static const Key heldDrinkActionKey = ValueKey<String>(
    'town_room_held_drink_action',
  );
  static const Key heldPutDownActionKey = ValueKey<String>(
    'town_room_held_put_down_action',
  );

  static Key needBadgeKey(NeedArea area) =>
      ValueKey<String>('town_room_need_badge_${area.name}');
  static Key buildingTabKey(String id) => ValueKey<String>('town_building_$id');
  static Key npcKey(String id) => ValueKey<String>('town_npc_$id');
  static Key listeningOptionKey(String id) =>
      ValueKey<String>('town_listening_option_$id');
  static Key wrongItemOptionKey(String id) =>
      ValueKey<String>('town_wrong_item_option_$id');
  static Key buyItemKey(String id) => ValueKey<String>('town_buy_item_$id');
  static Key placeItemKey(String id) => ValueKey<String>('town_place_item_$id');
  static Key useHomeItemKey(String id) =>
      ValueKey<String>('town_use_home_item_$id');
  static Key doorwaySignKey(String doorwayId) =>
      ValueKey<String>('town_doorway_sign_$doorwayId');
}

/// Shared building-label helper preserved for [TownMapScreen] and stage semantics.
abstract final class TownRoomTopBar {
  static String buildingLabel(TownBuilding b, TownPack pack) =>
      TownRoomHudOverlay.buildingLabel(b, pack);
}

/// Minimal translucent floating top HUD over the full-bleed room scene.
class TownRoomHudOverlay extends StatelessWidget {
  const TownRoomHudOverlay({
    super.key,
    required this.snapshot,
    required this.isHome,
    required this.itemsDrawerOpen,
    required this.onToggleItemsDrawer,
    this.onOpenMap,
    this.actionableNeeds = const [],
    this.selectedNeed,
    this.onTapNeedBadge,
    this.showActiveQuietToggle = false,
    this.onToggleQuietMode,
    this.showQuestButton = false,
    this.questHasActive = false,
    this.onOpenQuests,
  });

  final TownSnapshot snapshot;
  final bool isHome;
  final bool itemsDrawerOpen;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenMap;
  final List<({NeedArea area, NeedSeverity severity})> actionableNeeds;
  final NeedArea? selectedNeed;
  final ValueChanged<NeedArea>? onTapNeedBadge;
  final bool showActiveQuietToggle;
  final VoidCallback? onToggleQuietMode;
  final bool showQuestButton;
  final bool questHasActive;
  final VoidCallback? onOpenQuests;

  static String buildingLabel(TownBuilding b, TownPack pack) {
    final signKey = 'sign_${b.id}';
    final signText = pack.signs[signKey];
    if (signText != null && signText.isNotEmpty) return signText;
    final roomSignKey = pack.rooms[b.entryRoomId]?.signAnchors
        .map((a) => pack.signs[a.textKey])
        .firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);
    if (roomSignKey != null && roomSignKey.isNotEmpty) return roomSignKey;
    return TownWording.buildingFallbackLabel(b.id);
  }

  @override
  Widget build(BuildContext context) {
    final showItemsToggle = !isHome || snapshot.ownedHomeItems.isNotEmpty;
    final showQuietHudToggle =
        showActiveQuietToggle && onToggleQuietMode != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (onOpenMap != null)
          _HudIconButton(
            buttonKey: TownRoomKeys.mapButtonKey,
            icon: NocheIcons.map,
            semanticLabel: TownWording.townMapButton,
            onPressed: onOpenMap!,
          )
        else
          const SizedBox.shrink(),
        const SizedBox(width: 8),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < actionableNeeds.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    TownNeedBadge(
                      key: TownRoomKeys.needBadgeKey(actionableNeeds[i].area),
                      area: actionableNeeds[i].area,
                      severity: actionableNeeds[i].severity,
                      selected: selectedNeed == actionableNeeds[i].area,
                      semanticLabel: TownWording.needVisualSemantic(
                        actionableNeeds[i].area,
                      ),
                      onPressed: onTapNeedBadge != null
                          ? () => onTapNeedBadge!(actionableNeeds[i].area)
                          : null,
                    ),
                  ],
                  if (showQuietHudToggle) ...[
                    if (actionableNeeds.isNotEmpty) const SizedBox(width: 4),
                    _HudIconButton(
                      buttonKey: TownRoomKeys.quietToggleKey,
                      icon: NocheIcons.headphones,
                      semanticLabel: TownWording.quietModeOnSemantic,
                      active: true,
                      toggled: true,
                      onPressed: onToggleQuietMode!,
                    ),
                  ],
                  if (showQuestButton && onOpenQuests != null) ...[
                    if (actionableNeeds.isNotEmpty || showQuietHudToggle)
                      const SizedBox(width: 4),
                    TownQuestButton(
                      hasActiveQuests: questHasActive,
                      onPressed: onOpenQuests!,
                    ),
                  ],
                  if (showItemsToggle) ...[
                    if (actionableNeeds.isNotEmpty ||
                        showQuietHudToggle ||
                        (showQuestButton && onOpenQuests != null))
                      const SizedBox(width: 4),
                    _HudIconButton(
                      buttonKey: TownRoomKeys.itemsDrawerToggleKey,
                      icon: TownIcons.gear,
                      semanticLabel: isHome
                          ? TownWording.homeItemsButton
                          : TownWording.shopItemsButton,
                      active: itemsDrawerOpen,
                      onPressed: onToggleItemsDrawer,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact in-world doorway sign pill showing icon + localized destination name.
class TownDoorwaySign extends StatelessWidget {
  const TownDoorwaySign({
    super.key,
    required this.doorway,
    required this.pack,
    required this.dir,
    required this.locale,
    required this.onTap,
    this.isGuided = false,
  });

  final TownRoomDoorway doorway;
  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final VoidCallback onTap;
  final bool isGuided;

  static String? _cleanSign(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final concise = trimmed.split(' — ').first.trim();
    return concise.isEmpty ? null : concise;
  }

  /// Resolves the concise destination label for [doorway] from [pack].
  static String resolveLabel(TownRoomDoorway doorway, TownPack pack) {
    if (doorway.labelKey != null) {
      final direct = _cleanSign(pack.signs[doorway.labelKey!]);
      if (direct != null) return direct;
    }
    if (doorway.targetKind == TownDoorwayTargetKind.room &&
        doorway.targetRoomId != null) {
      final targetRoom = pack.rooms[doorway.targetRoomId!];
      if (targetRoom != null) {
        for (final anchor in targetRoom.signAnchors) {
          final signText = _cleanSign(pack.signs[anchor.textKey]);
          if (signText != null) return signText;
        }
      }
      return TownWording.roomFallbackLabel(doorway.targetRoomId!);
    }
    if (doorway.targetKind == TownDoorwayTargetKind.townMap) {
      final signTownMap = _cleanSign(pack.signs['sign_town_map']);
      if (signTownMap != null) return signTownMap;
      final a11yMap = pack.language.a11yWords['map']?.trim();
      if (a11yMap != null && a11yMap.isNotEmpty) return a11yMap;
      final tabMap = pack.language.tabNames['map']?.trim();
      if (tabMap != null && tabMap.isNotEmpty) return tabMap;
      return TownWording.townMapButton;
    }
    return TownWording.townMapButton;
  }

  Widget _buildIcon(Color color) {
    if (doorway.targetKind == TownDoorwayTargetKind.townMap) {
      return NocheIcon(NocheIcons.map, size: 12, color: color);
    }
    final targetRoomId = doorway.targetRoomId ?? '';
    if (targetRoomId.contains('kitchen')) {
      return NocheIcon(TownIcons.hungry, size: 12, color: color);
    }
    if (targetRoomId.contains('bedroom')) {
      return NocheIcon(TownIcons.tired, size: 12, color: color);
    }
    return switch (doorway.direction) {
      TownDoorwayDirection.north => NocheIcon(
        NocheIcons.chevronUp,
        size: 12,
        color: color,
      ),
      TownDoorwayDirection.south || TownDoorwayDirection.exit => NocheIcon(
        NocheIcons.chevronDown,
        size: 12,
        color: color,
      ),
      TownDoorwayDirection.west => Directionality(
        textDirection: TextDirection.ltr,
        child: NocheIcon(NocheIcons.back, size: 12, color: color),
      ),
      TownDoorwayDirection.east => Directionality(
        textDirection: TextDirection.ltr,
        child: Transform.flip(
          flipX: true,
          child: NocheIcon(NocheIcons.back, size: 12, color: color),
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final label = resolveLabel(doorway, pack);
    final borderColor = isGuided ? NocheColors.next : NocheColors.line;
    final fgColor = isGuided ? NocheColors.next : NocheColors.text;
    return Semantics(
      button: true,
      label: TownWording.returnDoorwaySemantic(label),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: 6,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: NocheColors.panel.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(NocheSize.chipRadius),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildIcon(fgColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textDirection: dir,
                  locale: locale,
                  style: NocheType.forScript(
                    NocheType.label,
                    pack.language.script,
                  ).copyWith(color: fgColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small, non-interactive room title plate shown briefly upon entering a room.
class TownRoomTitlePlate extends StatelessWidget {
  const TownRoomTitlePlate({
    super.key,
    required this.title,
    required this.script,
    required this.dir,
    required this.locale,
  });

  final String title;
  final String script;
  final TextDirection dir;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        key: TownRoomKeys.roomTitlePlateKey,
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 12,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: NocheColors.panel.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
          border: Border.all(color: NocheColors.line, width: 1),
        ),
        child: Text(
          title,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textDirection: dir,
          locale: locale,
          style: NocheType.forScript(
            NocheType.labelStrong,
            script,
          ).copyWith(color: NocheColors.text),
        ),
      ),
    );
  }
}

class _HudIconButton extends StatelessWidget {
  const _HudIconButton({
    required this.buttonKey,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.active = false,
    this.toggled,
  });

  final Key buttonKey;
  final NocheIconData icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool active;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? NocheColors.chip.withValues(alpha: 0.94)
        : NocheColors.panel.withValues(alpha: 0.88);
    final borderColor = active ? NocheColors.next : NocheColors.line;
    final iconColor = active ? NocheColors.next : NocheColors.text;
    return Semantics(
      button: true,
      toggled: toggled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        key: buttonKey,
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: borderColor, width: 1),
          ),
          alignment: AlignmentDirectional.center,
          child: NocheIcon(icon, size: 18, color: iconColor),
        ),
      ),
    );
  }
}

/// Compact floating Noche camera controls for 3D rooms (corner orbit + 1×/2× zoom).
class Town3dCameraControls extends StatelessWidget {
  const Town3dCameraControls({
    super.key,
    required this.cameraZoom,
    required this.onOrbitCorner,
    required this.onToggleZoom,
  });

  final int cameraZoom;
  final VoidCallback onOrbitCorner;
  final VoidCallback onToggleZoom;

  @override
  Widget build(BuildContext context) {
    final isZoomed = cameraZoom > 1;
    final zoomBg = isZoomed
        ? NocheColors.chip.withValues(alpha: 0.94)
        : NocheColors.panel.withValues(alpha: 0.88);
    final zoomBorder = isZoomed ? NocheColors.next : NocheColors.line;
    final zoomFg = isZoomed ? NocheColors.next : NocheColors.text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: TownWording.cameraOrbitSemantic,
          excludeSemantics: true,
          onTap: onOrbitCorner,
          child: GestureDetector(
            key: TownRoomKeys.cameraOrbitButtonKey,
            behavior: HitTestBehavior.opaque,
            onTap: onOrbitCorner,
            child: Container(
              height: 32,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: NocheColors.panel.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              alignment: AlignmentDirectional.center,
              child: const NocheIcon(
                NocheIcons.replay,
                size: 16,
                color: NocheColors.text,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          toggled: isZoomed,
          label: isZoomed
              ? TownWording.cameraZoomOutSemantic
              : TownWording.cameraZoomInSemantic,
          excludeSemantics: true,
          onTap: onToggleZoom,
          child: GestureDetector(
            key: TownRoomKeys.cameraZoomButtonKey,
            behavior: HitTestBehavior.opaque,
            onTap: onToggleZoom,
            child: Container(
              height: 32,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: zoomBg,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: zoomBorder, width: 1),
              ),
              alignment: AlignmentDirectional.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NocheIcon(NocheIcons.search, size: 14, color: zoomFg),
                  const SizedBox(width: 4),
                  Text(
                    TownWording.cameraZoomLabel(cameraZoom),
                    style: NocheType.labelStrong.copyWith(color: zoomFg),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact floating bottom subtitle bar over the full-bleed room scene.
///
/// Hidden when idle so the pixel art stays unobstructed. Shows at most 1-2
/// lines of speech/echo/hint, optional inline speaker label in multi-speaker
/// rooms, tap-any-word concise meaning gloss on demand, inline dismiss icon,
/// and docked mic, quiet-mode toggle, or quiet-reply controls when active.
class TownSubtitleBar extends StatelessWidget {
  const TownSubtitleBar({
    super.key,
    required this.pack,
    required this.dir,
    required this.locale,
    required this.learnerLevel,
    required this.quietMode,
    required this.micState,
    required this.previewedQuietOptionId,
    required this.onTapWord,
    required this.onWalkAway,
    required this.onListeningPick,
    required this.onPreviewQuietOption,
    required this.onConfirmQuietOption,
    this.prompt,
    this.speakerName,
    this.showInlineSpeaker = false,
    this.freeTapLabel,
    this.dialogueText,
    this.speechFeedbackText,
    this.companionWarmReaction = false,
    this.companionWarmText,
    this.lockedInteractionHint,
    this.selectedWordMeaning,
    this.captionVisible = true,
    this.captionMounted = true,
    this.captionFadeDuration = NocheMotion.quick,
    this.onCaptionFadeEnd,
    this.showClosetAction = false,
    this.closetActionOuterKey,
    this.fallbackListeningOptions = const [],
    this.onMicPressed,
    this.onToggleQuietMode,
    this.onOpenCloset,
  });

  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final CefrLevel learnerLevel;
  final bool quietMode;
  final NocheMicState micState;
  final String? previewedQuietOptionId;
  final void Function(String word, {String? fullSubtitle, int? wordIndex})
  onTapWord;
  final VoidCallback onWalkAway;
  final ValueChanged<String> onListeningPick;
  final ValueChanged<TownQuietReplyChoice> onPreviewQuietOption;
  final ValueChanged<TownQuietReplyChoice> onConfirmQuietOption;
  final TownActivePrompt? prompt;
  final String? speakerName;
  final bool showInlineSpeaker;
  final String? freeTapLabel;
  final String? dialogueText;
  final String? speechFeedbackText;
  final bool companionWarmReaction;
  final String? companionWarmText;
  final String? lockedInteractionHint;
  final String? selectedWordMeaning;
  final bool captionVisible;
  final bool captionMounted;
  final Duration captionFadeDuration;
  final VoidCallback? onCaptionFadeEnd;
  final bool showClosetAction;
  final Key? closetActionOuterKey;
  final List<TownPromptOption> fallbackListeningOptions;
  final VoidCallback? onMicPressed;
  final VoidCallback? onToggleQuietMode;
  final VoidCallback? onOpenCloset;

  /// Whether [prompt] is a speaking-turn prompt where the Quiet mode toggle
  /// lives inside [TownSubtitleBar].
  static bool isSpeakingTurnPrompt(TownActivePrompt? prompt) =>
      prompt != null &&
      (prompt.kind == TownPromptKind.speaking ||
          prompt.kind == TownPromptKind.wrongItemConfirm ||
          prompt.kind == TownPromptKind.quietChoice);

  /// Returns `true` when [TownSubtitleBar] will render visible chrome for
  /// these inputs.
  static bool willRenderContent({
    required CefrLevel learnerLevel,
    required bool quietMode,
    TownActivePrompt? prompt,
    String? freeTapLabel,
    String? dialogueText,
    String? speechFeedbackText,
    bool companionWarmReaction = false,
    String? companionWarmText,
    String? lockedInteractionHint,
    bool showClosetAction = false,
    List<TownPromptOption> fallbackListeningOptions = const [],
    VoidCallback? onOpenCloset,
    bool captionVisible = true,
    bool captionMounted = true,
    bool hasQuietToggleHandler = false,
  }) {
    final bubbleText = speechFeedbackText ?? prompt?.text ?? dialogueText;
    final hasBubble = bubbleText != null && bubbleText.isNotEmpty;
    final hasWarm =
        companionWarmReaction &&
        companionWarmText != null &&
        companionWarmText.isNotEmpty;
    final hasEcho = freeTapLabel != null && freeTapLabel.isNotEmpty;
    final hasLocked =
        lockedInteractionHint != null && lockedInteractionHint.isNotEmpty;
    final hasCaptionText = hasBubble || hasWarm || hasEcho || hasLocked;
    final showCaptionPlate = captionMounted && hasCaptionText;
    final showDismissInCaption =
        prompt != null && showCaptionPlate && captionVisible;
    final showFallbackDismiss = prompt != null && !showDismissInCaption;
    final isSpeakingTurn = isSpeakingTurnPrompt(prompt);
    final showQuietToggle = isSpeakingTurn && hasQuietToggleHandler;
    final showQuietBubbles =
        quietMode &&
        learnerLevel.index >= CefrLevel.a2.index &&
        prompt != null &&
        (prompt.kind == TownPromptKind.quietChoice ||
            prompt.kind == TownPromptKind.speaking) &&
        prompt.allowQuietBubbles &&
        prompt.options.length >= 2 &&
        prompt.options.length <= 3;
    final showMic =
        !quietMode &&
        prompt != null &&
        (prompt.kind == TownPromptKind.speaking ||
            prompt.kind == TownPromptKind.wrongItemConfirm);
    final showWrongItemOptions =
        prompt != null &&
        prompt.kind == TownPromptKind.wrongItemConfirm &&
        prompt.options.isNotEmpty;
    final showFallbackListening =
        prompt != null &&
        prompt.kind == TownPromptKind.listening &&
        fallbackListeningOptions.isNotEmpty;
    final hasActionPills =
        (showClosetAction && onOpenCloset != null) ||
        showWrongItemOptions ||
        showFallbackListening;
    return showCaptionPlate ||
        hasActionPills ||
        showMic ||
        showQuietToggle ||
        showQuietBubbles ||
        showFallbackDismiss;
  }

  @override
  Widget build(BuildContext context) {
    final bubbleText = speechFeedbackText ?? prompt?.text ?? dialogueText;
    final hasBubble = bubbleText != null && bubbleText.isNotEmpty;
    final hasWarm =
        companionWarmReaction &&
        companionWarmText != null &&
        companionWarmText!.isNotEmpty;
    final hasEcho = freeTapLabel != null && freeTapLabel!.isNotEmpty;
    final hasLocked =
        lockedInteractionHint != null && lockedInteractionHint!.isNotEmpty;

    final isSpeakingTurn = isSpeakingTurnPrompt(prompt);
    final showQuietToggle = isSpeakingTurn && onToggleQuietMode != null;

    final showQuietBubbles =
        quietMode &&
        learnerLevel.index >= CefrLevel.a2.index &&
        prompt != null &&
        (prompt!.kind == TownPromptKind.quietChoice ||
            prompt!.kind == TownPromptKind.speaking) &&
        prompt!.allowQuietBubbles &&
        prompt!.options.length >= 2 &&
        prompt!.options.length <= 3;

    final showMic =
        !quietMode &&
        prompt != null &&
        (prompt!.kind == TownPromptKind.speaking ||
            prompt!.kind == TownPromptKind.wrongItemConfirm);

    final showWrongItemOptions =
        prompt != null &&
        prompt!.kind == TownPromptKind.wrongItemConfirm &&
        prompt!.options.isNotEmpty;

    final showFallbackListening =
        prompt != null &&
        prompt!.kind == TownPromptKind.listening &&
        fallbackListeningOptions.isNotEmpty;

    final hasCaptionText = hasBubble || hasWarm || hasEcho || hasLocked;
    final showCaptionPlate = captionMounted && hasCaptionText;
    final showDismissInCaption =
        prompt != null && showCaptionPlate && captionVisible;
    final showFallbackDismiss = prompt != null && !showDismissInCaption;
    final hasActionPills =
        (showClosetAction && onOpenCloset != null) ||
        showWrongItemOptions ||
        showFallbackListening;

    if (!showCaptionPlate &&
        !hasActionPills &&
        !showMic &&
        !showQuietToggle &&
        !showQuietBubbles &&
        !showFallbackDismiss) {
      return const SizedBox.shrink();
    }

    final Key? barKey;
    final String? displayText;
    if (hasBubble) {
      barKey = TownRoomKeys.dialogueBubbleKey;
      displayText = bubbleText;
    } else if (hasWarm) {
      barKey = TownRoomKeys.companionWarmBannerKey;
      displayText = companionWarmText;
    } else if (hasEcho) {
      barKey = TownRoomKeys.freeTapEchoKey;
      displayText = freeTapLabel;
    } else if (hasLocked) {
      barKey = TownRoomKeys.lockedInteractionHintKey;
      displayText = lockedInteractionHint;
    } else {
      barKey = null;
      displayText = null;
    }

    final showSpeaker =
        showInlineSpeaker &&
        (hasBubble || hasWarm) &&
        speakerName != null &&
        speakerName!.isNotEmpty;
    final barBg = NocheColors.panel.withValues(alpha: 0.92);

    Widget buildQuietToggle() {
      final semantic = quietMode
          ? TownWording.quietModeOnSemantic
          : TownWording.quietModeOffSemantic;
      return _HudIconButton(
        buttonKey: TownRoomKeys.quietToggleKey,
        icon: NocheIcons.headphones,
        semanticLabel: semantic,
        active: quietMode,
        toggled: quietMode,
        onPressed: onToggleQuietMode!,
      );
    }

    Widget buildFallbackDismiss() => _HudIconButton(
      buttonKey: TownRoomKeys.walkAwayButtonKey,
      icon: NocheIcons.close,
      semanticLabel: TownWording.walkAwayButton,
      onPressed: onWalkAway,
    );

    final hasLowerRow = showQuietBubbles || showCaptionPlate || hasActionPills;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showMic)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: hasLowerRow ? 8 : 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                NocheMic.custom(
                  key: TownRoomKeys.micButtonKey,
                  state: micState,
                  micWords: pack.language.micWords,
                  script: pack.language.script,
                  textDirection: dir,
                  locale: locale,
                  a11yWords: pack.language.a11yWords,
                  onPressed: onMicPressed,
                ),
                if (showQuietToggle) ...[
                  const SizedBox(width: 12),
                  buildQuietToggle(),
                ],
                if (showFallbackDismiss) ...[
                  const SizedBox(width: 12),
                  buildFallbackDismiss(),
                ],
              ],
            ),
          )
        else if (showQuietToggle || showFallbackDismiss)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: hasLowerRow ? 8 : 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (showQuietToggle) buildQuietToggle(),
                if (showQuietToggle && showFallbackDismiss)
                  const SizedBox(width: 12),
                if (showFallbackDismiss) buildFallbackDismiss(),
              ],
            ),
          ),
        if (showQuietBubbles)
          Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 8),
            child: TownQuietReplyBubbles.controlled(
              key: TownRoomKeys.quietBubblesKey,
              choices: [
                for (final opt in prompt!.options)
                  TownQuietReplyChoice.fromPromptOption(opt),
              ],
              previewedId: previewedQuietOptionId,
              onPreview: onPreviewQuietOption,
              onConfirm: onConfirmQuietOption,
              languageDirection: pack.language.direction,
              script: pack.language.script,
              locale: locale,
            ),
          ),
        if (showCaptionPlate)
          Center(
            child: IgnorePointer(
              ignoring: !captionVisible,
              child: AnimatedOpacity(
                opacity: captionVisible ? 1.0 : 0.0,
                duration: captionFadeDuration,
                onEnd: onCaptionFadeEnd,
                child: Container(
                  key: barKey,
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: barBg,
                    borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                    border: Border.all(color: NocheColors.line, width: 1),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (selectedWordMeaning != null &&
                          selectedWordMeaning!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(bottom: 4),
                          child: Text(
                            selectedWordMeaning!,
                            key: TownRoomKeys.wordMeaningChipKey,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NocheType.bodySmall.copyWith(
                              color: NocheColors.label,
                            ),
                          ),
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (hasLocked &&
                              !hasBubble &&
                              !hasWarm &&
                              !hasEcho) ...[
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: NocheIcon(
                                NocheIcons.lock,
                                size: 16,
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                          if (displayText != null && displayText.isNotEmpty)
                            Flexible(
                              fit: FlexFit.loose,
                              child:
                                  (hasLocked &&
                                      !hasBubble &&
                                      !hasWarm &&
                                      !hasEcho)
                                  ? Text(
                                      displayText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: NocheType.bodySmall.copyWith(
                                        color: NocheColors.text,
                                      ),
                                    )
                                  : Builder(
                                      builder: (context) {
                                        final words = displayText!
                                            .split(RegExp(r'\s+'))
                                            .where((w) => w.isNotEmpty)
                                            .toList();
                                        return Wrap(
                                          alignment: WrapAlignment.center,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          textDirection: dir,
                                          spacing: 4,
                                          runSpacing: 2,
                                          children: [
                                            if (showSpeaker)
                                              Text(
                                                '$speakerName:',
                                                textDirection: dir,
                                                locale: locale,
                                                style: NocheType.labelStrong
                                                    .copyWith(
                                                      color: NocheColors.next,
                                                    ),
                                              ),
                                            for (
                                              var i = 0;
                                              i < words.length;
                                              i++
                                            )
                                              GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onTap: () => onTapWord(
                                                  words[i],
                                                  fullSubtitle: displayText,
                                                  wordIndex: i,
                                                ),
                                                child: Text(
                                                  words[i],
                                                  textDirection: dir,
                                                  locale: locale,
                                                  style:
                                                      NocheType.forScript(
                                                        NocheType.body,
                                                        pack.language.script,
                                                      ).copyWith(
                                                        color: NocheColors.text,
                                                      ),
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                            ),
                          if (showDismissInCaption) ...[
                            const SizedBox(width: 6),
                            Semantics(
                              button: true,
                              label: TownWording.walkAwayButton,
                              excludeSemantics: true,
                              onTap: onWalkAway,
                              child: GestureDetector(
                                key: TownRoomKeys.walkAwayButtonKey,
                                behavior: HitTestBehavior.opaque,
                                onTap: onWalkAway,
                                child: const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: Center(
                                    child: NocheIcon(
                                      NocheIcons.close,
                                      size: 16,
                                      color: NocheColors.label,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (hasActionPills)
          Padding(
            padding: EdgeInsetsDirectional.only(top: showCaptionPlate ? 6 : 0),
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (showClosetAction && onOpenCloset != null)
                    _fitPill(
                      script: pack.language.script,
                      alignment: AlignmentDirectional.center,
                      child: () {
                        final closetPill = NochePill.outline(
                          key: TownRoomKeys.closetActionButtonKey,
                          label: TownWording.closetButton,
                          leading: const NocheIcon(
                            TownIcons.body,
                            size: 16,
                            color: NocheColors.text,
                          ),
                          onPressed: onOpenCloset,
                        );
                        return closetActionOuterKey != null
                            ? KeyedSubtree(
                                key: closetActionOuterKey,
                                child: closetPill,
                              )
                            : closetPill;
                      }(),
                    ),
                  if (showWrongItemOptions)
                    for (final opt in prompt!.options)
                      _fitPill(
                        script: pack.language.script,
                        alignment: AlignmentDirectional.center,
                        child: NochePill.outline(
                          key: TownRoomKeys.wrongItemOptionKey(opt.id),
                          label: opt.label,
                          script: pack.language.script,
                          locale: locale,
                          onPressed: () => onListeningPick(opt.id),
                        ),
                      ),
                  if (showFallbackListening)
                    for (final opt in fallbackListeningOptions)
                      _fitPill(
                        script: pack.language.script,
                        alignment: AlignmentDirectional.center,
                        child: NochePill.outline(
                          key: TownRoomKeys.listeningOptionKey(
                            opt.itemId ?? opt.id,
                          ),
                          label: opt.label,
                          script: pack.language.script,
                          locale: locale,
                          onPressed: () =>
                              onListeningPick(opt.itemId ?? opt.id),
                        ),
                      ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Home/Shop items drawer for buying unowned functional home items in a shop
/// or placing/toggling owned functional items in Home.
class TownRoomItemsDrawer extends StatelessWidget {
  const TownRoomItemsDrawer({
    super.key,
    required this.snapshot,
    required this.pack,
    required this.isHome,
    required this.dir,
    required this.locale,
    required this.activeHomeItemToggles,
    this.shopFeedbackText,
    required this.onBuyItem,
    required this.onPlaceHomeItem,
    required this.onUseHomeItem,
    this.onClose,
  });

  final TownSnapshot snapshot;
  final TownPack pack;
  final bool isHome;
  final TextDirection dir;
  final Locale locale;
  final Set<String> activeHomeItemToggles;
  final String? shopFeedbackText;
  final ValueChanged<String> onBuyItem;
  final ValueChanged<String> onPlaceHomeItem;
  final ValueChanged<String> onUseHomeItem;
  final VoidCallback? onClose;

  static bool _isShopTaggedItem(TownItem item) =>
      item.tags.contains('colmado') || item.tags.contains('shop');

  static List<TownItem> shoppableHomeItems(
    TownPack pack,
    TownSnapshot snapshot,
  ) {
    final owned = snapshot.ownedHomeItems.toSet();
    final seen = <String>{};
    final roomItems = <TownItem>[];
    for (final room in pack.rooms.values) {
      if (room.buildingId != snapshot.currentBuildingId) continue;
      for (final ta in room.touchAreas) {
        final itemId = ta.itemId;
        if (itemId == null || owned.contains(itemId) || seen.contains(itemId)) {
          continue;
        }
        final item = pack.items[itemId];
        if (item == null) continue;
        if (item.level.index <= snapshot.learnerLevel.index &&
            (_isShopTaggedItem(item) ||
                TownVisualFlags.isFunctionalHomeItem(item))) {
          seen.add(item.id);
          roomItems.add(item);
        }
      }
    }
    roomItems.sort((a, b) => a.id.compareTo(b.id));

    final remainingFunctional = <TownItem>[];
    for (final item in pack.items.values) {
      if (owned.contains(item.id) || seen.contains(item.id)) continue;
      if (TownVisualFlags.isFunctionalHomeItem(item)) {
        seen.add(item.id);
        remainingFunctional.add(item);
      }
    }
    return [...roomItems, ...remainingFunctional];
  }

  @override
  Widget build(BuildContext context) {
    if (!isHome) {
      final shopItems = shoppableHomeItems(pack, snapshot);
      return NocheCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    TownWording.shopItemsButton,
                    style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                  ),
                ),
                if (onClose != null)
                  Semantics(
                    button: true,
                    label: TownWording.closeLabel,
                    excludeSemantics: true,
                    onTap: onClose,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onClose,
                      child: const SizedBox(
                        width: 28,
                        height: 28,
                        child: Center(
                          child: NocheIcon(
                            NocheIcons.close,
                            size: 18,
                            color: NocheColors.label,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (shopFeedbackText != null && shopFeedbackText!.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 8),
                child: Text(
                  shopFeedbackText!,
                  key: TownRoomKeys.shopFeedbackKey,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
              ),
            if (shopItems.isEmpty)
              Text(
                TownWording.shopEmpty,
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              )
            else
              for (final item in shopItems)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.lemma,
                          textDirection: dir,
                          locale: locale,
                          style: NocheType.forScript(
                            NocheType.bodyLarge,
                            pack.language.script,
                          ).copyWith(color: NocheColors.text),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: NochePill.outline(
                            key: TownRoomKeys.buyItemKey(item.id),
                            label: TownWording.buyAction,
                            onPressed: () => onBuyItem(item.id),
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

    return NocheCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            TownWording.homeItemsButton,
            style: NocheType.rowTitle.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 8),
          if (snapshot.ownedHomeItems.isEmpty)
            Text(
              TownWording.homeItemsEmpty,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            )
          else
            for (final id in snapshot.ownedHomeItems)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        pack.items[id]?.lemma ??
                            TownWording.itemFallbackLabel(id),
                        textDirection: dir,
                        locale: locale,
                        style: NocheType.forScript(
                          NocheType.bodyLarge,
                          pack.language.script,
                        ).copyWith(color: NocheColors.text),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: snapshot.homeItemStates[id] == true
                            ? (activeHomeItemToggles.contains(id)
                                  ? NochePill.selected(
                                      key: TownRoomKeys.useHomeItemKey(id),
                                      label: TownWording.useAction,
                                      semanticLabel:
                                          TownWording.itemInteractionSemantic(
                                            pack.items[id]?.lemma ?? id,
                                          ),
                                      onPressed: () => onUseHomeItem(id),
                                    )
                                  : NochePill.outline(
                                      key: TownRoomKeys.useHomeItemKey(id),
                                      label: TownWording.useAction,
                                      semanticLabel:
                                          TownWording.itemInteractionSemantic(
                                            pack.items[id]?.lemma ?? id,
                                          ),
                                      onPressed: () => onUseHomeItem(id),
                                    ))
                            : NochePill.outline(
                                key: TownRoomKeys.placeItemKey(id),
                                label: TownWording.placeAction,
                                onPressed: () => onPlaceHomeItem(id),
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
}

Widget _fitPill({
  String script = 'Latn',
  AlignmentDirectional alignment = AlignmentDirectional.centerStart,
  required Widget child,
}) {
  Widget bounded = child;
  if (script == 'Arab') {
    bounded = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: bounded,
    );
  }
  return FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: bounded);
}
