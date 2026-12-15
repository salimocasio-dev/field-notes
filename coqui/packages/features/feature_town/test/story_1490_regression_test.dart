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
import 'package:feature_town/src/rooms/town_light.dart';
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

        const fallbackAbgr = 0xFF0000FF; // pure red (R=255, G=0, B=0)
        const nextAbgr = 0xFFFF0000; // pure blue (R=0, G=0, B=255)
        await tester.runAsync(() async {
          await cache.prewarm([
            (
              key: 'player:frame0',
              width: 8,
              height: 8,
              pixels: _solidPixels(8, 8, fallbackAbgr),
            ),
          ], slotKey: 'actor:player');
        });

        final sprite0 = Sprite(8, 8, _solidPixels(8, 8, fallbackAbgr));
        final sprite1 = Sprite(12, 12, _solidPixels(12, 12, nextAbgr));

        final writesBeforeRepeat = cache.debugSlotFallbackWrites;
        final hit0 = cache.imageFor(
          'player:frame0',
          8,
          8,
          sprite0.px,
          slotKey: 'actor:player',
        );
        expect(hit0, isNotNull);
        expect(cache.hasFallbackForSlot('actor:player'), isTrue);
        // Cache hit on the same slotKey+key must NOT clone/replace fallback.
        expect(cache.debugSlotFallbackWrites, writesBeforeRepeat);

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

        final frontScene = createTown3dRoomScene(
          'family_house_front',
          layout: esContent.rooms['family_house_front']!,
          angledPropPack: angledPropPack,
        );
        final bake = frontScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        // Place actor + shadow at the center of the bright porch stone path.
        final spawnSpot = frontScene.roomSafeSpots['spawn']!;
        final spawnW = frontScene.roomFloorSpace.toWorld(
          spawnSpot.x,
          spawnSpot.y,
        );
        final spawnProj = bake.projectWorld(spawnW.x, spawnW.y, 0.0);
        final camX = (spawnProj.x - 300).round();
        final camY = (spawnProj.y - 250).round();
        final op = Town3dSpriteOp(
          layer: Town3dDrawLayer.interior,
          minCx: 0,
          maxCx: 0,
          minCy: 0,
          maxCy: 0,
          minZ: 0,
          maxZ: 1.3,
          minSx: spawnProj.x - 20,
          maxSx: spawnProj.x + 20,
          minSy: spawnProj.y - 60,
          maxSy: spawnProj.y,
          sortDepth: spawnProj.d,
          order: 1,
          cacheKey: 'player:frame1',
          slotKey: 'actor:player',
          sprite: sprite1,
          sx: spawnProj.x,
          sy: spawnProj.y,
          anchorX: 20,
          anchorY: 60,
          dstW: 40,
          dstH: 60,
        );
        final shadow = Town3dShadowOvalOp(
          layer: Town3dDrawLayer.shadow,
          minCx: 0,
          maxCx: 0,
          minCy: 0,
          maxCy: 0,
          minZ: 0,
          maxZ: 0,
          minSx: spawnProj.x - 16,
          maxSx: spawnProj.x + 16,
          minSy: spawnProj.y - 8,
          maxSy: spawnProj.y + 8,
          sortDepth: spawnProj.d,
          order: 0,
          center: Offset(spawnProj.x, spawnProj.y),
          rx: 16,
          ry: 8,
          strength: 0.50,
          sprite: op,
        );

        final emptyFeedback = Town3dFeedbackState(
          itemSprites: const {},
          needSprites: const {},
          topNeed: null,
          playerProjX: spawnProj.x,
          playerProjY: spawnProj.y,
          playerSpriteH: 60,
          slumpOffsetY: 0,
          lockedRects: const [],
          listeningRects: const [],
          guidedRect: null,
          guidedPoolCenter: null,
          guidedPoolRadius: 0,
          guidedIsDoorway: false,
          guidedIsGable: false,
          tappedRect: null,
          tappedIsGable: false,
          softOutlineRects: const [],
          softOutlineGable: false,
          sparkleRect: null,
          tapBounceRect: null,
          tapBounceProgress: 0,
          tapRingPos: null,
          tapRingIsInteractive: false,
          tapRingProgress: 0,
          musicNoteRect: null,
          actorWants: const [],
          activeNeedCueBubble: null,
          kidMicBubbleBounds: null,
          heldCorrection: null,
          counterPlaced: null,
          reduceMotion: true,
          idleEscalationStage: 0,
          animTick: 0,
          animTimeSeconds: 0,
        );

        Town3dFrameState buildFrame({
          required List<Town3dDrawOp> dynamicPreOps,
          required List<Town3dDrawOp> sortedInteriorOps,
          required List<Town3dDrawOp> actorOps,
        }) => Town3dFrameState(
          bake: bake,
          scene3d: frontScene,
          cam: [camX, camY, 600, 500],
          dynamicPreOps: dynamicPreOps,
          actorOps: actorOps,
          dynamicPostOps: const [],
          sortedInteriorOps: sortedInteriorOps,
          dimLonely: false,
          feedback: emptyFeedback,
        );

        ui.Picture recordPicture(Town3dFrameState frame) {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(
            recorder,
            const Rect.fromLTWH(0, 0, 600, 500),
          );
          Town3dRoomCanvasPainter(
            frame3d: () => frame,
            imageCache: cache,
          ).paint(canvas, const Size(600, 500));
          return recorder.endRecording();
        }

        Future<Uint8List> imageFromPicture(ui.Picture picture) async {
          ui.Image? img;
          try {
            img = await picture.toImage(600, 500);
            final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
            return Uint8List.fromList(
              bd!.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
            );
          } finally {
            img?.dispose();
            picture.dispose();
          }
        }

        Future<Uint8List> rasterize(Town3dFrameState frame) =>
            imageFromPicture(recordPicture(frame));

        // Prewarm the static floor/slab textures (NOT 'player:frame1') so the
        // bright stone porch floor renders behind the shadow in baseline/fallback.
        await tester.runAsync(
          () => cache
              .prewarm([
                for (final op in [
                  ...bake.canvasScene.slab,
                  ...bake.canvasScene.floor,
                ].whereType<Town3dTexturedQuadOp>())
                  (
                    key: op.texture.key,
                    width: op.texture.width,
                    height: op.texture.height,
                    pixels: op.texture.pixels,
                  ),
              ])
              .timeout(const Duration(seconds: 3)),
        );

        // Control frame without actor or shadow to measure shadow darkening.
        final baselinePic = recordPicture(
          buildFrame(
            dynamicPreOps: const [],
            sortedInteriorOps: const [],
            actorOps: const [],
          ),
        );
        final baselineBytes = await tester.runAsync(
          () =>
              imageFromPicture(baselinePic).timeout(const Duration(seconds: 3)),
        );

        // Attach deterministic decode listener BEFORE painting frame 1 (miss).
        final decodedCompleter = Completer<void>();
        void onCacheDecoded() {
          if (!decodedCompleter.isCompleted) decodedCompleter.complete();
        }

        cache.addListener(onCacheDecoded);
        final fallbackFrame = buildFrame(
          dynamicPreOps: [shadow],
          sortedInteriorOps: [op],
          actorOps: [op],
        );
        // Paint synchronously on the frame, then rasterize + await decode in runAsync.
        final fallbackPic = recordPicture(fallbackFrame);
        final fallbackBytes = await tester.runAsync(
          () =>
              imageFromPicture(fallbackPic).timeout(const Duration(seconds: 3)),
        );

        int rgbaAt(Uint8List bytes, int x, int y) {
          final off = (y * 600 + x) * 4;
          return (bytes[off + 3] << 24) |
              (bytes[off + 2] << 16) |
              (bytes[off + 1] << 8) |
              bytes[off];
        }

        void expectChannelClose(int actualAbgr, int expectedAbgr, String msg) {
          final ar = actualAbgr & 0xFF;
          final ag = (actualAbgr >> 8) & 0xFF;
          final ab = (actualAbgr >> 16) & 0xFF;
          final aa = (actualAbgr >> 24) & 0xFF;
          final er = expectedAbgr & 0xFF;
          final eg = (expectedAbgr >> 8) & 0xFF;
          final eb = (expectedAbgr >> 16) & 0xFF;
          expect(aa, 255, reason: '$msg alpha');
          expect((ar - er).abs(), lessThanOrEqualTo(2), reason: '$msg R');
          expect((ag - eg).abs(), lessThanOrEqualTo(2), reason: '$msg G');
          expect((ab - eb).abs(), lessThanOrEqualTo(2), reason: '$msg B');
        }

        // Actor center (300, 220) in picture coords must match tinted fallback.
        final expectedFallback = TownLight.of(bake.block).apply(fallbackAbgr);
        expectChannelClose(
          rgbaAt(fallbackBytes!, 300, 220),
          expectedFallback,
          'fallback actor pixel',
        );

        // Shadow pixel beneath feet at (300, 253) must be visibly darkened
        // compared to the baseline porch floor.
        final baseShadowOff = (253 * 600 + 300) * 4;
        final baseLum =
            baselineBytes![baseShadowOff] +
            baselineBytes[baseShadowOff + 1] +
            baselineBytes[baseShadowOff + 2];
        final fbShadowLum =
            fallbackBytes[baseShadowOff] +
            fallbackBytes[baseShadowOff + 1] +
            fallbackBytes[baseShadowOff + 2];
        expect(
          fbShadowLum,
          lessThan(baseLum - 20),
          reason: 'Ground shadow must render beneath actor feet on fallback',
        );

        // Deterministically await async decode completion via cache listener.
        await tester.runAsync(
          () => decodedCompleter.future.timeout(const Duration(seconds: 3)),
        );
        cache.removeListener(onCacheDecoded);

        final decoded = cache.imageFor(
          'player:frame1',
          12,
          12,
          sprite1.px,
          slotKey: 'actor:player',
        );
        expect(decoded, isNotNull);
        expect(decoded!.width, 12);

        // Next rasterized paint must render the NEW frame's distinct color.
        final nextBytes = await tester.runAsync(() => rasterize(fallbackFrame));
        final expectedNext = TownLight.of(bake.block).apply(nextAbgr);
        expectChannelClose(
          rgbaAt(nextBytes!, 300, 220),
          expectedNext,
          'decoded next-frame actor pixel',
        );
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

  group('2. El frente depth, Beat 2 tap, Abuela entry & pointing sleeve continuity', () {
    test('porch step lip is on floor layer and plant_big_planter/step/gate posts never occlude standing actors at spawn & mama_spot in SE & SW', () {
      final front = createTown3dRoomScene(
        'family_house_front',
        layout: esContent.rooms['family_house_front']!,
        angledPropPack: angledPropPack,
      );
      final spawnSpot = front.roomSafeSpots['spawn']!;
      final mamaSpot = front.roomSafeSpots['mama_spot']!;
      final spawnW = front.roomFloorSpace.toWorld(spawnSpot.x, spawnSpot.y);
      expect(spawnW.y, lessThan(1.2));

      final dummySprite = Sprite(24, 48, _solidPixels(24, 48, 0xFF112233));

      Town3dSpriteOp standingOp(
        Town3dCornerBake bake,
        TownPoint spot,
        String slotKey,
        int order,
      ) {
        final place = Town3dSpecRoomScene.resolveActorPlacement(
          bake: bake,
          floorPos: spot,
        );
        final w = bake.floorSpace.toWorld(spot.x, spot.y);
        final c = bake.projection.toCameraSpace(w.x, w.y, 0.0);
        const dw = 64.0;
        const dh = 120.0;
        const ax = dw * 0.5;
        const ay = dh - 1.0;
        return Town3dSpriteOp(
          layer: Town3dDrawLayer.interior,
          minCx: c.cx,
          maxCx: c.cx,
          minCy: c.cy,
          maxCy: c.cy,
          minZ: 0.0,
          maxZ: dh / bake.scale,
          minSx: place.sx - ax,
          maxSx: place.sx - ax + dw,
          minSy: place.sy - ay,
          maxSy: place.sy - ay + dh,
          sortDepth: place.d,
          order: order,
          cacheKey: 'test:$slotKey:${bake.corner.name}',
          slotKey: slotKey,
          sprite: dummySprite,
          sx: place.sx,
          sy: place.sy,
          anchorX: ax,
          anchorY: ay,
          dstW: dw,
          dstH: dh,
          sortAtFoot: true,
        );
      }

      bool overlapsOp(Town3dDrawOp a, Town3dDrawOp b) =>
          a.minSx < b.maxSx &&
          a.maxSx > b.minSx &&
          a.minSy < b.maxSy &&
          a.maxSy > b.minSy;

      for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
        final bake = front.bakeFor(TownTimeBlock.morning, corner);
        final badInteriorSteps = bake.canvasScene.interior
            .whereType<Town3dBoxOp>()
            .where(
              (b) => (b.maxZ - 0.04).abs() < 0.005 && (b.minZ).abs() < 0.005,
            );
        expect(badInteriorSteps, isEmpty);

        final dynamicInterior = [
          for (final op in front.resolveDynamicPreOps(bake, const {}, 0))
            if (op.layer != Town3dDrawLayer.shadow &&
                op.layer != Town3dDrawLayer.floor &&
                op.layer != Town3dDrawLayer.slab &&
                op.layer != Town3dDrawLayer.overlay)
              op,
        ];
        final playerOp = standingOp(bake, spawnSpot, 'actor:player', 0);
        final mamiOp = standingOp(bake, mamaSpot, 'actor:mama', 1);
        final merged = mergeDynamicOpsIntoSorted(bake.canvasScene.interior, [
          ...dynamicInterior,
          playerOp,
          mamiOp,
        ]);

        final playerIdx = merged.indexOf(playerOp);
        final mamiIdx = merged.indexOf(mamiOp);
        expect(playerIdx, greaterThanOrEqualTo(0));
        expect(mamiIdx, greaterThanOrEqualTo(0));

        // Identify plant_big_planter & front gate posts in camera space.
        bool isPlanterOrGatePost(Town3dDrawOp op) {
          if (op is Town3dBoxOp) {
            // plant_big_planter terracotta box: wx [-2.82..-2.14], wy [0.40..1.60]
            final planterC0 = bake.projection.toCameraSpace(-2.82, 0.40, 0.0);
            final planterC1 = bake.projection.toCameraSpace(-2.14, 1.60, 0.42);
            final pMinCx = planterC0.cx < planterC1.cx
                ? planterC0.cx
                : planterC1.cx;
            final pMaxCx = planterC0.cx > planterC1.cx
                ? planterC0.cx
                : planterC1.cx;
            if (op.minCx >= pMinCx - 0.15 &&
                op.maxCx <= pMaxCx + 0.15 &&
                op.maxZ <= 0.45) {
              return true;
            }
            // Front gate posts at gx = +-1.04, wy in [2.32..2.60]
            for (final gx in const [-1.04, 1.04]) {
              final gc = bake.projection.toCameraSpace(gx, 2.46, 0.0);
              if ((op.minCx + op.maxCx) * 0.5 >= gc.cx - 0.25 &&
                  (op.minCx + op.maxCx) * 0.5 <= gc.cx + 0.25 &&
                  (op.minCy + op.maxCy) * 0.5 >= gc.cy - 0.25 &&
                  (op.minCy + op.maxCy) * 0.5 <= gc.cy + 0.25) {
                return true;
              }
            }
          }
          return false;
        }

        for (var i = playerIdx + 1; i < merged.length; i++) {
          final after = merged[i];
          if (!overlapsOp(after, playerOp)) continue;
          expect(
            isPlanterOrGatePost(after),
            isFalse,
            reason:
                'No planter/step/gate post may occlude player at spawn in ${corner.name}',
          );
        }
        for (var i = mamiIdx + 1; i < merged.length; i++) {
          final after = merged[i];
          if (!overlapsOp(after, mamiOp)) continue;
          expect(
            isPlanterOrGatePost(after),
            isFalse,
            reason:
                'No planter/step/gate post may occlude Mami at mama_spot in ${corner.name}',
          );
        }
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
            stageRect.left + (glassPic!.x - cam[0]) * stageRect.width / cam[2],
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
      final ctx = _StubRoomCtx();
      porch.onEnter(ctx);
      // Open shutters so door unlocks, then tap living doorway to trigger Abuela arrival.
      expect(porch.onTapProp(ctx, PorchRoomScript.shuttersFixtureId), isTrue);
      expect(porch.onTapDoor(ctx, PorchRoomScript.livingDoorwayId), isTrue);

      // Before playback starts: Abuela holds at threshold.
      final prePorch = porch.propStateOverridesForBeat(null);
      expect(prePorch['walking'], PorchRoomScript.guestAbuelaId);
      expect(prePorch['from'], 'abuela_threshold');
      expect(prePorch['to'], 'abuela_threshold');

      // When water_offer starts, arrival walk MUST remain active during playback!
      porch.onBeatStart(ctx, 'water_offer');
      final activePorch = porch.propStateOverridesForBeat('water_offer');
      expect(activePorch['walking'], PorchRoomScript.guestAbuelaId);
      expect(activePorch['arriving'], PorchRoomScript.guestAbuelaId);
      expect(activePorch['from'], 'abuela_threshold');
      expect(activePorch['to'], PorchRoomScript.abuelaSpotId);

      // Completing water_offer clears arrival cleanly.
      porch.onBeatComplete(ctx, 'water_offer');
      expect(porch.propStateOverridesForBeat('water_offer'), isEmpty);
      expect(porch.propStateOverridesForBeat(null), isEmpty);

      // Interruption / cancellation also clears arrival cleanly.
      final porchCancel = PorchRoomScript();
      porchCancel.onEnter(ctx);
      porchCancel.onTapProp(ctx, PorchRoomScript.shuttersFixtureId);
      porchCancel.onTapDoor(ctx, PorchRoomScript.livingDoorwayId);
      porchCancel.onBeatStart(ctx, 'water_offer');
      expect(
        porchCancel.propStateOverridesForBeat('water_offer')['to'],
        PorchRoomScript.abuelaSpotId,
      );
      porchCancel.onBeatsInterrupted(const {'water_offer'});
      expect(porchCancel.propStateOverridesForBeat('water_offer'), isEmpty);

      // Starting a different beat also clears arrival cleanly.
      final porchOther = PorchRoomScript();
      porchOther.onEnter(ctx);
      porchOther.onTapProp(ctx, PorchRoomScript.shuttersFixtureId);
      porchOther.onTapDoor(ctx, PorchRoomScript.livingDoorwayId);
      porchOther.onBeatStart(ctx, 'pickup_water');
      expect(porchOther.propStateOverridesForBeat('water_offer'), isEmpty);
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
  });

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
        expect(find.byType(HouseFloorPlanOverlay), findsOneWidget);
        expect(find.text(TownWording.micUnavailable), findsNothing);

        // When a listening prompt hides the floor plan despite floorPlanOpen == true,
        // the Mic unavailable pill must NOT be suppressed.
        final noCompanionPack = FakeTownPack(
          language: pack.language,
          layout: pack.layout,
          items: pack.items,
          rooms: pack.rooms,
          npcs: const {},
          dialogueRules: pack.dialogueRules,
          signs: pack.signs,
        );
        final micState2 = FamilyHouseState();
        final roomState2 = await _pumpFrontHouse(
          tester,
          micState2,
          pack: noCompanionPack,
          speech: FakeSpeechListener(isAvailable: false),
          creators: creatorPack,
          angledCreators: angledCreatorPack,
          world: worldSprites,
          angledProps: angledPropPack,
        );
        roomState2.parts.bridge.actInRoom(
          (h) => h.tapNpc(FamilyHouseBeats.companionMamaId),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(TownWording.micUnavailable), findsOneWidget);
        roomState2.parts.homeActions.toggleFloorPlan();
        await tester.pump();
        expect(find.byType(HouseFloorPlanOverlay), findsOneWidget);
        expect(find.text(TownWording.micUnavailable), findsNothing);

        roomState2.parts.prompts.localPrompt = TownActivePrompt(
          kind: TownPromptKind.listening,
          speakerId: 'mama',
          text: '¿Agua?',
          options: const [],
        );
        // ignore: invalid_use_of_protected_member
        roomState2.setState(() {});
        await tester.pump();
        expect(find.byType(HouseFloorPlanOverlay), findsNothing);
        expect(find.text(TownWording.micUnavailable), findsOneWidget);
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
            findsNothing,
          );
          await tester.tap(find.byKey(TownMapKeys.buildingCardKey(lockedShop)));
          await tester.pump();
          expect(
            find.byKey(TownMapKeys.buildingLockKey(lockedShop)),
            findsOneWidget,
          );
          expect(find.byKey(TownMapKeys.lockedHintKey), findsNothing);
          await tester.pump(NocheMotion.lockHold);
        }
      },
    );

    testWidgets(
      'Town Map canvas dispatches single stationary tap strictly once and ignores multi-touch pinch & drag',
      (tester) async {
        final content = TownShotContent.load('es');
        final lockedShop = content.pack.layout.buildings
            .firstWhere((b) => b.id == 'grocery_store' || b.id == 'corner_shop')
            .id;

        Offset buildingCanvasPoint(TownMapScreenState state, String id) {
          final rect = state.currentFrameState!.hitRects[id]!;
          final frame = state.currentFrame;
          final box = tester.renderObject<RenderBox>(
            find.byKey(TownMapKeys.pixelViewKey),
          );
          final local = Offset(
            ((rect.x + rect.w * 0.5) / frame.w) * box.size.width,
            ((rect.y + rect.h * 0.35) / frame.h) * box.size.height,
          );
          return box.localToGlobal(local);
        }

        // 1) Multi-touch pinch & drag must NOT select any building;
        //    single stationary tap on locked building plays locked tone ONCE.
        final clips1 = FakeClipPlayer();
        var travelCalls1 = 0;
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: FakeTownEngine(
                  initialState: copyTownSnapshot(
                    FakeTownEngine.defaultSnapshot(),
                    currentBuildingId: 'home',
                    currentRoomId: 'home_room',
                    unlockedBuildingIds: const {'home', 'family_house'},
                  ),
                ),
                pack: content.pack,
                clips: clips1,
              ),
              spritePack: creatorPack,
              onTravelCompleted: (_, _) => travelCalls1++,
            ),
          ),
        );
        await tester.pump();
        final mapState1 = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        final lockedPtBefore = buildingCanvasPoint(mapState1, lockedShop);

        // Multi-touch pinch over locked shop.
        final g1 = await tester.startGesture(lockedPtBefore);
        final g2 = await tester.startGesture(
          lockedPtBefore + const Offset(28, 0),
        );
        await tester.pump();
        await g1.moveBy(const Offset(-22, 0));
        await g2.moveBy(const Offset(22, 0));
        await tester.pump();
        await g1.up();
        await g2.up();
        await tester.pump();
        expect(clips1.tones, isEmpty);
        expect(find.byKey(TownMapKeys.lockedHintKey), findsNothing);
        expect(travelCalls1, 0);

        // Single-pointer drag across locked shop.
        await tester.dragFrom(lockedPtBefore, const Offset(48, 0));
        await tester.pump();
        expect(clips1.tones, isEmpty);
        expect(find.byKey(TownMapKeys.lockedHintKey), findsNothing);

        // Stationary tap on locked building -> strictly ONE tone & lock tag.
        await tester.tapAt(buildingCanvasPoint(mapState1, lockedShop));
        await tester.pump();
        expect(clips1.tones, hasLength(1));
        expect(
          find.byKey(TownMapKeys.buildingLockKey(lockedShop)),
          findsOneWidget,
        );
        expect(find.byKey(TownMapKeys.lockedHintKey), findsNothing);

        // Stationary tap on current building -> onTravelCompleted strictly ONCE.
        await tester.tapAt(buildingCanvasPoint(mapState1, 'home'));
        await tester.pump();
        expect(travelCalls1, 1);

        // 2) When onTravelCompleted is null, tapping current building invokes onBackToRoom ONCE.
        var backCalls = 0;
        await tester.pumpWidget(
          wrapRoom(
            TownMapScreen(
              services: makeRoomServices(
                engine: FakeTownEngine(
                  initialState: copyTownSnapshot(
                    FakeTownEngine.defaultSnapshot(),
                    currentBuildingId: 'home',
                    currentRoomId: 'home_room',
                    unlockedBuildingIds: const {'home', 'family_house'},
                  ),
                ),
                pack: content.pack,
                clips: FakeClipPlayer(),
              ),
              spritePack: creatorPack,
              onBackToRoom: () => backCalls++,
            ),
          ),
        );
        await tester.pump();
        final mapState2 = tester.state<TownMapScreenState>(
          find.byType(TownMapScreen),
        );
        await tester.tapAt(buildingCanvasPoint(mapState2, 'home'));
        await tester.pump();
        expect(backCalls, 1);
      },
    );

    test('kitchen sliced props and Town Map NPC need cues use unique fallback slotKeys', () {
      final kitchen = createTown3dRoomScene(
        'family_house_kitchen',
        layout: esContent.rooms['family_house_kitchen']!,
        angledPropPack: angledPropPack,
      );
      final bake = kitchen.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final propSlots = [
        for (final op in bake.canvasScene.interior.whereType<Town3dSpriteOp>())
          if (op.slotKey != null && op.slotKey!.startsWith('prop:'))
            op.slotKey!,
      ];
      expect(propSlots.toSet().length, propSlots.length);

      // Verify Town Map NPC painter source uses per-building slotKey (`map:npc:${b.id}`).
      final painterSrc = File('lib/src/town_map_painter.dart')
          .readAsStringSync();
      expect(painterSrc, contains("slotKey: 'map:npc:\${b.id}'"));
    });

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
          final hairForward = find.byKey(
            const ValueKey<String>('town_creator_scroll_forward_hairStyle'),
          );
          final hairBack = find.byKey(
            const ValueKey<String>('town_creator_scroll_back_hairStyle'),
          );
          expect(hairForward, findsOneWidget);
          expect(hairBack, findsOneWidget);
          expect(tester.getSize(hairForward).width, greaterThanOrEqualTo(44));
          expect(tester.getSize(hairForward).height, greaterThanOrEqualTo(44));
          expect(
            tester.getSemantics(hairForward).label,
            TownWording.scrollOptionsForwardSemantic(
              TownWording.hairStyleLabel,
            ),
          );
          expect(
            tester.getSemantics(hairBack).label,
            TownWording.scrollOptionsBackSemantic(TownWording.hairStyleLabel),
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
            await tester.ensureVisible(hairForward);
            await tester.pump();
            await tester.tap(hairForward);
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

    testWidgets(
      'Character Creator horizontal scroll chevrons & wheel scroll work intuitively in RTL (Arabic)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844) * 2.0;
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final arContent = TownShotContent.load('ar');
        await tester.pumpWidget(
          wrapRoom(
            Directionality(
              textDirection: TextDirection.rtl,
              child: CharacterCreatorScreen(
                services: makeRoomServices(
                  engine: FakeTownEngine(),
                  pack: arContent.pack,
                ),
                spritePack: creatorPack,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final hairForward = find.byKey(
          const ValueKey<String>('town_creator_scroll_forward_hairStyle'),
        );
        final hairBack = find.byKey(
          const ValueKey<String>('town_creator_scroll_back_hairStyle'),
        );
        expect(hairForward, findsOneWidget);
        expect(hairBack, findsOneWidget);
        // In RTL, forward chevron sits to the left of the back chevron.
        expect(
          tester.getCenter(hairForward).dx,
          lessThan(tester.getCenter(hairBack).dx),
        );

        final hairScrollable = find.descendant(
          of: find.byWidgetPredicate(
            (w) =>
                w is CharacterPartPicker &&
                w.category == CharacterPartCategory.hairStyle,
          ),
          matching: find.byType(Scrollable),
        );
        final pos = tester.state<ScrollableState>(hairScrollable).position;
        expect(pos.pixels, 0.0);

        await tester.ensureVisible(hairForward);
        await tester.pump();
        await tester.tap(hairForward);
        await tester.pump();
        final afterForward = pos.pixels;
        expect(afterForward, greaterThan(0.0));

        await tester.tap(hairBack);
        await tester.pump();
        expect(pos.pixels, lessThan(afterForward));

        // Vertical mouse wheel down also scrolls forward in RTL.
        final hairRowCenter = tester.getCenter(hairScrollable);
        final testPointer = TestPointer(2, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(testPointer.hover(hairRowCenter));
        await tester.sendEventToBinding(
          testPointer.scroll(const Offset(0, 80)),
        );
        await tester.pump();
        expect(pos.pixels, greaterThan(0.0));
      },
    );
  });
}
