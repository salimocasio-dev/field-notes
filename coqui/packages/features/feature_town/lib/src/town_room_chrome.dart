import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/town_entry_screen.dart';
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

/// Top navigation bar with building tabs, Quiet mode toggle, items drawer
/// toggle, and optional Mirror & closet button.
class TownRoomTopBar extends StatelessWidget {
  const TownRoomTopBar({
    super.key,
    required this.snapshot,
    required this.pack,
    required this.isHome,
    required this.locale,
    required this.quietMode,
    required this.itemsDrawerOpen,
    required this.onTravel,
    required this.onToggleQuietMode,
    required this.onToggleItemsDrawer,
    this.onOpenCloset,
    this.onOpenMap,
    this.onSleep,
    this.isBuildingUnlocked,
  });

  final TownSnapshot snapshot;
  final TownPack pack;
  final bool isHome;
  final Locale locale;
  final bool quietMode;
  final bool itemsDrawerOpen;
  final ValueChanged<String> onTravel;
  final VoidCallback onToggleQuietMode;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenCloset;
  final VoidCallback? onOpenMap;
  final VoidCallback? onSleep;
  final bool Function(TownBuilding)? isBuildingUnlocked;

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
    final unlockedBuildings = [
      for (final b in pack.layout.buildings)
        if (isBuildingUnlocked != null
            ? isBuildingUnlocked!(b)
            : (snapshot.unlockedBuildingIds.isEmpty
                  ? b.id == snapshot.currentBuildingId
                  : snapshot.unlockedBuildingIds.contains(b.id)))
          b,
    ];

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (onOpenMap != null)
            NochePill.outline(
              key: TownRoomKeys.mapButtonKey,
              label: TownWording.townMapButton,
              leading: const NocheIcon(
                NocheIcons.map,
                size: 16,
                color: NocheColors.text,
              ),
              onPressed: onOpenMap,
            ),
          Container(
            key: TownRoomKeys.timeBlockIndicatorKey,
            height: NocheSize.chipHeight,
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: NocheColors.chip,
              borderRadius: BorderRadius.circular(NocheSize.chipRadius),
              border: Border.all(color: NocheColors.line, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NocheIcon(NocheIcons.clock, size: 14, color: NocheColors.text),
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
          for (final b in unlockedBuildings)
            b.id == snapshot.currentBuildingId
                ? NochePill.selected(
                    key: TownRoomKeys.buildingTabKey(b.id),
                    label: buildingLabel(b, pack),
                    script: pack.language.script,
                    locale: locale,
                    onPressed: () => onTravel(b.id),
                  )
                : NochePill.outline(
                    key: TownRoomKeys.buildingTabKey(b.id),
                    label: buildingLabel(b, pack),
                    script: pack.language.script,
                    locale: locale,
                    onPressed: () => onTravel(b.id),
                  ),
          Semantics(
            toggled: quietMode,
            label: quietMode
                ? TownWording.quietModeOnSemantic
                : TownWording.quietModeOffSemantic,
            child: quietMode
                ? NochePill.selected(
                    key: TownRoomKeys.quietToggleKey,
                    label: TownWording.quietModeLabel,
                    leading: NocheIcon(
                      NocheIcons.headphones,
                      size: 16,
                      color: NocheColors.ground,
                    ),
                    onPressed: onToggleQuietMode,
                  )
                : NochePill.outline(
                    key: TownRoomKeys.quietToggleKey,
                    label: TownWording.quietModeLabel,
                    leading: NocheIcon(
                      NocheIcons.headphones,
                      size: 16,
                      color: NocheColors.text,
                    ),
                    onPressed: onToggleQuietMode,
                  ),
          ),
          itemsDrawerOpen
              ? NochePill.selected(
                  key: TownRoomKeys.itemsDrawerToggleKey,
                  label: isHome
                      ? TownWording.homeItemsButton
                      : TownWording.shopItemsButton,
                  onPressed: onToggleItemsDrawer,
                )
              : NochePill.outline(
                  key: TownRoomKeys.itemsDrawerToggleKey,
                  label: isHome
                      ? TownWording.homeItemsButton
                      : TownWording.shopItemsButton,
                  onPressed: onToggleItemsDrawer,
                ),
          if (isHome && onOpenCloset != null)
            NochePill.outline(
              key: TownEntryScreen.closetButtonKey,
              label: TownWording.closetButton,
              leading: const NocheIcon(
                TownIcons.body,
                size: 16,
                color: NocheColors.text,
              ),
              onPressed: onOpenCloset,
            ),
          if (isHome && onSleep != null)
            NochePill.outline(
              key: TownRoomKeys.sleepButtonKey,
              label: TownWording.sleepButton,
              leading: const NocheIcon(
                TownIcons.tired,
                size: 16,
                color: NocheColors.text,
              ),
              onPressed: onSleep,
            ),
        ],
      ),
    );
  }
}

/// Room interaction panel: NPC pills, free-tap word echo, NPC speech bubble,
/// prompt controls (repeat, walk away, listening/wrong-item pills, mic, Quiet
/// bubbles), and optional Home/Shop items drawer.
class TownRoomInteractionPanel extends StatelessWidget {
  const TownRoomInteractionPanel({
    super.key,
    required this.snapshot,
    required this.pack,
    required this.isHome,
    required this.dir,
    required this.locale,
    required this.freeTapLabel,
    required this.dialogueText,
    required this.speechFeedbackText,
    required this.quietMode,
    required this.micState,
    required this.previewedQuietOptionId,
    required this.itemsDrawerOpen,
    required this.activeHomeItemToggles,
    required this.onTapNpc,
    required this.onRepeat,
    required this.onWalkAway,
    required this.onListeningPick,
    required this.onMicPressed,
    required this.onPreviewQuietOption,
    required this.onConfirmQuietOption,
    required this.onBuyItem,
    required this.onPlaceHomeItem,
    required this.onUseHomeItem,
    this.activeArrivalPlan,
    this.effectivePrompt,
    this.roomNpcs,
    this.isA1KidMode = false,
    this.hasDueReview = false,
    this.hasRecheckDue = false,
    this.hasExtraIntro = false,
    this.isA1GraduationReady = false,
    this.companionWarmReaction = false,
    this.companionWarmText,
    this.lockedInteractionHint,
    this.shopFeedbackText,
    this.onStartDueReview,
    this.onStartExtraIntro,
    this.onRequestGrowUp,
  });

  final TownSnapshot snapshot;
  final TownPack pack;
  final bool isHome;
  final TextDirection dir;
  final Locale locale;
  final String? freeTapLabel;
  final String? dialogueText;
  final String? speechFeedbackText;
  final bool quietMode;
  final NocheMicState micState;
  final String? previewedQuietOptionId;
  final bool itemsDrawerOpen;
  final Set<String> activeHomeItemToggles;
  final ValueChanged<String> onTapNpc;
  final VoidCallback onRepeat;
  final VoidCallback onWalkAway;
  final ValueChanged<String> onListeningPick;
  final VoidCallback? onMicPressed;
  final ValueChanged<TownQuietReplyChoice> onPreviewQuietOption;
  final ValueChanged<TownQuietReplyChoice> onConfirmQuietOption;
  final ValueChanged<String> onBuyItem;
  final ValueChanged<String> onPlaceHomeItem;
  final ValueChanged<String> onUseHomeItem;
  final TownPlan? activeArrivalPlan;
  final TownActivePrompt? effectivePrompt;
  final List<TownNpc>? roomNpcs;
  final bool isA1KidMode;
  final bool hasDueReview;
  final bool hasRecheckDue;
  final bool hasExtraIntro;
  final bool isA1GraduationReady;
  final bool companionWarmReaction;
  final String? companionWarmText;
  final String? lockedInteractionHint;
  final String? shopFeedbackText;
  final VoidCallback? onStartDueReview;
  final VoidCallback? onStartExtraIntro;
  final VoidCallback? onRequestGrowUp;

  @override
  Widget build(BuildContext context) {
    final prompt = effectivePrompt ?? snapshot.activePrompt;
    final npcs =
        roomNpcs ??
        (pack.npcs.values
            .where((n) => n.homeBuildingId == snapshot.currentBuildingId)
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id)));

    final bubbleText = speechFeedbackText ?? prompt?.text ?? dialogueText;
    final showQuietBubbles =
        quietMode &&
        snapshot.learnerLevel.index >= CefrLevel.a2.index &&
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

    final showA1Actions =
        isA1KidMode &&
        prompt == null &&
        (((hasDueReview || hasRecheckDue) && onStartDueReview != null) ||
            (hasExtraIntro && onStartExtraIntro != null) ||
            (isA1GraduationReady && onRequestGrowUp != null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (activeArrivalPlan != null) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: TownRoomKeys.planEncounterBannerKey,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: NocheColors.chip,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.next, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NocheIcon(
                    NocheIcons.clock,
                    size: 14,
                    color: NocheColors.next,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    TownWording.planEncounterLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: NocheType.labelStrong.copyWith(
                      color: NocheColors.next,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (npcs.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final npc in npcs)
                NochePill.outline(
                  key: TownRoomKeys.npcKey(npc.id),
                  label: npc.name,
                  semanticLabel: TownWording.tapNpcSemantic(npc.name),
                  script: pack.language.script,
                  locale: locale,
                  onPressed: () => onTapNpc(npc.id),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (showA1Actions) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if ((hasDueReview || hasRecheckDue) && onStartDueReview != null)
                NochePill.outline(
                  key: TownRoomKeys.a1DueReviewButtonKey,
                  label: TownWording.a1DueReviewButton,
                  semanticLabel: TownWording.a1DueReviewSemantic(),
                  onPressed: onStartDueReview,
                ),
              if (hasExtraIntro && onStartExtraIntro != null)
                NochePill.outline(
                  key: TownRoomKeys.a1ExtraIntroButtonKey,
                  label: TownWording.a1ExtraIntroButton,
                  semanticLabel: TownWording.a1ExtraIntroSemantic(),
                  onPressed: onStartExtraIntro,
                ),
              if (isA1GraduationReady && onRequestGrowUp != null)
                NochePill.selected(
                  key: TownRoomKeys.a1GrowUpButtonKey,
                  label: TownWording.a1GrowUpButton,
                  semanticLabel: TownWording.a1GrowUpSemantic(),
                  onPressed: onRequestGrowUp,
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (lockedInteractionHint != null &&
            lockedInteractionHint!.isNotEmpty) ...[
          Container(
            key: TownRoomKeys.lockedInteractionHintKey,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: NocheColors.panel,
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              border: Border.all(color: NocheColors.line, width: 1),
            ),
            child: Row(
              children: [
                NocheIcon(NocheIcons.lock, size: 16, color: NocheColors.label),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    lockedInteractionHint!,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (companionWarmReaction &&
            companionWarmText != null &&
            companionWarmText!.isNotEmpty) ...[
          Container(
            key: TownRoomKeys.companionWarmBannerKey,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: NocheColors.otherSoft,
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              border: Border.all(color: NocheColors.other, width: 1),
            ),
            child: Text(
              companionWarmText!,
              textDirection: dir,
              locale: locale,
              style: NocheType.forScript(
                NocheType.bodyLarge,
                pack.language.script,
              ).copyWith(color: NocheColors.text),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (freeTapLabel != null && freeTapLabel!.isNotEmpty) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: TownRoomKeys.freeTapEchoKey,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: NocheColors.chip,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              child: Text(
                freeTapLabel!,
                textDirection: dir,
                locale: locale,
                style: NocheType.forScript(
                  NocheType.rowTitle,
                  pack.language.script,
                ).copyWith(color: NocheColors.text),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (bubbleText != null && bubbleText.isNotEmpty) ...[
          LessonSpeechBubble(
            key: TownRoomKeys.dialogueBubbleKey,
            text: bubbleText,
            textDirection: dir,
            script: pack.language.script,
            locale: locale,
            tailSide: BubbleTailSide.none,
            dark: true,
          ),
          const SizedBox(height: 10),
        ],

        if (prompt != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              NochePill.outline(
                key: TownRoomKeys.repeatButtonKey,
                label: TownWording.repeatButton,
                leading: NocheIcon(
                  NocheIcons.speaker,
                  size: 16,
                  color: NocheColors.text,
                ),
                onPressed: onRepeat,
              ),
              NochePill.outline(
                key: TownRoomKeys.walkAwayButtonKey,
                label: TownWording.walkAwayButton,
                onPressed: onWalkAway,
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (prompt != null &&
            prompt.kind == TownPromptKind.listening &&
            prompt.options.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in prompt.options)
                NochePill.outline(
                  key: TownRoomKeys.listeningOptionKey(opt.itemId ?? opt.id),
                  label: opt.label,
                  script: pack.language.script,
                  locale: locale,
                  onPressed: () => onListeningPick(opt.itemId ?? opt.id),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (prompt != null &&
            prompt.kind == TownPromptKind.wrongItemConfirm &&
            prompt.options.isNotEmpty) ...[
          // Engine contract (TownWorldEngine._handleSubmitListeningPick):
          // Explicitly handles TownPromptKind.wrongItemConfirm: 'retry'
          // returns to speaking; 'confirm_wrong' / pendingWrongItemId records
          // (Skill.mouth, ok: false) and never awards speaking credit.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in prompt.options)
                NochePill.outline(
                  key: TownRoomKeys.wrongItemOptionKey(opt.id),
                  label: opt.label,
                  script: pack.language.script,
                  locale: locale,
                  onPressed: () => onListeningPick(opt.id),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (showMic) ...[
          Center(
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
          const SizedBox(height: 10),
        ],

        if (showQuietBubbles) ...[
          // Engine contract (TownWorldEngine._handleSubmitQuietBubble):
          // - First SubmitQuietBubble(choice.id) from onPreview arms
          //   _armedQuietBubbleOptionId while keeping _activePrompt open and
          //   returns a TownQuietReplyEvent for audio preview.
          // - Tapping a different bubble re-arms _armedQuietBubbleOptionId to
          //   the new choice without confirming or clearing _activePrompt.
          // - Second SubmitQuietBubble(choice.id) with the same optionId from
          //   onConfirm confirms the reply and calls
          //   _clearPromptState(emitSnapshot: true), advancing dialogue with
          //   zero ProgressStore.answer mastery credit.
          TownQuietReplyBubbles.controlled(
            key: TownRoomKeys.quietBubblesKey,
            choices: [
              for (final opt in prompt.options)
                TownQuietReplyChoice.fromPromptOption(opt),
            ],
            previewedId: previewedQuietOptionId,
            onPreview: onPreviewQuietOption,
            onConfirm: onConfirmQuietOption,
            languageDirection: pack.language.direction,
            script: pack.language.script,
            locale: locale,
          ),
          const SizedBox(height: 10),
        ],

        if (itemsDrawerOpen)
          TownRoomItemsDrawer(
            snapshot: snapshot,
            pack: pack,
            isHome: isHome,
            dir: dir,
            locale: locale,
            activeHomeItemToggles: activeHomeItemToggles,
            shopFeedbackText: shopFeedbackText,
            onBuyItem: onBuyItem,
            onPlaceHomeItem: onPlaceHomeItem,
            onUseHomeItem: onUseHomeItem,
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
            Text(
              TownWording.shopItemsButton,
              style: NocheType.rowTitle.copyWith(color: NocheColors.text),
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
                      NochePill.outline(
                        key: TownRoomKeys.buyItemKey(item.id),
                        label: TownWording.buyAction,
                        onPressed: () => onBuyItem(item.id),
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
                    if (snapshot.homeItemStates[id] == true)
                      activeHomeItemToggles.contains(id)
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
                            )
                    else
                      NochePill.outline(
                        key: TownRoomKeys.placeItemKey(id),
                        label: TownWording.placeAction,
                        onPressed: () => onPlaceHomeItem(id),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
