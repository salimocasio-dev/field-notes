import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_quests_front.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_goal_ring.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_shots_support.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pack = _EsV4Pack.load();

  test(
    'Q15.5 bedtime sleep transitions into q15Done free roam & replay card',
    () {
      final store = FakeProgressStore();
      final script = FamilyHouseScript(
        roomId: FamilyHouseBeats.bedroomRoomId,
        pack: pack,
      );
      final initial = FamilyHouseState()
        ..step = FamilyHouseStep.q15SleepBed
        ..quest = 15
        ..lapRunning = true;
      script.restore(initial.toJson());

      final lines = <RoomLine>[];
      var sleepCalls = 0;
      var townDay = 1;
      late RoomScriptHost host;
      host = RoomScriptHost(
        script: script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(9)),
        worldFlags: const {},
        progress: store,
        clock: FakeClock(),
        townDayOf: () => townDay,
        onLines: lines.addAll,
        onSleepAtHome: (_) {
          sleepCalls++;
          townDay++;
          host.sleepLanded();
        },
        onPersist: (_) {},
      );

      host.enter();
      host.tapProp('bedroom_bed');
      expect(script.isDimmed, isFalse);
      expect(script.debugState.bedroomBed, 'tucked_in');
      expect(script.debugState.playerSeatId, 'bedroom_bed_seat');
      expect(sleepCalls, 0);

      for (final line in List<RoomLine>.of(lines)) {
        host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(sleepCalls, 1);
      expect(script.debugState.step, FamilyHouseStep.q15Done);
      expect(script.yieldsToFreeRoam, isTrue);
      expect(script.isDimmed, isFalse);
      expect(script.targets, isEmpty);
      expect(script.hiddenDoorwayIds, isEmpty);

      final quests = script.quests;
      expect(quests.last.id, FamilyHouseBeats.replayQuestId);
      expect(
        RoomGoalRing.primaryOf(quests, pack)?.id,
        FamilyHouseBeats.replayQuestId,
      );
      expect(quests.last.iconOnly, isTrue);
      expect(quests.last.isDone, isFalse);
    },
  );

  test(
    'morning patio cast and familia free-roam NPCs active once q15Done yields',
    () {
      TownSnapshot morningSnapshot(String roomId) => TownSnapshot(
        currentBuildingId: 'family_house',
        currentRoomId: roomId,
        timeBlock: TownTimeBlock.morning,
        townDay: 2,
        learnerLevel: CefrLevel.a1,
        money: 20,
        appearance: CreatorCatalog.defaultKidAppearance,
        unlockedBuildingIds: const {'family_house'},
      );
      final npcsMorningPatio = TownA1Layer.npcsForRoom(
        pack: pack,
        snapshot: morningSnapshot(FamilyHouseBeats.patioRoomId),
        layout: pack.rooms[FamilyHouseBeats.patioRoomId]!,
        isA1KidMode: true,
        worldFlags: const {},
        houseLoopActive: false,
      );
      expect(npcsMorningPatio.map((n) => n.id), contains('hermana'));

      final npcsFreeRoamFront = TownA1Layer.npcsForRoom(
        pack: pack,
        snapshot: morningSnapshot(FamilyHouseBeats.frontRoomId),
        layout: pack.rooms[FamilyHouseBeats.frontRoomId]!,
        isA1KidMode: true,
        worldFlags: const {},
        houseLoopActive: false,
      );
      expect(npcsFreeRoamFront.map((n) => n.id), contains('mama'));
    },
  );

  test('replay card from living sets pendingReplayRoomId and redirects to front on cold restart', () {
    final store = FakeProgressStore();
    final doneState = FamilyHouseState()
      ..step = FamilyHouseStep.q15Done
      ..quest = 15
      ..firstHouseVisitDone = true
      ..lap = 1
      ..lapRunning = false
      ..bedroomBed = 'made';

    final livingScript = FamilyHouseScript(
      roomId: FamilyHouseBeats.livingRoomId,
      pack: pack,
    )..restore(doneState.toJson());
    var reportedDone = 0;
    final hostLiving = RoomScriptHost(
      script: livingScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(11)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => 2,
      onQuestDone: (_) => reportedDone++,
      onLines: (_) {},
      onPersist: (_) {},
    );
    expect(hostLiving.tapQuestCard(FamilyHouseBeats.replayQuestId), isTrue);
    expect(livingScript.debugState.lap, 2);
    expect(livingScript.debugState.lapRunning, isTrue);
    expect(livingScript.debugState.step, FamilyHouseStep.q1TapDoor);
    expect(
      livingScript.debugState.pendingReplayRoomId,
      FamilyHouseBeats.frontRoomId,
    );
    expect(reportedDone, 0);

    final restartedLiving = FamilyHouseScript(
      roomId: FamilyHouseBeats.livingRoomId,
      pack: pack,
    )..restore(livingScript.save());
    String? redirectedDoor;
    final hostRestart = RoomScriptHost(
      script: restartedLiving,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(11)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => 2,
      onEnterDoor: (d) => redirectedDoor = d,
      onLines: (_) {},
      onPersist: (_) {},
    );
    hostRestart.enter();
    expect(redirectedDoor, 'door_to_front');

    final frontScript = FamilyHouseScript(
      roomId: FamilyHouseBeats.frontRoomId,
      pack: pack,
    )..restore(restartedLiving.save());
    RoomScriptHost(
      script: frontScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(11)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => 2,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(frontScript.debugState.pendingReplayRoomId, isNull);
    expect(frontScript.softOutlineTargetIds, contains('ta_fh_front_house'));
  });

  test('bedtime 3-point crash recovery handles pre-day, post-day, and dimmed mid-goodnight', () {
    final store = FakeProgressStore();

    final s1 = FamilyHouseState()
      ..step = FamilyHouseStep.q15SleepBed
      ..quest = 15
      ..dimmed = true
      ..pendingSleepFromDay = 1;
    var reSleep = 0;
    final script1 = FamilyHouseScript(
      roomId: FamilyHouseBeats.bedroomRoomId,
      pack: pack,
    )..restore(s1.toJson());
    RoomScriptHost(
      script: script1,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(12)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => 1,
      onSleepAtHome: (_) => reSleep++,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(reSleep, 1);

    final script2 = FamilyHouseScript(
      roomId: FamilyHouseBeats.bedroomRoomId,
      pack: pack,
    )..restore(s1.toJson());
    RoomScriptHost(
      script: script2,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(12)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => 2,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(script2.debugState.step, FamilyHouseStep.q15Done);
    expect(script2.debugState.pendingSleepFromDay, isNull);
    expect(script2.yieldsToFreeRoam, isTrue);

    final s3 = FamilyHouseState()
      ..step = FamilyHouseStep.q15SleepBed
      ..quest = 15
      ..dimmed = true;
    final lines3 = <RoomLine>[];
    final script3 = FamilyHouseScript(
      roomId: FamilyHouseBeats.bedroomRoomId,
      pack: pack,
    )..restore(s3.toJson());
    RoomScriptHost(
      script: script3,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(12)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => 1,
      onLines: lines3.addAll,
      onPersist: (_) {},
    ).enter();
    expect(script3.debugState.pendingSleepFromDay, 1);
    expect(
      lines3.map((l) => l.lineKey),
      contains('${FamilyHouseBeats.bedtimeGoodnightBeatKey}_boy'),
    );
  });

  test('sleepLanded rejects same-day callback and free roam yields only replay card', () {
    final store = FakeProgressStore();
    var townDay = 1;
    final state = FamilyHouseState()
      ..step = FamilyHouseStep.q15SleepBed
      ..quest = 15
      ..pendingSleepFromDay = 1;
    final script = FamilyHouseScript(
      roomId: FamilyHouseBeats.bedroomRoomId,
      pack: pack,
    )..restore(state.toJson());
    final host = RoomScriptHost(
      script: script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(13)),
      worldFlags: const {},
      progress: store,
      clock: FakeClock(),
      townDayOf: () => townDay,
      onLines: (_) {},
      onPersist: (_) {},
    );
    expect(host.sleepLanded(), isFalse);
    expect(script.debugState.step, FamilyHouseStep.q15SleepBed);

    townDay = 2;
    expect(host.sleepLanded(), isTrue);
    expect(script.debugState.step, FamilyHouseStep.q15Done);
    expect(script.quests.length, 1);
    expect(script.quests.single.id, FamilyHouseBeats.replayQuestId);
  });

  test(
    'Lap 2 fires onQuestDone for all 16 quests even after Lap 1 completion',
    () {
      final store = FakeProgressStore();
      final lap1Ids = [for (final q in FamilyHouseBeats.questDefs) q.id];
      final state = FamilyHouseState()
        ..step = FamilyHouseStep.q15Done
        ..quest = 15
        ..firstHouseVisitDone = true
        ..lap = 1
        ..lapRunning = false
        ..completedQuests.addAll(lap1Ids);
      final script = FamilyHouseScript(
        roomId: FamilyHouseBeats.frontRoomId,
        pack: pack,
      )..restore(state.toJson());
      final doneEvents = <String>[];
      final host = RoomScriptHost(
        script: script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(14)),
        worldFlags: const {},
        progress: store,
        clock: FakeClock(),
        townDayOf: () => 2,
        onQuestDone: (q) => doneEvents.add(q.id),
        onLines: (_) {},
        onPersist: (_) {},
      );
      expect(host.tapQuestCard(FamilyHouseBeats.replayQuestId), isTrue);
      expect(script.debugState.lap, 2);
      expect(script.debugState.lapCompletedQuests, isEmpty);

      final ctx = _DoneOnlyCtx(doneEvents);
      for (var q = 0; q < FamilyHouseBeats.questDefs.length; q++) {
        FamilyHouseQuestHelpers.completeQuest(ctx, script.debugState, q);
        // Re-completing the same quest in the same lap must not re-fire c.done.
        FamilyHouseQuestHelpers.completeQuest(ctx, script.debugState, q);
      }
      expect(doneEvents, lap1Ids);
      expect(script.debugState.lapCompletedQuests, lap1Ids.toSet());
    },
  );
}

final class _DoneOnlyCtx implements RoomCtx {
  _DoneOnlyCtx(this.doneIds);

  final List<String> doneIds;

  @override
  void done(String questId) => doneIds.add(questId);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
