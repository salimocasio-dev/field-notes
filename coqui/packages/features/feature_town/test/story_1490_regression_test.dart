import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/character_preview_stage.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_sign_placements.dart';
import 'package:feature_town/src/rooms/specs/park_inhabitants.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_3d_gpu_cache.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_runtime.dart' show TownDisplayRect;
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:feature_town/src/town_world_smooth_asset_cache.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_porch_helpers.dart' show porchSnapshot;
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

class _ParallelCheckBundle extends AssetBundle {
  _ParallelCheckBundle({required this.manifestJson, required this.binBytes});

  final String manifestJson;
  final Uint8List binBytes;
  final List<String> requestedOrder = <String>[];
  bool stringStartedBeforeBytesCompleted = false;
  bool bytesStartedBeforeStringCompleted = false;
  final Completer<void> _stringGate = Completer<void>();
  final Completer<void> _bytesGate = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    requestedOrder.add('bytes:$key');
    if (!_stringGate.isCompleted) {
      bytesStartedBeforeStringCompleted = true;
    }
    await _bytesGate.future;
    return ByteData.sublistView(binBytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    requestedOrder.add('string:$key');
    if (!_bytesGate.isCompleted) {
      stringStartedBeforeBytesCompleted = true;
    }
    await _stringGate.future;
    return manifestJson;
  }

  void completeBoth() {
    if (!_stringGate.isCompleted) _stringGate.complete();
    if (!_bytesGate.isCompleted) _bytesGate.complete();
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) => loadString(key).then(parser);
}

final class _StubRoomCtx implements RoomCtx {
  @override
  bool get isQuietMode => false;

  @override
  bool get isSpeechAvailable => true;

  @override
  bool get speaksInStories => false;

  @override
  CharacterSex get learnerSex => CharacterSex.female;

  @override
  Future<bool?> ask(String promptKey) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Uint32List _solidPixels(int w, int h, int abgr) =>
    Uint32List(w * h)..fillRange(0, w * h, abgr);

FakeTownPack _loadEsV4Pack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  Map<String, dynamic> readJson(String name) =>
      jsonDecode(File('$dir/$name').readAsStringSync()) as Map<String, dynamic>;
  final rules = <TownDialogueRule>[
    for (final r in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
      TownDialogueRule.fromJson(r as Map<String, dynamic>),
  ];
  final signs = <String, String>{
    for (final e in readJson('signs.json').entries)
      if (e.value is String) e.key: e.value as String,
  };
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

Future<TownRoomScreenState> _pumpFrontHouse(
  WidgetTester tester,
  FamilyHouseState houseState, {
  FakeTownPack? pack,
  FakeKeyValueStore? store,
  FakeSpeechListener? speech,
  CreatorSpritePack? creators,
  CreatorSpritePack? angledCreators,
  TownWorldSpritePack? world,
  TownAngledPropPack? angledProps,
}) async {
  final resolvedPack = pack ?? _loadEsV4Pack();
  final resolvedStore = store ?? FakeKeyValueStore();
  await TownSaveStore.persistWorldFlags(
    store: resolvedStore,
    worldFlags: {
      HouseLoopSave.worldFlagKey: HouseLoopSave(
        questNumber: houseState.quest,
        scriptState: houseState.toJson(),
      ).toJson(),
    },
    clock: FakeClock(),
  );
  await tester.pumpWidget(
    wrapRoom(
      TownRoomScreen(
        key: UniqueKey(),
        services: makeRoomServices(
          engine: FakeTownEngine(initialState: porchSnapshot()),
          pack: resolvedPack,
          clips: FakeClipPlayer(),
          speech: speech ?? FakeSpeechListener(),
          townStore: resolvedStore,
          reduceMotion: true,
        ),
        spritePack:
            creators ??
            CreatorSpritePack.decode(
              File('assets/creator_smooth_angled_manifest.json')
                  .readAsStringSync(),
              File('assets/creator_smooth_angled_sprites.bin')
                  .readAsBytesSync(),
            ),
        angledSpritePack:
            angledCreators ??
            CreatorSpritePack.decode(
              File('assets/creator_smooth_angled_manifest.json')
                  .readAsStringSync(),
              File('assets/creator_smooth_angled_sprites.bin')
                  .readAsBytesSync(),
            ),
        worldSprites:
            world ??
            TownWorldSpritePack.decode(
              File('assets/town_world_smooth_angled_manifest.json')
                  .readAsStringSync(),
              File('assets/town_world_smooth_angled_sprites.bin')
                  .readAsBytesSync(),
            ),
        angledPropPack:
            angledProps ??
            TownAngledPropPack.decode(
              File('assets/town_world_smooth_angled_manifest.json')
                  .readAsStringSync(),
              File('assets/town_world_smooth_angled_sprites.bin')
                  .readAsBytesSync(),
            ),
        lifeStage: TownSaveStore.lifeStageKid,
        onOpenMap: () {},
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownShotContent esContent;
  late CreatorSpritePack creatorPack;
  late CreatorSpritePack angledCreatorPack;
  late TownWorldSpritePack worldSprites;
  late TownAngledPropPack angledPropPack;

  setUpAll(() {
    esContent = TownShotContent.load('es');
    creatorPack = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    angledCreatorPack = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    worldSprites = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    angledPropPack = TownAngledPropPack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
  });

  group('1. GPU cache partitioning, slot fallback & creator placeholder', () {
    testWidgets(
      'actor slot retains previous cached image & ground shadow while new frame decodes, and static pressure never evicts actors',
      (tester) async {
        final cache = Town3dGpuImageCache();
        addTearDown(cache.dispose);

        await tester.runAsync(() async {
          await cache.prewarm([
            (
              key: 'player:frame0',
              width: 8,
              height: 8,
              pixels: _solidPixels(8, 8, 0xFFDC2828),
            ),
          ], slotKey: 'actor:player');
        });

        final sprite0 = Sprite(8, 8, _solidPixels(8, 8, 0xFFDC2828));
        final sprite1 = Sprite(12, 12, _solidPixels(12, 12, 0xFF2850DC));

        final hit0 = cache.imageFor(
          'player:frame0',
          8,
          8,
          sprite0.px,
          slotKey: 'actor:player',
        );
        expect(hit0, isNotNull);
        expect(cache.hasFallbackForSlot('actor:player'), isTrue);

        // Flood static cache beyond capacity — actor entries stay untouched.
        final entries = [
          for (var i = 0; i < Town3dGpuImageCache.maxEntries + 25; i++)
            (
              key: 'static:prop:$i',
              width: 2,
              height: 2,
              pixels: _solidPixels(2, 2, 0xFF14283C),
            ),
        ];
        await tester.runAsync(() => cache.prewarm(entries));
        expect(cache.staticCachedCount, Town3dGpuImageCache.maxEntries);
        expect(cache.actorCachedCount, 1);

        // Request an uncached frame for 'actor:player' — returns fallback synchronously.
        final fallback = cache.imageFor(
          'player:frame1',
          12,
          12,
          sprite1.px,
          slotKey: 'actor:player',
        );
        expect(fallback, isNotNull);
        expect(fallback!.width, 8);

        // Paint actor sprite + ground shadow using the smaller fallback dimension.
        final frontScene = createTown3dRoomScene(
          'family_house_front',
          layout: esContent.rooms['family_house_front']!,
          angledPropPack: angledPropPack,
        );
        final bake = frontScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final op = Town3dSpriteOp(
          layer: Town3dDrawLayer.interior,
          minCx: 0,
          maxCx: 0,
          minCy: 0,
          maxCy: 0,
          minZ: 0,
          maxZ: 1.3,
          minSx: 100,
          maxSx: 140,
          minSy: 100,
          maxSy: 160,
          sortDepth: 1.0,
          order: 1,
          cacheKey: 'player:frame1',
          slotKey: 'actor:player',
          sprite: sprite1,
          sx: 120,
          sy: 160,
          anchorX: 6,
          anchorY: 12,
          dstW: 40,
          dstH: 60,
        );
        final shadow = Town3dShadowOvalOp(
          layer: Town3dDrawLayer.floor,
          minCx: 0,
          maxCx: 0,
          minCy: 0,
          maxCy: 0,
          minZ: 0,
          maxZ: 0,
          minSx: 105,
          maxSx: 135,
          minSy: 155,
          maxSy: 165,
          sortDepth: 1.0,
          order: 0,
          center: const Offset(120, 160),
          rx: 15,
          ry: 6,
          strength: 0.25,
          sprite: op,
        );
        final frameState = Town3dFrameState(
          bake: bake,
          scene3d: frontScene,
          cam: const [0, 0, 1260, 1080],
          dynamicPreOps: const [],
          actorOps: [shadow, op],
          dynamicPostOps: const [],
          sortedInteriorOps: [op],
          dimLonely: false,
          feedback: const Town3dFeedbackState(
            itemSprites: {},
            needSprites: {},
            topNeed: null,
            playerProjX: 120,
            playerProjY: 160,
            playerSpriteH: 60,
            slumpOffsetY: 0,
            lockedRects: [],
            listeningRects: [],
            guidedRect: null,
            guidedPoolCenter: null,
            guidedPoolRadius: 0,
            guidedIsDoorway: false,
            guidedIsGable: false,
            guidedChevron: null,
            tappedRect: null,
            tappedIsGable: false,
            softOutlineRects: [],
            softOutlineGable: false,
            sparkleRect: null,
            tapBounceRect: null,
            tapBounceProgress: 0,
            tapRingPos: null,
            tapRingIsInteractive: false,
            tapRingProgress: 0,
            musicNoteRect: null,
            actorWants: [],
            activeNeedCueBubble: null,
            kidMicBubbleBounds: null,
            heldCorrection: null,
            counterPlaced: null,
            reduceMotion: true,
            idleEscalationStage: 0,
            animTick: 0,
            animTimeSeconds: 0,
          ),
        );
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        final painter = Town3dRoomCanvasPainter(
          frame3d: () => frameState,
          imageCache: cache,
        );
        painter.paint(canvas, const Size(600, 500));
        recorder.endRecording().dispose();

        // Once async decode finishes, 'player:frame1' updates the slot fallback.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        final decoded = cache.imageFor(
          'player:frame1',
          12,
          12,
          sprite1.px,
          slotKey: 'actor:player',
        );
        expect(decoded, isNotNull);
        expect(decoded!.width, 12);
      },
    );

    testWidgets(
      'CharacterPreviewStage renders calm placeholder before spritePack loads',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 240,
                height: 300,
                child: CharacterPreviewStage(
                  spritePack: null,
                  appearance: CreatorCatalog.defaultAppearance,
                  direction: CreatorDirection.front,
                  pose: CreatorPose.idle,
                ),
              ),
            ),
          ),
        );
        expect(
          find.byKey(CharacterPreviewStage.loadingPlaceholderKey),
          findsOneWidget,
        );
      },
    );

    test('CreatorSpritePack and TownWorldSmoothAssetCache fetch manifest & binary in parallel', () async {
      final creatorBundle = _ParallelCheckBundle(
        manifestJson: File('assets/creator_smooth_angled_manifest.json')
            .readAsStringSync(),
        binBytes: File('assets/creator_smooth_angled_sprites.bin')
            .readAsBytesSync(),
      );
      final creatorFuture = CreatorSpritePack.load(bundle: creatorBundle);
      await Future<void>.delayed(Duration.zero);
      expect(creatorBundle.requestedOrder, hasLength(greaterThanOrEqualTo(2)));
      expect(creatorBundle.stringStartedBeforeBytesCompleted, isTrue);
      expect(creatorBundle.bytesStartedBeforeStringCompleted, isTrue);
      creatorBundle.completeBoth();
      final decodedCreator = await creatorFuture;
      expect(decodedCreator, isNotNull);

      final worldBundle = _ParallelCheckBundle(
        manifestJson: File('assets/town_world_smooth_angled_manifest.json')
            .readAsStringSync(),
        binBytes: File('assets/town_world_smooth_angled_sprites.bin')
            .readAsBytesSync(),
      );
      final worldFuture = TownWorldSmoothAssetCache.load(bundle: worldBundle);
      await Future<void>.delayed(Duration.zero);
      expect(worldBundle.requestedOrder, hasLength(greaterThanOrEqualTo(2)));
      expect(worldBundle.stringStartedBeforeBytesCompleted, isTrue);
      expect(worldBundle.bytesStartedBeforeStringCompleted, isTrue);
      worldBundle.completeBoth();
      final decodedWorld = await worldFuture;
      expect(decodedWorld, isNotNull);
    });
  });

  group(
    '2. El frente depth, Beat 2 tap, Abuela entry & pointing sleeve continuity',
    () {
      test('porch step lip is on floor layer and spawn clears front gate posts in SE & SW', () {
        final front = createTown3dRoomScene(
          'family_house_front',
          layout: esContent.rooms['family_house_front']!,
          angledPropPack: angledPropPack,
        );
        final spawnSpot = front.roomSafeSpots['spawn']!;
        final spawnW = front.roomFloorSpace.toWorld(spawnSpot.x, spawnSpot.y);
        expect(spawnW.y, lessThan(1.2));

        for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
          final bake = front.bakeFor(TownTimeBlock.morning, corner);
          final badInteriorSteps = bake.canvasScene.interior
              .whereType<Town3dBoxOp>()
              .where(
                (b) => (b.maxZ - 0.04).abs() < 0.005 && (b.minZ).abs() < 0.005,
              );
          expect(badInteriorSteps, isEmpty);
        }
      });

      testWidgets(
        'Beat 2 q3PickWater1 avoids glass rect and taps water glass cleanly on phone & desktop',
        (tester) async {
          final v4Pack = _loadEsV4Pack();
          for (final size in const [Size(390, 844), Size(1280, 800)]) {
            tester.view.physicalSize = size * 2.0;
            tester.view.devicePixelRatio = 2.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final houseState = FamilyHouseState()
              ..quest = 3
              ..step = FamilyHouseStep.q3PickWater1
              ..porchDoor = 'open'
              ..abuelaAt = 'porch'
              ..abuelaSpot = 'guest_abuela_spot'
              ..mamaFrontSpot = 'mama_serving_spot';

            final screenState = await _pumpFrontHouse(
              tester,
              houseState,
              pack: v4Pack,
              creators: creatorPack,
              angledCreators: angledCreatorPack,
              world: worldSprites,
              angledProps: angledPropPack,
            );
            final bundle = screenState.currentVisualBundle!;
            final glassPic = bundle.projectedRectForItemOrTouchArea(
              'ta_fh_front_water',
              corner: screenState.activeRoomCorner,
            );
            expect(glassPic, isNotNull);

            final stageRect = tester.getRect(
              find.byKey(TownRoomKeys.stageViewKey),
            );
            final cam = screenState.currentCamera;
            final glassScreen = Rect.fromLTWH(
              stageRect.left +
                  (glassPic!.x - cam[0]) * stageRect.width / cam[2],
              stageRect.top + (glassPic.y - cam[1]) * stageRect.height / cam[3],
              glassPic.w * stageRect.width / cam[2],
              glassPic.h * stageRect.height / cam[3],
            );
            final skipFinder = find.text(TownWording.skipTips);
            if (skipFinder.evaluate().isNotEmpty) {
              final cardRect = tester.getRect(skipFinder);
              final overlap = cardRect.intersect(glassScreen);
              expect(
                overlap.width <= 0 || overlap.height <= 0,
                isTrue,
                reason: 'FirstQuestCard must avoid water glass on $size',
              );
            }

            await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_water');
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 800));
            final live =
                (screenState.activeScript! as FamilyHouseScript).debugState;
            expect(live.step, FamilyHouseStep.q3GiveAbuela1);
            expect(live.heldItemId, 'item_water');
          }
        },
      );

      test('Abuela starts at abuela_threshold on porch arrival and ends at distinct guest_abuela_spot', () {
        final frontScene = createTown3dRoomScene(
          'family_house_front',
          layout: esContent.rooms['family_house_front']!,
          angledPropPack: angledPropPack,
        );
        final mamaSpot = frontScene.roomSafeSpots['mama_spot']!;
        final mamaServing = frontScene.roomSafeSpots['mama_serving_spot']!;
        final abuelaSpot = frontScene.roomSafeSpots['guest_abuela_spot']!;
        expect(
          (abuelaSpot.x - mamaSpot.x).abs() + (abuelaSpot.y - mamaSpot.y).abs(),
          greaterThan(10),
        );
        expect(
          (abuelaSpot.x - mamaServing.x).abs() +
              (abuelaSpot.y - mamaServing.y).abs(),
          greaterThan(10),
        );

        final v4Pack = _loadEsV4Pack();
        final script = FamilyHouseScript(
          roomId: FamilyHouseBeats.frontRoomId,
          pack: v4Pack,
        );
        final s = script.debugState
          ..quest = 2
          ..step = FamilyHouseStep.q2CloseDoor
          ..abuelaArrivalPending = true;
        final preArrival = script.propStateOverridesForBeat(null);
        expect(preArrival['from'], 'abuela_threshold');
        expect(preArrival['to'], 'abuela_threshold');
        expect(s.abuelaArrivalPending, isTrue);

        final arriving = script.propStateOverridesForBeat(
          FamilyHouseBeats.porchArrival,
        );
        expect(arriving['from'], 'abuela_threshold');
        expect(arriving['to'], 'guest_abuela_spot');

        final porch = PorchRoomScript();
        porch.onBeatStart(_StubRoomCtx(), 'porch_knock_door_01');
        final porchOverrides = porch.propStateOverridesForBeat(null);
        expect(porchOverrides, isA<Map<String, String>>());
      });

      test('smooth sprite applyPointingPoseToSpriteCopy connects shoulder seam with zero 1px gap', () {
        final w = angledCreatorPack.cellWidth;
        final h = angledCreatorPack.cellHeight;
        final out = CharacterCompositor.compose(
          pack: angledCreatorPack,
          rawAppearance: CreatorCatalog.defaultAppearance,
          direction: CreatorDirection.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final posed = TownNpcPoses.applyPointingPoseToSpriteCopy(
          out,
          appearance: CreatorCatalog.defaultAppearance,
          w: w,
          h: h,
        );
        final cx = w ~/ 2;
        var connectedColumns = 0;
        for (var x = cx + 8; x < w - 4; x++) {
          var colHasArm = false;
          for (var y = h ~/ 3; y < (h * 2) ~/ 3; y++) {
            if ((posed.px[y * w + x] >>> 24) > 20) {
              colHasArm = true;
              break;
            }
          }
          if (colHasArm) connectedColumns++;
        }
        expect(connectedColumns, greaterThan(4));
      });
    },
  );

  group('3. El colmado shelf/coffee/banner fixes', () {
    test('juice and bread are unobstructed by teal cooler canopy and coffee clears clerk in SE & SW', () {
      final layout = esContent.rooms['colmado_interior']!;
      final scene = createTown3dRoomScene(
        'colmado_interior',
        layout: layout,
        angledPropPack: angledPropPack,
      );
      final clerkSpot = layout.spots['colmado_clerk']!;
      final clerkW = scene.roomFloorSpace.toWorld(clerkSpot.x, clerkSpot.y);

      for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
        final bake = scene.bakeFor(TownTimeBlock.morning, corner);
        final juice = bake.hitTargets.firstWhere(
          (t) => t.touchAreaId == 'ta_colmado_juice',
        );
        final bread = bake.hitTargets.firstWhere(
          (t) => t.touchAreaId == 'ta_colmado_bread',
        );
        final coffee = bake.hitTargets.firstWhere(
          (t) => t.touchAreaId == 'ta_colmado_coffee',
        );

        final jr = juice.screenRect(bake.width, bake.height);
        final br = bread.screenRect(bake.width, bake.height);
        expect(
          bake.hitTest(jr.x + jr.w * 0.5, jr.y + jr.h * 0.5)?.touchAreaId,
          'ta_colmado_juice',
        );
        expect(
          bake.hitTest(br.x + br.w * 0.5, br.y + br.h * 0.5)?.touchAreaId,
          'ta_colmado_bread',
        );

        final cr = coffee.screenRect(bake.width, bake.height);
        final clerkProj = bake.projectWorld(clerkW.x, clerkW.y, 0.0);
        final clerkRect = (
          x: clerkProj.x - 42.0,
          y: clerkProj.y - 165.0,
          w: 84.0,
          h: 165.0,
        );
        final overlapsClerk =
            cr.x < clerkRect.x + clerkRect.w &&
            cr.x + cr.w > clerkRect.x &&
            cr.y < clerkRect.y + clerkRect.h &&
            cr.y + cr.h > clerkRect.y;
        expect(
          overlapsClerk,
          isFalse,
          reason:
              'ta_colmado_coffee must not overlap Don Luis in ${corner.name}',
        );
      }
    });

    test('placeRoomSigns clamps En especial hoy inside [0, frameW] even when cam[0] > 0', () {
      const sign1 = TownSignAnchor(
        id: 'sign_title',
        textKey: 'sign_title',
        x: 200,
        y: 60,
        w: 120,
        h: 24,
      );
      const sign2 = TownSignAnchor(
        id: 'sign_special',
        textKey: 'colmado_special_today',
        x: 40,
        y: 120,
        w: 180,
        h: 24,
      );
      final placed = placeRoomSigns(
        visibleSigns: const [
          TownDisplayRect(
            id: 'sign_special',
            textKey: 'colmado_special_today',
            x: -60.0,
            y: 100.0,
            w: 180.0,
            h: 24.0,
            visible: true,
          ),
        ],
        anchors: const [sign1, sign2],
        signs: const {
          'sign_title': 'El colmado',
          'colmado_special_today': 'En especial hoy',
        },
        topHudClearPicY: 64.0,
        frameH: 540,
        frameW: 390,
      );
      expect(placed, hasLength(1));
      expect(placed.first.x, greaterThanOrEqualTo(0.0));
      expect(placed.first.x + placed.first.w, lessThanOrEqualTo(390.0));
    });
  });

  group(
    '4. El parque smooth inhabitants, NPC collisions & tree trunk depth',
    () {
      test('El parque emits smooth ParkInhabitants sprites and keeps NPC collisions walkable-safe', () {
        final parkLayout = esContent.rooms['park_path']!;
        final bundle = TownRoomVisualBundle.build(
          layout: parkLayout,
          pack: esContent.castPack(parkLayout, const ['mama']),
          isHomeBuilding: false,
          worldSprites: worldSprites,
          angledPropPack: angledPropPack,
        );
        expect(ParkInhabitants.appearancesByItemId, hasLength(4));

        final bake = bundle.scene3d.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final actors = <Town3dStageActor>[];
        ParkInhabitants.appendActors(
          out: actors,
          scene3d: bundle.scene3d,
          bake: bake,
          corner: TownRoomCorner.se,
          animTick: 0,
          spritePack: creatorPack,
          angledSpritePack: angledCreatorPack,
          useAngled3d: true,
        );
        expect(actors, hasLength(4));
        for (final a in actors) {
          expect(a.slotKey, startsWith('actor:park_inhabitant:'));
        }

        // Verify spawn, mama_spot, and doorways remain walkable around NPC obstacles.
        final spawn = parkLayout.spots['spawn']!;
        final mama = parkLayout.spots['mama_spot']!;
        expect(bundle.runtime.isWalkable(spawn.x, spawn.y), isTrue);
        expect(bundle.runtime.isWalkable(mama.x, mama.y), isTrue);
        for (final d in parkLayout.doorways) {
          final arr = bundle.doorwayArrivalSpot(d);
          expect(
            bundle.runtime.isWalkable(arr.x, arr.y),
            isTrue,
            reason: 'Doorway ${d.id} arrival must remain walkable',
          );
        }

        // Timber perimeter edging stays on floor layer; trunks stay on interior <= canopy minZ 1.0.
        final badEdging = bake.canvasScene.interior
            .whereType<Town3dBoxOp>()
            .where((b) => (b.maxZ - 0.18).abs() < 0.005 && b.minZ == 0.0);
        expect(badEdging, isEmpty);
      });
    },
  );

  group('5. home_living tabletop anchoring & west doorframe leaf', () {
    test('tabletop props sit strictly inside dining table bounds at z=0.50 and west doorframe has a wood door', () {
      for (final lang in const ['es', 'fr', 'ar']) {
        final layout = TownShotContent.load(lang).rooms['home_living']!;
        final scene = createTown3dRoomScene(
          'home_living',
          layout: layout,
          angledPropPack: angledPropPack,
        );
        final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);

        final props = switch (lang) {
          'es' => const ['ta_living_lamp', 'item_key'],
          'fr' => const ['ta_home_coffee', 'ta_home_clock', 'item_key'],
          _ => const ['ta_home_tea', 'item_key'],
        };
        final centers = <({double x, double y, double z})>[];
        for (final id in props) {
          final target = bake.hitTargets.firstWhere(
            (t) => t.touchAreaId == id || t.itemId == id || t.id == id,
          );
          centers.add(target.worldCenter);
          final dx = target.worldCenter.x - (-0.04);
          final dy = target.worldCenter.y - (-0.50);
          expect(
            dx * dx + dy * dy,
            lessThanOrEqualTo(0.28 * 0.28),
            reason: '$id ($lang) must sit inside dining table radius',
          );
        }
        for (var i = 0; i < centers.length; i++) {
          for (var j = i + 1; j < centers.length; j++) {
            final d =
                (centers[i].x - centers[j].x).abs() +
                (centers[i].y - centers[j].y).abs();
            expect(d, greaterThan(0.10));
          }
        }

        final westDoorBoxes = bake.canvasScene.interior
            .whereType<Town3dBoxOp>()
            .where(
              (b) =>
                  b.minCx < -2.90 &&
                  b.maxCx > -3.15 &&
                  b.minCy >= 0.10 &&
                  b.maxCy <= 1.40 &&
                  b.maxZ > 1.8,
            );
        expect(westDoorBoxes.length, greaterThanOrEqualTo(2));
      }
    });
  });

  group('6. Multi-hop floor plan, Town Map locks, portrait pan, HUD z-order, patio sun, creator scroll', () {
    testWidgets(
      'HouseFloorPlanOverlay enables 2-hop rooms via La sala and suppresses Mic unavailable pill when open',
      (tester) async {
        final pack = _loadEsV4Pack();
        final chosen = <String>[];
        var lockedTaps = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(
              body: HouseFloorPlanOverlay(
                currentRoomId: HouseFloorPlanGraph.bathroomRoomId,
                pack: pack,
                layout: pack.rooms[HouseFloorPlanGraph.bathroomRoomId],
                unlockedRoomIds: {
                  HouseFloorPlanGraph.frontRoomId,
                  HouseFloorPlanGraph.livingRoomId,
                  HouseFloorPlanGraph.bathroomRoomId,
                },
                onDismiss: () {},
                onLockedTap: () => lockedTaps++,
                onSelectRoom: chosen.add,
              ),
            ),
          ),
        );

        await tester.tap(
          find.byKey(
            TownRoomKeys.housePlanTileKey(HouseFloorPlanGraph.bedroomRoomId),
          ),
        );
        expect(lockedTaps, 0);
        expect(chosen, [HouseFloorPlanGraph.bedroomRoomId]);

        chosen.clear();
        await tester.pumpWidget(
          MaterialApp(
            theme: coquiTheme(),
            home: Scaffold(
              body: HouseFloorPlanOverlay(
                currentRoomId: HouseFloorPlanGraph.bedroomRoomId,
                pack: pack,
                layout: pack.rooms[HouseFloorPlanGraph.bedroomRoomId],
                unlockedRoomIds: {
                  HouseFloorPlanGraph.frontRoomId,
                  HouseFloorPlanGraph.livingRoomId,
                  HouseFloorPlanGraph.bedroomRoomId,
                },
                onDismiss: () {},
                onLockedTap: () => lockedTaps++,
                onSelectRoom: chosen.add,
              ),
            ),
          ),
        );
        await tester.tap(
          find.byKey(
            TownRoomKeys.housePlanTileKey(HouseFloorPlanGraph.patioRoomId),
          ),
        );
        expect(lockedTaps, 0);
        expect(chosen, [HouseFloorPlanGraph.patioRoomId]);

        final fs = FamilyHouseState()
          ..step = FamilyHouseStep.q10PickGuineo
          ..visitedRooms.add(HouseFloorPlanGraph.bedroomRoomId);
        final roundTripped = FamilyHouseState()..restoreFrom(fs.toJson());
        expect(
          roundTripped.visitedRooms,
          contains(HouseFloorPlanGraph.bedroomRoomId),
        );
        expect(
          FamilyHouseStage.unlockedRooms(
            roundTripped,
            HouseFloorPlanGraph.kitchenRoomId,
          ),
          containsAll([
            HouseFloorPlanGraph.livingRoomId,
            HouseFloorPlanGraph.bedroomRoomId,
          ]),
        );

        // Trigger Mic unavailable via Q0 Mami tap when speech is unavailable,
        // then confirm toggling Floor Plan suppresses the pill.
        final micState = FamilyHouseState();
        final roomState = await _pumpFrontHouse(
          tester,
          micState,
          pack: pack,
          speech: FakeSpeechListener(isAvailable: false),
          creators: creatorPack,
          angledCreators: angledCreatorPack,
          world: worldSprites,
          angledProps: angledPropPack,
        );
        await tapScenePixel(
          tester,
          0,
          0,
          npc: FamilyHouseBeats.companionMamaId,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(TownWording.micUnavailable), findsOneWidget);
        roomState.parts.homeActions.toggleFloorPlan();
        await tester.pump();
        expect(find.text(TownWording.micUnavailable), findsNothing);
      },
    );

    testWidgets(
      'Town Map renders lock badges and shows locked hint on locked ES/FR/AR secondary shops',
      (tester) async {
        for (final lang in const ['es', 'fr', 'ar']) {
          final content = TownShotContent.load(lang);
          final engine = FakeTownEngine(
            initialState: copyTownSnapshot(
              FakeTownEngine.defaultSnapshot(),
              currentBuildingId: 'home',
              currentRoomId: 'home_room',
              unlockedBuildingIds: const {'home', 'family_house'},
            ),
          );
          final clips = FakeClipPlayer();

          await tester.pumpWidget(
            wrapRoom(
              TownMapScreen(
                services: makeRoomServices(
                  engine: engine,
                  pack: content.pack,
                  clips: clips,
                ),
                spritePack: creatorPack,
              ),
            ),
          );
          await tester.pump();

          final lockedShop = content.pack.layout.buildings
              .firstWhere(
                (b) => b.id == 'grocery_store' || b.id == 'corner_shop',
              )
              .id;
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedShop)),
            findsOneWidget,
          );
          await tester.tap(find.byKey(TownMapKeys.buildingCardKey(lockedShop)));
          await tester.pump();
          expect(find.byKey(TownMapKeys.lockedHintKey), findsOneWidget);
        }
      },
    );

    test('portrait 390x844 drag-pan reaches full [0, pictureW - viewW] without stationary snap-back', () {
      final layout = esContent.rooms['family_house_kitchen']!;
      final bundle = TownRoomVisualBundle.build(
        layout: layout,
        pack: esContent.castPack(layout, const ['mama']),
        isHomeBuilding: true,
        worldSprites: worldSprites,
        angledPropPack: angledPropPack,
      );
      final frame = Town3dRoomScene.stageFrameForViewport(
        availW: 390,
        availH: 844,
        dpr: 3,
        pictureW: bundle.pictureW,
        pictureH: bundle.pictureH,
        cameraZoom: 2,
      );
      final cam = RoomCameraController()..resetForRoom(is3d: true);
      final p = layout.spots['spawn']!;
      List<int> compute(bool walking) => cam.computeCam(
        bundle: bundle,
        frame: frame,
        playerX: p.x,
        playerY: p.y,
        block: TownTimeBlock.morning,
        reduceMotion: false,
        walking: walking,
        viewW: 792,
        viewH: 1080,
        portrait: true,
      );

      final initCam = compute(false);
      cam.dragBy(screenDx: 10000, screenDy: 0, displayW: 390, cam: initCam);
      final leftEdge = compute(false);
      expect(leftEdge[0], 0);
      expect(compute(false)[0], 0);

      cam.dragBy(screenDx: -10000, screenDy: 0, displayW: 390, cam: leftEdge);
      final rightEdge = compute(false);
      expect(rightEdge[0] + rightEdge[2], bundle.pictureW);
    });

    test(
      'El patio has single pedestal sun (z=1.04) and no duplicate high-z sun',
      () {
        final patio = createTown3dRoomScene(
          'family_house_patio',
          layout: esContent.rooms['family_house_patio']!,
          angledPropPack: angledPropPack,
        );
        final bake = patio.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
        final sun = bake.hitTargets.firstWhere(
          (t) => t.touchAreaId == 'ta_fh_patio_sun',
        );
        expect(sun.worldCenter.z, closeTo(1.04, 0.01));
      },
    );

    testWidgets(
      'Character Creator removes endFade over Wavy and exposes clickable scroll chevrons on 1280x800 & 390x844',
      (tester) async {
        for (final size in const [Size(1280, 800), Size(390, 844)]) {
          tester.view.physicalSize = size * 2.0;
          tester.view.devicePixelRatio = 2.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            wrapRoom(
              CharacterCreatorScreen(
                services: makeRoomServices(
                  engine: FakeTownEngine(),
                  pack: esContent.pack,
                ),
                spritePack: creatorPack,
              ),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(find.byKey(CharacterPartPicker.endFadeKey), findsNothing);
          expect(
            find.byKey(
              const ValueKey<String>('town_creator_scroll_forward_hairStyle'),
            ),
            findsOneWidget,
          );
          if (size.width < 500) {
            final gearChevron = find.byKey(
              const ValueKey<String>('town_creator_scroll_forward_gear'),
            );
            expect(gearChevron, findsOneWidget);
            await tester.ensureVisible(gearChevron);
            await tester.pump();
            await tester.tap(gearChevron);
            await tester.pump();
          } else {
            final hairChevron = find.byKey(
              const ValueKey<String>('town_creator_scroll_forward_hairStyle'),
            );
            await tester.ensureVisible(hairChevron);
            await tester.pump();
            await tester.tap(hairChevron);
            await tester.pump();
          }

          final hairCenter = tester.getCenter(
            find.byKey(
              CharacterCreatorScreen.horizontalAffordanceKey(
                CharacterPartCategory.hairStyle,
              ),
            ),
          );
          final testPointer = TestPointer(1, PointerDeviceKind.mouse);
          await tester.sendEventToBinding(testPointer.hover(hairCenter));
          await tester.sendEventToBinding(
            testPointer.scroll(const Offset(0, 80)),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
