import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_word_lookup.dart';

/// What sits at the foot of the screen (the items drawer or the subtitle
/// bar), and how much of the stage it takes.
final class RoomBottomOverlay {
  /// Returns [selection] only if it should remain visible for the current caption state.
  static RoomWordSelection? visibleWordSelection({
    required RoomWordSelection? selection,
    required bool captionVisible,
    required bool captionMounted,
    required String? speechFeedbackText,
    required TownActivePrompt? prompt,
    required String? dialogueText,
    required bool companionWarmActive,
    required String? companionPokeText,
    required String? freeTapLabel,
    required String? lockedInteractionHint,
  }) {
    if (selection?.anchor == null) return null;
    final captionText = selection!.captionText;
    if (captionText == null) return selection;
    if (!captionVisible || !captionMounted) return null;
    final bubbleText = speechFeedbackText ?? prompt?.text ?? dialogueText;
    final currentCaption = (bubbleText != null && bubbleText.isNotEmpty)
        ? bubbleText
        : (companionWarmActive &&
              companionPokeText != null &&
              companionPokeText.isNotEmpty)
        ? companionPokeText
        : (freeTapLabel != null && freeTapLabel.isNotEmpty)
        ? freeTapLabel
        : lockedInteractionHint;
    return captionText == currentCaption ? selection : null;
  }

  const RoomBottomOverlay._({
    required this.fallbackListeningOptions,
    required this.subtitleBottom,
    required this.showClosetAction,
    required this.clearY,
    this.wordSelection,
  });

  /// Listening picks that have nothing to tap in the room.
  final List<TownPromptOption> fallbackListeningOptions;

  /// How far up the subtitle bar sits, clear of what it asks the learner to
  /// tap.
  final double subtitleBottom;

  final bool showClosetAction;

  /// How much of the foot of the stage the signs stay out of.
  final double clearY;

  /// Selected caption word if still valid for the current caption state.
  final RoomWordSelection? wordSelection;

  factory RoomBottomOverlay.measure({
    required TownRoomVisualBundle bundle,
    required TownSnapshot snapshot,
    required TownActivePrompt? prompt,
    required List<int> cam,
    required StoryFrame frame,
    required TownRoomCorner corner,
    required double availH,
    required double displayH,
    required double maxH,
    required double padBottom,
    required bool isHome,
    required bool lastTappedClosetProp,
    required void Function()? onOpenCloset,
    required bool itemsDrawerOpen,
    required bool holdingItem,
    RoomSpeechPromptView? scriptSpeechPrompt,
    required bool quietMode,
    required String? freeTapLabel,
    required String? dialogueText,
    required String? speechFeedbackText,
    required bool companionWarmReaction,
    required String? companionWarmText,
    required String? lockedInteractionHint,
    required bool captionVisible,
    required bool captionMounted,
    bool hasChoiceDock = false,
    bool compactViewport = false,
    RoomWordSelection? selection,
  }) {
    bool hasInWorldTouchArea(String? id) {
      if (id == null || id.isEmpty) return false;
      return bundle.layout.touchAreas.any(
        (ta) => ta.itemId == id || ta.id == id,
      );
    }

    final allListeningOptionsInWorld =
        prompt != null &&
        prompt.kind == TownPromptKind.listening &&
        prompt.options.isNotEmpty &&
        (prompt.dueWordId == null || hasInWorldTouchArea(prompt.dueWordId)) &&
        prompt.options.every(
          (opt) => hasInWorldTouchArea(opt.itemId ?? opt.id),
        );
    final fallbackListeningOptions = <TownPromptOption>[
      if (prompt != null &&
          prompt.kind == TownPromptKind.listening &&
          !allListeningOptionsInWorld)
        ...prompt.options,
    ];

    var subtitleBottom = padBottom + (compactViewport ? 6 : 12);
    if (prompt != null && prompt.kind == TownPromptKind.listening) {
      final targetIds = <String>{
        if (prompt.dueWordId != null && prompt.dueWordId!.isNotEmpty)
          prompt.dueWordId!,
        for (final o in prompt.options)
          if ((o.itemId ?? o.id).isNotEmpty) (o.itemId ?? o.id),
      };
      final camY = cam[1];
      final camH = cam[3] > 0 ? cam[3] : frame.h.toDouble();
      final clipTop = (displayH - availH) / 2;
      for (final ta in bundle.layout.touchAreas) {
        final matchesTarget =
            (ta.itemId != null && targetIds.contains(ta.itemId)) ||
            targetIds.contains(ta.id);
        if (!matchesTarget || camH <= 0) continue;
        final taRect = bundle.is3dRoom
            ? (bundle.projectedRectForItemOrTouchArea(
                    ta.id,
                    corner: corner,
                    block: snapshot.timeBlock,
                  ) ??
                  (x: ta.x, y: ta.y, w: ta.w, h: ta.h))
            : (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
        final screenTop = (taRect.y - camY) / camH * displayH - clipTop;
        final clearBottom = (maxH - screenTop) + 8;
        if (screenTop > maxH * 0.6 &&
            clearBottom > subtitleBottom &&
            clearBottom < maxH * 0.5) {
          subtitleBottom = clearBottom;
        }
      }
    }

    final showClosetAction =
        isHome && lastTappedClosetProp && onOpenCloset != null;
    final hasBottomOverlay =
        itemsDrawerOpen ||
        RoomSubtitleLayer.showsQuietDock(
          quietMode: quietMode,
          prompt: prompt,
          scriptSpeechPrompt: scriptSpeechPrompt,
        ) ||
        TownSubtitleBar.willRenderContent(
          learnerLevel: snapshot.learnerLevel,
          quietMode: quietMode,
          prompt: prompt,
          scriptSpeechPrompt: scriptSpeechPrompt,
          freeTapLabel: freeTapLabel,
          dialogueText: dialogueText,
          speechFeedbackText: speechFeedbackText,
          companionWarmReaction: companionWarmReaction,
          companionWarmText: companionWarmText,
          lockedInteractionHint: lockedInteractionHint,
          showClosetAction: showClosetAction,
          fallbackListeningOptions: fallbackListeningOptions,
          onOpenCloset: onOpenCloset,
          captionVisible: captionVisible,
          captionMounted: captionMounted,
          hasQuietToggleHandler: true,
          hasChoiceDock: hasChoiceDock,
        );
    final clearY = hasBottomOverlay
        ? (itemsDrawerOpen
              ? maxH * 0.44 + padBottom
              : subtitleBottom + (compactViewport ? 72.0 : 96.0))
        : padBottom + 34.0;

    return RoomBottomOverlay._(
      fallbackListeningOptions: fallbackListeningOptions,
      subtitleBottom: subtitleBottom,
      showClosetAction: showClosetAction,
      clearY: clearY,
      wordSelection: visibleWordSelection(
        selection: selection,
        captionVisible: captionVisible,
        captionMounted: captionMounted,
        speechFeedbackText: speechFeedbackText,
        prompt: prompt,
        dialogueText: dialogueText,
        companionWarmActive: companionWarmReaction,
        companionPokeText: companionWarmText,
        freeTapLabel: freeTapLabel,
        lockedInteractionHint: lockedInteractionHint,
      ),
    );
  }
}
