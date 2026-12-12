import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart'
    show RoomHighlight, ScriptSpeechOutcome;
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_shots_support.dart';

part 'v4_build31_cases.dart';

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

final class _PlayRunner {
  _PlayRunner({required this.pack, required this.store, required this.sex})
    : currentRoomId = FamilyHouseBeats.frontRoomId;

  final TownPack pack;
  final FakeProgressStore store;
  final CharacterSex sex;
  final List<String> spokenBeats = [];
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
      onLines: _queue.addAll,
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
  }

  void pumpAudio() {
    while (_queue.isNotEmpty) {
      final line = _queue.removeAt(0);
      final key = line.lineKey ?? '';
      spokenBeats.add(key);
      host.beatStarted(key);
      host.beatCompleted(key, recordWrites: line.recordOnComplete);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pack = _EsV4Pack.load();
  _build31Cases(pack);

  test('every base beat in FamilyHouseBeats resolves for boy and girl, zero Sofía papá/mamá', () {
    final houseRules = pack.dialogueRules
        .where((r) => r.criteria['quest'] == FamilyHouseBeats.questGroupKey)
        .toList();
    expect(houseRules.length, 252);

    final byBeat = <String, TownDialogueRule>{
      for (final r in houseRules)
        if (r.criteria['beat'] case final String beat) beat: r,
    };

    for (final base in FamilyHouseBeats.allBaseBeatKeys) {
      if (byBeat.containsKey(base)) {
        final r = byBeat[base]!;
        if (r.criteria['speaker'] == 'hermana') {
          expect(r.template.toLowerCase().contains('papá'), isFalse);
          expect(r.template.toLowerCase().contains('mamá'), isFalse);
        }
      } else {
        expect(byBeat.containsKey('${base}_boy'), isTrue, reason: base);
        expect(byBeat.containsKey('${base}_girl'), isTrue, reason: base);
        expect(
          byBeat['${base}_boy']!.template.toLowerCase().contains('papá'),
          isTrue,
        );
        expect(
          byBeat['${base}_girl']!.template.toLowerCase().contains('mamá'),
          isTrue,
        );
      }
    }
  });

  test('full Day-1 listening-first playthrough Q00.1 -> Q15.6 with FakeProgressStore', () {
    final store = _TownProgressFakeStore();
    final runner = _PlayRunner(
      pack: pack,
      store: store,
      sex: CharacterSex.male,
    );
    runner.bootRoom(FamilyHouseBeats.frontRoomId);

    // Q00.1 tutorial: talk-icon tap on Mamá -> waving + bare mic + reply "Mami"
    expect(runner.script.debugState.step, FamilyHouseStep.q0SayMami);
    expect(runner.script.npcs['mama']!.pose, 'waving');
    expect(runner.script.activeNeedCue?.icon, RoomNeedIcon.talk);
    expect(runner.script.activeNeedCue?.targetId, 'mama');
    expect(runner.script.speechPrompt, isNull);
    expect(runner.host.tapNpc('mama'), isTrue);
    runner.pumpAudio();
    expect(runner.script.activeNeedCue, isNull);
    expect(runner.script.speechPrompt?.showEmptyKidMicBubble, isFalse);
    runner.host.submitSpeechReply(transcript: 'mami', recognized: true);
    runner.pumpAudio();

    // Q01.1..Q01.4
    expect(runner.script.debugState.step, FamilyHouseStep.q1TapDoor);
    expect(runner.script.softOutlineTargetIds, contains('ta_fh_front_house'));
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q1MeetAbuela);
    expect(runner.script.npcs['abuela']!.pose, 'waving');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(
      runner.script.forceWindowGuestForBeat(
        FamilyHouseBeats.abuelaWindowGoodbyeBeatKey,
      ),
      isTrue,
    );
    expect(
      runner.script.propStateOverridesForBeat(
        FamilyHouseBeats.abuelaWindowRevealBeatKey,
      ),
      const {'porch_shutters': 'open'},
    );
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();

    // Q02.2..Q02.3
    expect(runner.script.debugState.step, FamilyHouseStep.q2OpenDoor);
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();

    // Q03.1..Q03.4
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    expect(runner.script.propStates['porch_table_water'], 'hidden');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    runner.host.tapNpc('abuela');
    runner.pumpAudio();

    // Q04.1..Q04.6
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    expect(runner.script.propStates['porch_table_juice'], 'hidden');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    runner.host.tapNpc('mama');
    runner.pumpAudio();
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    runner.host.tapNpc('mama');
    runner.pumpAudio();

    // Q05.1..Q05.5
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    expect(runner.script.activeNeedCue?.targetId, 'plant_big_planter');
    runner.host.tapProp('plant_big_planter');
    runner.pumpAudio();
    expect(runner.script.activeNeedCue, isNull);
    expect(runner.script.highlightTargetId, 'plant_small_pot_1');
    expect(runner.script.softOutlineTargetIds, isEmpty);
    runner.host.tapProp('plant_small_pot_2');
    runner.pumpAudio();
    expect(runner.script.activeNeedCue?.targetId, 'plant_small_pot_1');
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    expect(runner.script.activeNeedCue?.targetId, 'plant_small_pot_1');
    runner.host.tapProp('plant_small_pot_2');
    runner.pumpAudio();

    // Q06.1..Q06.5
    expect(runner.script.debugState.step, FamilyHouseStep.q6NeedThirst);
    expect(runner.script.npcs['abuela']!.heldItemId, 'item_water');
    expect(runner.script.propStates['porch_table_water'], 'hidden');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q6DrinkWater);
    expect(runner.script.heldItem?.canConsume, isTrue);
    runner.host.drinkHeld();
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q6JuiceOffer);
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q6DrinkJuice);
    expect(runner.script.heldItem?.canConsume, isTrue);
    runner.host.drinkHeld();
    runner.pumpAudio();

    // Q07.1..Q07.7
    runner.host.tapProp('porch_chair_empty_glass');
    runner.pumpAudio();
    runner.host.tapProp('porch_side_table');
    runner.pumpAudio();
    expect(runner.script.npcs['abuela']!.pose, 'waving');
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();
    runner.host.tapProp('porch_shutters');
    runner.pumpAudio();

    // Q08.1..Q08.5
    runner.host.tapProp('ta_fh_front_house');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapNpc('papa');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();

    // Q09.1..Q09.7
    expect(runner.currentRoomId, FamilyHouseBeats.livingRoomId);
    runner.host.tapDoor('door_to_kitchen');
    runner.pumpAudio();
    expect(runner.currentRoomId, FamilyHouseBeats.kitchenRoomId);
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(runner.script.heldItem?.canConsume, isTrue);
    runner.host.drinkHeld();
    runner.pumpAudio();
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    expect(runner.script.heldItem?.canConsume, isTrue);
    runner.host.drinkHeld();
    runner.pumpAudio();

    // Q10.1..Q10.4
    runner.host.tapProp('kitchen_guineo');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapNpc('papa');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_front');
    runner.pumpAudio();
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapNpc('papa');
    runner.pumpAudio();

    // Q11.1..Q11.4
    runner.host.tapProp('living_empty_glass');
    runner.pumpAudio();
    runner.host.tapProp('living_table');
    runner.pumpAudio();
    runner.host.tapProp('living_chair');
    runner.pumpAudio();
    runner.host.tapProp('living_chair');
    runner.pumpAudio();
    expect(runner.script.npcs['papa']!.seatId, 'living_papa_sofa_seat');
    runner.host.tapProp('living_sofa');
    runner.pumpAudio();

    // Q12.1..Q12.10
    runner.host.tapDoor('door_to_front');
    runner.pumpAudio();
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_patio');
    runner.pumpAudio();
    expect(runner.script.npcs['hermana']!.pose, 'waving');
    runner.host.tapNpc('hermana');
    runner.pumpAudio();
    runner.host.tapProp('patio_flowers');
    runner.pumpAudio();
    runner.host.pickChoice('yes');
    runner.pumpAudio();
    while (runner.script.debugState.step == FamilyHouseStep.q12Ball1 ||
        runner.script.debugState.step == FamilyHouseStep.q12Ball2 ||
        runner.script.debugState.step == FamilyHouseStep.q12Ball3) {
      final target = runner.script.highlightTargetId ?? 'ta_fh_patio_ball';
      final prop = target == 'ta_fh_patio_ball_small'
          ? 'patio_ball_small'
          : 'patio_ball_big';
      runner.host.tapProp(prop);
      runner.pumpAudio();
    }
    expect(runner.script.npcs['hermana']!.pose, 'waving');
    runner.host.tapNpc('hermana');
    runner.pumpAudio();

    // Q13.1..Q13.4
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_bathroom');
    runner.pumpAudio();
    runner.host.tapProp('bathroom_sink');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_kitchen');
    runner.pumpAudio();
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(runner.script.heldItem?.canConsume, isTrue);
    runner.host.drinkHeld();
    runner.pumpAudio();

    // Q14.1..Q14.10
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_front');
    runner.pumpAudio();
    expect(runner.script.hiddenDoorwayIds, contains('door_to_living'));
    expect(runner.script.propStates['porch_shutters'], 'closed');
    runner.host.tapProp('porch_chair_kid');
    runner.pumpAudio();
    runner.host.tapProp('ta_fh_front_house');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    runner.host.tapProp('porch_chair_kid');
    runner.pumpAudio();
    runner.host.tapProp('porch_chair_empty_glass');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q14CheckToma);
    expect(runner.script.heldItem?.canConsume, isTrue);
    runner.host.drinkHeld();
    runner.pumpAudio();
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(runner.script.debugState.q14DuskPausePending, isTrue);
    runner.host.checkTimeout();
    runner.pumpAudio();
    expect(runner.script.propStates['porch_shutters'], 'open');

    // Q15.1..Q15.6
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapProp('living_chair');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_bathroom');
    runner.pumpAudio();
    runner.host.tapProp('bathroom_sink');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    runner.host.tapDoor('door_to_bedroom');
    runner.pumpAudio();
    runner.host.tapProp('bedroom_bed');
    runner.pumpAudio();

    expect(runner.script.debugState.step, FamilyHouseStep.q15Done);
    expect(runner.script.yieldsToFreeRoam, isTrue);
    expect(runner.townDay, 2);

    for (final w in FamilyHouseBeats.porch25WordIds) {
      final key = pack.items[w]!.progressKey;
      final rec = store.word(key);
      expect(rec, isNotNull, reason: '$w ($key)');
      expect(
        rec!.oida + rec.ear.n,
        greaterThanOrEqualTo(1),
        reason: '$w ($key)',
      );
      expect(rec.ear.etapa, greaterThanOrEqualTo(1), reason: '$w ($key)');
      expect(rec.mouth.n, 0, reason: '$w ($key) Day 1 mouth=0');
    }
    expect(store.isMet(pack.items['adv_well']!.progressKey), isFalse);
    expect(store.isMet(pack.items['phrase_please']!.progressKey), isFalse);
    expect(store.isMet(pack.items['phrase_how_are_you']!.progressKey), isFalse);

    final stages = TownA1Layer.extractStages(pack);
    final a1Core = stages.first.coreItems;
    final metCount = a1Core
        .where((item) => store.isMet(item.progressKey))
        .length;
    expect(a1Core.length, 44);
    expect(metCount, inInclusiveRange(15, 22));

    // All 7 HouseNeedFlags were proven in HouseLoopSave during Day-1 playthrough.
    final houseSave = HouseLoopSave.fromJson(
      Map<String, Object?>.from(
        runner.worldFlags[HouseLoopSave.worldFlagKey] as Map,
      ),
    );
    expect(houseSave.provenNeeds, {
      for (final f in HouseNeedFlag.values) f.key,
    });
    expect(
      store.word(pack.items['phrase_thank_you']!.progressKey)?.oida ?? 0,
      greaterThanOrEqualTo(1),
    );
  });

  test(
    'wrong ball tap at Q12.6 cancels adj_big and adj_small checks cleanly',
    () {
      final store = _TownProgressFakeStore();
      final runner = _PlayRunner(
        pack: pack,
        store: store,
        sex: CharacterSex.female,
      );
      runner.bootRoom(FamilyHouseBeats.patioRoomId);
      final s = FamilyHouseState()
        ..step = FamilyHouseStep.q12Ball1
        ..quest = 12
        ..q12Draw = 'GP';
      runner.script.restore(s.toJson());
      runner.host.tapProp('patio_ball_small');
      runner.pumpAudio();
      runner.host.tapProp('patio_ball_big');
      runner.pumpAudio();
      runner.host.tapProp('patio_ball_small');
      runner.pumpAudio();
      expect(runner.script.debugState.q12Ball1WrongCancelled, isTrue);
      expect(runner.script.debugState.q12Ball2WrongCancelled, isTrue);
      expect(runner.script.debugState.step, FamilyHouseStep.q12Goodbye);
    },
  );

  test('Q00 talk-icon tap, 2-strike tutorial, mic-unavailable path, and zero SRS writes', () {
    final store = _TownProgressFakeStore();
    var neutralTones = 0;
    final played = <RoomLine>[];
    final script = FamilyHouseScript(
      roomId: FamilyHouseBeats.frontRoomId,
      pack: pack,
    );
    final host = RoomScriptHost(
      script: script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(41)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onNeutralTone: () => neutralTones++,
      onLines: played.addAll,
      onPersist: (_) {},
    );
    host.enter();
    expect(script.debugState.turnActive, isFalse);
    expect(played, isEmpty);
    expect(host.tapNpc('mama'), isTrue);
    for (final l in List<RoomLine>.of(played)) {
      host.beatCompleted(l.lineKey ?? '', recordWrites: l.recordOnComplete);
    }
    played.clear();
    expect(script.debugState.turnActive, isTrue);
    expect(script.debugState.turnModelPlaying, isFalse);
    expect(script.checkTimeout, const Duration(seconds: 10));

    // Unusable recognition emits mama line with 0 strikes.
    host.submitSpeechReply(transcript: '...', recognized: true);
    expect(script.debugState.q00Strikes, 0);
    expect(played.any((l) => l.speakerId == 'mama'), isTrue);
    played.clear();

    // Strike 1 at 10s -> q00_1_h1, stays in Q00.
    host.checkTimeout();
    expect(script.debugState.q00Strikes, 1);
    expect(played.any((l) => l.lineKey == 'q00_1_h1'), isTrue);
    for (final l in List<RoomLine>.of(played)) {
      host.beatCompleted(l.lineKey ?? '', recordWrites: l.recordOnComplete);
    }
    played.clear();
    expect(script.debugState.step, FamilyHouseStep.q0SayMami);

    // Strike 2 at 20s -> q00_1_h2 + neutral tone + advances to Q01.1.
    host.checkTimeout();
    expect(neutralTones, 1);
    expect(played.any((l) => l.lineKey == 'q00_1_h2'), isTrue);
    expect(script.debugState.step, FamilyHouseStep.q1TapDoor);
    expect(store.word(pack.items['item_mom']!.progressKey), isNull);

    // Mic-unavailable path advances cleanly after q00_1_u1 finishes.
    final quietScript = FamilyHouseScript(
      roomId: FamilyHouseBeats.frontRoomId,
      pack: pack,
    );
    final quietLines = <RoomLine>[];
    final quietHost = RoomScriptHost(
      script: quietScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(42)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => false,
      onLines: quietLines.addAll,
      onPersist: (_) {},
    );
    quietHost.enter();
    expect(quietHost.tapNpc('mama'), isTrue);
    expect(quietScript.debugState.turnActive, isFalse);
    for (final l in List<RoomLine>.of(quietLines)) {
      quietHost.beatCompleted(
        l.lineKey ?? '',
        recordWrites: l.recordOnComplete,
      );
    }
    expect(quietScript.debugState.step, FamilyHouseStep.q1TapDoor);
  });

  test('Q05 cue/glow, Q06 badge pulse + 1.3s X walk, Q09 q10_1_u1 gating, Q12/Q14 pauses & shutters & targets', () {
    final store = _TownProgressFakeStore();
    final runner = _PlayRunner(
      pack: pack,
      store: store,
      sex: CharacterSex.male,
    );
    runner.bootRoom(FamilyHouseBeats.frontRoomId);

    // Q05.1/Q05.2 big planter cue; Q05.3..Q05.5 small pot highlight + pot_2 soft outline.
    runner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q5PickWater1
            ..quest = 5
            ..abuelaAt = 'porch')
          .toJson(),
    );
    expect(runner.script.activeNeedCue?.targetId, 'plant_big_planter');
    runner.host.tapProp('porch_table_water');
    runner.pumpAudio();
    expect(runner.script.activeNeedCue?.targetId, 'plant_big_planter');
    runner.host.tapProp('plant_big_planter');
    runner.pumpAudio();
    expect(runner.script.activeNeedCue, isNull);
    expect(runner.script.highlightTargetId, 'plant_small_pot_1');
    expect(runner.script.softOutlineTargetIds, isEmpty);

    // Q06.1 timeout teaches verb_drink_take when helped; Abuela hold + 4s badge pulse + 1.3s X walk.
    runner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q6NeedThirst
            ..quest = 6
            ..abuelaAt = 'porch'
            ..abuelaHeldItemId = 'item_water'
            ..porchTableWater = 'hidden')
          .toJson(),
    );
    runner.host.checkTimeout();
    runner.pumpAudio();
    expect(store.word(pack.items['verb_drink_take']!.progressKey), isNotNull);
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q6DrinkWater);
    expect(runner.script.debugState.badgePulseShown, isFalse);
    expect(runner.script.highlightTargetId, isNull);
    runner.host.checkTimeout(); // 4s timer turns on badge pulse
    expect(runner.script.debugState.badgePulseShown, isTrue);
    expect(runner.script.highlightTargetId, RoomHighlight.heldItem);
    runner.host.drinkHeld();
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q6JuiceOffer);
    expect(runner.script.npcs['abuela']!.heldItemId, 'item_juice');
    expect(runner.script.propStates['porch_table_juice'], 'hidden');
    runner.host.pickChoice('no');
    expect(runner.script.debugState.q06DeclineWalkPending, isTrue);
    expect(runner.script.hasChoiceDock, isFalse);
    expect(runner.script.checkTimeout, const Duration(milliseconds: 1300));
    runner.host.checkTimeout();
    expect(runner.script.debugState.q06DeclineWalkPending, isFalse);
    expect(runner.script.npcs['abuela']!.heldItemId, isNull);
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q7PickGlass);

    // Q09.3 'no' skips q10_1_u1 ("una más").
    runner.spokenBeats.clear();
    runner.bootRoom(FamilyHouseBeats.kitchenRoomId);
    runner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q9HungryChoice
            ..quest = 9
            ..abuelaAt = 'kitchen')
          .toJson(),
    );
    runner.host.enter();
    runner.pumpAudio();
    expect(runner.host.pickChoice('no'), isTrue);
    runner.pumpAudio();
    expect(runner.spokenBeats.any((k) => k.startsWith('q10_1_u1')), isFalse);

    // Q11.1 timeout teaches item_drinking_glass when helped.
    runner.bootRoom(FamilyHouseBeats.livingRoomId);
    runner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q11NeedMessy
            ..quest = 11)
          .toJson(),
    );
    runner.host.checkTimeout();
    runner.pumpAudio();
    expect(
      store.word(pack.items['item_drinking_glass']!.progressKey),
      isNotNull,
    );

    // Q12 random draw + balls never swap + Q12.9 1.2s pause.
    runner.bootRoom(FamilyHouseBeats.patioRoomId);
    runner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q12WantPlay
            ..quest = 12
            ..patioBallsSwapped = false)
          .toJson(),
    );
    runner.host.enter();
    expect(runner.host.pickChoice('no'), isFalse);
    runner.pumpAudio();
    expect(runner.host.pickChoice('no'), isTrue);
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q12SofiaPlays);
    expect(runner.script.debugState.q12PlayPausePending, isTrue);
    expect(runner.script.checkTimeout, const Duration(milliseconds: 1200));
    runner.host.checkTimeout();
    expect(runner.script.debugState.step, FamilyHouseStep.q12Goodbye);

    // Q14.1..Q15.1 shutters, stray taps, Mami porch & sofa seating, Papi spot, 1.5s dusk pause.
    runner.bootRoom(FamilyHouseBeats.frontRoomId);
    runner.script.restore(
      (FamilyHouseState()
            ..step = FamilyHouseStep.q14GoFront
            ..quest = 14)
          .toJson(),
    );
    runner.host.enter();
    expect(runner.script.propStates['porch_shutters'], 'closed');
    runner.host.tapProp('porch_chair_mama');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q14CheckCasa);
    // Non-target prop silent in Q14.3, porch prop speaks h1, door passes.
    expect(runner.host.tapProp('bathroom_sink'), isFalse);
    expect(runner.host.tapProp('porch_umbrella'), isTrue);
    runner.pumpAudio();
    expect(runner.host.tapDoor('door_to_living'), isTrue);
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q14CheckCierra);
    // Window tap at Q14.4 opens shutters + plays h1.
    runner.host.tapProp(FamilyHouseBeats.shutterPropId);
    runner.pumpAudio();
    expect(runner.script.propStates['porch_shutters'], 'open');
    runner.host.tapDoor('door_to_living');
    expect(runner.script.debugState.step, FamilyHouseStep.q14HelloAbuela);
    expect(runner.script.propStates['porch_shutters'], 'open');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q14NeedThirstJuice);
    expect(runner.script.propStates['porch_shutters'], 'open');
    runner.host.tapProp('porch_table_juice');
    runner.pumpAudio();
    runner.host.tapProp('porch_chair_mama');
    runner.pumpAudio();
    runner.host.tapProp('porch_chair_empty_glass');
    runner.pumpAudio();
    expect(runner.script.npcs['mama']!.seatId, 'porch_chair_mama');
    // Stray NPC/table taps during Q14.9 speak q14_9_h1; other props silent.
    expect(runner.host.tapProp('porch_umbrella'), isFalse);
    expect(runner.host.tapNpc('mama'), isTrue);
    runner.pumpAudio();
    runner.host.drinkHeld();
    runner.pumpAudio();
    runner.host.tapNpc('abuela');
    runner.pumpAudio();
    expect(runner.script.checkTimeout, const Duration(milliseconds: 1500));
    runner.host.checkTimeout();
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q15CheckAbre);
    expect(runner.script.propStates['porch_shutters'], 'open');
    expect(runner.script.debugState.papaAt, 'inside');
    // Window tap at Q15.1 closes shutters + plays h1.
    runner.host.tapProp(FamilyHouseBeats.shutterPropId);
    runner.pumpAudio();
    expect(runner.script.propStates['porch_shutters'], 'closed');
    runner.host.tapDoor('door_to_living');
    runner.pumpAudio();
    expect(runner.script.debugState.step, FamilyHouseStep.q15CheckSeSienta);
    expect(runner.script.debugState.papaLivingSpot, 'mama_guide_bedroom');
    runner.host.tapProp('living_sofa');
    runner.pumpAudio();
    expect(runner.script.npcs['mama']!.seatId, 'living_papa_sofa_seat');
  });
}
