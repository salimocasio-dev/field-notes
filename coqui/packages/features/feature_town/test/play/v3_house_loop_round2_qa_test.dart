import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/room/room_hand_badge.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/specs/kitchen.dart';
import 'package:feature_town/src/rooms/specs/patio.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_fx.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../repo_root.dart';
import '../room_audio_channel_fakes.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';

Language _prSpanishLanguage() => Language(
  code: 'es-PR',
  englishName: Language.spanish.englishName,
  nativeName: Language.spanish.nativeName,
  recognitionLocale: 'es-PR',
  direction: Language.spanish.direction,
  script: Language.spanish.script,
  partnerName: Language.spanish.partnerName,
  callAgentId: Language.spanish.callAgentId,
  micWords: Language.spanish.micWords,
  tabNames: Language.spanish.tabNames,
  a11yWords: Language.spanish.a11yWords,
);

FakeTownPack _loadFullV3EsPack({Language? language}) {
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
  return FakeTownPack(
    language: language ?? Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: [
      for (final r in rawRules)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ],
    signs: signs,
  );
}

FakeTownEngine _makeHouseEngine({required String roomId}) {
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: CefrLevel.a1,
      money: 25,
      appearance: CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds: const {'family_house', 'town_square'},
    ),
    onDispatch: (cmd, eng) {
      if (cmd case TravelTo(:final buildingId, :final roomId)) {
        eng.emitSnapshot(
          copyTownSnapshot(
            eng.state,
            currentBuildingId: buildingId,
            currentRoomId: roomId ?? eng.state.currentRoomId,
          ),
        );
        return TownTravelledEvent(
          fromBuildingId: eng.state.currentBuildingId,
          toBuildingId: buildingId,
          roomId: roomId ?? eng.state.currentRoomId ?? '',
        );
      }
      return const TownNoOpEvent();
    },
  );
}

final class _FakeTownProgressStore extends FakeProgressStore
    implements TownProgressStore {
  _FakeTownProgressStore({required super.clock});

  final Set<String> metWords = <String>{};
  final Set<String> recheckWords = <String>{};

  @override
  bool isMet(String w) => metWords.contains(w);

  @override
  bool needsSessionRecheck(String w) => recheckWords.contains(w);

  @override
  void markMet(String w) {
    if (metWords.add(w)) {
      recheckWords.add(w);
      put(WordRecord(w: w, primera: clock.nowMs()));
    }
  }

  @override
  bool isFullyLearned(String w) => (word(w)?.mouth.bien ?? 0) > 0;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {}

  @override
  List<String> due(Skill skill, {int? at}) => const [];

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    final t = clock.nowMs();
    final rec = word(w) ?? WordRecord(w: w, primera: t);
    final sr = rec.of(skill);
    sr.n++;
    sr.ultima = t;
    if (ok) {
      sr.bien++;
      sr.fallos = 0;
      sr.etapa = math.max(sr.etapa, intro ? 1 : 2);
    } else {
      sr.fallos++;
    }
    put(rec);
    return sr;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTownPack v3Pack;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownWorldSpritePack world;
  late TownPointPack pointPack;
  late TownAngledPropPack angledPack;

  setUpAll(() async {
    v3Pack = _loadFullV3EsPack();
    creators = await CreatorSpritePack.load();
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    world = await TownWorldSpritePack.load();
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledPack = await TownAngledPropPack.load();
  });

  RoomScriptHost makeDirectHost({
    required String roomId,
    required FamilyHouseState init,
    required _FakeTownProgressStore progress,
    required FakeClock clock,
    required List<RoomLine> lines,
    void Function(Map<String, Object?>)? onPersist,
    void Function(String)? onEnterDoor,
  }) {
    final save = HouseLoopSave(questNumber: init.quest)
      ..scriptState.addAll(init.toJson());
    return RoomScriptHost(
      script: FamilyHouseScript(roomId: roomId, pack: v3Pack),
      pack: v3Pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(0)),
      worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
      onLines: lines.addAll,
      onPersist: onPersist ?? (_) {},
      onEnterDoor: onEnterDoor,
      progress: progress,
      clock: clock,
    )..enter();
  }

  Future<FakeKeyValueStore> makeHouseStore({
    required String roomId,
    required FamilyHouseState state,
    bool? quietMode,
  }) async {
    final store = FakeKeyValueStore();
    final save = HouseLoopSave(questNumber: state.quest)
      ..scriptState.addAll(state.toJson());
    await store.write(
      TownSaveStore.saveKey,
      jsonEncode(
        TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'family_house',
          currentRoomId: roomId,
          money: 25,
          slumpLevel: 0,
          appearance: CreatorCatalog.defaultKidAppearance,
          worldFlags: {HouseLoopSave.worldFlagKey: save.toJson()},
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-12-09',
        ).toJson(),
      ),
    );
    if (quietMode != null) {
      await TownSaveStore.persistQuietMode(store, quietMode);
    }
    return store;
  }

  Future<TownRoomScreenState> pumpHouseRoom(
    WidgetTester tester, {
    required String roomId,
    required FakeKeyValueStore store,
    FakeClock? clock,
    ControlledClipPlayer? clips,
    _FakeTownProgressStore? progress,
    Size surfaceSize = const Size(390, 844),
    bool reduceMotion = true,
    VoidCallback? onOpenMap,
  }) async {
    tester.view.physicalSize = surfaceSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final clk = clock ?? FakeClock(1000000);
    final prog = progress ?? _FakeTownProgressStore(clock: clk);
    final engine = _makeHouseEngine(roomId: roomId);
    final base = fakeServices(
      clips: clips ?? ControlledClipPlayer(),
      progress: prog,
      clock: clk,
      reduceMotion: reduceMotion,
    );
    final services = Services(
      progress: prog,
      course: base.course,
      clips: base.clips,
      speech: base.speech,
      call: base.call,
      nav: base.nav,
      clock: clk,
      rng: base.rng,
      haptics: base.haptics,
      info: base.info,
      pictures: base.pictures,
      dictionary: base.dictionary,
      storage: (space) =>
          space == TownSaveStore.storageSpace ? store : base.storage(space),
      reduceMotion: reduceMotion,
      entitlements: base.entitlements,
      progressStores: base.progressStores,
      availableCourses: base.availableCourses,
      townEngine: engine,
      townPack: v3Pack,
    );
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          services: services,
          spritePack: creators,
          angledSpritePack: angledCreators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledPack,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: onOpenMap ?? () {},
        ),
        surfaceSize: surfaceSize,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    return tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  }

  Future<void> settleAudio(
    WidgetTester tester,
    ControlledClipPlayer clips, {
    int rounds = 4,
  }) async {
    for (var i = 0; i < rounds; i++) {
      clips.finishAll();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  group('1. Q09 banana dead-end (P0)', () {
    testWidgets(
      'tapping handBadgeKey during q9EatGuineo eats the banana and advances to q9SayNo',
      (tester) async {
        final s = FamilyHouseState()
          ..quest = 9
          ..step = FamilyHouseStep.q9EatGuineo
          ..heldItemId = 'item_banana'
          ..kitchenGuineo = 'held';
        final store = await makeHouseStore(
          roomId: FamilyHouseBeats.kitchenRoomId,
          state: s,
        );
        final clips = ControlledClipPlayer();
        final state = await pumpHouseRoom(
          tester,
          roomId: FamilyHouseBeats.kitchenRoomId,
          store: store,
          clips: clips,
        );
        await settleAudio(tester, clips);

        final badge = find.byKey(TownRoomKeys.handBadgeKey);
        expect(badge, findsOneWidget);
        await tester.tap(badge);
        await tester.pump();
        await settleAudio(tester, clips);

        final host = state.parts.session.roomHost!;
        expect(
          host.houseSave.scriptState['step'],
          FamilyHouseStep.q9SayNo.name,
        );
        expect(host.script.heldItem, isNull);
      },
    );

    test('RoomTapRouter.classify with preferSelfTap returns RoomTapSelf over kitchen table', () {
      final kitchenLayout = v3Pack.rooms[FamilyHouseBeats.kitchenRoomId]!;
      final bundle = TownRoomVisualBundle.build(
        layout: kitchenLayout,
        pack: v3Pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledPack,
      );
      final scene = bundle.scene3d! as Town3dSpecRoomScene;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final table = bake.hitTargets.firstWhere(
        (t) => t.touchAreaId == 'ta_fh_kitchen_table',
      );
      final kidLayout = familyHouseKitchen3dSpec.floorSpace.toLayout(
        table.worldCenter.x,
        table.worldCenter.y,
      );
      final kidScreen = bake.projectFloor(kidLayout.x, kidLayout.y);
      final tapPx = kidScreen.x.round();
      final tapPy = (kidScreen.y - 36).round();
      final preferTrue = RoomTapRouter.classify(
        bundle: bundle,
        dx: tapPx,
        dy: tapPy,
        cam: [0, 0, bake.engine.W, bake.engine.H],
        frameW: bake.engine.W,
        frameH: bake.engine.H,
        corner: TownRoomCorner.se,
        block: TownTimeBlock.morning,
        npcDrawn: const {},
        npcHitRects: const {},
        listeningOptionIds: null,
        targets: null,
        holdingThing: true,
        kidPos: kidLayout,
        isHome: true,
        homeItemStates: const {},
        preferSelfTap: true,
      );
      expect(preferTrue, isA<RoomTapSelf>());

      final preferFalse = RoomTapRouter.classify(
        bundle: bundle,
        dx: tapPx,
        dy: tapPy,
        cam: [0, 0, bake.engine.W, bake.engine.H],
        frameW: bake.engine.W,
        frameH: bake.engine.H,
        corner: TownRoomCorner.se,
        block: TownTimeBlock.morning,
        npcDrawn: const {},
        npcHitRects: const {},
        listeningOptionIds: null,
        targets: null,
        holdingThing: true,
        kidPos: kidLayout,
        isHome: true,
        homeItemStates: const {},
        preferSelfTap: false,
      );
      expect(preferFalse, isNot(isA<RoomTapSelf>()));
    });

    testWidgets(
      'RoomHandBadge centers PixelView inside the 44x44 disc rather than pinning top-left',
      (tester) async {
        final px = Uint32List(16 * 16)..fillRange(0, 16 * 16, 0xFFFFD84D);
        await tester.pumpWidget(
          wrapRoom(
            Center(
              child: RoomHandBadge(
                held: const HeldItemView(
                  id: 'held_banana',
                  itemId: 'item_banana',
                ),
                pack: v3Pack,
                sprite: Sprite(16, 16, px),
                glowing: true,
                onDrink: () {},
                onTapBadge: () {},
              ),
            ),
          ),
        );
        final discRect = tester.getRect(find.byKey(TownRoomKeys.handBadgeKey));
        final pixelRect = tester.getRect(find.byType(PixelView));
        expect(discRect.width, closeTo(44.0, 0.5));
        expect(discRect.height, closeTo(44.0, 0.5));
        expect(
          (pixelRect.center.dx - discRect.center.dx).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(
          (pixelRect.center.dy - discRect.center.dy).abs(),
          lessThanOrEqualTo(1.5),
        );
      },
    );
  });

  group('2. Q08 door trap & ta_fh_front_house glow box (P1)', () {
    test('tapping door_to_living during q8TapHouse completes q8TapHouse without entering living room', () {
      final s = FamilyHouseState()
        ..quest = 8
        ..step = FamilyHouseStep.q8TapHouse
        ..porchDoor = 'closed';
      final clk = FakeClock(100000);
      final prog = _FakeTownProgressStore(clock: clk);
      final lines = <RoomLine>[];
      var enteredLiving = false;
      final host = makeDirectHost(
        roomId: FamilyHouseBeats.frontRoomId,
        init: s,
        progress: prog,
        clock: clk,
        lines: lines,
        onEnterDoor: (doorId) {
          if (doorId == 'door_to_living') enteredLiving = true;
        },
      );
      addTearDown(host.dispose);

      expect(host.tapDoor('door_to_living'), isTrue);
      expect(enteredLiving, isFalse);
      expect(
        host.houseSave.scriptState['step'],
        FamilyHouseStep.q8CheckPuertaToca.name,
      );
      expect(prog.isMet(v3Pack.items['item_house']!.progressKey), isTrue);
    });

    test('ta_fh_front_house spans facade in SE/SW, is omitted in NW/NE, and yields to porch props', () {
      final frontLayout = v3Pack.rooms[FamilyHouseBeats.frontRoomId]!;
      final bundle = TownRoomVisualBundle.build(
        layout: frontLayout,
        pack: v3Pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledPack,
      );
      final scene = bundle.scene3d! as Town3dSpecRoomScene;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final house = bake.hitTargets.firstWhere(
        (t) => t.id == 'ta_fh_front_house',
      );
      final sr = house.screenRect(bake.engine.W, bake.engine.H);
      expect(sr.w, greaterThan(300));
      expect(sr.y, greaterThanOrEqualTo(0));

      for (final corner in const [TownRoomCorner.nw, TownRoomCorner.ne]) {
        final cutBake = scene.bakeFor(TownTimeBlock.morning, corner);
        expect(
          cutBake.hitTargets.where((t) => t.id == 'ta_fh_front_house'),
          isEmpty,
        );
      }

      final wallPt = bake.engine.project(-2.72, -2.75, 2.30);
      final wallHit = TownNpcPoses.hitPriority3dTarget(
        bundle,
        wallPt.sx,
        wallPt.sy,
        priorityHighlightTargetId: 'ta_fh_front_house',
        corner: TownRoomCorner.se,
        block: TownTimeBlock.morning,
        npcHitRects: const {},
        excludedTouchAreaIds: const {},
        propStates: const {},
        targets: null,
      );
      expect(wallHit?.id, 'ta_fh_front_house');

      final chair = bake.hitTargets.firstWhere(
        (t) => t.id == 'ta_fh_front_chair',
      );
      final cr = chair.screenRect(bake.engine.W, bake.engine.H);
      final chairPriority = TownNpcPoses.hitPriority3dTarget(
        bundle,
        cr.x + cr.w * 0.5,
        cr.y + cr.h * 0.25,
        priorityHighlightTargetId: 'ta_fh_front_house',
        corner: TownRoomCorner.se,
        block: TownTimeBlock.morning,
        npcHitRects: const {},
        excludedTouchAreaIds: const {},
        propStates: const {},
        targets: null,
      );
      expect(chairPriority, isNull);
    });
  });

  group('3. es-PR papá! / mamá! vocative gloss (P1)', () {
    test('resolves es-PR papá and mamá for both raw punctuated and quest-sheet stripped tokens', () {
      final prPack = _loadFullV3EsPack(language: _prSpanishLanguage());
      for (final pair in [
        (
          'papá!',
          'papá',
          '¡Buenos días, papá!',
          TownWording.prVocativePapaMeaning,
        ),
        (
          'mamá!',
          'mamá',
          '¡Buenos días, mamá!',
          TownWording.prVocativeMamaMeaning,
        ),
      ]) {
        final rawResolved = TownWordLookup.resolvePackWordGloss(
          pack: prPack,
          rawWord: pair.$1,
          fullSubtitle: pair.$3,
          wordIndex: 2,
          roomId: FamilyHouseBeats.frontRoomId,
          speakerId: 'mama',
        );
        expect(rawResolved?.meaning, pair.$4);

        final strippedResolved = TownWordLookup.resolvePackWordGloss(
          pack: prPack,
          rawWord: pair.$2,
          fullSubtitle: pair.$3,
          wordIndex: 2,
          roomId: FamilyHouseBeats.frontRoomId,
          speakerId: 'mama',
        );
        expect(strippedResolved?.meaning, pair.$4);
      }
    });
  });

  group('4. Top HUD handBadge & compact NocheMic (P1)', () {
    testWidgets(
      'handBadgeKey renders in top HUD and NocheMic stays <= 80px on 390x844 and 375x667',
      (tester) async {
        for (final size in const [Size(390, 844), Size(375, 667)]) {
          final s = FamilyHouseState()
            ..quest = 9
            ..step = FamilyHouseStep.q9SayNo
            ..heldItemId = 'item_water';
          final store = await makeHouseStore(
            roomId: FamilyHouseBeats.kitchenRoomId,
            state: s,
          );
          final clips = ControlledClipPlayer();
          await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.kitchenRoomId,
            store: store,
            clips: clips,
            surfaceSize: size,
            reduceMotion: false,
          );
          await settleAudio(tester, clips);

          final badgeRect = tester.getRect(
            find.byKey(TownRoomKeys.handBadgeKey),
          );
          expect(
            badgeRect.bottom,
            lessThan(size.height * 0.5),
            reason: 'handBadge climbed out of top HUD on $size',
          );
          expect(
            find.descendant(
              of: find.byType(TownSubtitleBar),
              matching: find.byKey(TownRoomKeys.handBadgeKey),
            ),
            findsNothing,
          );

          final micDisc = tester.getRect(
            find.byKey(const ValueKey<String>('noche_mic_disc')),
          );
          expect(
            micDisc.height,
            lessThanOrEqualTo(80.0),
            reason: 'NocheMic exceeded 80px on $size (h=${micDisc.height})',
          );
        }
      },
    );

    testWidgets(
      'held drink pill and handBadge stack below TownRoomTitlePlate without overlap on 390x844 and 375x667',
      (tester) async {
        for (final size in const [Size(390, 844), Size(375, 667)]) {
          final s = FamilyHouseState()
            ..quest = 6
            ..step = FamilyHouseStep.q6NeedThirstWater
            ..setHeld(
              itemId: 'item_water',
              propId: 'porch_water_glass_full',
              liquidId: 'water',
              canDrink: true,
            );
          final store = await makeHouseStore(
            roomId: FamilyHouseBeats.frontRoomId,
            state: s,
          );
          final clips = ControlledClipPlayer();
          await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.frontRoomId,
            store: store,
            clips: clips,
            surfaceSize: size,
            reduceMotion: false,
          );
          await settleAudio(tester, clips);

          final titleFinder = find.byType(TownRoomTitlePlate);
          final drinkFinder = find.byKey(TownRoomKeys.heldDrinkActionKey);
          final badgeFinder = find.byKey(TownRoomKeys.handBadgeKey);
          expect(titleFinder, findsOneWidget);
          expect(drinkFinder, findsOneWidget);
          expect(badgeFinder, findsOneWidget);

          final titleRect = tester.getRect(titleFinder);
          final drinkRect = tester.getRect(drinkFinder);
          final badgeRect = tester.getRect(badgeFinder);
          expect(
            !drinkRect.overlaps(titleRect),
            isTrue,
            reason: 'Drink pill overlapped TownRoomTitlePlate on $size',
          );
          expect(
            !badgeRect.overlaps(titleRect),
            isTrue,
            reason: 'handBadge overlapped TownRoomTitlePlate on $size',
          );
          expect(
            drinkRect.bottom,
            lessThan(size.height * 0.5),
            reason: 'Drink pill escaped upper half on $size',
          );
          expect(
            badgeRect.bottom,
            lessThan(size.height * 0.5),
            reason: 'handBadge escaped upper half on $size',
          );
        }
      },
    );
  });

  group('5. Q15 (q14CheckSilla) right-hand porch chair (P1)', () {
    test('SE corner hitTest on both ta_fh_front_chair and ta_fh_front_chair_2 resolves to item_chair', () {
      final frontLayout = v3Pack.rooms[FamilyHouseBeats.frontRoomId]!;
      final bundle = TownRoomVisualBundle.build(
        layout: frontLayout,
        pack: v3Pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledPack,
      );
      final scene = bundle.scene3d! as Town3dSpecRoomScene;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      for (final chairId in ['ta_fh_front_chair', 'ta_fh_front_chair_2']) {
        final target = bake.hitTargets.firstWhere((t) => t.id == chairId);
        final r = target.screenRect(bake.engine.W, bake.engine.H);
        for (final sample in [
          (r.x + r.w * 0.5, r.y + r.h * 0.30),
          (r.x + r.w * 0.5, r.y + r.h * 0.50),
          (r.x + r.w * 0.5, r.y + r.h * 0.72),
        ]) {
          final hit = bake.hitTest(sample.$1, sample.$2);
          expect(
            hit?.itemId,
            'item_chair',
            reason: '$chairId at (${sample.$1}, ${sample.$2}) hit ${hit?.id}',
          );
          expect(hit?.id, isNot('porch_side_table'));
        }
      }
    });
  });

  group(
    '6. 10s SRS check timer, gloss pause, etapa>=2, & no premature No no',
    () {
      test('TownMotion.inRoomCheckDelay is 10s and q14CheckCasa timeout plays q14_14_4_u1', () {
        expect(TownMotion.inRoomCheckDelay, const Duration(seconds: 10));

        final s = FamilyHouseState()
          ..quest = 14
          ..step = FamilyHouseStep.q14CheckCasa;
        final lines = <RoomLine>[];
        final clk = FakeClock(100000);
        final prog = _FakeTownProgressStore(clock: clk);
        prog.markMet(v3Pack.items['item_house']!.progressKey);
        final host = makeDirectHost(
          roomId: FamilyHouseBeats.frontRoomId,
          init: s,
          progress: prog,
          clock: clk,
          lines: lines,
        );
        addTearDown(host.dispose);

        host.checkTimeout();
        expect(lines.last.lineKey, 'q14_14_4_u1');
        expect(
          lines.any((l) => l.lineKey == 'q14_14_4_if_wrong_prop'),
          isFalse,
        );
      });

      testWidgets(
        'answering check at 7s raises etapa >= 2, and word-meaning popup pauses 10s timer',
        (tester) async {
          final houseKey = v3Pack.items['item_house']!.progressKey;
          final clk = FakeClock(100000);
          final prog = _FakeTownProgressStore(clock: clk)..markMet(houseKey);
          final s = FamilyHouseState()
            ..quest = 14
            ..step = FamilyHouseStep.q14CheckCasa;
          final store = await makeHouseStore(
            roomId: FamilyHouseBeats.frontRoomId,
            state: s,
          );
          final clips = ControlledClipPlayer();
          final state = await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.frontRoomId,
            store: store,
            clock: clk,
            clips: clips,
            progress: prog,
          );
          await settleAudio(tester, clips);

          // Open word-meaning popup: 10s timer is paused past 12s -> no fallo.
          final wordFinder = find.byType(RoomCaptionWord).first;
          await tester.tap(wordFinder);
          await tester.pump();
          expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);

          await tester.pump(const Duration(seconds: 12));
          expect(prog.word(houseKey)!.ear.fallos, 0);
          expect(
            state.parts.session.roomHost!.houseSave.scriptState['helpShown'],
            isFalse,
          );

          // Close popup: timer resumes cleanly; answering at 7s succeeds & raises etapa >= 2.
          await tester.tapAt(const Offset(10, 200));
          await tester.pump();
          expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsNothing);

          await tester.pump(const Duration(seconds: 7));
          expect(prog.word(houseKey)!.ear.fallos, 0);
          expect(
            state.parts.session.roomHost!.houseSave.scriptState['helpShown'],
            isFalse,
          );
          expect(
            state.parts.session.roomHost!.tapProp('ta_fh_front_house'),
            isTrue,
          );
          expect(prog.word(houseKey)!.ear.etapa, greaterThanOrEqualTo(2));

          // Fresh q14CheckCasa: after closing popup and pumping full 10s delay,
          // check timer DOES fire (helpShown == true, fallos == 1).
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();

          final clk2 = FakeClock(200000);
          final prog2 = _FakeTownProgressStore(clock: clk2)..markMet(houseKey);
          final store2 = await makeHouseStore(
            roomId: FamilyHouseBeats.frontRoomId,
            state: FamilyHouseState()
              ..quest = 14
              ..step = FamilyHouseStep.q14CheckCasa,
          );
          final clips2 = ControlledClipPlayer();
          final state2 = await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.frontRoomId,
            store: store2,
            clock: clk2,
            clips: clips2,
            progress: prog2,
          );
          await settleAudio(tester, clips2);

          await tester.tap(find.byType(RoomCaptionWord).first);
          await tester.pump();
          expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);

          await tester.pump(const Duration(seconds: 12));
          expect(prog2.word(houseKey)!.ear.fallos, 0);
          expect(
            state2.parts.session.roomHost!.houseSave.scriptState['helpShown'],
            isFalse,
          );

          await tester.tapAt(const Offset(10, 200));
          await tester.pump();
          expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsNothing);

          await tester.pump(
            TownMotion.inRoomCheckDelay + const Duration(milliseconds: 50),
          );
          expect(
            state2.parts.session.roomHost!.houseSave.scriptState['helpShown'],
            isTrue,
          );
          expect(prog2.word(houseKey)!.ear.fallos, 1);
        },
      );
    },
  );

  group('7. 2-arm pointing sprite (P2)', () {
    test('applyPointingPoseToSpriteCopy suppresses pointing-side hanging arm and draws gap-free arm', () {
      final mama = v3Pack.npcs['mama']!;
      final base = TownRoomArt.composeNpcSprite8(
        spritePack: angledCreators,
        appearance: mama.appearance,
        frameIndex: 0,
        direction: CharacterDirection8.front,
        pose: TownNpcPose.idle,
      );
      final pointed = TownNpcPoses.applyPointingPoseToSpriteCopy(
        Uint32List.fromList(base.px),
        appearance: mama.appearance,
        w: base.w,
        h: base.h,
        pointAngleRad: 0.0,
      );
      var minY = base.h;
      var maxY = -1;
      var maxX = -1;
      for (var y = 0; y < base.h; y++) {
        for (var x = 0; x < base.w; x++) {
          if ((base.px[y * base.w + x] >>> 24) != 0) {
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
            if (x > maxX) maxX = x;
          }
        }
      }
      final bodyH = maxY - minY + 1;
      final lowerHangTop = minY + (bodyH * 0.56).round();
      final lowerHangBot = minY + (bodyH * 0.72).round();
      var baseRightHang = 0;
      var pointedRightHang = 0;
      for (var y = lowerHangTop; y <= lowerHangBot; y++) {
        for (var x = maxX - 3; x <= maxX; x++) {
          if ((base.px[y * base.w + x] >>> 24) != 0) baseRightHang++;
          if ((pointed.px[y * pointed.w + x] >>> 24) != 0) {
            pointedRightHang++;
          }
        }
      }
      expect(baseRightHang, greaterThan(0));
      expect(pointedRightHang, lessThan(baseRightHang));

      var extendedFill = 0;
      for (var y = minY; y <= maxY; y++) {
        for (var x = maxX + 1; x < pointed.w; x++) {
          final p = pointed.px[y * pointed.w + x];
          if ((p >>> 24) != 0 && p != TownRoomArt.outline) extendedFill++;
        }
      }
      expect(extendedFill, greaterThan(10));
    });
  });

  group('8. Papi window facing (P2)', () {
    test('composeWindowGuest renders front-facing Papi with visible skin pixels', () {
      final frontLayout = v3Pack.rooms[FamilyHouseBeats.frontRoomId]!;
      final bundle = TownRoomVisualBundle.build(
        layout: frontLayout,
        pack: v3Pack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledPack,
      );
      final scene = bundle.scene3d! as Town3dSpecRoomScene;
      final bake = scene.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final clk = FakeClock(100000);
      final prog = _FakeTownProgressStore(clock: clk);
      final host = makeDirectHost(
        roomId: FamilyHouseBeats.frontRoomId,
        init: FamilyHouseState()
          ..quest = 8
          ..step = FamilyHouseStep.q8CheckHolaPapi
          ..porchDoor = 'closed'
          ..papaAt = 'at_window',
        progress: prog,
        clock: clk,
        lines: <RoomLine>[],
      );
      addTearDown(host.dispose);

      final guestSprite = TownNpcPoses.composeWindowGuest(
        scene3d: scene,
        bake: bake,
        pack: v3Pack,
        roomScript: host.script,
        activeFlags: const {'window_guest_papa', 'shutters_open'},
        corner: TownRoomCorner.se,
        animTick: 0,
        light: TownLight.of(TownTimeBlock.morning),
        useAngled3d: true,
        spritePack: creators,
        angledSpritePack: angledCreators,
        npcHitRects: <String, TownPicRect>{},
        propStates: const {'porch_shutters': 'open'},
        forceWindowGuest: true,
      );
      expect(guestSprite, isNotNull);

      // Papi's front-facing sprite renders visible warm face skin pixels in the
      // upper head bust, whereas his rear-facing back pose shows dark hair.
      final papa = v3Pack.npcs['papa']!;
      final backRef = TownRoomFx.lit(
        TownRoomFx.cropAndSmoothScale(
          TownRoomArt.composeNpcSprite8(
            spritePack: angledCreators,
            appearance: papa.appearance,
            frameIndex: 0,
            direction: CharacterDirection8.back,
            pose: TownNpcPose.idle,
          ),
          'test_papa_back',
          factor: 1.0,
        ),
        TownLight.of(TownTimeBlock.morning),
      );
      int countFaceSkinPixels(Sprite s) {
        var count = 0;
        final x0 = (s.w * 0.30).floor();
        final x1 = (s.w * 0.70).ceil();
        final y0 = (s.h * 0.14).floor();
        final y1 = (s.h * 0.34).ceil();
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final c = s.px[y * s.w + x];
            if ((c >>> 24) == 0) continue;
            final r = c & 0xFF;
            final g = (c >> 8) & 0xFF;
            final b = (c >> 16) & 0xFF;
            if (r > 140 && g > 95 && r - b >= 28) count++;
          }
        }
        return count;
      }

      final guestSkin = countFaceSkinPixels(guestSprite!);
      final backSkin = countFaceSkinPixels(backRef);
      expect(guestSkin, greaterThan(40));
      expect(guestSkin, greaterThan(backSkin * 2));
    });
  });

  group('9. Sofía appearance & patio spot (P2)', () {
    test('hermana spot clears patio obstacles & Sofía angled sprite differs from default boy', () {
      final spot = familyHousePatioSafeSpots['hermana']!;
      final wSpot = familyHousePatioFloorSpace.toWorld(spot.x, spot.y);
      for (final ob in familyHousePatio3dSpec.obstacles) {
        final inside =
            wSpot.x >= ob.minWx &&
            wSpot.x <= ob.maxWx &&
            wSpot.y >= ob.minWy &&
            wSpot.y <= ob.maxWy;
        expect(inside, isFalse, reason: 'hermana spot overlaps ${ob.id}');
      }

      final hermana = v3Pack.npcs['hermana']!;
      expect(hermana.appearance.hairId, 'hair_ponytail');
      Sprite composeFor(TownNpc npc) => TownNpcPoses.composeRoomNpcSprite(
        npc: npc,
        npcStageView: null,
        isCompanion: false,
        isGuest: false,
        companionPose: TownNpcPose.idle,
        companionWarmReaction: false,
        companionDirection: CreatorDirection.front,
        companionWorldYaw: null,
        npcWorldYaws: const {},
        isBackTurned: false,
        npcSeat: null,
        npcFrameIdx: 0,
        useAngled3d: true,
        scene3d: null,
        bake3d: null,
        corner: TownRoomCorner.se,
        clampedPlayer: familyHousePatioSafeSpots['spawn']!,
        initialSpot: spot,
        spritePack: creators,
        angledSpritePack: angledCreators,
        guidedTargetItemId: null,
        guidedDoorwayId: null,
        playerRect3d: null,
        npcHitRects: const {},
        rect2d: (_) => null,
      );

      final sofiaSprite = composeFor(hermana);
      final boySprite = composeFor(
        TownNpc(
          id: 'boy_ref',
          name: 'Boy',
          role: 'kid',
          appearance: CreatorCatalog.defaultKidAppearance,
        ),
      );
      expect(sofiaSprite.px.length, boySprite.px.length);
      var diffs = 0;
      for (var i = 0; i < sofiaSprite.px.length; i++) {
        if (sofiaSprite.px[i] != boySprite.px[i]) diffs++;
      }
      expect(diffs, greaterThan(50));
    });
  });

  group('10. Spurious cyan boxes (P2)', () {
    test('resolveActiveSoftOutlineTargetIds is empty for q9EatGuineo in kitchen and non-empty for scripted drops', () {
      final clk = FakeClock(100000);
      final prog = _FakeTownProgressStore(clock: clk);
      final eatHost = makeDirectHost(
        roomId: FamilyHouseBeats.kitchenRoomId,
        init: FamilyHouseState()
          ..quest = 9
          ..step = FamilyHouseStep.q9EatGuineo
          ..heldItemId = 'item_banana'
          ..kitchenGuineo = 'held',
        progress: prog,
        clock: clk,
        lines: <RoomLine>[],
      );
      addTearDown(eatHost.dispose);
      expect(
        RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
          script: eatHost.script,
          heldItemId: 'item_banana',
          roomId: FamilyHouseBeats.kitchenRoomId,
          presentNpcIds: const {'mama', 'abuela'},
          checkDelayElapsed: true,
        ),
        isEmpty,
      );

      final givePapaHost = makeDirectHost(
        roomId: FamilyHouseBeats.livingRoomId,
        init: FamilyHouseState()
          ..quest = 10
          ..step = FamilyHouseStep.q10GivePapaGuineo
          ..heldItemId = 'item_banana',
        progress: prog,
        clock: clk,
        lines: <RoomLine>[],
      );
      addTearDown(givePapaHost.dispose);
      expect(
        RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
          script: givePapaHost.script,
          heldItemId: 'item_banana',
          roomId: FamilyHouseBeats.livingRoomId,
          presentNpcIds: const {'mama', 'papa'},
          checkDelayElapsed: true,
        ),
        contains('papa'),
      );

      expect(
        RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
          script: null,
          heldItemId: 'item_banana',
          roomId: FamilyHouseBeats.kitchenRoomId,
          presentNpcIds: const {'mama', 'abuela'},
          checkDelayElapsed: true,
        ),
        isNotEmpty,
      );
    });
  });

  group(
    '11. Living El patio pill, floor plan, Q12 Papi, bubble offset, & Q15 cue',
    () {
      testWidgets(
        'HouseFloorPlan renders La cocina without ellipsis truncation at 375px width',
        (tester) async {
          final s = FamilyHouseState()
            ..quest = 9
            ..step = FamilyHouseStep.q9SayNo;
          final store = await makeHouseStore(
            roomId: FamilyHouseBeats.kitchenRoomId,
            state: s,
          );
          final clips = ControlledClipPlayer();
          await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.kitchenRoomId,
            store: store,
            clips: clips,
            surfaceSize: const Size(375, 667),
          );
          await settleAudio(tester, clips);

          await tester.tap(find.byKey(TownRoomKeys.roomTitlePlateKey));
          await tester.pump();
          expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsOneWidget);

          final cocinaFinder = find.text('La cocina');
          expect(cocinaFinder, findsOneWidget);
          final textWidget = tester.widget<Text>(cocinaFinder);
          expect(textWidget.softWrap, isFalse);
          expect(textWidget.maxLines, 1);
          final fitParent = find.ancestor(
            of: cocinaFinder,
            matching: find.byType(FittedBox),
          );
          expect(fitParent, findsOneWidget);
        },
      );

      test('completing q11NeedMessy moves papaLivingSpot to papa_sofa_spot before q11SitKidChair', () {
        final clk = FakeClock(100000);
        final prog = _FakeTownProgressStore(clock: clk);
        final host = makeDirectHost(
          roomId: FamilyHouseBeats.livingRoomId,
          init: FamilyHouseState()
            ..quest = 11
            ..step = FamilyHouseStep.q11NeedMessy
            ..livingEmptyGlass = 'on_sofa',
          progress: prog,
          clock: clk,
          lines: <RoomLine>[],
        );
        addTearDown(host.dispose);

        expect(host.tapProp('living_empty_glass'), isTrue);
        expect(host.tapProp('ta_fh_living_table'), isTrue);
        expect(
          host.houseSave.scriptState['step'],
          FamilyHouseStep.q11SitKidChair.name,
        );
        expect(host.houseSave.scriptState['papaLivingSpot'], 'papa_sofa_spot');
      });

      testWidgets(
        'word bubble shifts upward when speech bubbles are shown on TownRoomScreen',
        (tester) async {
          final s = FamilyHouseState()
            ..quest = 3
            ..step = FamilyHouseStep.q3SayDeNada1
            ..bubblesForced = true;
          final store = await makeHouseStore(
            roomId: FamilyHouseBeats.frontRoomId,
            state: s,
          );
          final clips = ControlledClipPlayer();
          await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.frontRoomId,
            store: store,
            clips: clips,
          );
          await settleAudio(tester, clips);

          expect(
            find.byKey(TownRoomKeys.scriptSpeechBubblesKey),
            findsOneWidget,
          );
          final wordFinder = find.byType(RoomCaptionWord).first;
          final wordRect = tester.getRect(wordFinder);
          await tester.tap(wordFinder);
          await tester.pump();
          final bubbleWidget = tester.widget<TownWordMeaningBubble>(
            find.byType(TownWordMeaningBubble),
          );
          final bubbleRect = tester.getRect(
            find.byKey(TownWordMeaningBubble.bubbleKey),
          );
          final scriptChoicesRect = tester.getRect(
            find.byKey(TownRoomKeys.scriptSpeechBubblesKey),
          );
          expect(bubbleWidget.anchor.top, closeTo(wordRect.top - 56.0, 1.0));
          expect(bubbleRect.top, lessThan(scriptChoicesRect.top));
        },
      );

      testWidgets(
        'RoomBedtimeDimOverlay renders closing card and invokes onReturnToMap',
        (tester) async {
          var returned = false;
          await tester.pumpWidget(
            wrapRoom(
              Stack(
                children: [
                  RoomBedtimeDimOverlay(onReturnToMap: () => returned = true),
                ],
              ),
            ),
          );
          expect(find.byKey(TownRoomKeys.bedtimeDimOverlayKey), findsOneWidget);
          expect(find.text(TownWording.bedtimeDoneTitle), findsOneWidget);
          expect(find.text(TownWording.bedtimeDoneSubtitle), findsOneWidget);
          final btn = find.text(TownWording.returnToMapButton);
          expect(btn, findsOneWidget);
          await tester.tap(btn);
          await tester.pump();
          expect(returned, isTrue);
        },
      );

      testWidgets(
        'La sala door_to_patio plate stays cleanly anchored over doorway on 390x844',
        (tester) async {
          final s = FamilyHouseState()..quest = 12;
          final store = await makeHouseStore(
            roomId: FamilyHouseBeats.livingRoomId,
            state: s,
          );
          final clips = ControlledClipPlayer();
          await pumpHouseRoom(
            tester,
            roomId: FamilyHouseBeats.livingRoomId,
            store: store,
            clips: clips,
            surfaceSize: const Size(390, 844),
          );
          await settleAudio(tester, clips);

          final patioPlate = find.byKey(
            TownRoomKeys.doorwaySignKey('door_to_patio'),
          );
          expect(patioPlate, findsOneWidget);
          final rect = tester.getRect(patioPlate);
          expect(rect.top, greaterThanOrEqualTo(110.0));
          expect(rect.right, lessThanOrEqualTo(390.0));
        },
      );
    },
  );
}
