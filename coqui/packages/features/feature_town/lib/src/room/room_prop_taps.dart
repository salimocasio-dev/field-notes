import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_teacher_answers.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// A tap on a prop or a thing in the room.
final class RoomPropTaps {
  RoomPropTaps(
    this.host,
    this.session, {
    required this.bridge,
    required this.wordMeaning,
    required this.answers,
    required this.teacher,
    required this.idleNudge,
    required this.onSleepAtHome,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomScriptBridge bridge;
  final RoomWordMeaning wordMeaning;
  final RoomTeacherAnswers answers;
  final RoomTeacherFlow teacher;
  final RoomIdleNudge idleNudge;

  /// The bed was used. The screen sends this to the home actions.
  final void Function() onSleepAtHome;

  RoomPromptController get _prompts => host.prompts;
  TownSnapshot? get _snapshot => host.snapshot;
  TownRoomVisualBundle? get _bundle => host.currentVisualBundle;
  RoomAudioChannel get _audio => host.audio;

  /// Eats a carried banana/guineo when tapping the kid outside a room script.
  bool handleSelfTapWithoutScript({
    required TownPack pack,
    required String roomId,
  }) => RoomHeldItemBridge.eatHeldBananaWithoutScript(
    bridge: bridge,
    pack: pack,
    roomId: roomId,
  );

  void handleTouchAreaOrItemTap({required String touchAreaId, String? itemId}) {
    final engine = host.services.townEngine;
    final snapshot = _snapshot;
    final pack = host.services.townPack;
    if (engine == null || snapshot == null || pack == null) return;

    if (session.hasActiveScript) {
      wordMeaning.clearSelectedWordMeaning();
      final tappedItem = itemId != null ? pack.items[itemId] : null;
      final isCloset =
          host.isHomeBuilding(snapshot, pack) &&
          host.onOpenCloset != null &&
          TownRoomArt.isClosetInteractionProp(
            id: touchAreaId,
            itemId: itemId,
            item: tappedItem,
          );
      RoomTouchFeedback.applyFreeTapPropFeedback(
        host: host,
        session: session,
        touchAreaId: touchAreaId,
        itemId: itemId,
        item: tappedItem,
        bundle: _bundle,
      );
      host.update(() {
        session.lastTappedClosetProp = isCloset;
        host.render();
      });
      return;
    }

    wordMeaning.clearSelectedWordMeaning();

    final prompt = host.effectiveActivePrompt;
    if (prompt != null &&
        prompt.kind == TownPromptKind.listening &&
        itemId != null) {
      answers.handleListeningPick(itemId);
      return;
    }

    session.lockedInteractionHint = null;

    final isHome = host.isHomeBuilding(snapshot, pack);
    final item = itemId != null ? pack.items[itemId] : null;
    if (isHome &&
        TownRoomArt.isSleepInteractionProp(
          id: touchAreaId,
          itemId: itemId,
          item: item,
        )) {
      final yieldingEveningOrNight =
          session.roomHost != null &&
          !session.hasActiveScript &&
          (snapshot.timeBlock == TownTimeBlock.evening ||
              snapshot.timeBlock == TownTimeBlock.night);
      final isTired =
          snapshot.slumpTier != SlumpTier.none ||
          (snapshot.areaNeeds[NeedArea.tired] ?? NeedSeverity.none) !=
              NeedSeverity.none;
      if (yieldingEveningOrNight ||
          isTired ||
          session.lastTappedBedTouchAreaId == touchAreaId) {
        session.lastTappedBedTouchAreaId = null;
        session.lastTappedClosetProp = false;
        onSleepAtHome();
        return;
      }
      session.lastTappedBedTouchAreaId = touchAreaId;
    } else {
      session.lastTappedBedTouchAreaId = null;
    }

    final isClosetProp =
        isHome &&
        host.onOpenCloset != null &&
        TownRoomArt.isClosetInteractionProp(
          id: touchAreaId,
          itemId: itemId,
          item: item,
        );

    final roomId = _bundle?.layout.id;
    if (roomId != null) {
      RoomHeldItemBridge.applyInsideHouseTap(
        bridge: bridge,
        touchAreaId: touchAreaId,
        roomId: roomId,
        pack: pack,
      );
    }

    final openShopFromRegister =
        !isHome &&
        (touchAreaId == 'prop_cash_register' ||
            touchAreaId == 'ta_colmado_register' ||
            itemId == 'item_cash_register' ||
            itemId == 'item_register');

    // Toggle placed functional home item state if placed in Home.
    if (isHome && itemId != null && snapshot.homeItemStates[itemId] == true) {
      if (session.activeHomeItemToggles.contains(itemId)) {
        session.activeHomeItemToggles.remove(itemId);
      } else {
        session.activeHomeItemToggles.add(itemId);
      }
    }

    engine.dispatch(TapObject(touchAreaId, itemId: itemId));

    final companionId = host.activeCompanionId;
    final companion = companionId != null ? pack.npcs[companionId] : null;
    final bundle = _bundle;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: host.services.progress,
    );
    final isAskableProp =
        item != null &&
        bundle != null &&
        TownA1Teacher.isAskablePhysicalProp(item: item, layout: bundle.layout);
    final canTeacherGuide =
        !session.hasActiveScript &&
        prompt == null &&
        host.isA1KidMode &&
        companion != null &&
        item != null &&
        !isClosetProp &&
        !openShopFromRegister &&
        item.level == CefrLevel.a1 &&
        !TownA1Layer.isItemMetInProgress(host.services.progress, item);

    if (canTeacherGuide &&
        _prompts.guidanceBeat?.mode == TownA1TeachingMode.introduce &&
        _prompts.guidanceBeat?.targetItemId == item.id &&
        _prompts.guidanceBeat!.isWordModeled &&
        _prompts.introducedItemIds.contains(item.id)) {
      session.lastReactedTouchAreaId = touchAreaId;
      session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
      session.lastTappedClosetProp = false;
      final metKey = TownA1Layer.recordItemMetInProgress(
        host.services.progress,
        item,
      );
      if (metKey != null) {
        _prompts.sessionRecheckIds.add(metKey);
      }
      _prompts.metPropsSinceLastAsk++;
      host.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);

      final cheerRule = TownA1Teacher.selectFeedbackRule(
        pack: pack,
        speaker: companion,
        event: 'speech_accepted',
        itemId: item.id,
        unrecordedClipIds: _prompts.unrecordedClipIds,
        lineDeck: _prompts.lineDeck,
        activeStageOrder: stageOrder,
      );
      final cheerClipId =
          (cheerRule?.clipId != null &&
              TownA1Teacher.isClipRecorded(
                pack,
                cheerRule!.clipId,
                unrecordedClipIds: _prompts.unrecordedClipIds,
              ))
          ? cheerRule.clipId
          : null;

      final askTarget = (_prompts.metPropsSinceLastAsk >= 2 && bundle != null)
          ? _prompts.nextInRoomReview(
              pack,
              snapshot,
              bundle.layout,
              progress: host.services.progress,
              nowMs: host.services.clock.nowMs,
            )
          : null;
      if (_prompts.metPropsSinceLastAsk >= 2 && askTarget != null) {
        _prompts.metPropsSinceLastAsk = 0;
        if (cheerClipId != null && cheerClipId.isNotEmpty) {
          teacher.startTeacherListeningPrompt(
            pack: pack,
            targetItem: askTarget.item,
            isIntro: false,
            progressKey: askTarget.progressKey,
            playClip: false,
          );
          final active = _prompts.localPrompt;
          unawaited(
            _audio.say([
              RoomBeat(clipId: cheerClipId),
              if (active != null)
                RoomBeat(
                  clipId: active.clipId,
                  fallbackClipId: RoomPromptController.promptFallbackClipId(
                    active,
                    askTarget.item,
                  ),
                  fallbackText: TownA1Teacher.spokenItemLabel(askTarget.item),
                ),
            ]),
          );
        } else {
          teacher.startTeacherListeningPrompt(
            pack: pack,
            targetItem: askTarget.item,
            isIntro: false,
            progressKey: askTarget.progressKey,
          );
        }
        idleNudge.reset();
        return;
      }

      final nextProp = bundle != null
          ? TownA1Teacher.nextUnmetRoomItem(
              pack: pack,
              layout: bundle.layout,
              progress: host.services.progress,
              introducedItemIds: _prompts.introducedItemIds,
              preferUnintroduced: true,
              avoidDoorwayOverlap: true,
            )
          : null;

      if (nextProp != null && bundle != null) {
        _prompts.introducedItemIds.add(nextProp.id);
        host.leadCompanionToTarget(bundle: bundle, targetItemId: nextProp.id);
        final nextIntro = TownA1Teacher.buildIntroduceBeat(
          pack: pack,
          companion: companion,
          layout: bundle.layout,
          targetItem: nextProp,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: stageOrder,
        );
        final cheerText = cheerRule?.template ?? '';
        final showText = cheerText.isNotEmpty ? cheerText : nextIntro.text;
        final hasCheer = cheerClipId != null && cheerClipId.isNotEmpty;
        final hasIntroClip =
            nextIntro.clipId != null && nextIntro.clipId!.isNotEmpty;
        if (hasCheer && hasIntroClip) {
          unawaited(
            _audio.say([
              RoomBeat(clipId: cheerClipId),
              RoomBeat(
                clipId: nextIntro.clipId,
                fallbackClipId: nextProp.forms['clipId'],
                fallbackText: TownA1Teacher.spokenItemLabel(nextProp),
                guard: () => host.mounted && host.effectiveActivePrompt == null,
                onStart: () {
                  if (!host.mounted) return;
                  host.update(() {
                    _prompts.guidanceBeat = nextIntro;
                    session.companionWarmActive = nextIntro.text.isNotEmpty;
                    session.companionPokeText = nextIntro.text.isNotEmpty
                        ? nextIntro.text
                        : null;
                    host.render();
                  });
                },
              ),
            ]),
          );
        } else if (hasCheer) {
          host.sayClip(cheerClipId);
        } else if (hasIntroClip) {
          host.sayClip(
            nextIntro.clipId,
            fallbackClipId: nextProp.forms['clipId'],
            fallbackText: TownA1Teacher.spokenItemLabel(nextProp),
          );
        }
        host.update(() {
          _prompts.guidanceBeat = !hasCheer
              ? nextIntro
              : TownA1GuidanceBeat(
                  mode: TownA1TeachingMode.introduce,
                  text: showText,
                  clipId: nextIntro.clipId,
                  targetItemId: nextProp.id,
                  isRoomGreeting: false,
                  isWordModeled: false,
                );
          final display = _prompts.guidanceBeat!.text;
          session.companionWarmActive = display.isNotEmpty;
          session.companionPokeText = display.isNotEmpty ? display : null;
          session.lastDialogueSpeakerId = companion.id;
          session.freeTapLabel = null;
          session.dialogueText = null;
          session.speechFeedbackText = null;
          host.refreshA1UnlockCache();
          host.render();
        });
        idleNudge.reset();
        return;
      }

      _prompts.metPropsSinceLastAsk = 0;
      final topNeed = TownVisualFlags.topNeedFor(
        snapshot.areaNeeds,
        suppressBillsNeed: true,
      );
      final nextDoorway = bundle != null
          ? TownA1Teacher.doorwayForNeedOrNextRoom(
              pack: pack,
              layout: bundle.layout,
              progress: host.services.progress,
              activeNeed: topNeed,
            )
          : null;
      if (nextDoorway != null && bundle != null) {
        host.leadCompanionToTarget(
          bundle: bundle,
          targetDoorwayId: nextDoorway,
        );
        _prompts.beckoningActive = true;
      }
      final beckonRule = (nextDoorway != null && bundle != null)
          ? TownA1Teacher.selectBeckonOrMoveRule(
              pack: pack,
              speaker: companion,
              room: bundle.layout,
              unrecordedClipIds: _prompts.unrecordedClipIds,
              lineDeck: _prompts.lineDeck,
              activeStageOrder: stageOrder,
            )
          : null;
      final endText = cheerRule?.template ?? beckonRule?.template ?? '';
      final hasBeckonClip =
          beckonRule?.clipId != null && beckonRule!.clipId!.isNotEmpty;
      final bool introducesCome;
      if (nextDoorway == null || bundle == null) {
        introducesCome = false;
      } else if (cheerRule == null) {
        introducesCome = TownA1Teacher.cueIntroducesComeVerb(
          pack: pack,
          rule: beckonRule,
          spokenText: beckonRule?.template,
        );
      } else {
        introducesCome =
            TownA1Teacher.cueIntroducesComeVerb(
              pack: pack,
              rule: cheerRule,
              spokenText: cheerRule.template,
            ) ||
            (hasBeckonClip &&
                TownA1Teacher.cueIntroducesComeVerb(
                  pack: pack,
                  rule: beckonRule,
                  spokenText: beckonRule.template,
                ));
      }
      _prompts.comeCueIntroduced = introducesCome;
      if (cheerClipId != null && cheerClipId.isNotEmpty) {
        if (hasBeckonClip) {
          unawaited(
            _audio.say([
              RoomBeat(clipId: cheerClipId),
              RoomBeat(
                clipId: beckonRule.clipId,
                guard: () => host.mounted && host.effectiveActivePrompt == null,
              ),
            ]),
          );
        } else {
          host.sayClip(cheerClipId);
        }
      } else if (hasBeckonClip) {
        host.sayClip(beckonRule.clipId);
      }
      host.update(() {
        _prompts.guidanceBeat = TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: endText,
          clipId: cheerClipId ?? beckonRule?.clipId,
          targetDoorwayId: nextDoorway,
          isRoomGreeting: false,
          introducesComeVerb: introducesCome,
        );
        session.companionWarmActive = endText.isNotEmpty;
        session.companionPokeText = endText.isNotEmpty ? endText : null;
        session.lastDialogueSpeakerId = companion.id;
        session.freeTapLabel = null;
        session.dialogueText = null;
        session.speechFeedbackText = null;
        host.refreshA1UnlockCache();
        host.render();
      });
      idleNudge.reset();
      return;
    }

    if (host.isA1KidMode &&
        companion != null &&
        item != null &&
        !isClosetProp &&
        !openShopFromRegister &&
        bundle != null &&
        prompt == null) {
      host.leadCompanionToTarget(bundle: bundle, targetItemId: item.id);
    }

    TownA1GuidanceBeat? introBeat;
    if (canTeacherGuide && isAskableProp) {
      _prompts.introducedItemIds.add(item.id);
      introBeat = TownA1Teacher.buildIntroduceBeat(
        pack: pack,
        companion: companion,
        layout: bundle.layout,
        targetItem: item,
        unrecordedClipIds: _prompts.unrecordedClipIds,
        lineDeck: _prompts.lineDeck,
        activeStageOrder: stageOrder,
      );
    } else if (item != null &&
        host.isA1KidMode &&
        TownA1Layer.isItemMetInProgress(host.services.progress, item)) {
      _prompts.lineDeck.recordSpoken(TownA1Teacher.spokenItemLabel(item));
    }

    final itemLabel = item != null ? TownA1Teacher.spokenItemLabel(item) : null;
    final hasIntroClip =
        introBeat != null &&
        introBeat.text != itemLabel &&
        introBeat.text != item?.lemma &&
        introBeat.clipId != null &&
        introBeat.clipId!.isNotEmpty;
    if (hasIntroClip) {
      host.services.clips.tone(587.33, dur: 0.09, wave: 'sine', vol: 0.04);
      host.sayClip(introBeat.clipId);
    }

    host.update(() {
      session.lastReactedTouchAreaId = touchAreaId;
      session.sparkleTicks = host.services.reduceMotion ? 0 : 12;
      session.lastTappedClosetProp = isClosetProp;
      if (openShopFromRegister) {
        session.itemsDrawerOpen = true;
      }
      session.freeTapLabel = null;
      if (introBeat != null) {
        _prompts.guidanceBeat = introBeat;
        if (introBeat.text != itemLabel &&
            introBeat.text != item?.lemma &&
            introBeat.text.isNotEmpty) {
          session.dialogueText = null;
          session.speechFeedbackText = null;
          session.companionWarmActive = true;
          session.companionPokeText = introBeat.text;
          session.lastDialogueSpeakerId = companion!.id;
        } else {
          session.dialogueText = null;
          session.speechFeedbackText = null;
          session.companionWarmActive = false;
          session.companionPokeText = null;
          session.lastDialogueSpeakerId = null;
        }
      } else {
        RoomTouchFeedback.applyFreeTapPropFeedback(
          host: host,
          session: session,
          touchAreaId: touchAreaId,
          itemId: itemId,
          item: item,
          bundle: _bundle,
        );
      }
      host.render();
    });
    idleNudge.reset();
  }
}
