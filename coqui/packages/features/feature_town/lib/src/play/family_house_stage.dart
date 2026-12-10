import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Pure view projections (NPCs, props, targets, cues, highlights, doors) for
/// [FamilyHouseScript] across all 6 rooms.
abstract final class FamilyHouseStage {
  static String? guidedDoorwayId(
    FamilyHouseState s,
    String roomId,
    TownPack pack,
  ) {
    if (s.doorMode != HouseDoorMode.guided || s.doorTargetRoomId == null) {
      return null;
    }
    final layout = pack.rooms[roomId];
    if (layout != null) {
      return HouseFloorPlanGraph.nextDoorwayId(layout, s.doorTargetRoomId!);
    }
    final path = HouseFloorPlanGraph.shortestPath(roomId, s.doorTargetRoomId!);
    if (path.isEmpty) return null;
    return HouseFloorPlanGraph.doorwayBetween(roomId, path.first);
  }

  /// Whether [s] is currently on an unhelped comprehension or need check step
  /// (where glow, pointing, and premature soft outlines must stay OFF).
  static bool isCheckStepActive(FamilyHouseState s, String roomId) {
    if (s.helpShown) {
      return s.step == FamilyHouseStep.q14PutGlassTable &&
          roomId == FamilyHouseBeats.frontRoomId;
    }
    return switch (s.step) {
      FamilyHouseStep.q4CheckBien ||
      FamilyHouseStep.q6NeedThirstWater ||
      FamilyHouseStep.q7CheckVentana ||
      FamilyHouseStep.q8CheckPuertaToca ||
      FamilyHouseStep.q8CheckHolaPapi ||
      FamilyHouseStep.q8CheckAbre ||
      FamilyHouseStep.q14NeedTired ||
      FamilyHouseStep.q14CheckCierra ||
      FamilyHouseStep.q14CheckCasa ||
      FamilyHouseStep.q14NeedThirstJuice ||
      FamilyHouseStep.q14CheckSilla ||
      FamilyHouseStep.q14CheckVaso ||
      FamilyHouseStep.q14PutGlassTable ||
      FamilyHouseStep.q14CheckSeSienta =>
        roomId == FamilyHouseBeats.frontRoomId,
      FamilyHouseStep.q9CheckAbuela ||
      FamilyHouseStep.q9CheckPorFavor ||
      FamilyHouseStep.q9CheckToma ||
      FamilyHouseStep.q9CheckGracias =>
        roomId == FamilyHouseBeats.kitchenRoomId,
      FamilyHouseStep.q10CheckDeNada ||
      FamilyHouseStep.q11NeedMessy => roomId == FamilyHouseBeats.livingRoomId,
      FamilyHouseStep.q12CheckSi ||
      FamilyHouseStep.q12CheckNo ||
      FamilyHouseStep.q12CheckBall1 ||
      FamilyHouseStep.q12CheckBall2 ||
      FamilyHouseStep.q12CheckAdios => roomId == FamilyHouseBeats.patioRoomId,
      FamilyHouseStep.q10GoFrontJuice =>
        roomId == FamilyHouseBeats.frontRoomId && s.heldItemId != 'item_juice',
      FamilyHouseStep.q12GoFrontWater =>
        roomId == FamilyHouseBeats.frontRoomId && s.heldItemId != 'item_water',
      FamilyHouseStep.q13NeedHungry =>
        roomId != FamilyHouseBeats.kitchenRoomId &&
            s.doorMode == HouseDoorMode.unhelped,
      FamilyHouseStep.q14GoFront =>
        roomId != FamilyHouseBeats.frontRoomId &&
            s.doorMode == HouseDoorMode.unhelped,
      FamilyHouseStep.q15NeedMessySelf =>
        roomId != FamilyHouseBeats.bathroomRoomId &&
            s.doorMode == HouseDoorMode.unhelped,
      _ => false,
    };
  }

  static const Duration _inRoomCheckDelay = Duration(seconds: 10); // non-motion

  /// Wait clock for checks (10s in-room, 8s cross-room) and 10s speech tutorials.
  static Duration? checkTimeout(
    FamilyHouseState s,
    String roomId, {
    WordPhase Function(String itemId)? phaseLookup,
  }) {
    if (s.doorMode == HouseDoorMode.unhelped &&
        s.doorTargetRoomId != null &&
        roomId != s.doorTargetRoomId) {
      return HouseDoorGuide.unhelpedTimeout;
    }
    if (s.step == FamilyHouseStep.q14PutGlassTable) return null;
    if (isCheckStepActive(s, roomId)) {
      return _inRoomCheckDelay;
    }
    switch (s.step) {
      case FamilyHouseStep.q0SayMami:
      case FamilyHouseStep.q0SayHola:
        return (roomId == FamilyHouseBeats.frontRoomId &&
                s.silentCount < 2 &&
                !s.bubblesForced)
            ? _inRoomCheckDelay
            : null;
      case FamilyHouseStep.q1SayHolaAbuela:
      case FamilyHouseStep.q2SayBien:
      case FamilyHouseStep.q3SayDeNada1:
      case FamilyHouseStep.q3SayDeNada2:
      case FamilyHouseStep.q4SayDeNada:
      case FamilyHouseStep.q6SayPorFavor1:
      case FamilyHouseStep.q6SayGracias1:
      case FamilyHouseStep.q6SayPorFavor2:
      case FamilyHouseStep.q6SayGracias2:
      case FamilyHouseStep.q7SayAdios:
        return (roomId == FamilyHouseBeats.frontRoomId && !s.bubblesForced)
            ? _inRoomCheckDelay
            : null;
      case FamilyHouseStep.q9SaySi:
      case FamilyHouseStep.q9SayNo:
        return (roomId == FamilyHouseBeats.kitchenRoomId && !s.bubblesForced)
            ? _inRoomCheckDelay
            : null;
      case FamilyHouseStep.q10SayDeNadaFinal:
        if (roomId == FamilyHouseBeats.livingRoomId &&
            !s.helpShown &&
            !s.bubblesForced) {
          return _inRoomCheckDelay;
        }
        return null;
      case FamilyHouseStep.q12SayHolaSofia:
        if (roomId == FamilyHouseBeats.patioRoomId &&
            !s.helpShown &&
            !s.bubblesForced) {
          return _inRoomCheckDelay;
        }
        return null;
      default:
        return null;
    }
  }

  static RoomNeedCue? activeNeedCue(FamilyHouseState s, String roomId) {
    switch (s.step) {
      case FamilyHouseStep.q1SayHolaAbuela:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestAbuelaId,
          icon: RoomNeedIcon.talk,
        );
      case FamilyHouseStep.q3PickWater1:
      case FamilyHouseStep.q3GiveAbuela1:
      case FamilyHouseStep.q3PickWater2:
      case FamilyHouseStep.q3GiveAbuela2:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestAbuelaId,
          icon: RoomNeedIcon.thirstWater,
        );
      case FamilyHouseStep.q4PickJuice:
      case FamilyHouseStep.q4GiveAbuela:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestAbuelaId,
          icon: RoomNeedIcon.thirstJuice,
        );
      case FamilyHouseStep.q4PickWaterMama:
      case FamilyHouseStep.q4GiveMamaWater:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.companionMamaId,
          icon: RoomNeedIcon.thirstWater,
        );
      case FamilyHouseStep.q4PickJuiceMama:
      case FamilyHouseStep.q4GiveMamaJuice:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.companionMamaId,
          icon: RoomNeedIcon.thirstJuice,
        );
      case FamilyHouseStep.q6NeedThirstWater:
        return const RoomNeedCue(
          targetId: 'player',
          icon: RoomNeedIcon.thirstWater,
        );
      case FamilyHouseStep.q6SayPorFavor1:
      case FamilyHouseStep.q6TakeJuice1:
      case FamilyHouseStep.q6SayPorFavor2:
      case FamilyHouseStep.q6TakeJuice2:
        return const RoomNeedCue(
          targetId: 'player',
          icon: RoomNeedIcon.thirstJuice,
        );
      case FamilyHouseStep.q7PickGlass:
      case FamilyHouseStep.q7PutGlass:
        return const RoomNeedCue(
          targetId: 'porch_chair_empty_glass',
          icon: RoomNeedIcon.messy,
        );
      case FamilyHouseStep.q8TapHouse:
      case FamilyHouseStep.q8CheckPuertaToca:
      case FamilyHouseStep.q8CheckAbre:
      case FamilyHouseStep.q8EnterLiving:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.hungry);
      case FamilyHouseStep.q8CheckHolaPapi:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestPapaId,
          icon: RoomNeedIcon.talk,
        );
      case FamilyHouseStep.q9EnterKitchen:
      case FamilyHouseStep.q9CheckAbuela:
      case FamilyHouseStep.q9SaySi:
      case FamilyHouseStep.q9CheckPorFavor:
      case FamilyHouseStep.q9CheckToma:
      case FamilyHouseStep.q9CheckGracias:
      case FamilyHouseStep.q9EatGuineo:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.hungry);
      case FamilyHouseStep.q10GivePapaGuineo:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestPapaId,
          icon: RoomNeedIcon.hungry,
        );
      case FamilyHouseStep.q10GoFrontJuice:
      case FamilyHouseStep.q10GivePapaJuice:
        return roomId == FamilyHouseBeats.livingRoomId
            ? const RoomNeedCue(
                targetId: FamilyHouseBeats.guestPapaId,
                icon: RoomNeedIcon.thirstGrey,
              )
            : null;
      case FamilyHouseStep.q11NeedMessy:
        return const RoomNeedCue(
          targetId: 'living_empty_glass',
          icon: RoomNeedIcon.messy,
        );
      case FamilyHouseStep.q11SitKidChair:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.tired);
      case FamilyHouseStep.q11MamaChair:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.companionMamaId,
          icon: RoomNeedIcon.tired,
        );
      case FamilyHouseStep.q12SayHolaSofia:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestHermanaId,
          icon: RoomNeedIcon.talk,
        );
      case FamilyHouseStep.q12CheckSi:
      case FamilyHouseStep.q12WaterFlowers:
        return const RoomNeedCue(
          targetId: 'patio_flowers',
          icon: RoomNeedIcon.thirstWater,
        );
      case FamilyHouseStep.q13GoBath:
      case FamilyHouseStep.q13WashHands:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.messy);
      case FamilyHouseStep.q13NeedHungry:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.hungry);
      case FamilyHouseStep.q14NeedTired:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.tired);
      case FamilyHouseStep.q14NeedThirstJuice:
        return const RoomNeedCue(
          targetId: FamilyHouseBeats.guestAbuelaId,
          icon: RoomNeedIcon.thirstJuice,
        );
      case FamilyHouseStep.q15NeedMessySelf:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.messy);
      case FamilyHouseStep.q15GoBedroom:
      case FamilyHouseStep.q15SleepBed:
        return const RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.tired);
      default:
        return null;
    }
  }

  static String? highlightTargetId(FamilyHouseState s, String roomId) {
    if (s.pointedTargetId != null) return s.pointedTargetId;
    if (isCheckStepActive(s, roomId) && !s.helpShown) return null;
    switch (s.step) {
      case FamilyHouseStep.q1TapDoor:
        return 'ta_fh_front_door';
      case FamilyHouseStep.q1TapWindow:
      case FamilyHouseStep.q1TapWindowAgain:
        return 'ta_fh_front_window';
      case FamilyHouseStep.q1SayHolaAbuela:
        return FamilyHouseBeats.guestAbuelaId;
      case FamilyHouseStep.q2OpenDoor:
        return 'ta_fh_front_door';
      case FamilyHouseStep.q3PickWater1:
      case FamilyHouseStep.q3PickWater2:
        return 'ta_fh_front_water';
      case FamilyHouseStep.q3GiveAbuela1:
      case FamilyHouseStep.q3GiveAbuela2:
        return FamilyHouseBeats.guestAbuelaId;
      case FamilyHouseStep.q4PickJuice:
        return 'ta_fh_front_juice';
      case FamilyHouseStep.q4GiveAbuela:
        return FamilyHouseBeats.guestAbuelaId;
      case FamilyHouseStep.q4PickWaterMama:
        return 'ta_fh_front_water';
      case FamilyHouseStep.q4GiveMamaWater:
        return FamilyHouseBeats.companionMamaId;
      case FamilyHouseStep.q4PickJuiceMama:
        return 'ta_fh_front_juice';
      case FamilyHouseStep.q4GiveMamaJuice:
        return FamilyHouseBeats.companionMamaId;
      case FamilyHouseStep.q5PickWater1:
      case FamilyHouseStep.q5PickWater2:
        return 'ta_fh_front_water';
      case FamilyHouseStep.q5WaterBig:
        return 'plant_big_planter';
      case FamilyHouseStep.q5TapSmall:
      case FamilyHouseStep.q5WaterSmall:
        return 'plant_small_pot_1';
      case FamilyHouseStep.q6NeedThirstWater:
        if (!s.helpShown) return null;
        return s.mamaHeldItemId == 'item_water'
            ? FamilyHouseBeats.companionMamaId
            : 'ta_fh_front_water';
      case FamilyHouseStep.q6TakeJuice1:
      case FamilyHouseStep.q6TakeJuice2:
        return FamilyHouseBeats.companionMamaId;
      case FamilyHouseStep.q7PickGlass:
        return 'ta_fh_front_chair_empty_glass';
      case FamilyHouseStep.q7PutGlass:
        return 'porch_side_table';
      case FamilyHouseStep.q7CheckVentana:
        return s.helpShown ? 'ta_fh_front_window' : null;
      case FamilyHouseStep.q7CloseWindow1:
      case FamilyHouseStep.q7CloseWindow2:
      case FamilyHouseStep.q7CloseWindowFinal:
        return 'ta_fh_front_window';
      case FamilyHouseStep.q7OpenWindow1:
      case FamilyHouseStep.q7OpenWindow2:
        return null;
      case FamilyHouseStep.q8TapHouse:
        return 'ta_fh_front_house';
      case FamilyHouseStep.q8CheckPuertaToca:
      case FamilyHouseStep.q8CheckAbre:
        return s.helpShown ? 'ta_fh_front_door' : null;
      case FamilyHouseStep.q9CheckAbuela:
        return s.helpShown ? FamilyHouseBeats.guestAbuelaId : null;
      case FamilyHouseStep.q9CheckToma:
        return s.helpShown ? 'ta_fh_kitchen_banana' : null;
      case FamilyHouseStep.q9EatGuineo:
        return RoomHighlight.heldItem;
      case FamilyHouseStep.q10PickGuineo:
        return 'ta_fh_kitchen_banana';
      case FamilyHouseStep.q10GoFrontJuice:
        return (roomId == FamilyHouseBeats.frontRoomId && s.helpShown)
            ? 'ta_fh_front_juice'
            : null;
      case FamilyHouseStep.q11NeedMessy:
        if (!s.helpShown) return null;
        return s.heldItemId == 'item_drinking_glass'
            ? 'ta_fh_living_table'
            : 'ta_fh_living_empty_glass';
      case FamilyHouseStep.q11SitKidChair:
      case FamilyHouseStep.q11MamaChair:
        return 'ta_fh_living_chair';
      case FamilyHouseStep.q11KidSofa:
        return 'ta_fh_living_sofa';
      case FamilyHouseStep.q12GoFrontWater:
        return (roomId == FamilyHouseBeats.frontRoomId && s.helpShown)
            ? 'ta_fh_front_water'
            : null;
      case FamilyHouseStep.q12CheckBall1:
        if (!s.helpShown) return null;
        return s.q12SwapSmallFirst
            ? 'ta_fh_patio_ball_small'
            : 'ta_fh_patio_ball';
      case FamilyHouseStep.q12CheckBall2:
        if (!s.helpShown) return null;
        return s.q12SwapSmallFirst
            ? 'ta_fh_patio_ball'
            : 'ta_fh_patio_ball_small';
      case FamilyHouseStep.q13WashHands:
        return 'ta_fh_bathroom_sink';
      case FamilyHouseStep.q14NeedTired:
        return s.helpShown ? 'ta_fh_front_chair' : null;
      case FamilyHouseStep.q14CheckCierra:
        return s.helpShown ? 'ta_fh_front_door' : null;
      case FamilyHouseStep.q14CheckCasa:
        return s.helpShown ? 'ta_fh_front_house' : null;
      case FamilyHouseStep.q14NeedThirstJuice:
        return s.helpShown ? 'ta_fh_front_juice' : null;
      case FamilyHouseStep.q14CheckSilla:
        return s.helpShown ? 'ta_fh_front_chair_2' : null;
      case FamilyHouseStep.q14CheckVaso:
        return s.helpShown ? 'ta_fh_front_chair_empty_glass' : null;
      case FamilyHouseStep.q14CheckSeSienta:
        return s.helpShown ? 'ta_fh_front_chair' : null;
      case FamilyHouseStep.q15SleepBed:
        return 'ta_fh_bedroom_bed';
      default:
        return null;
    }
  }

  static Set<String> softOutlineTargetIds(FamilyHouseState s, String roomId) {
    if (s.heldItemId == null) return const {};
    return switch ((s.step, roomId)) {
      (FamilyHouseStep.q10GivePapaGuineo, FamilyHouseBeats.livingRoomId) =>
        const {FamilyHouseBeats.guestPapaId},
      (FamilyHouseStep.q10GivePapaJuice, FamilyHouseBeats.livingRoomId) =>
        const {FamilyHouseBeats.guestPapaId},
      (FamilyHouseStep.q11NeedMessy, FamilyHouseBeats.livingRoomId) => const {
        'ta_fh_living_table',
      },
      (FamilyHouseStep.q12WaterFlowers, FamilyHouseBeats.patioRoomId) => const {
        'ta_fh_patio_flower',
      },
      (FamilyHouseStep.q14PutGlassTable, FamilyHouseBeats.frontRoomId) =>
        const {'porch_side_table'},
      _ => const {},
    };
  }

  static Map<String, NpcStageView> npcsForRoom(
    FamilyHouseState s,
    String roomId,
    TownPack pack,
  ) {
    final highlight = highlightTargetId(s, roomId);
    final guidedDoor = guidedDoorwayId(s, roomId, pack);
    final mamaPointTarget = guidedDoor ?? highlight;
    final mamaGuiding =
        guidedDoor != null && s.doorMode == HouseDoorMode.guided;

    switch (roomId) {
      case FamilyHouseBeats.frontRoomId:
        final mamaPoints =
            mamaGuiding ||
            (!isCheckStepActive(s, roomId) || s.helpShown) &&
                highlight != null &&
                (s.step != FamilyHouseStep.q7CloseWindow1 &&
                    s.step != FamilyHouseStep.q7CloseWindow2 &&
                    s.step != FamilyHouseStep.q5WaterBig &&
                    s.step != FamilyHouseStep.q5TapSmall &&
                    s.step != FamilyHouseStep.q5WaterSmall);
        final mamaSpot = mamaGuiding
            ? 'mama_door_spot'
            : (s.mamaSeatRoomId == roomId && s.mamaSeatId != null
                  ? 'chair_mama_spot'
                  : s.mamaFrontSpot);
        final mamaPose =
            s.step == FamilyHouseStep.q0SayMami ||
                s.step == FamilyHouseStep.q0SayHola
            ? 'kneeling_point'
            : (mamaPoints && mamaPointTarget != null ? 'pointing' : 'idle');

        final abuelaVisible =
            s.abuelaAt == 'porch' ||
            (s.abuelaAt == 'at_window' && s.porchShutters == 'open');
        final abuelaPoints =
            s.abuelaAt == 'porch' &&
                (s.step == FamilyHouseStep.q5WaterBig ||
                    s.step == FamilyHouseStep.q5TapSmall ||
                    s.step == FamilyHouseStep.q5WaterSmall) ||
            (s.abuelaAt == 'at_window' &&
                (s.step == FamilyHouseStep.q7CloseWindow1 ||
                    s.step == FamilyHouseStep.q7CloseWindow2));

        final papaVisible =
            s.papaAt == 'at_window' && s.porchShutters == 'open';
        return {
          FamilyHouseBeats.companionMamaId: NpcStageView(
            npcId: FamilyHouseBeats.companionMamaId,
            spotId: mamaSpot,
            seatId: s.mamaSeatRoomId == roomId ? s.mamaSeatId : null,
            pose: mamaPose,
            pointTargetId: mamaPose == 'pointing' ? mamaPointTarget : null,
            heldItemId: s.mamaHeldItemId,
          ),
          FamilyHouseBeats.guestAbuelaId: NpcStageView(
            npcId: FamilyHouseBeats.guestAbuelaId,
            visible: abuelaVisible,
            location: s.abuelaAt,
            spotId: s.abuelaAt == 'at_window'
                ? 'abuela_window_spot'
                : s.abuelaSpot,
            pose: abuelaPoints ? 'pointing' : 'idle',
            pointTargetId: abuelaPoints ? highlight : null,
            backTurned: s.abuelaBackTurned,
          ),
          if (papaVisible)
            FamilyHouseBeats.guestPapaId: const NpcStageView(
              npcId: FamilyHouseBeats.guestPapaId,
              visible: true,
              location: 'at_window',
              spotId: 'abuela_window_spot',
            ),
        };
      case FamilyHouseBeats.livingRoomId:
        final mamaSpot = mamaGuiding
            ? (HouseFloorPlanGraph.mamaGuideSpotIdFor(
                    roomId: roomId,
                    doorwayId: guidedDoor,
                  ) ??
                  'mama_spot')
            : (s.mamaSeatRoomId == roomId && s.mamaSeatId != null
                  ? 'chair_living_spot'
                  : 'mama_spot');
        final papaPoints =
            (s.step == FamilyHouseStep.q11NeedMessy && s.helpShown) ||
            s.step == FamilyHouseStep.q11SitKidChair ||
            s.step == FamilyHouseStep.q11KidSofa;
        return {
          FamilyHouseBeats.companionMamaId: NpcStageView(
            npcId: FamilyHouseBeats.companionMamaId,
            spotId: mamaSpot,
            seatId: s.mamaSeatRoomId == roomId ? s.mamaSeatId : null,
            pose: mamaGuiding ? 'pointing' : 'idle',
            pointTargetId: mamaGuiding ? guidedDoor : null,
          ),
          FamilyHouseBeats.guestPapaId: NpcStageView(
            npcId: FamilyHouseBeats.guestPapaId,
            visible: true,
            location: 'living',
            spotId: s.papaLivingSpot,
            seatId:
                s.papaLivingSpot == 'chair_living_spot' &&
                    s.quest >= 10 &&
                    !papaPoints &&
                    s.step != FamilyHouseStep.q11MamaChair &&
                    s.playerSeatId != 'living_chair_seat' &&
                    s.mamaSeatId != 'living_chair_seat'
                ? 'living_chair_seat'
                : null,
            pose: papaPoints ? 'pointing' : 'idle',
            pointTargetId: papaPoints ? highlight : null,
          ),
        };
      case FamilyHouseBeats.kitchenRoomId:
        final abuelaPoints =
            s.step == FamilyHouseStep.q9SaySi ||
            (s.step == FamilyHouseStep.q9CheckToma && s.helpShown) ||
            s.step == FamilyHouseStep.q10PickGuineo;
        return {
          FamilyHouseBeats.companionMamaId: NpcStageView(
            npcId: FamilyHouseBeats.companionMamaId,
            spotId: 'mama_spot',
            pose: mamaGuiding ? 'pointing' : 'idle',
            pointTargetId: mamaGuiding ? guidedDoor : null,
          ),
          FamilyHouseBeats.guestAbuelaId: NpcStageView(
            npcId: FamilyHouseBeats.guestAbuelaId,
            visible: true,
            location: 'kitchen',
            spotId: 'abuela_spot',
            pose: abuelaPoints ? 'pointing' : 'idle',
            pointTargetId: abuelaPoints ? 'ta_fh_kitchen_banana' : null,
            heldItemId: s.abuelaHeldItemId,
          ),
        };
      case FamilyHouseBeats.patioRoomId:
        final hermanaPoints =
            (s.step == FamilyHouseStep.q12CheckSi && s.helpShown) ||
            ((s.step == FamilyHouseStep.q12CheckBall1 ||
                    s.step == FamilyHouseStep.q12CheckBall2) &&
                s.helpShown);
        return {
          FamilyHouseBeats.companionMamaId: NpcStageView(
            npcId: FamilyHouseBeats.companionMamaId,
            spotId: 'mama_spot',
            pose: mamaGuiding ? 'pointing' : 'idle',
            pointTargetId: mamaGuiding ? guidedDoor : null,
          ),
          FamilyHouseBeats.guestHermanaId: NpcStageView(
            npcId: FamilyHouseBeats.guestHermanaId,
            visible: true,
            location: 'patio',
            spotId: 'hermana',
            pose: hermanaPoints ? 'pointing' : 'idle',
            pointTargetId: hermanaPoints ? highlight : null,
            backTurned: s.hermanaBackTurned,
          ),
        };
      case FamilyHouseBeats.bathroomRoomId:
        final mamaPoints =
            mamaGuiding || s.step == FamilyHouseStep.q13WashHands;
        return {
          FamilyHouseBeats.companionMamaId: NpcStageView(
            npcId: FamilyHouseBeats.companionMamaId,
            spotId: 'mama_spot',
            pose: mamaPoints ? 'pointing' : 'idle',
            pointTargetId: mamaPoints ? (guidedDoor ?? highlight) : null,
          ),
        };
      case FamilyHouseBeats.bedroomRoomId:
        if (s.quest < 15) return const {};
        final mamaPoints = mamaGuiding || s.step == FamilyHouseStep.q15SleepBed;
        return {
          FamilyHouseBeats.companionMamaId: NpcStageView(
            npcId: FamilyHouseBeats.companionMamaId,
            spotId: 'mama_spot',
            pose: mamaPoints ? 'pointing' : 'idle',
            pointTargetId: mamaPoints ? (guidedDoor ?? highlight) : null,
          ),
        };
      default:
        return const {};
    }
  }

  static Map<String, String> propStatesForRoom(
    FamilyHouseState s,
    String roomId,
  ) {
    final kidSeat = s.playerSeatRoomId == roomId ? s.playerSeatId : null;
    final mamaSeat = s.mamaSeatRoomId == roomId ? s.mamaSeatId : null;
    return switch (roomId) {
      FamilyHouseBeats.frontRoomId => {
        'porch_v3_drinks': 'true',
        'porch_water_bottle': 'hidden',
        'porch_door': s.porchDoor,
        'porch_shutters': s.porchShutters,
        'porch_umbrella': s.porchUmbrella,
        'porch_chair_empty_glass': s.porchChairEmptyGlass,
        'plant_big_planter': s.plantBig,
        'plant_small_pot_1': s.plantSmall1,
        'plant_small_pot_2': s.plantSmall2,
        'plant_window_box': 'blooming',
        'porch_chair_kid': kidSeat == 'porch_chair_kid' ? 'occupied' : 'vacant',
        'porch_chair_mama':
            mamaSeat == 'porch_chair_mama' || kidSeat == 'porch_chair_mama'
            ? 'occupied'
            : 'vacant',
      },
      FamilyHouseBeats.livingRoomId => {
        'living_empty_glass': s.livingEmptyGlass,
        'living_chair_seat':
            kidSeat == 'living_chair_seat' || mamaSeat == 'living_chair_seat'
            ? 'occupied'
            : 'vacant',
        'living_sofa_seat': kidSeat == 'living_sofa_seat'
            ? 'occupied'
            : 'vacant',
      },
      FamilyHouseBeats.kitchenRoomId => {'kitchen_guineo': s.kitchenGuineo},
      FamilyHouseBeats.patioRoomId => {
        'patio_flowers': s.patioFlowers,
        'patio_ball_big': s.patioBallBig,
        'patio_ball_small': s.patioBallSmall,
        'patio_balls_swapped': s.q12SwapSmallFirst ? 'true' : 'false',
      },
      FamilyHouseBeats.bathroomRoomId => {'bathroom_sink': s.bathroomSink},
      FamilyHouseBeats.bedroomRoomId => {'bedroom_bed': s.bedroomBed},
      _ => const {},
    };
  }

  static Map<String, RoomTarget> targetsForRoom(
    String roomId,
  ) => switch (roomId) {
    FamilyHouseBeats.frontRoomId => const {
      'ta_fh_front_door': RoomTarget(RoomTargetKind.door, 'door_to_living'),
      'ta_fh_front_window': RoomTarget(RoomTargetKind.prop, 'porch_shutters'),
      'ta_fh_front_house': RoomTarget(RoomTargetKind.prop, 'ta_fh_front_house'),
      'ta_fh_front_water': RoomTarget(
        RoomTargetKind.prop,
        'porch_water_glass_full',
      ),
      'ta_fh_front_juice': RoomTarget(
        RoomTargetKind.prop,
        'porch_juice_glass_full',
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
      'porch_side_table': RoomTarget(RoomTargetKind.prop, 'porch_side_table'),
      'ta_fh_front_umbrella': RoomTarget(RoomTargetKind.prop, 'porch_umbrella'),
      'ta_fh_front_chair_empty_glass': RoomTarget(
        RoomTargetKind.prop,
        'porch_chair_empty_glass',
      ),
      'plant_big_planter': RoomTarget(RoomTargetKind.prop, 'plant_big_planter'),
      'plant_small_pot_1': RoomTarget(RoomTargetKind.prop, 'plant_small_pot_1'),
      'plant_small_pot_2': RoomTarget(RoomTargetKind.prop, 'plant_small_pot_2'),
      'plant_window_box': RoomTarget(RoomTargetKind.prop, 'plant_window_box'),
    },
    FamilyHouseBeats.livingRoomId => const {
      'ta_fh_living_chair': RoomTarget(
        RoomTargetKind.chair,
        'living_chair_seat',
        standSpotId: 'chair_living_spot',
      ),
      'ta_fh_living_sofa': RoomTarget(
        RoomTargetKind.chair,
        'living_sofa_seat',
        standSpotId: 'sofa_living_spot',
      ),
      'ta_fh_living_table': RoomTarget(
        RoomTargetKind.prop,
        'ta_fh_living_table',
      ),
      'ta_fh_living_empty_glass': RoomTarget(
        RoomTargetKind.prop,
        'living_empty_glass',
      ),
    },
    FamilyHouseBeats.kitchenRoomId => const {
      'ta_fh_kitchen_banana': RoomTarget(RoomTargetKind.prop, 'kitchen_guineo'),
      'ta_fh_kitchen_table': RoomTarget(
        RoomTargetKind.prop,
        'ta_fh_kitchen_table',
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
        RoomTargetKind.chair,
        'bedroom_bed_seat',
        standSpotId: 'bed',
      ),
    },
    _ => const {},
  };

  static Set<String> hiddenDoorways(FamilyHouseState s, String roomId) {
    final out = <String>{'exit_to_town_map'};
    if (roomId == FamilyHouseBeats.frontRoomId &&
        (s.quest < 8 || (s.quest == 8 && s.porchDoor == 'closed')) &&
        s.step != FamilyHouseStep.q8EnterLiving) {
      out.add('door_to_living');
    }
    return out;
  }
}
