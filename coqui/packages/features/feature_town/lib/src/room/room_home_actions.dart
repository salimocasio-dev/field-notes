import 'dart:async';
import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_prop_taps.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';

/// The buttons around the room: repeat, walk away, the shop and home items,
/// an arrival from a plan, and going to sleep.
final class RoomHomeActions {
  RoomHomeActions(
    this.host,
    this.session, {
    required this.voice,
    required this.wordMeaning,
    required this.speech,
    required this.idleNudge,
    required this.propTaps,
    required this.onDispatchTapNpc,
    this.onScriptWalkAway,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomVoiceLines voice;
  final RoomWordMeaning wordMeaning;
  final RoomSpeechTurn speech;
  final RoomIdleNudge idleNudge;
  final RoomPropTaps propTaps;

  /// Taps a person for an arrival. The screen sends this to the stage taps.
  final void Function(String npcId, {required bool canSetState})
  onDispatchTapNpc;
  final VoidCallback? onScriptWalkAway;

  Timer? _sleepTransitionTimer;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;

  /// Stops the pending end of the sleep transition.
  void cancelSleepTransition() => _sleepTransitionTimer?.cancel();

  void toggleItemsDrawer() {
    host.update(() {
      session.itemsDrawerOpen = !session.itemsDrawerOpen;
      session.shopFeedbackText = null;
    });
    if (session.itemsDrawerOpen) {
      idleNudge.cancel();
    } else {
      idleNudge.reset();
    }
  }

  void closeItemsDrawer() {
    host.update(() {
      session.itemsDrawerOpen = false;
      session.shopFeedbackText = null;
    });
    idleNudge.reset();
  }

  void handleRepeat() {
    if (session.capturing || (session.hasActiveScript && host.audio.isBusy)) {
      return;
    }
    final replay = session.replayLine;
    if (session.hasActiveScript && replay != null) {
      voice.repeatLine(replay.line, replay.clipId);
      return;
    }
    final engine = host.services.townEngine;
    final pack = host.services.townPack;
    if (engine == null) return;
    if (_snapshot?.activePrompt == null && _prompts.localPrompt != null) {
      final prompt = _prompts.localPrompt!;
      final targetItem = (prompt.dueWordId != null && pack != null)
          ? pack.items[prompt.dueWordId!]
          : null;
      host.sayClip(
        prompt.clipId,
        fallbackClipId: RoomPromptController.promptFallbackClipId(
          prompt,
          targetItem,
        ),
        replay: true,
      );
      return;
    }
    if (host.effectiveActivePrompt == null &&
        session.lastSpokenClipId != null &&
        session.lastSpokenClipId!.isNotEmpty) {
      final activeItemId = _prompts.guidanceBeat?.targetItemId;
      final targetItem = (activeItemId != null && pack != null)
          ? pack.items[activeItemId]
          : null;
      host.sayClip(
        session.lastSpokenClipId,
        fallbackClipId: targetItem?.forms['clipId'],
        replay: true,
      );
      return;
    }
    final event = engine.dispatch(const RepeatPrompt());
    String? clipId;
    if (event is TownDialogueEvent) {
      clipId = event.clipId;
    }
    final prompt = _snapshot?.activePrompt;
    clipId ??= prompt?.clipId;
    final targetItem = (prompt?.dueWordId != null && pack != null)
        ? pack.items[prompt!.dueWordId!]
        : null;
    host.sayClip(
      clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(
        prompt,
        targetItem,
      ),
      replay: true,
    );
  }

  void handleWalkAway() {
    voice.cancelRoomAudio();
    host.cancelCaptionFade();
    speech.cancel();
    final hadScriptSpeech =
        session.hasActiveScript && session.activeScript?.speechPrompt != null;
    final engine = host.services.townEngine;
    engine?.dispatch(const WalkAway());
    host.update(() {
      session.activeArrivalPlan = null;
      _prompts.guidanceBeat = null;
      _prompts.beckoningActive = false;
      _prompts.comeCueIntroduced = false;
      _prompts.guidedFaceItemId = null;
      _prompts.clearLocalPrompt();
      session.companionWarmActive = false;
      session.companionPokeText = null;
      session.lockedInteractionHint = null;
      session.dialogueText = null;
      session.speechFeedbackText = null;
      session.lastDialogueSpeakerId = null;
      session.clearCaption();
      wordMeaning.clearSelectedWordMeaning();
      session.lastTappedClosetProp = false;
      session.lastTappedBedTouchAreaId = null;
      session.heldCorrectionItemId = null;
      session.counterPlacedItemId = null;
      session.previewedQuietOptionId = null;
      session.micState = NocheMicState.ready;
      host.render();
    });
    if (hadScriptSpeech) {
      onScriptWalkAway?.call();
    }
    idleNudge.reset();
  }

  void handleBuyItem(String itemId) {
    final engine = host.services.townEngine;
    if (engine == null) return;
    final event = engine.dispatch(BuyItem(itemId));
    if (event is TownInventoryChangedEvent) {
      session.shopFeedbackText = null;
      host.services.clips.tone(659.25, dur: 0.08, wave: 'sine', vol: 0.04);
    } else if (event is TownNoOpEvent) {
      session.shopFeedbackText = TownWording.buyFailedMessage(event.reason);
    } else {
      session.shopFeedbackText = null;
    }
    host.update(() {
      host.render();
    });
  }

  void handlePlaceHomeItem(String itemId) {
    final engine = host.services.townEngine;
    final bundle = _bundle;
    if (engine == null) return;
    final spotId = bundle?.layout.spots.containsKey(itemId) == true
        ? itemId
        : null;
    engine.dispatch(PlaceHomeItem(itemId, spotId: spotId));
    host.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
    host.update(() {
      host.render();
    });
  }

  void handleUseHomeItem(String itemId) {
    propTaps.handleTouchAreaOrItemTap(
      touchAreaId: 'home_item_$itemId',
      itemId: itemId,
    );
  }

  void applyPlanArrivalEncounter(TownPlan plan, {required bool canSetState}) {
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    final layout = _bundle?.layout ?? host.resolveRoomLayout(snapshot, pack);
    if (snapshot == null || pack == null || layout == null) return;
    session.activeArrivalPlan = plan;
    final npcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: host.isA1KidMode,
      lifeStage: host.resolvedLifeStage(),
      worldFlags: host.worldFlags,
      houseLoopActive: host.hasActiveScript,
    );
    if (npcs.isNotEmpty && snapshot.activePrompt == null) {
      onDispatchTapNpc(npcs.first.id, canSetState: canSetState);
    } else if (canSetState) {
      host.update(() {});
    }
  }

  void handleSleepAtHome() {
    final engine = host.services.townEngine;
    if (engine == null) return;
    voice.cancelRoomAudio();
    idleNudge.cancel();
    host.cancelCaptionFade();
    speech.cancel();
    wordMeaning.clearSelectedWordMeaning();
    session.clearCaption();
    engine.dispatch(const SleepAtHome());
    _sleepTransitionTimer?.cancel();
    host.update(() {
      host.snapshot = engine.state;
      session.sleepTransitionActive = true;
      _prompts.guidanceBeat = null;
      _prompts.lastAutoGreetedRoomKey = null;
      _prompts.beckoningActive = false;
      _prompts.comeCueIntroduced = false;
      _prompts.metPropsSinceLastAsk = 0;
      _prompts.guidedFaceItemId = null;
      _prompts.clearLocalPrompt();
      session.shopFeedbackText = null;
      session.lastTappedClosetProp = false;
      session.lastTappedBedTouchAreaId = null;
      session.heldCorrectionItemId = null;
      session.counterPlacedItemId = null;
      session.previewedQuietOptionId = null;
      session.activeArrivalPlan = null;
      session.sparkleTicks = 0;
      host.syncRoomAndRender(notifyPaint: true);
    });
    final dur = host.services.reduceMotion
        ? TownMotion.sleepTransitionReduced
        : TownMotion.sleepTransition;
    _sleepTransitionTimer = Timer(dur, () {
      if (!host.mounted) return;
      host.update(() {
        session.sleepTransitionActive = false;
      });
      idleNudge.reset();
    });
  }

  /// Toggles the in-house floor-plan overlay.
  void toggleFloorPlan() =>
      host.update(() => session.floorPlanOpen = !session.floorPlanOpen);

  /// Closes the topmost transient room overlay on Escape.
  void handleEscape() {
    if (wordMeaning.selectedWordMeaning != null) {
      host.update(wordMeaning.clearSelectedWordMeaning);
    } else if (session.itemsDrawerOpen) {
      closeItemsDrawer();
    } else if (session.floorPlanOpen) {
      host.update(() => session.floorPlanOpen = false);
    }
  }
}
