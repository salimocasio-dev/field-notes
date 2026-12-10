import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/room/room_hand_badge.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:material_ui/material_ui.dart';

/// The shop and home items drawer, at the bottom of the screen.
class RoomItemsDrawerLayer extends StatelessWidget {
  const RoomItemsDrawerLayer({
    super.key,
    required this.bottom,
    required this.maxHeight,
    required this.snapshot,
    required this.pack,
    required this.isHome,
    required this.dir,
    required this.locale,
    required this.activeHomeItemToggles,
    required this.shopFeedbackText,
    required this.onBuyItem,
    required this.onPlaceHomeItem,
    required this.onUseHomeItem,
    required this.onClose,
  });

  final double bottom;
  final double maxHeight;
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
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    start: 12,
    end: 12,
    bottom: bottom,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        child: TownRoomItemsDrawer(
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
          onClose: onClose,
        ),
      ),
    ),
  );
}

/// What is being said in the room.
@immutable
class RoomSubtitleLines {
  const RoomSubtitleLines({
    required this.prompt,
    required this.speakerName,
    required this.freeTapLabel,
    required this.dialogueText,
    required this.speechFeedbackText,
    required this.companionWarmReaction,
    required this.companionWarmText,
    required this.lockedInteractionHint,
    required this.captionTargetWordIds,
    required this.selectedWordIndex,
    required this.fallbackListeningOptions,
  });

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

  /// The caption word whose meaning is open.
  final int? selectedWordIndex;
  final List<TownPromptOption> fallbackListeningOptions;
}

/// How the subtitle bar and its controls stand.
@immutable
class RoomSubtitleStatus {
  const RoomSubtitleStatus({
    required this.learnerLevel,
    required this.quietMode,
    required this.micState,
    required this.previewedQuietOptionId,
    required this.captionVisible,
    required this.captionMounted,
    required this.captionFadeDuration,
    required this.showClosetAction,
    required this.closetActionOuterKey,
    this.scriptSpeechPrompt,
    this.reduceMotion = false,
    this.compactViewport = false,
  });

  final CefrLevel learnerLevel;
  final bool quietMode;
  final NocheMicState micState;
  final String? previewedQuietOptionId;
  final bool captionVisible;
  final bool captionMounted;
  final Duration captionFadeDuration;
  final bool showClosetAction;
  final Key closetActionOuterKey;
  final RoomSpeechPromptView? scriptSpeechPrompt;
  final bool reduceMotion;
  final bool compactViewport;
}

/// What the bottom of the screen can be asked to do.
@immutable
class RoomSubtitleActions {
  const RoomSubtitleActions({
    required this.onReplay,
    required this.onCaptionChipTap,
    required this.onTapWord,
    required this.onWalkAway,
    required this.onListeningPick,
    required this.onMicPressed,
    required this.onToggleQuietMode,
    required this.onPreviewQuietOption,
    required this.onConfirmQuietOption,
    required this.onOpenCloset,
    this.onPickScriptBubble,
  });

  /// Says the last line again.
  final VoidCallback onReplay;

  /// The chip was tapped: says the line again and opens the card.
  final VoidCallback onCaptionChipTap;
  final RoomCaptionWordTap onTapWord;
  final VoidCallback onWalkAway;
  final ValueChanged<String> onListeningPick;

  /// Null while the mic cannot be pressed.
  final VoidCallback? onMicPressed;
  final VoidCallback onToggleQuietMode;
  final ValueChanged<TownQuietReplyChoice> onPreviewQuietOption;
  final ValueChanged<TownQuietReplyChoice> onConfirmQuietOption;
  final VoidCallback? onOpenCloset;
  final ValueChanged<String>? onPickScriptBubble;
}

/// The bottom of the room screen: the subtitle bar.
class RoomSubtitleLayer extends StatelessWidget {
  const RoomSubtitleLayer({
    super.key,
    required this.bottom,
    required this.pack,
    required this.dir,
    required this.locale,
    this.captionMaxWidth,
    this.handBadge,
    required this.status,
    required this.lines,
    required this.actions,
  });

  final double bottom;
  final TownPack pack;
  final TextDirection dir;
  final Locale locale;

  /// The widest the caption card gets, centred; null for the full width.
  final double? captionMaxWidth;

  /// What the kid holds, above the caption at the end; null for nothing.
  final Widget? handBadge;
  final RoomSubtitleStatus status;
  final RoomSubtitleLines lines;
  final RoomSubtitleActions actions;

  /// Whether the quiet-mode dock shows: quiet mode is on and the toggle beside
  /// the mic (a speaking turn) is not the one on screen.
  static bool showsQuietDock({
    required bool quietMode,
    required TownActivePrompt? prompt,
    RoomSpeechPromptView? scriptSpeechPrompt,
  }) =>
      quietMode &&
      scriptSpeechPrompt == null &&
      !TownSubtitleBar.isSpeakingTurnPrompt(prompt);

  @override
  Widget build(BuildContext context) {
    final dock = showsQuietDock(
      quietMode: status.quietMode,
      prompt: lines.prompt,
      scriptSpeechPrompt: status.scriptSpeechPrompt,
    );
    return PositionedDirectional(
      start: 12,
      end: 12,
      bottom: bottom,
      child: TownSubtitleBar(
        pack: pack,
        dir: dir,
        locale: locale,
        learnerLevel: status.learnerLevel,
        quietMode: status.quietMode,
        micState: status.micState,
        previewedQuietOptionId: status.previewedQuietOptionId,
        prompt: lines.prompt,
        speakerName: lines.speakerName,
        freeTapLabel: lines.freeTapLabel,
        dialogueText: lines.dialogueText,
        speechFeedbackText: lines.speechFeedbackText,
        companionWarmReaction: lines.companionWarmReaction,
        companionWarmText: lines.companionWarmText,
        lockedInteractionHint: lines.lockedInteractionHint,
        captionTargetWordIds: lines.captionTargetWordIds,
        selectedWordIndex: lines.selectedWordIndex,
        captionVisible: status.captionVisible,
        captionMounted: status.captionMounted,
        captionFadeDuration: status.captionFadeDuration,
        captionMaxWidth: captionMaxWidth,
        onReplay: actions.onReplay,
        onCaptionChipTap: actions.onCaptionChipTap,
        aboveCaption: dock || handBadge != null
            ? RoomCaptionAccessories(
                quietDock: dock
                    ? RoomQuietDock(onToggle: actions.onToggleQuietMode)
                    : null,
                handBadge: handBadge,
              )
            : null,
        showClosetAction: status.showClosetAction,
        closetActionOuterKey: status.closetActionOuterKey,
        fallbackListeningOptions: lines.fallbackListeningOptions,
        scriptSpeechPrompt: status.scriptSpeechPrompt,
        onPickScriptBubble: actions.onPickScriptBubble,
        reduceMotion: status.reduceMotion,
        compactViewport: status.compactViewport,
        onTapWord: actions.onTapWord,
        onWalkAway: actions.onWalkAway,
        onListeningPick: actions.onListeningPick,
        onMicPressed: actions.onMicPressed,
        onToggleQuietMode: actions.onToggleQuietMode,
        onPreviewQuietOption: actions.onPreviewQuietOption,
        onConfirmQuietOption: actions.onConfirmQuietOption,
        onOpenCloset: actions.onOpenCloset,
      ),
    );
  }
}

/// Calm non-blocking dim overlay rendered when the bedtime quest ends.
class RoomBedtimeDimOverlay extends StatelessWidget {
  const RoomBedtimeDimOverlay({super.key});

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: IgnorePointer(
      child: ColoredBox(
        key: TownRoomKeys.bedtimeDimOverlayKey,
        color: NocheColors.ground.withValues(alpha: 0.45),
      ),
    ),
  );
}
