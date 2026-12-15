import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/porch_room_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';

/// The front porch of the family house (`family_house_front`).
class PorchRoomScript extends RoomScript {
  static const String porchRoomId = 'family_house_front';
  static const String companionMamaId = 'mama';
  static const String guestAbuelaId = 'abuela';
  static const String sideTableSurfaceId = 'porch_side_table';
  static const String waterBottleId = 'porch_water_bottle';
  static const String itemWater = 'item_water';
  static const String itemDrinkingGlass = 'item_drinking_glass';
  static const String itemJuice = 'item_juice';
  static const String waterGlassId = 'porch_water_glass';
  static const String mamaJuiceId = 'porch_mama_juice';
  static const String doorFixtureId = 'porch_door';
  static const String shuttersFixtureId = 'porch_shutters';
  static const String kidChairFixtureId = 'porch_chair_kid';
  static const String mamaChairFixtureId = 'porch_chair_mama';
  static const String plantWindowBoxId = 'plant_window_box';
  static const String plantBigPlanterId = 'plant_big_planter';
  static const String plantSmallPot1Id = 'plant_small_pot_1';
  static const String plantSmallPot2Id = 'plant_small_pot_2';
  static const List<String> plantIds = [
    plantWindowBoxId,
    plantBigPlanterId,
    plantSmallPot1Id,
    plantSmallPot2Id,
  ];
  static const String questCallAbuelaId = 'call_abuela';
  static const String questEveryoneThirstyId = 'everyone_thirsty';
  static const String questThirstyPlantsId = 'thirsty_plants';
  static const String questMamaJuicePrankId = 'mama_juice_prank';
  static const String questShutterPrankId = 'shutter_prank';
  static const String questEnterHouseId = 'enter_house';
  static const String livingDoorwayId = 'door_to_living';
  static const String cosmeticJuiceMoustache = 'juice_moustache';
  static const String windowChatBusySpotId = 'window_chat';
  static const String mamaSpotId = 'mama_spot';
  static const String mamaDoorSpotId = 'mama_door_spot';
  static const String mamaWindowChatSpotId = 'mama_window_chat_spot';
  static const String mamaRailSpotId = 'mama_rail_spot';
  static const String mamaFlowersSpotId = 'mama_flowers_spot';
  static const String chairMamaSpotId = 'chair_mama_spot';
  static const String chairKidSpotId = 'chair_kid_spot';
  static const String abuelaSpotId = 'guest_abuela_spot';
  static const String abuelaDoorSpotId = 'abuela_door_spot';
  static const String abuelaWindowSpotId = 'abuela_window_spot';

  static const _routine = [chairMamaSpotId, mamaFlowersSpotId, mamaRailSpotId];
  static const _busySpots = [
    mamaFlowersSpotId,
    mamaRailSpotId,
    mamaWindowChatSpotId,
  ];

  /// The porch script when [roomId] is the porch, the learner is in A1 kid
  /// mode, and [pack] has the porch quest signs.
  static PorchRoomScript? forRoom(
    String roomId,
    TownPack pack, {
    required bool isA1KidMode,
  }) {
    if (roomId != porchRoomId || !isA1KidMode) return null;
    if (!pack.signs.containsKey('quest_fh_front_call_abuela')) return null;
    return PorchRoomScript();
  }

  PorchState _s = PorchState();
  String _pose = 'idle';
  String? _highlight;
  bool _abuelaArriving = false;

  /// Where Mamá stands while she points at a quest-sheet picture. Never saved;
  /// the next tap or idle tick clears it.
  String? _pointSpotId;

  @override
  String get roomId => porchRoomId;
  @override
  String get companionId => companionMamaId;

  bool _isDone(String quest) => _s.done.contains(quest);
  bool get _thirstDone => _isDone(questEveryoneThirstyId);
  bool get _mamaBusy => _thirstDone && _busySpots.contains(_s.mamaSpot);
  bool get _mamaWatching => !_mamaBusy;
  bool get _abuelaVisible =>
      _s.abuelaAt == 'porch' ||
      _s.abuelaAt == 'holding_door' ||
      (_s.abuelaAt == 'at_window' && _s.shuttersOpen);

  /// Lines that ask the learner to do something: the caption stays open.
  static const _asking = {
    'enter_porch',
    'abuela_at_door',
    'water_offer',
    'mama_asks_juice',
    'window_hint',
    'bottle_refill_offer',
    'mama_walk_inside',
  };

  void _say(RoomCtx c, String key, String who, {bool? asks}) =>
      c.say(key, speakerId: who, asksForAction: asks ?? _asking.contains(key));

  void _mama(RoomCtx c, String key, {bool? asks}) =>
      _say(c, key, companionMamaId, asks: asks);
  void _abuela(RoomCtx c, String key, {bool? asks}) =>
      _say(c, key, guestAbuelaId, asks: asks);

  void _complete(RoomCtx c, String quest) {
    if (_s.done.add(quest)) c.done(quest);
  }

  void _syncHighlight() {
    _highlight = _nextStep()?.$1;
  }

  /// Ends every handler: Mamá notices the juice moustache once she looks.
  bool _end(RoomCtx c, [bool changed = false]) {
    _discover(c);
    _syncHighlight();
    return changed;
  }

  bool _discover(RoomCtx c) {
    if (!_mamaWatching || !_s.moustache) return false;
    if (_s.held == mamaJuiceId || _s.mamaDiscovered) return false;
    _s.mamaDiscovered = true;
    _pose = 'laughing';
    _mama(c, 'mama_spots_moustache');
    _complete(c, questMamaJuicePrankId);
    return true;
  }

  void _putDown(RoomCtx c) {
    _s.held = null;
    _discover(c);
  }

  void _pickUp(RoomCtx c, String thing, String lineKey) {
    _s.held = thing;
    if (_s.pickedUp.add(thing)) {
      _mama(c, lineKey);
    }
  }

  void _checkThirst(RoomCtx c) {
    if (!_isDone(questCallAbuelaId) || _thirstDone) return;
    if (!_s.kidDrank || !_s.mamaGotJuice) return;
    if (!_s.abuelaGotWater || !_s.kidSat) return;
    _complete(c, questEveryoneThirstyId);
    _s.abuelaAt = 'at_window';
    _s.shuttersOpen = false;
    _s.doorOpen = true;
    _abuela(c, 'abuela_invites_inside');
    _checkPlants(c);
  }

  void _checkPlants(RoomCtx c) {
    if (!_thirstDone || _s.plantsBlooming.length < plantIds.length) return;
    if (_isDone(questThirstyPlantsId)) return;
    _complete(c, questThirstyPlantsId);
    _mama(c, 'all_plants_watered_mama');
  }

  /// Where Mamá's calm routine puts her. She never follows the kid here.
  void _placeMama(RoomCtx c, {required bool advance}) {
    final inHerChair = _s.kidSeat == mamaChairFixtureId;
    if (!_isDone(questCallAbuelaId)) {
      if (!_s.knocked && !_s.shuttersOpen) {
        _s.mamaSpot = mamaDoorSpotId;
        _pose = 'kneeling_point';
      } else if (!_s.shuttersOpen && !_s.doorUnlocked) {
        _s.mamaSpot = mamaWindowChatSpotId;
        _pose = 'kneeling_point';
      } else {
        _s.mamaSpot = mamaDoorSpotId;
        _pose = 'kneeling_point';
      }
    } else if (!_thirstDone) {
      _s.mamaSpot = inHerChair ? mamaDoorSpotId : chairMamaSpotId;
    } else if (_s.shuttersOpen) {
      _s.mamaSpot = mamaWindowChatSpotId;
      if (!_s.windowChatSaid) {
        _s.windowChatSaid = true;
        _mama(c, 'window_chat_mama');
      }
    } else {
      var step = _s.mamaRoutine + (advance ? 1 : 0);
      if (inHerChair && step % _routine.length == 0) step++;
      if (advance) _s.mamaRoutine = step % _routine.length;
      _s.mamaSpot = _routine[step % _routine.length];
    }
  }

  @override
  void onEnter(RoomCtx c) {
    _pointSpotId = null;
    _pose = 'idle';
    _abuelaArriving = false;
    if (_s.held != null &&
        (c.houseSave.heldItemId == null ||
            (c.houseSave.heldPropId != null &&
                c.houseSave.heldPropId != _s.held) ||
            c.houseSave.heldItemId != heldItem?.itemId)) {
      _s.held = null;
    }
    if (!_s.entered) {
      _s.entered = true;
      _mama(c, 'enter_porch');
    }
    if (_s.enteredLiving && _s.abuelaAt == 'holding_door') {
      _s.abuelaAt = 'at_window';
    }
    _placeMama(c, advance: false);
    _syncHighlight();
    _end(c);
  }

  @override
  void onIdle(RoomCtx c) {
    _pointSpotId = null;
    _pose = 'idle';
    _placeMama(c, advance: true);
    _end(c);
  }

  /// Every tap stands the kid up and drops a hint it answers.
  void _tapped(String id) {
    _pointSpotId = null;
    _pose = 'idle';
    _s.kidSeat = null;
    if (_highlight == id) _highlight = null;
  }

  @override
  bool onTapProp(RoomCtx c, String propId) {
    _tapped(propId);
    return _end(c, switch (propId) {
      waterBottleId => _tapBottle(c),
      waterGlassId => _tapGlass(c),
      mamaJuiceId => _tapJuice(c),
      shuttersFixtureId => _tapShutters(c),
      sideTableSurfaceId => _tapTable(c),
      _ => plantIds.contains(propId) && _tapPlant(c, propId),
    });
  }

  bool _tapBottle(RoomCtx c) {
    if (_s.held == waterBottleId) {
      return false;
    }
    if (_s.held == null) {
      _pickUp(c, waterBottleId, 'pickup_water');
    } else {
      _s.held = waterBottleId;
      _s.pickedUp.add(waterBottleId);
    }
    return true;
  }

  bool _tapGlass(RoomCtx c) {
    switch (_s.held) {
      case waterGlassId:
        return false;
      case waterBottleId when !_s.glassWater:
        if (_s.bottlePours == 0) {
          _abuela(c, 'bottle_refill_offer');
          return false;
        }
        _s.glassWater = true;
        _s.bottlePours--;
      case null:
        _pickUp(c, waterGlassId, 'pickup_drinking_glass');
      default:
        _s.held = waterGlassId;
        _s.pickedUp.add(waterGlassId);
    }
    return true;
  }

  bool _tapJuice(RoomCtx c) {
    if (_s.held == mamaJuiceId) {
      return false;
    }
    if (_s.held == waterBottleId) {
      if (_s.juice == 'empty' && _s.bottlePours > 0) {
        _s.juice = 'water';
        _s.bottlePours--;
        _s.waterSwapped = true;
        return true;
      }
    }
    final stealing = _thirstDone && _s.juice == 'juice';
    if (stealing && _mamaWatching) {
      _pose = 'scolding_warm';
      _mama(c, 'mama_catches_alert');
      return false;
    }
    if (stealing) _s.stoleJuice = true;
    _pickUp(c, mamaJuiceId, 'pickup_juice');
    return true;
  }

  bool _tapShutters(RoomCtx c) {
    final chatting = _s.mamaSpot == mamaWindowChatSpotId;
    if (!_s.shuttersOpen) {
      _s.shuttersOpen = true;
      if (!_isDone(questCallAbuelaId)) {
        _s.abuelaAt = 'at_window';
        _s.doorUnlocked = true;
        _abuela(c, 'abuela_at_door');
        _placeMama(c, advance: false);
      } else if (_thirstDone) {
        _openOnChat(c);
      } else {
        _mama(c, 'cheer_window');
      }
      return true;
    }
    if (_thirstDone && chatting && _s.slams < 2) {
      _s.slams++;
      if (_s.slams == 1) {
        _pose = 'scolding_warm';
        _mama(c, 'first_slam_mama');
        return false;
      }
      _s.shuttersOpen = false;
      _pose = 'laughing';
      _s.mamaSpot = mamaSpotId;
      _mama(c, 'second_slam_mama');
      return true;
    }
    _s.shuttersOpen = false;
    if (chatting) _s.mamaSpot = mamaSpotId;
    _mama(c, 'verb_close');
    return true;
  }

  void _openOnChat(RoomCtx c) {
    _s.mamaSpot = mamaWindowChatSpotId;
    if (_s.slams == 2 && !_s.reopened) {
      _s.reopened = true;
      _abuela(c, 'reopen_abuela');
      _complete(c, questShutterPrankId);
    } else if (!_s.windowChatSaid) {
      _s.windowChatSaid = true;
      _mama(c, 'window_chat_mama');
    } else {
      _abuela(c, 'window_chat_abuela');
    }
  }

  bool _tapPlant(RoomCtx c, String plant) {
    if (_s.held == waterBottleId && _s.bottlePours == 0) {
      _abuela(c, 'bottle_refill_offer');
      return false;
    }
    if (_s.held != waterBottleId || _s.plantsBlooming.contains(plant)) {
      return false;
    }
    _s.plantsBlooming.add(plant);
    _s.bottlePours--;
    _abuela(c, 'water_plant_${plantIds.indexOf(plant) + 1}');
    _checkPlants(c);
    return true;
  }

  bool _tapTable(RoomCtx c) {
    if (_s.held == null) {
      return false;
    }
    _putDown(c);
    return true;
  }

  @override
  bool onTapChair(RoomCtx c, String chairId) {
    _tapped(chairId);
    if (chairId != kidChairFixtureId && chairId != mamaChairFixtureId) {
      return _end(c);
    }
    if (chairId == mamaChairFixtureId && _s.mamaSpot == chairMamaSpotId) {
      return _end(c);
    }
    if (_s.held != null) _putDown(c);
    _s.kidSeat = chairId;
    if (!_s.kidSat) {
      _s.kidSat = true;
      _mama(c, 'mama_cheers_chair');
      _checkThirst(c);
    }
    return _end(c, true);
  }

  @override
  bool onTapNpc(RoomCtx c, String npcId) {
    _tapped(npcId);
    return _end(c, switch (npcId) {
      companionMamaId => _tapMama(c),
      guestAbuelaId => _abuelaVisible && _tapAbuela(c),
      _ => false,
    });
  }

  bool _tapMama(RoomCtx c) {
    final juice = _s.held == mamaJuiceId;
    if (juice && _s.juice == 'juice' && !_s.mamaGotJuice) {
      _s.mamaGotJuice = true;
      _s.held = null;
      _mama(c, 'mama_cheers_juice');
      _s.mamaSpot = _s.kidSeat == mamaChairFixtureId
          ? mamaSpotId
          : chairMamaSpotId;
      _checkThirst(c);
      return true;
    }
    if (_s.held == waterGlassId &&
        _s.glassWater &&
        !_s.mamaGotJuice &&
        _nextStep()?.$1 == mamaJuiceId) {
      _mama(c, 'mama_refuses_water');
    } else if (juice && _s.juice != 'juice') {
      _putDown(c);
      return true;
    } else {
      _hint(c);
    }
    return false;
  }

  /// Mamá points at the first unmet step, or laughs when only pranks are left.
  void _hint(RoomCtx c) {
    if (_mamaBusy) {
      _s.mamaSpot = mamaSpotId;
    }
    final step = _nextStep();
    if (step == null) {
      _pose = 'laughing';
      _mama(c, 'prank_tap_mama_laugh');
      return;
    }
    final (target, preferred, fallback) = step;
    _highlight = target;
    _pose = 'kneeling_point';
    final key = c.hasLine(preferred) ? preferred : fallback;
    if (key == 'abuela_invites_sit') {
      _abuela(c, key, asks: true);
    } else {
      _mama(c, key, asks: true);
    }
  }

  /// (target, preferred line key, fallback line key) for the first unmet step.
  (String, String, String)? _nextStep() {
    if (!_isDone(questCallAbuelaId)) {
      if (!_s.knocked && !_s.shuttersOpen) {
        return (livingDoorwayId, 'enter_porch', 'enter_porch');
      }
      if (!_s.shuttersOpen && !_s.doorUnlocked) {
        return (shuttersFixtureId, 'window_hint', 'window_hint');
      }
      return (livingDoorwayId, 'cheer_door', 'cheer_door');
    }
    if (!_thirstDone) {
      if (!_s.kidDrank || !_s.abuelaGotWater) return _waterStep();
      if (!_s.mamaGotJuice) {
        return (mamaJuiceId, 'mama_asks_juice', 'mama_asks_juice');
      }
      return (
        kidChairFixtureId,
        _s.abuelaAt == 'porch' ? 'abuela_invites_sit' : 'mama_cheers_chair',
        'mama_cheers_chair',
      );
    }
    if (!_isDone(questThirstyPlantsId)) {
      if (_s.bottlePours == 0) {
        return _s.shuttersOpen
            ? (guestAbuelaId, 'pickup_water', 'pickup_water')
            : (shuttersFixtureId, 'window_hint', 'window_hint');
      }
      if (_s.held != waterBottleId) return _fetchWater;
      final dry = plantIds.firstWhere((p) => !_s.plantsBlooming.contains(p));
      return (dry, 'pickup_water', 'pickup_water');
    }
    if (_isDone(questEnterHouseId)) return null;
    return (livingDoorwayId, 'mama_walk_inside', 'mama_walk_inside');
  }

  static const _fetchWater = (
    waterBottleId,
    'hint_fetch_water',
    'pickup_water',
  );

  /// The glass of water, from the bottle to the kid's mouth or Abuela's hand.
  (String, String, String) _waterStep() {
    if (!_s.glassWater) {
      return _s.held == waterBottleId
          ? (waterGlassId, 'hint_pour', 'pickup_drinking_glass')
          : _fetchWater;
    }
    if (_s.held != waterGlassId) {
      return (waterGlassId, 'hint_pick_up_glass', 'verb_drink_take');
    }
    return _s.kidDrank
        ? (guestAbuelaId, 'hint_hand_over', 'mama_greeting')
        : (RoomHighlight.heldItem, 'hint_drink', 'verb_drink_take');
  }

  @override
  bool onPointAt(RoomCtx c, String itemId) {
    final plant = plantIds.firstWhere(
      (p) => !_s.plantsBlooming.contains(p),
      orElse: () => plantWindowBoxId,
    );
    final (String target, String spot)? place = switch (itemId) {
      'item_door' || 'item_house' => (livingDoorwayId, mamaDoorSpotId),
      'item_window' || 'item_grandmother' || 'item_grandparent' => (
        _s.abuelaAt == 'porch' ? guestAbuelaId : shuttersFixtureId,
        mamaWindowChatSpotId,
      ),
      itemWater => (waterBottleId, mamaSpotId),
      itemDrinkingGlass => (waterGlassId, mamaSpotId),
      itemJuice => (mamaJuiceId, mamaSpotId),
      'item_plant' => (plant, mamaFlowersSpotId),
      'item_chair' => (kidChairFixtureId, mamaSpotId),
      _ => null,
    };
    if (place == null) return false;
    _highlight = place.$1;
    _pose = 'kneeling_point';
    _pointSpotId = place.$2;
    return true;
  }

  @override
  Map<String, List<String>> get surfaceProps => const {
    sideTableSurfaceId: [waterBottleId, waterGlassId, mamaJuiceId],
  };

  bool _tapAbuela(RoomCtx c) {
    if (_s.held == waterBottleId && _s.bottlePours == 0) {
      _s.bottlePours = 3;
      _abuela(c, 'bottle_refilled');
      return true;
    }
    if (_s.held == waterGlassId &&
        _s.glassWater &&
        _s.abuelaAt == 'porch' &&
        !_s.abuelaGotWater) {
      _s.abuelaGotWater = true;
      _s.glassWater = false;
      _s.held = null;
      _abuela(c, 'abuela_water_cheer');
      _checkThirst(c);
      return true;
    }
    final line = _abuelaLine();
    if (line != null) _abuela(c, line);
    return false;
  }

  /// What Abuela says now: it depends on the room, never on the last line said.
  String? _abuelaLine() {
    if (_s.abuelaAt == 'at_window' && !_isDone(questCallAbuelaId)) {
      return 'abuela_at_door';
    }
    if (_s.abuelaAt == 'porch' && !_thirstDone) {
      if (!_s.kidDrank || !_s.abuelaGotWater) return 'water_offer';
      return _s.kidSat ? 'abuela_sees_you' : 'abuela_invites_sit';
    }
    if (_thirstDone) {
      if (!_isDone(questThirstyPlantsId) && _s.bottlePours == 0) {
        return 'bottle_refill_offer';
      }
      return _isDone(questEnterHouseId)
          ? 'window_chat_abuela'
          : 'abuela_invites_inside';
    }
    return _s.abuelaAt == 'holding_door' ? 'abuela_invites_inside' : null;
  }

  @override
  bool onTapDoor(RoomCtx c, String doorwayId) {
    _tapped(doorwayId);
    if (doorwayId != livingDoorwayId) return _end(c);
    if (_thirstDone) {
      _s.enteredLiving = true;
      _s.abuelaAt = 'holding_door';
      _complete(c, questEnterHouseId);
      _mama(c, 'mama_walk_inside');
      c.enterDoor(livingDoorwayId);
      return _end(c, true);
    }
    if (_isDone(questCallAbuelaId)) {
      _abuela(c, 'water_offer');
      return _end(c);
    }
    if (!_s.doorUnlocked) {
      final firstKnock = !_s.knocked;
      _s.knocked = true;
      _abuela(c, 'knock_unheard');
      _s.mamaSpot = mamaWindowChatSpotId;
      _pose = 'kneeling_point';
      _mama(c, 'window_hint');
      return _end(c, firstKnock);
    }
    _s.doorOpen = true;
    _s.abuelaAt = 'porch';
    _abuelaArriving = true;
    _complete(c, questCallAbuelaId);
    _abuela(c, 'water_offer');
    _placeMama(c, advance: false);
    return _end(c, true);
  }

  @override
  bool onTapSelf(RoomCtx c) {
    _pointSpotId = null;
    if (heldItem?.canDrink ?? false) return onDrinkHeld(c);
    _pose = 'idle';
    return _end(c);
  }

  @override
  bool onDrinkHeld(RoomCtx c) {
    _pointSpotId = null;
    _pose = 'idle';
    return _end(c, switch (_s.held) {
      waterGlassId when _s.glassWater => _drinkWater(c),
      mamaJuiceId when _s.juice != 'empty' => _drinkJuice(c),
      _ => false,
    });
  }

  bool _drinkWater(RoomCtx c) {
    _s.glassWater = false;
    if (!_s.kidDrank) {
      _s.kidDrank = true;
      _abuela(c, 'drink_cheer');
      _checkThirst(c);
    }
    return true;
  }

  bool _drinkJuice(RoomCtx c) {
    if (_s.juice == 'juice') {
      if (!_thirstDone) {
        _pose = 'scolding_warm';
        _mama(c, 'mama_catches_alert');
        return false;
      }
      if (_mamaWatching) {
        _mama(c, 'mama_catches_reclaim');
        _s.held = null;
        return false;
      }
      _s.moustache = true;
    }
    _s.juice = 'empty';
    return true;
  }

  @override
  bool onPutDownHeld(RoomCtx c) {
    _pointSpotId = null;
    _pose = 'idle';
    if (_s.held == null) return _end(c);
    _putDown(c);
    return _end(c, true);
  }

  QuestCard _card(
    String id,
    String labelKey, {
    required List<String> icons,
    required List<bool> steps,
    bool cheeky = false,
  }) => QuestCard(
    id: id,
    labelKey: labelKey,
    iconItemIds: icons,
    isDone: _isDone(id),
    isCheeky: cheeky,
    stepsDone: steps.where((met) => met).length,
    stepsTotal: steps.length,
  );

  @override
  List<QuestCard> get quests => [
    _card(
      questCallAbuelaId,
      'quest_fh_front_call_abuela',
      icons: const ['item_door', 'item_window'],
      steps: [_s.knocked || _s.doorUnlocked, _s.doorUnlocked, _s.doorOpen],
    ),
    if (_isDone(questCallAbuelaId))
      _card(
        questEveryoneThirstyId,
        'quest_fh_front_thirsty',
        icons: const [itemDrinkingGlass, itemJuice],
        steps: [_s.kidDrank, _s.abuelaGotWater, _s.mamaGotJuice, _s.kidSat],
      ),
    if (_thirstDone) ...[
      _card(
        questThirstyPlantsId,
        'quest_fh_front_plants',
        icons: const ['item_water', 'item_plant'],
        steps: [for (final p in plantIds) _s.plantsBlooming.contains(p)],
      ),
      _card(
        questMamaJuicePrankId,
        'quest_fh_front_juice_prank',
        icons: const ['item_juice', 'item_window'],
        cheeky: true,
        steps: [_s.stoleJuice, _s.moustache, _s.mamaDiscovered],
      ),
      _card(
        questShutterPrankId,
        'quest_fh_front_shutter_prank',
        icons: const ['item_window', 'item_grandmother'],
        cheeky: true,
        steps: [_s.slams >= 1, _s.slams == 2, _s.reopened],
      ),
      _card(
        questEnterHouseId,
        'quest_fh_front_enter',
        icons: const ['item_door', 'item_house'],
        steps: [_s.enteredLiving],
      ),
    ],
  ];

  @override
  Map<String, NpcStageView> get npcs {
    final busy = _mamaBusy;
    final wantsRefill =
        _thirstDone && !_isDone(questThirstyPlantsId) && _s.bottlePours == 0;
    final wantsJuice = _isDone(questCallAbuelaId) && !_s.mamaGotJuice;
    final mamaSeated =
        _s.mamaSpot == chairMamaSpotId && (_s.mamaGotJuice || _thirstDone);
    return {
      companionMamaId: NpcStageView(
        npcId: companionMamaId,
        spotId: _pointSpotId ?? _s.mamaSpot,
        seatId: mamaSeated && _pointSpotId == null ? mamaChairFixtureId : null,
        pose: _pose,
        backTurned: busy && _pointSpotId == null,
        showsMusicNote: busy && _pointSpotId == null,
        wants: wantsJuice ? itemJuice : null,
        wantMet: wantsJuice && _s.held == mamaJuiceId && _s.juice == 'juice',
      ),
      guestAbuelaId: NpcStageView(
        npcId: guestAbuelaId,
        location: _s.abuelaAt,
        visible: _abuelaVisible,
        spotId: switch (_s.abuelaAt) {
          'at_window' => abuelaWindowSpotId,
          'porch' => abuelaSpotId,
          'holding_door' => abuelaDoorSpotId,
          _ => null,
        },
        wants: _s.abuelaAt == 'porch' && !_s.abuelaGotWater
            ? itemDrinkingGlass
            : (wantsRefill ? itemWater : null),
        wantMet: _abuelaWantMet(wantsRefill),
      ),
    };
  }

  /// Abuela takes a glass with water in it, or the bottle to refill.
  bool _abuelaWantMet(bool wantsRefill) {
    final wantsGlass = _s.abuelaAt == 'porch' && !_s.abuelaGotWater;
    if (wantsGlass) return _s.held == waterGlassId && _s.glassWater;
    return wantsRefill && _s.held == waterBottleId;
  }

  @override
  HeldItemView? get heldItem => switch (_s.held) {
    waterBottleId => HeldItemView(
      id: waterBottleId,
      itemId: itemWater,
      liquidId: 'water',
      poursLeft: _s.bottlePours,
      maxPours: 3,
    ),
    waterGlassId => HeldItemView(
      id: waterGlassId,
      itemId: itemDrinkingGlass,
      liquidId: _s.glassWater ? 'water' : null,
      canDrink: _s.glassWater,
    ),
    mamaJuiceId => HeldItemView(
      id: mamaJuiceId,
      itemId: itemJuice,
      liquidId: _s.juice == 'empty' ? null : _s.juice,
      canDrink: _s.juice == 'water' || (_s.juice == 'juice' && _thirstDone),
    ),
    _ => null,
  };

  @override
  Set<String> get playerCosmetics => {if (_s.moustache) cosmeticJuiceMoustache};

  @override
  Map<String, String> get propStates {
    String thing(String id, String onTable) => _s.held == id ? 'held' : onTable;
    String seat(String id, {bool mama = false}) =>
        _s.kidSeat == id || mama ? 'occupied' : 'vacant';
    return {
      doorFixtureId: _s.doorOpen ? 'open' : 'closed',
      shuttersFixtureId: _s.shuttersOpen ? 'open' : 'closed',
      kidChairFixtureId: seat(kidChairFixtureId),
      mamaChairFixtureId: seat(
        mamaChairFixtureId,
        mama: _s.mamaSpot == chairMamaSpotId,
      ),
      for (final p in plantIds)
        p: _s.plantsBlooming.contains(p) ? 'blooming' : 'drooping',
      waterBottleId: thing(waterBottleId, 'pours:${_s.bottlePours}'),
      waterGlassId: thing(waterGlassId, _s.glassWater ? 'water' : 'empty'),
      mamaJuiceId: thing(mamaJuiceId, _s.juice),
    };
  }

  @override
  Set<String> get hiddenDoorwayIds => {
    if (!_isDone(questCallAbuelaId) || !_thirstDone) livingDoorwayId,
  };

  @override
  Map<String, RoomTarget> get targets => const {
    'ta_fh_front_water': RoomTarget(RoomTargetKind.prop, waterBottleId),
    'ta_fh_front_drinking_glass': RoomTarget(RoomTargetKind.prop, waterGlassId),
    'ta_fh_front_juice': RoomTarget(RoomTargetKind.prop, mamaJuiceId),
    'ta_fh_front_window': RoomTarget(RoomTargetKind.prop, shuttersFixtureId),
    'ta_fh_front_door': RoomTarget(RoomTargetKind.door, livingDoorwayId),
    'ta_fh_front_chair': RoomTarget(
      RoomTargetKind.chair,
      kidChairFixtureId,
      standSpotId: chairKidSpotId,
    ),
    'ta_fh_front_chair_2': RoomTarget(
      RoomTargetKind.chair,
      mamaChairFixtureId,
      standSpotId: chairMamaSpotId,
    ),
    plantWindowBoxId: RoomTarget(RoomTargetKind.prop, plantWindowBoxId),
    plantBigPlanterId: RoomTarget(RoomTargetKind.prop, plantBigPlanterId),
    plantSmallPot1Id: RoomTarget(RoomTargetKind.prop, plantSmallPot1Id),
    plantSmallPot2Id: RoomTarget(RoomTargetKind.prop, plantSmallPot2Id),
    sideTableSurfaceId: RoomTarget(RoomTargetKind.prop, sideTableSurfaceId),
  };

  @override
  String? get highlightTargetId => _highlight;

  @override
  String? get playerSeatId => _s.kidSeat;

  @override
  Map<String, Object?> save() => _s.toSave();

  @override
  Map<String, String> propStateOverridesForBeat(String? playingLineKey) {
    if (_abuelaArriving && _s.abuelaAt == 'porch') {
      if (playingLineKey == 'water_offer') {
        return const {
          'walking': guestAbuelaId,
          'arriving': guestAbuelaId,
          'from': 'abuela_threshold',
          'to': abuelaSpotId,
        };
      }
      if (playingLineKey == null) {
        return const {
          'walking': guestAbuelaId,
          'from': 'abuela_threshold',
          'to': 'abuela_threshold',
        };
      }
    }
    return const {};
  }

  @override
  void onBeatStart(RoomCtx c, String lineKey) {
    if (lineKey != 'water_offer') {
      _abuelaArriving = false;
    }
  }

  @override
  void onBeatComplete(RoomCtx c, String lineKey, {bool recordWrites = true}) {
    if (lineKey == 'water_offer') {
      _abuelaArriving = false;
    }
  }

  @override
  void onBeatsInterrupted(Set<String> lineKeys) {
    if (lineKeys.contains('water_offer')) {
      _abuelaArriving = false;
    }
  }

  @override
  void restore(Map<String, Object?> data) {
    _s = PorchState.fromSave(data);
    _pose = 'idle';
    _pointSpotId = null;
    _abuelaArriving = false;
    _syncHighlight();
  }
}
