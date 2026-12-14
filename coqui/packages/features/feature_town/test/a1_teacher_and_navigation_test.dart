import 'dart:async';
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
      if (e.value is String && !e.key.startsWith('quest_'))
        e.key: e.value as String,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  final rules = [
    for (final r in rawRules)
      if (!const {'house_v3', 'house_v4'}.contains(
        ((r as Map<String, dynamic>)['criteria']
            as Map<String, dynamic>?)?['quest'],
      ))
        TownDialogueRule.fromJson(r),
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
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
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
          tester
              .state<TownRoomScreenState>(find.byType(TownRoomScreen))
              .setCameraZoom(1, pin: true);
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

  group('Fix 2: 1-tap map button & in-world doorways', () {
    testWidgets(
      'return pill is absent, round map button opens Town Map, and in-world doorways travel cleanly',
      (tester) async {
        _setPhoneView(tester);
        const interRoomExpectations = [
          ('family_house_living', 'family_house_front'),
          ('family_house_patio', 'family_house_living'),
          ('family_house_kitchen', 'family_house_living'),
          ('family_house_bedroom', 'family_house_living'),
          ('family_house_bathroom', 'family_house_living'),
        ];

        // Front yard has no bottom return pill and opens Town Map from top-start icon button.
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

        expect(find.byKey(TownRoomKeys.returnDoorwayButtonKey), findsNothing);
        final mapBtn = find.byKey(TownRoomKeys.mapButtonKey);
        expect(mapBtn, findsOneWidget);
        await tester.tap(mapBtn);
        await tester.pump();
        expect(mapOpened, 1);

        // Interior rooms travel back cleanly via in-world doorway taps.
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

          expect(
            find.byKey(TownRoomKeys.returnDoorwayButtonKey),
            findsNothing,
            reason: 'Return pill should stay removed in $roomId',
          );

          final state = tester.state<TownRoomScreenState>(
            find.byType(TownRoomScreen),
          );
          final bundle = state.currentVisualBundle!;
          final doorway = bundle.layout.doorways.firstWhere(
            (d) => d.targetRoomId == expectedParent,
          );
          final doorRect = bundle.doorwayRect(
            doorway,
            corner: state.activeRoomCorner,
          );
          engine.commands.clear();
          await tapScenePixel(
            tester,
            doorRect.x + doorRect.w / 2,
            doorRect.y + doorRect.h / 2,
          );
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
          initialState: _a1Snapshot(buildingId: 'home', roomId: 'home_living'),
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

        final bundle = esPack.rooms['home_living']!;
        final returnDoor = bundle.doorways.firstWhere(
          (d) => d.targetRoomId == 'home_doorstep',
        );
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        if (state.currentVisualBundle!.is3dRoom) {
          state.setCameraZoom(1);
          await tester.pump();
        }
        final cam = state.currentCamera;
        final stageFinder = find.byKey(TownRoomKeys.stageViewKey);
        final stageTopLeft = tester.getTopLeft(stageFinder);
        final stageSize = tester.getSize(stageFinder);
        final doorRect = state.currentVisualBundle!.doorwayRect(
          returnDoor,
          corner: state.activeRoomCorner,
        );
        final doorCenterPicX = doorRect.x + doorRect.w / 2;
        final screenX =
            stageTopLeft.dx +
            (doorCenterPicX - cam[0]) * stageSize.width / cam[2];
        final screenY = state.currentVisualBundle!.is3dRoom
            ? stageTopLeft.dy +
                  ((doorRect.y + doorRect.h / 2) - cam[1]) *
                      stageSize.height /
                      cam[3]
            : 810.0;

        // Tap inside the return doorway (or bottom-safe band aligned with it in 2D).
        engine.commands.clear();
        await tester.tapAt(Offset(screenX, screenY));
        await tester.pump();
        expect(
          engine.commands.whereType<TravelTo>().map((c) => c.roomId),
          contains('home_doorstep'),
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
        final lockedStageItem = esPack.items.values.firstWhere(
          (i) =>
              i.level == CefrLevel.a1 &&
              i.tags.contains('stage:a1_4') &&
              i.id != 'item_water' &&
              i.id != 'item_juice',
        );
        expect(
          TownA1Layer.isItemUnlockedForLevel(
            item: lockedStageItem,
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
        clips.tones.clear();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_living_sofa');
        await tester.pump();

        expect(find.byKey(TownRoomKeys.lockedInteractionHintKey), findsNothing);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);
        expect(clips.tones, isNotEmpty);
        expect(
          engine.commands,
          contains(const TapObject('ta_fh_living_sofa', itemId: 'item_sofa')),
        );

        // Tapping a word token in Mamá's subtitle opens the single-word meaning chip on demand.
        final bannerFinder = find.byKey(TownRoomKeys.companionWarmBannerKey);
        if (bannerFinder.evaluate().isNotEmpty) {
          final wordFinder = find.descendant(
            of: bannerFinder,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  w.data != null &&
                  w.data!.trim().isNotEmpty &&
                  esPack.items.values.any(
                    (it) =>
                        it.lemma.toLowerCase() ==
                        w.data!
                            .replaceAll(RegExp(r'[^a-záéíóúñ]'), '')
                            .toLowerCase(),
                  ),
            ),
          );
          if (wordFinder.evaluate().isNotEmpty) {
            await tester.tap(wordFinder.first);
            await tester.pump();
            expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
          }
        }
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
      progress.answer(first!.progressKey, Skill.ear, ok: true);
      progress.answer(first.progressKey, Skill.mouth, ok: true);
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
        expect(find.byKey(TownRoomKeys.companionWarmBannerKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.a1ExtraIntroButtonKey), findsNothing);
        expect(clips.played, isNotEmpty);
        expect(progress.words, isEmpty);

        // Tap 1 on Mamá: Mode 1 Introduce & Model.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);
        final introducedId = state.activeGuidanceBeat!.targetItemId!;
        final introducedKey = esPack.items[introducedId]!.progressKey;
        final introducedLemma = esPack.items[introducedId]!.lemma;
        expect(clips.played, isNotEmpty);
        expect(progress.words, isEmpty);

        // Tap 2 on Mamá: Mode 2 Point & Find (Skill.ear listening prompt).
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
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
        expect(progress.word(introducedKey)?.ear.bien, greaterThanOrEqualTo(1));
        expect(progress.word(introducedId), isNull);

        final mouthPrompt = state.effectiveActivePrompt;
        expect(mouthPrompt, isNotNull);
        expect(mouthPrompt!.kind, TownPromptKind.speaking);
        expect(mouthPrompt.dueWordId, introducedId);
        // Quiet toggle sits beside the mic during a speaking turn.
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsNothing);

        // Speak via mic button -> FakeSpeechListener returns target lemma -> logs Skill.mouth!
        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          progress.word(introducedKey)?.mouth.bien,
          greaterThanOrEqualTo(1),
        );
        expect(progress.word(introducedId), isNull);

        // Quiet toggle is absent on an idle room.
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);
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

        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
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
        final targetKey = esPack.items[targetId]!.progressKey;
        expect(progress.word(targetKey)?.ear.n, greaterThanOrEqualTo(1));
        expect(progress.word(targetKey)?.ear.bien ?? 0, 0);
        expect(progress.word(targetId), isNull);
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
        final firstItem = TownA1Teacher.nextUnmetRoomItem(
          pack: esPack,
          layout: room,
          progress: progress,
          avoidDoorwayOverlap: true,
        )!;
        final recordedItemClip = firstItem.forms['clipId']!;
        expect(recordedItemClip, isNotEmpty);

        final introRuleClips = {
          for (final r in esPack.dialogueRules)
            if (r.criteria['event'] == 'intro' &&
                r.criteria['speaker'] == 'mama' &&
                r.criteria['itemId'] == firstItem.id &&
                r.clipId != null &&
                r.clipId!.isNotEmpty)
              r.clipId!,
        };
        final listenRuleClips = {
          for (final r in esPack.dialogueRules)
            if (r.criteria['event'] == 'prompt' &&
                r.criteria['promptKind'] == 'listening' &&
                r.criteria['speaker'] == 'mama' &&
                (r.criteria['itemId'] == firstItem.id ||
                    r.criteria['itemId'] == null) &&
                r.clipId != null &&
                r.clipId!.isNotEmpty)
              r.clipId!,
        };
        expect(introRuleClips, isNotEmpty);
        expect(listenRuleClips, isNotEmpty);

        final clips = _UnrecordedRuleClipPlayer(
          unrecordedIds: {...introRuleClips, ...listenRuleClips},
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
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.pump();

        // The unrecorded rule clips fail their preload, so none plays.
        expect(clips.played, [recordedItemClip]);
        expect(
          state.unrecordedClipIds.intersection(introRuleClips),
          isNotEmpty,
        );

        // Mode 2 (Point & Find): listen_prompt rule clip returns false -> caches ID & falls back.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.pump();

        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(clips.played, [recordedItemClip]);
        expect(
          state.unrecordedClipIds.intersection(listenRuleClips),
          isNotEmpty,
        );

        // Tapping Mamá uses cached unrecorded ID and skips directly to the recorded item clip.
        expect(find.byKey(TownRoomKeys.repeatButtonKey), findsNothing);
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        expect(clips.played, [recordedItemClip]);
      },
    );

    testWidgets(
      'cheer then intro: an unrecorded intro clip shows the fallback word, not the full sentence',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final room = esPack.rooms['family_house_living']!;
        // The people in the room are met already, so Mamá starts with a prop.
        for (final id in const [
          'item_mom',
          'item_dad',
          'item_brother',
          'item_sister',
          'item_baby',
          'item_family',
        ]) {
          TownA1Layer.recordWordMetInProgress(progress, esPack, id);
        }
        final firstItem = TownA1Teacher.nextUnmetRoomItem(
          pack: esPack,
          layout: room,
          progress: progress,
          avoidDoorwayOverlap: true,
        )!;
        final introRuleClips = {
          for (final r in esPack.dialogueRules)
            if (r.criteria['event'] == 'intro' &&
                r.clipId != null &&
                r.clipId!.isNotEmpty)
              r.clipId!,
        };
        final clips = _UnrecordedRuleClipPlayer(unrecordedIds: introRuleClips);
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: FakeTownEngine(
                  initialState: _a1Snapshot(roomId: 'family_house_living'),
                ),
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
        // The camera no longer frames the guided prop: view the whole room.
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Mamá introduces the first prop; tapping that prop cheers, then
        // introduces the next one.
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        clips.played.clear();
        await tapScenePixel(
          tester,
          0,
          0,
          area: room.touchAreas
              .firstWhere((ta) => ta.itemId == firstItem.id)
              .id,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        final nextId = state.activeGuidanceBeat?.targetItemId;
        expect(nextId, isNotNull);
        expect(nextId, isNot(firstItem.id));
        final nextItem = esPack.items[nextId]!;
        final label = TownA1Teacher.spokenItemLabel(nextItem);
        expect(clips.played.last, nextItem.forms['clipId']);
        expect(state.activeGuidanceBeat?.text, label);
        expect(state.companionPokeText, label);
      },
    );

    testWidgets(
      'Mode 4 in need destination room starts due review for item_bread when all kitchen items are met',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_kitchen',
            areaNeeds: const {NeedArea.hungry: NeedSeverity.high},
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          progress: progress,
          reduceMotion: true,
        );
        final now = services.clock.nowMs();

        // Mark all A1 items met and not due so every stage is unlocked and all
        // kitchen items are already met.
        final plateKey = esPack.items['item_plate']!.progressKey;
        final breadKey = esPack.items['item_bread']!.progressKey;
        for (final item in esPack.items.values) {
          if (item.level != CefrLevel.a1) continue;
          final key = item.progressKey;
          if (key.isEmpty || key == plateKey || key == breadKey) continue;
          progress.put(
            WordRecord(
              w: key,
              primera: now - 100000,
              ear: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
              mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
            ),
          );
        }

        // Make both a non-hungry kitchen item (earlier due) and item_bread
        // (NeedArea.hungry) due for review in family_house_kitchen.
        expect(esPack.items['item_bread']?.area, NeedArea.hungry);
        expect(esPack.items['item_plate']?.area, isNull);
        progress.put(
          WordRecord(
            w: plateKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 5000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
        );
        progress.put(
          WordRecord(
            w: breadKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: services,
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
        expect(state.effectiveActivePrompt, isNull);

        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        expect(state.effectiveActivePrompt, isNotNull);
        expect(state.effectiveActivePrompt!.kind, TownPromptKind.listening);
        expect(state.effectiveActivePrompt!.dueWordId, 'item_bread');
      },
    );

    testWidgets(
      'listening celebration audio finishes before Say It Back prompt clip plays and walk away cancels it',
      (tester) async {
        _setPhoneView(tester);
        final mama = esPack.npcs['mama']!;
        final room = esPack.rooms['family_house_front']!;
        final acceptedRule = TownA1Teacher.selectFeedbackRule(
          pack: esPack,
          speaker: mama,
          event: 'speech_accepted',
        );
        expect(acceptedRule, isNotNull);
        final allAcceptedClips = {
          for (final r in esPack.dialogueRules)
            if ((r.criteria['event'] == 'speech_accepted' ||
                    r.criteria['event'] == 'cheer') &&
                (r.criteria['speaker'] == mama.id ||
                    (r.criteria['speaker'] == null &&
                        r.criteria['role'] == mama.role)) &&
                r.clipId != null &&
                r.clipId!.isNotEmpty)
              r.clipId!,
        };

        // Part 1: speaking prompt clip waits until acceptedClip completes.
        final clips1 = _CompleterClipPlayer(deferredIds: allAcceptedClips);
        final progress1 = FakeProgressStore();
        final engine1 = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine1,
                pack: esPack,
                clips: clips1,
                progress: progress1,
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

        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        final state1 = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final targetId1 = state1.effectiveActivePrompt!.dueWordId!;
        final speakingClip1 = TownA1Layer.buildA1InteractionPrompt(
          pack: esPack,
          targetItem: esPack.items[targetId1]!,
          skill: Skill.mouth,
          quietMode: false,
          speaker: mama,
          room: room,
        ).clipId!;
        final speakingPromptClips1 = {
          for (final r in esPack.dialogueRules)
            if (r.criteria['event'] == 'prompt' &&
                r.criteria['promptKind'] == 'speaking' &&
                (r.criteria['speaker'] == mama.id ||
                    (r.criteria['speaker'] == null &&
                        r.criteria['role'] == mama.role)) &&
                r.clipId != null &&
                r.clipId!.isNotEmpty)
              r.clipId!,
        };
        expect(speakingClip1, isNotEmpty);
        expect(allAcceptedClips, isNot(contains(speakingClip1)));

        clips1.played.clear();
        await tapScenePixel(
          tester,
          0,
          0,
          area: room.touchAreas.firstWhere((ta) => ta.itemId == targetId1).id,
        );
        await tester.pump();

        // UI transitions synchronously, while audio waits on acceptedClip.
        expect(state1.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(clips1.played.length, 1);
        final playedAccept1 = clips1.played.single;
        expect(allAcceptedClips, contains(playedAccept1));
        expect(clips1.played.any(speakingPromptClips1.contains), isFalse);

        clips1.completers[playedAccept1]!.complete(true);
        // The speaking prompt starts after the channel's gap.
        await tester.pump(const Duration(milliseconds: 300));

        expect(clips1.played.length, 2);
        expect(clips1.played[0], playedAccept1);
        expect(speakingPromptClips1, contains(clips1.played[1]));

        // Part 2: walking away before acceptedClip finishes cancels speakingClip.
        final clips2 = _CompleterClipPlayer(deferredIds: allAcceptedClips);
        final progress2 = FakeProgressStore();
        final engine2 = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              key: const ValueKey('part2'),
              services: makeRoomServices(
                engine: engine2,
                pack: esPack,
                clips: clips2,
                progress: progress2,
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

        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        final state2 = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final targetId2 = state2.effectiveActivePrompt!.dueWordId!;
        clips2.played.clear();

        await tapScenePixel(
          tester,
          0,
          0,
          area: room.touchAreas.firstWhere((ta) => ta.itemId == targetId2).id,
        );
        await tester.pump();
        expect(clips2.played.length, 1);
        final playedAccept2 = clips2.played.single;
        expect(allAcceptedClips, contains(playedAccept2));

        await tester.tap(find.byKey(TownRoomKeys.walkAwayButtonKey));
        await tester.pump();
        expect(state2.effectiveActivePrompt, isNull);

        clips2.completers[playedAccept2]!.complete(true);
        await tester.pump();

        expect(clips2.played, [playedAccept2]);
        expect(clips2.played.any(speakingPromptClips1.contains), isFalse);
      },
    );

    testWidgets(
      'Say It Back never falls back to target word clip when speaking rule clip fails or is unrecorded',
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

        final speakingPrompt = TownA1Layer.buildA1InteractionPrompt(
          pack: esPack,
          targetItem: firstItem,
          skill: Skill.mouth,
          quietMode: false,
          speaker: mama,
          room: room,
        );
        final speakingRuleClip = speakingPrompt.clipId!;
        expect(speakingRuleClip, isNot(recordedItemClip));

        // Even with unrecordedClipIds containing all matching speaking rule clips,
        // buildA1InteractionPrompt for speaking must never fall back to item clip.
        final unrecordedSpeakingClips = {
          speakingRuleClip,
          'a1_mama_ask_what',
          for (final r in esPack.dialogueRules)
            if (r.criteria['event'] == 'prompt' &&
                r.criteria['promptKind'] == 'speaking' &&
                (r.criteria['speaker'] == mama.id ||
                    (r.criteria['speaker'] == null &&
                        r.criteria['role'] == mama.role)) &&
                r.clipId != null &&
                r.clipId!.isNotEmpty)
              r.clipId!,
        };
        final unrecordedSpeakingPrompt = TownA1Layer.buildA1InteractionPrompt(
          pack: esPack,
          targetItem: firstItem,
          skill: Skill.mouth,
          quietMode: false,
          speaker: mama,
          room: room,
          unrecordedClipIds: unrecordedSpeakingClips,
        );
        expect(unrecordedSpeakingPrompt.clipId, isNot(recordedItemClip));

        final clips = _UnrecordedRuleClipPlayer(
          unrecordedIds: unrecordedSpeakingClips,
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

        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);
        final targetId = state.effectiveActivePrompt!.dueWordId!;
        expect(targetId, firstItem.id);

        clips.played.clear();
        await tapScenePixel(
          tester,
          0,
          0,
          area: room.touchAreas.firstWhere((ta) => ta.itemId == targetId).id,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        expect(state.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        // Only the celebration plays: the unrecorded speaking rule clips fail
        // their preload instead of playing.
        expect(clips.played.length, 1);
        expect(clips.played, isNot(contains(recordedItemClip)));
        expect(
          state.unrecordedClipIds.intersection(unrecordedSpeakingClips),
          isNotEmpty,
        );

        // Tapping Mamá during Say It Back also never plays the word clip.
        expect(find.byKey(TownRoomKeys.repeatButtonKey), findsNothing);
        clips.played.clear();
        await tapScenePixel(tester, 0, 0, npc: 'mama');
        await tester.pump();

        expect(clips.played, isEmpty);
        expect(clips.played, isNot(contains(recordedItemClip)));
      },
    );

    test('selectNeedCueRule skips slotted templates and dueWordSlot rules', () {
      final mama = esPack.npcs['mama']!;
      final slottedPack = FakeTownPack(
        language: esPack.language,
        layout: esPack.layout,
        items: esPack.items,
        rooms: esPack.rooms,
        npcs: esPack.npcs,
        dialogueRules: [
          TownDialogueRule(
            id: 'slotted_need_cue',
            criteria: {
              'event': 'need_cue',
              'activeNeed': 'hungry',
              'speaker': 'mama',
              'building': 'family_house',
              'level': 'a1',
            },
            template: 'Quiero {item} ahora.',
            clipId: 'slotted_clip',
            dueWordSlot: 'item',
          ),
          TownDialogueRule(
            id: 'brace_only_need_cue',
            criteria: {
              'event': 'need_cue',
              'activeNeed': 'hungry',
              'speaker': 'mama',
              'building': 'family_house',
              'level': 'a1',
            },
            template: 'Necesito {word}.',
            clipId: 'brace_only_clip',
          ),
        ],
        signs: esPack.signs,
      );

      final selected = TownA1Teacher.selectNeedCueRule(
        pack: slottedPack,
        speaker: mama,
        need: NeedArea.hungry,
        buildingId: 'family_house',
      );
      expect(selected, isNull);
    });

    test('nextDueReview with preferredArea == null prioritizes out-of-room Skill.ear over in-room Skill.mouth', () {
      final progress = FakeProgressStore();
      final snapshot = _a1Snapshot(roomId: 'family_house_front');
      const now = 1000000;

      // In-room item (item_house, in family_house_front): Skill.mouth due.
      progress.put(
        WordRecord(
          w: esPack.items['item_house']!.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 3, bien: 1, due: now + 100000),
          mouth: SkillRecord(etapa: 1, due: now - 5000),
        ),
      );
      // Out-of-room item (verb_knock, non-prop in stage a1_1): Skill.ear due.
      progress.put(
        WordRecord(
          w: esPack.items['verb_knock']!.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
          mouth: SkillRecord(etapa: 1, due: now + 100000),
        ),
      );

      final globalReview = TownA1Layer.nextDueReview(
        pack: esPack,
        progress: progress,
        nowMs: now,
        learnerLevel: CefrLevel.a1,
        snapshot: snapshot,
        currentRoomId: 'family_house_front',
      );
      expect(globalReview?.item.id, 'verb_knock');
      expect(globalReview?.skill, Skill.ear);

      // When inRoomOnly is true, stays strictly inside family_house_front.
      final inRoomReview = TownA1Layer.nextDueReview(
        pack: esPack,
        progress: progress,
        nowMs: now,
        learnerLevel: CefrLevel.a1,
        snapshot: snapshot,
        currentRoomId: 'family_house_front',
        inRoomOnly: true,
      );
      expect(inRoomReview?.item.id, 'item_house');
      expect(inRoomReview?.skill, Skill.mouth);
    });

    test('nextUnmetNonPropA1Item reaches all non-prop A1 items across stages so 80% isA1GraduationReady is achievable', () {
      final progress = FakeProgressStore();
      final snapshot = _a1Snapshot(roomId: 'family_house_front');
      final allPropIds = TownA1Teacher.allRoomPropItemIds(esPack);

      expect(allPropIds.contains('phrase_hello'), isFalse);
      expect(allPropIds.contains('verb_knock'), isFalse);
      expect(
        TownA1Layer.isA1GraduationReady(pack: esPack, progress: progress),
        isFalse,
      );

      // Complete all unlocked room props first (simulating exploring unlocked rooms)
      // and all non-prop items surfaced by nextUnmetNonPropA1Item stage by stage.
      var safety = 0;
      while (safety++ < 600) {
        final unlocked = TownA1Layer.computeUnlockedA1Stages(
          pack: esPack,
          progress: progress,
        );
        var markedProp = false;
        for (final room in esPack.rooms.values) {
          final building = esPack.layout.buildingById(room.buildingId);
          if (building != null &&
              !TownA1Layer.isBuildingUnlockedForA1(
                building: building,
                snapshot: snapshot,
                pack: esPack,
                progress: progress,
                unlockedStages: unlocked,
              )) {
            continue;
          }
          for (final ta in room.touchAreas) {
            final itemId = ta.itemId;
            if (itemId == null) continue;
            final item = esPack.items[itemId];
            if (item == null || item.level != CefrLevel.a1) continue;
            if (!TownA1Layer.isItemMetInProgress(progress, item) &&
                TownA1Layer.isItemUnlockedForLevel(
                  item: item,
                  snapshot: snapshot,
                  pack: esPack,
                  progress: progress,
                  unlockedStages: unlocked,
                )) {
              TownA1Layer.recordItemMetInProgress(progress, item);
              markedProp = true;
            }
          }
        }
        final nonProp = TownA1Teacher.nextUnmetNonPropA1Item(
          pack: esPack,
          layout: esPack.rooms['family_house_front']!,
          snapshot: snapshot,
          progress: progress,
        );
        if (nonProp != null) {
          TownA1Layer.recordItemMetInProgress(progress, nonProp);
        } else if (!markedProp) {
          break;
        }
      }

      expect(
        TownA1Layer.isA1GraduationReady(pack: esPack, progress: progress),
        isTrue,
      );
    });

    testWidgets(
      'when room props are met, Mamá teaches non-prop A1 items (Mode 1 -> Mode 2 fallback pills -> Mode 3) while keeping doorway cue',
      (tester) async {
        _setPhoneView(tester);
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final speech = FakeSpeechListener(results: [''], instant: true);
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          speech: speech,
          progress: progress,
          reduceMotion: true,
        );
        final now = services.clock.nowMs();
        final frontRoom = esPack.rooms['family_house_front']!;

        // Mark every physical prop in family_house_front met and not due.
        for (final ta in frontRoom.touchAreas) {
          final id = ta.itemId;
          if (id == null) continue;
          final key = esPack.items[id]?.progressKey;
          if (key == null || key.isEmpty) continue;
          progress.put(
            WordRecord(
              w: key,
              primera: now - 100000,
              ear: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
              mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
            ),
          );
        }

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: services,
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
        // On room entry with all front props met, doorway cue lights up.
        expect(state.activeGuidanceBeat?.isRoomGreeting, isTrue);
        expect(state.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');

        // Tap 1 on Mamá: Mode 1 Introduce & Model for first non-prop A1-1 item.
        final propIds = TownA1Teacher.allRoomPropItemIds(esPack);
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);
        final firstNonPropId = state.activeGuidanceBeat!.targetItemId!;
        expect(propIds.contains(firstNonPropId), isFalse);
        final firstNonProp = esPack.items[firstNonPropId]!;
        expect(firstNonProp.level, CefrLevel.a1);
        expect(clips.played, isNotEmpty);

        // Tap 2 on Mamá: Mode 2 Point & Find renders compact fallback listening pills.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        final listenPrompt = state.effectiveActivePrompt;
        expect(listenPrompt, isNotNull);
        expect(listenPrompt!.kind, TownPromptKind.listening);
        expect(listenPrompt.dueWordId, firstNonPropId);
        final optionFinder = find.byKey(
          TownRoomKeys.listeningOptionKey(firstNonPropId),
        );
        expect(optionFinder, findsOneWidget);

        // Tapping the right pill marks the non-prop item met and advances to Mode 3.
        speech.results
          ..clear()
          ..add(firstNonProp.lemma);
        await tester.tap(optionFinder);
        await tester.pump();
        await tester.pump();

        expect(TownA1Layer.isItemMetInProgress(progress, firstNonProp), isTrue);
        final speakPrompt = state.effectiveActivePrompt;
        expect(speakPrompt, isNotNull);
        expect(speakPrompt!.kind, TownPromptKind.speaking);
        expect(speakPrompt.dueWordId, firstNonPropId);

        // Speaking the word logs Skill.mouth and returns to Mode 4 with doorway cue lit.
        await tester.tap(find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          progress.word(firstNonProp.progressKey)?.mouth.bien,
          greaterThanOrEqualTo(1),
        );
        expect(progress.word(firstNonPropId), isNull);
        expect(state.effectiveActivePrompt, isNull);
        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.needGuidance);
        expect(state.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');

        // Tapping Mamá again continues to the next non-prop A1-1 item.
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();

        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        final secondNonPropId = state.activeGuidanceBeat!.targetItemId!;
        expect(secondNonPropId, isNot(firstNonPropId));
        expect(propIds.contains(secondNonPropId), isFalse);
      },
    );

    testWidgets(
      'first tap on unmet prop plays only intro rule clip when recorded, or falls back once to item tap clip when unrecorded',
      (tester) async {
        _setPhoneView(tester);

        // 1) Recorded intro rule clip: ONLY a1_mama_intro_window plays (no overlap with a1_tap_window).
        final recordedClips = _CompleterClipPlayer(
          deferredIds: const {'a1_mama_intro_window'},
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              key: const ValueKey('recorded_intro_prop_tap'),
              services: makeRoomServices(
                engine: FakeTownEngine(
                  initialState: _a1Snapshot(roomId: 'family_house_front'),
                ),
                pack: esPack,
                clips: recordedClips,
                progress: FakeProgressStore(),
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

        recordedClips.played.clear();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();

        expect(recordedClips.played, equals(const ['a1_mama_intro_window']));
        expect(
          recordedClips.completers.containsKey('a1_mama_intro_window'),
          isTrue,
        );

        recordedClips.completers['a1_mama_intro_window']!.complete(true);
        await tester.pump();
        expect(recordedClips.played, equals(const ['a1_mama_intro_window']));

        // 2) Unrecorded intro rule clip: falls back cleanly to playing a1_tap_window once.
        final unrecordedClips = _UnrecordedRuleClipPlayer(
          unrecordedIds: const {'a1_mama_intro_window'},
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              key: const ValueKey('unrecorded_intro_prop_tap'),
              services: makeRoomServices(
                engine: FakeTownEngine(
                  initialState: _a1Snapshot(roomId: 'family_house_front'),
                ),
                pack: esPack,
                clips: unrecordedClips,
                progress: FakeProgressStore(),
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

        unrecordedClips.played.clear();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        await tester.pump();

        // The unrecorded clip fails its preload, so the recorded variant plays.
        expect(
          unrecordedClips.played,
          equals(const ['a1_mama_intro_window_v2']),
        );
      },
    );
  });
}

class _UnrecordedRuleClipPlayer extends FakeClipPlayer {
  _UnrecordedRuleClipPlayer({required this.unrecordedIds});

  final Set<String> unrecordedIds;

  /// A clip with no recording fails its preload; only that marks it unrecorded.
  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = clipIds.toList();
    preloaded.addAll(ids);
    return [
      for (final id in {...ids})
        if (unrecordedIds.contains(id)) id,
    ];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    played.add(clipId);
    playedRates.add(1.0);
    if (unrecordedIds.contains(clipId)) return false;
    return true;
  }
}

class _CompleterClipPlayer extends FakeClipPlayer {
  _CompleterClipPlayer({required this.deferredIds});

  final Set<String> deferredIds;
  final Map<String, Completer<bool>> completers = {};

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    preloaded.addAll(clipIds);
    return const [];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) {
    played.add(clipId);
    playedRates.add(1.0);
    if (deferredIds.contains(clipId)) {
      final completer = Completer<bool>();
      completers[clipId] = completer;
      return completer.future;
    }
    return Future<bool>.value(true);
  }
}
