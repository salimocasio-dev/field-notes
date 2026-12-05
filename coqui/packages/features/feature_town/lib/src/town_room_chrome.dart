import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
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
    required this.quietMode,
    required this.itemsDrawerOpen,
    required this.onToggleQuietMode,
    required this.onToggleItemsDrawer,
    this.onOpenMap,
    this.onSleep,
  });

  final TownSnapshot snapshot;
  final bool isHome;
  final bool quietMode;
  final bool itemsDrawerOpen;
  final VoidCallback onToggleQuietMode;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenMap;
  final VoidCallback? onSleep;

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
    final chipBg = NocheColors.panel.withValues(alpha: 0.88);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onOpenMap != null) ...[
                    Semantics(
                      button: true,
                      label: TownWording.townMapButton,
                      excludeSemantics: true,
                      onTap: onOpenMap,
                      child: GestureDetector(
                        key: TownRoomKeys.mapButtonKey,
                        behavior: HitTestBehavior.opaque,
                        onTap: onOpenMap,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 40),
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: chipBg,
                            borderRadius: BorderRadius.circular(
                              NocheSize.chipRadius,
                            ),
                            border: Border.all(
                              color: NocheColors.line,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const NocheIcon(
                                NocheIcons.map,
                                size: 16,
                                color: NocheColors.text,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                TownWording.townMapButton,
                                maxLines: 1,
                                softWrap: false,
                                style: NocheType.labelStrong.copyWith(
                                  color: NocheColors.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Container(
                    key: TownRoomKeys.timeBlockIndicatorKey,
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                      border: Border.all(color: NocheColors.line, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NocheIcon(
                          NocheIcons.clock,
                          size: 14,
                          color: NocheColors.text,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          TownWording.timeBlockLabel(snapshot.timeBlock),
                          maxLines: 1,
                          softWrap: false,
                          style: NocheType.labelStrong.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isHome || snapshot.ownedHomeItems.isNotEmpty) ...[
              _HudIconButton(
                buttonKey: TownRoomKeys.itemsDrawerToggleKey,
                icon: TownIcons.gear,
                semanticLabel: isHome
                    ? TownWording.homeItemsButton
                    : TownWording.shopItemsButton,
                active: itemsDrawerOpen,
                onPressed: onToggleItemsDrawer,
              ),
              const SizedBox(width: 8),
            ],
            if (isHome && onSleep != null) ...[
              _HudIconButton(
                buttonKey: TownRoomKeys.sleepButtonKey,
                icon: TownIcons.tired,
                semanticLabel: TownWording.sleepButton,
                onPressed: onSleep!,
              ),
              const SizedBox(width: 8),
            ],
            Semantics(
              toggled: quietMode,
              label: quietMode
                  ? TownWording.quietModeOnSemantic
                  : TownWording.quietModeOffSemantic,
              child: _HudIconButton(
                buttonKey: TownRoomKeys.quietToggleKey,
                icon: NocheIcons.headphones,
                semanticLabel: quietMode
                    ? TownWording.quietModeOnSemantic
                    : TownWording.quietModeOffSemantic,
                active: quietMode,
                onPressed: onToggleQuietMode,
              ),
            ),
          ],
        ),
      ],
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
  });

  final Key buttonKey;
  final NocheIconData icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? NocheColors.chip.withValues(alpha: 0.94)
        : NocheColors.panel.withValues(alpha: 0.88);
    final borderColor = active ? NocheColors.next : NocheColors.line;
    final iconColor = active ? NocheColors.next : NocheColors.text;
    return Semantics(
      button: true,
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

/// Compact floating bottom subtitle bar over the full-bleed room scene.
///
/// Hidden when idle so the pixel art stays unobstructed. Shows at most 1-2
/// lines of speech/echo/hint, optional speaker label, tap-any-word concise
/// meaning gloss on demand, inline replay/dismiss icons, and docked mic or
/// quiet-reply controls when active.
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
    required this.onRepeat,
    required this.onWalkAway,
    required this.onListeningPick,
    required this.onPreviewQuietOption,
    required this.onConfirmQuietOption,
    this.prompt,
    this.speakerName,
    this.freeTapLabel,
    this.dialogueText,
    this.speechFeedbackText,
    this.companionWarmReaction = false,
    this.companionWarmText,
    this.lockedInteractionHint,
    this.selectedWordMeaning,
    this.canReplay = false,
    this.showClosetAction = false,
    this.closetActionOuterKey,
    this.fallbackListeningOptions = const [],
    this.onMicPressed,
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
  final VoidCallback onRepeat;
  final VoidCallback onWalkAway;
  final ValueChanged<String> onListeningPick;
  final ValueChanged<TownQuietReplyChoice> onPreviewQuietOption;
  final ValueChanged<TownQuietReplyChoice> onConfirmQuietOption;
  final TownActivePrompt? prompt;
  final String? speakerName;
  final String? freeTapLabel;
  final String? dialogueText;
  final String? speechFeedbackText;
  final bool companionWarmReaction;
  final String? companionWarmText;
  final String? lockedInteractionHint;
  final String? selectedWordMeaning;
  final bool canReplay;
  final bool showClosetAction;
  final Key? closetActionOuterKey;
  final List<TownPromptOption> fallbackListeningOptions;
  final VoidCallback? onMicPressed;
  final VoidCallback? onOpenCloset;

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
    final hasBarContent =
        hasBubble ||
        hasWarm ||
        hasEcho ||
        hasLocked ||
        (showClosetAction && onOpenCloset != null) ||
        showWrongItemOptions ||
        showFallbackListening;
    return hasBarContent || showMic || showQuietBubbles;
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

    final hasBarContent =
        hasBubble ||
        hasWarm ||
        hasEcho ||
        hasLocked ||
        (showClosetAction && onOpenCloset != null) ||
        showWrongItemOptions ||
        showFallbackListening;

    if (!hasBarContent && !showMic && !showQuietBubbles) {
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
        (hasBubble || hasWarm) &&
        speakerName != null &&
        speakerName!.isNotEmpty;
    final showReplayIcon = canReplay || prompt != null;
    final showDismissIcon = prompt != null;

    final barBg = NocheColors.panel.withValues(alpha: 0.92);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showMic)
          Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 8),
            child: Center(
              child: NocheMic.custom(
                key: TownRoomKeys.micButtonKey,
                state: micState,
                micWords: pack.language.micWords,
                script: pack.language.script,
                textDirection: dir,
                locale: locale,
                a11yWords: pack.language.a11yWords,
                onPressed: onMicPressed,
              ),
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
        if (hasBarContent)
          Container(
            key: barKey,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: barBg,
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              border: Border.all(color: NocheColors.line, width: 1),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasLocked && !hasBubble && !hasWarm && !hasEcho) ...[
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          top: 2,
                          end: 8,
                        ),
                        child: NocheIcon(
                          NocheIcons.lock,
                          size: 16,
                          color: NocheColors.label,
                        ),
                      ),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showSpeaker)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                bottom: 2,
                              ),
                              child: Text(
                                speakerName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NocheType.labelStrong.copyWith(
                                  color: NocheColors.next,
                                ),
                              ),
                            ),
                          if (displayText != null && displayText.isNotEmpty)
                            if (hasLocked && !hasBubble && !hasWarm && !hasEcho)
                              Text(
                                displayText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: NocheType.bodySmall.copyWith(
                                  color: NocheColors.text,
                                ),
                              )
                            else
                              Builder(
                                builder: (context) {
                                  final words = displayText!
                                      .split(RegExp(r'\s+'))
                                      .where((w) => w.isNotEmpty)
                                      .toList();
                                  return Wrap(
                                    textDirection: dir,
                                    spacing: 4,
                                    runSpacing: 2,
                                    children: [
                                      for (var i = 0; i < words.length; i++)
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => onTapWord(
                                            words[i],
                                            fullSubtitle: displayText,
                                            wordIndex: i,
                                          ),
                                          child: Text(
                                            words[i],
                                            textDirection: dir,
                                            locale: locale,
                                            style: NocheType.forScript(
                                              NocheType.bodyLarge,
                                              pack.language.script,
                                            ).copyWith(color: NocheColors.text),
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                        ],
                      ),
                    ),
                    if (showReplayIcon) ...[
                      const SizedBox(width: 6),
                      Semantics(
                        button: true,
                        label: TownWording.repeatButton,
                        excludeSemantics: true,
                        onTap: onRepeat,
                        child: GestureDetector(
                          key: TownRoomKeys.repeatButtonKey,
                          behavior: HitTestBehavior.opaque,
                          onTap: onRepeat,
                          child: const SizedBox(
                            width: 28,
                            height: 28,
                            child: Center(
                              child: NocheIcon(
                                NocheIcons.speaker,
                                size: 18,
                                color: NocheColors.text,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (showDismissIcon) ...[
                      const SizedBox(width: 4),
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
                  ],
                ),
                if (showClosetAction && onOpenCloset != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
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
                    ),
                  ),
                if (showWrongItemOptions)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in prompt!.options)
                          _fitPill(
                            script: pack.language.script,
                            child: NochePill.outline(
                              key: TownRoomKeys.wrongItemOptionKey(opt.id),
                              label: opt.label,
                              script: pack.language.script,
                              locale: locale,
                              onPressed: () => onListeningPick(opt.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (showFallbackListening)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in fallbackListeningOptions)
                          _fitPill(
                            script: pack.language.script,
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
              ],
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

/// Compact 1-tap doorway pill shown above the bottom tab bar for exiting a
/// room or opening the Town map.
class TownReturnDoorwayPill extends StatelessWidget {
  const TownReturnDoorwayPill({
    super.key,
    this.buttonKey,
    required this.label,
    required this.isMapExit,
    required this.dir,
    required this.locale,
    required this.script,
    required this.onPressed,
    this.highlighted = false,
  });

  final Key? buttonKey;
  final String label;
  final bool isMapExit;
  final TextDirection dir;
  final Locale locale;
  final String script;
  final VoidCallback onPressed;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final borderColor = highlighted ? NocheColors.next : NocheColors.line;
    final fgColor = highlighted ? NocheColors.next : NocheColors.text;
    return Semantics(
      button: true,
      label: TownWording.returnDoorwaySemantic(label),
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        key: buttonKey,
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: 12,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: NocheColors.panel.withValues(alpha: 0.90),
            borderRadius: BorderRadius.circular(NocheSize.chipRadius),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NocheIcon(
                isMapExit ? NocheIcons.chevronDown : NocheIcons.back,
                size: 15,
                color: fgColor,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  textDirection: dir,
                  locale: locale,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.forScript(
                    NocheType.labelStrong,
                    script,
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
