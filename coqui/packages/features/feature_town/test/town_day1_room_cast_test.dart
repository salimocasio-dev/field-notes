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
import 'package:feature_town/src/town_a1_layer.dart';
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
            final npcs = TownA1Layer.npcsForRoom(
              pack: esPack,
              snapshot: snapshot,
              layout: bundle.layout,
              isA1KidMode: profile.kidMode,
              lifeStage: profile.stage,
              worldFlags: profile.flags,
            );
            final ids = [for (final n in npcs) n.id];
            final label = '$roomId ${block.name} ${profile.name}';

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

        final pack = _loadFullEsPack(
          itemMeanings: const {'item_house': 'house', 'item_water': 'water'},
        );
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
              data: const MediaQueryData(size: Size(390, 844)),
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

        // Tap Mamá -> plays real Spanish clip & shows compact subtitle bar.
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        expect(clips.played, isNotEmpty);
        expect(
          find.byKey(TownRoomScreen.companionWarmBannerKey),
          findsOneWidget,
        );

        // Tap a known Spanish word in a dialogue subtitle -> concise English
        // gloss on demand, plays item's clipId, and tapping again clears it.
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsNothing);
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_house');
        await tester.pump();
        final casaFinder = find.text('casa');
        expect(casaFinder, findsOneWidget);
        await tester.tap(casaFinder);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsOneWidget);
        expect(find.text('casa — house'), findsOneWidget);
        final clipId = pack.items['item_house']?.forms['clipId'];
        if (clipId != null && clipId.isNotEmpty) {
          expect(clips.played, contains(clipId));
        }
        await tester.tap(casaFinder);
        await tester.pump();
        expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsNothing);

        // Porch chair does NOT trigger SleepAtHome (#792 preserved).
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(
          engine.commands,
          contains(const TapObject('ta_fh_front_chair', itemId: 'item_chair')),
        );

        // Quiet mode at A1 dispatches SetQuietMode and never shows TownQuietReplyBubbles.
        await tester.tap(find.byKey(TownRoomScreen.quietToggleKey));
        await tester.pump();
        expect(engine.commands, contains(const SetQuietMode(true)));
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsNothing);

        // Tapping exit_to_town_map invokes onOpenMap.
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final exitDoor = state.currentVisualBundle!.layout.doorways.firstWhere(
          (d) => d.id == 'exit_to_town_map',
        );
        await tapScenePixel(
          tester,
          exitDoor.x + exitDoor.w / 2,
          exitDoor.y + exitDoor.h / 2,
        );
        expect(mapOpened, 1);

        // Tapping door_to_living navigates to family_house_living.
        final livingDoor = state.currentVisualBundle!.layout.doorways
            .firstWhere((d) => d.id == 'door_to_living');
        await tapScenePixel(
          tester,
          livingDoor.x + livingDoor.w / 2,
          livingDoor.y + livingDoor.h / 2,
        );
        expect(engine.state.currentRoomId, 'family_house_living');
      },
    );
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
              data: const MediaQueryData(size: Size(390, 844)),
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

      final shotsDir = Platform.environment['TOWN_PHONE_SHOTS_DIR'];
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
}
