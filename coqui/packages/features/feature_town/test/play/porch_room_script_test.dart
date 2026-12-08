import 'package:coqui_testing/coqui_testing.dart';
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

  @override
  void say(String lineKey, {String? speakerId}) =>
      said.add('$speakerId:$lineKey');
  @override
  void sayWord(String wordId, {String? speakerId}) => said.add('word:$wordId');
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
      expect(s.quests.single.provesWordIds, isNot(contains('verb_knock')));
      expect(s.npcs[_P.guestAbuelaId]!.spotId, _P.abuelaWindowSpotId);
      expect(s.npcs[_P.guestAbuelaId]!.visible, isTrue);

      expect(s.onTapDoor(c, _P.livingDoorwayId), isTrue);
      expect(c.take(), ['abuela:water_offer']);
      expect(c.finished, [_P.questCallAbuelaId]);
      expect(s.npcs[_P.guestAbuelaId]!.spotId, _P.abuelaSpotId);
      expect(s.npcs[_P.guestAbuelaId]!.wants, _P.waterGlassId);
      expect(s.npcs[_P.companionMamaId]!.wants, _P.mamaJuiceId);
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
      expect(s.npcs[_P.guestAbuelaId]!.wants, _P.waterBottleId);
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
      // A refusal.
      c.take();
      expect(s.onTapNpc(c, _P.companionMamaId), isFalse);
      expect(c.take(), ['mama:mama_refuses_water']);
      expect(s.onPutDownHeld(c), isTrue);
      expect(c.take(), isEmpty);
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
}
