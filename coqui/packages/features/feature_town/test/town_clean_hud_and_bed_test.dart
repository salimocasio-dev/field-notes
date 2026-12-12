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
import 'package:feature_town/src/town_room_chrome.dart';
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
  CefrLevel learnerLevel = CefrLevel.a1,
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
  SlumpTier slumpTier = SlumpTier.none,
  Set<String> unlockedBuildingIds = const {
    'family_house',
    'town_square',
    'colmado',
  },
  List<String> ownedHomeItems = const [],
  TownActivePrompt? activePrompt,
  bool quietMode = false,
}) => TownSnapshot(
  currentBuildingId: buildingId,
  currentRoomId: roomId,
  timeBlock: timeBlock,
  townDay: townDay,
  learnerLevel: learnerLevel,
  areaNeeds: areaNeeds,
  slumpTier: slumpTier,
  activePrompt: activePrompt,
  money: 25,
  appearance: CreatorCatalog.defaultKidAppearance,
  unlockedBuildingIds: unlockedBuildingIds,
  ownedHomeItems: ownedHomeItems,
  quietMode: quietMode,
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

class _TrackingSpeechTurn implements SpeechTurn {
  _TrackingSpeechTurn(this._inner, this._onCancel);

  final SpeechTurn _inner;
  final VoidCallback _onCancel;

  @override
  Future<SpeechResult> get result => _inner.result;

  @override
  Future<void> get speechEnd => _inner.speechEnd;

  @override
  void cancel() {
    _onCancel();
    _inner.cancel();
  }
}

class _TrackingSpeechListener extends FakeSpeechListener {
  _TrackingSpeechListener({required super.results, super.instant});

  int cancelCount = 0;

  @override
  SpeechTurn listen({
    required String locale,
    required Duration limit,
    int maxAlternatives = 5,
  }) => _TrackingSpeechTurn(
    super.listen(
      locale: locale,
      limit: limit,
      maxAlternatives: maxAlternatives,
    ),
    () => cancelCount++,
  );
}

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
      'clean HUD has round icon-only map button, zero clutter pills, keeps gear and hides Review throughout the companion pack',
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
            w: frontItem.progressKey,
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

        expect(find.byKey(TownRoomKeys.mapButtonKey), findsOneWidget);
        final mapSize = tester.getSize(find.byKey(TownRoomKeys.mapButtonKey));
        expect(mapSize.width, 48);
        expect(mapSize.height, 48);
        expect(find.text(TownWording.townMapButton), findsNothing);
        expect(
          find.bySemanticsLabel(TownWording.townMapButton),
          findsOneWidget,
        );

        expect(find.byKey(TownRoomKeys.timeBlockIndicatorKey), findsNothing);
        expect(find.byKey(TownRoomKeys.sleepButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.returnDoorwayButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.repeatButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);
        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.itemsDrawerToggleKey), findsOneWidget);

        // The bedroom belongs to the same companion pack, even without a local NPC.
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
        expect(find.byKey(TownRoomKeys.a1DueReviewButtonKey), findsNothing);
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
          if (other.level == CefrLevel.a1 &&
              other.progressKey.isNotEmpty &&
              other.progressKey != item.progressKey) {
            progress.put(
              WordRecord(
                w: other.progressKey,
                primera: now - 100000,
                ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              ),
            );
          }
        }
        progress.put(
          WordRecord(
            w: item.progressKey,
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

        final plateFinder = find.byKey(TownRoomKeys.roomTitlePlateKey);
        expect(plateFinder, findsOneWidget);
        final plateRect = tester.getRect(plateFinder);
        for (final otherKey in [
          TownRoomKeys.mapButtonKey,
          TownRoomKeys.needBadgeKey(item.area!),
          TownRoomKeys.itemsDrawerToggleKey,
          TownRoomKeys.planEncounterBannerKey,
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
          find.byKey(TownRoomKeys.signOverlayKey),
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
              other.progressKey.isNotEmpty &&
              other.progressKey != kitchenItem.progressKey &&
              other.progressKey != frontItem.progressKey) {
            progress.put(
              WordRecord(
                w: other.progressKey,
                primera: now - 100000,
                ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              ),
            );
          }
        }
        progress.put(
          WordRecord(
            w: kitchenItem.progressKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );
        progress.put(
          WordRecord(
            w: frontItem.progressKey,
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
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.lonely)),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.bills)),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.tired)),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.hungry)),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomKeys.needBadgeKey(frontItem.area!)),
          findsOneWidget,
        );

        // Tap hungry badge (target is in kitchen, another unlocked room) -> lights doorway arrow.
        await tester.tap(
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.hungry)),
        );
        await tester.pump();
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.activeGuidanceBeat?.activeNeed, NeedArea.hungry);
        expect(roomState.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');

        // Tap in-room actionable badge -> immediately starts due review prompt.
        await tester.tap(
          find.byKey(TownRoomKeys.needBadgeKey(frontItem.area!)),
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
        progress.answer(
          firstItem.progressKey,
          Skill.ear,
          ok: true,
          intro: true,
        );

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

        // Switch to Overview so props across the 3D porch are visible in view.
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // Tap first room prop: no bare-noun free-tap echo caption is shown.
        await tapScenePixel(tester, 0, 0, area: firstTa.id);
        await tester.pump();

        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);

        // 1-speaker room omits speaker prefix in greeting/warm banner.
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        final bubbleOrWarm = find.byKey(TownRoomKeys.companionWarmBannerKey);
        expect(bubbleOrWarm, findsOneWidget);
        final mamaName = esPack.npcs['mama']!.name;
        // The card names who speaks, whoever else is in the room.
        expect(find.text(mamaName), findsOneWidget);
        // The card is a name row and at most three lines of 44 px words.
        expect(tester.getSize(bubbleOrWarm).height, lessThanOrEqualTo(190.0));

        // A line that asks for nothing folds into its replay chip.
        await tester.pump();
        await tester.pump(TownMotion.captionHold(8));
        await tester.pump(TownMotion.captionFade);
        await tester.pump(const Duration(milliseconds: 50));
        expect(bubbleOrWarm, findsNothing);
        expect(find.byKey(TownRoomKeys.captionChipKey), findsOneWidget);

        // Tapping Mamá again advances/replays and brings caption back (listening prompt).
        await tester.tap(find.byKey(TownRoomKeys.npcKey('mama')));
        await tester.pump();
        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        // Quiet toggle stays absent during listening prompts too.
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);

        // Tapping a word in the caption opens the meaning bubble (#434).
        final activeText = tester
            .state<TownRoomScreenState>(find.byType(TownRoomScreen))
            .effectiveActivePrompt!
            .text;
        final targetLemma = firstItem.lemma;
        if (activeText.contains(targetLemma)) {
          await tester.tap(find.text(targetLemma).first);
          await tester.pump();
          expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        }

        // Verify speaking-turn quiet toggle sits beside mic during speaking prompt
        // and stays absent on idle room / listening prompt.
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);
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
        expect(find.byKey(TownRoomKeys.micButtonKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsOneWidget);
        final micRect = tester.getRect(find.byKey(TownRoomKeys.micButtonKey));
        final quietRect = tester.getRect(
          find.byKey(TownRoomKeys.quietToggleKey),
        );
        expect(quietRect.left, greaterThan(micRect.right));
        expect(micRect.overlaps(quietRect), isFalse);
        engine.emitSnapshot(copyTownSnapshot(engine.state, clearPrompt: true));
        await tester.pump();
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);

        // Verify a 2-speaker room.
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
        // The inline "Name:" label is gone: the caption card has a name row.
        expect(find.text('$mamaName:'), findsNothing);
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
          if (item.level == CefrLevel.a1 &&
              !item.tags.contains('stage:a1_9') &&
              item.progressKey.isNotEmpty) {
            progress.answer(item.progressKey, Skill.ear, ok: true, intro: true);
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
            item.progressKey.isNotEmpty &&
            item.progressKey != kitchenItem.progressKey &&
            item.progressKey != livingItem.progressKey) {
          progress.put(
            WordRecord(
              w: item.progressKey,
              primera: now - 100000,
              ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            ),
          );
        }
      }
      progress.put(
        WordRecord(
          w: kitchenItem.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );
      progress.put(
        WordRecord(
          w: livingItem.progressKey,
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

  group('PR Review Fixes: Quiet Mode, Need Guards, Fade Dismiss & BFS', () {
    testWidgets(
      'Quiet toggle lives with the mic: the HUD never shows one, in or after quiet mode',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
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
              onOpenMap: () {},
            ),
          ),
        );
        await tester.pump();

        // Idle room with quietMode: false hides quietToggleKey.
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);

        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final introducedId = roomState.activeGuidanceBeat!.targetItemId!;

        // Tap Mamá twice (Introduce -> Point & Find) to start listening prompt, then tap introduced prop to reach Mode 3 speaking turn.
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.listening);
        await tapScenePixel(
          tester,
          0,
          0,
          area: esPack.rooms['family_house_front']!.touchAreas
              .firstWhere((ta) => ta.itemId == introducedId)
              .id,
        );
        await tester.pump();

        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(find.byKey(TownRoomKeys.micButtonKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsOneWidget);

        // Toggle Quiet mode ON -> A1 speaking prompt clears, and the HUD has no
        // quiet toggle of its own: it lives with the mic.
        await tapWidget(tester, find.byKey(TownRoomKeys.quietToggleKey));
        expect(engine.commands, contains(const SetQuietMode(true)));
        expect(roomState.effectiveActivePrompt, isNull);
        expect(roomState.isQuietMode, isTrue);
        // No mic is shown now, so the quiet dock takes the toggle's place.
        await tester.pump();
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsOneWidget);

        // The screen's own toggle still turns Quiet mode OFF.
        roomState.parts.speech.toggleQuietMode();
        await tester.pump();
        expect(engine.commands, contains(const SetQuietMode(false)));
        expect(roomState.isQuietMode, isFalse);
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);

        // Reopening a room with saved quietMode: true shows the quiet dock, not a top-HUD toggle.
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: FakeTownEngine(
                  initialState: _a1Snapshot(
                    roomId: 'family_house_front',
                    quietMode: true,
                  ),
                ),
                pack: esPack,
                clips: clips,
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
        // The quiet dock stands where the toggle would be while quiet is on.
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsOneWidget);
      },
    );

    testWidgets(
      'tapping a Need badge dispatches WalkAway before starting badge review and aborts if engine keeps activePrompt',
      (tester) async {
        _setPhoneView(tester);
        final frontItem = esPack.rooms['family_house_front']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .firstWhere((i) => i.area != null);

        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final clock = FakeClock();
        final now = clock.nowMs();
        for (final other in esPack.items.values) {
          if (other.level == CefrLevel.a1 &&
              other.progressKey.isNotEmpty &&
              other.progressKey != frontItem.progressKey) {
            progress.put(
              WordRecord(
                w: other.progressKey,
                primera: now - 100000,
                ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              ),
            );
          }
        }
        progress.put(
          WordRecord(
            w: frontItem.progressKey,
            primera: now - 100000,
            ear: SkillRecord(etapa: 1, due: now - 1000),
          ),
        );

        final activeEnginePrompt = TownActivePrompt(
          kind: TownPromptKind.speaking,
          speakerId: 'mama',
          text: 'Hola',
          dueWordId: 'other_engine_word',
        );

        // Case 1: engine clears activePrompt on WalkAway -> Need badge review starts cleanly.
        final clearingEngine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            areaNeeds: {frontItem.area!: NeedSeverity.high},
            activePrompt: activeEnginePrompt,
          ),
          onDispatch: (cmd, eng) {
            if (cmd is WalkAway) {
              eng.emitSnapshot(copyTownSnapshot(eng.state, clearPrompt: true));
            }
            return const TownNoOpEvent();
          },
        );
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: clearingEngine,
                pack: esPack,
                clips: clips,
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

        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.needBadgeKey(frontItem.area!)),
        );
        expect(clearingEngine.commands, contains(const WalkAway()));
        final clearingState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(clearingState.effectiveActivePrompt?.dueWordId, frontItem.id);

        // Case 2: engine keeps activePrompt non-null on WalkAway -> no conflicting local review or audio starts.
        final stickyEngine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            areaNeeds: {frontItem.area!: NeedSeverity.high},
            activePrompt: activeEnginePrompt,
          ),
        );
        clips.played.clear();
        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: stickyEngine,
                pack: esPack,
                clips: clips,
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
        clips.played.clear();

        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.needBadgeKey(frontItem.area!)),
        );
        expect(stickyEngine.commands, contains(const WalkAway()));
        final stickyState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          stickyState.effectiveActivePrompt?.dueWordId,
          'other_engine_word',
        );
        expect(clips.played, isEmpty);
      },
    );

    testWidgets(
      'caption auto-fade ignores stray taps while fading and keeps walkAwayButtonKey reachable to dismiss active prompts',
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

        // Tap Mamá twice (Introduce -> Point & Find) to start an active listening prompt.
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        await tapWidget(tester, find.byKey(TownRoomKeys.npcKey('mama')));
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsOneWidget);

        // A prompt keeps the card open: it does not fold by itself.
        await tester.pump();
        await tester.pump(TownMotion.captionHold(40));
        await tester.pump(TownMotion.captionFade);
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsOneWidget);

        // Tapping the surviving walkAwayButtonKey dismisses the active prompt cleanly.
        await tapWidget(tester, find.byKey(TownRoomKeys.walkAwayButtonKey));
        expect(roomState.effectiveActivePrompt, isNull);
        expect(engine.commands, contains(const WalkAway()));
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsNothing);

        // Direct TownSubtitleBar check: a folded caption (captionVisible: false, captionMounted: true)
        // shows its chip, no words, and exactly one clickable walkAwayButtonKey beside controls.
        var tappedWords = 0;
        var walkedAway = 0;
        await tester.pumpWidget(
          _phoneHarness(
            screen: Align(
              alignment: AlignmentDirectional.bottomCenter,
              child: TownSubtitleBar(
                pack: esPack,
                dir: TextDirection.ltr,
                locale: const Locale('es'),
                learnerLevel: CefrLevel.a1,
                quietMode: false,
                micState: NocheMicState.ready,
                previewedQuietOptionId: null,
                captionVisible: false,
                captionMounted: true,
                prompt: TownActivePrompt(
                  kind: TownPromptKind.speaking,
                  speakerId: 'mama',
                  text: 'mesa',
                  dueWordId: 'item_table',
                ),
                onTapWord: (
                  _, {
                  required fullSubtitle,
                  required wordIndex,
                  required anchor,
                }) => tappedWords++,
                onWalkAway: () => walkedAway++,
                onListeningPick: (_) {},
                onPreviewQuietOption: (_) {},
                onConfirmQuietOption: (_) {},
                onToggleQuietMode: () {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('mesa'), findsNothing);
        expect(find.byKey(TownRoomKeys.captionChipKey), findsOneWidget);
        expect(tappedWords, 0);
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsOneWidget);
        await tester.tap(find.byKey(TownRoomKeys.walkAwayButtonKey));
        await tester.pump();
        expect(walkedAway, 1);
      },
    );

    test('doorwayTowardRooms skips locked intermediate rooms when unlockedRoomIds is provided and actionableNeedBadges works for A2', () {
      final roomA = TownRoomLayout(
        id: 'room_a',
        buildingId: 'b_a',
        level: CefrLevel.a1,
        sizeW: 100,
        sizeH: 100,
        doorways: [
          TownRoomDoorway(
            id: 'door_locked_shortcut',
            x: 0,
            y: 0,
            w: 10,
            h: 10,
            direction: TownDoorwayDirection.north,
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'room_locked',
          ),
          TownRoomDoorway(
            id: 'door_open_detour',
            x: 10,
            y: 0,
            w: 10,
            h: 10,
            direction: TownDoorwayDirection.east,
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'room_open',
          ),
          TownRoomDoorway(
            id: 'door_map',
            x: 20,
            y: 0,
            w: 10,
            h: 10,
            direction: TownDoorwayDirection.exit,
            targetKind: TownDoorwayTargetKind.townMap,
          ),
        ],
      );
      final roomLocked = TownRoomLayout(
        id: 'room_locked',
        buildingId: 'b_locked',
        level: CefrLevel.a1,
        sizeW: 100,
        sizeH: 100,
        doorways: [
          TownRoomDoorway(
            id: 'door_to_target',
            x: 0,
            y: 0,
            w: 10,
            h: 10,
            direction: TownDoorwayDirection.north,
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'room_target',
          ),
        ],
      );
      final roomOpen = TownRoomLayout(
        id: 'room_open',
        buildingId: 'b_open',
        level: CefrLevel.a1,
        sizeW: 100,
        sizeH: 100,
        doorways: [
          TownRoomDoorway(
            id: 'door_to_target_open',
            x: 0,
            y: 0,
            w: 10,
            h: 10,
            direction: TownDoorwayDirection.north,
            targetKind: TownDoorwayTargetKind.room,
            targetRoomId: 'room_target',
          ),
        ],
      );
      final roomTarget = TownRoomLayout(
        id: 'room_target',
        buildingId: 'b_target',
        level: CefrLevel.a1,
        sizeW: 100,
        sizeH: 100,
      );
      final syntheticPack = FakeTownPack(
        rooms: {
          'room_a': roomA,
          'room_locked': roomLocked,
          'room_open': roomOpen,
          'room_target': roomTarget,
        },
      );

      // Without unlockedRoomIds, BFS uses the first matching shortest edge through room_locked.
      expect(
        TownA1Teacher.doorwayTowardRooms(
          pack: syntheticPack,
          layout: roomA,
          targetRoomIds: {'room_target'},
        ),
        'door_locked_shortcut',
      );
      // With unlockedRoomIds excluding room_locked, BFS routes through room_open instead.
      expect(
        TownA1Teacher.doorwayTowardRooms(
          pack: syntheticPack,
          layout: roomA,
          targetRoomIds: {'room_target'},
          unlockedRoomIds: {'room_a', 'room_open', 'room_target'},
        ),
        'door_open_detour',
      );
      // When no unlocked inter-room path exists, falls back to townMap doorway.
      expect(
        TownA1Teacher.doorwayTowardRooms(
          pack: syntheticPack,
          layout: roomA,
          targetRoomIds: {'room_target'},
          unlockedRoomIds: {'room_a', 'room_target'},
        ),
        'door_map',
      );

      // Verify actionableNeedBadges returns actionable badges for an A2 learner.
      final clock = FakeClock();
      final progress = FakeProgressStore(clock: clock);
      final now = clock.nowMs();
      final kitchenItem = esPack.rooms['family_house_kitchen']!.touchAreas
          .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
          .whereType<TownItem>()
          .firstWhere((i) => i.area == NeedArea.hungry);
      progress.put(
        WordRecord(
          w: kitchenItem.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );
      final a2Badges = TownA1Layer.actionableNeedBadges(
        pack: esPack,
        snapshot: _a1Snapshot(
          roomId: 'family_house_front',
          learnerLevel: CefrLevel.a2,
          areaNeeds: {NeedArea.hungry: NeedSeverity.high},
        ),
        progress: progress,
        nowMs: now,
      );
      expect(a2Badges.length, 1);
      expect(a2Badges.first.area, NeedArea.hungry);
      expect(a2Badges.first.targetRoomIds, contains('family_house_kitchen'));
    });

    test('buildRoomEntryBeat uses pointAndFind or sayItBack (not introduce) for in-room due reviews', () {
      final layout = esPack.rooms['family_house_front']!;
      final mama = esPack.npcs['mama']!;
      final frontItem = layout.touchAreas
          .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
          .whereType<TownItem>()
          .first;

      final clock = FakeClock();
      final now = clock.nowMs();
      final earProgress = FakeProgressStore(clock: clock);
      for (final other in esPack.items.values) {
        if (other.level == CefrLevel.a1 &&
            other.progressKey.isNotEmpty &&
            other.progressKey != frontItem.progressKey) {
          earProgress.put(
            WordRecord(
              w: other.progressKey,
              primera: now - 100000,
              ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            ),
          );
        }
      }
      earProgress.put(
        WordRecord(
          w: frontItem.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );

      final earBeat = TownA1Teacher.buildRoomEntryBeat(
        pack: esPack,
        snapshot: _a1Snapshot(roomId: 'family_house_front'),
        layout: layout,
        companion: mama,
        progress: earProgress,
        introducedItemIds: const {},
        nowMs: now,
      );
      expect(earBeat, isNotNull);
      expect(earBeat!.targetItemId, frontItem.id);
      expect(earBeat.mode, TownA1TeachingMode.pointAndFind);

      // Mouth-due item open for speaking uses sayItBack (not introduce).
      final mouthProgress = FakeProgressStore(clock: clock);
      for (final other in esPack.items.values) {
        if (other.level == CefrLevel.a1 &&
            other.progressKey.isNotEmpty &&
            other.progressKey != frontItem.progressKey) {
          mouthProgress.put(
            WordRecord(
              w: other.progressKey,
              primera: now - 100000,
              ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            ),
          );
        }
      }
      mouthProgress.put(
        WordRecord(
          w: frontItem.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
          mouth: SkillRecord(etapa: 1, n: 1, due: now - 1000),
        ),
      );

      final mouthBeat = TownA1Teacher.buildRoomEntryBeat(
        pack: esPack,
        snapshot: _a1Snapshot(roomId: 'family_house_front'),
        layout: layout,
        companion: mama,
        progress: mouthProgress,
        introducedItemIds: const {},
        nowMs: now,
      );
      expect(mouthBeat, isNotNull);
      expect(mouthBeat!.targetItemId, frontItem.id);
      expect(mouthBeat.mode, TownA1TeachingMode.sayItBack);
    });

    testWidgets(
      'tapping Need badges during a live SpeechTurn cancels speech, clears local speaking prompt, lights out-of-room doorway, and prevents stale grading',
      (tester) async {
        _setPhoneView(tester);
        final frontItems = esPack.rooms['family_house_front']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .toList();
        final messyItem = frontItems.firstWhere(
          (i) => i.area == NeedArea.messyHome,
        );
        final tiredItem = frontItems.firstWhere(
          (i) => i.area == NeedArea.tired,
        );
        final kitchenItem = esPack.rooms['family_house_kitchen']!.touchAreas
            .map((ta) => ta.itemId != null ? esPack.items[ta.itemId!] : null)
            .whereType<TownItem>()
            .firstWhere((i) => i.area == NeedArea.hungry);

        final progress = FakeProgressStore();
        final speech = _TrackingSpeechListener(
          results: [messyItem.lemma, tiredItem.lemma],
          instant: false,
        );
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            // The HUD shows two need badges at most, so the second needs
            // come later in the test.
            areaNeeds: {
              NeedArea.messyHome: NeedSeverity.high,
              NeedArea.hungry: NeedSeverity.medium,
            },
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          progress: progress,
          speech: speech,
          reduceMotion: true,
        );
        final now = services.clock.nowMs();
        for (final other in esPack.items.values) {
          if (other.level == CefrLevel.a1 &&
              other.progressKey.isNotEmpty &&
              other.progressKey != messyItem.progressKey &&
              other.progressKey != tiredItem.progressKey &&
              other.progressKey != kitchenItem.progressKey) {
            progress.put(
              WordRecord(
                w: other.progressKey,
                primera: now - 100000,
                ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              ),
            );
          }
        }
        for (final speakingItem in [messyItem, tiredItem]) {
          progress.put(
            WordRecord(
              w: speakingItem.progressKey,
              primera: now - 100000,
              ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
              mouth: SkillRecord(etapa: 1, n: 1, due: now - 1000),
            ),
          );
        }
        progress.put(
          WordRecord(
            w: kitchenItem.progressKey,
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
        final roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // 1. Out-of-room Need badge tap during a live SpeechTurn cancels it,
        // clears effectiveActivePrompt, and lights the target doorway.
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.messyHome)),
        );
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(roomState.effectiveActivePrompt?.dueWordId, messyItem.id);

        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 50));
        expect(speech.listens.length, 1);
        expect(roomState.micState, NocheMicState.listening);

        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.hungry)),
        );
        expect(speech.cancelCount, 1);
        expect(roomState.effectiveActivePrompt, isNull);
        expect(roomState.micState, NocheMicState.ready);
        expect(roomState.activeGuidanceBeat?.targetDoorwayId, isNotNull);

        await tester.pump(const Duration(milliseconds: 500));
        expect(progress.word(messyItem.progressKey)!.mouth.bien, 0);
        expect(progress.word(messyItem.progressKey)!.mouth.n, 1);

        // 2. In-room Need badge tap during a live SpeechTurn cancels the prior
        // turn so its stale result (tiredItem.lemma) never grades the new review.
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            areaNeeds: {
              NeedArea.messyHome: NeedSeverity.high,
              NeedArea.tired: NeedSeverity.high,
            },
          ),
        );
        await tester.pump();
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.messyHome)),
        );
        expect(roomState.effectiveActivePrompt?.dueWordId, messyItem.id);

        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 50));
        expect(speech.listens.length, 2);
        expect(roomState.micState, NocheMicState.listening);

        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.needBadgeKey(NeedArea.tired)),
        );
        expect(speech.cancelCount, 2);
        expect(roomState.effectiveActivePrompt?.kind, TownPromptKind.speaking);
        expect(roomState.effectiveActivePrompt?.dueWordId, tiredItem.id);
        expect(roomState.micState, NocheMicState.ready);

        await tester.pump(const Duration(milliseconds: 500));
        expect(progress.word(tiredItem.progressKey)!.mouth.bien, 0);
        expect(progress.word(tiredItem.progressKey)!.mouth.n, 1);
        expect(roomState.effectiveActivePrompt?.dueWordId, tiredItem.id);
        expect(roomState.micState, NocheMicState.ready);
      },
    );

    test('TownA1Teacher room-entry due lookup with preferredArea: NeedArea.tired does not return an unrelated NeedArea.hungry due word', () {
      final hungryItem = esPack.items.values.firstWhere(
        (i) => i.level == CefrLevel.a1 && i.area == NeedArea.hungry,
      );
      final syntheticRoom = TownRoomLayout(
        id: 'test_hungry_only_room',
        buildingId: 'family_house',
        level: CefrLevel.a1,
        sizeW: 100,
        sizeH: 100,
        touchAreas: [
          TownTouchArea(
            id: 'ta_hungry_only',
            x: 0,
            y: 0,
            w: 50,
            h: 50,
            itemId: hungryItem.id,
          ),
        ],
      );
      final syntheticPack = FakeTownPack(
        language: esPack.language,
        layout: esPack.layout,
        items: esPack.items,
        rooms: {...esPack.rooms, syntheticRoom.id: syntheticRoom},
        npcs: esPack.npcs,
        dialogueRules: esPack.dialogueRules,
        signs: esPack.signs,
      );
      final clock = FakeClock();
      final now = clock.nowMs();
      final progress = FakeProgressStore(clock: clock);
      for (final item in esPack.items.values) {
        if (item.level == CefrLevel.a1 &&
            item.progressKey.isNotEmpty &&
            item.progressKey != hungryItem.progressKey) {
          progress.put(
            WordRecord(
              w: item.progressKey,
              primera: now - 100000,
              ear: SkillRecord(etapa: 3, bien: 2, due: now + 86400000),
            ),
          );
        }
      }
      progress.put(
        WordRecord(
          w: hungryItem.progressKey,
          primera: now - 100000,
          ear: SkillRecord(etapa: 1, due: now - 1000),
        ),
      );

      final snapshot = _a1Snapshot(
        buildingId: 'family_house',
        roomId: syntheticRoom.id,
        areaNeeds: {NeedArea.tired: NeedSeverity.high},
      );
      final mama = esPack.npcs['mama']!;

      final dueBeat = TownA1Teacher.buildRoomEntryBeat(
        pack: syntheticPack,
        snapshot: snapshot,
        layout: syntheticRoom,
        companion: mama,
        progress: progress,
        introducedItemIds: const {},
        nowMs: now,
      );
      expect(dueBeat, isNotNull);
      expect(dueBeat!.activeNeed, NeedArea.tired);
      expect(dueBeat.targetDoorwayId, isNull);
      expect(dueBeat.targetItemId, isNull);

      final recheckBeat = TownA1Teacher.buildRoomEntryBeat(
        pack: syntheticPack,
        snapshot: snapshot,
        layout: syntheticRoom,
        companion: mama,
        progress: progress,
        introducedItemIds: const {},
        localRecheckIds: {hungryItem.progressKey},
      );
      expect(recheckBeat, isNotNull);
      expect(recheckBeat!.activeNeed, NeedArea.tired);
      expect(recheckBeat.targetDoorwayId, isNull);
      expect(recheckBeat.targetItemId, isNull);
    });
  });
}
