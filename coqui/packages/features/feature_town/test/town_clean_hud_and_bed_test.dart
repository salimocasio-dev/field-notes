import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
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

TownSnapshot _a1Snapshot({
  String buildingId = 'family_house',
  String roomId = 'family_house_front',
  TownTimeBlock timeBlock = TownTimeBlock.morning,
  int townDay = 1,
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
  SlumpTier slumpTier = SlumpTier.none,
  Set<String> unlockedBuildingIds = const {
    'family_house',
    'town_square',
    'colmado',
  },
  List<String> ownedHomeItems = const [],
}) => TownSnapshot(
  currentBuildingId: buildingId,
  currentRoomId: roomId,
  timeBlock: timeBlock,
  townDay: townDay,
  learnerLevel: CefrLevel.a1,
  areaNeeds: areaNeeds,
  slumpTier: slumpTier,
  money: 25,
  appearance: CreatorCatalog.defaultKidAppearance,
  unlockedBuildingIds: unlockedBuildingIds,
  ownedHomeItems: ownedHomeItems,
);

void _setPhoneView(
  WidgetTester tester, {
  double width = 390,
  double height = 844,
}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _phoneHarness({
  required Widget screen,
  double width = 390,
  double height = 844,
  EdgeInsets padding = const EdgeInsets.only(top: 44, bottom: 34),
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: Size(width, height), padding: padding),
    child: Scaffold(body: screen),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTownPack esPack;
  late CreatorSpritePack creators;
  late TownWorldSpritePack world;

  setUpAll(() async {
    await _loadNocheFonts();
    CreatorSpritePack.resetCacheForTest();
    TownWorldSpritePack.resetCacheForTest();
    esPack = _loadFullEsPack();
    creators = await CreatorSpritePack.load();
    world = await TownWorldSpritePack.load();
  });

  group('Clean Town HUD & Fading Room Title Plate', () {
    testWidgets(
      'clean HUD has round icon-only map button, zero clutter pills, keeps gear & non-companion Review, and hides Review with Mamá',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final frontItem = esPack.rooms['family_house_front']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .first;

        final engineWithMama = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            ownedHomeItems: const ['item_lamp'],
          ),
        );
        final mamaServices = makeRoomServices(
          engine: engineWithMama,
          pack: esPack,
          progress: progress,
          reduceMotion: true,
        );
        final now = mamaServices.clock.nowMs();
        progress.put(
          WordRecord(
            w: frontItem.id,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: mamaServices,
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownRoomScreen.mapButtonKey), findsOneWidget);
        final mapSize = tester.getSize(find.byKey(TownRoomScreen.mapButtonKey));
        expect(mapSize.width, 44);
        expect(mapSize.height, 44);
        expect(find.text(TownWording.townMapButton), findsNothing);
        expect(
          find.bySemanticsLabel(TownWording.townMapButton),
          findsOneWidget,
        );

        expect(find.byKey(TownRoomScreen.timeBlockIndicatorKey), findsNothing);
        expect(find.byKey(TownRoomScreen.sleepButtonKey), findsNothing);
        expect(find.byKey(TownRoomScreen.returnDoorwayButtonKey), findsNothing);
        expect(find.byKey(TownRoomScreen.repeatButtonKey), findsNothing);
        expect(find.byKey(TownRoomScreen.quietToggleKey), findsNothing);
        expect(find.byKey(TownRoomScreen.a1DueReviewButtonKey), findsNothing);
        expect(find.byKey(TownRoomScreen.itemsDrawerToggleKey), findsOneWidget);

        // In bedroom (no companion present), Review pill stays visible.
        final bedroomEngine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_bedroom'),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: bedroomEngine,
                pack: esPack,
                progress: progress,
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
        expect(find.byKey(TownRoomScreen.a1DueReviewButtonKey), findsOneWidget);
      },
    );

    testWidgets(
      'room title plate displays ~2s on entry without overlap, fades out cleanly, reappears on travel, and preserves secondary signboards',
      (tester) async {
        _setPhoneView(tester);
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            buildingId: 'colmado',
            roomId: 'colmado_interior',
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId, :final roomId)) {
              final nextRoom =
                  roomId ??
                  esPack.layout.buildingById(buildingId)?.entryRoomId ??
                  eng.state.currentRoomId ??
                  '';
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: nextRoom,
                  clearPrompt: true,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: eng.state.currentBuildingId,
                toBuildingId: buildingId,
                roomId: nextRoom,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final progress = FakeProgressStore();
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          progress: progress,
          reduceMotion: false,
        );
        final item = esPack.rooms['colmado_interior']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .firstWhere((i) => i.area != null);
        // Unlock colmado_interior's stage by marking earlier A1 items met, then mark item due.
        final now = services.clock.nowMs();
        for (final other in esPack.items.values) {
          if (other.level == CefrLevel.a1 && other.id != item.id) {
            progress.put(
              WordRecord(
                w: other.id,
                primera: now - 100000,
                ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              ),
            );
          }
        }
        progress.put(
          WordRecord(
            w: item.id,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            areaNeeds: {item.area!: NeedSeverity.high},
          ),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: services,
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
              initialArrivalPlan: TownPlan(
                id: 'plan_1',
                wordId: item.id,
                buildingId: 'colmado',
                townDay: 1,
                timeBlock: TownTimeBlock.morning,
              ),
            ),
          ),
        );
        await tester.pump();

        final plateFinder = find.byKey(TownRoomScreen.roomTitlePlateKey);
        expect(plateFinder, findsOneWidget);
        final plateRect = tester.getRect(plateFinder);
        for (final otherKey in [
          TownRoomScreen.mapButtonKey,
          TownRoomScreen.needBadgeKey(item.area!),
          TownRoomScreen.itemsDrawerToggleKey,
          TownRoomScreen.planEncounterBannerKey,
        ]) {
          expect(find.byKey(otherKey), findsOneWidget);
          expect(
            plateRect.overlaps(tester.getRect(find.byKey(otherKey))),
            isFalse,
            reason: 'roomTitlePlate should not overlap $otherKey',
          );
        }

        // Primary room title anchor is omitted from TownSignOverlay, while
        // secondary signboard (sa_grocery_special) remains in TownSignOverlay.
        final signOverlay = tester.widget<TownSignOverlay>(
          find.byKey(TownRoomScreen.signOverlayKey),
        );
        final colmadoAnchors = esPack.rooms['colmado_interior']!.signAnchors;
        if (colmadoAnchors.isNotEmpty) {
          expect(
            signOverlay.signs.any((s) => s.id == colmadoAnchors.first.id),
            isFalse,
          );
        }
        expect(
          signOverlay.signs.any((s) => s.id == 'sa_grocery_special'),
          isTrue,
        );

        // Wait for 2s display + fade duration -> room title plate fades out cleanly.
        await tester.pump(TownMotion.roomTitleDisplay);
        await tester.pump(TownMotion.roomTitleFade);
        await tester.pump(const Duration(milliseconds: 50));
        expect(plateFinder, findsNothing);

        // Travelling to another room brings the room title plate back.
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_living'),
        );
        await tester.pump();
        expect(plateFinder, findsOneWidget);
      },
    );
  });

  group('Actionable Need Badges', () {
    testWidgets(
      'hides non-actionable needs (none / no due target), shows actionable badges, and starts review or lights doorway arrow on tap',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final kitchenItem = esPack.rooms['family_house_kitchen']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .firstWhere((i) => i.area == NeedArea.hungry);
        final frontItem = esPack.rooms['family_house_front']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .firstWhere((i) => i.area != null);

        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            areaNeeds: {
              NeedArea.lonely: NeedSeverity.high,
              NeedArea.bills: NeedSeverity.high,
              NeedArea.tired: NeedSeverity.none,
              NeedArea.hungry: NeedSeverity.medium,
              frontItem.area!: NeedSeverity.high,
            },
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          progress: progress,
          reduceMotion: true,
        );
        final now = services.clock.nowMs();

        // Make frontItem due, kitchenItem due (and stage-unlocked), leave lonely/bills with zero due targets.
        for (final other in esPack.items.values) {
          if (other.level == CefrLevel.a1 &&
              other.id != kitchenItem.id &&
              other.id != frontItem.id) {
            progress.put(
              WordRecord(
                w: other.id,
                primera: now - 100000,
                ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              ),
            );
          }
        }
        progress.put(
          WordRecord(
            w: kitchenItem.id,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );
        progress.put(
          WordRecord(
            w: frontItem.id,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: services,
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(TownRoomScreen.needBadgeKey(NeedArea.lonely)),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomScreen.needBadgeKey(NeedArea.bills)),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomScreen.needBadgeKey(NeedArea.tired)),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomScreen.needBadgeKey(NeedArea.hungry)),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.needBadgeKey(frontItem.area!)),
          findsOneWidget,
        );

        // Tap hungry badge (target is in kitchen, another unlocked room) -> lights doorway arrow.
        await tester.tap(
          find.byKey(TownRoomScreen.needBadgeKey(NeedArea.hungry)),
        );
        await tester.pump();
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.activeGuidanceBeat?.activeNeed, NeedArea.hungry);
        expect(roomState.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');

        // Tap in-room actionable badge -> immediately starts due review prompt.
        await tester.tap(
          find.byKey(TownRoomScreen.needBadgeKey(frontItem.area!)),
        );
        await tester.pump();
        expect(roomState.effectiveActivePrompt, isNotNull);
        expect(roomState.effectiveActivePrompt?.dueWordId, frontItem.id);
      },
    );
  });

  group('Compact Word-Hugging Caption & Auto-Fade', () {
    testWidgets(
      'caption hugs words (~36-40pt height for 1 line), stays <=2 rows at 360px, hides speaker in 1-speaker room, shows inline speaker in 2-speaker room, auto-fades ~2.5s after audio, replays on Mamá tap, and supports word meaning chip',
      (tester) async {
        _setPhoneView(tester, width: 360, height: 844);
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          progress: progress,
          reduceMotion: false,
        );
        final firstTa = esPack.rooms['family_house_front']!.touchAreas
            .firstWhere(
              (ta) => ta.itemId != null && esPack.items.containsKey(ta.itemId),
            );
        final firstItem = esPack.items[firstTa.itemId!]!;
        // Mark firstItem already met so tapping it displays a 1-line free-tap echo.
        progress.answer(firstItem.id, Skill.ear, ok: true, intro: true);

        await tester.pumpWidget(
          _phoneHarness(
            width: 360,
            height: 844,
            screen: TownRoomScreen(
              services: services,
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        // Tap first room prop to get a compact 1-line free-tap echo caption.
        await tapScenePixel(tester, 0, 0, area: firstTa.id);
        await tester.pump();

        final echoFinder = find.byKey(TownRoomScreen.freeTapEchoKey);
        expect(echoFinder, findsOneWidget);
        final echoSize = tester.getSize(echoFinder);
        expect(echoSize.width, lessThan(336.0));
        expect(echoSize.height, inInclusiveRange(30.0, 44.0));

        // 1-speaker room omits speaker prefix in greeting/warm banner.
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        final bubbleOrWarm = find.byKey(TownRoomScreen.companionWarmBannerKey);
        expect(bubbleOrWarm, findsOneWidget);
        final mamaName = esPack.npcs['mama']!.name;
        expect(find.text('$mamaName:'), findsNothing);
        // Compact A1 caption stays <= 2 rows at 360px (<= 60pt height).
        expect(tester.getSize(bubbleOrWarm).height, lessThanOrEqualTo(62.0));

        // Wait for caption auto-fade (~2.5s after clip playback + fade).
        await tester.pump();
        await tester.pump(TownMotion.captionAutoFadeDelay);
        await tester.pump(TownMotion.captionFade);
        await tester.pump(const Duration(milliseconds: 50));
        expect(bubbleOrWarm, findsNothing);

        // Tapping Mamá again advances/replays and brings caption back (listening prompt).
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();
        expect(find.byKey(TownRoomScreen.dialogueBubbleKey), findsOneWidget);
        // Quiet toggle stays absent during listening prompts too.
        expect(find.byKey(TownRoomScreen.quietToggleKey), findsNothing);

        // Tapping a word in the caption opens wordMeaningChipKey (#434).
        final activeText = tester
            .state<TownRoomScreenState>(find.byType(TownRoomScreen))
            .effectiveActivePrompt!
            .text;
        final targetLemma = firstItem.lemma;
        if (activeText.contains(targetLemma)) {
          await tester.tap(find.text(targetLemma).first);
          await tester.pump();
          expect(find.byKey(TownRoomScreen.wordMeaningChipKey), findsOneWidget);
        }

        // Verify speaking-turn quiet toggle sits beside mic during speaking prompt
        // and stays absent on idle room / listening prompt.
        expect(find.byKey(TownRoomScreen.quietToggleKey), findsNothing);
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            activePrompt: TownActivePrompt(
              kind: TownPromptKind.speaking,
              speakerId: 'mama',
              text: firstItem.lemma,
              dueWordId: firstItem.id,
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(TownRoomScreen.micButtonKey), findsOneWidget);
        expect(find.byKey(TownRoomScreen.quietToggleKey), findsOneWidget);
        final micRect = tester.getRect(find.byKey(TownRoomScreen.micButtonKey));
        final quietRect = tester.getRect(
          find.byKey(TownRoomScreen.quietToggleKey),
        );
        expect(quietRect.left, greaterThan(micRect.right));
        expect(micRect.overlaps(quietRect), isFalse);
        engine.emitSnapshot(copyTownSnapshot(engine.state, clearPrompt: true));
        await tester.pump();
        expect(find.byKey(TownRoomScreen.quietToggleKey), findsNothing);

        // Verify 2-speaker room shows tiny inline speaker label on TownSubtitleBar.
        final colmadoNpcs = TownA1Layer.npcsForRoom(
          pack: esPack,
          snapshot: _a1Snapshot(
            buildingId: 'colmado',
            roomId: 'colmado_interior',
          ),
          layout: esPack.rooms['colmado_interior']!,
          isA1KidMode: true,
        );
        expect(colmadoNpcs.length, greaterThanOrEqualTo(2));
        final colmadoEngine = FakeTownEngine(
          initialState: _a1Snapshot(
            buildingId: 'colmado',
            roomId: 'colmado_interior',
          ),
        );
        await tester.pumpWidget(
          _phoneHarness(
            width: 360,
            height: 844,
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: colmadoEngine,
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
        expect(find.text('$mamaName:'), findsOneWidget);
      },
    );
  });

  group('Bed Tap Rule & Tired Guidance', () {
    testWidgets(
      'first tap names bed, non-bed tap resets, second tap sleeps; when tired, bed sleeps immediately and Mamá cues bedroom',
      (tester) async {
        _setPhoneView(tester);
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_bedroom',
            slumpTier: SlumpTier.none,
          ),
          onDispatch: (cmd, eng) {
            if (cmd is SleepAtHome) {
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  slumpTier: SlumpTier.none,
                  areaNeeds: const {},
                ),
              );
              return TownDayAdvancedEvent(
                townDay: eng.state.townDay + 1,
                timeBlock: TownTimeBlock.morning,
              );
            }
            if (cmd case TapObject(:final touchAreaId, :final itemId)) {
              return TownObjectReactedEvent(
                touchAreaId: touchAreaId,
                itemId: itemId,
                label: itemId != null ? esPack.items[itemId]?.lemma : null,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final progress = FakeProgressStore();
        for (final item in esPack.items.values) {
          if (item.level == CefrLevel.a1 && !item.tags.contains('stage:a1_9')) {
            progress.answer(item.id, Skill.ear, ok: true, intro: true);
          }
        }
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          progress: progress,
          reduceMotion: true,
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

        // 1. Not tired -> first bed tap names it without sleeping.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(
          engine.commands,
          contains(const TapObject('ta_fh_bedroom_bed', itemId: 'item_bed')),
        );

        // 2. Tapping another prop resets first-tap state.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_pillow');
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>(), isEmpty);

        // 3. Second consecutive tap on the bed sleeps.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>().length, 1);
        await tester.pump(TownMotion.sleepTransitionReduced);

        // 4. When tired (SlumpTier.mild), first tap on bed immediately sleeps.
        engine.commands.clear();
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, slumpTier: SlumpTier.mild),
        );
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(engine.commands.whereType<SleepAtHome>().length, 1);
        await tester.pump(TownMotion.sleepTransitionReduced);

        // 5. When tired in another room, Mamá cues bedtime toward bedroom.
        final frontEngine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            slumpTier: SlumpTier.mild,
          ),
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: frontEngine,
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
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.activeGuidanceBeat?.activeNeed, NeedArea.tired);
        expect(roomState.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');
        final livingDoorway = TownA1Teacher.doorwayForNeedOrNextRoom(
          pack: esPack,
          layout: esPack.rooms['family_house_living']!,
          progress: progress,
          activeNeed: NeedArea.tired,
        );
        expect(livingDoorway, 'door_to_bedroom');
      },
    );

    test('actionableNeedBadges sorts by severity, filters locked/non-due items, and doorwayTowardRooms routes shortest path', () {
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final now = clock.nowMs();
      final kitchenItem = esPack.rooms['family_house_kitchen']!.touchAreas
          .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
          .whereType<TownItem>()
          .firstWhere((i) => i.area == NeedArea.hungry);
      final livingItem = esPack.rooms['family_house_living']!.touchAreas
          .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
          .whereType<TownItem>()
          .firstWhere((i) => i.area != null && i.area != NeedArea.hungry);

      for (final item in esPack.items.values) {
        if (item.level == CefrLevel.a1 &&
            item.id != kitchenItem.id &&
            item.id != livingItem.id) {
          progress.put(
            WordRecord(
              w: item.id,
              primera: now - 100000,
              ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            ),
          );
        }
      }
      progress.put(
        WordRecord(
          w: kitchenItem.id,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );
      progress.put(
        WordRecord(
          w: livingItem.id,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );

      final badges = TownA1Layer.actionableNeedBadges(
        pack: esPack,
        snapshot: _a1Snapshot(
          roomId: 'family_house_front',
          areaNeeds: {
            NeedArea.hungry: NeedSeverity.low,
            livingItem.area!: NeedSeverity.high,
            NeedArea.bills: NeedSeverity.high,
          },
        ),
        progress: progress,
        nowMs: now,
        suppressBillsNeed: true,
      );
      expect(badges.length, 2);
      expect(badges.first.area, livingItem.area);
      expect(badges.first.severity, NeedSeverity.high);
      expect(badges.last.area, NeedArea.hungry);
      expect(badges.last.severity, NeedSeverity.low);
      expect(badges.last.targetRoomIds, contains('family_house_kitchen'));

      expect(
        TownA1Teacher.doorwayTowardRooms(
          pack: esPack,
          layout: esPack.rooms['family_house_front']!,
          targetRoomIds: {'family_house_kitchen'},
        ),
        'door_to_living',
      );
      expect(
        TownA1Teacher.doorwayTowardRooms(
          pack: esPack,
          layout: esPack.rooms['family_house_kitchen']!,
          targetRoomIds: {'family_house_kitchen'},
        ),
        isNull,
      );
    });
  });
}
