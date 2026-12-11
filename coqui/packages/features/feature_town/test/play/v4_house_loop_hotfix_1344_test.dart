import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_migration.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/rooms/specs/bathroom.dart';
import 'package:feature_town/src/rooms/specs/bedroom.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/specs/kitchen.dart';
import 'package:feature_town/src/rooms/specs/living.dart';
import 'package:feature_town/src/rooms/specs/patio.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_shots_support.dart';

final class _TownProgressFakeStore extends FakeProgressStore
    implements TownProgressStore {
  final Set<String> _met = <String>{};
  final Set<String> _recheck = <String>{};

  @override
  bool isMet(String w) => _met.contains(w);

  @override
  bool needsSessionRecheck(String w) => _recheck.contains(w);

  @override
  void markMet(String w) {
    _met.add(w);
    _recheck.add(w);
  }

  @override
  bool isFullyLearned(String w) => (word(w)?.mouth.bien ?? 0) > 0;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {}
}

final class _EsV4Pack implements TownPack, HouseTurnsTownPack {
  _EsV4Pack._({
    required this.base,
    required this.dialogueRules,
    required this.signs,
    required this.houseTurns,
  });

  static _EsV4Pack load() {
    final base = TownShotContent.load('es');
    final dir = '${repoRoot().path}/content/town/es';
    Map<String, dynamic> readJson(String name) =>
        jsonDecode(File('$dir/$name').readAsStringSync())
            as Map<String, dynamic>;

    final rules = <TownDialogueRule>[
      for (final r in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ];
    final signsRaw = readJson('signs.json');
    final signs = <String, String>{
      for (final e in signsRaw.entries)
        if (e.value is String) e.key: e.value as String,
    };
    final turns = HouseTurns.fromJson(readJson('house_v4_turns.json'));
    return _EsV4Pack._(
      base: base.pack,
      dialogueRules: rules,
      signs: signs,
      houseTurns: turns,
    );
  }

  final FakeTownPack base;
  @override
  final List<TownDialogueRule> dialogueRules;
  @override
  final Map<String, String> signs;
  @override
  final HouseTurns houseTurns;

  @override
  Language get language => base.language;
  @override
  TownLayout get layout => base.layout;
  @override
  Map<String, TownItem> get items => base.items;
  @override
  Map<String, TownRoomLayout> get rooms => base.rooms;
  @override
  Map<String, TownNpc> get npcs => base.npcs;
  @override
  Map<int, Map<String, String>> get countWords => base.countWords;
  @override
  Map<String, String> get digitWords => base.digitWords;
}

Map<String, TownPoint> _safeSpotsForRoom(String roomId) => switch (roomId) {
  FamilyHouseBeats.frontRoomId => familyHouseFrontSafeSpots,
  FamilyHouseBeats.livingRoomId => familyHouseLivingSafeSpots,
  FamilyHouseBeats.kitchenRoomId => familyHouseKitchenSafeSpots,
  FamilyHouseBeats.patioRoomId => familyHousePatioSafeSpots,
  FamilyHouseBeats.bathroomRoomId => familyHouseBathroomSafeSpots,
  FamilyHouseBeats.bedroomRoomId => familyHouseBedroomSafeSpots,
  _ => const {},
};

void _assertRoomNpcsValid(
  FamilyHouseState state,
  String roomId,
  TownPack pack, {
  required String context,
}) {
  final npcs = FamilyHouseStage.npcsForRoom(state, roomId, pack);
  final safeSpots = _safeSpotsForRoom(roomId);
  final seenSpots = <String, String>{};
  final seenCoords = <(double, double), String>{};
  for (final entry in npcs.entries) {
    final npc = entry.value;
    if (!npc.visible) continue;
    final spotId = npc.spotId;
    expect(
      spotId,
      isNotNull,
      reason: '$context [$roomId] ${entry.key} spotId must not be null',
    );
    expect(
      safeSpots.containsKey(spotId),
      isTrue,
      reason: '$context [$roomId] ${entry.key} invalid spotId=$spotId',
    );
    expect(
      seenSpots.containsKey(spotId),
      isFalse,
      reason:
          '$context [$roomId] ${entry.key} shares spotId=$spotId with ${seenSpots[spotId]}',
    );
    seenSpots[spotId!] = entry.key;

    final pt = safeSpots[spotId]!;
    final coordKey = (pt.x, pt.y);
    expect(
      seenCoords.containsKey(coordKey),
      isFalse,
      reason:
          '$context [$roomId] ${entry.key} ($spotId) shares coords $coordKey with ${seenCoords[coordKey]}',
    );
    seenCoords[coordKey] = '${entry.key}:$spotId';

    if (npc.pose == 'pointing' || npc.pose == 'kneeling_point') {
      if (npc.pose == 'pointing') {
        expect(
          npc.pointTargetId,
          isNotNull,
          reason: '$context [$roomId] ${entry.key} pointing without target',
        );
      }
    }
  }
}

final class _PlayRunner {
  _PlayRunner({required this.pack, required this.store, required this.sex})
    : currentRoomId = FamilyHouseBeats.frontRoomId;

  final TownPack pack;
  final FakeProgressStore store;
  final CharacterSex sex;
  final List<RoomLine> emittedLines = [];
  final List<RoomLine> allEmittedLines = [];
  String currentRoomId;
  int townDay = 1;
  Map<String, Object?> worldFlags = {};
  late RoomScriptHost host;
  late FamilyHouseScript script;
  final List<RoomLine> _queue = [];

  void bootRoom(String roomId) {
    currentRoomId = roomId;
    script = FamilyHouseScript(roomId: roomId, pack: pack);
    final raw = worldFlags[HouseLoopSave.worldFlagKey];
    if (raw is Map) {
      final hs = HouseLoopSave.fromJson(Map<String, Object?>.from(raw));
      if (hs.scriptState.isNotEmpty) {
        script.restore(hs.scriptState);
      }
    }
    host = RoomScriptHost(
      script: script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(17)),
      worldFlags: worldFlags,
      progress: store,
      learnerSex: sex,
      clock: FakeClock(
        DateTime.utc(2026, 1, 1 + townDay, 9).millisecondsSinceEpoch,
      ),
      townDayOf: () => townDay,
      onLines: (lines) {
        emittedLines.addAll(lines);
        allEmittedLines.addAll(lines);
        _queue.addAll(lines);
      },
      onEnterDoor: (doorId) {
        final next = switch ((currentRoomId, doorId)) {
          (FamilyHouseBeats.frontRoomId, 'door_to_living') =>
            FamilyHouseBeats.livingRoomId,
          (FamilyHouseBeats.livingRoomId, 'door_to_front') =>
            FamilyHouseBeats.frontRoomId,
          (FamilyHouseBeats.livingRoomId, 'door_to_kitchen') =>
            FamilyHouseBeats.kitchenRoomId,
          (FamilyHouseBeats.kitchenRoomId, 'door_to_living') =>
            FamilyHouseBeats.livingRoomId,
          (FamilyHouseBeats.livingRoomId, 'door_to_patio') =>
            FamilyHouseBeats.patioRoomId,
          (FamilyHouseBeats.patioRoomId, 'door_to_living') =>
            FamilyHouseBeats.livingRoomId,
          (FamilyHouseBeats.livingRoomId, 'door_to_bathroom') =>
            FamilyHouseBeats.bathroomRoomId,
          (FamilyHouseBeats.bathroomRoomId, 'door_to_living') =>
            FamilyHouseBeats.livingRoomId,
          (FamilyHouseBeats.livingRoomId, 'door_to_bedroom') =>
            FamilyHouseBeats.bedroomRoomId,
          (FamilyHouseBeats.bedroomRoomId, 'door_to_living') =>
            FamilyHouseBeats.livingRoomId,
          _ => currentRoomId,
        };
        bootRoom(next);
      },
      onSleepAtHome: (_) {
        townDay += 1;
        host.sleepLanded();
      },
      onPersist: (flags) => worldFlags = flags,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
    );
    host.enter();
    pumpAudio();
    _assertCurrentRoom('boot:$roomId:${script.debugState.step.name}');
  }

  void pumpAudio() {
    while (_queue.isNotEmpty) {
      final line = _queue.removeAt(0);
      final key = line.lineKey ?? '';
      host.beatStarted(key);
      host.beatCompleted(key, recordWrites: line.recordOnComplete);
    }
  }

  void _assertCurrentRoom(String context) {
    _assertRoomNpcsValid(
      script.debugState,
      currentRoomId,
      pack,
      context: context,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pack = _EsV4Pack.load();

  test('pointing across all 6 rooms, Q00.1 kneeling_point, guided cross-room pointing, and zero pointing on unhelped checks', () {
    // 1) Q00.1 waving -> kneeling_point
    final q0 = FamilyHouseState()
      ..step = FamilyHouseStep.q0SayMami
      ..quest = 0;
    expect(
      FamilyHouseStage.npcsForRoom(
        q0,
        FamilyHouseBeats.frontRoomId,
        pack,
      )['mama']!.pose,
      'waving',
    );
    q0.q00MicTutorialStarted = true;
    expect(
      FamilyHouseStage.npcsForRoom(
        q0,
        FamilyHouseBeats.frontRoomId,
        pack,
      )['mama']!.pose,
      'kneeling_point',
    );

    // 2) Front room: Mamá points at door/window, Abuela points at water/plants/shutters
    final q1 = FamilyHouseState()
      ..step = FamilyHouseStep.q1TapDoor
      ..quest = 1;
    final q1Mama = FamilyHouseStage.npcsForRoom(
      q1,
      FamilyHouseBeats.frontRoomId,
      pack,
    )['mama']!;
    expect(q1Mama.pose, 'pointing');
    expect(q1Mama.pointTargetId, 'ta_fh_front_door');

    final q3 = FamilyHouseState()
      ..step = FamilyHouseStep.q3PickWater1
      ..quest = 3
      ..abuelaAt = 'porch'
      ..abuelaSpot = 'guest_abuela_spot'
      ..mamaFrontSpot = 'mama_serving_spot';
    final q3Npcs = FamilyHouseStage.npcsForRoom(
      q3,
      FamilyHouseBeats.frontRoomId,
      pack,
    );
    expect(q3Npcs['abuela']!.pose, 'pointing');
    expect(q3Npcs['abuela']!.pointTargetId, 'ta_fh_front_water');
    expect(q3Npcs['mama']!.pose, 'idle');

    final q7Close = FamilyHouseState()
      ..step = FamilyHouseStep.q7CloseWindow
      ..quest = 7
      ..abuelaAt = 'at_window'
      ..porchShutters = 'open'
      ..mamaFrontSpot = 'mama_window_chat_spot';
    final q7Npcs = FamilyHouseStage.npcsForRoom(
      q7Close,
      FamilyHouseBeats.frontRoomId,
      pack,
    );
    expect(q7Npcs['abuela']!.pose, 'pointing');
    expect(q7Npcs['abuela']!.pointTargetId, 'ta_fh_front_window');

    final q8Enter = FamilyHouseState()
      ..step = FamilyHouseStep.q8EnterLiving
      ..quest = 8
      ..porchDoor = 'open'
      ..doorMode = HouseDoorMode.guided
      ..doorTargetRoomId = FamilyHouseBeats.livingRoomId;
    final q8Npcs = FamilyHouseStage.npcsForRoom(
      q8Enter,
      FamilyHouseBeats.frontRoomId,
      pack,
    );
    expect(q8Npcs['mama']!.pose, 'pointing');
    expect(q8Npcs['mama']!.pointTargetId, 'door_to_living');
    expect(q8Npcs['mama']!.spotId, 'mama_door_spot');

    // 3) Living room: Mamá guided doorway pointing, Papá chair/sofa pointing, Mamá pointing at Papá
    final q9Enter = FamilyHouseState()
      ..step = FamilyHouseStep.q9EnterKitchen
      ..quest = 9
      ..doorMode = HouseDoorMode.guided
      ..doorTargetRoomId = FamilyHouseBeats.kitchenRoomId;
    final q9LivingNpcs = FamilyHouseStage.npcsForRoom(
      q9Enter,
      FamilyHouseBeats.livingRoomId,
      pack,
    );
    expect(q9LivingNpcs['mama']!.pose, 'pointing');
    expect(q9LivingNpcs['mama']!.pointTargetId, 'door_to_kitchen');
    expect(q9LivingNpcs['mama']!.spotId, 'mama_guide_kitchen');

    final q11Chair = FamilyHouseState()
      ..step = FamilyHouseStep.q11SitKidChair
      ..quest = 11
      ..papaLivingSpot = 'papa_sofa_spot';
    final q11Npcs = FamilyHouseStage.npcsForRoom(
      q11Chair,
      FamilyHouseBeats.livingRoomId,
      pack,
    );
    expect(q11Npcs['papa']!.pose, 'pointing');
    expect(q11Npcs['papa']!.pointTargetId, 'ta_fh_living_chair');
    expect(q11Npcs['mama']!.pose, 'idle');

    // 4) Kitchen: Abuela points at banana, Mamá points at door ONLY after banana picked up
    final q10BeforePick = FamilyHouseState()
      ..step = FamilyHouseStep.q10PickGuineo
      ..quest = 10
      ..abuelaAt = 'kitchen';
    expect(
      FamilyHouseStage.guidedDoorwayId(
        q10BeforePick,
        FamilyHouseBeats.kitchenRoomId,
        pack,
      ),
      isNull,
    );
    final q10BeforeNpcs = FamilyHouseStage.npcsForRoom(
      q10BeforePick,
      FamilyHouseBeats.kitchenRoomId,
      pack,
    );
    expect(q10BeforeNpcs['abuela']!.pose, 'pointing');
    expect(q10BeforeNpcs['abuela']!.pointTargetId, 'ta_fh_kitchen_banana');
    expect(q10BeforeNpcs['mama']!.pose, 'idle');

    final q10Holding = FamilyHouseState()
      ..step = FamilyHouseStep.q10GivePapaGuineo
      ..quest = 10
      ..abuelaAt = 'kitchen'
      ..doorMode = HouseDoorMode.guided
      ..doorTargetRoomId = FamilyHouseBeats.livingRoomId
      ..setHeld(itemId: 'item_banana', propId: 'item_banana');
    final q10HoldingNpcs = FamilyHouseStage.npcsForRoom(
      q10Holding,
      FamilyHouseBeats.kitchenRoomId,
      pack,
    );
    expect(q10HoldingNpcs['mama']!.pose, 'pointing');
    expect(q10HoldingNpcs['mama']!.pointTargetId, 'door_to_living');

    // 5) Patio: Sofía uses valid spotId 'hermana' and points on Q12.4/Q12.8; Mamá guides out on Q13.1
    final q12Water = FamilyHouseState()
      ..step = FamilyHouseStep.q12WaterFlowers
      ..quest = 12;
    final q12Npcs = FamilyHouseStage.npcsForRoom(
      q12Water,
      FamilyHouseBeats.patioRoomId,
      pack,
    );
    expect(q12Npcs['hermana']!.spotId, 'hermana');
    expect(q12Npcs['hermana']!.pose, 'pointing');
    expect(q12Npcs['hermana']!.pointTargetId, 'ta_fh_patio_flower');

    final q13Patio = FamilyHouseState()
      ..step = FamilyHouseStep.q13GoBath
      ..quest = 13
      ..doorMode = HouseDoorMode.guided
      ..doorTargetRoomId = FamilyHouseBeats.bathroomRoomId;
    final q13PatioNpcs = FamilyHouseStage.npcsForRoom(
      q13Patio,
      FamilyHouseBeats.patioRoomId,
      pack,
    );
    expect(q13PatioNpcs['mama']!.pose, 'pointing');
    expect(q13PatioNpcs['mama']!.pointTargetId, 'door_to_living');

    // 6) Bathroom & Bedroom: Mamá points at sink and bed
    final q13Bath = FamilyHouseState()
      ..step = FamilyHouseStep.q13WashHands
      ..quest = 13;
    final q13BathNpcs = FamilyHouseStage.npcsForRoom(
      q13Bath,
      FamilyHouseBeats.bathroomRoomId,
      pack,
    );
    expect(q13BathNpcs['mama']!.pose, 'pointing');
    expect(q13BathNpcs['mama']!.pointTargetId, 'ta_fh_bathroom_sink');

    final q15Bed = FamilyHouseState()
      ..step = FamilyHouseStep.q15SleepBed
      ..quest = 15;
    final q15BedNpcs = FamilyHouseStage.npcsForRoom(
      q15Bed,
      FamilyHouseBeats.bedroomRoomId,
      pack,
    );
    expect(q15BedNpcs['mama']!.pose, 'pointing');
    expect(q15BedNpcs['mama']!.pointTargetId, 'ta_fh_bedroom_bed');

    // 7) Unhelped check steps MUST NOT point before helpShown / doorWasHelped
    final unhelpedCheckRooms = <(FamilyHouseStep, String)>[
      (FamilyHouseStep.q6NeedThirst, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q7CheckVentana, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q8CheckPuerta, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q9CheckAbuela, FamilyHouseBeats.kitchenRoomId),
      (FamilyHouseStep.q10GoFrontJuice, FamilyHouseBeats.livingRoomId),
      (FamilyHouseStep.q11NeedMessy, FamilyHouseBeats.livingRoomId),
      (FamilyHouseStep.q12GoFrontWater, FamilyHouseBeats.livingRoomId),
      (FamilyHouseStep.q12Ball1, FamilyHouseBeats.patioRoomId),
      (FamilyHouseStep.q12Ball2, FamilyHouseBeats.patioRoomId),
      (FamilyHouseStep.q13NeedHungry, FamilyHouseBeats.bathroomRoomId),
      (FamilyHouseStep.q14NeedTired, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q14CheckCasa, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q14CheckCierra, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q14NeedThirstJuice, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q14CheckSilla, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q14CheckVaso, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q14CheckToma, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q15CheckAbre, FamilyHouseBeats.frontRoomId),
      (FamilyHouseStep.q15CheckSeSienta, FamilyHouseBeats.livingRoomId),
      (FamilyHouseStep.q15NeedMessySelf, FamilyHouseBeats.bathroomRoomId),
    ];
    for (final (step, roomId) in unhelpedCheckRooms) {
      final s = FamilyHouseState()
        ..step = step
        ..quest = step.questNumber
        ..porchShutters = step == FamilyHouseStep.q14NeedThirstJuice
            ? 'open'
            : 'closed'
        ..abuelaAt = step == FamilyHouseStep.q9CheckAbuela ? 'kitchen' : 'porch'
        ..doorMode =
            (step == FamilyHouseStep.q10GoFrontJuice ||
                step == FamilyHouseStep.q12GoFrontWater ||
                step == FamilyHouseStep.q13NeedHungry ||
                step == FamilyHouseStep.q15NeedMessySelf)
            ? HouseDoorMode.unhelped
            : HouseDoorMode.quiet;
      final npcs = FamilyHouseStage.npcsForRoom(s, roomId, pack);
      for (final npc in npcs.values) {
        expect(
          npc.pose,
          isNot('pointing'),
          reason: '${step.name} in $roomId must not point before helpShown',
        );
      }
    }
  });

  test('every FamilyHouseStep and V3 migration baseline emits valid, non-overlapping spotIds across all 6 rooms', () {
    // 1) All 91 V3 migration baselines
    for (final entry in FamilyHouseMigration.v3StepMap.entries) {
      final migrated = FamilyHouseState()
        ..restoreFrom({'step': entry.key, 'quest': entry.value.questNumber});
      if (migrated.step == FamilyHouseStep.q13GoBath) {
        expect(migrated.doorMode, HouseDoorMode.guided);
      }
      final canonical = FamilyHouseMigration.startRoomForStep(migrated.step);
      _assertRoomNpcsValid(
        migrated,
        canonical,
        pack,
        context: 'v3:${entry.key}->${migrated.step.name}',
      );
      for (final roomId in FamilyHouseBeats.allRoomIds) {
        _assertRoomNpcsValid(
          migrated,
          roomId,
          pack,
          context: 'v3:${entry.key}:$roomId',
        );
      }
    }

    // 2) All FamilyHouseStep.values across all 6 rooms
    for (final step in FamilyHouseStep.values) {
      final state = FamilyHouseState()
        ..step = step
        ..quest = step.questNumber;
      for (final roomId in FamilyHouseBeats.allRoomIds) {
        _assertRoomNpcsValid(
          state,
          roomId,
          pack,
          context: 'default:${step.name}',
        );
      }
    }
  });

  test('Q03.1 water prompt timing, asksForAction on prompts, immediate need cues, recipient highlights, Q06.4 decline spots, and full playthrough spot validity', () {
    final store = _TownProgressFakeStore();
    final runner = _PlayRunner(
      pack: pack,
      store: store,
      sex: CharacterSex.male,
    );
    runner.bootRoom(FamilyHouseBeats.frontRoomId);

    void stepCheck(String label) => runner._assertCurrentRoom(label);

    // Q00.1
    expect(runner.host.tapNpc('mama'), isTrue);
    runner.pumpAudio();
    stepCheck('q00_tap');
    runner.host.submitSpeechReply(transcript: 'mami', recognized: true);
    runner.pumpAudio();
    stepCheck('q01_start');

    // Q01..Q02
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q01_2');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    stepCheck('q01_3');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q01_4');
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    stepCheck('q02_2');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q02_3');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    // Closing door at Q02.3 -> Q03.1 immediately speaks q03_1_u1 + q03_1_u2 (asksForAction: true)
    runner.emittedLines.clear();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q03_1');
    expect(runner.script.debugState.step, FamilyHouseStep.q3PickWater1);
    final q031u2BeforeTap = runner.emittedLines
        .where((l) => l.lineKey == 'q03_1_u2')
        .toList();
    expect(q031u2BeforeTap.length, 1);
    expect(q031u2BeforeTap.single.asksForAction, isTrue);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.guestAbuelaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    // Tapping water at Q03.1 MUST NOT replay q03_1_u2; Q03.2 has highlight + immediate cue + timeout
    runner.emittedLines.clear();
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    stepCheck('q03_2');
    expect(runner.emittedLines.any((l) => l.lineKey == 'q03_1_u2'), isFalse);
    expect(runner.script.debugState.step, FamilyHouseStep.q3GiveAbuela1);
    expect(runner.script.highlightTargetId, FamilyHouseBeats.guestAbuelaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.guestAbuelaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q03_3');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    stepCheck('q03_4');
    expect(runner.script.highlightTargetId, FamilyHouseBeats.guestAbuelaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q04_1');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstJuice);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.guestAbuelaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    stepCheck('q04_2');
    expect(runner.script.highlightTargetId, FamilyHouseBeats.guestAbuelaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstJuice);
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q04_3');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstJuice);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.companionMamaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    stepCheck('q04_4');
    expect(runner.script.highlightTargetId, FamilyHouseBeats.companionMamaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstJuice);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.companionMamaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapNpc('mama');
    runner.pumpAudio();
    stepCheck('q04_5');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.companionMamaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    stepCheck('q04_6');
    expect(runner.script.highlightTargetId, FamilyHouseBeats.companionMamaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.companionMamaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    runner.host.tapNpc('mama');
    runner.pumpAudio();
    stepCheck('q05_1');

    // Q05
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    stepCheck('q05_2');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('plant_big_planter');
    runner.pumpAudio();
    stepCheck('q05_3');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('plant_small_pot_2');
    runner.pumpAudio();
    stepCheck('q05_4');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    stepCheck('q05_5');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('plant_small_pot_2');
    runner.pumpAudio();
    stepCheck('q06_1');

    // Q06.1 -> Q06.4 decline walk check: Abuela does NOT stand on Mamá's spot
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q06_3');
    runner.host.drinkHeld();
    runner.pumpAudio();
    stepCheck('q06_4');
    runner.host.pickChoice('no');
    final declineNpcs = runner.script.npcs;
    expect(declineNpcs['abuela']!.spotId, isNot('mama_serving_spot'));
    expect(declineNpcs['abuela']!.spotId, isNot(declineNpcs['mama']!.spotId));
    stepCheck('q06_4_decline');
    runner.host.checkTimeout();
    runner.pumpAudio();
    stepCheck('q07_1');

    // Q07.1 immediate messy cue on chair glass
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.messy);
    expect(
      runner.script.activeNeedCue?.targetId,
      'ta_fh_front_chair_empty_glass',
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_chair_empty_glass');
    runner.pumpAudio();
    stepCheck('q07_2');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_side_table');
    runner.pumpAudio();
    stepCheck('q07_3');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q07_4');
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    stepCheck('q07_5');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    stepCheck('q07_6');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    stepCheck('q07_7');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    stepCheck('q08_1');

    // Q08
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('ta_fh_front_house');
    runner.pumpAudio();
    stepCheck('q08_2');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q08_3');
    runner.host.tapNpc('papa');
    runner.pumpAudio();
    stepCheck('q08_4');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q08_5');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q09_1');

    // Q09
    runner.host.tapDoor('door_to_kitchen');
    runner.pumpAudio();
    stepCheck('q09_2');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q09_3');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.hungry);
    expect(runner.script.activeNeedCue?.targetId, 'player');
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    stepCheck('q09_4');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q09_5');
    runner.host.drinkHeld();
    runner.pumpAudio();
    stepCheck('q09_6');
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    stepCheck('q09_7');
    runner.host.drinkHeld();
    runner.pumpAudio();
    stepCheck('q10_1');

    // Q10
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('kitchen_guineo');
    runner.pumpAudio();
    stepCheck('q10_1_held');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q10_2');
    expect(runner.script.highlightTargetId, FamilyHouseBeats.guestPapaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.hungry);
    expect(runner.script.activeNeedCue?.targetId, FamilyHouseBeats.guestPapaId);
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapNpc('papa');
    runner.pumpAudio();
    stepCheck('q10_3');
    runner.host.tapDoor('door_to_front');
    runner.pumpAudio();
    stepCheck('q10_3_front');
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    stepCheck('q10_4_front');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q10_4');
    expect(runner.script.highlightTargetId, FamilyHouseBeats.guestPapaId);
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstJuice);
    expect(runner.script.activeNeedCue?.targetId, FamilyHouseBeats.guestPapaId);
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapNpc('papa');
    runner.pumpAudio();
    stepCheck('q11_1');

    // Q11.1 held glass updates needCue & highlightTargetId
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.messy);
    expect(runner.script.activeNeedCue?.targetId, 'ta_fh_living_empty_glass');
    runner.host.tapProp('living_empty_glass');
    runner.pumpAudio();
    stepCheck('q11_1_held');
    expect(runner.script.activeNeedCue?.targetId, 'ta_fh_living_table');
    runner.host.tapProp('living_table');
    runner.pumpAudio();
    stepCheck('q11_2');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('living_chair');
    runner.pumpAudio();
    stepCheck('q11_3');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.tired);
    expect(
      runner.script.activeNeedCue?.targetId,
      FamilyHouseBeats.companionMamaId,
    );
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('living_chair');
    runner.pumpAudio();
    stepCheck('q11_4');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('living_sofa');
    runner.pumpAudio();
    stepCheck('q12_1');

    // Q12
    runner.host.tapDoor('door_to_front');
    runner.pumpAudio();
    stepCheck('q12_1_front');
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    stepCheck('q12_2_front');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q12_2_living');
    runner.host.tapDoor('door_to_patio');
    runner.pumpAudio();
    stepCheck('q12_3');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.emittedLines.clear();
    runner.host.tapNpc('hermana');
    runner.pumpAudio();
    stepCheck('q12_4');
    final q123u3Lines = runner.emittedLines
        .where((l) => l.lineKey == 'q12_3_u3')
        .toList();
    expect(q123u3Lines.length, 1);
    expect(q123u3Lines.single.asksForAction, isTrue);
    expect(runner.script.highlightTargetId, 'ta_fh_patio_flower');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.thirstWater);
    expect(runner.script.activeNeedCue?.targetId, 'ta_fh_patio_flower');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));

    // 10s timeout on q12WaterFlowers replays q12_3_u3 with asksForAction: true
    runner.emittedLines.clear();
    runner.host.checkTimeout();
    runner.pumpAudio();
    final q123u3Replay = runner.emittedLines
        .where((l) => l.lineKey == 'q12_3_u3')
        .toList();
    expect(q123u3Replay.length, 1);
    expect(q123u3Replay.single.asksForAction, isTrue);

    runner.host.tapProp('patio_flowers');
    runner.pumpAudio();
    stepCheck('q12_5');
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    while (runner.script.debugState.step == FamilyHouseStep.q12Ball1 ||
        runner.script.debugState.step == FamilyHouseStep.q12Ball2 ||
        runner.script.debugState.step == FamilyHouseStep.q12Ball3) {
      stepCheck('q12_${runner.script.debugState.step.name}');
      final target = runner.script.highlightTargetId ?? 'ta_fh_patio_ball';
      final prop = target == 'ta_fh_patio_ball_small'
          ? 'patio_ball_small'
          : 'patio_ball_big';
      runner.host.tapProp(prop);
      runner.pumpAudio();
    }
    stepCheck('q12_10');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapNpc('hermana');
    runner.pumpAudio();
    stepCheck('q13_1');

    // Q13
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q13_1_living');
    runner.host.tapDoor('door_to_bathroom');
    runner.pumpAudio();
    stepCheck('q13_2');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('bathroom_sink');
    runner.pumpAudio();
    stepCheck('q13_3');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q13_3_living');
    runner.host.tapDoor('door_to_kitchen');
    runner.pumpAudio();
    stepCheck('q13_4');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    stepCheck('q13_4_held');
    runner.host.drinkHeld();
    runner.pumpAudio();
    stepCheck('q14_1');

    // Q14
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q14_1_living');
    runner.host.tapDoor('door_to_front');
    runner.pumpAudio();
    stepCheck('q14_2');
    runner.host.tapProp('porch_chair_kid');
    runner.pumpAudio();
    stepCheck('q14_3');
    runner.host.tapProp('ta_fh_front_house');
    runner.pumpAudio();
    stepCheck('q14_4');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q14_6');
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    stepCheck('q14_7');
    runner.host.tapProp('porch_chair_kid');
    runner.pumpAudio();
    stepCheck('q14_8');
    runner.host.tapProp('porch_chair_empty_glass');
    runner.pumpAudio();
    stepCheck('q14_9');
    runner.host.drinkHeld();
    runner.pumpAudio();
    stepCheck('q14_10');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    runner.host.checkTimeout();
    runner.pumpAudio();
    stepCheck('q15_1');

    // Q15
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q15_2');
    runner.host.tapProp('living_chair');
    runner.pumpAudio();
    stepCheck('q15_3');
    runner.host.tapDoor('door_to_bathroom');
    runner.pumpAudio();
    stepCheck('q15_3_bath');
    runner.host.tapProp('bathroom_sink');
    runner.pumpAudio();
    stepCheck('q15_4_bath');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    stepCheck('q15_4_living');
    runner.host.tapDoor('door_to_bedroom');
    runner.pumpAudio();
    stepCheck('q15_5');
    expect(runner.script.checkTimeout, const Duration(seconds: 10));
    runner.host.tapProp('bedroom_bed');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q15Done);

    // Every action-prompting beat key was emitted with asksForAction: true at least once.
    const expectedActionBeats = <String>[
      'q01_1_u2',
      'q01_2_u1',
      'q01_4_u3',
      'q02_2_u1',
      'q02_3_u1',
      'q03_1_u2',
      'q03_3_u1',
      'q04_1_u2',
      'q04_2_u3',
      'q04_5_u1',
      'q05_1_u1',
      'q05_2_u1',
      'q05_3_u1',
      'q05_4_u1',
      'q07_1_u1',
      'q07_2_u1',
      'q07_4_u1',
      'q07_5_u1',
      'q07_6_u1',
      'q07_7_u1',
      'q08_1_u1',
      'q08_2_u1',
      'q08_3_u1',
      'q08_4_u1',
      'q08_5_u1',
      'q09_1_u1',
      'q09_2_u1',
      'q09_4_u1',
      'q09_6_u1',
      'q10_1_u2',
      'q10_3_u1',
      'q11_1_u1',
      'q11_2_u1',
      'q11_3_u1',
      'q11_4_u1',
      'q12_1_u1',
      'q12_2_u1',
      'q12_3_u1',
      'q12_3_u3',
      'q13_1_u1',
      'q13_1_u2',
      'q13_2_u1',
      'q13_3_u1',
      'q14_1_u1',
      'q14_3_u1',
      'q14_4_u1',
      'q14_6_u1',
      'q14_7_u1',
      'q14_8_u1',
      'q14_9_u1',
      'q14_10_u1',
      'q15_1_u1',
      'q15_2_u1',
      'q15_3_u1',
      'q15_4_u1',
      'q15_5_u1',
    ];
    bool matchesBase(String? key, String base) =>
        key == base || key == '${base}_boy' || key == '${base}_girl';

    for (final beatKey in expectedActionBeats) {
      final matching = runner.allEmittedLines
          .where((l) => matchesBase(l.lineKey, beatKey))
          .toList();
      expect(
        matching,
        isNotEmpty,
        reason: '$beatKey should be emitted in playthrough',
      );
      expect(
        matching.every((l) => l.asksForAction),
        isTrue,
        reason: '$beatKey must have asksForAction: true',
      );
    }
    for (final ballGroup in [
      ['q12_6_u1', 'q12_6_u2'],
      ['q12_7_u1', 'q12_7_u2'],
    ]) {
      final matching = runner.allEmittedLines
          .where((l) => ballGroup.any((b) => matchesBase(l.lineKey, b)))
          .toList();
      expect(matching, isNotEmpty, reason: '$ballGroup should be emitted');
      expect(matching.every((l) => l.asksForAction), isTrue);
    }

    // Explicit Q12.8 GG draw check: emits q12_8_u1 with asksForAction: true + Sofía points + 10s timeout.
    final ggRunner = _PlayRunner(
      pack: pack,
      store: _TownProgressFakeStore(),
      sex: CharacterSex.female,
    );
    ggRunner.bootRoom(FamilyHouseBeats.patioRoomId);
    ggRunner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q12Ball2
            ..quest = 12
            ..q12Draw = 'GG')
          .toJson(),
    );
    ggRunner.emittedLines.clear();
    expect(ggRunner.host.tapProp('patio_ball_big'), isTrue);
    ggRunner.pumpAudio();
    expect(ggRunner.script.debugState.step, FamilyHouseStep.q12Ball3);
    expect(
      ggRunner.emittedLines
          .where((l) => matchesBase(l.lineKey, 'q12_8_u1'))
          .single
          .asksForAction,
      isTrue,
    );
    expect(ggRunner.script.npcs['hermana']!.pose, 'pointing');
    expect(
      ggRunner.script.npcs['hermana']!.pointTargetId,
      'ta_fh_patio_ball_small',
    );
    expect(ggRunner.script.checkTimeout, const Duration(seconds: 10));
  });
}
