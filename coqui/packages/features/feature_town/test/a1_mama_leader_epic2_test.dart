import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/quests/town_porch_script.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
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

FakeTownPack _loadFullEsPack({
  List<TownDialogueRule>? extraRules,
  bool includeQuestSigns = false,
}) {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String &&
          (includeQuestSigns || !e.key.startsWith('quest_')))
        e.key: e.value as String,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  final rules = [
    for (final r in rawRules)
      TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ...?extraRules,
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

final class _ManifestTownPack extends FakeTownPack {
  _ManifestTownPack({
    super.language,
    super.layout,
    super.items,
    super.rooms,
    super.npcs,
    super.dialogueRules,
    super.signs,
    required this.audioManifest,
  });

  final Map<String, Object?> audioManifest;
}

/// A player whose single-clip preload waits for the test while [hold] is on.
class _SlowPreloadClipPlayer extends FakeClipPlayer {
  bool hold = false;
  final List<Completer<void>> _gates = [];

  void release() {
    for (final g in _gates) {
      g.complete();
    }
    _gates.clear();
  }

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = clipIds.toList();
    if (hold && ids.length == 1) {
      final gate = Completer<void>();
      _gates.add(gate);
      await gate.future;
    }
    return super.preload(ids);
  }
}

class _UnrecordedClipPlayer extends FakeClipPlayer {
  _UnrecordedClipPlayer({required this.unrecordedIds});

  final Set<String> unrecordedIds;

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = clipIds.toList();
    preloaded.addAll(ids);
    // A clip with no recording fails its preload; only that marks it unrecorded.
    return [
      for (final id in {...ids})
        if (unrecordedIds.contains(id)) id,
    ];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    played.add(clipId);
    playedRates.add(1.0);
    return !unrecordedIds.contains(clipId);
  }
}

TownSnapshot _a1Snapshot({
  String buildingId = 'family_house',
  String roomId = 'family_house_front',
  TownTimeBlock timeBlock = TownTimeBlock.morning,
  Map<NeedArea, NeedSeverity> areaNeeds = const {},
}) => TownSnapshot(
  currentBuildingId: buildingId,
  currentRoomId: roomId,
  timeBlock: timeBlock,
  townDay: 1,
  learnerLevel: CefrLevel.a1,
  areaNeeds: areaNeeds,
  money: 20,
  appearance: CreatorCatalog.defaultKidAppearance,
  unlockedBuildingIds: const {'family_house', 'town_square'},
);

void _setPhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _phoneHarness({required TownRoomScreen screen}) => MaterialApp(
  theme: coquiTheme(),
  home: MediaQuery(
    data: const MediaQueryData(
      size: Size(390, 844),
      padding: EdgeInsets.only(top: 64, bottom: 96),
    ),
    child: Scaffold(body: screen),
  ),
);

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

  group('Epic 2: Mamá active toddler leader loop', () {
    testWidgets(
      'Mamá walks to shown prop, celebrates on tap without quiz, transitions to Ask/Find after 2 props, walks to correct on wrong tap, and leads to doorway when room props met',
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
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // Room entry with reduceMotion: false sets companionTarget toward the
        // first unmet askable prop and enters walk pose.
        expect(state.companionTarget, isNotNull);
        expect(state.companionPose, TownNpcPose.walk);

        final startPos = state.companionPosition!;
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          if (state.companionTarget == null) break;
        }
        expect(state.companionTarget, isNull);
        expect(state.companionPosition != startPos, isTrue);
        expect(state.companionPose, TownNpcPose.kneeling);

        // Tap 1 on an unmet askable prop (window): Mamá walks there and shows it.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        expect(state.activeGuidanceBeat?.targetItemId, 'item_window');
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);

        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          if (state.companionTarget == null) break;
        }
        expect(state.companionPose, TownNpcPose.kneeling);

        // Tap 2 on the shown prop (window): celebrates warmly & credits progress
        // right away (no quiz popup after 1 prop), then leads to next unmet prop.
        clips.played.clear();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['item_window']!,
          ),
          isTrue,
        );
        expect(state.effectiveActivePrompt, isNull);
        expect(clips.played, isNotEmpty);

        // Show & tap chair (far from window; zoom out to overview so across-porch props stay in view) ->
        // transitions smoothly to Ask / Find (listening prompt)!
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        await tester.pump();
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          if (state.companionTarget == null) break;
        }
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        await tester.pump();

        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['item_chair']!,
          ),
          isTrue,
        );
        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);

        // Wrong tap during Ask/Find sends Mamá walking over to the target prop
        // and kneeling to show it (`heldCorrectionItemId`).
        final askTargetId = state.effectiveActivePrompt!.dueWordId!;
        final wrongArea = esPack.rooms['family_house_front']!.touchAreas
            .firstWhere(
              (ta) =>
                  ta.itemId != null &&
                  ta.itemId != askTargetId &&
                  !TownA1Teacher.touchAreaOverlapsDoorway(
                    ta,
                    esPack.rooms['family_house_front']!,
                  ),
            );
        await tapScenePixel(tester, 0, 0, area: wrongArea.id);
        await tester.pump();
        expect(state.heldCorrectionItemId, askTargetId);
        expect(state.companionTarget, isNotNull);
        expect(state.companionPose, TownNpcPose.walk);
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          if (state.companionTarget == null) break;
        }
        expect(state.companionTarget, isNull);
        expect(state.companionPose, TownNpcPose.kneeling);

        // Dismiss prompt and mark remaining askable room props met except
        // drinking_glass, then Show -> Cheer drinking_glass -> Mamá walks to
        // the next-room doorway!
        await tester.tap(find.byKey(TownRoomScreen.walkAwayButtonKey));
        await tester.pump();
        for (final prop in TownA1Teacher.askableRoomProps(
          pack: esPack,
          layout: esPack.rooms['family_house_front']!,
        )) {
          if (prop.id == 'item_drinking_glass') continue;
          TownA1Layer.recordWordMetInProgress(progress, prop.id);
        }
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          if (state.companionTarget == null) break;
        }
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_drinking_glass');
        await tester.pump();
        expect(state.activeGuidanceBeat?.targetDoorwayId, 'door_to_living');
        expect(state.companionTarget, isNotNull);
      },
    );

    testWidgets(
      'Front door first tap knocks and stays in family_house_front until call_abuela + everyone_thirsty unlock it, then tapping enters living room',
      (tester) async {
        _setPhoneView(tester);
        final porchPack = _loadFullEsPack(includeQuestSigns: true);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId, :final roomId)) {
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: roomId,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: eng.state.currentBuildingId,
                toBuildingId: buildingId,
                roomId: roomId ?? '',
              );
            }
            return const TownNoOpEvent();
          },
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: porchPack,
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

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final door = porchPack.rooms['family_house_front']!.doorways.firstWhere(
          (d) => d.id == 'door_to_living',
        );
        final doorRect = state.currentVisualBundle!.doorwayRect(door);

        clips.played.clear();
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w / 2,
          doorRect.y + doorRect.h / 2,
        );
        await tester.pump();

        expect(engine.state.currentRoomId, 'family_house_front');
        expect(
          state.roomPlayController?.snapshot.isGatedDoorwayUnlocked,
          isFalse,
        );
        expect(state.effectiveActivePrompt, isNull);

        // Walking near Mamá after knocking MUST NOT credit verb_come_imp.
        final mamaAfterDoor = state.companionPosition!;
        final nearMama = state.currentVisualBundle!.runtime.clampToWalkable(
          mamaAfterDoor.x,
          mamaAfterDoor.y + 18,
        );
        final nearPt = state.currentVisualBundle!.is3dRoom
            ? state.currentVisualBundle!.projectFloorPoint(
                nearMama.x,
                nearMama.y,
                corner: state.activeRoomCorner,
              )
            : nearMama;
        await tapScenePixel(tester, nearPt.x, nearPt.y);
        await tester.pump();
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            porchPack.items['verb_come_imp']!,
          ),
          isFalse,
        );

        // Completing call_abuela + everyone_thirsty unlocks door_to_living.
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
        ctrl.useFixture(TownPorchScript.kidChairFixtureId);
        await tester.pump();
        expect(ctrl.snapshot.isGatedDoorwayUnlocked, isTrue);

        // Tapping door_to_living enters family_house_living.
        await tapScenePixel(
          tester,
          doorRect.x + doorRect.w / 2,
          doorRect.y + doorRect.h / 2,
        );
        await tester.pump();
        expect(engine.state.currentRoomId, 'family_house_living');
      },
    );

    testWidgets(
      'Idle ~10s nudge falling back to generic poke or silence does NOT credit verb_come_imp, and family greeting credits phrase_hello cleanly',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId, :final roomId)) {
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: roomId,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: eng.state.currentBuildingId,
                toBuildingId: buildingId,
                roomId: roomId ?? '',
              );
            }
            return const TownNoOpEvent();
          },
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
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        // Wait 10 seconds of idle time -> idle nudge triggers & sets target,
        // falling back to a generic poke line (no come cue).
        clips.played.clear();
        await tester.pump(const Duration(seconds: 10));
        expect(state.activeGuidanceBeat?.targetItemId, isNotNull);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);
        expect(state.activeGuidanceBeat?.introducesComeVerb, isFalse);

        // Walk near Mamá (floor beside her feet, <= 36px): generic poke MUST
        // NOT credit verb_come_imp!
        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final mamaPos = state.companionPosition!;
        final nearMama = state.currentVisualBundle!.runtime.clampToWalkable(
          mamaPos.x,
          mamaPos.y + 18,
        );
        final nearPt = state.currentVisualBundle!.is3dRoom
            ? state.currentVisualBundle!.projectFloorPoint(
                nearMama.x,
                nearMama.y,
                corner: state.activeRoomCorner,
              )
            : nearMama;
        await tapScenePixel(tester, nearPt.x, nearPt.y);
        await tester.pump();
        expect(
          state.playerPosition,
          isNot(equals(esPack.rooms['family_house_front']!.spots['spawn'])),
        );
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['verb_come_imp']!,
          ),
          isFalse,
        );
        expect(state.effectiveActivePrompt, isNull);

        // Travel to family_house_kitchen (where abuela is present in morning) ->
        // room change with family NPC credits phrase_hello without quiz popup!
        engine.dispatch(
          const TravelTo('family_house', roomId: 'family_house_kitchen'),
        );
        await tester.pump();
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['phrase_hello']!,
          ),
          isTrue,
        );
        expect(state.effectiveActivePrompt, isNull);

        // Tapping abuela directly also credits item_grandparent cleanly.
        await tapScenePixel(tester, 0, 0, npc: 'abuela');
        await tester.pump();
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            esPack.items['item_grandparent']!,
          ),
          isTrue,
        );
        expect(state.effectiveActivePrompt, isNull);
      },
    );

    testWidgets(
      'Idle ~10s nudge with silence (no beckon/poke rules) does NOT credit verb_come_imp on walk-over',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final silentPack = FakeTownPack(
          language: esPack.language,
          layout: esPack.layout,
          items: esPack.items,
          rooms: esPack.rooms,
          npcs: esPack.npcs,
          dialogueRules: esPack.dialogueRules
              .where(
                (r) =>
                    r.criteria['event'] != 'poke' &&
                    r.criteria['event'] != 'warm_poke' &&
                    r.criteria['event'] != 'come' &&
                    r.criteria['event'] != 'beckon' &&
                    r.criteria['event'] != 'room_move',
              )
              .toList(),
          signs: esPack.signs,
        );
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: silentPack,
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

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        await tester.pump(const Duration(seconds: 10));
        expect(state.activeGuidanceBeat?.targetItemId, isNotNull);
        expect(state.activeGuidanceBeat?.text, isEmpty);
        expect(state.activeGuidanceBeat?.introducesComeVerb, isFalse);

        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final mamaPos = state.companionPosition!;
        final nearMama = state.currentVisualBundle!.runtime.clampToWalkable(
          mamaPos.x,
          mamaPos.y + 18,
        );
        final nearPt = state.currentVisualBundle!.is3dRoom
            ? state.currentVisualBundle!.projectFloorPoint(
                nearMama.x,
                nearMama.y,
                corner: state.activeRoomCorner,
              )
            : nearMama;
        await tapScenePixel(tester, nearPt.x, nearPt.y);
        await tester.pump();
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            silentPack.items['verb_come_imp']!,
          ),
          isFalse,
        );
      },
    );

    testWidgets(
      'Idle ~10s nudge with an actual come/beckon cue followed by walking near Mamá credits verb_come_imp cleanly',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final comePack = _loadFullEsPack(
          extraRules: [
            TownDialogueRule(
              id: 'rule_a1_mama_come_01',
              criteria: const {
                'event': 'come',
                'speaker': 'mama',
                'level': 'a1',
              },
              template: '¡Ven aquí!',
              clipId: 'a1_mama_come_01',
            ),
          ],
        );
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(roomId: 'family_house_front'),
        );

        await tester.pumpWidget(
          _phoneHarness(
            screen: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: comePack,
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

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        clips.played.clear();
        await tester.pump(const Duration(seconds: 10));
        expect(state.activeGuidanceBeat?.text, '¡Ven aquí!');
        expect(state.activeGuidanceBeat?.introducesComeVerb, isTrue);

        state.setCameraZoom(1, pin: true);
        await tester.pump();
        final mamaPos = state.companionPosition!;
        final nearMama = state.currentVisualBundle!.runtime.clampToWalkable(
          mamaPos.x,
          mamaPos.y + 18,
        );
        final nearPt = state.currentVisualBundle!.is3dRoom
            ? state.currentVisualBundle!.projectFloorPoint(
                nearMama.x,
                nearMama.y,
                corner: state.activeRoomCorner,
              )
            : nearMama;
        await tapScenePixel(tester, nearPt.x, nearPt.y);
        await tester.pump();
        expect(
          TownA1Layer.isItemMetInProgress(
            progress,
            comePack.items['verb_come_imp']!,
          ),
          isTrue,
        );
        expect(state.effectiveActivePrompt, isNull);
      },
    );

    testWidgets(
      'messyHome need cue speaks at most once per episode and never loops on Mamá tap',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _a1Snapshot(
            roomId: 'family_house_front',
            areaNeeds: const {NeedArea.messyHome: NeedSeverity.high},
          ),
        );
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          progress: progress,
          reduceMotion: true,
        );
        final now = services.clock.nowMs();
        // Mark item_house met and due for review under NeedArea.messyHome.
        progress.put(
          WordRecord(
            w: 'item_house',
            primera: now - 50000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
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

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // Room entry spoke messyHome need cue once and targeted item_house.
        const messyNeedClips = {
          'a1_need_messyHome',
          'a1_mama_need_messyHome_01',
          'a1_mama_need_messyHome_02',
          'a1_mama_need_messyHome_03',
          'a1_mama_need_messyHome_04',
        };
        expect(clips.played.where(messyNeedClips.contains).length, 1);
        expect(state.a1LineDeck.hasSpokenNeedCue(NeedArea.messyHome), isTrue);
        expect(state.activeGuidanceBeat?.targetItemId, 'item_house');

        // Tapping Mamá MUST NOT repeat any messyHome need cue — immediately asks
        // the due prop (item_house)!
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        expect(clips.played.where(messyNeedClips.contains), isEmpty);
        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(state.effectiveActivePrompt?.dueWordId, 'item_house');
      },
    );

    testWidgets(
      'Idle ~10s nudge highlights unmet prop without crediting on first tap: first tap models word, second tap celebrates & credits',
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
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // The camera no longer frames the guided prop: view the whole room.
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        // a) Waiting for the idle nudge highlights an unmet prop with
        //    isWordModeled == false.
        await tester.pump(const Duration(seconds: 10));
        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        final targetItemId = state.activeGuidanceBeat?.targetItemId;
        expect(targetItemId, isNotNull);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);
        expect(state.activeGuidanceBeat?.isWordModeled, isFalse);

        final targetItem = esPack.items[targetItemId]!;
        final targetArea = esPack.rooms['family_house_front']!.touchAreas
            .firstWhere((ta) => ta.itemId == targetItemId);

        // b) First tap on the idle-highlighted prop models/speaks its word
        //    and does NOT mark progress met yet.
        clips.played.clear();
        await tapScenePixel(tester, 0, 0, area: targetArea.id);
        await tester.pump();

        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        expect(state.activeGuidanceBeat?.targetItemId, targetItemId);
        expect(state.activeGuidanceBeat?.isWordModeled, isTrue);
        expect(clips.played, isNotEmpty);
        expect(TownA1Layer.isItemMetInProgress(progress, targetItem), isFalse);

        // c) Second tap on the now-modeled prop celebrates warmly and credits
        //    progress in ProgressStore.
        clips.played.clear();
        await tapScenePixel(tester, 0, 0, area: targetArea.id);
        await tester.pump();

        expect(TownA1Layer.isItemMetInProgress(progress, targetItem), isTrue);
        expect(clips.played, isNotEmpty);
        expect(state.effectiveActivePrompt, isNull);
      },
    );

    testWidgets(
      'Tapping Mamá after idle nudge models the idle-highlighted prop before starting Point & Find',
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
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // The camera no longer frames the guided prop: view the whole room.
        state.setCameraZoom(1, pin: true);
        await tester.pump();

        await tester.pump(const Duration(seconds: 10));
        final targetItemId = state.activeGuidanceBeat!.targetItemId!;
        expect(state.activeGuidanceBeat?.isWordModeled, isFalse);

        // Tap 1 on Mamá after idle nudge: models the prop's word first.
        clips.played.clear();
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        expect(state.effectiveActivePrompt, isNull);
        expect(state.activeGuidanceBeat?.mode, TownA1TeachingMode.introduce);
        expect(state.activeGuidanceBeat?.targetItemId, targetItemId);
        expect(state.activeGuidanceBeat?.isWordModeled, isTrue);
        expect(clips.played, isNotEmpty);

        // Tap 2 on Mamá: now starts Point & Find for that modeled prop.
        await tester.tap(find.byKey(TownRoomScreen.npcKey('mama')));
        await tester.pump();

        expect(state.effectiveActivePrompt?.kind, TownPromptKind.listening);
        expect(state.effectiveActivePrompt?.dueWordId, targetItemId);
      },
    );

    testWidgets(
      'Opening items drawer cancels idle nudge, and closing it rearms Mamá idle guidance',
      (tester) async {
        _setPhoneView(tester);
        final progress = FakeProgressStore();
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            _a1Snapshot(roomId: 'family_house_front'),
            ownedHomeItems: const ['radio'],
          ),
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
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.activeGuidanceBeat?.isRoomGreeting, isTrue);

        await tester.tap(find.byKey(TownRoomScreen.itemsDrawerToggleKey));
        await tester.pump();
        expect(
          find.byKey(TownRoomScreen.placeItemKey('radio')),
          findsOneWidget,
        );
        clips.played.clear();

        await tester.pump(
          TownMotion.idleNudgeDelay + const Duration(seconds: 2),
        );
        expect(state.activeGuidanceBeat?.isRoomGreeting, isTrue);
        expect(clips.played, isEmpty);

        await tester.tap(find.byKey(TownRoomScreen.itemsDrawerToggleKey));
        await tester.pump();
        expect(find.byKey(TownRoomScreen.placeItemKey('radio')), findsNothing);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isTrue);

        await tester.pump(TownMotion.idleNudgeDelay);
        expect(state.activeGuidanceBeat?.targetItemId, isNotNull);
        expect(state.activeGuidanceBeat?.isRoomGreeting, isFalse);
        expect(clips.played, isNotEmpty);
      },
    );
  });

  group('Epic 2: TownA1LineDeck, recorded-clip filtering & askable props', () {
    test('TownA1LineDeck never repeats back-to-back, avoids last 3 on non-teaching, cycles full deck, respects cooldowns, and stays silent when exhausted', () {
      final deck = TownA1LineDeck(rng: Mulberry32(42));
      final r1 = TownDialogueRule(
        id: 'r1',
        criteria: const {'event': 'poke'},
        template: 'Uno',
        clipId: 'c1',
      );
      final r2 = TownDialogueRule(
        id: 'r2',
        criteria: const {'event': 'poke'},
        template: 'Dos',
        clipId: 'c2',
      );
      final r3 = TownDialogueRule(
        id: 'r3',
        criteria: const {'event': 'poke'},
        template: 'Tres',
        clipId: 'c3',
      );
      final r4 = TownDialogueRule(
        id: 'r4',
        criteria: const {'event': 'poke'},
        template: 'Cuatro',
        clipId: 'c4',
        cooldownTicks: 3,
      );

      final firstCycle = <String>[];
      for (var i = 0; i < 4; i++) {
        final picked = deck.pickRule(
          poolKey: 'poke:mama',
          candidates: [r1, r2, r3, r4],
          isTeachingLine: false,
        );
        expect(picked, isNotNull);
        firstCycle.add(picked!.id);
      }
      // Cycles through every variant before reshuffling.
      expect(firstCycle.toSet(), {'r1', 'r2', 'r3', 'r4'});

      // Never repeats within last 3 non-teaching lines, and respects r4 cooldown.
      for (var i = 0; i < 8; i++) {
        final prev3 = deck.recentNormalizedLines.length <= 3
            ? deck.recentNormalizedLines.toSet()
            : deck.recentNormalizedLines
                  .sublist(deck.recentNormalizedLines.length - 3)
                  .toSet();
        final picked = deck.pickRule(
          poolKey: 'poke:mama',
          candidates: [r1, r2, r3, r4],
          isTeachingLine: false,
        );
        expect(picked, isNotNull);
        expect(
          prev3.contains(TownA1LineDeck.normalizeText(picked!.template)),
          isFalse,
        );
      }

      // Exact cooldownTicks boundary: blocked while (_turn - lastTurn) < cooldownTicks,
      // and eligible again once (_turn - lastTurn) == cooldownTicks.
      final cooldownDeck = TownA1LineDeck(rng: Mulberry32(11));
      final cooldownRule = TownDialogueRule(
        id: 'r_cd',
        criteria: const {'event': 'poke'},
        template: 'Cuatro',
        clipId: 'c4',
        cooldownTicks: 3,
      );
      expect(
        cooldownDeck
            .pickRule(
              poolKey: 'cd',
              candidates: [cooldownRule],
              isTeachingLine: false,
            )
            ?.id,
        'r_cd',
      );
      // _turn == 1, lastTurn == 1 => delta 0 < 3 (blocked)
      expect(
        cooldownDeck.pickRule(
          poolKey: 'cd',
          candidates: [cooldownRule],
          isTeachingLine: false,
        ),
        isNull,
      );
      // delta 1 < 3 (blocked)
      cooldownDeck.recordSpoken('Otro uno');
      expect(
        cooldownDeck.pickRule(
          poolKey: 'cd',
          candidates: [cooldownRule],
          isTeachingLine: false,
        ),
        isNull,
      );
      // delta 2 < 3 (blocked)
      cooldownDeck.recordSpoken('Otro dos');
      expect(
        cooldownDeck.pickRule(
          poolKey: 'cd',
          candidates: [cooldownRule],
          isTeachingLine: false,
        ),
        isNull,
      );
      // delta 3 == cooldownTicks (eligible again)
      cooldownDeck.recordSpoken('Otro tres');
      expect(
        cooldownDeck
            .pickRule(
              poolKey: 'cd',
              candidates: [cooldownRule],
              isTeachingLine: false,
            )
            ?.id,
        'r_cd',
      );

      // Single-line pool returns null (stays silent) instead of repeating twice in a row.
      final soloDeck = TownA1LineDeck(rng: Mulberry32(7));
      final firstSolo = soloDeck.pickRule(
        poolKey: 'solo',
        candidates: [r1],
        isTeachingLine: false,
      );
      expect(firstSolo?.id, 'r1');
      final secondSolo = soloDeck.pickRule(
        poolKey: 'solo',
        candidates: [r1],
        isTeachingLine: false,
      );
      expect(secondSolo, isNull);

      // Need episode tracking clears when need returns to none.
      deck.markNeedCueSpoken(NeedArea.messyHome);
      expect(deck.hasSpokenNeedCue(NeedArea.messyHome), isTrue);
      deck.syncActiveNeeds({NeedArea.messyHome: NeedSeverity.low});
      expect(deck.hasSpokenNeedCue(NeedArea.messyHome), isTrue);
      deck.syncActiveNeeds({NeedArea.messyHome: NeedSeverity.none});
      expect(deck.hasSpokenNeedCue(NeedArea.messyHome), isFalse);
    });

    test('filterForStageLength prefers short toddler lines at A1-1/A1-2 and skips future a1Stage rules', () {
      final shortRule = TownDialogueRule(
        id: 'short',
        criteria: const {'event': 'greet', 'a1Stage': 'a1_1'},
        template: '¡Buenos días!',
        clipId: 'c_short',
      );
      final longRule = TownDialogueRule(
        id: 'long',
        criteria: const {'event': 'greet', 'a1Stage': 'a1_1'},
        template: '¡Buenos días! Hoy vamos a mirar todas las cosas en la sala juntos.',
        clipId: 'c_long',
      );
      final futureRule = TownDialogueRule(
        id: 'future',
        criteria: const {'event': 'greet', 'a1Stage': 'a1_5'},
        template: 'Hola.',
        clipId: 'c_future',
      );

      final early = TownA1Teacher.filterForStageLength([
        longRule,
        futureRule,
        shortRule,
      ], activeStageOrder: 0);
      expect(early.map((r) => r.id).toList(), ['short']);

      final later = TownA1Teacher.filterForStageLength([
        longRule,
        futureRule,
        shortRule,
      ], activeStageOrder: 4);
      expect(later.map((r) => r.id).toSet(), {'long', 'future', 'short'});
    });

    test('audioManifest recorded==false skips unrecorded rules and matches fallback subtitle to 1-word clip', () {
      final mama = esPack.npcs['mama']!;
      final room = esPack.rooms['family_house_front']!;
      final windowItem = esPack.items['item_window']!;
      final packWithManifest = _ManifestTownPack(
        language: esPack.language,
        layout: esPack.layout,
        items: esPack.items,
        rooms: esPack.rooms,
        npcs: esPack.npcs,
        dialogueRules: [
          TownDialogueRule(
            id: 'intro_unrecorded',
            criteria: const {
              'event': 'intro',
              'speaker': 'mama',
              'itemId': 'item_window',
            },
            template: 'Mira esta oración larga que no está grabada todavía.',
            clipId: 'clip_intro_unrecorded',
          ),
          TownDialogueRule(
            id: 'listen_unrecorded',
            criteria: const {
              'event': 'listen_prompt',
              'speaker': 'mama',
              'skill': 'ear',
            },
            template: '¿Dónde está {item} en la casa grande?',
            clipId: 'clip_listen_unrecorded',
            dueWordSlot: 'item',
          ),
          TownDialogueRule(
            id: 'poke_unrecorded',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
            template: 'Línea no grabada',
            clipId: 'clip_poke_unrecorded',
          ),
          TownDialogueRule(
            id: 'poke_recorded',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
            template: '¡Aquí estoy!',
            clipId: 'clip_poke_recorded',
          ),
        ],
        signs: esPack.signs,
        audioManifest: {
          'clip_intro_unrecorded': {
            'metadata': {'recorded': false},
          },
          'clip_listen_unrecorded': {
            'metadata': {'recorded': false},
          },
          'clip_poke_unrecorded': {
            'metadata': {'recorded': false},
          },
          'clip_poke_recorded': {
            'metadata': {'recorded': true},
          },
          'a1_tap_window': {
            'metadata': {'recorded': true},
          },
        },
      );

      expect(
        TownA1Teacher.isClipRecorded(packWithManifest, 'clip_poke_recorded'),
        isTrue,
      );
      expect(
        TownA1Teacher.isClipRecorded(packWithManifest, 'clip_poke_unrecorded'),
        isFalse,
      );

      // Skips unrecorded poke rule in favor of recorded one.
      final poke = TownA1Layer.selectWarmPokeRule(
        pack: packWithManifest,
        companion: mama,
      );
      expect(poke?.id, 'poke_recorded');

      // Intro falls back to 1-word item clip and matching 1-word label.
      final intro = TownA1Teacher.resolveIntroduceLine(
        pack: packWithManifest,
        speaker: mama,
        targetItem: windowItem,
        room: room,
      );
      expect(intro.clipId, 'a1_tap_window');
      expect(intro.text, 'la ventana');

      // Listening falls back to 1-word item clip and matching 1-word label.
      final listen = TownA1Layer.buildA1InteractionPrompt(
        pack: packWithManifest,
        targetItem: windowItem,
        skill: Skill.ear,
        quietMode: false,
        speaker: mama,
        room: room,
      );
      expect(listen.clipId, 'a1_tap_window');
      expect(listen.text, 'la ventana');
    });

    testWidgets(
      'live play() returning false on intro rule updates visible subtitle to match fallback 1-word clip',
      (tester) async {
        _setPhoneView(tester);
        final clips = _UnrecordedClipPlayer(
          unrecordedIds: const {'a1_mama_intro_window'},
        );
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
                reduceMotion: true,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        clips.played.clear();
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        await tester.pump();

        // The unrecorded clip fails its preload, so the recorded variant plays.
        expect(clips.played, ['a1_mama_intro_window_v2']);
        expect(state.activeGuidanceBeat?.text, 'Esta es la ventana.');
        expect(state.companionPokeText, 'Esta es la ventana.');
      },
    );

    testWidgets(
      'a faded caption shows again when the next line starts after a slow preload',
      (tester) async {
        _setPhoneView(tester);
        final clips = _SlowPreloadClipPlayer();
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
                reduceMotion: false,
              ),
              spritePack: creators,
              worldSprites: world,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();

        final banner = find.byKey(TownRoomScreen.companionWarmBannerKey);
        // A first line plays; its caption then fades out completely.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
        expect(banner, findsNothing);

        clips.hold = true;
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_window');
        await tester.pump();
        expect(banner, findsNothing);

        clips.hold = false;
        clips.release();
        await tester.pump();
        await tester.pump();
        expect(banner, findsOneWidget);
      },
    );

    test('isAskablePhysicalProp excludes abstract/non-prop items, doorway-overlapping props, and ambiguously overlapped touch areas', () {
      final room = TownRoomLayout(
        id: 'test_room',
        buildingId: 'family_house',
        level: CefrLevel.a1,
        sizeW: 216,
        sizeH: 384,
        spots: const {'spawn': (x: 108.0, y: 300.0)},
        doorways: [
          TownRoomDoorway(
            id: 'door_out',
            targetKind: TownDoorwayTargetKind.townMap,
            direction: TownDoorwayDirection.exit,
            x: 20,
            y: 100,
            w: 40,
            h: 60,
          ),
        ],
        touchAreas: const [
          TownTouchArea(
            id: 'ta_door',
            itemId: 'item_door',
            x: 20,
            y: 100,
            w: 40,
            h: 60,
          ),
          TownTouchArea(
            id: 'ta_afternoon',
            itemId: 'item_afternoon',
            x: 80,
            y: 80,
            w: 30,
            h: 30,
          ),
          TownTouchArea(
            id: 'ta_overlap_a',
            itemId: 'item_chair',
            x: 120,
            y: 180,
            w: 30,
            h: 30,
          ),
          TownTouchArea(
            id: 'ta_overlap_b',
            itemId: 'item_table',
            x: 121,
            y: 181,
            w: 28,
            h: 28,
          ),
          TownTouchArea(
            id: 'ta_clear_window',
            itemId: 'item_window',
            x: 160,
            y: 100,
            w: 30,
            h: 40,
          ),
        ],
      );

      final items = {
        'item_door': TownItem(
          id: 'item_door',
          lemma: 'puerta',
          kind: ItemKind.word,
          level: CefrLevel.a1,
        ),
        'item_afternoon': TownItem(
          id: 'item_afternoon',
          lemma: 'tarde',
          kind: ItemKind.word,
          level: CefrLevel.a1,
        ),
        'item_chair': TownItem(
          id: 'item_chair',
          lemma: 'silla',
          kind: ItemKind.word,
          level: CefrLevel.a1,
        ),
        'item_table': TownItem(
          id: 'item_table',
          lemma: 'mesa',
          kind: ItemKind.word,
          level: CefrLevel.a1,
        ),
        'item_window': TownItem(
          id: 'item_window',
          lemma: 'ventana',
          kind: ItemKind.word,
          level: CefrLevel.a1,
        ),
      };
      final pack = FakeTownPack(items: items, rooms: {'test_room': room});

      expect(
        TownA1Teacher.isAskablePhysicalProp(
          item: items['item_door']!,
          layout: room,
        ),
        isFalse,
      );
      expect(
        TownA1Teacher.isAskablePhysicalProp(
          item: items['item_afternoon']!,
          layout: room,
        ),
        isFalse,
      );
      expect(
        TownA1Teacher.isAskablePhysicalProp(
          item: items['item_chair']!,
          layout: room,
        ),
        isFalse,
      );
      expect(
        TownA1Teacher.isAskablePhysicalProp(
          item: items['item_table']!,
          layout: room,
        ),
        isFalse,
      );
      expect(
        TownA1Teacher.isAskablePhysicalProp(
          item: items['item_window']!,
          layout: room,
        ),
        isTrue,
      );
      expect(
        TownA1Teacher.askableRoomProps(
          pack: pack,
          layout: room,
        ).map((i) => i.id).toList(),
        ['item_window'],
      );

      // Abstract, doorway-excluded, and ambiguously-overlapped items all remain
      // learnable via the non-prop fallback-chip path, while askable props stay
      // on the physical prop path.
      final nonPropProgress = FakeProgressStore();
      final surfacedNonPropIds = <String>[];
      while (true) {
        final nonProp = TownA1Teacher.nextUnmetNonPropA1Item(
          pack: pack,
          layout: room,
          snapshot: _a1Snapshot(roomId: 'test_room'),
          progress: nonPropProgress,
        );
        if (nonProp == null) break;
        surfacedNonPropIds.add(nonProp.id);
        TownA1Layer.recordWordMetInProgress(nonPropProgress, nonProp.id);
      }
      expect(
        surfacedNonPropIds,
        containsAll([
          'item_door',
          'item_afternoon',
          'item_chair',
          'item_table',
        ]),
      );
      expect(surfacedNonPropIds, isNot(contains('item_window')));
    });

    test('cueIntroducesComeVerb, warm-poke placeholder skipping, and fallback recency recording', () {
      final mama = esPack.npcs['mama']!;
      final room = esPack.rooms['family_house_front']!;
      final windowItem = esPack.items['item_window']!;

      expect(
        TownA1Teacher.cueIntroducesComeVerb(
          pack: esPack,
          rule: TownDialogueRule(
            id: 'come_rule',
            criteria: const {'event': 'come', 'speaker': 'mama'},
            template: 'Acércate',
          ),
          spokenText: '',
        ),
        isFalse,
      );
      expect(
        TownA1Teacher.cueIntroducesComeVerb(
          pack: esPack,
          rule: TownDialogueRule(
            id: 'come_rule',
            criteria: const {'event': 'come', 'speaker': 'mama'},
            template: 'Acércate',
          ),
          spokenText: 'Acércate',
        ),
        isTrue,
      );
      expect(
        TownA1Teacher.cueIntroducesComeVerb(
          pack: esPack,
          rule: TownDialogueRule(
            id: 'poke_rule',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
            template: '¡Aquí estoy!',
          ),
          spokenText: '¡Aquí estoy!',
        ),
        isFalse,
      );
      expect(
        TownA1Teacher.cueIntroducesComeVerb(
          pack: esPack,
          spokenText: '¡Ven aquí!',
        ),
        isTrue,
      );

      final packWithTemplatedPoke = _ManifestTownPack(
        language: esPack.language,
        layout: esPack.layout,
        items: esPack.items,
        rooms: esPack.rooms,
        npcs: esPack.npcs,
        dialogueRules: [
          TownDialogueRule(
            id: 'poke_slot',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
            template: 'Mira {item}',
            clipId: 'c_slot',
          ),
          TownDialogueRule(
            id: 'poke_plain',
            criteria: const {'event': 'poke', 'speaker': 'mama'},
            template: '¡Aquí estoy!',
            clipId: 'c_plain',
          ),
          TownDialogueRule(
            id: 'listen_unrecorded_a',
            criteria: const {
              'event': 'listen_prompt',
              'speaker': 'mama',
              'skill': 'ear',
            },
            template: 'Busca {item} primero.',
            clipId: 'clip_listen_unrecorded_a',
            dueWordSlot: 'item',
          ),
          TownDialogueRule(
            id: 'listen_unrecorded_b',
            criteria: const {
              'event': 'listen_prompt',
              'speaker': 'mama',
              'skill': 'ear',
            },
            template: 'Señala {item} ahora.',
            clipId: 'clip_listen_unrecorded_b',
            dueWordSlot: 'item',
          ),
        ],
        signs: esPack.signs,
        audioManifest: {
          'c_slot': {
            'metadata': {'recorded': true},
          },
          'c_plain': {
            'metadata': {'recorded': true},
          },
          'clip_listen_unrecorded_a': {
            'metadata': {'recorded': false},
          },
          'clip_listen_unrecorded_b': {
            'metadata': {'recorded': false},
          },
          'a1_tap_window': {
            'metadata': {'recorded': true},
          },
        },
      );

      final warm = TownA1Layer.selectWarmPokeRule(
        pack: packWithTemplatedPoke,
        companion: mama,
      );
      expect(warm?.id, 'poke_plain');

      final deck = TownA1LineDeck(rng: Mulberry32(9));
      final prompt = TownA1Layer.buildA1InteractionPrompt(
        pack: packWithTemplatedPoke,
        targetItem: windowItem,
        skill: Skill.ear,
        quietMode: false,
        speaker: mama,
        room: room,
        lineDeck: deck,
      );
      expect(prompt.text, 'la ventana');
      expect(prompt.clipId, 'a1_tap_window');
      expect(deck.lastSpokenNormalized, 'la ventana');
    });

    test('excluded doorway items (item_bedroom, item_bathroom) remain reachable via nextUnmetNonPropA1Item once A1-9 is unlocked', () {
      final allPropIds = TownA1Teacher.allRoomPropItemIds(esPack);
      final askablePropIds = TownA1Teacher.allAskableRoomPropItemIds(esPack);
      expect(allPropIds, containsAll(['item_bedroom', 'item_bathroom']));
      expect(askablePropIds.contains('item_bedroom'), isFalse);
      expect(askablePropIds.contains('item_bathroom'), isFalse);

      final progress = FakeProgressStore();
      for (final item in esPack.items.values) {
        if (item.level != CefrLevel.a1) continue;
        if (item.id == 'item_bedroom' || item.id == 'item_bathroom') continue;
        TownA1Layer.recordWordMetInProgress(progress, item.id);
      }

      final unlocked = TownA1Layer.computeUnlockedA1Stages(
        pack: esPack,
        progress: progress,
      );
      expect(unlocked, contains('a1_9'));

      final bedroomItem = TownA1Teacher.nextUnmetNonPropA1Item(
        pack: esPack,
        layout: esPack.rooms['family_house_bedroom']!,
        snapshot: _a1Snapshot(roomId: 'family_house_bedroom'),
        progress: progress,
      );
      expect(bedroomItem?.id, 'item_bedroom');

      TownA1Layer.recordWordMetInProgress(progress, 'item_bedroom');
      final bathroomItem = TownA1Teacher.nextUnmetNonPropA1Item(
        pack: esPack,
        layout: esPack.rooms['family_house_bathroom']!,
        snapshot: _a1Snapshot(roomId: 'family_house_bathroom'),
        progress: progress,
      );
      expect(bathroomItem?.id, 'item_bathroom');
    });

    test('nextSessionRecheckItem, nextDueReview, and buildRoomEntryBeat skip doorway-excluded item_door and select askable item_house', () {
      final frontRoom = esPack.rooms['family_house_front']!;
      final mama = esPack.npcs['mama']!;
      final snapshot = _a1Snapshot(roomId: 'family_house_front');
      final askableItemIds = {
        for (final item in TownA1Teacher.askableRoomProps(
          pack: esPack,
          layout: frontRoom,
        ))
          item.id,
      };
      expect(askableItemIds.contains('item_door'), isFalse);
      expect(askableItemIds.contains('item_house'), isTrue);

      const now = 1000000;
      final recheckProgress = FakeProgressStore()
        ..put(
          WordRecord(
            w: 'item_door',
            primera: now - 50000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
        )
        ..put(
          WordRecord(
            w: 'item_house',
            primera: now - 50000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
        );
      const recheckIds = {'item_door', 'item_house'};

      final recheck = TownA1Layer.nextSessionRecheckItem(
        pack: esPack,
        progress: recheckProgress,
        localRecheckIds: recheckIds,
        snapshot: snapshot,
        currentRoomId: 'family_house_front',
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      expect(recheck?.item.id, 'item_house');

      final recheckBeat = TownA1Teacher.buildRoomEntryBeat(
        pack: esPack,
        snapshot: snapshot,
        layout: frontRoom,
        companion: mama,
        progress: recheckProgress,
        introducedItemIds: const {},
        nowMs: now,
        localRecheckIds: recheckIds,
      );
      expect(recheckBeat?.targetItemId, 'item_house');

      final dueProgress = FakeProgressStore()
        ..put(
          WordRecord(
            w: 'item_door',
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 5000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
        )
        ..put(
          WordRecord(
            w: 'item_house',
            primera: now - 100000,
            ear: SkillRecord(etapa: 2, bien: 1, due: now - 1000),
            mouth: SkillRecord(etapa: 2, bien: 1, due: now + 100000),
          ),
        );

      final due = TownA1Layer.nextDueReview(
        pack: esPack,
        progress: dueProgress,
        nowMs: now,
        learnerLevel: CefrLevel.a1,
        snapshot: snapshot,
        currentRoomId: 'family_house_front',
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      expect(due?.item.id, 'item_house');

      final dueWithPreferredArea = TownA1Layer.nextDueReview(
        pack: esPack,
        progress: dueProgress,
        nowMs: now,
        learnerLevel: CefrLevel.a1,
        snapshot: snapshot,
        currentRoomId: 'family_house_front',
        preferredArea: NeedArea.messyHome,
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      expect(dueWithPreferredArea?.item.id, 'item_house');

      final dueBeat = TownA1Teacher.buildRoomEntryBeat(
        pack: esPack,
        snapshot: snapshot,
        layout: frontRoom,
        companion: mama,
        progress: dueProgress,
        introducedItemIds: const {},
        nowMs: now,
      );
      expect(dueBeat?.targetItemId, 'item_house');
    });
  });
}
