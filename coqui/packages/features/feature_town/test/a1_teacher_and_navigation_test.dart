import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

Future<void> _loadNocheFonts() async {
  final dir = '${repoRoot().path}/coqui/packages/core/coqui_ui';
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in const ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(File('$dir/$path').readAsBytesSync()),
          ),
        );
      }
      await loader.load();
    }
  }
}

FakeTownPack _loadFullEsPack({List<TownDialogueRule>? extraRules}) {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  final rules = [
    for (final r in rawRules)
      TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ...?extraRules,
  ];
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: rules,
    signs: signs,
  );
}

TownSnapshot _a1Snapshot({
  String buildingId = 'family_house',
  String roomId = 'family_house_front',
  TownTimeBlock timeBlock = TownTimeBlock.morning,
  int townDay = 1,
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
  bool quietMode = false,
}) => TownSnapshot(
  currentBuildingId: buildingId,
  currentRoomId: roomId,
  timeBlock: timeBlock,
  townDay: townDay,
  learnerLevel: CefrLevel.a1,
  areaNeeds: areaNeeds,
  money: 20,
  appearance: CreatorCatalog.defaultKidAppearance,
  unlockedBuildingIds: const {'family_house', 'town_square'},
  quietMode: quietMode,
);

void _setPhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _phoneHarness({
  required TownRoomScreen screen,
  Size size = const Size(390, 844),
  EdgeInsets padding = const EdgeInsets.only(top: 64, bottom: 96),
}) => MaterialApp(
  theme: coquiTheme(),
  home: MediaQuery(
    data: MediaQueryData(size: size, padding: padding),
    child: Scaffold(body: screen),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late FakeTownPack esPack;

  setUpAll(() async {
    await _loadNocheFonts();
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    esPack = _loadFullEsPack();
  });

  group('Fix 1: Character Creator only via mirror/clothes props', () {
    testWidgets(
      'tapping player sprite never opens closet across front, living, bedroom',
      (tester) async {
        _setPhoneView(tester);
        for (final roomId in const [
          'family_house_front',
          'family_house_living',
          'family_house_bedroom',
        ]) {
          var closetOpened = 0;
          final engine = FakeTownEngine(
            initialState: _a1Snapshot(roomId: roomId),
          );
          await tester.pumpWidget(
            _phoneHarness(
              screen: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: esPack,
                  reduceMotion: true,
                ),
                spritePack: creators,
                worldSprites: world,
                lifeStage: TownSaveStore.lifeStageKid,
                onOpenCloset: () => closetOpened++,
              ),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(find.byKey(TownEntryScreen.closetButtonKey), findsNothing);
          final spawn = esPack.rooms[roomId]!.spots['spawn']!;
          await tapScenePixel(tester, spawn.x, spawn.y - 12);
          await tester.pump();

          expect(closetOpened, 0, reason: 'Failed for $roomId');
          expect(
            find.byKey(TownEntryScreen.closetButtonKey),
            findsNothing,
            reason: 'Player sprite tap leaked closet chip in $roomId',
          );
        }
      },
    );

    testWidgets(
      'tapping wardrobe in bedroom and mirror in bathroom reveals closet chip',
      (tester) async {
        _setPhoneView(tester);
        final roomProps = const [
          ('family_house_bedroom', 'ta_fh_bedroom_clothes'),
          ('family_house_bathroom', 'ta_fh_bathroom_mirror'),
        ];
        for (final (roomId, areaId) in roomProps) {
          var closetOpened = 0;
          final engine = FakeTownEngine(
            initialState: _a1Snapshot(roomId: roomId),
          );
          await tester.pumpWidget(
            _phoneHarness(
              screen: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: esPack,
                  reduceMotion: true,
                ),
                spritePack: creators,
                worldSprites: world,
                lifeStage: TownSaveStore.lifeStageKid,
                onOpenCloset: () => closetOpened++,
              ),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(
            TownRoomArt.isClosetInteractionProp(id: areaId),
            isTrue,
            reason: areaId,
          );
          expect(find.byKey(TownEntryScreen.closetButtonKey), findsNothing);
          expect(find.byKey(TownRoomKeys.closetActionButtonKey), findsNothing);

          await tapScenePixel(tester, 0, 0, area: areaId);
          await tester.pump();

          expect(
            find.byKey(TownEntryScreen.closetButtonKey),
            findsOneWidget,
            reason: 'Missing outer closet key in $roomId',
          );
          expect(
            find.byKey(TownRoomKeys.closetActionButtonKey),
            findsOneWidget,
            reason: 'Missing action closet key in $roomId',
          );

          await tester.tap(find.byKey(TownRoomKeys.closetActionButtonKey));
          await tester.pump();
          expect(closetOpened, 1, reason: 'Closet callback failed in $roomId');
        }
      },
    );
  });

  group('Fix 2: 1-tap return doorways & bottom-safe band', () {
    testWidgets(
      'return pill sits cleanly above bottom safe inset across all house rooms',
      (tester) async {
        _setPhoneView(tester);
        const viewportH = 844.0;
        const bottomInset = 96.0;
        const interRoomExpectations = [
          ('family_house_living', 'family_house_front'),
          ('family_house_patio', 'family_house_living'),
          ('family_house_kitchen', 'family_house_living'),
          ('family_house_bedroom', 'family_house_living'),
          ('family_house_bathroom', 'family_house_living'),
        ];

        // Front yard opens Town Map via return pill.
        var mapOpened = 0;
        final frontEngine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: frontEngine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () => mapOpened++,
            ),
          ),
        );
        await tester.pump();

        final frontPill = find.byKey(TownRoomScreen.returnDoorwayButtonKey);
        expect(frontPill, findsOneWidget);
        final frontRect = tester.getRect(frontPill);
        expect(frontRect.bottom, lessThanOrEqualTo(viewportH - bottomInset));
        await tester.tap(frontPill);
        await tester.pump();
        expect(mapOpened, 1);

        // Interior rooms travel back in 1 tap.
        for (final (roomId, expectedParent) in interRoomExpectations) {
          final engine = FakeTownEngine(
            initialState: _a1Snapshot(roomId: roomId),
          );
          await tester.pumpWidget(
            _phoneHarness(
              screen: TownRoomScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: esPack,
                  reduceMotion: true,
                ),
                spritePack: creators,
                worldSprites: world,
                lifeStage: TownSaveStore.lifeStageKid,
              ),
            ),
          );
          await tester.pump();

          final pill = find.byKey(TownRoomScreen.returnDoorwayButtonKey);
          expect(
            pill,
            findsOneWidget,
            reason: 'Missing return pill in $roomId',
          );
          final rect = tester.getRect(pill);
          expect(
            rect.bottom,
            lessThanOrEqualTo(viewportH - bottomInset),
            reason: 'Return pill overlapped home indicator in $roomId',
          );

          engine.commands.clear();
          await tester.tap(pill);
          await tester.pump();
          expect(
            engine.commands.whereType<TravelTo>().map((c) => c.roomId),
            contains(expectedParent),
            reason: 'Wrong parent target from $roomId',
          );
        }
      },
    );

    testWidgets(
      'empty bottom-safe band aligned with return doorway navigates cleanly',
      (tester) async {
        _setPhoneView(tester);
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_bedroom'),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final bundle = esPack.rooms['family_house_bedroom']!;
        final returnDoor = bundle.doorways.firstWhere(
          (d) => d.targetRoomId == 'family_house_living',
        );
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final cam = state.currentCamera;
        final stageFinder = find.byKey(TownRoomScreen.stagePixelViewKey);
        final stageTopLeft = tester.getTopLeft(stageFinder);
        final stageSize = tester.getSize(stageFinder);
        final doorCenterPicX = returnDoor.x + returnDoor.w / 2;
        final screenX =
            stageTopLeft.dx +
            (doorCenterPicX - cam[0]) * stageSize.width / cam[2];

        // Tap inside the bottom-safe margin below chrome pills (y = 810 on 844).
        engine.commands.clear();
        await tester.tapAt(Offset(screenX, 810));
        await tester.pump();
        expect(
          engine.commands.whereType<TravelTo>().map((c) => c.roomId),
          contains('family_house_living'),
        );
      },
    );
  });

  group('Fix 3: Open rooms allow touching every object cleanly', () {
    test(
      'level progression helpers remain intact for Town map & progression',
      () {
        final snapshot = _a1Snapshot();
        final progress = FakeProgressStore();
        final homeBuilding = esPack.layout.buildings.firstWhere(
          (b) => b.id == 'family_house',
        );
        expect(
          TownA1Layer.isBuildingUnlockedForA1(
            building: homeBuilding,
            snapshot: snapshot,
            pack: esPack,
            progress: progress,
          ),
          isTrue,
        );
        expect(
          TownA1Layer.isItemUnlockedForLevel(
            item: esPack.items['item_water']!,
            snapshot: snapshot,
            pack: esPack,
            progress: progress,
          ),
          isFalse,
        );
      },
    );

    testWidgets(
      'A2 item inside open room has empty lockedTouchAreaIds, reacts & plays recorded clip',
      (tester) async {
        _setPhoneView(tester);
        final clips = FakeClipPlayer();
        final sofaBase = esPack.items['item_sofa']!;
        expect(sofaBase.level, isNot(CefrLevel.a1));
        final patchedItems = Map<String, TownItem>.of(esPack.items)
          ..['item_sofa'] = TownItem(
            id: sofaBase.id,
            lemma: sofaBase.lemma,
            kind: sofaBase.kind,
            level: sofaBase.level,
            speakingTier: sofaBase.speakingTier,
            situationId: sofaBase.situationId,
            area: sofaBase.area,
            isFalseFriend: sofaBase.isFalseFriend,
            forms: {...sofaBase.forms, 'clipId': 'a2_tap_sofa'},
            synonyms: sofaBase.synonyms,
            tags: sofaBase.tags,
            isCore: sofaBase.isCore,
            meaning: sofaBase.meaning,
          );
        final packWithA2Clip = FakeTownPack(
          language: esPack.language,
          layout: esPack.layout,
          items: patchedItems,
          rooms: esPack.rooms,
          npcs: esPack.npcs,
          dialogueRules: esPack.dialogueRules,
          signs: esPack.signs,
        );

        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_living'),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: packWithA2Clip,
                clips: clips,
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
        expect(state.lockedTouchAreaIds, isEmpty);

        clips.played.clear();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_living_sofa');
        await tester.pump();

        expect(
          find.byKey(TownRoomScreen.lockedInteractionHintKey),
          findsNothing,
        );
        expect(clips.played, isNotEmpty);

        // Tapping a word token opens the single-word meaning chip on demand.
        final wordFinder = find.byWidgetPredicate(
          (w) =>
              w is Text &&
              w.data != null &&
              w.data!.toLowerCase().contains(sofaBase.lemma.toLowerCase()),
        );
        expect(wordFinder, findsWidgets);
        await tester.tap(wordFinder.first);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsOneWidget);
      },
    );
  });

  group('Fix 4: TownA1Teacher unit behavior & 4-mode Mamá teaching loop', () {
    test('preferredClipId prefers recorded rule clip and falls back when unrecorded', () {
      final item = esPack.items['item_house']!;
      final recorded = TownA1Teacher.preferredClipId(
        esPack,
        ruleClipId: 'rule_clip_ok',
        item: item,
        unrecordedClipIds: const {'unrecorded_clip'},
      );
      expect(recorded, 'rule_clip_ok');

      final fallback = TownA1Teacher.preferredClipId(
        esPack,
        ruleClipId: 'unrecorded_clip',
        item: item,
        unrecordedClipIds: const {'unrecorded_clip'},
      );
      expect(fallback, item.forms['clipId']);
    });

    test('orderedRoomCurriculumItems & nextUnmetRoomItem respect curriculum order, progress & doorway overlap', () {
      final room = esPack.rooms['family_house_front']!;
      final progress = FakeProgressStore();
      final ordered = TownA1Teacher.orderedRoomCurriculumItems(
        pack: esPack,
        layout: room,
      );
      expect(ordered, isNotEmpty);
      expect(ordered.every((i) => i.level == CefrLevel.a1), isTrue);

      final first = TownA1Teacher.nextUnmetRoomItem(
        pack: esPack,
        layout: room,
        progress: progress,
        avoidDoorwayOverlap: true,
      );
      expect(first, isNotNull);

      // Once all skills for `first` are satisfied cleanly, nextUnmetRoomItem advances.
      progress.answer(first!.id, Skill.ear, ok: true);
      progress.answer(first.id, Skill.mouth, ok: true);
      final second = TownA1Teacher.nextUnmetRoomItem(
        pack: esPack,
        layout: room,
        progress: progress,
        avoidDoorwayOverlap: true,
      );
      expect(second?.id, isNot(first.id));
    });

    test(
      'selectNeedCueRule & selectFeedbackRule select recorded A1 teacher rules',
      () {
        final mama = esPack.npcs['mama']!;
        for (final need in const [
          NeedArea.hungry,
          NeedArea.tired,
          NeedArea.messyHome,
        ]) {
          final rule = TownA1Teacher.selectNeedCueRule(
            pack: esPack,
            speaker: mama,
            need: need,
            buildingId: 'family_house',
          );
          expect(rule, isNotNull, reason: 'Expected need cue rule for $need');
        }

        for (final event in const [
          'speech_accepted',
          'wrong_item',
          'speech_missed',
          'unrecognized',
        ]) {
          final rule = TownA1Teacher.selectFeedbackRule(
            pack: esPack,
            speaker: mama,
            event: event,
          );
          expect(rule, isNotNull, reason: 'Expected feedback rule for $event');
        }
      },
    );

    testWidgets(
      'Day-1 Mamá auto-greets on entry (zero progress write), then cycles Mode 1 -> Mode 2 -> Mode 3 -> Quiet',
      (tester) async {
        _setPhoneView(tester);
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final speech = FakeSpeechListener(results: [''], instant: true);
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
                speech: speech,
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
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // Room-entry auto-greet: morning Mamá clip plays, companion kneels,
        // guidance banner shows, and zero progress words are written.
        expect(state.activeGuidanceBeat?.isRoomGreeting, isTrue);
        expect(state.companionPose, TownNpcPose.kneeling);
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );
        expect(find.byKey(TownRoomKeys.a1ExtraIntroButtonKey), findsNothing);
        expect(clips.played, isNotEmpty);
        expect(progress.words, isEmpty);

        // Tap 1 on Mamá: Mode 1 Introduce & Model.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);
        final introducedId = state.activeGuidanceBeat!.targetItemId!;
        final introducedLemma = esPack.items[introducedId]!.lemma;
        expect(clips.played, isNotEmpty);
        expect(progress.words, isEmpty);

        // Tap 2 on Mamá: Mode 2 Point & Find (Skill.ear listening prompt).
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        final earPrompt = state.effectiveActivePrompt;
        expect(earPrompt, isNotNull);
        expect(earPrompt!.kind, TownPromptKind.listening);
        expect(earPrompt.dueWordId, introducedId);

        // Tapping Mamá during an active prompt replays audio without leaking.
        final beforeReplayCount = clips.played.length;
        await tapScenePixel(tester, 0, 0, npc: 'mama');
        await tester.pump();
        expect(clips.played.length, greaterThan(beforeReplayCount));
        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);

        // Clean hit logs Skill.ear and transitions automatically into Mode 3 Say It Back.
        speech.results
          ..clear()
          ..add(introducedLemma);
        await tapScenePixel(
          tester,
          0,
          0,
          area: esPack.rooms['family_house_front']!.touchAreas
              .firstWhere((ta) => ta.itemId == introducedId)
              .id,
        );
        await tester.pump();
        expect(progress.word(introducedId)?.ear.bien, greaterThanOrEqualTo(1));

        final mouthPrompt = state.effectiveActivePrompt;
        expect(mouthPrompt, isNotNull);
        expect(mouthPrompt!.kind, TownPromptKind.speaking);
        expect(mouthPrompt.dueWordId, introducedId);

        // Speak via mic button -> FakeSpeechListener returns target lemma -> logs Skill.mouth!
        await tester.tap(find.byKey(TownRoomScreen.micButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          progress.word(introducedId)?.mouth.bien,
          greaterThanOrEqualTo(1),
        );

        // Toggling Quiet mode keeps A1 tap-based with zero reply bubbles.
        await tester.tap(find.byKey(TownRoomKeys.quietToggleKey));
        await tester.pump();
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsNothing);
      },
    );

    testWidgets(
      'Mode 2 wrong-item tap during Point & Find stays on listening prompt with feedback',
      (tester) async {
        _setPhoneView(tester);
        final clips = FakeClipPlayer();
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
        await tester.pump();

        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final targetId = state.effectiveActivePrompt!.dueWordId!;
        final wrongArea = esPack.rooms['family_house_front']!.touchAreas
            .firstWhere(
              (ta) =>
                  ta.itemId != null &&
                  ta.itemId != targetId &&
                  !TownA1Teacher.touchAreaOverlapsDoorway(
                    ta,
                    esPack.rooms['family_house_front']!,
                  ),
            );
        clips.played.clear();
        await tapScenePixel(tester, 0, 0, area: wrongArea.id);
        await tester.pump();

        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(clips.played, isNotEmpty);
        expect(progress.word(targetId)?.ear.n, greaterThanOrEqualTo(1));
        expect(progress.word(targetId)?.ear.bien ?? 0, 0);
      },
    );

    testWidgets(
      'Mode 4 need-driven guidance highlights kitchen doorway on hungry need',
      (tester) async {
        _setPhoneView(tester);
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_living',
            areaNeeds: const {NeedArea.hungry: NeedSeverity.high},
          ),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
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
        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.needGuidance);
        expect(state.activeGuidanceBeat?.activeNeed, NeedArea.hungry);
        expect(state.activeGuidanceBeat?.targetDoorwayId, 'door_to_kitchen');
        expect(clips.played, isNotEmpty);
      },
    );

    testWidgets(
      'live unrecorded rule clip returning false falls back to item clip and caches unrecorded ID',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final room = esPack.rooms['family_house_front']!;
        final mama = esPack.npcs['mama']!;
        final firstItem = TownA1Teacher.nextUnmetRoomItem(
          pack: esPack,
          layout: room,
          progress: progress,
          avoidDoorwayOverlap: true,
        )!;
        final recordedItemClip = firstItem.forms['clipId']!;
        expect(recordedItemClip, isNotEmpty);

        final introRuleClip = TownA1Teacher.buildIntroduceBeat(
          pack: esPack,
          companion: mama,
          layout: room,
          targetItem: firstItem,
        ).clipId!;
        final listenRuleClip = TownA1Layer.buildA1InteractionPrompt(
          pack: esPack,
          targetItem: firstItem,
          skill: Skill.ear,
          quietMode: false,
          speaker: mama,
          room: room,
        ).clipId!;
        expect(introRuleClip, isNot(recordedItemClip));
        expect(listenRuleClip, isNot(recordedItemClip));

        final clips = _UnrecordedRuleClipPlayer(
          unrecordedIds: {introRuleClip, listenRuleClip},
        );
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
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // Mode 1 (Introduce): rule clip returns false -> caches ID & falls back to item clip.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        await tester.pump();

        expect(clips.played, [introRuleClip, recordedItemClip]);
        expect(state.unrecordedClipIds, contains(introRuleClip));

        // Mode 2 (Point & Find): listen_prompt rule clip returns false -> caches ID & falls back.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        await tester.pump();

        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(clips.played, [listenRuleClip, recordedItemClip]);
        expect(state.unrecordedClipIds, contains(listenRuleClip));

        // Repeat uses cached unrecorded ID and skips directly to the recorded item clip.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.repeatButtonKey));
        await tester.pump();

        expect(clips.played, [recordedItemClip]);
      },
    );
  });
}

class _UnrecordedRuleClipPlayer extends FakeClipPlayer {
  _UnrecordedRuleClipPlayer({required this.unrecordedIds});

  final Set<String> unrecordedIds;

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    preloaded.addAll(clipIds);
    return const [];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    played.add(clipId);
    playedRates.add(1.0);
    if (unrecordedIds.contains(clipId)) return false;
    return true;
  }
}
