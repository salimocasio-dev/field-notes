import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';

FakeTownPack _loadFullEsPack({bool includeQuestSigns = false}) {
  final root = repoRoot().path;
  final dir = '$root/content/town/es';
  Map<String, dynamic> readJson(String file) =>
      jsonDecode(File('$dir/$file').readAsStringSync()) as Map<String, dynamic>;

  final layout = TownLayout.fromJson(readJson('town_layout.json'));
  final items = <String, TownItem>{
    for (final raw in readJson('items.json')['items'] as List<dynamic>)
      (raw as Map<String, dynamic>)['id'] as String: TownItem.fromJson(raw),
  };
  final rooms = <String, TownRoomLayout>{};
  for (final file in Directory('$dir/rooms').listSync()) {
    if (file is! File || !file.path.endsWith('.json')) continue;
    final room = TownRoomLayout.fromJson(
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
    );
    rooms[room.id] = room;
  }
  final npcs = <String, TownNpc>{
    for (final raw in readJson('npcs.json')['npcs'] as List<dynamic>)
      (raw as Map<String, dynamic>)['id'] as String: TownNpc.fromJson(raw),
  };
  final dialogueRules = [
    for (final raw in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
      TownDialogueRule.fromJson(raw as Map<String, dynamic>),
  ];
  final signs = <String, String>{
    for (final e in readJson('signs.json').entries)
      if (e.value is String &&
          (includeQuestSigns || !e.key.startsWith('quest_')))
        e.key: e.value as String,
  };
  return FakeTownPack(
    language: Language.spanish,
    layout: layout,
    items: items,
    rooms: rooms,
    npcs: npcs,
    dialogueRules: dialogueRules,
    signs: signs,
  );
}

TownSnapshot _a1Snapshot({
  String buildingId = 'family_house',
  String roomId = 'family_house_front',
  TownTimeBlock timeBlock = TownTimeBlock.morning,
  CefrLevel learnerLevel = CefrLevel.a1,
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
  Set<String> unlockedBuildingIds = const {'family_house'},
}) => TownSnapshot(
  currentBuildingId: buildingId,
  currentRoomId: roomId,
  timeBlock: timeBlock,
  townDay: 1,
  learnerLevel: learnerLevel,
  areaNeeds: areaNeeds,
  buildingNeeds: const {},
  slumpTier: SlumpTier.none,
  money: 0,
  appearance: CreatorCatalog.defaultKidAppearance,
  unlockedBuildingIds: unlockedBuildingIds,
);

Widget _phoneHarness({required Widget screen}) => MaterialApp(
  theme: coquiTheme(),
  home: MediaQuery(
    data: const MediaQueryData(
      size: Size(390, 844),
      padding: EdgeInsets.only(top: 64, bottom: 96),
    ),
    child: Scaffold(body: screen),
  ),
);

void _setPhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

final class _ProbeQuestScript extends RoomScript {
  _ProbeQuestScript(this.questCards);

  final List<QuestCard> questCards;

  @override
  String get roomId => 'family_house_front';

  @override
  String get companionId => 'mama';

  @override
  List<QuestCard> get quests => questCards;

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
  Map<String, Object?> save() => const {};

  @override
  void restore(Map<String, Object?> data) {}

  @override
  void onEnter(RoomCtx c) {}

  @override
  bool onTapProp(RoomCtx c, String propId) {
    for (final card in questCards) {
      c.done(card.id);
    }
    return true;
  }

  @override
  bool onTapChair(RoomCtx c, String chairId) => false;

  @override
  bool onTapNpc(RoomCtx c, String npcId) => false;

  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => false;

  @override
  bool onTapSelf(RoomCtx c) => false;

  @override
  bool onDrinkHeld(RoomCtx c) => false;

  @override
  bool onPutDownHeld(RoomCtx c) => false;

  @override
  void onIdle(RoomCtx c) {}
}

void main() {
  late FakeTownPack esPack;
  late CreatorSpritePack creators;
  late TownWorldSpritePack world;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    TownWorldSpritePack.resetCacheForTest();
    esPack = _loadFullEsPack();
    creators = await CreatorSpritePack.load();
    world = await TownWorldSpritePack.load();
  });

  group('#1236 canonical progressKey writes', () {
    testWidgets(
      'tapping an introduced prop writes item.progressKey and leaves no item id key in FakeProgressStore',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final windowItem = esPack.items['item_window']!;
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();

        expect(progress.word(windowItem.progressKey), isNotNull);
        expect(progress.word(windowItem.id), isNull);
        for (final rec in progress.words) {
          expect(esPack.items.containsKey(rec.w), isFalse);
        }
        expect(
          state.prompts.sessionRecheckIds,
          contains(windowItem.progressKey),
        );
        expect(state.prompts.sessionRecheckIds, isNot(contains(windowItem.id)));
      },
    );

    testWidgets(
      'RoomVoiceLines / RoomAudioChannel provesWordIds writes casa for item_house and ignores unknown ids',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        await state.audio.say([
          const RoomBeat(
            text: 'casa',
            provesWordIds: ['item_house', 'item_not_in_pack'],
          ),
        ]);
        await tester.pump();

        expect(progress.word('casa'), isNotNull);
        expect(progress.word('item_house'), isNull);
        expect(progress.word('item_not_in_pack'), isNull);
      },
    );

    testWidgets(
      'QuestCard provesWordIds through RoomScriptBridge/RoomScriptHost writes canonical progressKey and ignores unknown ids',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final script = _ProbeQuestScript(const [
          QuestCard(
            id: 'q_test',
            labelKey: 'q_test',
            isDone: false,
            stepsDone: 0,
            stepsTotal: 1,
            provesWordIds: ['item_house', 'item_not_in_pack'],
          ),
        ]);
        final host = state.parts.bridge.createRoomHost(script, esPack);
        addTearDown(host.dispose);

        host.tapProp('any_prop');
        await tester.pump();

        expect(progress.word('casa'), isNotNull);
        expect(progress.word('item_house'), isNull);
        expect(progress.word('item_not_in_pack'), isNull);
      },
    );

    testWidgets(
      'RoomTeacherAnswers grades canonical progressKey for intro, listening, speaking, wrongItemConfirm, and ignores unknown dueWordId',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final answers = state.parts.answers;
        final prompts = state.prompts;

        // 1. Intro listening pick with unset progressKey -> writes 'casa', not 'item_house'.
        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'mama',
            text: 'casa',
            dueWordId: 'item_house',
          ),
          progressKey: '',
          isIntro: true,
        );
        prompts.progressKey = null;
        answers.handleListeningPick('item_house');
        expect(progress.word('casa')?.ear.bien, 1);
        expect(progress.word('item_house'), isNull);
        expect(prompts.sessionRecheckIds, contains('casa'));
        expect(prompts.sessionRecheckIds, isNot(contains('item_house')));

        // 2. Review listening pick (wrong then correct with item id in progressKey).
        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'mama',
            text: 'casa',
            dueWordId: 'item_house',
          ),
          progressKey: 'item_house',
          isIntro: false,
        );
        answers.handleListeningPick('item_window');
        expect(progress.word('casa')?.ear.n, 2);
        expect(progress.word('casa')?.ear.bien, 1);
        expect(progress.word('item_house'), isNull);

        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'mama',
            text: 'casa',
            dueWordId: 'item_house',
          ),
          progressKey: 'item_house',
          isIntro: false,
        );
        answers.handleListeningPick('item_house');
        expect(progress.word('casa')?.ear.n, 3);
        expect(progress.word('casa')?.ear.bien, 2);
        expect(progress.word('item_house'), isNull);
        expect(prompts.sessionRecheckIds, isNot(contains('casa')));

        // 3. Speaking accepted / missed / wrongItemConfirm.
        prompts.sessionRecheckIds.add('casa');
        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.speaking,
            speakerId: 'mama',
            text: 'casa',
            dueWordId: 'item_house',
          ),
          progressKey: 'item_house',
          isIntro: false,
        );
        answers.applyLocalA1SpeechOutcome(
          pack: esPack,
          targetId: 'item_house',
          outcome: (kind: TownSpeechOutcomeKind.accepted, matchedItemId: null),
        );
        expect(progress.word('casa')?.mouth.n, 1);
        expect(progress.word('casa')?.mouth.bien, 1);
        expect(progress.word('item_house'), isNull);
        expect(prompts.sessionRecheckIds, isNot(contains('casa')));

        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.speaking,
            speakerId: 'mama',
            text: 'casa',
            dueWordId: 'item_house',
          ),
          progressKey: '',
          isIntro: false,
        );
        prompts.progressKey = null;
        answers.applyLocalA1SpeechOutcome(
          pack: esPack,
          targetId: 'item_house',
          outcome: (kind: TownSpeechOutcomeKind.missed, matchedItemId: null),
        );
        expect(progress.word('casa')?.mouth.n, 2);
        expect(progress.word('casa')?.mouth.bien, 1);
        expect(progress.word('item_house'), isNull);

        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.speaking,
            speakerId: 'mama',
            text: 'casa',
            dueWordId: 'item_house',
          ),
          progressKey: 'item_house',
          isIntro: false,
        );
        answers.applyLocalA1SpeechOutcome(
          pack: esPack,
          targetId: 'item_house',
          outcome: (
            kind: TownSpeechOutcomeKind.wrongValidItem,
            matchedItemId: 'item_window',
          ),
        );
        answers.handleListeningPick('confirm_wrong');
        expect(progress.word('casa')?.mouth.n, 3);
        expect(progress.word('casa')?.mouth.bien, 1);
        expect(progress.word('item_house'), isNull);

        // 4. Unknown dueWordId writes NOTHING.
        final wordCountBefore = progress.words.length;
        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'mama',
            text: '?',
            dueWordId: 'item_does_not_exist',
          ),
          progressKey: '',
          isIntro: true,
        );
        prompts.progressKey = null;
        answers.handleListeningPick('item_does_not_exist');
        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'mama',
            text: '?',
            dueWordId: 'item_does_not_exist',
          ),
          progressKey: '',
          isIntro: false,
        );
        prompts.progressKey = null;
        answers.handleListeningPick('item_window');
        prompts.beginTeacherPrompt(
          TownActivePrompt(
            kind: TownPromptKind.speaking,
            speakerId: 'mama',
            text: '?',
            dueWordId: 'item_does_not_exist',
          ),
          progressKey: '',
          isIntro: false,
        );
        prompts.progressKey = null;
        answers.applyLocalA1SpeechOutcome(
          pack: esPack,
          targetId: 'item_does_not_exist',
          outcome: (kind: TownSpeechOutcomeKind.accepted, matchedItemId: null),
        );
        answers.applyLocalA1SpeechOutcome(
          pack: esPack,
          targetId: 'item_does_not_exist',
          outcome: (kind: TownSpeechOutcomeKind.missed, matchedItemId: null),
        );
        expect(progress.words.length, wordCountBefore);
        expect(progress.word('item_does_not_exist'), isNull);
      },
    );

    testWidgets(
      'special writes (phrase_hello, family NPC item ids, verb_come_imp) write canonical progressKeys only',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            timeBlock: TownTimeBlock.evening,
          ),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // Moving into family_house_kitchen at evening (Mamá + Abuela) triggers
        // RoomTeacherGuidance with roomChanged: true and records phrase_hello -> 'hola'.
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, currentRoomId: 'family_house_kitchen'),
        );
        await tester.pump();

        expect(progress.word('hola'), isNotNull);
        expect(progress.word('phrase_hello'), isNull);
        expect(state.prompts.sessionRecheckIds, contains('hola'));
        expect(
          state.prompts.sessionRecheckIds,
          isNot(contains('phrase_hello')),
        );

        // Tapping another family NPC (abuela -> item_grandparent, papa -> item_dad) writes canonical keys.
        final grandparentKey = esPack.items['item_grandparent']!.progressKey;
        state.parts.stageTaps.dispatchTapNpc('abuela', canSetState: true);
        await tester.pump();
        expect(progress.word(grandparentKey), isNotNull);
        expect(progress.word('item_grandparent'), isNull);
        expect(state.prompts.sessionRecheckIds, contains(grandparentKey));
        expect(
          state.prompts.sessionRecheckIds,
          isNot(contains('item_grandparent')),
        );

        final papaKey = esPack.items['item_dad']!.progressKey;
        state.parts.stageTaps.dispatchTapNpc('papa', canSetState: true);
        await tester.pump();
        expect(progress.word(papaKey), isNotNull);
        expect(progress.word('item_dad'), isNull);
        expect(state.prompts.sessionRecheckIds, contains(papaKey));
        expect(state.prompts.sessionRecheckIds, isNot(contains('item_dad')));

        // Moving to the beckoning companion records verb_come_imp -> 'ven'.
        final comeKey = esPack.items['verb_come_imp']!.progressKey;
        state.prompts.beckoningActive = true;
        state.prompts.comeCueIntroduced = true;
        final npcPos = state.parts.npc.position!;
        state.parts.stageTaps.onPlayerMoved(npcPos);
        expect(progress.word(comeKey), isNotNull);
        expect(progress.word('verb_come_imp'), isNull);
        expect(state.prompts.sessionRecheckIds, contains(comeKey));
        expect(
          state.prompts.sessionRecheckIds,
          isNot(contains('verb_come_imp')),
        );
      },
    );

    testWidgets(
      'RoomStageTapHandler writes canonical hola for phrase_hello when unmet on family NPC tap',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                progress: progress,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(progress.word('hola'), isNull);

        state.parts.stageTaps.dispatchTapNpc('papa', canSetState: true);
        await tester.pump();

        expect(progress.word('hola'), isNotNull);
        expect(progress.word('phrase_hello'), isNull);
        expect(progress.word(esPack.items['item_dad']!.progressKey), isNotNull);
        expect(progress.word('item_dad'), isNull);
        expect(state.prompts.sessionRecheckIds, contains('hola'));
        expect(
          state.prompts.sessionRecheckIds,
          isNot(contains('phrase_hello')),
        );
      },
    );

    test(
      'recordWordMetInProgress returns null and writes nothing for unknown ids',
      () {
        final progress = FakeProgressStore();
        expect(
          TownA1Layer.recordWordMetInProgress(
            progress,
            esPack,
            'item_does_not_exist',
          ),
          isNull,
        );
        expect(progress.words, isEmpty);

        expect(
          TownA1Layer.recordWordMetInProgress(progress, esPack, 'item_house'),
          'casa',
        );
        expect(progress.word('casa'), isNotNull);
        expect(progress.word('item_house'), isNull);
      },
    );
  });

  group('#1236 canonical progressKey readers', () {
    test('readers ignore raw item id entries and only read canonical item.progressKey', () {
      final clock = FakeClock();
      final now = clock.nowMs();
      final progress = FakeProgressStore(clock: clock)
        ..put(
          WordRecord(
            w: 'item_bed',
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
            mouth: SkillRecord(etapa: 1, due: now - 1000),
          ),
        )
        ..put(
          WordRecord(
            w: 'item_chair',
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
          ),
        );

      final bed = esPack.items['item_bed']!;
      final snapshot = _a1Snapshot(
        roomId: 'family_house_front',
        areaNeeds: const {
          NeedArea.tired: NeedSeverity.high,
          NeedArea.messyHome: NeedSeverity.high,
        },
        unlockedBuildingIds: const {'family_house'},
      );

      expect(TownA1Layer.isItemMetInProgress(progress, bed), isFalse);
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'item_bed', esPack),
        isFalse,
      );
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'cama', esPack),
        isFalse,
      );
      expect(
        TownA1Layer.actionableNeedBadges(
          pack: esPack,
          snapshot: snapshot,
          progress: progress,
          nowMs: now,
          localRecheckIds: const {'item_bed', 'item_chair'},
        ),
        isEmpty,
      );
      expect(
        TownA1Layer.nextSessionRecheckItem(
          pack: esPack,
          progress: progress,
          localRecheckIds: const {'item_bed', 'item_chair'},
          snapshot: snapshot,
          currentRoomId: 'family_house_front',
        ),
        isNull,
      );
      expect(
        TownA1Layer.nextDueReview(
          pack: esPack,
          progress: progress,
          nowMs: now,
          learnerLevel: CefrLevel.a1,
          snapshot: snapshot,
          currentRoomId: 'family_house_front',
        ),
        isNull,
      );
    });

    test('nextDueReview and nextSessionRecheckItem resolve homograph banco room-first else lowest-id', () {
      final clock = FakeClock();
      final now = clock.nowMs();
      final progress = FakeProgressStore(clock: clock);
      // Unlock all A1 stages so both item_bank (stage:a1_5) and
      // item_park_bench (stage:a1_6) are unlocked at CefrLevel.a1.
      for (final item in esPack.items.values) {
        if (item.level != CefrLevel.a1) continue;
        final key = item.progressKey;
        if (key.isEmpty || key == 'banco') continue;
        progress.put(
          WordRecord(
            w: key,
            primera: now - 100000,
            ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
          ),
        );
      }
      progress.put(
        WordRecord(
          w: 'banco',
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );

      final inPlaza = _a1Snapshot(
        buildingId: 'town_square',
        roomId: 'plaza_square',
      );
      final dueInPlaza = TownA1Layer.nextDueReview(
        pack: esPack,
        progress: progress,
        nowMs: now,
        learnerLevel: CefrLevel.a1,
        snapshot: inPlaza,
        currentRoomId: 'plaza_square',
      );
      expect(dueInPlaza?.item.id, 'item_park_bench');
      expect(dueInPlaza?.progressKey, 'banco');

      final inFront = _a1Snapshot(roomId: 'family_house_front');
      final dueOutOfRoom = TownA1Layer.nextDueReview(
        pack: esPack,
        progress: progress,
        nowMs: now,
        learnerLevel: CefrLevel.a1,
        snapshot: inFront,
        currentRoomId: 'family_house_front',
      );
      expect(dueOutOfRoom?.item.id, 'item_bank');
      expect(dueOutOfRoom?.progressKey, 'banco');

      final recheckInPlaza = TownA1Layer.nextSessionRecheckItem(
        pack: esPack,
        progress: progress,
        localRecheckIds: const {'banco'},
        snapshot: inPlaza,
        currentRoomId: 'plaza_square',
      );
      expect(recheckInPlaza?.item.id, 'item_park_bench');
      expect(recheckInPlaza?.progressKey, 'banco');

      final recheckOutOfRoom = TownA1Layer.nextSessionRecheckItem(
        pack: esPack,
        progress: progress,
        localRecheckIds: const {'banco'},
        snapshot: inFront,
        currentRoomId: 'family_house_front',
      );
      expect(recheckOutOfRoom?.item.id, 'item_bank');
      expect(recheckOutOfRoom?.progressKey, 'banco');
    });
  });
}
