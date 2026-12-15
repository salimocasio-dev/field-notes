import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/room/room_choice_dock.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Shared widget keys for [TownRoomScreen] and its chrome sub-widgets.
abstract final class TownRoomKeys {
  static const Key stageViewKey = ValueKey<String>('town_room_pixel_view');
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
  static const Key housePlanOverlayKey = ValueKey<String>(
    'town_house_floor_plan_overlay',
  );
  static Key housePlanTileKey(String roomId) =>
      ValueKey<String>('town_house_plan_tile_$roomId');
  static const Key shopFeedbackKey = ValueKey<String>(
    'town_room_shop_feedback',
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
  static const Key goalRingKey = ValueKey<String>('town_room_goal_ring');
  static const Key captionReplayKey = ValueKey<String>(
    'town_room_caption_replay',
  );
  static const Key captionChipKey = ValueKey<String>('town_room_caption_chip');
  static const Key handBadgeKey = ValueKey<String>('town_room_hand_badge');
  static const Key heldDrinkActionKey = ValueKey<String>(
    'town_room_held_drink_action',
  );
  static const Key choiceDockNodKey = ValueKey<String>('town_room_choice_nod');
  static const Key choiceDockDeclineKey = ValueKey<String>(
    'town_room_choice_decline',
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

  static Key touchAreaKey(String id) =>
      ValueKey<String>('town_room_touch_area_$id');

  static const Key scriptSpeechBubblesKey = ValueKey<String>(
    'town_room_script_speech_bubbles',
  );

  static Key scriptSpeechBubbleKey(String id) =>
      ValueKey<String>('town_room_script_speech_bubble_$id');

  static const Key bedtimeDimOverlayKey = ValueKey<String>(
    'town_room_bedtime_dim_overlay',
  );
}

/// Shared building-label helper preserved for [TownMapScreen] and stage semantics.
abstract final class TownRoomTopBar {
  static String buildingLabel(TownBuilding b, TownPack pack) =>
      TownRoomHudOverlay.buildingLabel(b, pack);
}

/// Compact floating bottom subtitle bar over the full-bleed room scene.
///
/// Hidden when idle so the pixel art stays unobstructed. Shows the caption
/// card (who speaks, the line in tappable words, a replay button) or, once the
/// card has folded, its replay chip; the hand badge and the quiet-mode dock
/// above it; and the docked mic, quiet-mode toggle, or quiet-reply controls
/// when active.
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
    this.freeTapLabel,
    this.dialogueText,
    this.speechFeedbackText,
    this.companionWarmReaction = false,
    this.companionWarmText,
    this.lockedInteractionHint,
    this.captionTargetWordIds = const <String>{},
    this.playGeneration = 0,
    this.clipDuration,
    this.selectedWordIndex,
    this.captionVisible = true,
    this.captionMounted = true,
    this.captionFadeDuration = NocheMotion.quick,
    this.captionMaxWidth,
    this.onReplay,
    this.onCaptionChipTap,
    this.aboveCaption,
    this.showClosetAction = false,
    this.closetActionOuterKey,
    this.fallbackListeningOptions = const [],
    this.scriptSpeechPrompt,
    this.onPickScriptBubble,
    this.hasChoiceDock = false,
    this.onPickChoice,
    this.reduceMotion = false,
    this.compactViewport = false,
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
  final RoomCaptionWordTap onTapWord;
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

  /// The pack words the line on screen is about.
  final Set<String> captionTargetWordIds;
  final int playGeneration;
  final Duration? clipDuration;

  /// The caption word whose meaning is open.
  final int? selectedWordIndex;

  /// Whether the card is open (else, when [captionMounted], its chip shows).
  final bool captionVisible;
  final bool captionMounted;
  final Duration captionFadeDuration;

  /// The widest the card gets; null for the full width.
  final double? captionMaxWidth;
  final VoidCallback? onReplay;
  final VoidCallback? onCaptionChipTap;

  /// Sits directly above the card or chip: the quiet dock and the hand badge.
  final Widget? aboveCaption;
  final bool showClosetAction;
  final Key? closetActionOuterKey;
  final List<TownPromptOption> fallbackListeningOptions;
  final RoomSpeechPromptView? scriptSpeechPrompt;
  final ValueChanged<String>? onPickScriptBubble;
  final bool hasChoiceDock;
  final ValueChanged<String>? onPickChoice;
  final bool reduceMotion;
  final bool compactViewport;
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
    RoomSpeechPromptView? scriptSpeechPrompt,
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
    bool hasAboveCaption = false,
    bool hasChoiceDock = false,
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
    final hasScriptPrompt = scriptSpeechPrompt != null;
    final isSpeakingTurn = isSpeakingTurnPrompt(prompt) || hasScriptPrompt;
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
    final showScriptBubbles =
        scriptSpeechPrompt != null &&
        (quietMode || scriptSpeechPrompt.showBubblesNow) &&
        scriptSpeechPrompt.bubbleChoices.isNotEmpty;
    final showMic =
        !quietMode &&
        (hasScriptPrompt ||
            (prompt != null &&
                (prompt.kind == TownPromptKind.speaking ||
                    prompt.kind == TownPromptKind.wrongItemConfirm)));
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
        hasChoiceDock ||
        showQuietToggle ||
        showQuietBubbles ||
        showScriptBubbles ||
        showFallbackDismiss ||
        hasAboveCaption;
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

    final hasScriptPrompt = scriptSpeechPrompt != null;
    final isSpeakingTurn = isSpeakingTurnPrompt(prompt) || hasScriptPrompt;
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

    final showScriptBubbles =
        scriptSpeechPrompt != null &&
        (quietMode || scriptSpeechPrompt!.showBubblesNow) &&
        scriptSpeechPrompt!.bubbleChoices.isNotEmpty;

    final showMic =
        !quietMode &&
        (hasScriptPrompt ||
            (prompt != null &&
                (prompt!.kind == TownPromptKind.speaking ||
                    prompt!.kind == TownPromptKind.wrongItemConfirm)));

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
    final showCard = showCaptionPlate && captionVisible;
    final showChip = showCaptionPlate && !captionVisible;
    final showDismissInCaption = prompt != null && showCard;
    final showFallbackDismiss = prompt != null && !showDismissInCaption;
    final hasActionPills =
        (showClosetAction && onOpenCloset != null) ||
        showWrongItemOptions ||
        showFallbackListening;

    if (!showCaptionPlate &&
        !hasActionPills &&
        !showMic &&
        !hasChoiceDock &&
        !showQuietToggle &&
        !showQuietBubbles &&
        !showScriptBubbles &&
        !showFallbackDismiss &&
        aboveCaption == null) {
      return const SizedBox.shrink();
    }

    final Key? barKey;
    final String? displayText;
    final bool named;
    if (hasBubble) {
      barKey = TownRoomKeys.dialogueBubbleKey;
      displayText = bubbleText;
      named = true;
    } else if (hasWarm) {
      barKey = TownRoomKeys.companionWarmBannerKey;
      displayText = companionWarmText;
      named = true;
    } else if (hasEcho) {
      barKey = TownRoomKeys.freeTapEchoKey;
      displayText = freeTapLabel;
      named = false;
    } else if (hasLocked) {
      barKey = TownRoomKeys.lockedInteractionHintKey;
      displayText = lockedInteractionHint;
      named = false;
    } else {
      barKey = null;
      displayText = null;
      named = false;
    }

    Widget buildQuietToggle() {
      final semantic = quietMode
          ? TownWording.quietModeOnSemantic
          : TownWording.quietModeOffSemantic;
      return TownHudIconButton(
        buttonKey: TownRoomKeys.quietToggleKey,
        icon: NocheIcons.headphones,
        semanticLabel: semantic,
        active: quietMode,
        toggled: quietMode,
        onPressed: onToggleQuietMode!,
      );
    }

    Widget buildFallbackDismiss() => TownHudIconButton(
      buttonKey: TownRoomKeys.walkAwayButtonKey,
      icon: NocheIcons.close,
      semanticLabel: TownWording.walkAwayButton,
      onPressed: onWalkAway,
    );

    final hasLowerRow =
        showQuietBubbles ||
        showScriptBubbles ||
        showCaptionPlate ||
        hasActionPills;

    Widget? caption;
    if (showCard && displayText != null) {
      caption = RoomCaptionCard(
        key: barKey,
        text: displayText,
        script: pack.language.script,
        dir: dir,
        locale: locale,
        lookup: TownWordLookup.forPack(pack),
        targetWordIds: captionTargetWordIds,
        playGeneration: playGeneration,
        clipDuration: clipDuration,
        onTapWord: onTapWord,
        onReplay: onReplay ?? () {},
        speakerName: named ? speakerName : null,
        selectedWordIndex: selectedWordIndex,
        onWalkAway: showDismissInCaption ? onWalkAway : null,
        maxWidth: captionMaxWidth,
        locked: hasLocked && !hasBubble && !hasWarm && !hasEcho,
        highlightSyllables: scriptSpeechPrompt?.highlightSyllables ?? false,
        reduceMotion: reduceMotion,
      );
    } else if (showChip) {
      caption = RoomCaptionChip(onTap: onCaptionChipTap ?? () {});
    }

    final compactMic =
        compactViewport ||
        showScriptBubbles ||
        showQuietBubbles ||
        scriptSpeechPrompt != null;

    Widget micWidget = NocheMic.custom(
      key: TownRoomKeys.micButtonKey,
      state: micState,
      micWords: pack.language.micWords,
      script: pack.language.script,
      textDirection: dir,
      locale: locale,
      a11yWords: pack.language.a11yWords,
      compactLabel: compactMic,
      labelGap: compactMic ? 4 : 10,
      onPressed: onMicPressed,
    );
    if (compactMic) {
      micWidget = Align(
        alignment: AlignmentDirectional.center,
        widthFactor: 0.75,
        heightFactor: 0.75,
        child: Transform.scale(scale: 0.75, child: micWidget),
      );
    }
    if (!reduceMotion &&
        scriptSpeechPrompt != null &&
        (scriptSpeechPrompt!.pulseMicLarger ||
            scriptSpeechPrompt!.isMicRevealTutorial)) {
      final pulseScale = compactMic
          ? (scriptSpeechPrompt!.pulseMicLarger ? 1.04 : 1.02)
          : (scriptSpeechPrompt!.pulseMicLarger ? 1.12 : 1.04);
      micWidget = AnimatedScale(
        scale: pulseScale,
        duration: NocheMotion.move,
        child: micWidget,
      );
    }
    if (showMic) {
      micWidget = Padding(
        padding: EdgeInsetsDirectional.symmetric(vertical: compactMic ? 2 : 6),
        child: micWidget,
      );
    }

    String scriptBubbleLabel(RoomSpeechBubbleOption opt) {
      if (opt.npcId != null) {
        final full = pack.npcs[opt.npcId!]?.name ?? '';
        final first = full.split(RegExp(r'\s+')).first;
        if (first.isNotEmpty) return first;
      }
      return pack.items[opt.itemId]?.lemma ?? opt.itemId;
    }

    final micBottomPad = compactMic ? 4.0 : 8.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showMic && hasChoiceDock)
          Padding(
            padding: EdgeInsetsDirectional.only(
              bottom: hasLowerRow ? micBottomPad : 0,
            ),
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  RoomChoiceDock.nodButton(onPickChoice: onPickChoice),
                  micWidget,
                  RoomChoiceDock.declineButton(onPickChoice: onPickChoice),
                  if (showQuietToggle) buildQuietToggle(),
                  if (showFallbackDismiss) buildFallbackDismiss(),
                ],
              ),
            ),
          )
        else if (!showMic && hasChoiceDock)
          Padding(
            padding: EdgeInsetsDirectional.only(
              bottom: hasLowerRow ? micBottomPad : 0,
            ),
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  RoomChoiceDock.nodButton(onPickChoice: onPickChoice),
                  RoomChoiceDock.declineButton(onPickChoice: onPickChoice),
                  if (showQuietToggle) buildQuietToggle(),
                  if (showFallbackDismiss) buildFallbackDismiss(),
                ],
              ),
            ),
          )
        else if (showMic)
          Padding(
            padding: EdgeInsetsDirectional.only(
              bottom: hasLowerRow ? micBottomPad : 0,
            ),
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  micWidget,
                  if (showQuietToggle) buildQuietToggle(),
                  if (showFallbackDismiss) buildFallbackDismiss(),
                ],
              ),
            ),
          )
        else if (showQuietToggle || showFallbackDismiss)
          Padding(
            padding: EdgeInsetsDirectional.only(
              bottom: hasLowerRow ? micBottomPad : 0,
            ),
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  if (showQuietToggle) buildQuietToggle(),
                  if (showFallbackDismiss) buildFallbackDismiss(),
                ],
              ),
            ),
          ),
        if (showQuietBubbles)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: micBottomPad),
            child: TownQuietReplyBubbles.controlled(
              key: TownRoomKeys.quietBubblesKey,
              choices: [
                for (final opt in prompt!.options)
                  TownQuietReplyChoice(
                    id: opt.id,
                    text: opt.label,
                    clipId: opt.clipId,
                  ),
              ],
              previewedId: previewedQuietOptionId,
              onPreview: onPreviewQuietOption,
              onConfirm: onConfirmQuietOption,
              textDirection: pack.language.uiTextDirection,
              script: pack.language.script,
              locale: locale,
            ),
          ),
        if (showScriptBubbles)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: micBottomPad),
            child: Center(
              child: Wrap(
                key: TownRoomKeys.scriptSpeechBubblesKey,
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final opt in scriptSpeechPrompt!.bubbleChoices)
                    _fitPill(
                      script: pack.language.script,
                      alignment: AlignmentDirectional.center,
                      child: NochePill.outline(
                        key: TownRoomKeys.scriptSpeechBubbleKey(opt.id),
                        label: scriptBubbleLabel(opt),
                        script: pack.language.script,
                        locale: locale,
                        onPressed: () => onPickScriptBubble?.call(opt.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ?aboveCaption,
        if (showMic ||
            hasChoiceDock ||
            showScriptBubbles ||
            showQuietBubbles ||
            showQuietToggle ||
            aboveCaption != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: compactViewport ? 86.0 : 88.0,
            ),
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              child: caption != null
                  ? _FadeIn(
                      key: ValueKey<bool>(showCard),
                      duration: captionFadeDuration,
                      child: caption,
                    )
                  : const SizedBox.shrink(),
            ),
          )
        else if (caption != null)
          _FadeIn(
            key: ValueKey<bool>(showCard),
            duration: captionFadeDuration,
            child: caption,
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

/// Fades [child] in when it first appears; with a zero [duration] it is there
/// at once.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.duration, required this.child});

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      builder: (context, value, child) => Opacity(opacity: value, child: child),
      child: child,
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
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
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
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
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
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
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
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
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

/// Calm fullscreen overlay shown while the kid sleeps through the night.
class TownRoomSleepOverlay extends StatelessWidget {
  const TownRoomSleepOverlay({super.key, required this.townDay});

  final int townDay;

  @override
  Widget build(BuildContext context) {
    return PositionedDirectional(
      start: 0,
      end: 0,
      top: 0,
      bottom: 0,
      child: Semantics(
        liveRegion: true,
        label: TownWording.sleepTransitionSemantic(townDay),
        child: ColoredBox(
          key: TownRoomKeys.sleepTransitionKey,
          color: NocheColors.scrim,
          child: Center(
            child: Container(
              margin: const EdgeInsetsDirectional.symmetric(horizontal: 16),
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: NocheColors.panel,
                borderRadius: BorderRadius.circular(NocheSize.tileRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const NocheIcon(
                    TownIcons.tired,
                    size: 24,
                    color: NocheColors.next,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    TownWording.dayLabel(townDay),
                    textAlign: TextAlign.center,
                    style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    TownWording.sleepingMessage,
                    textAlign: TextAlign.center,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
