import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_audio_preload.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';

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

FakeTownPack _loadFullEsPack() {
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

TownSnapshot _snapshotFor({
  required TownRoomLayout room,
  TownTimeBlock timeBlock = TownTimeBlock.morning,
  CefrLevel learnerLevel = CefrLevel.a1,
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
  TownActivePrompt? activePrompt,
  int money = 20,
}) => TownSnapshot(
  currentBuildingId: room.buildingId,
  currentRoomId: room.id,
  timeBlock: timeBlock,
  townDay: 1,
  learnerLevel: learnerLevel,
  areaNeeds: areaNeeds,
  activePrompt: activePrompt,
  money: money,
  appearance: learnerLevel == CefrLevel.a1
      ? CreatorCatalog.defaultKidAppearance
      : CreatorCatalog.defaultAdultAppearance,
  unlockedBuildingIds: const {'family_house', 'grocery_store', 'town_square'},
);

final class _RecordingClipPlayer extends FakeClipPlayer {
  final List<List<String>> calls = <List<String>>[];

  @override
  Future<List<String>> preload(Iterable<String> clipIds) {
    final ids = clipIds.toList();
    calls.add(ids);
    return super.preload(ids);
  }
}

final class _PendingPreloadClipPlayer extends FakeClipPlayer {
  final List<List<String>> calls = <List<String>>[];
  final Completer<List<String>> completer = Completer<List<String>>();

  @override
  Future<List<String>> preload(Iterable<String> clipIds) {
    final ids = clipIds.toList();
    calls.add(ids);
    preloaded.addAll(ids);
    return completer.future;
  }
}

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

  const expectedFrontClips = <String>[
    'tap_house',
    'a1_tap_door',
    'a1_tap_window',
    'a1_tap_chair',
    'tap_drinking_glass',
    'a1_tap_water',
    'a1_tap_juice',
    'a1_g_mama_fh_morning',
    'a1_speech_accepted',
    'a1_wrong_item',
    'a1_speech_missed',
    'a1_asr_mama',
    'a1_mama_intro_door',
    'a1_mama_where_window',
    'a1_sc_1_1_01',
  ];

  const excludedFrontClips = <String>[
    'a1_g_grocery_clerk_morning',
    'a1_asr_grocery_clerk',
    'w_bun',
    'a1_asr_diner_cook',
    'a1_asr_diner_server',
    'g_abuelo_morning',
    'a1_g_abuelo_morning',
    'a1_sc_6_1_01',
    'a1_g_abuela_morning',
    'a1_sc_1_1_02',
    'a1_sc_3_1_01',
    'a1_mama_intro_mom',
    'a1_mama_where_family',
    'tap_kitchen',
    'a1_tap_fridge',
    'a1_g_mama_fh_evening',
    'a1_g_mama_grocery_store',
  ];

  group('Real Spanish pack room scoping', () {
    test('selectRoomClipIds scopes family_house_front morning A1 kid mode', () {
      final room = esPack.rooms['family_house_front']!;
      final snapshot = _snapshotFor(
        room: room,
        timeBlock: TownTimeBlock.morning,
      );
      final presentNpcs = TownA1Layer.npcsForRoom(
        pack: esPack,
        snapshot: snapshot,
        layout: room,
        isA1KidMode: true,
        lifeStage: TownLifeStage.a1Kid,
      );
      final companion = TownA1Layer.activeCompanionForRoom(
        pack: esPack,
        snapshot: snapshot,
        layout: room,
        isA1KidMode: true,
        lifeStage: TownLifeStage.a1Kid,
      );

      final selected = TownRoomAudioPreload.selectRoomClipIds(
        pack: esPack,
        layout: room,
        snapshot: snapshot,
        presentNpcs: presentNpcs,
        activeCompanion: companion,
      );

      expect(
        selected.length,
        lessThanOrEqualTo(TownRoomAudioPreload.defaultMaxClips),
      );
      expect(selected.toSet().length, selected.length);
      for (final clip in expectedFrontClips) {
        expect(selected, contains(clip), reason: 'Expected $clip');
      }
      for (final clip in excludedFrontClips) {
        expect(selected, isNot(contains(clip)), reason: 'Excluded $clip');
      }
    });

    testWidgets(
      'TownRoomScreen preloads scoped clips for family_house_front morning',
      (tester) async {
        setPhoneViewport(tester);
        final room = esPack.rooms['family_house_front']!;
        final initial = _snapshotFor(
          room: room,
          timeBlock: TownTimeBlock.morning,
        );
        final engine = FakeTownEngine(
          initialState: initial,
          onDispatch: (_, _) => const TownNoOpEvent(),
        );
        final clips = _RecordingClipPlayer();

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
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

        expect(clips.calls, hasLength(1));
        final preloaded = clips.calls.single;
        expect(
          preloaded.length,
          lessThanOrEqualTo(TownRoomAudioPreload.defaultMaxClips),
        );
        for (final clip in expectedFrontClips) {
          expect(preloaded, contains(clip), reason: 'Expected $clip');
        }
        for (final clip in excludedFrontClips) {
          expect(preloaded, isNot(contains(clip)), reason: 'Excluded $clip');
        }
      },
    );
  });

  group('Bounded cap & prioritization', () {
    test(
      'caps at defaultMaxClips while preserving props, greet, and feedback',
      () {
        final base = FakeTownPack();
        final items = Map<String, TownItem>.of(base.items);
        final touchAreas = <TownTouchArea>[];
        final propClips = <String>[];
        for (var i = 0; i < 10; i++) {
          final itemId = 'prop_item_$i';
          final clipId = 'prop_clip_$i';
          propClips.add(clipId);
          items[itemId] = TownItem(
            id: itemId,
            lemma: 'item$i',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            forms: {'clipId': clipId},
          );
          touchAreas.add(
            TownTouchArea(
              id: 'ta_$i',
              itemId: itemId,
              x: 10.0 * i,
              y: 100,
              w: 20,
              h: 20,
            ),
          );
        }

        final room = TownRoomLayout(
          id: 'test_room',
          buildingId: 'test_building',
          level: CefrLevel.a1,
          sizeW: 216,
          sizeH: 384,
          spots: const {'spawn': (x: 108, y: 300)},
          touchAreas: touchAreas,
        );
        final npc = TownNpc(
          id: 'guide_npc',
          name: 'Guide',
          role: 'guide',
          level: CefrLevel.a1,
          appearance: CreatorCatalog.defaultAdultAppearance,
          homeBuildingId: 'test_building',
          homeRoomId: 'test_room',
        );

        final rules = <TownDialogueRule>[
          for (var i = 0; i < 310; i++)
            TownDialogueRule(
              id: 'extra_rule_$i',
              criteria: const {
                'event': 'intro',
                'speaker': 'guide_npc',
                'level': 'a1',
              },
              template: 'Line $i',
              clipId: 'extra_clip_$i',
            ),
          TownDialogueRule(
            id: 'greet_rule',
            criteria: const {
              'event': 'greet',
              'speaker': 'guide_npc',
              'building': 'test_building',
              'timeBlock': 'morning',
              'level': 'a1',
            },
            template: 'Hello',
            clipId: 'greet_clip',
          ),
          TownDialogueRule(
            id: 'feedback_ok',
            criteria: const {
              'event': 'speech_accepted',
              'speaker': 'guide_npc',
              'level': 'a1',
            },
            template: 'Good',
            clipId: 'feedback_ok_clip',
          ),
          TownDialogueRule(
            id: 'feedback_wrong',
            criteria: const {
              'event': 'wrong_item',
              'speaker': 'guide_npc',
              'level': 'a1',
            },
            template: 'Try again',
            clipId: 'feedback_wrong_clip',
          ),
        ];

        final pack = FakeTownPack(
          layout: base.layout,
          items: items,
          rooms: {'test_room': room},
          npcs: {'guide_npc': npc},
          dialogueRules: rules,
        );
        final snapshot = _snapshotFor(
          room: room,
          timeBlock: TownTimeBlock.morning,
        );

        final selected = TownRoomAudioPreload.selectRoomClipIds(
          pack: pack,
          layout: room,
          snapshot: snapshot,
          presentNpcs: [npc],
          activeCompanion: npc,
        );

        expect(selected.length, TownRoomAudioPreload.defaultMaxClips);
        for (final propClip in propClips) {
          expect(selected, contains(propClip));
        }
        expect(selected, contains('greet_clip'));
        expect(selected, contains('feedback_ok_clip'));
        expect(selected, contains('feedback_wrong_clip'));

        final capped12 = TownRoomAudioPreload.selectRoomClipIds(
          pack: pack,
          layout: room,
          snapshot: snapshot,
          presentNpcs: [npc],
          activeCompanion: npc,
          maxClips: 12,
        );
        expect(capped12.length, 12);
        expect(capped12.take(10), propClips);
        expect(capped12[10], 'greet_clip');
        expect(capped12[11], 'feedback_ok_clip');

        expect(
          TownRoomAudioPreload.selectRoomClipIds(
            pack: pack,
            layout: room,
            snapshot: snapshot,
            presentNpcs: [npc],
            activeCompanion: npc,
            maxClips: 0,
          ),
          isEmpty,
        );
      },
    );
  });

  group('Filtering rules', () {
    test('scopes by timeBlock, role, unrecordedClipIds, CEFR level, and empty room', () {
      final base = FakeTownPack();
      final room = TownRoomLayout(
        id: 'cafe_room',
        buildingId: 'cafe',
        level: CefrLevel.a1,
        sizeW: 216,
        sizeH: 384,
        spots: const {'spawn': (x: 108, y: 300)},
        touchAreas: const [
          TownTouchArea(
            id: 'ta_cup',
            itemId: 'item_cup',
            x: 40,
            y: 120,
            w: 24,
            h: 24,
          ),
          TownTouchArea(
            id: 'ta_unrecorded_prop',
            itemId: 'item_broken',
            x: 80,
            y: 120,
            w: 24,
            h: 24,
          ),
        ],
      );
      final items = Map<String, TownItem>.of(base.items)
        ..['item_cup'] = TownItem(
          id: 'item_cup',
          lemma: 'cup',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          forms: const {'clipId': 'clip_cup'},
        )
        ..['item_broken'] = TownItem(
          id: 'item_broken',
          lemma: 'broken',
          kind: ItemKind.word,
          level: CefrLevel.a1,
          forms: const {'clipId': 'clip_unrecorded_prop'},
        );
      final barista = TownNpc(
        id: 'barista_1',
        name: 'Barista',
        role: 'barista',
        level: CefrLevel.a1,
        appearance: CreatorCatalog.defaultAdultAppearance,
        homeBuildingId: 'cafe',
        homeRoomId: 'cafe_room',
      );

      final pack = FakeTownPack(
        layout: base.layout,
        items: items,
        rooms: {'cafe_room': room},
        npcs: {'barista_1': barista},
        dialogueRules: [
          TownDialogueRule(
            id: 'morning_greet',
            criteria: const {
              'event': 'greet',
              'speaker': 'barista_1',
              'timeBlock': 'morning',
              'level': 'a1',
            },
            template: 'Morning',
            clipId: 'clip_morning',
          ),
          TownDialogueRule(
            id: 'evening_greet',
            criteria: const {
              'event': 'greet',
              'speaker': 'barista_1',
              'timeBlock': 'evening',
              'level': 'a1',
            },
            template: 'Evening',
            clipId: 'clip_evening',
          ),
          TownDialogueRule(
            id: 'role_rule',
            criteria: const {
              'event': 'intro',
              'role': 'barista',
              'level': 'a1',
            },
            template: 'Role intro',
            clipId: 'clip_role_barista',
          ),
          TownDialogueRule(
            id: 'other_role_rule',
            criteria: const {'event': 'intro', 'role': 'chef', 'level': 'a1'},
            template: 'Chef intro',
            clipId: 'clip_role_chef',
          ),
          TownDialogueRule(
            id: 'unrecorded_dialogue',
            criteria: const {
              'event': 'speech_accepted',
              'speaker': 'barista_1',
              'level': 'a1',
            },
            template: 'Unrecorded',
            clipId: 'clip_unrecorded_line',
          ),
          TownDialogueRule(
            id: 'b2_rule',
            criteria: const {
              'event': 'prompt',
              'speaker': 'barista_1',
              'level': 'b2',
            },
            template: 'B2 prompt',
            clipId: 'clip_b2_only',
          ),
          TownDialogueRule(
            id: 'npc_generic_feedback',
            criteria: const {'event': 'wrong_item', 'level': 'a1'},
            template: 'Wrong',
            clipId: 'clip_generic_wrong',
          ),
        ],
      );

      final morningSelected = TownRoomAudioPreload.selectRoomClipIds(
        pack: pack,
        layout: room,
        snapshot: _snapshotFor(room: room, timeBlock: TownTimeBlock.morning),
        presentNpcs: [barista],
        unrecordedClipIds: const {
          'clip_unrecorded_prop',
          'clip_unrecorded_line',
        },
      );
      expect(morningSelected, contains('clip_cup'));
      expect(morningSelected, contains('clip_morning'));
      expect(morningSelected, contains('clip_role_barista'));
      expect(morningSelected, contains('clip_generic_wrong'));
      expect(morningSelected, isNot(contains('clip_evening')));
      expect(morningSelected, isNot(contains('clip_role_chef')));
      expect(morningSelected, isNot(contains('clip_unrecorded_prop')));
      expect(morningSelected, isNot(contains('clip_unrecorded_line')));
      expect(morningSelected, isNot(contains('clip_b2_only')));

      final eveningSelected = TownRoomAudioPreload.selectRoomClipIds(
        pack: pack,
        layout: room,
        snapshot: _snapshotFor(room: room, timeBlock: TownTimeBlock.evening),
        presentNpcs: [barista],
      );
      expect(eveningSelected, contains('clip_evening'));
      expect(eveningSelected, isNot(contains('clip_morning')));

      // Quiet/empty room: no present NPCs -> room props preloaded, NPC clips excluded.
      final quietRoomSelected = TownRoomAudioPreload.selectRoomClipIds(
        pack: pack,
        layout: room,
        snapshot: _snapshotFor(room: room, timeBlock: TownTimeBlock.morning),
        presentNpcs: const [],
      );
      expect(quietRoomSelected, ['clip_cup', 'clip_unrecorded_prop']);
    });
  });

  group('TownRoomScreen widget preload lifecycle', () {
    testWidgets(
      'TownRoomScreen renders immediately while clips.preload is still pending',
      (tester) async {
        setPhoneViewport(tester);
        final room = esPack.rooms['family_house_front']!;
        final engine = FakeTownEngine(
          initialState: _snapshotFor(
            room: room,
            timeBlock: TownTimeBlock.morning,
          ),
          onDispatch: (_, _) => const TownNoOpEvent(),
        );
        final clips = _PendingPreloadClipPlayer();

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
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

        expect(find.byKey(TownRoomScreen.stagePixelViewKey), findsOneWidget);
        expect(clips.calls, hasLength(1));
        expect(clips.completer.isCompleted, isFalse);

        clips.completer.complete(const []);
        await tester.pump();
      },
    );

    testWidgets(
      'room switch and timeBlock change trigger scoped preloads and skip redundant identical preload',
      (tester) async {
        setPhoneViewport(tester);
        final frontRoom = esPack.rooms['family_house_front']!;
        final colmadoRoom = esPack.rooms['colmado_interior']!;
        final initial = _snapshotFor(
          room: frontRoom,
          timeBlock: TownTimeBlock.morning,
        );
        final engine = FakeTownEngine(
          initialState: initial,
          onDispatch: (_, _) => const TownNoOpEvent(),
        );
        final clips = _RecordingClipPlayer();

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                clips: clips,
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
        expect(clips.calls, hasLength(1));

        // Emitting a snapshot with unchanged room/timeBlock/level/NPCs should not re-preload.
        engine.emitSnapshot(copyTownSnapshot(initial, money: 25));
        await tester.pump();
        expect(clips.calls, hasLength(1));

        // Changing timeBlock triggers a new scoped preload for evening.
        engine.emitSnapshot(
          _snapshotFor(room: frontRoom, timeBlock: TownTimeBlock.evening),
        );
        await tester.pump();
        expect(clips.calls, hasLength(2));
        expect(clips.calls[1], contains('a1_g_mama_fh_evening'));
        expect(clips.calls[1], isNot(contains('a1_g_mama_fh_morning')));

        // Switching to colmado_interior triggers a new scoped preload.
        engine.emitSnapshot(
          _snapshotFor(room: colmadoRoom, timeBlock: TownTimeBlock.morning),
        );
        await tester.pump();
        await tester.pump();

        expect(clips.calls, hasLength(3));
        final colmadoClips = clips.calls[2];
        expect(colmadoClips, contains('a1_tap_bread'));
        expect(colmadoClips, contains('a1_tap_milk'));
        expect(colmadoClips, contains('a1_g_grocery_clerk_morning'));
        expect(colmadoClips, contains('a1_asr_grocery_clerk'));
        expect(colmadoClips, isNot(contains('tap_house')));
        expect(colmadoClips, isNot(contains('a1_tap_door')));
        expect(colmadoClips, isNot(contains('a1_g_mama_fh_morning')));
      },
    );
  });
}
