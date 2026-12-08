import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_shots_support.dart';

typedef _P = PorchRoomScript;

const _mamaKeys = [
  'enter_porch',
  'window_hint',
  'cheer_door',
  'cheer_window',
  'window_chat_mama',
  'first_slam_mama',
  'second_slam_mama',
  'verb_close',
  'all_plants_watered_mama',
  'pickup_water',
  'pickup_drinking_glass',
  'pickup_juice',
  'mama_catches_alert',
  'mama_catches_reclaim',
  'mama_cheers_chair',
  'mama_cheers_juice',
  'mama_refuses_water',
  'mama_asks_juice',
  'mama_walk_inside',
  'prank_tap_mama_laugh',
  'mama_spots_moustache',
];

const _abuelaKeys = [
  'abuela_at_door',
  'water_offer',
  'knock_unheard',
  'window_chat_abuela',
  'reopen_abuela',
  'water_plant_1',
  'water_plant_2',
  'water_plant_3',
  'water_plant_4',
  'bottle_refill_offer',
  'bottle_refilled',
  'abuela_water_cheer',
  'abuela_invites_sit',
  'abuela_sees_you',
  'abuela_invites_inside',
  'drink_cheer',
];

const _words = [
  'item_water',
  'item_drinking_glass',
  'item_juice',
  'item_table',
  'item_chair',
  'item_plant',
  'verb_drink_take',
];

FakeTownPack _loadPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  Map<String, dynamic> json(String file) =>
      jsonDecode(File('$dir/$file').readAsStringSync()) as Map<String, dynamic>;
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.rooms,
    npcs: base.npcs,
    dialogueRules: [
      for (final rule in json('dialogue_rules.json')['rules'] as List<dynamic>)
        TownDialogueRule.fromJson(rule as Map<String, dynamic>),
    ],
    signs: {
      for (final e in json('signs.json').entries)
        if (e.value is String) e.key: e.value as String,
    },
  );
}

/// A script that does only what a test tells it to.
class _Probe extends RoomScript {
  void Function(RoomCtx c)? act;

  @override
  String get roomId => 'probe_room';
  @override
  String get companionId => 'mama';

  int _calls = 0;

  bool _run(RoomCtx c) {
    _calls++;
    act?.call(c);
    return true;
  }

  @override
  void onEnter(RoomCtx c) => _run(c);
  @override
  bool onTapProp(RoomCtx c, String propId) => _run(c);
  @override
  bool onTapChair(RoomCtx c, String chairId) => _run(c);
  @override
  bool onTapNpc(RoomCtx c, String npcId) => _run(c);
  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => _run(c);
  @override
  bool onTapSelf(RoomCtx c) => _run(c);
  @override
  bool onDrinkHeld(RoomCtx c) => _run(c);
  @override
  bool onPutDownHeld(RoomCtx c) => _run(c);
  @override
  void onIdle(RoomCtx c) => _run(c);

  @override
  List<QuestCard> get quests => const [
    QuestCard(
      id: 'probe_quest',
      labelKey: 'probe_sign',
      isDone: true,
      stepsDone: 1,
      stepsTotal: 1,
      provesWordIds: ['word_a', 'word_b'],
    ),
  ];
  @override
  Map<String, NpcStageView> get npcs => const {};
  @override
  HeldItemView? get heldItem => null;
  @override
  Set<String> get playerCosmetics => const {};
  @override
  Map<String, String> get propStates => const {};
  @override
  Set<String> get hiddenDoorwayIds => const {};
  @override
  Map<String, RoomTarget> get targets => const {};
  @override
  String? get highlightTargetId => null;
  @override
  String? get playerSeatId => null;
  @override
  Map<String, Object?> save() => {'probe': _calls};
  @override
  void restore(Map<String, Object?> data) {}
}

/// A host and everything it reports.
class _Rig {
  _Rig(
    this.script,
    TownPack pack, {
    Map<String, Object?> worldFlags = const {},
    Future<bool?> Function(String)? onAsk,
  }) {
    host = RoomScriptHost(
      script: script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng()),
      worldFlags: worldFlags,
      onLines: batches.add,
      onPersist: persisted.add,
      markWordMet: met.add,
      onQuestDone: cards.add,
      onEnterDoor: doors.add,
      onAsk: onAsk,
    );
  }

  final RoomScript script;
  late final RoomScriptHost host;
  final List<List<RoomLine>> batches = [];
  final List<Map<String, Object?>> persisted = [];
  final List<String> met = [];
  final List<QuestCard> cards = [];
  final List<String> doors = [];

  /// Runs [act] as one handler call and returns the lines it produced.
  List<RoomLine> run(void Function(RoomCtx c) act) {
    final before = batches.length;
    (script as _Probe).act = act;
    host.tapSelf();
    return batches.length == before ? const [] : batches.last;
  }
}

TownDialogueRule _rule(String id, Map<String, Object?> criteria) =>
    TownDialogueRule(
      id: id,
      criteria: {'event': 'quest', ...criteria},
      template: 'line $id',
      clipId: 'clip_$id',
    );

Set<String> _doneIds(RoomScript s) => {
  for (final q in s.quests)
    if (q.isDone) q.id,
};

void main() {
  late FakeTownPack pack;
  setUpAll(() => pack = _loadPack());

  test('every porch line and word resolves to text and a clip', () {
    final porch = _Rig(_PorchProbe(), pack);
    final elsewhere = _Rig(_Probe(), pack);
    for (final (speaker, keys) in [
      ('mama', _mamaKeys),
      ('abuela', _abuelaKeys),
    ]) {
      for (final key in keys) {
        final lines = porch.run((c) => c.say(key, speakerId: speaker));
        expect(lines, hasLength(1), reason: key);
        expect(lines.single.lineKey, key);
        expect(lines.single.speakerId, speaker, reason: key);
        expect(lines.single.text, isNotEmpty, reason: key);
        expect(lines.single.clipId, isNotEmpty, reason: key);
        // The porch's own rules are not offered to another room.
        expect(elsewhere.run((c) => c.say(key)), isEmpty, reason: key);
      }
    }
    for (final word in _words) {
      final line = porch.run((c) => c.sayWord(word)).single;
      expect(line.wordId, word);
      expect(line.provesWordIds, [word]);
      expect(line.text, isNotEmpty, reason: word);
      expect(line.clipId, isNotEmpty, reason: word);
    }
  });

  test('a word is labelled the way a free tap labels it', () {
    final rig = _Rig(_Probe(), pack);
    var checked = 0;
    for (final item in pack.items.values) {
      if ((item.forms['clipId'] ?? '').isEmpty) continue;
      final line = rig.run((c) => c.sayWord(item.id, speakerId: 'mama'));
      expect(line.single.text, TownA1Teacher.spokenItemLabel(item));
      expect(line.single.speakerId, 'mama');
      checked++;
    }
    expect(checked, greaterThan(50));
  });

  test('a missing line or word queues nothing and sends no batch', () {
    final rig = _Rig(_Probe(), pack);
    rig.run((c) {
      c.say('no_such_line');
      c.sayWord('no_such_word');
    });
    expect(rig.batches, isEmpty);
    expect(rig.persisted, hasLength(1));
  });

  test('the speaker is preferred, then nobody, then anyone', () {
    final rig = _Rig(
      _Probe(),
      FakeTownPack(
        dialogueRules: [
          _rule('by_mama', const {'beat': 'k', 'speaker': 'mama'}),
          _rule('by_abuela', const {'beat': 'k', 'speaker': 'abuela'}),
          _rule('other_room', const {'beat': 'k', 'room': 'elsewhere'}),
          _rule('open', const {'lineKey': 'm'}),
          _rule('open_abuela', const {'beat': 'm', 'speaker': 'abuela'}),
          _rule('only_abuela', const {
            'speaker': 'abuela',
            'provesWords': ['word_a', 7],
          }),
        ],
      ),
    );
    expect(
      rig.run((c) => c.say('k', speakerId: 'abuela')).single.clipId,
      'clip_by_abuela',
    );
    final open = rig.run((c) => c.say('m', speakerId: 'mama')).single;
    expect(open.clipId, 'clip_open');
    expect(open.speakerId, 'mama');
    final any = rig.run((c) => c.say('only_abuela', speakerId: 'mama')).single;
    expect(any.speakerId, 'abuela');
    expect(any.provesWordIds, ['word_a']);
    expect(rig.run((c) => c.say('open')).single.speakerId, 'mama');
    // The host leaves spoken words to the audio channel.
    expect(rig.met, isEmpty);
  });

  test('an arrival line marks no words, a quest line keeps its own', () {
    final rig = _Rig(
      _Probe(),
      FakeTownPack(
        dialogueRules: [
          _rule('hello', const {
            'quest': 'arrival',
            'provesWords': ['word_a'],
          }),
          _rule('task', const {
            'quest': 'some_quest',
            'provesWords': ['word_b'],
          }),
        ],
      ),
    );
    final hello = rig.run((c) => c.say('hello')).single;
    expect(hello.clipId, 'clip_hello');
    expect(hello.provesWordIds, isEmpty);
    expect(rig.run((c) => c.say('task')).single.provesWordIds, ['word_b']);
  });

  test('a direct tap is never silent, however often it is repeated', () {
    final rig = _Rig(_P(), pack);
    for (var i = 0; i < 3; i++) {
      rig.host.tapDoor(_P.livingDoorwayId);
      expect(rig.batches, hasLength(i + 1));
      expect(rig.batches.last.map((l) => l.lineKey), contains('knock_unheard'));
    }
  });

  test('one call sends its lines as one batch, in order', () {
    final rig = _Rig(_P(), pack);
    expect(rig.host.tapProp(_P.shuttersFixtureId), isTrue);
    expect(rig.host.tapDoor(_P.livingDoorwayId), isTrue);
    for (final tap in [_P.waterBottleId, _P.waterGlassId, _P.waterGlassId]) {
      rig.host.tapProp(tap);
    }
    rig.host.drinkHeld();
    rig.host.tapProp(_P.mamaJuiceId);
    rig.host.tapNpc(_P.companionMamaId);
    for (final tap in [_P.waterBottleId, _P.waterGlassId, _P.waterGlassId]) {
      rig.host.tapProp(tap);
    }
    expect(rig.host.tapNpc(_P.guestAbuelaId), isTrue);
    final before = rig.batches.length;
    expect(rig.host.tapChair(_P.kidChairFixtureId), isTrue);
    expect(rig.batches, hasLength(before + 1));
    expect(rig.batches.last.map((l) => l.lineKey), [
      'mama_cheers_chair',
      'abuela_invites_inside',
    ]);
    expect(rig.cards.map((q) => q.id), [
      _P.questCallAbuelaId,
      _P.questEveryoneThirstyId,
    ]);
  });

  test('a call persists only a real change, and idle never persists', () {
    final rig = _Rig(_P(), pack, worldFlags: const {'other': 'kept'});
    var notified = 0;
    rig.host.addListener(() => notified++);
    rig.host.enter();
    expect(rig.persisted, hasLength(1));
    rig.host.tapProp(_P.shuttersFixtureId);
    expect(rig.persisted, hasLength(2));
    expect(
      RoomScriptHost.worldFlagKey(_P.porchRoomId),
      'quest.${_P.porchRoomId}',
    );

    // The idle routine is cosmetic: it writes nothing, however often it runs.
    for (var i = 0; i < 5; i++) {
      rig.host.idle();
    }
    expect(rig.persisted, hasLength(2));

    // A tap that changes nothing writes nothing (the first one catches up with
    // whatever the idle routine moved).
    rig.host.tapSelf();
    final settled = rig.persisted.length;
    rig.host.tapSelf();
    rig.host.putDownHeld();
    expect(rig.persisted, hasLength(settled));
    expect(notified, 10);

    // A real change writes once.
    rig.host.tapProp(_P.waterBottleId);
    expect(rig.persisted, hasLength(settled + 1));
    final flags = rig.persisted.last;
    expect(flags['other'], 'kept');
    expect(flags['quest.family_house_front'], rig.script.save());
    expect(rig.host.world.flags, flags);
    expect(rig.host.world.pack, same(pack));

    final decoded = jsonDecode(jsonEncode(flags)) as Map<String, dynamic>;
    final again = _Rig(_P(), pack, worldFlags: decoded);
    expect(again.script.save(), rig.script.save());
    // A restored room writes nothing until something changes.
    again.host.tapSelf();
    expect(again.persisted, isEmpty);
  });

  test('done marks the quest words once and reports the card once', () {
    final rig = _Rig(_Probe(), pack);
    rig.run((c) {
      c.done('probe_quest');
      c.done('probe_quest');
    });
    rig.run((c) => c.done('probe_quest'));
    expect(rig.met, ['word_a', 'word_b']);
    expect(rig.cards.map((q) => q.id), ['probe_quest']);
  });

  test('a door opens only after everything else the call did', () {
    final order = <String>[];
    final script = _Probe();
    final host = RoomScriptHost(
      script: script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng()),
      worldFlags: const {},
      onLines: (_) => order.add('lines'),
      onPersist: (_) => order.add('persist'),
      markWordMet: (_) => order.add('word'),
      onQuestDone: (_) => order.add('quest'),
      onEnterDoor: (id) => order.add('door:$id'),
    )..addListener(() => order.add('notify'));
    script.act = (c) {
      c.enterDoor('some_door');
      c.sayWord('item_water');
      c.done('probe_quest');
    };
    host.tapDoor('some_door');
    expect(order, [
      'lines',
      'word',
      'word',
      'quest',
      'persist',
      'notify',
      'door:some_door',
    ]);
    // The door is not remembered for the next call.
    order.clear();
    script.act = null;
    host.tapSelf();
    expect(order, ['persist', 'notify']);
  });

  test('doors are forwarded, and a prompt is null until one exists', () async {
    final rig = _Rig(_Probe(), pack);
    rig.run((c) => c.enterDoor('some_door'));
    expect(rig.doors, ['some_door']);
    expect(await rig.host.ask('prompt'), isNull);
    final asking = _Rig(_Probe(), pack, onAsk: (key) async => key == 'yes');
    expect(await asking.host.ask('yes'), isTrue);
  });

  group('a v:1 save from the older engine', () {
    _Rig load(Map<String, Object?> payload) =>
        _Rig(_P(), pack, worldFlags: {'quest.family_house_front': payload});

    test('fresh', () {
      final s = load(v1Fresh).script;
      expect(s.save(), {..._P().save(), 'entered': true});
    });

    test('after the first quest', () {
      final rig = load(v1AfterCallAbuela);
      final s = rig.script;
      expect(_doneIds(s), {_P.questCallAbuelaId});
      expect(s.propStates[_P.doorFixtureId], 'open');
      expect(s.propStates[_P.shuttersFixtureId], 'open');
      expect(s.npcs[_P.guestAbuelaId]!.location, 'porch');
      expect(s.save()['doorUnlocked'], isTrue);
      rig.host.enter();
      expect(rig.batches, isEmpty);
      expect(rig.cards, isEmpty);
    });

    test('after the second quest', () {
      final s = load(v1AfterThirst).script;
      expect(_doneIds(s), {_P.questCallAbuelaId, _P.questEveryoneThirstyId});
      expect(s.quests, hasLength(6));
      expect(s.propStates[_P.waterBottleId], 'pours:1');
      expect(s.propStates[_P.waterGlassId], 'water');
      expect(s.propStates[_P.mamaJuiceId], 'juice');
      expect(s.npcs[_P.guestAbuelaId]!.location, 'at_window');
      expect(s.hiddenDoorwayIds, isEmpty);
      expect(s.save()['windowChatSaid'], isTrue);
      expect(s.save()['pickedUp'], isEmpty);
      for (final flag in [
        'kidDrank',
        'mamaGotJuice',
        'abuelaGotWater',
        'kidSat',
      ]) {
        expect(s.save()[flag], isTrue, reason: flag);
      }
    });

    test('after the plants and the shutters, and it can be finished', () {
      final rig = load(v1AfterPlantsAndShutters);
      final s = rig.script;
      expect(_doneIds(s), {
        _P.questCallAbuelaId,
        _P.questEveryoneThirstyId,
        _P.questThirstyPlantsId,
        _P.questShutterPrankId,
      });
      for (final plant in _P.plantIds) {
        expect(s.propStates[plant], 'blooming');
      }
      expect(s.propStates[_P.waterBottleId], 'pours:0');
      expect(s.save()['slams'], 2);
      expect(s.save()['reopened'], isTrue);

      rig.host.idle();
      expect(rig.host.tapProp(_P.mamaJuiceId), isTrue);
      expect(rig.host.drinkHeld(), isTrue);
      expect(rig.host.putDownHeld(), isTrue);
      rig.host.tapProp(_P.shuttersFixtureId);
      rig.host.tapDoor(_P.livingDoorwayId);
      expect(_doneIds(s), hasLength(6));
      expect(rig.cards.map((q) => q.id), [
        _P.questMamaJuicePrankId,
        _P.questEnterHouseId,
      ]);
    });

    test('everything done', () {
      final s = load(v1Everything).script;
      expect(_doneIds(s), hasLength(6));
      expect(s.playerCosmetics, {_P.cosmeticJuiceMoustache});
      expect(s.propStates[_P.mamaJuiceId], 'empty');
      expect(s.npcs[_P.guestAbuelaId]!.location, 'holding_door');
      expect(s.save()['mamaDiscovered'], isTrue);
      expect(s.save()['stoleJuice'], isTrue);
      expect(s.save()['enteredLiving'], isTrue);
    });

    test('a held thing, one slam and the older flags carry over', () {
      final s = load({
        ...v1AfterThirst,
        'heldThingId': _P.waterBottleId,
        'counters': {'trouble_catches:slam_shutters_on_chat': 1},
        'flags': {'knocked_front_door': true, 'prank_swapped_water': true},
      }).script;
      expect(s.heldItem!.id, _P.waterBottleId);
      expect(s.heldItem!.poursLeft, 1);
      expect(s.save()['slams'], 1);
      expect(s.save()['knocked'], isTrue);
      expect(s.save()['waterSwapped'], isTrue);
    });
  });
}

/// A probe that speaks from the porch.
class _PorchProbe extends _Probe {
  @override
  String get roomId => PorchRoomScript.porchRoomId;
}

// Printed by the older room-play controller under `quest.family_house_front`.
const Map<String, Object?> v1Fresh = {
  'v': 1,
  'hasEntered': true,
  'doneQuestIds': [],
  'revealedQuestIds': ['call_abuela'],
  'activeCosmetics': [],
  'doorUnlocked': false,
  'flags': {},
  'counters': {},
  'persistentFixtures': {
    'porch_door': {'state': 'closed', 'locked': true},
    'porch_shutters': {'state': 'closed', 'locked': false},
    'plant_window_box': {'state': 'drooping', 'locked': false},
    'plant_big_planter': {'state': 'drooping', 'locked': false},
    'plant_small_pot_1': {'state': 'drooping', 'locked': false},
    'plant_small_pot_2': {'state': 'drooping', 'locked': false},
  },
  'persistentThings': {
    'porch_water_bottle': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 3,
      'liquidId': null,
    },
    'porch_water_glass': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': null,
    },
    'porch_mama_juice': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'juice',
    },
  },
  'guests': {
    'abuela': {
      'location': 'inside',
      'visible': false,
      'spotId': 'guest_abuela_spot',
    },
  },
  'revealedThings': [],
  'unlockedFixtures': [],
};

const Map<String, Object?> v1AfterCallAbuela = {
  'v': 1,
  'hasEntered': true,
  'doneQuestIds': ['call_abuela'],
  'revealedQuestIds': ['call_abuela', 'everyone_thirsty'],
  'activeCosmetics': [],
  'doorUnlocked': false,
  'flags': {},
  'counters': {},
  'persistentFixtures': {
    'porch_door': {'state': 'open', 'locked': false},
    'porch_shutters': {'state': 'open', 'locked': false},
    'plant_window_box': {'state': 'drooping', 'locked': false},
    'plant_big_planter': {'state': 'drooping', 'locked': false},
    'plant_small_pot_1': {'state': 'drooping', 'locked': false},
    'plant_small_pot_2': {'state': 'drooping', 'locked': false},
  },
  'persistentThings': {
    'porch_water_bottle': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 3,
      'liquidId': null,
    },
    'porch_water_glass': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': null,
    },
    'porch_mama_juice': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'juice',
    },
  },
  'guests': {
    'abuela': {
      'location': 'porch',
      'visible': true,
      'spotId': 'guest_abuela_spot',
    },
  },
  'revealedThings': [],
  'unlockedFixtures': ['porch_door'],
};

const Map<String, Object?> v1AfterThirst = {
  'v': 1,
  'hasEntered': true,
  'doneQuestIds': ['call_abuela', 'everyone_thirsty'],
  'revealedQuestIds': [
    'call_abuela',
    'everyone_thirsty',
    'thirsty_plants',
    'mama_juice_prank',
    'shutter_prank',
    'enter_house',
  ],
  'activeCosmetics': [],
  'doorUnlocked': true,
  'flags': {
    'kid_drank_water': true,
    'mama_got_juice': true,
    'abuela_got_water': true,
    'kid_sat_porch': true,
    'porch_door_open_for_good': true,
  },
  'counters': {},
  'persistentFixtures': {
    'porch_door': {'state': 'open', 'locked': false},
    'porch_shutters': {'state': 'closed', 'locked': false},
    'plant_window_box': {'state': 'drooping', 'locked': false},
    'plant_big_planter': {'state': 'drooping', 'locked': false},
    'plant_small_pot_1': {'state': 'drooping', 'locked': false},
    'plant_small_pot_2': {'state': 'drooping', 'locked': false},
  },
  'persistentThings': {
    'porch_water_bottle': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 1,
      'liquidId': null,
    },
    'porch_water_glass': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'water',
    },
    'porch_mama_juice': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'juice',
    },
  },
  'guests': {
    'abuela': {
      'location': 'at_window',
      'visible': true,
      'spotId': 'guest_abuela_spot',
    },
  },
  'revealedThings': [],
  'unlockedFixtures': ['porch_door'],
};

const Map<String, Object?> v1AfterPlantsAndShutters = {
  'v': 1,
  'hasEntered': true,
  'doneQuestIds': [
    'call_abuela',
    'everyone_thirsty',
    'thirsty_plants',
    'shutter_prank',
  ],
  'revealedQuestIds': [
    'call_abuela',
    'everyone_thirsty',
    'thirsty_plants',
    'mama_juice_prank',
    'shutter_prank',
    'enter_house',
  ],
  'activeCosmetics': [],
  'doorUnlocked': true,
  'flags': {
    'kid_drank_water': true,
    'mama_got_juice': true,
    'abuela_got_water': true,
    'kid_sat_porch': true,
    'porch_door_open_for_good': true,
    'shutter_prank_closed_twice': true,
    'shutter_prank_reopened': true,
  },
  'counters': {'trouble_catches:slam_shutters_on_chat': 1},
  'persistentFixtures': {
    'porch_door': {'state': 'open', 'locked': false},
    'porch_shutters': {'state': 'open', 'locked': false},
    'plant_window_box': {'state': 'blooming', 'locked': false},
    'plant_big_planter': {'state': 'blooming', 'locked': false},
    'plant_small_pot_1': {'state': 'blooming', 'locked': false},
    'plant_small_pot_2': {'state': 'blooming', 'locked': false},
  },
  'persistentThings': {
    'porch_water_bottle': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': null,
    },
    'porch_water_glass': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'water',
    },
    'porch_mama_juice': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'juice',
    },
  },
  'guests': {
    'abuela': {
      'location': 'at_window',
      'visible': true,
      'spotId': 'guest_abuela_spot',
    },
  },
  'revealedThings': [],
  'unlockedFixtures': ['porch_door'],
};

const Map<String, Object?> v1Everything = {
  'v': 1,
  'hasEntered': true,
  'doneQuestIds': [
    'call_abuela',
    'everyone_thirsty',
    'thirsty_plants',
    'shutter_prank',
    'mama_juice_prank',
    'enter_house',
  ],
  'revealedQuestIds': [
    'call_abuela',
    'everyone_thirsty',
    'thirsty_plants',
    'mama_juice_prank',
    'shutter_prank',
    'enter_house',
  ],
  'activeCosmetics': ['juice_moustache'],
  'doorUnlocked': true,
  'flags': {
    'kid_drank_water': true,
    'mama_got_juice': true,
    'abuela_got_water': true,
    'kid_sat_porch': true,
    'porch_door_open_for_good': true,
    'shutter_prank_closed_twice': true,
    'shutter_prank_reopened': true,
    'stole_mama_juice': true,
    'mama_discovered_juice_prank': true,
    'entered_living_room': true,
  },
  'counters': {'trouble_catches:slam_shutters_on_chat': 1},
  'persistentFixtures': {
    'porch_door': {'state': 'open', 'locked': false},
    'porch_shutters': {'state': 'open', 'locked': false},
    'plant_window_box': {'state': 'blooming', 'locked': false},
    'plant_big_planter': {'state': 'blooming', 'locked': false},
    'plant_small_pot_1': {'state': 'blooming', 'locked': false},
    'plant_small_pot_2': {'state': 'blooming', 'locked': false},
  },
  'persistentThings': {
    'porch_water_bottle': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': null,
    },
    'porch_water_glass': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': 'water',
    },
    'porch_mama_juice': {
      'visible': true,
      'surfaceId': 'porch_side_table',
      'poursLeft': 0,
      'liquidId': null,
    },
  },
  'guests': {
    'abuela': {
      'location': 'holding_door',
      'visible': true,
      'spotId': 'guest_abuela_spot',
    },
  },
  'revealedThings': [],
  'unlockedFixtures': ['porch_door'],
};
