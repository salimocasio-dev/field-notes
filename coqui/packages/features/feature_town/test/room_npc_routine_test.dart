import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

TownPoint? _spot(String id) => familyHouseFront3dSpec.safeSpots[id];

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

FakeTownPack _loadPorchEsPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: [
      for (final r in rawRules)
        if (!const {'house_v3', 'house_v4'}.contains(
          ((r as Map<String, dynamic>)['criteria']
              as Map<String, dynamic>?)?['quest'],
        ))
          TownDialogueRule.fromJson(r),
    ],
    signs: {
      for (final e in rawSigns.entries)
        if (e.value is String) e.key: e.value as String,
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownRoomVisualBundle bundle;
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late FakeTownPack porchPack;

  setUpAll(() async {
    await _loadNocheFonts();
    final content = TownShotContent.load('es');
    final room = content.rooms['family_house_front']!;
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    porchPack = _loadPorchEsPack();
    bundle = TownRoomVisualBundle.build(
      layout: room,
      pack: content.castPack(room, const ['mama']),
      isHomeBuilding: true,
      worldSprites: world,
    );
  });

  RoomNpcRoutine placedAt(String spotId) {
    final npc = RoomNpcRoutine();
    expect(
      npc.syncToSpot(bundle, spotId, _spot, snap: false, reduceMotion: false),
      isTrue,
    );
    return npc;
  }

  group('scripted spots', () {
    test('her first placement is direct and remembers the spot', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      expect(npc.position, isNotNull);
      expect(npc.target, isNull);
      expect(npc.lastSpotId, PorchRoomScript.mamaRailSpotId);
    });

    test('a re-sync of the same spot does not move her', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      final before = npc.position;
      // she has been nudged off the spot, but the spot is still the same one
      npc.x = npc.x! + 40;
      final nudged = npc.position;
      for (var i = 0; i < 3; i++) {
        npc.syncToSpot(
          bundle,
          PorchRoomScript.mamaRailSpotId,
          _spot,
          snap: false,
          reduceMotion: false,
        );
      }
      expect(npc.target, isNull);
      expect(npc.position, nudged);
      expect(npc.position, isNot(before));
    });

    test('a new spot id starts a calm walk, and she arrives', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      final from = npc.position!;
      expect(
        npc.syncToSpot(
          bundle,
          PorchRoomScript.mamaFlowersSpotId,
          _spot,
          snap: false,
          reduceMotion: false,
        ),
        isTrue,
      );
      expect(npc.target, isNotNull);
      expect(npc.position, from);
      expect(npc.lastSpotId, PorchRoomScript.mamaFlowersSpotId);
      var ticks = 0;
      while (npc.target != null && ticks < 600) {
        npc.step(bundle);
        ticks++;
      }
      expect(npc.target, isNull);
      expect(npc.position, isNot(from));
    });

    test('a walk in progress is redirected by the next new spot', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      npc.syncToSpot(
        bundle,
        PorchRoomScript.mamaFlowersSpotId,
        _spot,
        snap: false,
        reduceMotion: false,
      );
      final first = npc.target;
      npc.syncToSpot(
        bundle,
        PorchRoomScript.mamaWindowChatSpotId,
        _spot,
        snap: false,
        reduceMotion: false,
      );
      expect(npc.target, isNot(first));
    });

    test('snap and reduce motion put her there at once', () {
      for (final mode in ['snap', 'reduce']) {
        final npc = placedAt(PorchRoomScript.mamaRailSpotId);
        npc.syncToSpot(
          bundle,
          PorchRoomScript.mamaFlowersSpotId,
          _spot,
          snap: mode == 'snap',
          reduceMotion: mode == 'reduce',
        );
        expect(npc.target, isNull, reason: mode);
        final raw = _spot(PorchRoomScript.mamaFlowersSpotId)!;
        final want = bundle.runtime.clampToWalkable(raw.x, raw.y);
        expect(npc.position, (x: want.x, y: want.y), reason: mode);
      }
    });

    test('no spot, or one nobody can resolve, leaves her alone', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      final at = npc.position;
      expect(
        npc.syncToSpot(bundle, null, _spot, snap: false, reduceMotion: false),
        isFalse,
      );
      expect(
        npc.syncToSpot(
          bundle,
          'nowhere',
          _spot,
          snap: false,
          reduceMotion: false,
        ),
        isFalse,
      );
      expect(npc.position, at);
      expect(npc.target, isNull);
      expect(npc.lastSpotId, PorchRoomScript.mamaRailSpotId);
    });
  });

  group('following the kid', () {
    final dest = (x: 150.0, y: 300.0);

    test('with a script the kid never sets a trailing target', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      npc.followKid(
        bundle,
        dest,
        CreatorDirection.front,
        hasScript: true,
        guided: false,
        reduceMotion: false,
      );
      expect(npc.target, isNull);
      npc.followKid(
        bundle,
        dest,
        CreatorDirection.front,
        hasScript: true,
        guided: false,
        reduceMotion: true,
      );
      expect(npc.target, isNull);
    });

    test('without a script the kid sets the trailing target as before', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      npc.followKid(
        bundle,
        dest,
        CreatorDirection.front,
        hasScript: false,
        guided: false,
        reduceMotion: false,
      );
      expect(npc.target, isNotNull);
      final reduced = placedAt(PorchRoomScript.mamaRailSpotId);
      reduced.followKid(
        bundle,
        dest,
        CreatorDirection.front,
        hasScript: false,
        guided: false,
        reduceMotion: true,
      );
      expect(reduced.target, isNull);
      expect(reduced.position, isNot(npc.position));
    });

    test('a guided target stops the trailing', () {
      final npc = placedAt(PorchRoomScript.mamaRailSpotId);
      npc.followKid(
        bundle,
        dest,
        CreatorDirection.front,
        hasScript: false,
        guided: true,
        reduceMotion: false,
      );
      expect(npc.target, isNull);
    });
  });

  group('on the porch screen', () {
    Future<TownRoomScreenState> pumpPorch(
      WidgetTester tester, {
      required FakeClipPlayer clips,
      required bool reduceMotion,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
                  pack: porchPack,
                  clips: clips,
                  reduceMotion: reduceMotion,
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
      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      expect(state.roomHost, isNotNull);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      state.setCameraZoom(1, pin: true);
      await tester.pump();
      return state;
    }

    testWidgets('the kid walking about does not make Mamá follow', (
      tester,
    ) async {
      final state = await pumpPorch(
        tester,
        clips: FakeClipPlayer(),
        reduceMotion: false,
      );
      final mamaAt = state.companionPosition;
      expect(mamaAt, isNotNull);

      final b = state.currentVisualBundle!;
      // a bare floor pixel: no prop, doorway or person there
      ({double x, double y})? p;
      for (final spot in familyHouseFront3dSpec.safeSpots.values) {
        final c = b.projectFloorPoint(spot.x, spot.y);
        final inBox = state.npcHitRects.values.any(
          (r) => c.x >= r.x && c.x < r.x + r.w && c.y >= r.y && c.y < r.y + r.h,
        );
        if (!inBox && b.hitTest3d(c.x, c.y) == null) {
          p = c;
          break;
        }
      }
      expect(p, isNotNull);
      await tapScenePixel(tester, p!.x, p.y);
      expect(state.isWalking, isTrue);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        expect(state.companionTarget, isNull);
      }
      expect(state.companionPosition, mamaAt);
    });

    testWidgets('taking the bottle waits for the kid, with a soft ack', (
      tester,
    ) async {
      final clips = FakeClipPlayer();
      final state = await pumpPorch(tester, clips: clips, reduceMotion: false);
      final host = state.roomHost!;
      expect(host.heldId, isNull);
      bool isAck(FakeTone t) => t.hz == 392.0 || t.hz == 523.25;
      final acksBefore = clips.tones.where(isAck).length;

      await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');
      expect(state.isWalking, isTrue);
      expect(host.heldId, isNull);
      expect(clips.tones.where(isAck).length, acksBefore + 1);

      for (var i = 0; i < 80 && state.isWalking; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pump(const Duration(milliseconds: 80));
      expect(state.isWalking, isFalse);
      // The table holds several things, so the tray opens on arrival.
      await tester.tap(
        find.byKey(TownSurfaceTray.tileKey(PorchRoomScript.waterBottleId)),
      );
      await tester.pump();
      expect(host.heldId, PorchRoomScript.waterBottleId);
      expect(clips.tones.where(isAck).length, acksBefore + 1);
    });

    testWidgets('with reduce motion the bottle is taken at once, silent', (
      tester,
    ) async {
      final clips = FakeClipPlayer();
      final state = await pumpPorch(tester, clips: clips, reduceMotion: true);
      final host = state.roomHost!;
      await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');
      await tester.pump();
      await tester.tap(
        find.byKey(TownSurfaceTray.tileKey(PorchRoomScript.waterBottleId)),
      );
      await tester.pump();
      expect(host.heldId, PorchRoomScript.waterBottleId);
      expect(clips.tones.where((t) => t.hz == 392.0), isEmpty);
    });
  });
}
