import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turn_runner.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Stage state, NPC placement, prop overrides, cues, highlights, outlines,
/// timeouts, and doorway rules for the V4.1 house loop.
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
abstract final class FamilyHouseStage {
  static const Map<FamilyHouseStep, String> _checkedWordByStep = {
    FamilyHouseStep.q7CheckVentana: 'item_window',
    FamilyHouseStep.q8CheckPuerta: 'item_door',
    FamilyHouseStep.q9CheckAbuela: 'item_grandmother',
    FamilyHouseStep.q10GoFrontJuice: 'item_juice',
    FamilyHouseStep.q12GoFrontWater: 'item_water',
    FamilyHouseStep.q14CheckCasa: 'item_house',
    FamilyHouseStep.q14CheckCierra: 'verb_close',
    FamilyHouseStep.q14CheckSilla: 'item_chair',
    FamilyHouseStep.q14CheckVaso: 'item_drinking_glass',
    FamilyHouseStep.q14CheckToma: 'verb_drink_take',
    FamilyHouseStep.q15CheckAbre: 'verb_open',
    FamilyHouseStep.q15CheckSeSienta: 'verb_sit_down',
  };

  static const Set<FamilyHouseStep> _inRoomCheckSteps = {
    FamilyHouseStep.q6NeedThirst,
    FamilyHouseStep.q7CheckVentana,
    FamilyHouseStep.q8CheckPuerta,
    FamilyHouseStep.q9CheckAbuela,
    FamilyHouseStep.q11NeedMessy,
    FamilyHouseStep.q12Ball1,
    FamilyHouseStep.q12Ball2,
    FamilyHouseStep.q14NeedTired,
    FamilyHouseStep.q14CheckCasa,
    FamilyHouseStep.q14CheckCierra,
    FamilyHouseStep.q14NeedThirstJuice,
    FamilyHouseStep.q14CheckSilla,
    FamilyHouseStep.q14CheckVaso,
    FamilyHouseStep.q14CheckToma,
    FamilyHouseStep.q15CheckAbre,
    FamilyHouseStep.q15CheckSeSienta,
  };

  /// Whether [s] is on a graded/unhelped check step (including `need=check`
  /// steps, excluding forced-coverage `Q12.8`).
  static bool isCheckStepActive(FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return false;
    final step = s.step;
    if (_inRoomCheckSteps.contains(step)) return true;
    return switch (step) {
      FamilyHouseStep.q10GoFrontJuice =>
        roomId == FamilyHouseBeats.frontRoomId && s.heldItemId != 'item_juice',
      FamilyHouseStep.q12GoFrontWater =>
        roomId == FamilyHouseBeats.frontRoomId && s.heldItemId != 'item_water',
      FamilyHouseStep.q13NeedHungry => roomId != FamilyHouseBeats.kitchenRoomId,
      FamilyHouseStep.q15NeedMessySelf =>
        roomId != FamilyHouseBeats.bathroomRoomId || !s.helpShown,
      _ => false,
    };
  }

  /// Active check/idle timeout for the current step & room (`§2.1` / `§3`).
  static Duration? checkTimeout(
    FamilyHouseState s,
    String roomId, {
    WordPhase Function(String itemId)? phaseLookup,
  }) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return null;
    if (taskRoom(s) == roomId &&
        (awaitingChoiceQuestion(s) ||
            (s.step == FamilyHouseStep.q14CheckVaso &&
                s.porchChairEmptyGlass == 'on_table'))) {
      // Only armed once audio is idle, if the required line was interrupted.
      return const Duration(seconds: 1); // non-motion
    }
    if (s.step == FamilyHouseStep.q13TakeEat && s.kitchenGuineo == 'held' ||
        s.lap == 1 &&
            !s.helpShown &&
            (s.step == FamilyHouseStep.q14NeedTired ||
                s.step == FamilyHouseStep.q13NeedHungry ||
                s.step == FamilyHouseStep.q12GoFrontWater)) {
      return const Duration(seconds: 4); // non-motion
    }
    if (s.q06DeclineWalkPending && roomId == FamilyHouseBeats.frontRoomId) {
      return const Duration(milliseconds: 1300); // non-motion
    }
    if (s.q12PlayPausePending && roomId == FamilyHouseBeats.patioRoomId) {
      return const Duration(milliseconds: 1200); // non-motion
    }
    if (s.q14DuskPausePending && roomId == FamilyHouseBeats.frontRoomId) {
      return const Duration(milliseconds: 1500); // non-motion
    }
    if (s.turnActive && !s.turnModelPlaying) {
      return s.step == FamilyHouseStep.q0SayMami
          ? const Duration(seconds: 10) // non-motion
          : const Duration(seconds: 9); // non-motion
    }
    if (s.turnActive && s.turnModelPlaying && s.pendingMicOpenLineKey != null) {
      return const Duration(seconds: 12); // non-motion
    }
    if ((s.step == FamilyHouseStep.q6JuiceOffer &&
            roomId == FamilyHouseBeats.frontRoomId) ||
        ((s.step == FamilyHouseStep.q9HungryChoice ||
                s.step == FamilyHouseStep.q9AnotherGuineo) &&
            roomId == FamilyHouseBeats.kitchenRoomId) ||
        (s.step == FamilyHouseStep.q12WantPlay &&
            roomId == FamilyHouseBeats.patioRoomId)) {
      if (s.turnModelPlaying) return null;
      return const Duration(seconds: 9); // non-motion
    }
    if (s.step == FamilyHouseStep.q6DrinkWater ||
        s.step == FamilyHouseStep.q6DrinkJuice ||
        s.step == FamilyHouseStep.q9EatGuineo ||
        s.step == FamilyHouseStep.q9EatSecondGuineo) {
      if (!s.badgePulseShown) {
        return const Duration(seconds: 4); // non-motion
      }
      if (s.step == FamilyHouseStep.q6DrinkJuice) {
        return const Duration(seconds: 10); // non-motion
      }
      return null;
    }
    if (s.step == FamilyHouseStep.q14CheckToma) {
      return const Duration(seconds: 10); // non-motion
    }
    if ((s.step == FamilyHouseStep.q1TapDoor ||
            s.step == FamilyHouseStep.q1TapWindow ||
            s.step == FamilyHouseStep.q1MeetAbuela ||
            s.step == FamilyHouseStep.q1TapWindowAgain ||
            s.step == FamilyHouseStep.q2OpenDoor ||
            s.step == FamilyHouseStep.q8GreetPapi) &&
        roomId == FamilyHouseBeats.frontRoomId &&
        !s.turnActive) {
      return const Duration(seconds: 10); // non-motion
    }
    if (s.step == FamilyHouseStep.q9TakeGuineo &&
        roomId == FamilyHouseBeats.kitchenRoomId) {
      return const Duration(seconds: 10); // non-motion
    }
    if (s.step == FamilyHouseStep.q15NeedMessySelf &&
        roomId == FamilyHouseBeats.bathroomRoomId) {
      return const Duration(seconds: 10); // non-motion
    }
    if (!s.turnActive && _isTaughtPromptTimeoutStep(s, roomId)) {
      return const Duration(seconds: 10); // non-motion
    }
    if (isCheckStepActive(s, roomId)) {
      if (s.step == FamilyHouseStep.q13NeedHungry ||
          s.step == FamilyHouseStep.q15NeedMessySelf ||
          s.step == FamilyHouseStep.q10GoFrontJuice ||
          s.step == FamilyHouseStep.q12GoFrontWater) {
        final inTargetRoom = switch (s.step) {
          FamilyHouseStep.q10GoFrontJuice || FamilyHouseStep.q12GoFrontWater =>
            roomId == FamilyHouseBeats.frontRoomId,
          FamilyHouseStep.q15NeedMessySelf =>
            roomId == FamilyHouseBeats.bathroomRoomId,
          FamilyHouseStep.q13NeedHungry =>
            roomId == FamilyHouseBeats.kitchenRoomId,
          _ => false,
        };
        if (!inTargetRoom) {
          final targetRoom = switch (s.step) {
            FamilyHouseStep.q10GoFrontJuice ||
            FamilyHouseStep.q12GoFrontWater => FamilyHouseBeats.frontRoomId,
            FamilyHouseStep.q13NeedHungry => FamilyHouseBeats.kitchenRoomId,
            FamilyHouseStep.q15NeedMessySelf => FamilyHouseBeats.bathroomRoomId,
            _ => roomId,
          };
          if (roomId != targetRoom) {
            return const Duration(seconds: 8); // non-motion
          }
        }
      }
      if (s.step == FamilyHouseStep.q12Ball1 ||
          s.step == FamilyHouseStep.q12Ball2) {
        return const Duration(seconds: 10); // non-motion
      }
      final checkedWord = _checkedWordByStep[s.step];
      if (checkedWord != null &&
          phaseLookup != null &&
          phaseLookup(checkedWord) == WordPhase.taught) {
        return const Duration(seconds: 10); // non-motion
      }
      return const Duration(seconds: 10); // non-motion
    }
    return null;
  }

  static bool _isTaughtPromptTimeoutStep(FamilyHouseState s, String roomId) {
    return switch (roomId) {
      FamilyHouseBeats.frontRoomId => switch (s.step) {
        FamilyHouseStep.q2CloseDoor ||
        FamilyHouseStep.q3PickWater1 ||
        FamilyHouseStep.q3GiveAbuela1 ||
        FamilyHouseStep.q3PickWater2 ||
        FamilyHouseStep.q3GiveAbuela2 ||
        FamilyHouseStep.q4PickJuice ||
        FamilyHouseStep.q4GiveAbuela ||
        FamilyHouseStep.q4PickJuiceMama ||
        FamilyHouseStep.q4GiveMamaJuice ||
        FamilyHouseStep.q4PickWaterMama ||
        FamilyHouseStep.q4GiveMamaWater ||
        FamilyHouseStep.q5PickWater1 ||
        FamilyHouseStep.q5WaterBig ||
        FamilyHouseStep.q5TapSmall ||
        FamilyHouseStep.q5PickWater2 ||
        FamilyHouseStep.q7PickGlass ||
        FamilyHouseStep.q7PutGlass ||
        FamilyHouseStep.q7CloseWindow ||
        FamilyHouseStep.q7OpenWindow ||
        FamilyHouseStep.q7CloseWindowFinal ||
        FamilyHouseStep.q8TapHouse ||
        FamilyHouseStep.q8OpenDoorPapi => true,
        FamilyHouseStep.q5WaterSmall ||
        FamilyHouseStep.q7Goodbye ||
        FamilyHouseStep.q14AbuelaRests => !s.introSpokenForStep,
        _ => false,
      },
      FamilyHouseBeats.kitchenRoomId => switch (s.step) {
        FamilyHouseStep.q10PickGuineo => true,
        FamilyHouseStep.q13TakeEat =>
          !s.introSpokenForStep && s.kitchenGuineo == 'offered',
        _ => false,
      },
      FamilyHouseBeats.livingRoomId => switch (s.step) {
        FamilyHouseStep.q10GivePapaGuineo => !s.introSpokenForStep,
        FamilyHouseStep.q10GivePapaJuice ||
        FamilyHouseStep.q11SitKidChair ||
        FamilyHouseStep.q11MamaChair ||
        FamilyHouseStep.q11KidSofa => true,
        _ => false,
      },
      FamilyHouseBeats.patioRoomId => switch (s.step) {
        FamilyHouseStep.q12MeetSofia ||
        FamilyHouseStep.q12Goodbye => !s.introSpokenForStep,
        FamilyHouseStep.q12WaterFlowers || FamilyHouseStep.q12Ball3 => true,
        _ => false,
      },
      FamilyHouseBeats.bathroomRoomId => s.step == FamilyHouseStep.q13WashHands,
      FamilyHouseBeats.bedroomRoomId =>
        s.step == FamilyHouseStep.q15SleepBed && s.bedroomBed != 'tucked_in',
      _ => false,
    };
  }

  /// Active thought/need bubble cue above an actor or prop.
  static RoomNeedCue? activeNeedCue(FamilyHouseState s, String roomId) {
    if (s.pendingRequest != null) return null;
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return null;
    if (s.turnActive &&
        s.step != FamilyHouseStep.q8GreetPapi &&
        s.step != FamilyHouseStep.q1MeetAbuela) {
      return null;
    }
    return switch (s.step) {
      FamilyHouseStep.q0SayMami =>
        roomId == FamilyHouseBeats.frontRoomId && !s.introSpokenForStep
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.companionMamaId,
              )
            : null,
      FamilyHouseStep.q1MeetAbuela =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q3PickWater1 ||
      FamilyHouseStep.q3GiveAbuela1 ||
      FamilyHouseStep.q3PickWater2 ||
      FamilyHouseStep.q3GiveAbuela2 =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstWater,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q4PickJuice || FamilyHouseStep.q4GiveAbuela =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstJuice,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q4PickJuiceMama || FamilyHouseStep.q4GiveMamaJuice =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstJuice,
                targetId: FamilyHouseBeats.companionMamaId,
              )
            : null,
      FamilyHouseStep.q4PickWaterMama || FamilyHouseStep.q4GiveMamaWater =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstWater,
                targetId: FamilyHouseBeats.companionMamaId,
              )
            : null,
      FamilyHouseStep.q5PickWater1 || FamilyHouseStep.q5WaterBig =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstWater,
                targetId: 'plant_big_planter',
              )
            : null,
      FamilyHouseStep.q5PickWater2 || FamilyHouseStep.q5WaterSmall =>
        !s.smallWatered && roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstWater,
                targetId: 'plant_small_pot_1',
              )
            : null,
      FamilyHouseStep.q6NeedThirst =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstWater,
                targetId: 'player',
              )
            : null,
      FamilyHouseStep.q6JuiceOffer =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstJuice,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q7PickGlass =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.messy,
                targetId: 'ta_fh_front_chair_empty_glass',
              )
            : null,
      FamilyHouseStep.q7Goodbye =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q8TapHouse =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(icon: RoomNeedIcon.hungry, targetId: 'player')
            : null,
      FamilyHouseStep.q8GreetPapi =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.guestPapaId,
              )
            : null,
      FamilyHouseStep.q9EnterKitchen =>
        roomId == FamilyHouseBeats.livingRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.hungry,
                targetId: FamilyHouseBeats.companionMamaId,
              )
            : null,
      FamilyHouseStep.q9HungryChoice =>
        roomId == FamilyHouseBeats.kitchenRoomId
            ? const RoomNeedCue(icon: RoomNeedIcon.hungry, targetId: 'player')
            : null,
      FamilyHouseStep.q10GivePapaGuineo =>
        roomId == FamilyHouseBeats.livingRoomId
            ? RoomNeedCue(
                icon: s.papaAskedForJuice
                    ? RoomNeedIcon.thirstGrey
                    : RoomNeedIcon.hungry,
                targetId: FamilyHouseBeats.guestPapaId,
              )
            : null,
      FamilyHouseStep.q10GoFrontJuice =>
        roomId == FamilyHouseBeats.livingRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstGrey,
                targetId: FamilyHouseBeats.guestPapaId,
              )
            : null,
      FamilyHouseStep.q10GivePapaJuice =>
        roomId == FamilyHouseBeats.livingRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstJuice,
                targetId: FamilyHouseBeats.guestPapaId,
              )
            : null,
      FamilyHouseStep.q11NeedMessy =>
        roomId == FamilyHouseBeats.livingRoomId
            ? RoomNeedCue(
                icon: RoomNeedIcon.messy,
                targetId: s.heldItemId == 'item_drinking_glass'
                    ? 'ta_fh_living_table'
                    : 'ta_fh_living_empty_glass',
              )
            : null,
      FamilyHouseStep.q11SitKidChair =>
        roomId == FamilyHouseBeats.livingRoomId
            ? const RoomNeedCue(icon: RoomNeedIcon.tired, targetId: 'player')
            : null,
      FamilyHouseStep.q11MamaChair =>
        roomId == FamilyHouseBeats.livingRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.tired,
                targetId: FamilyHouseBeats.companionMamaId,
              )
            : null,
      FamilyHouseStep.q12GoFrontWater => const RoomNeedCue(
        icon: RoomNeedIcon.thirstGrey,
        targetId: 'player',
      ),
      FamilyHouseStep.q12MeetSofia =>
        roomId == FamilyHouseBeats.patioRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.guestHermanaId,
              )
            : null,
      FamilyHouseStep.q12WaterFlowers =>
        roomId == FamilyHouseBeats.patioRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstWater,
                targetId: 'ta_fh_patio_flower',
              )
            : null,
      FamilyHouseStep.q12Goodbye =>
        roomId == FamilyHouseBeats.patioRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.guestHermanaId,
              )
            : null,
      FamilyHouseStep.q13GoBath => const RoomNeedCue(
        icon: RoomNeedIcon.messy,
        targetId: 'player',
      ),
      FamilyHouseStep.q13NeedHungry => const RoomNeedCue(
        icon: RoomNeedIcon.hungry,
        targetId: 'player',
      ),
      FamilyHouseStep.q14NeedTired =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(icon: RoomNeedIcon.tired, targetId: 'player')
            : null,
      FamilyHouseStep.q14NeedThirstJuice =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.thirstJuice,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q14AbuelaRests =>
        roomId == FamilyHouseBeats.frontRoomId
            ? const RoomNeedCue(
                icon: RoomNeedIcon.talk,
                targetId: FamilyHouseBeats.guestAbuelaId,
              )
            : null,
      FamilyHouseStep.q15NeedMessySelf => const RoomNeedCue(
        icon: RoomNeedIcon.messy,
        targetId: 'player',
      ),
      _ => null,
    };
  }

  /// Target ID to pulse/highlight for taught steps (and helped check steps).
  static String? highlightTargetId(FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return null;
    if (s.turnActive ||
        s.waitingForOpenPraise ||
        s.pendingRequest != null ||
        (s.step == FamilyHouseStep.q14CheckVaso &&
            s.porchChairEmptyGlass == 'on_table')) {
      return null;
    }
    if (isCheckStepActive(s, roomId) && !s.helpShown) return null;

    return switch (s.step) {
      FamilyHouseStep.q0SayMami => activeNeedCue(s, roomId)?.targetId,
      FamilyHouseStep.q1TapDoor =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_door' : null,
      FamilyHouseStep.q1TapWindow || FamilyHouseStep.q1TapWindowAgain =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_window' : null,
      FamilyHouseStep.q1MeetAbuela =>
        roomId == FamilyHouseBeats.frontRoomId && s.helpShown
            ? FamilyHouseBeats.guestAbuelaId
            : null,
      FamilyHouseStep.q2OpenDoor || FamilyHouseStep.q2CloseDoor =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_door' : null,
      FamilyHouseStep.q3PickWater1 ||
      FamilyHouseStep.q3PickWater2 ||
      FamilyHouseStep.q4PickWaterMama ||
      FamilyHouseStep.q5PickWater1 ||
      FamilyHouseStep.q5PickWater2 ||
      FamilyHouseStep.q12GoFrontWater =>
        roomId == FamilyHouseBeats.frontRoomId && s.heldItemId == null
            ? 'ta_fh_front_water'
            : null,
      FamilyHouseStep.q3GiveAbuela1 ||
      FamilyHouseStep.q3GiveAbuela2 ||
      FamilyHouseStep.q4GiveAbuela =>
        roomId == FamilyHouseBeats.frontRoomId
            ? FamilyHouseBeats.guestAbuelaId
            : null,
      FamilyHouseStep.q4GiveMamaJuice || FamilyHouseStep.q4GiveMamaWater =>
        roomId == FamilyHouseBeats.frontRoomId
            ? FamilyHouseBeats.companionMamaId
            : null,
      FamilyHouseStep.q6NeedThirst =>
        roomId == FamilyHouseBeats.frontRoomId && s.helpShown
            ? FamilyHouseBeats.guestAbuelaId
            : null,
      FamilyHouseStep.q6DrinkWater ||
      FamilyHouseStep.q6DrinkJuice ||
      FamilyHouseStep.q9EatGuineo ||
      FamilyHouseStep.q9EatSecondGuineo =>
        s.badgePulseShown ? RoomHighlight.heldItem : null,
      FamilyHouseStep.q4PickJuice ||
      FamilyHouseStep.q4PickJuiceMama ||
      FamilyHouseStep.q10GoFrontJuice ||
      FamilyHouseStep.q14NeedThirstJuice =>
        roomId == FamilyHouseBeats.frontRoomId && s.heldItemId == null
            ? 'ta_fh_front_juice'
            : null,
      FamilyHouseStep.q5WaterBig =>
        roomId == FamilyHouseBeats.frontRoomId ? 'plant_big_planter' : null,
      FamilyHouseStep.q5TapSmall || FamilyHouseStep.q5WaterSmall =>
        !s.smallWatered && roomId == FamilyHouseBeats.frontRoomId
            ? 'plant_small_pot_1'
            : null,
      FamilyHouseStep.q7PickGlass =>
        roomId == FamilyHouseBeats.frontRoomId
            ? 'ta_fh_front_chair_empty_glass'
            : null,
      FamilyHouseStep.q7PutGlass =>
        roomId == FamilyHouseBeats.frontRoomId ? 'porch_side_table' : null,
      FamilyHouseStep.q7CheckVentana ||
      FamilyHouseStep.q7CloseWindow ||
      FamilyHouseStep.q7OpenWindow ||
      FamilyHouseStep.q7CloseWindowFinal =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_window' : null,
      FamilyHouseStep.q8TapHouse || FamilyHouseStep.q14CheckCasa =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_house' : null,
      FamilyHouseStep.q8GreetPapi =>
        roomId == FamilyHouseBeats.frontRoomId && s.helpShown
            ? FamilyHouseBeats.guestPapaId
            : null,
      FamilyHouseStep.q8CheckPuerta ||
      FamilyHouseStep.q8OpenDoorPapi ||
      FamilyHouseStep.q14CheckCierra ||
      FamilyHouseStep.q15CheckAbre =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_door' : null,
      FamilyHouseStep.q9CheckAbuela =>
        roomId == FamilyHouseBeats.kitchenRoomId
            ? FamilyHouseBeats.guestAbuelaId
            : null,
      FamilyHouseStep.q13TakeEat when s.kitchenGuineo == 'held' =>
        RoomHighlight.heldItem,
      FamilyHouseStep.q9TakeGuineo || FamilyHouseStep.q13TakeEat =>
        roomId == FamilyHouseBeats.kitchenRoomId && s.kitchenGuineo == 'offered'
            ? FamilyHouseBeats.guestAbuelaId
            : null,
      FamilyHouseStep.q10PickGuineo =>
        roomId == FamilyHouseBeats.kitchenRoomId && s.heldItemId == null
            ? 'ta_fh_kitchen_banana'
            : null,
      FamilyHouseStep.q10GivePapaGuineo || FamilyHouseStep.q10GivePapaJuice =>
        roomId == FamilyHouseBeats.livingRoomId
            ? FamilyHouseBeats.guestPapaId
            : null,
      FamilyHouseStep.q11NeedMessy =>
        roomId == FamilyHouseBeats.livingRoomId
            ? (s.heldItemId == 'item_drinking_glass'
                  ? 'ta_fh_living_table'
                  : 'ta_fh_living_empty_glass')
            : null,
      FamilyHouseStep.q11SitKidChair || FamilyHouseStep.q11MamaChair =>
        roomId == FamilyHouseBeats.livingRoomId ? 'ta_fh_living_chair' : null,
      FamilyHouseStep.q11KidSofa =>
        roomId == FamilyHouseBeats.livingRoomId ? 'ta_fh_living_sofa' : null,
      FamilyHouseStep.q12WaterFlowers =>
        roomId == FamilyHouseBeats.patioRoomId ? 'ta_fh_patio_flower' : null,
      FamilyHouseStep.q12Ball1 => _patioBallTargetForRound(s, 0),
      FamilyHouseStep.q12Ball2 => _patioBallTargetForRound(s, 1),
      FamilyHouseStep.q12Ball3 =>
        s.helpShown && roomId == FamilyHouseBeats.patioRoomId
            ? (s.q12Draw == 'GG'
                  ? 'ta_fh_patio_ball_small'
                  : 'ta_fh_patio_ball')
            : null,
      FamilyHouseStep.q13WashHands || FamilyHouseStep.q15NeedMessySelf =>
        roomId == FamilyHouseBeats.bathroomRoomId
            ? 'ta_fh_bathroom_sink'
            : null,
      FamilyHouseStep.q14NeedTired || FamilyHouseStep.q14CheckSilla =>
        roomId == FamilyHouseBeats.frontRoomId ? 'ta_fh_front_chair' : null,
      FamilyHouseStep.q14CheckVaso =>
        roomId == FamilyHouseBeats.frontRoomId
            ? 'ta_fh_front_chair_empty_glass'
            : null,
      FamilyHouseStep.q14CheckToma =>
        s.helpShown ? RoomHighlight.heldItem : null,
      FamilyHouseStep.q15CheckSeSienta =>
        roomId == FamilyHouseBeats.livingRoomId ? 'ta_fh_living_chair' : null,
      FamilyHouseStep.q15SleepBed =>
        roomId == FamilyHouseBeats.bedroomRoomId && s.bedroomBed != 'tucked_in'
            ? 'ta_fh_bedroom_bed'
            : null,
      _ => null,
    };
  }

  static String? _patioBallTargetForRound(FamilyHouseState s, int idx) {
    final draw = s.q12Draw ?? 'GP';
    if (idx >= draw.length) return null;
    return draw[idx] == 'G' ? 'ta_fh_patio_ball' : 'ta_fh_patio_ball_small';
  }

  /// Target IDs that receive a soft white destination outline.
  static Set<String> softOutlineTargetIds(FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return const {};
    if (s.turnActive) return const {};
    if (s.step == FamilyHouseStep.q1TapDoor &&
        roomId == FamilyHouseBeats.frontRoomId &&
        s.q01HouseOutlineActive) {
      return const {'ta_fh_front_house'};
    }
    if (s.step == FamilyHouseStep.q7PutGlass &&
        roomId == FamilyHouseBeats.frontRoomId) {
      return const {'porch_side_table'};
    }
    if (s.step == FamilyHouseStep.q11NeedMessy &&
        roomId == FamilyHouseBeats.livingRoomId &&
        s.heldItemId == 'item_drinking_glass') {
      return const {'ta_fh_living_table'};
    }
    return const {};
  }

  /// Doorway ID that glows to guide cross-room travel.
  static String? guidedDoorwayId(
    FamilyHouseState s,
    String roomId,
    TownPack pack,
  ) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return null;
    if (s.turnActive || s.waitingForOpenPraise || s.pendingRequest != null) {
      return null;
    }
    final targetRoom = switch (s.step) {
      FamilyHouseStep.q8EnterLiving => FamilyHouseBeats.livingRoomId,
      FamilyHouseStep.q9EnterKitchen => FamilyHouseBeats.kitchenRoomId,
      FamilyHouseStep.q10PickGuineo =>
        s.heldItemId == 'item_banana' ? FamilyHouseBeats.livingRoomId : null,
      FamilyHouseStep.q10GivePapaGuineo => FamilyHouseBeats.livingRoomId,
      FamilyHouseStep.q10GoFrontJuice =>
        s.heldItemId == 'item_juice'
            ? FamilyHouseBeats.livingRoomId
            : FamilyHouseBeats.frontRoomId,
      FamilyHouseStep.q10GivePapaJuice => FamilyHouseBeats.livingRoomId,
      FamilyHouseStep.q12GoFrontWater =>
        s.heldItemId == 'item_water'
            ? FamilyHouseBeats.livingRoomId
            : ((s.helpShown || s.doorWasHelped)
                  ? FamilyHouseBeats.frontRoomId
                  : null),
      FamilyHouseStep.q12GoPatio => FamilyHouseBeats.patioRoomId,
      FamilyHouseStep.q13GoBath => FamilyHouseBeats.bathroomRoomId,
      FamilyHouseStep.q13NeedHungry =>
        (s.doorWasHelped || s.helpShown)
            ? FamilyHouseBeats.kitchenRoomId
            : null,
      FamilyHouseStep.q14GoFront => FamilyHouseBeats.frontRoomId,
      FamilyHouseStep.q15CheckAbre =>
        s.porchDoor == 'open' ? FamilyHouseBeats.livingRoomId : null,
      FamilyHouseStep.q15NeedMessySelf =>
        (s.doorWasHelped || s.helpShown)
            ? FamilyHouseBeats.bathroomRoomId
            : null,
      FamilyHouseStep.q15GoBedroom => FamilyHouseBeats.bedroomRoomId,
      _ => taskRoom(s),
    };
    if (targetRoom == null || targetRoom == roomId) return null;
    return nextDoorwayForRoom(roomId, targetRoom);
  }

  /// Next doorway ID along [HouseFloorPlanGraph] from [fromRoomId] toward [targetRoomId].
  static String? nextDoorwayForRoom(String fromRoomId, String targetRoomId) {
    final path = HouseFloorPlanGraph.shortestPath(fromRoomId, targetRoomId);
    if (path.isEmpty) return null;
    return HouseFloorPlanGraph.doorwayBetween(fromRoomId, path.first);
  }

  // Steps without an explicit travel objective still need a way home after
  // a detour, including older saves made on the wrong side of a closed door.
  static String? taskRoom(FamilyHouseState s) => switch (s.step) {
    FamilyHouseStep.q8EnterLiving ||
    FamilyHouseStep.q9EnterKitchen ||
    FamilyHouseStep.q10GoFrontJuice ||
    FamilyHouseStep.q10GivePapaGuineo ||
    FamilyHouseStep.q10GivePapaJuice ||
    FamilyHouseStep.q12GoFrontWater ||
    FamilyHouseStep.q12GoPatio ||
    FamilyHouseStep.q13GoBath ||
    FamilyHouseStep.q13NeedHungry ||
    FamilyHouseStep.q14GoFront ||
    FamilyHouseStep.q15NeedMessySelf ||
    FamilyHouseStep.q15GoBedroom => null,
    FamilyHouseStep.q10PickGuineo ||
    FamilyHouseStep.q13TakeEat => FamilyHouseBeats.kitchenRoomId,
    FamilyHouseStep.q13WashHands => FamilyHouseBeats.bathroomRoomId,
    FamilyHouseStep.q15CheckSeSienta => FamilyHouseBeats.livingRoomId,
    FamilyHouseStep.q15SleepBed => FamilyHouseBeats.bedroomRoomId,
    _ => switch (s.step.questNumber) {
      9 => FamilyHouseBeats.kitchenRoomId,
      11 => FamilyHouseBeats.livingRoomId,
      12 => FamilyHouseBeats.patioRoomId,
      _ => FamilyHouseBeats.frontRoomId,
    },
  };

  static bool isReturnRoute(FamilyHouseState s, String roomId) =>
      taskRoom(s) != roomId &&
      s.step != FamilyHouseStep.q10GoFrontJuice &&
      s.step != FamilyHouseStep.q12GoFrontWater;

  /// The first visit to each room unlocks its tile. Recovery routes remain
  /// available even for saves which started in a later room.
  static Set<String> unlockedRooms(FamilyHouseState s, String roomId) {
    if (s.lap > 1 ||
        s.firstHouseVisitDone ||
        s.step == FamilyHouseStep.q15Done) {
      return Set<String>.of(HouseFloorPlanGraph.houseRoomIds);
    }
    final step = s.step.index;
    final home = taskRoom(s);
    return {
      roomId,
      ...s.visitedRooms,
      FamilyHouseBeats.frontRoomId,
      if (roomId != FamilyHouseBeats.frontRoomId) FamilyHouseBeats.livingRoomId,
      if (step >= FamilyHouseStep.q8EnterLiving.index)
        FamilyHouseBeats.livingRoomId,
      if (step >= FamilyHouseStep.q9EnterKitchen.index)
        FamilyHouseBeats.kitchenRoomId,
      if (step >= FamilyHouseStep.q12GoPatio.index)
        FamilyHouseBeats.patioRoomId,
      if (step >= FamilyHouseStep.q13GoBath.index)
        FamilyHouseBeats.bathroomRoomId,
      if (step >= FamilyHouseStep.q15GoBedroom.index)
        FamilyHouseBeats.bedroomRoomId,
      if (home != null) ...HouseFloorPlanGraph.shortestPath(roomId, home),
    };
  }

  /// Doorways hidden/disabled in [roomId] during the current step.
  static Set<String> hiddenDoorways(FamilyHouseState s, String roomId) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return const {};
    final out = <String>{};
    if (roomId == FamilyHouseBeats.frontRoomId) {
      out.add('exit_to_town_map');
      final hideLivingDoor =
          (s.porchDoor == 'closed' && !isReturnRoute(s, roomId)) ||
          s.step.index < FamilyHouseStep.q8EnterLiving.index ||
          (s.step.index >= FamilyHouseStep.q14NeedTired.index &&
              s.step.index < FamilyHouseStep.q15CheckAbre.index);
      if (hideLivingDoor) {
        out.add('door_to_living');
      }
    }
    return out;
  }

  /// NPCs and poses/spots/held items in [roomId] for [s].
  static Map<String, NpcStageView> npcsForRoom(
    FamilyHouseState s,
    String roomId,
    TownPack pack,
  ) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return const {};
    final highlight = highlightTargetId(s, roomId);
    final guidedDoor = guidedDoorwayId(s, roomId, pack);
    final mamaPointTarget = guidedDoor ?? highlight;
    final mamaGuiding =
        guidedDoor != null && s.doorMode == HouseDoorMode.guided;
    final out = <String, NpcStageView>{};

    if (roomId == FamilyHouseBeats.frontRoomId) {
      final abuelaVisible =
          s.abuelaAt == 'porch' ||
          (s.abuelaAt == 'at_window' && s.porchShutters == 'open');
      final abuelaPoints =
          highlight != null &&
          !s.turnActive &&
          ((s.abuelaAt == 'porch' &&
                  (s.step == FamilyHouseStep.q3PickWater1 ||
                      s.step == FamilyHouseStep.q3PickWater2 ||
                      s.step == FamilyHouseStep.q4PickJuice ||
                      s.step == FamilyHouseStep.q5PickWater1 ||
                      s.step == FamilyHouseStep.q5WaterBig ||
                      s.step == FamilyHouseStep.q5TapSmall ||
                      s.step == FamilyHouseStep.q5PickWater2 ||
                      s.step == FamilyHouseStep.q5WaterSmall)) ||
              (s.abuelaAt == 'at_window' &&
                  (s.step == FamilyHouseStep.q7CloseWindow ||
                      s.step == FamilyHouseStep.q7OpenWindow ||
                      s.step == FamilyHouseStep.q7CloseWindowFinal)));
      final waveAbuela =
          s.step == FamilyHouseStep.q1MeetAbuela ||
          s.step == FamilyHouseStep.q7Goodbye ||
          s.step == FamilyHouseStep.q14AbuelaRests;
      final mamaCanPointAtHighlight =
          (!isCheckStepActive(s, roomId) || s.helpShown) &&
          highlight != null &&
          highlight != FamilyHouseBeats.companionMamaId &&
          !abuelaPoints;
      final mamaPoints = mamaGuiding || mamaCanPointAtHighlight;
      final mamaSpot =
          s.step == FamilyHouseStep.q2OpenDoor ||
              s.step == FamilyHouseStep.q2CloseDoor
          ? 'mama_crossing_spot'
          : mamaGuiding
          ? 'mama_door_spot'
          : (s.mamaSeatRoomId == roomId && s.mamaSeatId != null
                ? 'chair_mama_spot'
                : s.mamaFrontSpot);
      final mamaSeat = mamaGuiding
          ? null
          : (s.mamaSeatRoomId == roomId ? s.mamaSeatId : null);
      final mamaPose = s.step == FamilyHouseStep.q0SayMami
          ? (s.q00MicTutorialStarted && !s.turnModelPlaying
                ? 'kneeling_point'
                : 'waving')
          : (mamaPoints && mamaPointTarget != null ? 'pointing' : 'idle');
      out[FamilyHouseBeats.companionMamaId] = NpcStageView(
        npcId: FamilyHouseBeats.companionMamaId,
        spotId: mamaSpot,
        seatId: mamaSeat,
        pose: mamaPose,
        pointTargetId: mamaPose == 'pointing' ? mamaPointTarget : null,
      );
      if (abuelaVisible) {
        out[FamilyHouseBeats.guestAbuelaId] = NpcStageView(
          npcId: FamilyHouseBeats.guestAbuelaId,
          location: s.abuelaAt,
          spotId: s.abuelaAt == 'at_window'
              ? 'abuela_window_spot'
              : s.abuelaSpot,
          pose: waveAbuela
              ? 'waving'
              : (abuelaPoints
                    ? 'pointing'
                    : (s.abuelaHeldItemId != null ? 'kneeling' : 'idle')),
          pointTargetId: !waveAbuela && abuelaPoints ? highlight : null,
          backTurned: s.abuelaBackTurned,
          heldItemId: s.abuelaHeldItemId,
        );
      }
      final papaVisible = s.papaAt == 'at_window' && s.porchShutters == 'open';
      if (papaVisible) {
        out[FamilyHouseBeats.guestPapaId] = NpcStageView(
          npcId: FamilyHouseBeats.guestPapaId,
          location: 'at_window',
          spotId: 'abuela_window_spot',
          pose: s.step == FamilyHouseStep.q8GreetPapi ? 'waving' : 'idle',
        );
      }
    } else if (roomId == FamilyHouseBeats.livingRoomId) {
      final mamaLivingSeat = mamaGuiding
          ? null
          : (s.mamaSeatRoomId == roomId ? s.mamaSeatId : null);
      final mamaLivingSpot = mamaGuiding
          ? (HouseFloorPlanGraph.mamaGuideSpotIdFor(
                  roomId: roomId,
                  doorwayId: guidedDoor,
                ) ??
                'mama_spot')
          : switch (mamaLivingSeat) {
              'living_papa_sofa_seat' => 'papa_sofa_spot',
              'living_sofa_seat' => 'sofa_living_spot',
              'living_chair_seat' => 'chair_living_spot',
              _ =>
                s.step == FamilyHouseStep.q15GoBedroom
                    ? 'mama_guide_bedroom'
                    : 'mama_spot',
            };
      final papaPoints =
          !s.turnActive &&
          ((s.step == FamilyHouseStep.q11NeedMessy && s.helpShown) ||
              s.step == FamilyHouseStep.q11SitKidChair ||
              s.step == FamilyHouseStep.q11KidSofa);
      final mamaPoints =
          mamaGuiding ||
          (!papaPoints &&
              highlight != null &&
              (!isCheckStepActive(s, roomId) || s.helpShown));
      out[FamilyHouseBeats.companionMamaId] = NpcStageView(
        npcId: FamilyHouseBeats.companionMamaId,
        spotId: mamaLivingSpot,
        seatId: mamaLivingSeat,
        pose: mamaPoints && mamaPointTarget != null ? 'pointing' : 'idle',
        pointTargetId: mamaPoints ? mamaPointTarget : null,
      );
      var papaSpot = s.papaLivingSeatId != null
          ? 'papa_sofa_spot'
          : s.papaLivingSpot;
      var papaSeat = s.papaLivingSeatId;
      if (papaSpot == mamaLivingSpot ||
          ((papaSpot == 'papa_spot' || papaSpot == 'chair_living_spot') &&
              (mamaLivingSpot == 'papa_spot' ||
                  mamaLivingSpot == 'chair_living_spot'))) {
        papaSpot = mamaLivingSpot == 'papa_sofa_spot'
            ? 'papa_spot'
            : 'papa_sofa_spot';
        if (papaSpot != 'papa_sofa_spot') {
          papaSeat = null;
        }
      }
      if (papaSpot == 'papa_sofa_spot') papaSeat = 'living_papa_sofa_seat';
      out[FamilyHouseBeats.guestPapaId] = NpcStageView(
        npcId: FamilyHouseBeats.guestPapaId,
        spotId: papaSpot,
        seatId: papaSeat,
        pose: papaPoints && highlight != null ? 'pointing' : 'idle',
        pointTargetId: papaPoints ? highlight : null,
      );
    } else if (roomId == FamilyHouseBeats.kitchenRoomId) {
      final mamaCanPoint =
          !s.turnActive &&
          s.step == FamilyHouseStep.q9CheckAbuela &&
          s.helpShown &&
          highlight != null;
      final mamaPoints = mamaGuiding || mamaCanPoint;
      out[FamilyHouseBeats.companionMamaId] = NpcStageView(
        npcId: FamilyHouseBeats.companionMamaId,
        spotId: 'mama_spot',
        pose: mamaPoints && mamaPointTarget != null ? 'pointing' : 'idle',
        pointTargetId: mamaPoints ? mamaPointTarget : null,
      );
      if (s.abuelaAt == 'kitchen' ||
          (s.step.questNumber >= 8 && s.step.questNumber <= 13)) {
        final abuelaPoints =
            s.abuelaHeldItemId == null &&
            !s.turnActive &&
            (s.step == FamilyHouseStep.q9TakeGuineo ||
                (s.step == FamilyHouseStep.q10PickGuineo &&
                    s.heldItemId == null) ||
                (s.step == FamilyHouseStep.q13TakeEat &&
                    s.kitchenGuineo == 'offered' &&
                    s.heldItemId == null));
        out[FamilyHouseBeats.guestAbuelaId] = NpcStageView(
          npcId: FamilyHouseBeats.guestAbuelaId,
          spotId: s.abuelaKitchenSeated ? 'abuela_spot' : 'abuela_table_spot',
          seatId: s.abuelaKitchenSeated ? 'kitchen_abuela_seat' : null,
          pose: abuelaPoints ? 'pointing' : 'idle',
          pointTargetId: abuelaPoints ? 'ta_fh_kitchen_banana' : null,
          heldItemId: s.abuelaHeldItemId,
        );
      }
    } else if (roomId == FamilyHouseBeats.patioRoomId) {
      out[FamilyHouseBeats.companionMamaId] = NpcStageView(
        npcId: FamilyHouseBeats.companionMamaId,
        spotId: 'mama_spot',
        pose: mamaGuiding ? 'pointing' : 'idle',
        pointTargetId: mamaGuiding ? guidedDoor : null,
      );
      if (s.step.questNumber == 12) {
        final waveSofia =
            s.step == FamilyHouseStep.q12MeetSofia ||
            s.step == FamilyHouseStep.q12Goodbye;
        final ballCue = s.step == FamilyHouseStep.q12Ball3
            ? (s.q12Draw == 'GG'
                  ? 'ta_fh_patio_ball_small'
                  : 'ta_fh_patio_ball')
            : highlight;
        final invitation = s.step == FamilyHouseStep.q12WantPlay;
        final sofiaPoints =
            !s.turnActive &&
            (s.step == FamilyHouseStep.q12WaterFlowers ||
                ((s.step == FamilyHouseStep.q12Ball1 ||
                        s.step == FamilyHouseStep.q12Ball2) &&
                    s.helpShown) ||
                s.step == FamilyHouseStep.q12Ball3);
        out[FamilyHouseBeats.guestHermanaId] = NpcStageView(
          npcId: FamilyHouseBeats.guestHermanaId,
          spotId: 'hermana',
          pose: invitation
              ? 'invite'
              : waveSofia
              ? 'waving'
              : (sofiaPoints && ballCue != null ? 'pointing' : 'idle'),
          pointTargetId: !waveSofia && sofiaPoints ? ballCue : null,
          backTurned: s.hermanaBackTurned,
        );
      }
    } else if (roomId == FamilyHouseBeats.bathroomRoomId) {
      final mamaPoints =
          mamaGuiding ||
          (!s.turnActive &&
              (s.step == FamilyHouseStep.q13WashHands ||
                  (s.step == FamilyHouseStep.q15NeedMessySelf && s.helpShown)));
      out[FamilyHouseBeats.companionMamaId] = NpcStageView(
        npcId: FamilyHouseBeats.companionMamaId,
        spotId: 'mama_spot',
        pose: mamaPoints && mamaPointTarget != null ? 'pointing' : 'idle',
        pointTargetId: mamaPoints ? mamaPointTarget : null,
      );
    } else if (roomId == FamilyHouseBeats.bedroomRoomId) {
      final mamaPoints =
          mamaGuiding ||
          (!s.turnActive &&
              s.step == FamilyHouseStep.q15SleepBed &&
              s.bedroomBed != 'tucked_in');
      out[FamilyHouseBeats.companionMamaId] = NpcStageView(
        npcId: FamilyHouseBeats.companionMamaId,
        spotId: 'mama_spot',
        pose: mamaPoints && mamaPointTarget != null ? 'pointing' : 'idle',
        pointTargetId: mamaPoints ? mamaPointTarget : null,
      );
    }

    return out;
  }

  /// Dynamic prop states in [roomId] for [s].
  static Map<String, String> propStatesForRoom(
    FamilyHouseState s,
    String roomId,
  ) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return const {};
    return switch (roomId) {
      FamilyHouseBeats.frontRoomId => {
        'porch_v3_drinks': 'true',
        'porch_door': s.porchDoor,
        'porch_shutters': s.porchShutters,
        'porch_umbrella': s.porchUmbrella,
        'porch_chair_empty_glass': s.porchChairEmptyGlass,
        'porch_table_water': s.porchTableWater,
        'porch_table_juice': s.porchTableJuice,
        'plant_big_planter': s.plantBig,
        'plant_small_pot_1': s.plantSmall1,
        'plant_small_pot_2': s.plantSmall2,
      },
      FamilyHouseBeats.livingRoomId => {
        'living_empty_glass': s.livingEmptyGlass,
      },
      FamilyHouseBeats.kitchenRoomId => {
        'kitchen_guineo': s.kitchenGuineo,
        'kitchen_guineo_bunch': s.abuelaHeldItemId == 'item_banana'
            ? '0'
            : '${s.guineoBunch}',
      },
      FamilyHouseBeats.patioRoomId => {
        'patio_flowers': s.patioFlowers,
        'patio_ball_big': s.patioBallBig,
        'patio_ball_small': s.patioBallSmall,
        'patio_balls_swapped': '${s.patioBallsSwapped}',
      },
      FamilyHouseBeats.bathroomRoomId => {'bathroom_sink': s.bathroomSink},
      FamilyHouseBeats.bedroomRoomId => {'bedroom_bed': s.bedroomBed},
      _ => const {},
    };
  }

  /// Interactive target definitions for [roomId]; empty when yielded to free roam.
  static Map<String, RoomTarget> targetsForRoom(
    FamilyHouseState s,
    String roomId,
  ) {
    if (s.step == FamilyHouseStep.q15Done && !s.lapRunning) return const {};
    return switch (roomId) {
      FamilyHouseBeats.frontRoomId => const {
        'ta_fh_front_door': RoomTarget(RoomTargetKind.door, 'door_to_living'),
        'ta_fh_front_window': RoomTarget(RoomTargetKind.prop, 'porch_shutters'),
        'ta_fh_front_house': RoomTarget(
          RoomTargetKind.prop,
          'ta_fh_front_house',
        ),
        'ta_fh_front_water': RoomTarget(
          RoomTargetKind.prop,
          'porch_table_water',
          standSpotId: 'table_porch_spot',
        ),
        'ta_fh_front_juice': RoomTarget(
          RoomTargetKind.prop,
          'porch_table_juice',
          standSpotId: 'table_porch_spot',
        ),
        'ta_fh_front_chair': RoomTarget(
          RoomTargetKind.chair,
          'porch_chair_kid',
          standSpotId: 'chair_kid_spot',
        ),
        'ta_fh_front_chair_2': RoomTarget(
          RoomTargetKind.chair,
          'porch_chair_mama',
          standSpotId: 'chair_mama_spot',
        ),
        'porch_side_table': RoomTarget(
          RoomTargetKind.prop,
          'porch_side_table',
          standSpotId: 'table_porch_spot',
        ),
        'ta_fh_front_umbrella': RoomTarget(
          RoomTargetKind.prop,
          'porch_umbrella',
        ),
        'ta_fh_front_chair_empty_glass': RoomTarget(
          RoomTargetKind.prop,
          'porch_chair_empty_glass',
        ),
        'plant_big_planter': RoomTarget(
          RoomTargetKind.prop,
          'plant_big_planter',
        ),
        'plant_small_pot_1': RoomTarget(
          RoomTargetKind.prop,
          'plant_small_pot_1',
        ),
        'plant_small_pot_2': RoomTarget(
          RoomTargetKind.prop,
          'plant_small_pot_2',
        ),
        'plant_window_box': RoomTarget(RoomTargetKind.prop, 'plant_window_box'),
      },
      FamilyHouseBeats.livingRoomId => const {
        'ta_fh_living_chair': RoomTarget(
          RoomTargetKind.prop,
          'living_chair',
          standSpotId: 'chair_living_spot',
        ),
        'ta_fh_living_sofa': RoomTarget(
          RoomTargetKind.prop,
          'living_sofa',
          standSpotId: 'sofa_living_spot',
        ),
        'ta_fh_living_table': RoomTarget(
          RoomTargetKind.prop,
          'living_table',
          standSpotId: 'table_living_spot',
        ),
        'ta_fh_living_empty_glass': RoomTarget(
          RoomTargetKind.prop,
          'living_empty_glass',
        ),
      },
      FamilyHouseBeats.kitchenRoomId => const {
        'ta_fh_kitchen_banana': RoomTarget(
          RoomTargetKind.prop,
          'kitchen_guineo',
        ),
        'ta_fh_kitchen_table': RoomTarget(
          RoomTargetKind.prop,
          'kitchen_table',
          standSpotId: 'abuela_table_spot',
        ),
      },
      FamilyHouseBeats.patioRoomId => const {
        'ta_fh_patio_flower': RoomTarget(RoomTargetKind.prop, 'patio_flowers'),
        'ta_fh_patio_ball': RoomTarget(RoomTargetKind.prop, 'patio_ball_big'),
        'ta_fh_patio_ball_small': RoomTarget(
          RoomTargetKind.prop,
          'patio_ball_small',
        ),
      },
      FamilyHouseBeats.bathroomRoomId => const {
        'ta_fh_bathroom_sink': RoomTarget(RoomTargetKind.prop, 'bathroom_sink'),
      },
      FamilyHouseBeats.bedroomRoomId => const {
        'ta_fh_bedroom_bed': RoomTarget(
          RoomTargetKind.prop,
          'bedroom_bed',
          standSpotId: 'bed_bedroom_spot',
        ),
      },
      _ => const {},
    };
  }

  /// Room entry fallback replay line if the learner returns mid-step.
  static String? roomEntryPromptKey(FamilyHouseState s, String roomId) =>
      FamilyHouseBeats.promptLineForStep(s, roomId)?.lineKey;

  static bool awaitingChoiceQuestion(FamilyHouseState s) =>
      FamilyHouseTurnRunner.isChoice(s.step) &&
      !s.acceptingChoice &&
      (s.step != FamilyHouseStep.q6JuiceOffer || s.q06ChoseYes == null);

  /// Choice options when [s.step] is an `elige` step in [roomId].
  static bool hasChoiceDock(FamilyHouseState s, String roomId) {
    if (!s.acceptingChoice ||
        s.q06DeclineWalkPending ||
        (s.step == FamilyHouseStep.q6JuiceOffer && s.q06ChoseYes != null)) {
      return false;
    }
    return switch (s.step) {
      FamilyHouseStep.q6JuiceOffer => roomId == FamilyHouseBeats.frontRoomId,
      FamilyHouseStep.q9HungryChoice || FamilyHouseStep.q9AnotherGuineo =>
        roomId == FamilyHouseBeats.kitchenRoomId,
      FamilyHouseStep.q12WantPlay => roomId == FamilyHouseBeats.patioRoomId,
      _ => false,
    };
  }

  /// Whether a beat-completion-driven narration sequence, pause, or turn
  /// model playback is currently in flight and must not be interrupted by
  /// stray prop, chair, NPC, or doorway taps.
  static bool isNarrationProgressionInFlight(FamilyHouseState s) {
    if ((s.step == FamilyHouseStep.q14CheckVaso &&
            s.porchChairEmptyGlass == 'on_table') ||
        s.waitingForOpenPraise ||
        s.pendingRequest != null ||
        (s.step == FamilyHouseStep.q6JuiceOffer && s.q06ChoseYes == false) ||
        (FamilyHouseTurnRunner.isChoice(s.step) && !s.acceptingChoice) ||
        s.p3bFallbackPending ||
        (s.turnModelPlaying && !s.acceptingChoice) ||
        s.q06DeclineWalkPending ||
        (s.q13PostEatLinesPending && !s.turnActive) ||
        s.q14DuskPausePending) {
      return true;
    }
    if (s.step == FamilyHouseStep.q15SleepBed && s.bedroomBed == 'tucked_in') {
      return true;
    }
    if (!s.introSpokenForStep || s.turnActive) return false;
    return switch (s.step) {
      FamilyHouseStep.q0SayMami => true,
      FamilyHouseStep.q1MeetAbuela ||
      FamilyHouseStep.q2HowAreYou ||
      FamilyHouseStep.q5WaterSmall ||
      FamilyHouseStep.q6AskWater ||
      FamilyHouseStep.q7Goodbye ||
      FamilyHouseStep.q8GreetPapi ||
      FamilyHouseStep.q10GivePapaGuineo ||
      FamilyHouseStep.q12MeetSofia ||
      FamilyHouseStep.q12SofiaPlays ||
      FamilyHouseStep.q12Goodbye ||
      FamilyHouseStep.q13TakeEat ||
      FamilyHouseStep.q14HelloAbuela ||
      FamilyHouseStep.q14AbuelaRests => true,
      _ => false,
    };
  }

  /// Helper to clear a live turn if step moves unexpectedly.
  static void clearTurnFlags(FamilyHouseState s) {
    s.turnActive = false;
    s.turnAwaitingAutoReply = false;
    s.turnModelPlaying = false;
    s.turnMissCount = 0;
    s.turnRedirectUsed = false;
    s.modelHeardWritten = false;
    s.p3bFallbackPending = false;
    s.pendingMicOpenLineKey = null;
  }

  /// Resolves localized/gendered line via [FamilyHouseTurnRunner.lineKeyForSex].
  static String lineKey(RoomCtx c, String baseKey) =>
      FamilyHouseTurnRunner.lineKeyForSex(c, baseKey);
}
