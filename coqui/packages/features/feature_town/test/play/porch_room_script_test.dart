import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart' show CharacterSex;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _P = PorchRoomScript;

/// Records what the script asks of its host.
class _Ctx implements RoomCtx {
  final List<String> said = [];
  final List<String> finished = [];
  final List<String> doors = [];

  /// Everything said since the last call.
  List<String> take() {
    final out = List.of(said);
    said.clear();
    return out;
  }

  /// Lines the pretend pack has; `hasLine` answers from this set.
  final Set<String> have = {};

  /// `speaker:key` of every line said with `asksForAction`.
  final List<String> asked = [];

  final HouseLoopSave _houseSave = HouseLoopSave();

  @override
  bool hasLine(String lineKey) => have.contains(lineKey);
  @override
  void say(
    String lineKey, {
    String? speakerId,
    bool asksForAction = false,
    bool recordOnComplete = true,
  }) {
    said.add('$speakerId:$lineKey');
    if (asksForAction) asked.add('$speakerId:$lineKey');
  }

  @override
  WordPhase wordPhase(String itemId) => WordPhase.fresh;
  @override
  bool openForSpeaking(String itemId) => false;
  @override
  int mouthAttempts(String itemId) => 0;
  @override
  int mouthCorrect(String itemId) => 0;
  @override
  bool get speaksInStories => true;
  @override
  bool get isQuietMode => false;
  @override
  bool get isSpeechAvailable => true;
  @override
  void gradeMouth(String itemId, {required bool ok}) {}
  @override
  void sayUnrecognized(String speakerId) {}
  @override
  void playNeutralTone() {}
  @override
  void playRightTone() {}
  @override
  void resetReportedQuests() {}
  @override
  void taught(String itemId) {}
  @override
  void metContext(String itemId, {bool hear = true}) {}
  @override
  void heardInLine(String itemId) {}
  @override
  void sleepAtHome() {}
  @override
  void checked(String itemId, {required bool passed, bool spoken = false}) {}
  @override
  void cancelCheckForQuest(String itemId) {}
  @override
  HouseLoopSave get houseSave => _houseSave;
  @override
  CharacterSex get learnerSex => CharacterSex.male;

  @override
  void done(String questId) => finished.add(questId);
  @override
  void enterDoor(String doorwayId) => doors.add(doorwayId);
  @override
  Future<bool?> ask(String promptKey) async => null;
  @override
  RoomWorld get world => RoomWorld(pack: FakeTownPack());
}

void _callAbuela(_P s, _Ctx c) {
  s.onTapProp(c, _P.shuttersFixtureId);
  s.onTapDoor(c, _P.livingDoorwayId);
}

/// Pours the bottle into the glass and swaps to the full glass.
void _fillAndTakeGlass(_P s, _Ctx c) {
  s.onTapProp(c, _P.waterBottleId);
  s.onTapProp(c, _P.waterGlassId);
  s.onTapProp(c, _P.waterGlassId);
}

/// Plays up to the last step of the second quest: sitting down.
void _serveEveryone(_P s, _Ctx c) {
  _callAbuela(s, c);
  _fillAndTakeGlass(s, c);
  s.onDrinkHeld(c);
  s.onTapProp(c, _P.mamaJuiceId);
  s.onTapNpc(c, _P.companionMamaId);
  _fillAndTakeGlass(s, c);
  s.onTapNpc(c, _P.guestAbuelaId);
}

void _thirst(_P s, _Ctx c) {
  _serveEveryone(s, c);
  s.onTapChair(c, _P.kidChairFixtureId);
}

String? _mamaSpot(_P s) => s.npcs[_P.companionMamaId]!.spotId;

bool _isDone(_P s, String id) => s.quests.any((q) => q.id == id && q.isDone);

void main() {
  late _P s;
  late _Ctx c;
  setUp(() {
    s = _P();
    c = _Ctx();
  });

  test('the script is offered only to the A1 porch with its signs', () {
    final pack = FakeTownPack(signs: const {'quest_fh_front_call_abuela': 'x'});
    expect(_P.forRoom(_P.porchRoomId, pack, isA1KidMode: true), isNotNull);
    expect(_P.forRoom(_P.porchRoomId, pack, isA1KidMode: false), isNull);
    expect(_P.forRoom('family_house_living', pack, isA1KidMode: true), isNull);
    expect(
      _P.forRoom(_P.porchRoomId, FakeTownPack(), isA1KidMode: true),
      isNull,
    );
    expect(s.roomId, _P.porchRoomId);
    expect(s.companionId, _P.companionMamaId);
  });

  group('quests', () {
    test('1: open the shutters, then the door', () {
      s.onEnter(c);
      expect(c.take(), ['mama:enter_porch']);
      expect(s.quests.map((q) => q.id), [_P.questCallAbuelaId]);

      expect(s.onTapProp(c, _P.shuttersFixtureId), isTrue);
      expect(c.take(), ['abuela:abuela_at_door']);
      expect(s.quests.single.stepsDone, 2);
      expect(s.quests.single.stepsTotal, 3);
      expect(s.npcs[_P.guestAbuelaId]!.spotId, _P.abuelaWindowSpotId);
      expect(s.npcs[_P.guestAbuelaId]!.visible, isTrue);

      expect(s.onTapDoor(c, _P.livingDoorwayId), isTrue);
      expect(c.take(), ['abuela:water_offer']);
      expect(c.finished, [_P.questCallAbuelaId]);
      expect(s.npcs[_P.guestAbuelaId]!.spotId, _P.abuelaSpotId);
      expect(s.npcs[_P.guestAbuelaId]!.wants, 'item_drinking_glass');
      expect(s.npcs[_P.companionMamaId]!.wants, 'item_juice');
      expect(s.propStates[_P.doorFixtureId], 'open');
      expect(c.doors, isEmpty);
    });

    test('2: everyone drinks, the kid sits, Abuela invites them inside', () {
      _serveEveryone(s, c);
      expect(c.finished, [_P.questCallAbuelaId]);
      expect(s.quests.last.stepsDone, 3);
      c.take();

      expect(s.onTapChair(c, _P.kidChairFixtureId), isTrue);
      expect(c.take(), [
        'mama:mama_cheers_chair',
        'abuela:abuela_invites_inside',
      ]);
      expect(c.finished.last, _P.questEveryoneThirstyId);
      expect(s.quests, hasLength(6));
      expect(s.playerSeatId, _P.kidChairFixtureId);
      expect(s.propStates[_P.shuttersFixtureId], 'closed');
      expect(s.npcs[_P.guestAbuelaId]!.location, 'at_window');
      expect(s.npcs[_P.guestAbuelaId]!.visible, isFalse);
    });

    test('3: four plants, with a refill from Abuela', () {
      _thirst(s, c);
      s.onTapProp(c, _P.waterBottleId);
      expect(s.onTapProp(c, _P.plantWindowBoxId), isTrue);
      expect(c.take().last, 'abuela:water_plant_1');
      expect(s.heldItem!.poursLeft, 0);
      expect(s.onTapProp(c, _P.plantBigPlanterId), isFalse);
      expect(c.take(), ['abuela:bottle_refill_offer']);

      s.onTapProp(c, _P.shuttersFixtureId);
      expect(s.npcs[_P.guestAbuelaId]!.wants, 'item_water');
      c.take();
      expect(s.onTapNpc(c, _P.guestAbuelaId), isTrue);
      expect(c.take(), ['abuela:bottle_refilled']);
      expect(s.heldItem!.poursLeft, 3);

      s.onTapProp(c, _P.plantBigPlanterId);
      s.onTapProp(c, _P.plantSmallPot1Id);
      c.take();
      s.onTapProp(c, _P.plantSmallPot2Id);
      expect(c.take(), [
        'abuela:water_plant_4',
        'mama:all_plants_watered_mama',
      ]);
      expect(c.finished.last, _P.questThirstyPlantsId);
    });

    test('3: plants watered early count as soon as quest 2 ends', () {
      s.onTapProp(c, _P.waterBottleId);
      for (final plant in _P.plantIds.take(3)) {
        s.onTapProp(c, plant);
      }
      s.onTapProp(c, _P.shuttersFixtureId);
      s.onTapNpc(c, _P.guestAbuelaId);
      s.onTapProp(c, _P.plantIds.last);
      s.onPutDownHeld(c);
      s.onTapProp(c, _P.shuttersFixtureId);
      expect(c.finished, isEmpty);
      _thirst(s, c);
      expect(
        c.finished,
        containsAllInOrder([
          _P.questEveryoneThirstyId,
          _P.questThirstyPlantsId,
        ]),
      );
    });

    test('4: steal the juice, drink it, and Mamá spots the moustache', () {
      _thirst(s, c);
      c.take();
      expect(s.onTapProp(c, _P.mamaJuiceId), isFalse);
      expect(c.take(), ['mama:mama_catches_alert']);
      expect(s.npcs[_P.companionMamaId]!.pose, 'scolding_warm');
      expect(s.heldItem, isNull);

      s.onIdle(c);
      expect(_mamaSpot(s), _P.mamaFlowersSpotId);
      expect(s.onTapProp(c, _P.mamaJuiceId), isTrue);
      expect(s.heldItem!.canDrink, isTrue);
      expect(s.onTapSelf(c), isTrue);
      expect(s.playerCosmetics, {_P.cosmeticJuiceMoustache});
      expect(s.heldItem!.liquidId, isNull);
      expect(s.onPutDownHeld(c), isTrue);
      s.onIdle(c);
      expect(_isDone(s, _P.questMamaJuicePrankId), isFalse);
      c.take();

      s.onIdle(c);
      expect(_mamaSpot(s), _P.chairMamaSpotId);
      expect(c.take(), ['mama:mama_spots_moustache']);
      expect(s.npcs[_P.companionMamaId]!.pose, 'laughing');
      expect(c.finished.last, _P.questMamaJuicePrankId);
    });

    test('4: Mamá takes the juice back when she sees the kid drink', () {
      _thirst(s, c);
      s.onIdle(c);
      s.onTapProp(c, _P.mamaJuiceId);
      s.onIdle(c);
      s.onIdle(c);
      expect(_mamaSpot(s), _P.chairMamaSpotId);
      c.take();
      expect(s.onDrinkHeld(c), isFalse);
      expect(c.take(), ['mama:mama_catches_reclaim']);
      expect(s.heldItem, isNull);
      expect(s.playerCosmetics, isEmpty);
      expect(s.propStates[_P.mamaJuiceId], 'juice');
    });

    test('4: the empty juice glass can be filled with water as a bonus', () {
      _thirst(s, c);
      s.onTapProp(c, _P.shuttersFixtureId);
      expect(_mamaSpot(s), _P.mamaWindowChatSpotId);
      s.onTapProp(c, _P.mamaJuiceId);
      s.onDrinkHeld(c);
      s.onPutDownHeld(c);
      expect(_isDone(s, _P.questMamaJuicePrankId), isFalse);

      s.onTapProp(c, _P.waterBottleId);
      expect(s.onTapProp(c, _P.mamaJuiceId), isTrue);
      expect(s.propStates[_P.mamaJuiceId], 'water');
      expect(s.save()['waterSwapped'], isTrue);
      c.take();

      s.onTapNpc(c, _P.companionMamaId);
      expect(c.take(), contains('mama:mama_spots_moustache'));
      expect(_isDone(s, _P.questMamaJuicePrankId), isTrue);
      s.onTapProp(c, _P.mamaJuiceId);
      expect(s.onDrinkHeld(c), isTrue);
      expect(s.propStates[_P.mamaJuiceId], 'held');
      expect(s.heldItem!.liquidId, isNull);
    });

    test('5: two slams, then open the shutters again', () {
      _thirst(s, c);
      c.take();
      expect(s.onTapProp(c, _P.shuttersFixtureId), isTrue);
      expect(c.take(), ['mama:window_chat_mama']);

      expect(s.onTapProp(c, _P.shuttersFixtureId), isFalse);
      expect(c.take(), ['mama:first_slam_mama']);
      expect(s.propStates[_P.shuttersFixtureId], 'open');

      expect(s.onTapProp(c, _P.shuttersFixtureId), isTrue);
      expect(c.take(), ['mama:second_slam_mama']);
      expect(s.propStates[_P.shuttersFixtureId], 'closed');
      expect(_mamaSpot(s), _P.mamaSpotId);

      expect(s.onTapProp(c, _P.shuttersFixtureId), isTrue);
      expect(c.take(), ['abuela:reopen_abuela']);
      expect(c.finished.last, _P.questShutterPrankId);

      expect(s.onTapProp(c, _P.shuttersFixtureId), isTrue);
      expect(c.take(), ['mama:verb_close']);
      s.onTapProp(c, _P.shuttersFixtureId);
      expect(c.take(), ['abuela:window_chat_abuela']);
    });

    test('6: walk inside, and Abuela goes back to cooking', () {
      _thirst(s, c);
      c.take();
      expect(s.onTapDoor(c, _P.livingDoorwayId), isTrue);
      expect(c.take(), ['mama:mama_walk_inside']);
      expect(c.doors, [_P.livingDoorwayId]);
      expect(c.finished.last, _P.questEnterHouseId);
      expect(s.npcs[_P.guestAbuelaId]!.spotId, _P.abuelaDoorSpotId);

      s.onTapDoor(c, _P.livingDoorwayId);
      expect(c.finished.where((q) => q == _P.questEnterHouseId), hasLength(1));
      expect(c.doors, hasLength(2));

      s.onEnter(c);
      expect(s.npcs[_P.guestAbuelaId]!.location, 'at_window');
    });
  });

  group('behaviour', () {
    test('tapping Abuela says what fits now, never an old line', () {
      expect(s.onTapNpc(c, _P.guestAbuelaId), isFalse);
      expect(c.take(), isEmpty);

      s.onTapProp(c, _P.shuttersFixtureId);
      s.onTapNpc(c, _P.companionMamaId);
      c.take();
      expect(s.onTapNpc(c, _P.guestAbuelaId), isFalse);
      expect(c.take(), ['abuela:abuela_at_door']);

      s.onTapDoor(c, _P.livingDoorwayId);
      s.onTapProp(c, _P.waterBottleId);
      c.take();
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(c.take(), ['abuela:water_offer']);

      s.restore(_P().save());
      _serveEveryone(s, c);
      c.take();
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(c.take(), ['abuela:abuela_invites_sit']);

      s.onTapChair(c, _P.kidChairFixtureId);
      s.onTapProp(c, _P.shuttersFixtureId);
      c.take();
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(c.take(), ['abuela:abuela_invites_inside']);
      s.onTapDoor(c, _P.livingDoorwayId);
      c.take();
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(c.take(), ['abuela:window_chat_abuela']);
    });

    test('Abuela notices when only sitting is left', () {
      _callAbuela(s, c);
      s.onTapChair(c, _P.kidChairFixtureId);
      _fillAndTakeGlass(s, c);
      s.onDrinkHeld(c);
      _fillAndTakeGlass(s, c);
      s.onTapNpc(c, _P.guestAbuelaId);
      c.take();
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(c.take(), ['abuela:abuela_sees_you']);
    });

    for (final chair in [_P.kidChairFixtureId, _P.mamaChairFixtureId]) {
      test('$chair seats the kid and puts the held thing on the table', () {
        s.onTapProp(c, _P.waterBottleId);
        c.take();
        expect(s.onTapChair(c, chair), isTrue);
        expect(c.take(), ['mama:mama_cheers_chair']);
        expect(s.playerSeatId, chair);
        expect(s.heldItem, isNull);
        expect(s.propStates[chair], 'occupied');
        expect(s.onTapChair(c, chair), isTrue);
        expect(c.take(), isEmpty);
        s.onTapProp(c, _P.sideTableSurfaceId);
        expect(s.playerSeatId, isNull);
      });
    }

    test("Mamá's chair is hers while she sits in it", () {
      _serveEveryone(s, c);
      expect(_mamaSpot(s), _P.chairMamaSpotId);
      expect(s.npcs[_P.companionMamaId]!.seatId, _P.mamaChairFixtureId);
      expect(s.propStates[_P.mamaChairFixtureId], 'occupied');
      c.take();
      expect(s.onTapChair(c, _P.mamaChairFixtureId), isFalse);
      expect(c.take(), isEmpty);
      expect(s.playerSeatId, isNull);
    });

    test('a full glass swaps into the hand that holds the bottle', () {
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.waterGlassId);
      c.take();
      expect(s.onTapProp(c, _P.waterGlassId), isTrue);
      expect(c.take(), isEmpty);
      expect(s.heldItem!.id, _P.waterGlassId);
      expect(s.heldItem!.canDrink, isTrue);
      expect(s.propStates[_P.waterBottleId], 'pours:2');
    });

    test('shutters and door leave the held thing in the hand', () {
      s.onTapProp(c, _P.waterBottleId);
      s.onTapDoor(c, _P.livingDoorwayId);
      s.onTapProp(c, _P.shuttersFixtureId);
      s.onTapDoor(c, _P.livingDoorwayId);
      s.onTapProp(c, _P.shuttersFixtureId);
      expect(s.heldItem!.id, _P.waterBottleId);
    });

    test('a plant without a bottle says no bare word', () {
      expect(s.onTapProp(c, _P.plantBigPlanterId), isFalse);
      expect(c.take(), isEmpty);
      s.onTapProp(c, _P.waterGlassId);
      c.take();
      expect(s.onTapProp(c, _P.plantBigPlanterId), isFalse);
      expect(c.take(), isEmpty);
    });

    test('Mamá never follows the kid and keeps a calm routine', () {
      s.onEnter(c);
      for (final tap in [
        () => s.onTapProp(c, _P.plantBigPlanterId),
        () => s.onTapProp(c, _P.waterBottleId),
        () => s.onIdle(c),
      ]) {
        tap();
        expect(_mamaSpot(s), _P.mamaDoorSpotId);
      }
      s.onTapDoor(c, _P.livingDoorwayId);
      expect(_mamaSpot(s), _P.mamaWindowChatSpotId);
      s.restore(_P().save());
      _thirst(s, c);
      expect(_mamaSpot(s), _P.chairMamaSpotId);
      for (final spot in [
        _P.mamaFlowersSpotId,
        _P.mamaRailSpotId,
        _P.chairMamaSpotId,
        _P.mamaFlowersSpotId,
      ]) {
        s.onIdle(c);
        expect(_mamaSpot(s), spot);
        final busy = spot != _P.chairMamaSpotId;
        expect(s.npcs[_P.companionMamaId]!.backTurned, busy);
        expect(s.npcs[_P.companionMamaId]!.showsMusicNote, busy);
      }
      s.onTapProp(c, _P.shuttersFixtureId);
      expect(_mamaSpot(s), _P.mamaWindowChatSpotId);
      c.take();
      s.onIdle(c);
      expect(_mamaSpot(s), _P.mamaWindowChatSpotId);
      expect(c.take(), isEmpty);
    });

    test('Mamá skips her chair while the kid sits in it', () {
      _thirst(s, c);
      s.onIdle(c);
      s.onIdle(c);
      s.onTapChair(c, _P.mamaChairFixtureId);
      s.onIdle(c);
      expect(_mamaSpot(s), _P.mamaFlowersSpotId);
      s.onEnter(c);
      expect(_mamaSpot(s), _P.mamaFlowersSpotId);
    });

    test('the living room door shows only after quests 1 and 2', () {
      expect(s.hiddenDoorwayIds, {_P.livingDoorwayId});
      _serveEveryone(s, c);
      expect(s.hiddenDoorwayIds, {_P.livingDoorwayId});
      s.onTapChair(c, _P.kidChairFixtureId);
      expect(s.hiddenDoorwayIds, isEmpty);
    });

    test('during quest 2 the door repeats the offer and stays open', () {
      _callAbuela(s, c);
      c.take();
      expect(s.onTapDoor(c, _P.livingDoorwayId), isFalse);
      expect(c.take(), ['abuela:water_offer']);
      expect(s.propStates[_P.doorFixtureId], 'open');
      expect(c.doors, isEmpty);
    });

    test('tapping Mamá points at the next step', () {
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(s.highlightTargetId, _P.livingDoorwayId);
      expect(s.npcs[_P.companionMamaId]!.pose, 'kneeling_point');
      expect(c.take(), ['mama:enter_porch']);
      s.onTapDoor(c, _P.livingDoorwayId);
      expect(s.highlightTargetId, _P.shuttersFixtureId);
      expect(s.npcs[_P.companionMamaId]!.pose, 'kneeling_point');
      expect(c.take(), ['abuela:knock_unheard', 'mama:window_hint']);
      s.onTapNpc(c, _P.companionMamaId);
      expect(s.highlightTargetId, _P.shuttersFixtureId);
      expect(c.take(), ['mama:window_hint']);

      _callAbuela(s, c);
      c.take();
      s.onTapNpc(c, _P.companionMamaId);
      expect(s.highlightTargetId, _P.waterBottleId);
      expect(c.take(), ['mama:pickup_water']);
    });

    test('Mamá laughs when only pranks are left', () {
      _thirst(s, c);
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.plantWindowBoxId);
      s.onTapProp(c, _P.shuttersFixtureId);
      s.onTapNpc(c, _P.guestAbuelaId);
      for (final plant in _P.plantIds.skip(1)) {
        s.onTapProp(c, plant);
      }
      s.onTapDoor(c, _P.livingDoorwayId);
      c.take();
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(c.take(), ['mama:prank_tap_mama_laugh']);
      expect(s.npcs[_P.companionMamaId]!.pose, 'laughing');
    });

    test('handlers answer true only for a real change', () {
      // Words, hints and no-ops.
      expect(s.onTapProp(c, _P.sideTableSurfaceId), isFalse);
      expect(s.onTapProp(c, 'no_such_prop'), isFalse);
      expect(s.onTapChair(c, 'no_such_chair'), isFalse);
      expect(s.onTapNpc(c, 'no_such_npc'), isFalse);
      expect(s.onTapDoor(c, 'exit_to_town_map'), isFalse);
      expect(s.onTapDoor(c, _P.livingDoorwayId), isTrue);
      expect(s.onTapDoor(c, _P.livingDoorwayId), isFalse);
      expect(s.onTapSelf(c), isFalse);
      expect(s.onDrinkHeld(c), isFalse);
      expect(s.onPutDownHeld(c), isFalse);
      // Real changes, then the same tap again.
      expect(s.onTapProp(c, _P.mamaJuiceId), isTrue);
      expect(s.onTapProp(c, _P.mamaJuiceId), isFalse);
      expect(s.onTapSelf(c), isFalse);
      // A catch.
      expect(s.onDrinkHeld(c), isFalse);
      expect(s.heldItem!.id, _P.mamaJuiceId);
      expect(s.onTapProp(c, _P.waterBottleId), isTrue);
      expect(s.onTapProp(c, _P.waterBottleId), isFalse);
      expect(s.onTapProp(c, _P.waterGlassId), isTrue);
      expect(s.onTapProp(c, _P.waterGlassId), isTrue);
      expect(s.onTapProp(c, _P.waterGlassId), isFalse);
      // A full glass before the kid drank is a hint, not a refusal.
      c.take();
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(c.take(), ['mama:window_hint']);
      expect(s.onPutDownHeld(c), isTrue);
      expect(c.take(), isEmpty);
    });

    test('Mama refuses water only when her juice is the next step', () {
      _callAbuela(s, c);
      _fillAndTakeGlass(s, c);
      c.take();
      // Holding the full glass, the kid has not drunk: the drink hint.
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(c.take(), ['mama:verb_drink_take']);
      expect(c.take(), isNot(contains('mama:mama_refuses_water')));
      s.onDrinkHeld(c);
      _fillAndTakeGlass(s, c);
      c.take();
      // Drank, Abuela not served: the hand-over hint.
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(c.take(), ['mama:mama_greeting']);
      s.onTapNpc(c, _P.guestAbuelaId);
      _fillAndTakeGlass(s, c);
      c.take();
      // Drank and Abuela served: her juice is next, so the refusal.
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(c.take(), ['mama:mama_refuses_water']);
    });

    test('a caught take leaves the bottle in the hand', () {
      _thirst(s, c);
      expect(s.onTapProp(c, _P.waterBottleId), isTrue);
      c.take();
      final before = s.save();
      expect(s.onTapProp(c, _P.mamaJuiceId), isFalse);
      expect(c.take(), ['mama:mama_catches_alert']);
      expect(s.heldItem!.id, _P.waterBottleId);
      expect(s.propStates[_P.mamaJuiceId], 'juice');
      // Only the standing up that every tap does may differ.
      expect(s.save(), {...before, 'kidSeat': null});
    });

    test('a saved room comes back the same', () {
      _thirst(s, c);
      s.onTapProp(c, _P.shuttersFixtureId);
      s.onTapProp(c, _P.mamaJuiceId);
      final again = _P()..restore(s.save());
      expect(again.save(), s.save());
      expect(again.propStates, s.propStates);
      again.restore(const {'v': 99});
      expect(again.save(), _P().save());
      again.restore(const {'v': 2});
      expect(again.save(), _P().save());
    });
  });

  group('thirst hints and thought-bubble wants', () {
    String? lastHint() {
      c.take();
      c.asked.clear();
      s.onTapNpc(c, _P.companionMamaId);
      return c.asked.isEmpty ? null : c.asked.single;
    }

    test('the everyone-thirsty card shows the two bubbles then the chair', () {
      _callAbuela(s, c);
      final card = s.quests.last;
      expect(card.id, _P.questEveryoneThirstyId);
      expect(card.iconItemIds, ['item_drinking_glass', 'item_juice']);
      expect(card.stepsTotal, 4);
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.waterGlassId);
      s.onTapProp(c, _P.waterGlassId);
      s.onDrinkHeld(c);
      expect(s.quests.last.stepsDone, 1);
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.waterGlassId);
      s.onTapProp(c, _P.waterGlassId);
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(s.quests.last.stepsDone, 2);
      s.onTapProp(c, _P.mamaJuiceId);
      s.onTapNpc(c, _P.companionMamaId);
      expect(s.quests.last.stepsDone, 3);
    });

    test('each water step has its own target and falls back without lines', () {
      _callAbuela(s, c);
      // Fallbacks, because the pretend pack has none of the new beats.
      expect(lastHint(), 'mama:pickup_water');
      expect(s.highlightTargetId, _P.waterBottleId);
      s.onTapProp(c, _P.waterBottleId);
      expect(lastHint(), 'mama:pickup_drinking_glass');
      expect(s.highlightTargetId, _P.waterGlassId);
      s.onTapProp(c, _P.waterGlassId);
      s.onTapProp(c, _P.sideTableSurfaceId);
      expect(lastHint(), 'mama:verb_drink_take');
      expect(s.highlightTargetId, _P.waterGlassId);
      s.onTapProp(c, _P.waterGlassId);
      // Tapping Mamá with a full glass is her refusal, not a hint, so only the
      // highlight can be read here.
      expect(s.highlightTargetId, RoomHighlight.heldItem);
      s.onDrinkHeld(c);
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.waterGlassId);
      s.onTapProp(c, _P.waterGlassId);
      expect(s.highlightTargetId, _P.guestAbuelaId);
      s.onTapNpc(c, _P.guestAbuelaId);
      expect(lastHint(), 'mama:mama_asks_juice');
      expect(s.highlightTargetId, _P.mamaJuiceId);
      s.onTapProp(c, _P.mamaJuiceId);
      s.onTapNpc(c, _P.companionMamaId);
      // Abuela is on the porch, so she invites the kid to sit.
      c.have.add('abuela_invites_sit');
      expect(lastHint(), 'abuela:abuela_invites_sit');
      expect(s.highlightTargetId, _P.kidChairFixtureId);
      c.have.clear();
      expect(lastHint(), 'mama:mama_cheers_chair');
    });

    test('a new beat is preferred when the pack has it', () {
      _callAbuela(s, c);
      c.have.addAll(['hint_fetch_water', 'hint_pour', 'hint_pick_up_glass']);
      c.have.addAll(['hint_drink', 'hint_hand_over']);
      expect(lastHint(), 'mama:hint_fetch_water');
      s.onTapProp(c, _P.waterBottleId);
      expect(lastHint(), 'mama:hint_pour');
      s.onTapProp(c, _P.waterGlassId);
      s.onTapProp(c, _P.sideTableSurfaceId);
      expect(lastHint(), 'mama:hint_pick_up_glass');
      s.onTapProp(c, _P.waterGlassId);
      expect(s.highlightTargetId, RoomHighlight.heldItem);
      s.onDrinkHeld(c);
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.waterGlassId);
      s.onTapProp(c, _P.waterGlassId);
      expect(s.highlightTargetId, _P.guestAbuelaId);
    });

    test('the lines that ask for an action are marked', () {
      c.take();
      s.onEnter(c);
      expect(c.asked, ['mama:enter_porch']);
      c.asked.clear();
      s.onTapProp(c, _P.shuttersFixtureId);
      expect(c.asked, ['abuela:abuela_at_door']);
      c.asked.clear();
      s.onTapDoor(c, _P.livingDoorwayId);
      expect(c.asked, ['abuela:water_offer']);
      expect(c.said, contains('abuela:water_offer'));
    });

    test(
      'wants hold the pack items the kid can hold, and Mamá wants juice',
      () {
        _callAbuela(s, c);
        expect(s.npcs[_P.guestAbuelaId]!.wants, 'item_drinking_glass');
        expect(s.npcs[_P.companionMamaId]!.wants, 'item_juice');
        s.onTapProp(c, _P.waterGlassId);
        expect(s.heldItem!.itemId, s.npcs[_P.guestAbuelaId]!.wants);
        s.onTapProp(c, _P.mamaJuiceId);
        expect(s.heldItem!.itemId, s.npcs[_P.companionMamaId]!.wants);
      },
    );
  });

  group('a want is met only by the thing in the state the NPC accepts', () {
    ({_P s, _Ctx c}) fresh() {
      final s = _P();
      final c = _Ctx();
      s.onEnter(c);
      _callAbuela(s, c);
      return (s: s, c: c);
    }

    bool met(_P s, String npc) => s.npcs[npc]!.wantMet;

    test('nothing in hand meets nothing', () {
      final (:s, :c) = fresh();
      expect(met(s, _P.guestAbuelaId), isFalse);
      expect(met(s, _P.companionMamaId), isFalse);
    });

    test('an empty glass is not what Abuela wants, a full one is', () {
      final (:s, :c) = fresh();
      s.onTapProp(c, _P.waterGlassId);
      expect(s.heldItem!.itemId, 'item_drinking_glass');
      expect(met(s, _P.guestAbuelaId), isFalse);
      final (s: s2, c: c2) = fresh();
      _fillAndTakeGlass(s2, c2);
      expect(s2.heldItem!.canDrink, isTrue);
      expect(met(s2, _P.guestAbuelaId), isTrue);
      expect(met(s2, _P.companionMamaId), isFalse);
    });

    test('Mamá takes her juice, not a glass of water', () {
      final (:s, :c) = fresh();
      s.onTapProp(c, _P.mamaJuiceId);
      expect(met(s, _P.companionMamaId), isTrue);
      expect(met(s, _P.guestAbuelaId), isFalse);
    });
  });

  group('pointing from the quest sheet', () {
    final targets = <String, (String, String)>{
      'item_door': (_P.livingDoorwayId, _P.mamaDoorSpotId),
      'item_house': (_P.livingDoorwayId, _P.mamaDoorSpotId),
      'item_window': (_P.shuttersFixtureId, _P.mamaWindowChatSpotId),
      'item_grandmother': (_P.shuttersFixtureId, _P.mamaWindowChatSpotId),
      'item_grandparent': (_P.shuttersFixtureId, _P.mamaWindowChatSpotId),
      'item_water': (_P.waterBottleId, _P.mamaSpotId),
      'item_drinking_glass': (_P.waterGlassId, _P.mamaSpotId),
      'item_juice': (_P.mamaJuiceId, _P.mamaSpotId),
      'item_plant': (_P.plantWindowBoxId, _P.mamaFlowersSpotId),
      'item_chair': (_P.kidChairFixtureId, _P.mamaSpotId),
    };
    for (final e in targets.entries) {
      test('${e.key} makes Mamá point at ${e.value.$1}', () {
        final before = jsonEncode(s.save());
        expect(s.onPointAt(c, e.key), isTrue);
        expect(c.take(), isEmpty);
        expect(s.highlightTargetId, e.value.$1);
        final mama = s.npcs[_P.companionMamaId]!;
        expect(mama.pose, 'kneeling_point');
        expect(mama.spotId, e.value.$2);
        expect(mama.backTurned, isFalse);
        expect(jsonEncode(s.save()), before);
      });
    }

    test('an unknown picture is not handled', () {
      expect(s.onPointAt(c, 'item_banana'), isFalse);
      expect(c.take(), isEmpty);
      expect(s.highlightTargetId, isNull);
    });

    test('the window picture points at Abuela once she is on the porch', () {
      _callAbuela(s, c);
      expect(s.onPointAt(c, 'item_window'), isTrue);
      expect(s.highlightTargetId, _P.guestAbuelaId);
    });

    test('the plant picture points at the first drooping plant', () {
      _thirst(s, c);
      s.onTapProp(c, _P.waterBottleId);
      s.onTapProp(c, _P.plantWindowBoxId);
      s.onPointAt(c, 'item_plant');
      expect(s.highlightTargetId, _P.plantBigPlanterId);
    });

    test('the point spot is transient: a tap or idle clears it', () {
      final home = _mamaSpot(s);
      s.onPointAt(c, 'item_door');
      expect(_mamaSpot(s), _P.mamaDoorSpotId);
      s.onTapProp(c, _P.waterBottleId);
      expect(_mamaSpot(s), home);
      s.onPointAt(c, 'item_water');
      expect(_mamaSpot(s), _P.mamaSpotId);
      s.onIdle(c);
      expect(_mamaSpot(s), _P.mamaDoorSpotId);
    });
  });

  test('the side table lists its three props, bottle first', () {
    expect(s.surfaceProps, {
      _P.sideTableSurfaceId: [
        _P.waterBottleId,
        _P.waterGlassId,
        _P.mamaJuiceId,
      ],
    });
    expect(s.propStates[_P.waterGlassId], isNot('held'));
    s.onTapProp(c, _P.waterGlassId);
    expect(s.propStates[_P.waterGlassId], 'held');
  });
}
