import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_overlays.dart';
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
    required this.showInlineSpeaker,
    required this.freeTapLabel,
    required this.dialogueText,
    required this.speechFeedbackText,
    required this.companionWarmReaction,
    required this.companionWarmText,
    required this.lockedInteractionHint,
    required this.selectedWordMeaning,
    required this.fallbackListeningOptions,
  });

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
}

/// What the bottom of the screen can be asked to do.
@immutable
class RoomSubtitleActions {
  const RoomSubtitleActions({
    required this.onDrinkHeld,
    required this.onPutDownHeld,
    required this.onCaptionFadeEnd,
    required this.onTapWord,
    required this.onWalkAway,
    required this.onListeningPick,
    required this.onMicPressed,
    required this.onToggleQuietMode,
    required this.onPreviewQuietOption,
    required this.onConfirmQuietOption,
    required this.onOpenCloset,
  });

  final VoidCallback onDrinkHeld;
  final VoidCallback onPutDownHeld;
  final VoidCallback onCaptionFadeEnd;
  final void Function(String word, {String? fullSubtitle, int? wordIndex})
  onTapWord;
  final VoidCallback onWalkAway;
  final ValueChanged<String> onListeningPick;

  /// Null while the mic cannot be pressed.
  final VoidCallback? onMicPressed;
  final VoidCallback onToggleQuietMode;
  final ValueChanged<TownQuietReplyChoice> onPreviewQuietOption;
  final ValueChanged<TownQuietReplyChoice> onConfirmQuietOption;
  final VoidCallback? onOpenCloset;
}

/// The bottom of the room screen: the held item's buttons over the subtitle bar.
class RoomSubtitleLayer extends StatelessWidget {
  const RoomSubtitleLayer({
    super.key,
    required this.bottom,
    required this.pack,
    required this.dir,
    required this.locale,
    required this.held,
    required this.status,
    required this.lines,
    required this.actions,
  });

  final double bottom;
  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final HeldItemView? held;
  final RoomSubtitleStatus status;
  final RoomSubtitleLines lines;
  final RoomSubtitleActions actions;

  @override
  Widget build(BuildContext context) {
    final held = this.held;
    return PositionedDirectional(
      start: 12,
      end: 12,
      bottom: bottom,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (held != null) ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TownHeldActionPills(
                pack: pack,
                canDrink: held.canDrink,
                onDrink: actions.onDrinkHeld,
                onPutDown: actions.onPutDownHeld,
              ),
            ),
            const SizedBox(height: 8),
          ],
          TownSubtitleBar(
            pack: pack,
            dir: dir,
            locale: locale,
            learnerLevel: status.learnerLevel,
            quietMode: status.quietMode,
            micState: status.micState,
            previewedQuietOptionId: status.previewedQuietOptionId,
            prompt: lines.prompt,
            speakerName: lines.speakerName,
            showInlineSpeaker: lines.showInlineSpeaker,
            freeTapLabel: lines.freeTapLabel,
            dialogueText: lines.dialogueText,
            speechFeedbackText: lines.speechFeedbackText,
            companionWarmReaction: lines.companionWarmReaction,
            companionWarmText: lines.companionWarmText,
            lockedInteractionHint: lines.lockedInteractionHint,
            selectedWordMeaning: lines.selectedWordMeaning,
            captionVisible: status.captionVisible,
            captionMounted: status.captionMounted,
            captionFadeDuration: status.captionFadeDuration,
            onCaptionFadeEnd: actions.onCaptionFadeEnd,
            showClosetAction: status.showClosetAction,
            closetActionOuterKey: status.closetActionOuterKey,
            fallbackListeningOptions: lines.fallbackListeningOptions,
            onTapWord: actions.onTapWord,
            onWalkAway: actions.onWalkAway,
            onListeningPick: actions.onListeningPick,
            onMicPressed: actions.onMicPressed,
            onToggleQuietMode: actions.onToggleQuietMode,
            onPreviewQuietOption: actions.onPreviewQuietOption,
            onConfirmQuietOption: actions.onConfirmQuietOption,
            onOpenCloset: actions.onOpenCloset,
          ),
        ],
      ),
    );
  }
}
