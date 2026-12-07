import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/quests/town_porch_script.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/rendering.dart';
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

FakeTownPack _loadFullEsPack({Map<String, String> itemMeanings = const {}}) {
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
  ];
  final items = Map<String, TownItem>.of(base.pack.items);
  for (final entry in itemMeanings.entries) {
    final existing = items[entry.key];
    if (existing == null) continue;
    items[entry.key] = TownItem(
      id: existing.id,
      lemma: existing.lemma,
      kind: existing.kind,
      level: existing.level,
      speakingTier: existing.speakingTier,
      situationId: existing.situationId,
      area: existing.area,
      isFalseFriend: existing.isFalseFriend,
      forms: existing.forms,
      synonyms: existing.synonyms,
      tags: existing.tags,
      isCore: existing.isCore,
      meaning: entry.value,
    );
  }
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: rules,
    signs: signs,
  );
}

bool _rectsOverlap(TownPicRect a, TownPicRect b) =>
    a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;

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

  group('Day-1 room cast, life-stage gating, animal sprites & separation', () {
    test(
      '1. Day-1 family_house_front morning renders ONLY mama (+ player)',
      () {
        final room = esPack.rooms['family_house_front']!;
        final snapshot = TownSnapshot(
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_front',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 20,
          appearance: CreatorCatalog.defaultKidAppearance,
          unlockedBuildingIds: const {'family_house', 'town_square'},
        );

        final npcs = TownA1Layer.npcsForRoom(
          pack: esPack,
          snapshot: snapshot,
          layout: room,
          isA1KidMode: true,
          lifeStage: TownLifeStage.a1Kid,
        );
        expect(npcs.map((n) => n.id).toList(), ['mama']);

        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: esPack,
          isHomeBuilding: true,
          worldSprites: world,
          initialBlock: TownTimeBlock.morning,
        );
        final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);
        final display = Uint32List(room.sizeW * room.sizeH);
        final spawn = bundle.layout.spots['spawn']!;
        final hitRects = bundle.renderFrame(
          engine: engine,
          display: display,
          frame: StoryFrame(room.sizeW, room.sizeH, 1),
          cam: [0, 0, room.sizeW, room.sizeH],
          snapshot: snapshot,
          pack: esPack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: spawn.x,
          playerY: spawn.y,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          companionNpcId: 'mama',
          isA1KidMode: true,
          lifeStage: TownLifeStage.a1Kid,
        );

        expect(hitRects.keys.toList(), ['mama']);
        for (final forbidden in const [
          'spouse_f',
          'spouse_m',
          'papa',
          'abuela',
          'hermana',
          'coqui_mascota',
        ]) {
          expect(hitRects.containsKey(forbidden), isFalse);
        }
      },
    );

    test('2. Quiet personal rooms render 0 NPCs across all 5 time blocks in both a1_kid and a2_adult', () {
      for (final roomId in TownA1Layer.quietPersonalRoomIds) {
        final room = esPack.rooms[roomId]!;
        for (final block in TownTimeBlock.values) {
          for (final stage in TownLifeStage.values) {
            final kidMode = stage == TownLifeStage.a1Kid;
            final snapshot = TownSnapshot(
              currentBuildingId: room.buildingId,
              currentRoomId: room.id,
              timeBlock: block,
              townDay: 1,
              learnerLevel: kidMode ? CefrLevel.a1 : CefrLevel.a2,
              money: 20,
              appearance: kidMode
                  ? CreatorCatalog.defaultKidAppearance
                  : CreatorCatalog.defaultAdultAppearance,
              unlockedBuildingIds: {room.buildingId},
            );
            final npcs = TownA1Layer.npcsForRoom(
              pack: esPack,
              snapshot: snapshot,
              layout: room,
              isA1KidMode: kidMode,
              lifeStage: stage,
              worldFlags: kidMode
                  ? const {}
                  : const {'lifeStage': 'a2_adult', 'movedOut': true},
            );
            expect(
              npcs,
              isEmpty,
              reason: '$roomId ${block.name} ${stage.id} must have 0 NPCs',
            );
          }
        }
      }
    });

    test('3 & 5. Full 11 rooms x 5 time blocks x 5 life-stage/flag matrix enforces cap <= 2, gating, and zero overlapping hitboxes/positions', () {
      final profiles =
          <
            ({
              String name,
              CefrLevel level,
              TownLifeStage stage,
              bool kidMode,
              Map<String, Object?> flags,
            })
          >[
            (
              name: 'a1_kid',
              level: CefrLevel.a1,
              stage: TownLifeStage.a1Kid,
              kidMode: true,
              flags: const {},
            ),
            (
              name: 'a2_adult',
              level: CefrLevel.a2,
              stage: TownLifeStage.a2Adult,
              kidMode: false,
              flags: const {'lifeStage': 'a2_adult', 'movedOut': true},
            ),
            (
              name: 'b2_no_spouse',
              level: CefrLevel.b2,
              stage: TownLifeStage.a2Adult,
              kidMode: false,
              flags: const {'lifeStage': 'a2_adult', 'movedOut': true},
            ),
            (
              name: 'b2_spouse_f',
              level: CefrLevel.b2,
              stage: TownLifeStage.a2Adult,
              kidMode: false,
              flags: const {
                'lifeStage': 'a2_adult',
                'movedOut': true,
                'chosenSpouseId': 'spouse_f',
              },
            ),
            (
              name: 'b2_spouse_m',
              level: CefrLevel.b2,
              stage: TownLifeStage.a2Adult,
              kidMode: false,
              flags: const {
                'lifeStage': 'a2_adult',
                'movedOut': true,
                'chosenSpouseId': 'spouse_m',
              },
            ),
          ];

      for (final roomId in authoredRooms) {
        final room = esPack.rooms[roomId]!;
        final isHome =
            room.buildingId == 'family_house' || room.buildingId == 'home';
        final bundle = TownRoomVisualBundle.build(
          layout: room,
          pack: esPack,
          isHomeBuilding: isHome,
          worldSprites: world,
        );
        final spawn = bundle.layout.spots['spawn']!;
        final clampedPlayer = bundle.runtime.clampToWalkable(spawn.x, spawn.y);

        for (final block in TownTimeBlock.values) {
          for (final profile in profiles) {
            final snapshot = TownSnapshot(
              currentBuildingId: room.buildingId,
              currentRoomId: room.id,
              timeBlock: block,
              townDay: 1,
              learnerLevel: profile.level,
              money: 20,
              appearance: profile.kidMode
                  ? CreatorCatalog.defaultKidAppearance
                  : CreatorCatalog.defaultAdultAppearance,
              unlockedBuildingIds: {room.buildingId},
            );
            final preCapScheduled = TownA1Layer.scheduledNpcsForRoom(
              pack: esPack,
              snapshot: snapshot,
              layout: bundle.layout,
              effectiveLifeStage: profile.stage,
              worldFlags: profile.flags,
            );
            final label = '$roomId ${block.name} ${profile.name}';
            expect(
              preCapScheduled.length,
              lessThanOrEqualTo(2),
              reason:
                  '$label pre-cap scheduled exceeds 2: ${[for (final n in preCapScheduled) n.id]}',
            );

            final npcs = TownA1Layer.npcsForRoom(
              pack: esPack,
              snapshot: snapshot,
              layout: bundle.layout,
              isA1KidMode: profile.kidMode,
              lifeStage: profile.stage,
              worldFlags: profile.flags,
            );
            final ids = [for (final n in npcs) n.id];

            expect(
              npcs.length,
              lessThanOrEqualTo(2),
              reason: '$label exceeds 2-NPC cap: $ids',
            );

            if (profile.level.index < CefrLevel.b2.index || profile.kidMode) {
              expect(ids, isNot(contains('spouse_f')), reason: label);
              expect(ids, isNot(contains('spouse_m')), reason: label);
            }
            if (roomId == 'family_house_patio' &&
                block == TownTimeBlock.evening &&
                profile.name == 'b2_spouse_f') {
              expect(ids, unorderedEquals(['coqui_mascota', 'spouse_f']));
            }
            if (roomId == 'family_house_patio' &&
                block == TownTimeBlock.evening &&
                profile.name == 'b2_spouse_m') {
              expect(ids, unorderedEquals(['coqui_mascota', 'spouse_m']));
            }
            if (profile.kidMode ||
                roomId.startsWith('family_house_') ||
                roomId == 'home_living' ||
                roomId == 'home_kitchen') {
              expect(ids, isNot(contains('duena')), reason: label);
              expect(ids, isNot(contains('vecino')), reason: label);
              expect(ids, isNot(contains('vecina')), reason: label);
            }

            final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);
            final display = Uint32List(room.sizeW * room.sizeH);
            final drawn = <String, TownDrawnFigure>{};
            final companion = TownA1Layer.activeCompanionForRoom(
              pack: esPack,
              snapshot: snapshot,
              layout: bundle.layout,
              isA1KidMode: profile.kidMode,
              lifeStage: profile.stage,
              worldFlags: profile.flags,
            );
            final hitRects = bundle.renderFrame(
              engine: engine,
              display: display,
              frame: StoryFrame(room.sizeW, room.sizeH, 1),
              cam: [0, 0, room.sizeW, room.sizeH],
              snapshot: snapshot,
              pack: esPack,
              isHomeBuilding: isHome,
              activeFlags: TownVisualFlags.computeFlags(
                layout: bundle.layout,
                snapshot: snapshot,
                isHomeBuilding: isHome,
                activeHomeItemToggles: const {},
              ),
              activeHomeItemToggles: const {},
              playerX: clampedPlayer.x,
              playerY: clampedPlayer.y,
              playerDirection: CreatorDirection.front,
              playerPose: CreatorPose.idle,
              animTick: 0,
              spritePack: creators,
              companionNpcId: companion?.id,
              isA1KidMode: profile.kidMode,
              lifeStage: profile.stage,
              worldFlags: profile.flags,
              npcDrawnOut: drawn,
            );

            expect(hitRects.keys.toSet(), ids.toSet(), reason: label);

            final actorPositions = <({String id, double x, double y})>[
              (id: 'player', x: clampedPlayer.x, y: clampedPlayer.y),
              for (final entry in drawn.entries)
                (id: entry.key, x: entry.value.x, y: entry.value.y),
            ];
            for (var i = 0; i < actorPositions.length; i++) {
              for (var j = i + 1; j < actorPositions.length; j++) {
                final a = actorPositions[i];
                final b = actorPositions[j];
                final dx = a.x - b.x;
                final dy = a.y - b.y;
                final dist = math.sqrt(dx * dx + dy * dy);
                expect(
                  dist,
                  greaterThanOrEqualTo(28.0),
                  reason: '$label: ${a.id} & ${b.id} dist=$dist',
                );
                if (dy.abs() < 18.0) {
                  expect(
                    dx.abs(),
                    greaterThanOrEqualTo(34.0),
                    reason:
                        '$label: ${a.id} & ${b.id} same-band dx=${dx.abs()}',
                  );
                }
              }
            }

            final rects = hitRects.entries.toList();
            for (var i = 0; i < rects.length; i++) {
              for (var j = i + 1; j < rects.length; j++) {
                expect(
                  _rectsOverlap(rects[i].value, rects[j].value),
                  isFalse,
                  reason:
                      '$label: hitRects ${rects[i].key} & ${rects[j].key} overlap',
                );
              }
            }
          }
        }
      }
    });

    test('4. family_house_patio morning renders [coqui_mascota, hermana] with real ani_coqui sprite (h < 40px, non-human)', () {
      final room = esPack.rooms['family_house_patio']!;
      final snapshot = TownSnapshot(
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_patio',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 20,
        appearance: CreatorCatalog.defaultKidAppearance,
        unlockedBuildingIds: const {'family_house'},
      );
      final npcs = TownA1Layer.npcsForRoom(
        pack: esPack,
        snapshot: snapshot,
        layout: room,
        isA1KidMode: true,
        lifeStage: TownLifeStage.a1Kid,
      );
      expect(npcs.map((n) => n.id).toList(), ['coqui_mascota', 'hermana']);

      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: esPack,
        isHomeBuilding: true,
        worldSprites: world,
        initialBlock: TownTimeBlock.morning,
      );
      final engine = PpEngine(w: room.sizeW, h: room.sizeH, s: 26);
      final display = Uint32List(room.sizeW * room.sizeH);
      final drawn = <String, TownDrawnFigure>{};
      final spawn = bundle.layout.spots['spawn']!;
      bundle.renderFrame(
        engine: engine,
        display: display,
        frame: StoryFrame(room.sizeW, room.sizeH, 1),
        cam: [0, 0, room.sizeW, room.sizeH],
        snapshot: snapshot,
        pack: esPack,
        isHomeBuilding: true,
        activeFlags: const {},
        activeHomeItemToggles: const {},
        playerX: spawn.x,
        playerY: spawn.y,
        playerDirection: CreatorDirection.front,
        playerPose: CreatorPose.idle,
        animTick: 0,
        spritePack: creators,
        isA1KidMode: true,
        lifeStage: TownLifeStage.a1Kid,
        npcDrawnOut: drawn,
      );

      final coqui = drawn['coqui_mascota']!;
      expect(coqui.sprite.h, lessThan(40));
      final expectedWorldFrog = world.sprite('ani_coqui')!;
      expect(coqui.sprite.w, expectedWorldFrog.w);
      expect(coqui.sprite.h, expectedWorldFrog.h);
    });
  });

  group('Full-bleed TownRoomScreen UX, doorways, subtitle & word lookup', () {
    testWidgets(
      '6. full-bleed viewport (>70% height), zero clutter chrome, mama tap + word meaning, doorways, quiet A1, porch chair',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pack = esPack;
        final clips = FakeClipPlayer();
        var mapOpened = 0;

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_front',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
          ),
          onDispatch: (cmd, eng) {
            switch (cmd) {
              case TravelTo(:final buildingId, :final roomId):
                final targetRoomId =
                    roomId ??
                    pack.layout.buildingById(buildingId)?.entryRoomId ??
                    eng.state.currentRoomId;
                eng.emitSnapshot(
                  copyTownSnapshot(
                    eng.state,
                    currentBuildingId: buildingId,
                    currentRoomId: targetRoomId,
                    clearPrompt: true,
                  ),
                );
                return TownTravelledEvent(
                  fromBuildingId: eng.state.currentBuildingId,
                  toBuildingId: buildingId,
                  roomId: targetRoomId ?? '',
                );
              case SetQuietMode(:final enabled):
                eng.emitSnapshot(
                  copyTownSnapshot(eng.state, quietMode: enabled),
                );
                return const TownNoOpEvent();
              case TapObject(:final touchAreaId, :final itemId):
                return TownObjectReactedEvent(
                  touchAreaId: touchAreaId,
                  itemId: itemId,
                  label: itemId != null ? pack.items[itemId]?.lemma : null,
                );
              case SleepAtHome():
                return const TownDayAdvancedEvent(
                  townDay: 2,
                  timeBlock: TownTimeBlock.morning,
                );
              default:
                return const TownNoOpEvent();
            }
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: pack,
                    clips: clips,
                    reduceMotion: true,
                  ),
                  spritePack: creators,
                  worldSprites: world,
                  lifeStage: TownSaveStore.lifeStageKid,
                  onOpenMap: () => mapOpened++,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Full-bleed stage (> 70% of 844px viewport height).
        final stageSize = tester.getSize(
          find.byKey(TownRoomScreen.stagePixelViewKey),
        );
        expect(stageSize.height, greaterThan(844 * 0.70));

        // Zero building tabs, zero LessonSpeechBubble, zero uninvited NPCs.
        expect(
          find.byKey(TownRoomScreen.buildingTabKey('family_house')),
          findsNothing,
        );
        expect(find.byType(LessonSpeechBubble), findsNothing);
        expect(find.byKey(TownRoomScreen.npcKey('mama')), findsOneWidget);
        expect(find.byKey(TownRoomScreen.npcKey('spouse_f')), findsNothing);
        expect(find.byKey(TownRoomScreen.npcKey('papa')), findsNothing);
        expect(find.byKey(TownRoomScreen.a1ExtraIntroButtonKey), findsNothing);
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );
        expect(find.byKey(TownQuestKeys.questButtonKey), findsOneWidget);
        expect(clips.played, isNotEmpty);

        // Tap Mamá -> in Room 1 Porch she gives the active quest hint cleanly.
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        expect(clips.played, isNotEmpty);
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );
        expect(find.byKey(TownRoomScreen.a1ExtraIntroButtonKey), findsNothing);

        // Tap a real Spanish word in Mamá's subtitle -> shows English gloss,
        // and tapping again clears it.
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsNothing);
        final puertaFinder = find.text('puerta.');
        expect(puertaFinder, findsOneWidget);
        await tester.tap(puertaFinder);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsOneWidget);
        expect(find.text('puerta — door'), findsOneWidget);
        await tester.tap(puertaFinder);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsNothing);

        // Tap house facade -> free-tap word echo & word lookup works cleanly too.
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_house');
        await tester.pump();
        final casaFinder = find.text('casa');
        expect(casaFinder, findsOneWidget);
        await tester.tap(casaFinder);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsOneWidget);
        expect(find.text('casa — house'), findsOneWidget);
        await tester.tap(casaFinder);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsNothing);

        // Porch chair does NOT trigger SleepAtHome (#792 preserved).
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);

        // Idle room hides quiet toggle; A1 quiet mode never shows TownQuietReplyBubbles.
        expect(find.byKey(TownRoomScreen.quietToggleKey), findsNothing);
        engine.dispatch(const SetQuietMode(true));
        await tester.pump();
        expect(engine.commands, contains(const SetQuietMode(true)));
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsNothing);

        // Tapping exit_to_town_map invokes onOpenMap.
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final exitDoor = state.currentVisualBundle!.layout.doorways.firstWhere(
          (d) => d.id == 'exit_to_town_map',
        );
        final exitRect = state.currentVisualBundle!.doorwayRect(exitDoor);
        await tapScenePixel(
          tester,
          exitRect.x + exitRect.w / 2,
          exitRect.y + exitRect.h / 2,
        );
        expect(mapOpened, 1);

        // First tap on locked door_to_living knocks in family_house_front; after
        // call_abuela + everyone_thirsty complete, door_to_living unlocks & enters.
        await tapScenePixel(tester, 0, 0, area: 'door_to_living');
        expect(
          state.roomPlayController?.snapshot.isGatedDoorwayUnlocked,
          isFalse,
        );
        expect(engine.state.currentRoomId, 'family_house_front');

        final ctrl = state.roomPlayController!;
        ctrl.useFixture(TownPorchScript.shuttersFixtureId);
        ctrl.useFixture(TownPorchScript.doorFixtureId);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.drinkHeld();
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.mamaJuiceId);
        ctrl.giveHeldToNpc(TownPorchScript.companionMamaId);
        ctrl.takeThing(TownPorchScript.waterBottleId);
        ctrl.pourOntoThing(TownPorchScript.waterGlassId);
        ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
        ctrl.takeThing(TownPorchScript.waterGlassId);
        ctrl.giveHeldToNpc(TownPorchScript.guestAbuelaId);
        if (ctrl.snapshot.fixtures[TownPorchScript.kidChairFixtureId]?.state ==
            'occupied') {
          ctrl.useFixture(TownPorchScript.kidChairFixtureId);
        }
        ctrl.useFixture(TownPorchScript.kidChairFixtureId);
        await tester.pump();
        expect(ctrl.snapshot.isGatedDoorwayUnlocked, isTrue);

        await tapScenePixel(tester, 0, 0, area: 'door_to_living');
        expect(engine.state.currentRoomId, 'family_house_living');
      },
    );

    testWidgets(
      '7. fresh empty A1 save taps Mama -> Learn more -> completes in-world word intro and records word-met progress',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_living',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
          ),
          onDispatch: (_, _) => const TownNoOpEvent(),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: esPack,
                    progress: progress,
                    clips: clips,
                    reduceMotion: true,
                  ),
                  spritePack: creators,
                  worldSprites: world,
                  lifeStage: TownSaveStore.lifeStageKid,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownRoomScreen.a1ExtraIntroButtonKey), findsNothing);
        expect(progress.saves, 0);

        // Tap Mamá twice -> Mode 1 Introduce -> Mode 2 Point & Find listening prompt.
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );
        expect(find.byKey(TownRoomScreen.a1ExtraIntroButtonKey), findsNothing);
        expect(progress.saves, 0);

        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final prompt = roomState.effectiveActivePrompt;
        expect(prompt, isNotNull);
        expect(prompt!.kind, TownPromptKind.listening);
        final targetId = prompt.dueWordId!;
        final targetArea = roomState.currentVisualBundle!.layout.touchAreas
            .firstWhere((ta) => ta.itemId == targetId);

        roomState.setCameraZoom(1, pin: true);
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: targetArea.id);
        await tester.pump();

        expect(progress.word(targetId)?.ear.bien, greaterThanOrEqualTo(1));
        expect(
          TownA1Layer.isItemMetInProgress(progress, esPack.items[targetId]!),
          isTrue,
        );
      },
    );

    testWidgets(
      '8. two-word phrase lookup in subtitle resolves phrase_good_morning and explicit meaning overrides ID fallback',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final baseCustom = _loadFullEsPack(
          itemMeanings: const {'item_house': 'family home'},
        );
        final customPack = FakeTownPack(
          language: baseCustom.language,
          layout: baseCustom.layout,
          items: baseCustom.items,
          rooms: baseCustom.rooms,
          npcs: baseCustom.npcs,
          dialogueRules: [
            for (final r in baseCustom.dialogueRules)
              if (r.criteria['event'] != 'greet' ||
                  r.id == 'rule_a1_greet_mama_fh_morning')
                r,
          ],
          signs: const {},
        );
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_front',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house'},
          ),
          onDispatch: (cmd, _) {
            if (cmd is TapPerson) {
              return const TownDialogueEvent(
                speakerId: 'mama',
                text: '¡Buenos días!',
              );
            }
            return const TownNoOpEvent();
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: customPack,
                    clips: clips,
                    reduceMotion: true,
                  ),
                  spritePack: creators,
                  worldSprites: world,
                  lifeStage: TownSaveStore.lifeStageKid,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // On entry, Mamá greets with "¡Buenos días! ..." -> tapping "¡Buenos" resolves phrase_good_morning.
        await tester.tap(find.text('¡Buenos'));
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsOneWidget);
        expect(find.text('buenos días — good morning'), findsOneWidget);

        // Explicit TownItem.meaning takes precedence over ID fallback.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_house');
        await tester.pump();
        await tester.tap(find.text('casa.'));
        await tester.pump();
        expect(find.text('casa — family home'), findsOneWidget);
      },
    );

    test('9. meaningForItem, selectGreetingRule(buildingId: null), and isClosetInteractionProp guardrails', () {
      expect(
        TownA1Layer.meaningForItem(
          TownItem(
            id: 'item_house',
            lemma: 'casa',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            meaning: 'custom home',
          ),
        ),
        'custom home',
      );
      expect(TownA1Layer.meaningForItem(esPack.items['adv_here']!), 'here');
      expect(TownA1Layer.meaningForItem(esPack.items['item_water']!), 'water');
      expect(TownA1Layer.meaningForItem(esPack.items['item_house']!), 'house');
      expect(
        TownA1Layer.meaningForItem(esPack.items['item_living_room']!),
        'living room',
      );
      expect(
        TownA1Layer.meaningForItem(esPack.items['verb_wake_up']!),
        'to wake up',
      );
      expect(
        TownA1Layer.meaningForItem(esPack.items['phrase_good_morning']!),
        'good morning',
      );
      expect(
        TownA1Layer.meaningForItem(esPack.items['item_money_pr']!),
        'money',
      );
      expect(
        TownA1Layer.meaningForItem(esPack.items['item_month_january']!),
        'january',
      );
      expect(TownA1Layer.meaningForItem(esPack.items['item_month']!), 'month');

      // selectGreetingRule with buildingId: null skips building-specific rules.
      final miniPack = FakeTownPack(
        language: Language.spanish,
        layout: TownLayout(),
        items: const {},
        rooms: const {},
        npcs: {'mama': esPack.npcs['mama']!},
        dialogueRules: [
          TownDialogueRule(
            id: 'greet_other_building',
            criteria: const {
              'event': 'greet',
              'speaker': 'mama',
              'building': 'town_square',
            },
            template: 'Other building only',
          ),
          TownDialogueRule(
            id: 'greet_global',
            criteria: const {'event': 'greet', 'speaker': 'mama'},
            template: 'Global greet',
          ),
        ],
        signs: const {},
      );
      final selected = TownA1Layer.selectGreetingRule(
        pack: miniPack,
        npc: miniPack.npcs['mama']!,
        timeBlock: TownTimeBlock.morning,
        buildingId: null,
      );
      expect(selected?.id, 'greet_global');

      // isClosetInteractionProp uses exact allowlist + tags, not broad substrings.
      expect(
        TownRoomArt.isClosetInteractionProp(id: 'ta_fh_bathroom_mirror'),
        isTrue,
      );
      expect(
        TownRoomArt.isClosetInteractionProp(
          id: 'ta_fh_bedroom_clothes',
          itemId: 'item_clothes',
        ),
        isTrue,
      );
      expect(
        TownRoomArt.isClosetInteractionProp(
          id: 'ta_custom',
          item: TownItem(
            id: 'item_custom',
            lemma: 'espejo',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            tags: const {'mirror'},
          ),
        ),
        isTrue,
      );
      expect(
        TownRoomArt.isClosetInteractionProp(
          id: 'ta_pond_mirror_lake',
          itemId: 'item_mirror_lake',
        ),
        isFalse,
      );
    });

    testWidgets(
      '10. listening prompt with out-of-room target shows all options in subtitle bar and completes on pill tap',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final unmodifiedEsPack = TownShotContent.load('es').pack;
        final listeningPrompt = TownActivePrompt(
          kind: TownPromptKind.listening,
          speakerId: 'mama',
          text: '¿Dónde está el bebé?',
          clipId: 'ask_baby',
          dueWordId: 'item_baby',
          options: const [
            TownPromptOption(
              id: 'item_baby',
              label: 'bebé',
              itemId: 'item_baby',
            ),
            TownPromptOption(
              id: 'item_window',
              label: 'ventana',
              itemId: 'item_window',
            ),
            TownPromptOption(
              id: 'item_chair',
              label: 'silla',
              itemId: 'item_chair',
            ),
            TownPromptOption(
              id: 'item_water',
              label: 'agua',
              itemId: 'item_water',
            ),
          ],
        );

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_front',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
            activePrompt: listeningPrompt,
          ),
          onDispatch: (cmd, eng) {
            if (cmd is SubmitListeningPick && cmd.itemId == 'item_baby') {
              eng.emitSnapshot(copyTownSnapshot(eng.state, clearPrompt: true));
              return const TownListeningOutcomeEvent(
                targetWordId: 'item_baby',
                pickedItemId: 'item_baby',
                correct: true,
              );
            }
            return const TownNoOpEvent();
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: unmodifiedEsPack,
                    reduceMotion: true,
                  ),
                  spritePack: creators,
                  worldSprites: world,
                  lifeStage: TownSaveStore.lifeStageKid,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_baby')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_window')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_chair')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_water')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(TownRoomScreen.listeningOptionKey('item_baby')),
        );
        await tester.pump();

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          engine.commands,
          contains(const SubmitListeningPick('item_baby')),
        );
        expect(roomState.effectiveActivePrompt, isNull);
      },
    );

    testWidgets(
      '11. listening prompt with all options and target in-room keeps fallback pills empty and completes on world tap',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final unmodifiedEsPack = TownShotContent.load('es').pack;
        final listeningPrompt = TownActivePrompt(
          kind: TownPromptKind.listening,
          speakerId: 'mama',
          text: '¿Dónde está el agua?',
          clipId: 'ask_water',
          dueWordId: 'item_water',
          options: const [
            TownPromptOption(
              id: 'item_water',
              label: 'agua',
              itemId: 'item_water',
            ),
            TownPromptOption(
              id: 'item_juice',
              label: 'jugo',
              itemId: 'item_juice',
            ),
            TownPromptOption(
              id: 'item_chair',
              label: 'silla',
              itemId: 'item_chair',
            ),
          ],
        );

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_front',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
            activePrompt: listeningPrompt,
          ),
          onDispatch: (cmd, eng) {
            if (cmd is SubmitListeningPick && cmd.itemId == 'item_water') {
              eng.emitSnapshot(copyTownSnapshot(eng.state, clearPrompt: true));
              return const TownListeningOutcomeEvent(
                targetWordId: 'item_water',
                pickedItemId: 'item_water',
                correct: true,
              );
            }
            return const TownNoOpEvent();
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                body: TownRoomScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: unmodifiedEsPack,
                    reduceMotion: true,
                  ),
                  spritePack: creators,
                  worldSprites: world,
                  lifeStage: TownSaveStore.lifeStageKid,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_water')),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_juice')),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('item_chair')),
          findsNothing,
        );

        // Listening prompts no longer zoom out by themselves: view the whole room.
        tester
            .state<TownRoomScreenState>(find.byType(TownRoomScreen))
            .setCameraZoom(1, pin: true);
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          engine.commands,
          contains(const SubmitListeningPick('item_water')),
        );
        expect(roomState.effectiveActivePrompt, isNull);
      },
    );

    test('12. scheduledNpcsForRoom uses homeBuildingId fallback only when pack has no room placement', () {
      final room = esPack.rooms['family_house_bedroom']!;
      final snapshot = TownSnapshot(
        currentBuildingId: 'family_house',
        currentRoomId: 'family_house_bedroom',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 20,
        appearance: CreatorCatalog.defaultKidAppearance,
        unlockedBuildingIds: const {'family_house'},
      );
      final unplacedNpc = TownNpc(
        id: 'guest_unplaced',
        name: 'Tía',
        role: 'family',
        level: CefrLevel.a1,
        homeBuildingId: 'family_house',
        appearance: CreatorCatalog.defaultAdultAppearance,
      );

      final roomPlacedPack = FakeTownPack(
        language: Language.spanish,
        layout: esPack.layout,
        items: esPack.items,
        rooms: esPack.rooms,
        npcs: {'mama': esPack.npcs['mama']!, 'guest_unplaced': unplacedNpc},
      );
      expect(
        TownA1Layer.scheduledNpcsForRoom(
          pack: roomPlacedPack,
          snapshot: snapshot,
          layout: room,
          effectiveLifeStage: TownLifeStage.a1Kid,
        ),
        isEmpty,
      );

      final legacyPack = FakeTownPack(
        language: Language.spanish,
        layout: esPack.layout,
        items: esPack.items,
        rooms: esPack.rooms,
        npcs: {'guest_unplaced': unplacedNpc},
      );
      expect(
        TownA1Layer.scheduledNpcsForRoom(
          pack: legacyPack,
          snapshot: snapshot,
          layout: room,
          effectiveLifeStage: TownLifeStage.a1Kid,
        ).map((n) => n.id).toList(),
        ['guest_unplaced'],
      );
    });
  });

  group('Real 390x844 phone-width TownRoomScreen screenshots', () {
    Future<void> capturePhoneShot(
      WidgetTester tester, {
      required String filename,
      required String roomId,
      required TownTimeBlock block,
      bool tapMamaForSubtitle = false,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final room = esPack.rooms[roomId]!;
      final boundaryKey = UniqueKey();
      final engine = FakeTownEngine(
        initialState: TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: block,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 20,
          appearance: CreatorCatalog.defaultKidAppearance,
          unlockedBuildingIds: {'family_house', 'grocery_store', 'town_square'},
        ),
        onDispatch: (_, _) => const TownNoOpEvent(),
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 64, bottom: 96),
              ),
              child: Scaffold(
                backgroundColor: NocheColors.ground,
                body: TownRoomScreen(
                  services: makeRoomServices(
                    engine: engine,
                    pack: esPack,
                    reduceMotion: true,
                  ),
                  spritePack: creators,
                  worldSprites: world,
                  lifeStage: TownSaveStore.lifeStageKid,
                  onOpenMap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      if (tapMamaForSubtitle) {
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
      }

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundaryKey),
      );
      final bytes = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 2.0);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        return data!.buffer.asUint8List();
      });

      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(1000));
      expect(bytes.sublist(0, 4), [137, 80, 78, 71]);

      final shotsDir =
          Platform.environment['TOWN_PHONE_SHOTS_DIR'] ??
          Platform.environment['TOWN_REVIEW_DIR'];
      if (shotsDir != null && shotsDir.isNotEmpty) {
        Directory(shotsDir).createSync(recursive: true);
        File('$shotsDir/$filename').writeAsBytesSync(bytes);
      }
    }

    testWidgets('renders phone_day1_family_house_front.png', (tester) async {
      await capturePhoneShot(
        tester,
        filename: 'phone_day1_family_house_front.png',
        roomId: 'family_house_front',
        block: TownTimeBlock.morning,
      );
    });

    testWidgets('renders phone_day1_family_house_front_subtitle.png', (
      tester,
    ) async {
      await capturePhoneShot(
        tester,
        filename: 'phone_day1_family_house_front_subtitle.png',
        roomId: 'family_house_front',
        block: TownTimeBlock.morning,
        tapMamaForSubtitle: true,
      );
    });

    testWidgets('renders phone_day1_family_house_patio.png', (tester) async {
      await capturePhoneShot(
        tester,
        filename: 'phone_day1_family_house_patio.png',
        roomId: 'family_house_patio',
        block: TownTimeBlock.morning,
      );
    });

    testWidgets('renders phone_day1_colmado_interior.png', (tester) async {
      await capturePhoneShot(
        tester,
        filename: 'phone_day1_colmado_interior.png',
        roomId: 'colmado_interior',
        block: TownTimeBlock.midday,
      );
    });
  });

  group('Home items drawer HUD visibility & animated NPC overlay sync', () {
    testWidgets(
      'itemsDrawerToggleKey is hidden at home when ownedHomeItems is empty and appears once an item is owned',
      (tester) async {
        final room = esPack.rooms['family_house_front']!;
        final initial = TownSnapshot(
          currentBuildingId: room.buildingId,
          currentRoomId: room.id,
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          learnerLevel: CefrLevel.a1,
          money: 20,
          appearance: CreatorCatalog.defaultKidAppearance,
          unlockedBuildingIds: const {'family_house', 'town_square'},
        );
        final engine = FakeTownEngine(
          initialState: initial,
          onDispatch: (_, _) => const TownNoOpEvent(),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownRoomScreen.itemsDrawerToggleKey), findsNothing);

        engine.emitSnapshot(
          copyTownSnapshot(initial, ownedHomeItems: const ['radio']),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownRoomScreen.itemsDrawerToggleKey), findsOneWidget);
        await tester.tap(find.byKey(TownRoomScreen.itemsDrawerToggleKey));
        await tester.pump();
        expect(
          find.byKey(TownRoomScreen.placeItemKey('radio')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'with reduceMotion: false, animated walking updates NPC overlay Rect to match _npcHitRects',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final room = esPack.rooms['family_house_living']!;
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: room.buildingId,
            currentRoomId: room.id,
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
          ),
          onDispatch: (_, _) => const TownNoOpEvent(),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final stageFinder = find.byKey(TownRoomScreen.stagePixelViewKey);
        final mamaFinder = find.byKey(TownRoomScreen.npcKey('mama'));
        final initialHitRect = state.npcHitRects['mama']!;
        final initialOverlayRect = tester.getRect(mamaFinder);

        // Tap empty floor in picture coordinates to trigger animated walking.
        final topLeft = tester.getTopLeft(stageFinder);
        final size = tester.getSize(stageFinder);
        final cam = state.currentCamera;
        const targetPicX = 170.0;
        const targetPicY = 270.0;
        await tester.tapAt(
          topLeft +
              Offset(
                (targetPicX - cam[0]) * size.width / cam[2],
                (targetPicY - cam[1]) * size.height / cam[3],
              ),
        );
        await tester.pump();

        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }

        final movedHitRect = state.npcHitRects['mama']!;
        final movedCam = state.currentCamera;
        final movedOverlayRect = tester.getRect(mamaFinder);
        final movedTopLeft = tester.getTopLeft(stageFinder);
        final movedSize = tester.getSize(stageFinder);
        final expectedOverlayRect = Rect.fromLTWH(
          movedTopLeft.dx +
              (movedHitRect.x - movedCam[0]) * movedSize.width / movedCam[2],
          movedTopLeft.dy +
              (movedHitRect.y - movedCam[1]) * movedSize.height / movedCam[3],
          movedHitRect.w * movedSize.width / movedCam[2],
          movedHitRect.h * movedSize.height / movedCam[3],
        );

        expect(movedHitRect.x, isNot(closeTo(initialHitRect.x, 0.5)));
        expect(
          movedOverlayRect.left,
          isNot(closeTo(initialOverlayRect.left, 0.5)),
        );
        expect(movedOverlayRect.left, closeTo(expectedOverlayRect.left, 0.5));
        expect(movedOverlayRect.top, closeTo(expectedOverlayRect.top, 0.5));
        expect(movedOverlayRect.width, closeTo(expectedOverlayRect.width, 0.5));
        expect(
          movedOverlayRect.height,
          closeTo(expectedOverlayRect.height, 0.5),
        );
      },
    );
  });
}
