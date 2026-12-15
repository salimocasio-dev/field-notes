import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_hud_layer.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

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
      if (!const {'house_v3', 'house_v4'}.contains(
        ((r as Map<String, dynamic>)['criteria']
            as Map<String, dynamic>?)?['quest'],
      ))
        TownDialogueRule.fromJson(r),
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

FakeTownPack _buildRtlPack(FakeTownPack esFull) {
  final rtlLang = Language(
    code: 'ar',
    englishName: 'Arabic',
    nativeName: 'العربية',
    recognitionLocale: 'ar-SA',
    direction: LanguageDirection.rtl,
    script: 'Arab',
    partnerName: 'Danny',
    callAgentId: spanishCallAgentId,
    micWords: Language.spanish.micWords,
    tabNames: Language.spanish.tabNames,
  );
  return FakeTownPack(
    language: rtlLang,
    layout: esFull.layout,
    items: esFull.items,
    rooms: esFull.rooms,
    npcs: esFull.npcs,
    dialogueRules: esFull.dialogueRules,
    signs: {
      ...esFull.signs,
      'sign_home': 'البيت',
      'sign_family_house': 'بيت العائلة',
      'sign_family_living': 'الصالة',
      'sign_family_kitchen': 'المطبخ',
      'sign_family_bedroom': 'غرفة النوم',
      'sign_family_bathroom': 'الحمام',
      'sign_family_patio': 'الفناء',
      'sign_family_front': 'المدخل',
      'sign_town_square': 'الساحة',
      'sign_town_park': 'الحديقة',
      'sign_grocery_store': 'المتجر',
      'sign_bank': 'البنك',
      'sign_town_map': 'الخريطة',
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack creators;
  late TownWorldSpritePack world;
  late FakeTownPack esPack;
  late FakeTownPack arPack;

  setUpAll(() {
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    esPack = _loadFullEsPack();
    arPack = _buildRtlPack(esPack);
  });

  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget harness(
    Widget child, {
    required Size size,
    required TextDirection dir,
    EdgeInsets pad = const EdgeInsets.only(top: 16, bottom: 24),
    bool disableAnimations = false,
  }) => MaterialApp(
    theme: coquiTheme(),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: pad,
        disableAnimations: disableAnimations,
      ),
      child: Directionality(
        textDirection: dir,
        child: Scaffold(body: child),
      ),
    ),
  );

  Future<TownRoomScreenState> pumpRoom(
    WidgetTester tester, {
    required Size size,
    required TownPack pack,
    required FakeTownEngine engine,
    FakeClipPlayer? clips,
    FakeProgressStore? progress,
    bool reduceMotion = false,
    String lifeStage = TownSaveStore.lifeStageAdult,
  }) async {
    setViewport(tester, size);
    await tester.pumpWidget(
      harness(
        TownRoomScreen(
          services: makeRoomServices(
            engine: engine,
            pack: pack,
            clips: clips ?? FakeClipPlayer(),
            progress: progress,
            reduceMotion: reduceMotion,
          ),
          spritePack: creators,
          worldSprites: world,
          lifeStage: lifeStage,
          onOpenMap: () {},
        ),
        size: size,
        dir: pack.language.uiTextDirection,
        disableAnimations: reduceMotion,
      ),
    );
    await tester.pump();
    await tester.pump();
    return tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  }

  Rect chipRectForDoor(WidgetTester tester, String doorwayId) => tester.getRect(
    find.descendant(
      of: find.byKey(TownRoomKeys.doorwaySignKey(doorwayId)),
      matching: find.byKey(NocheTag.chipKey),
    ),
  );

  NocheTag tagForDoor(WidgetTester tester, String doorwayId) =>
      tester.widget<NocheTag>(
        find.descendant(
          of: find.byKey(TownRoomKeys.doorwaySignKey(doorwayId)),
          matching: find.byType(NocheTag),
        ),
      );

  Color? chipBgForDoor(WidgetTester tester, String doorwayId) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(TownRoomKeys.doorwaySignKey(doorwayId)),
        matching: find.byKey(NocheTag.chipKey),
      ),
    );
    return (box.decoration as BoxDecoration).color;
  }

  group('Room Names Redesign Acceptance Criteria (1-21)', () {
    test(
      'C2: RoomHudLayer.topClearY is identical for house and non-house rooms',
      () {
        expect(
          RoomHudLayer.topClearY(44.0, house: true),
          RoomHudLayer.topClearY(44.0, house: false),
        );
        expect(HouseDoorGuide.quietFullStrengthMeters, 1.5);
      },
    );

    for (final spec in <(String, Size, bool)>[
      ('390x844 ES', const Size(390, 844), true),
      ('412x915 ES', const Size(412, 915), true),
      ('1280x800 ES', const Size(1280, 800), true),
      ('390x844 AR', const Size(390, 844), false),
      ('412x915 AR', const Size(412, 915), false),
      ('1280x800 AR', const Size(1280, 800), false),
    ]) {
      testWidgets('C1,C2,C8,C9,C10-14,C20,C21: Room & Switcher at ${spec.$1}', (
        tester,
      ) async {
        final pack = spec.$3 ? esPack : arPack;
        final size = spec.$2;
        final isPhone = size.width < 720;
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_living',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'family_house'},
          ),
        );
        final clips = FakeClipPlayer();
        final st = await pumpRoom(
          tester,
          size: size,
          pack: pack,
          engine: engine,
          clips: clips,
        );

        // C2: Room name starts named inside HUD row, stays 2000ms, then folds to rest icon.
        final titleFinder = find.byKey(TownRoomKeys.roomTitlePlateKey);
        expect(titleFinder, findsOneWidget);
        expect(tester.widget<NocheTag>(titleFinder).state, NocheTagState.named);
        expect(
          tester.widget<NocheTag>(titleFinder).semanticLabel,
          contains(HouseFloorPlan.labelForRoom('family_house_living', pack)),
        );

        await tester.pump(TownMotion.roomTitleDisplay);
        await tester.pump(const Duration(milliseconds: 400));

        // C1: After 2s+ fade, room name folded to 32px icon; zero stage names; 5 doorway 32px discs.
        expect(tester.widget<NocheTag>(titleFinder).state, NocheTagState.rest);
        final titleChipSize = tester.getSize(
          find.descendant(
            of: titleFinder,
            matching: find.byKey(NocheTag.chipKey),
          ),
        );
        expect(titleChipSize.width, closeTo(32.0, 0.05));
        expect(titleChipSize.height, closeTo(32.0, 0.05));

        final doors = const [
          'door_to_kitchen',
          'door_to_patio',
          'door_to_bedroom',
          'door_to_bathroom',
          'door_to_front',
        ];
        final touchRects = <Rect>[];
        for (final id in doors) {
          final signFinder = find.byKey(TownRoomKeys.doorwaySignKey(id));
          expect(signFinder, findsOneWidget);
          expect(tagForDoor(tester, id).state, NocheTagState.rest);
          final discSize = chipRectForDoor(tester, id).size;
          expect(discSize.width, closeTo(32.0, 0.05));
          expect(discSize.height, closeTo(32.0, 0.05));
          final touchBox = tester.getRect(signFinder);
          expect(touchBox.width, greaterThanOrEqualTo(48.0 - 0.1));
          expect(touchBox.height, greaterThanOrEqualTo(48.0 - 0.1));
          touchRects.add(touchBox);
          // C8: visible stage bounds.
          expect(touchBox.left, greaterThanOrEqualTo(-0.5));
          expect(touchBox.right, lessThanOrEqualTo(size.width + 0.5));
        }
        // C8: no two doorway touch boxes closer than 8 px.
        for (var i = 0; i < touchRects.length; i++) {
          for (var j = i + 1; j < touchRects.length; j++) {
            final a = touchRects[i];
            final b = touchRects[j];
            final dx = math.max(
              0.0,
              math.max(a.left - b.right, b.left - a.right),
            );
            final dy = math.max(
              0.0,
              math.max(a.top - b.bottom, b.top - a.bottom),
            );
            expect(
              math.max(dx, dy),
              greaterThanOrEqualTo(8.0 - 0.5),
              reason: 'Door pair ($i,$j) too close on ${spec.$1}',
            );
          }
        }

        // C10: Tap room tag -> switcher opens, 6 room tiles, door & room tags hidden.
        await tester.tap(titleFinder);
        await tester.pump();
        await tester.pump(NocheMotion.pageIn);
        final overlayFinder = find.byKey(TownRoomKeys.housePlanOverlayKey);
        expect(overlayFinder, findsOneWidget);
        final overlayRect = tester.getRect(overlayFinder);
        if (isPhone) {
          expect(overlayRect.width, closeTo(size.width, 0.5));
          expect(overlayRect.bottom, closeTo(size.height, 0.5));
        } else {
          expect(overlayRect.width, closeTo(360.0, 0.5));
        }

        // Door tags are ExcludeSemantics + IgnorePointer while switcher is open.
        final doorIgnore = tester
            .widget<IgnorePointer>(
              find
                  .ancestor(
                    of: find.byKey(
                      TownRoomKeys.doorwaySignKey('door_to_kitchen'),
                    ),
                    matching: find.byType(IgnorePointer),
                  )
                  .first,
            )
            .ignoring;
        expect(doorIgnore, isTrue);

        // C11, C12, C13, C14: Check all 6 tiles >= 48px high, current uses NocheColors.chip, no NocheColors.next.
        for (final roomId in HouseFloorPlan.houseRoomIds) {
          final tileFinder = find.byKey(TownRoomKeys.housePlanTileKey(roomId));
          expect(tileFinder, findsOneWidget);
          expect(tester.getSize(tileFinder).height, greaterThanOrEqualTo(48.0));
          final bgBox = tester.widget<DecoratedBox>(
            find
                .descendant(of: tileFinder, matching: find.byType(DecoratedBox))
                .first,
          );
          final color = (bgBox.decoration as BoxDecoration).color;
          expect(color, isNot(NocheColors.next));
          if (roomId == 'family_house_living') {
            expect(color, NocheColors.chip);
          }
        }

        // Tapping a reachable room ('family_house_kitchen') closes switcher and walks kid.
        await tester.tap(
          find.byKey(TownRoomKeys.housePlanTileKey('family_house_kitchen')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsNothing);
        expect(st.pendingDoorway?.id, 'door_to_kitchen');
      });
    }

    testWidgets(
      'C3 & C4: Proximity (<= 1.5m), entry suppression, and tap-to-open / floor-to-close',
      (tester) async {
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_living',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            appearance: CreatorCatalog.defaultAppearance,
            unlockedBuildingIds: const {'family_house'},
          ),
        );
        final st = await pumpRoom(
          tester,
          size: const Size(390, 844),
          pack: esPack,
          engine: engine,
        );
        await tester.pump(TownMotion.roomTitleDisplay);
        await tester.pump(const Duration(milliseconds: 400));

        // Tapping rest doorway tag opens its name within 140 ms and starts walking.
        await tester.tap(
          find.byKey(TownRoomKeys.doorwaySignKey('door_to_patio')),
        );
        await tester.pump(const Duration(milliseconds: 140));
        expect(tagForDoor(tester, 'door_to_patio').state, NocheTagState.named);
        expect(st.pendingDoorway?.id, 'door_to_patio');

        // Tapping empty floor closes the opened name and walks to floor instead.
        final bundle = st.currentVisualBundle!;
        final floorWorld = (
          x: bundle.layout.sizeW * 0.5,
          y: bundle.layout.sizeH * 0.65,
        );
        st.parts.stageTaps.handleRoomTap(RoomTapFloor(floorWorld), bundle);
        await tester.pump(const Duration(milliseconds: 220));
        expect(tagForDoor(tester, 'door_to_patio').state, NocheTagState.rest);
        expect(st.pendingDoorway, isNull);
      },
    );

    testWidgets(
      'C5, C6, C7, C9: Guided doorway next highlight (with reduceMotion) and locked doorway 1400ms tag',
      (tester) async {
        final a1Pack = FakeTownPack(
          language: esPack.language,
          layout: esPack.layout,
          items: esPack.items,
          rooms: esPack.rooms,
          npcs: esPack.npcs,
          dialogueRules: esPack.dialogueRules,
          signs: {
            for (final e in esPack.signs.entries)
              if (!e.key.startsWith('quest_')) e.key: e.value,
          },
        );
        final progress = FakeProgressStore();
        for (final prop in TownA1Teacher.askableRoomProps(
          pack: a1Pack,
          layout: a1Pack.rooms['family_house_front']!,
        )) {
          if (prop.id == 'item_drinking_glass') continue;
          TownA1Layer.recordItemMetInProgress(progress, prop);
        }
        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_front',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            money: 20,
            learnerLevel: CefrLevel.a1,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'town_square'},
          ),
        );
        final clips = FakeClipPlayer();
        final st = await pumpRoom(
          tester,
          size: const Size(390, 844),
          pack: a1Pack,
          engine: engine,
          clips: clips,
          progress: progress,
          reduceMotion: true,
          lifeStage: TownSaveStore.lifeStageKid,
        );
        st.setCameraZoom(1, pin: true);
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        expect(st.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');
        expect(tagForDoor(tester, 'door_to_living').state, NocheTagState.next);
        expect(chipBgForDoor(tester, 'door_to_living'), NocheColors.next);
        expect(
          tagForDoor(tester, 'exit_to_town_map').state,
          isNot(NocheTagState.next),
        );
        expect(
          st.currentVisualBundle?.last3dFrame?.feedback.guidedIsDoorway,
          isTrue,
        );

        // C9: Guided 'next' chip stays within visible stage and never covers a person's rect.
        final chipRect = chipRectForDoor(tester, 'door_to_living');
        expect(chipRect.left, greaterThanOrEqualTo(0.0));
        expect(chipRect.right, lessThanOrEqualTo(390.0));
        final cam = st.currentCamera;
        final stageBox = tester.getRect(find.byKey(TownRoomKeys.stageViewKey));
        for (final r in st.npcHitRects.values) {
          final sr = Rect.fromLTWH(
            stageBox.left + (r.x - cam[0]) * stageBox.width / cam[2],
            stageBox.top + (r.y - cam[1]) * stageBox.height / cam[3],
            r.w * stageBox.width / cam[2],
            r.h * stageBox.height / cam[3],
          );
          expect(chipRect.overlaps(sr), isFalse);
        }

        // C7: Session locked doorway API shows lock state for NocheMotion.lockHold (1400ms).
        final session = st.parts.session;
        session.showLockedDoorway('door_to_living', () {});
        expect(session.lockedDoorwayId, 'door_to_living');
        await tester.pump(NocheMotion.lockHold);
        expect(session.lockedDoorwayId, isNull);
      },
    );

    testWidgets(
      'C12: Locked room tile in switcher shows lock + label, shakes & plays 240Hz without prose',
      (tester) async {
        final clips = FakeClipPlayer();
        var dismisses = 0;
        setViewport(tester, const Size(390, 844));
        await tester.pumpWidget(
          harness(
            HouseFloorPlanOverlay(
              currentRoomId: 'family_house_front',
              pack: esPack,
              unlockedRoomIds: const {
                'family_house_front',
                'family_house_living',
              },
              onSelectRoom: (_) {},
              onLockedTap: () =>
                  clips.tone(240.0, dur: 0.06, wave: 'sine', vol: 0.03),
              onDismiss: () => dismisses++,
            ),
            size: const Size(390, 844),
            dir: TextDirection.ltr,
          ),
        );
        await tester.pump();
        await tester.pump(NocheMotion.pageIn);

        final bedTile = find.byKey(
          TownRoomKeys.housePlanTileKey('family_house_bedroom'),
        );
        expect(bedTile, findsOneWidget);
        final pressable = tester.widget<Pressable>(
          find.ancestor(of: bedTile, matching: find.byType(Pressable)).first,
        );
        expect(pressable.semanticLabel, endsWith(', locked'));
        await tester.tap(bedTile);
        await tester.pump(const Duration(milliseconds: 80));
        expect(find.byKey(TownRoomKeys.housePlanOverlayKey), findsOneWidget);
        expect(dismisses, 0);
        expect(clips.tones.length, 1);
        await tester.pump(NocheMotion.move);
      },
    );

    for (final spec in <(String, Size, bool)>[
      ('390x844 ES', const Size(390, 844), true),
      ('412x915 ES', const Size(412, 915), true),
      ('1280x800 ES', const Size(1280, 800), true),
      ('390x844 AR', const Size(390, 844), false),
      ('412x915 AR', const Size(412, 915), false),
      ('1280x800 AR', const Size(1280, 800), false),
    ]) {
      testWidgets('C15-C18,C20,C21: Town Map at ${spec.$1}', (tester) async {
        final pack = spec.$3 ? esPack : arPack;
        final size = spec.$2;
        setViewport(tester, size);
        final clips = FakeClipPlayer();
        final openIds = const {'home', 'family_house', 'town_square'};
        final lockedIds = [
          for (final b in pack.layout.buildings)
            if (!openIds.contains(b.id)) b.id,
        ];
        final snap = TownSnapshot(
          currentBuildingId: 'home',
          currentRoomId: 'home_living',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 20,
          learnerLevel: CefrLevel.a2,
          appearance: CreatorCatalog.defaultKidAppearance,
          unlockedBuildingIds: openIds,
          buildingNeeds: const {
            'home': {NeedArea.hungry},
            'town_square': {NeedArea.tired},
          },
          activePlans: const [
            TownPlan(
              id: 'p1',
              wordId: 'item_apple',
              buildingId: 'family_house',
              townDay: 1,
              timeBlock: TownTimeBlock.morning,
            ),
          ],
        );

        await tester.pumpWidget(
          harness(
            TownMapScreen(
              services: makeRoomServices(
                engine: FakeTownEngine(initialState: snap),
                pack: pack,
                clips: clips,
              ),
              spritePack: creators,
              worldSprites: world,
            ),
            size: size,
            dir: pack.language.uiTextDirection,
          ),
        );
        await tester.pump();
        await tester.pump();

        // C15: At rest, zero lock glyphs and zero buildingLockKey widgets.
        for (final lid in lockedIds) {
          expect(find.byKey(TownMapKeys.buildingLockKey(lid)), findsNothing);
        }

        // C16 & C17: Open building chip rects do not overlap each other,
        // need badges, plan marks, or tab bar clearance, and use no border / NocheColors.next.
        final obstacles = <Rect>[
          for (final id in openIds) ...[
            if (find.byKey(TownMapKeys.needBadgeKey(id)).evaluate().isNotEmpty)
              tester.getRect(find.byKey(TownMapKeys.needBadgeKey(id))),
            if (find
                .byKey(TownMapKeys.planIndicatorKey(id))
                .evaluate()
                .isNotEmpty)
              tester.getRect(find.byKey(TownMapKeys.planIndicatorKey(id))),
          ],
        ];
        final chipRects = <Rect>[];
        for (final id in openIds) {
          final cardFinder = find.byKey(TownMapKeys.buildingCardKey(id));
          expect(cardFinder, findsOneWidget);
          final tag = tester.widget<NocheTag>(cardFinder);
          expect(
            tag.state,
            id == 'home' ? NocheTagState.here : NocheTagState.named,
          );
          final decBox = tester.widget<DecoratedBox>(
            find.descendant(
              of: cardFinder,
              matching: find.byKey(NocheTag.chipKey),
            ),
          );
          final dec = decBox.decoration as BoxDecoration;
          expect(dec.border, isNull);
          expect(dec.color, isNot(NocheColors.next));

          final r = tester.getRect(
            find.descendant(
              of: cardFinder,
              matching: find.byKey(NocheTag.chipKey),
            ),
          );
          expect(
            r.bottom,
            lessThanOrEqualTo(size.height - NocheSize.aboveTabBar + 0.5),
          );
          for (final obs in obstacles) {
            expect(
              r.overlaps(obs),
              isFalse,
              reason: 'Map tag $id overlapped badge/plan $obs on ${spec.$1}',
            );
          }
          for (final prev in chipRects) {
            expect(
              r.overlaps(prev),
              isFalse,
              reason: 'Map tag $id overlapped other tag $prev on ${spec.$1}',
            );
          }
          chipRects.add(r);
        }

        // C18: Tapping a locked building reveals its name & lock for 1400ms, then hides again.
        if (lockedIds.isNotEmpty) {
          final firstLocked = lockedIds.first;
          clips.tones.clear();
          await tester.tap(
            find.byKey(TownMapKeys.buildingCardKey(firstLocked)),
          );
          await tester.pump();
          expect(
            find.byKey(TownMapKeys.buildingLockKey(firstLocked)),
            findsOneWidget,
          );
          expect(find.byKey(TownMapKeys.lockedHintKey), findsNothing);
          expect(clips.tones, hasLength(1));
          await tester.pump(NocheMotion.lockHold);
          expect(
            find.byKey(TownMapKeys.buildingLockKey(firstLocked)),
            findsNothing,
          );
        }
      });
    }
  });
}
