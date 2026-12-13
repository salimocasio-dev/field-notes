import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/room/room_bottom_overlay.dart';
import 'package:feature_town/src/room/room_goal_ring.dart';
import 'package:feature_town/src/room/room_hand_badge.dart';
import 'package:feature_town/src/room/room_held_item_bridge.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_replay_persistence.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/specs/kitchen.dart';
import 'package:feature_town/src/rooms/specs/kitchen_parts.dart';
import 'package:feature_town/src/rooms/specs/living.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../repo_root.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';

/// Buffered [TownProgressStore] + [FlushableProgressStore] backed by a
/// [KeyValueStore] so mutations only survive storage reload when [flush] runs.
final class _BufferedFlushProgressStore extends FakeProgressStore
    implements TownProgressStore, FlushableProgressStore {
  _BufferedFlushProgressStore({required this.store, required super.clock}) {
    _loadFromStore();
  }

  static const String _storageKey = 'v4_test_progress_v1';
  static const int _dayMs = 24 * 60 * 60 * 1000;

  final KeyValueStore store;
  final Set<String> _metWords = <String>{};
  final Set<String> _recheckWords = <String>{};
  int heardCount = 0;
  int flushCount = 0;

  void _loadFromStore() {
    final raw = store.read(_storageKey);
    if (raw == null || raw.isEmpty) return;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    heardCount = (data['heardCount'] as num?)?.toInt() ?? 0;
    final met = data['met'] as List<dynamic>? ?? const [];
    for (final w in met) {
      if (w is String) _metWords.add(w);
    }
    final recheck = data['recheck'] as List<dynamic>? ?? const [];
    for (final w in recheck) {
      if (w is String) _recheckWords.add(w);
    }
    final wordsMap = data['words'] as Map<String, dynamic>? ?? const {};
    for (final entry in wordsMap.entries) {
      final w = entry.value as Map<String, dynamic>;
      final earRaw = w['ear'] as Map<String, dynamic>?;
      put(
        WordRecord(
          w: entry.key,
          primera: (w['primera'] as num?)?.toInt() ?? 0,
          oida: (w['oida'] as num?)?.toInt() ?? 0,
          ear: earRaw == null
              ? SkillRecord()
              : SkillRecord(
                  n: (earRaw['n'] as num?)?.toInt() ?? 0,
                  bien: (earRaw['bien'] as num?)?.toInt() ?? 0,
                  fallos: (earRaw['fallos'] as num?)?.toInt() ?? 0,
                  due: (earRaw['due'] as num?)?.toInt() ?? 0,
                ),
        ),
      );
    }
  }

  @override
  void flush() {
    flushCount += 1;
    final encodedWords = <String, Object?>{
      for (final r in words)
        r.w: {
          'primera': r.primera,
          'oida': r.oida,
          'ear': {
            'n': r.ear.n,
            'bien': r.ear.bien,
            'fallos': r.ear.fallos,
            'due': r.ear.due,
          },
        },
    };
    unawaited(
      store.write(
        _storageKey,
        jsonEncode({
          'heardCount': heardCount,
          'met': _metWords.toList(),
          'recheck': _recheckWords.toList(),
          'words': encodedWords,
        }),
      ),
    );
  }

  @override
  WordRecord heard(String w) {
    heardCount += 1;
    final existing = word(w);
    final updated = WordRecord(
      w: w,
      primera: existing?.primera ?? clock.nowMs(),
      oida: (existing?.oida ?? 0) + 1,
      ear: existing?.ear ?? SkillRecord(n: 0, due: clock.nowMs() + _dayMs),
    );
    put(updated);
    return updated;
  }

  @override
  bool isMet(String w) => _metWords.contains(w);

  @override
  bool needsSessionRecheck(String w) => _recheckWords.contains(w);

  @override
  void markMet(String w) {
    _metWords.add(w);
    _recheckWords.add(w);
    if (word(w) == null) {
      put(
        WordRecord(
          w: w,
          primera: clock.nowMs(),
          ear: SkillRecord(n: 0, due: clock.nowMs() + _dayMs),
        ),
      );
    }
  }

  @override
  bool isFullyLearned(String w) => false;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {}
}

enum _StoreMode { ok, throwOnWrite, dropWrite }

/// Controllable [KeyValueStore] simulating normal writes, throwing I/O errors,
/// and silent drops (resolving the Future without persisting bytes).
final class _ControllableKeyValueStore implements KeyValueStore {
  final Map<String, String> _data = <String, String>{};
  _StoreMode mode = _StoreMode.ok;
  int writeAttempts = 0;

  @override
  String? read(String key) => _data[key];

  @override
  Future<void> write(String key, String value) async {
    writeAttempts += 1;
    switch (mode) {
      case _StoreMode.ok:
        _data[key] = value;
      case _StoreMode.throwOnWrite:
        throw StateError('simulated storage write failure');
      case _StoreMode.dropWrite:
        return;
    }
  }
}

/// Programmable [RoomScript] for testing §5.5 Part 1 infrastructure.
class _InfraProbeScript extends RoomScript {
  _InfraProbeScript({
    this.scriptRoomId = 'family_house_front',
    this.dialogueRoom,
    this.yields = false,
    this.scriptHeldItem,
    this.replayTargetRoomId = 'family_house_front',
  });

  final String scriptRoomId;
  final String? dialogueRoom;
  bool yields;
  bool choiceDock = false;
  HeldItemView? scriptHeldItem;
  List<QuestCard> cards = const <QuestCard>[];
  String replayTargetRoomId;

  int enterCalls = 0;
  String? lastChoice;
  String? lastTappedQuestId;
  bool sleepLandedCalled = false;
  RoomWorld? lastWorld;
  Map<String, Object?> _s = <String, Object?>{'step': 'initial', 'lap': 0};

  String get step => _s['step'] as String? ?? 'initial';
  int get lap => (_s['lap'] as num?)?.toInt() ?? 0;

  @override
  String get roomId => scriptRoomId;

  @override
  String get companionId => 'mama';

  @override
  String? get dialogueRoomId => dialogueRoom;

  @override
  bool get yieldsToFreeRoam => yields;

  @override
  bool get hasChoiceDock => choiceDock;

  @override
  Set<String> get hiddenDoorwayIds => const <String>{};

  @override
  Map<String, String> get propStates => const <String, String>{};

  @override
  Map<String, NpcStageView> get npcs => const <String, NpcStageView>{};

  @override
  HeldItemView? get heldItem => scriptHeldItem;

  @override
  Set<String> get playerCosmetics => const <String>{};

  @override
  String? get playerSeatId => null;

  @override
  List<QuestCard> get quests => cards;

  @override
  Map<String, RoomTarget> get targets => const <String, RoomTarget>{};

  @override
  String? get highlightTargetId => null;

  @override
  Map<String, Object?> save() => Map<String, Object?>.of(_s);

  @override
  void restore(Map<String, Object?> state) {
    _s = Map<String, Object?>.of(state);
  }

  @override
  void onEnter(RoomCtx c) {
    enterCalls += 1;
    lastWorld = c.world;
  }

  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => false;

  @override
  bool onTapProp(RoomCtx c, String propId) => false;

  @override
  bool onTapChair(RoomCtx c, String chairId) => false;

  @override
  bool onTapNpc(RoomCtx c, String npcId) => false;

  @override
  bool onTapSelf(RoomCtx c) => false;

  @override
  bool onDrinkHeld(RoomCtx c) => false;

  @override
  bool onPutDownHeld(RoomCtx c) => false;

  @override
  void onIdle(RoomCtx c) {}

  @override
  bool onPickChoice(RoomCtx c, String optionId) {
    lastChoice = optionId;
    return true;
  }

  @override
  bool onTapQuestCard(RoomCtx c, String questId) {
    lastTappedQuestId = questId;
    final nextLap = lap + 1;
    _s['step'] = 'replay_$nextLap';
    _s['lap'] = nextLap;
    _s['lapRunning'] = true;
    _s['pendingReplayRoomId'] = replayTargetRoomId;
    c.houseSave.questNumber = 1;
    return true;
  }

  @override
  bool onSleepLanded(RoomCtx c) {
    sleepLandedCalled = true;
    return true;
  }
}

final class _SleepTriggerScript extends _InfraProbeScript {
  _SleepTriggerScript({
    super.scriptRoomId,
    super.dialogueRoom,
    this.pendingDay,
  });

  final int? pendingDay;

  @override
  bool get mayTriggerSleep => true;

  @override
  bool onPickChoice(RoomCtx c, String optionId) {
    c.heardInLine('item_bed');
    if (pendingDay != null) {
      _s['pendingSleepFromDay'] = pendingDay;
    }
    c.sleepAtHome();
    return true;
  }
}

final class _WavingScript extends _InfraProbeScript {
  _WavingScript({super.scriptRoomId});

  @override
  Map<String, NpcStageView> get npcs => const {
    'mama': NpcStageView(npcId: 'mama', visible: true, pose: 'waving'),
  };
}

FakeTownPack _loadEsPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
    'sign_town_map': 'El pueblo',
    'q1_card': 'Toca la casa',
  };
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
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ],
    signs: signs,
  );
}

FakeTownEngine _makeHouseEngine({
  required String roomId,
  CefrLevel level = CefrLevel.a2,
  TownTimeBlock block = TownTimeBlock.morning,
  List<TownCommand>? dispatched,
}) {
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: block,
      townDay: 1,
      learnerLevel: level,
      money: 20,
      appearance: CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds: const {'family_house', 'colmado', 'plaza'},
    ),
    onDispatch: (cmd, eng) {
      dispatched?.add(cmd);
      if (cmd case TravelTo(:final buildingId, :final roomId)) {
        final nextRoom = roomId ?? eng.state.currentRoomId ?? '';
        eng.emitSnapshot(
          copyTownSnapshot(
            eng.state,
            currentBuildingId: buildingId,
            currentRoomId: nextRoom,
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
}

Future<Uint32List> _renderDynamicFramePx(
  Town3dSpecRoomScene scene,
  Town3dCornerBake bake,
  Map<String, String> propStates,
) => rasterize3dBakeForTest(bake, scene, propStates: propStates);

void main() {
  late FakeTownPack esPack;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownWorldSpritePack world;
  late TownPointPack pointPack;
  late TownAngledPropPack angledPack;

  setUpAll(() async {
    esPack = _loadEsPack();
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

  group('1. SRS hooks, RoomWorld & RoomScript callbacks', () {
    test('flush() persists heard/taught across rebuilt store & same-day ear.n==0 returns WordPhase.check', () {
      final kv = FakeKeyValueStore();
      final clock = FakeClock();
      final store1 = _BufferedFlushProgressStore(store: kv, clock: clock);
      final ProgressStore asInterface = store1;

      asInterface.heard('agua');
      // Without flush(), a newly constructed store has zero heard records.
      final unloaded = _BufferedFlushProgressStore(store: kv, clock: clock);
      expect(unloaded.word('agua'), isNull);

      asInterface.flush();
      final reloaded = _BufferedFlushProgressStore(store: kv, clock: clock);
      expect(reloaded.word('agua')?.oida, 1);
      expect(reloaded.heardCount, 1);

      final script = _InfraProbeScript();
      final flags = <String, Object?>{};
      var sleepCalls = 0;
      var day = 4;
      final store2 = _BufferedFlushProgressStore(store: kv, clock: clock);
      final deck = TownA1LineDeck(rng: FakeRng());
      final host = RoomScriptHost(
        script: script,
        pack: esPack,
        lineDeck: deck,
        worldFlags: flags,
        onLines: (_) {},
        onPersist: (_) {},
        progress: store2,
        clock: clock,
        townDayOf: () => day,
        onSleepAtHome: (_) => sleepCalls += 1,
      );

      expect(host.world.townDay, 4);
      day = 7;
      expect(host.world.townDay, 7);

      // taught() calls markMet + heard + flush() via ProgressStore.
      host.taught('item_house');
      final houseKey = wordProgressKey(esPack.items['item_house']!.lemma);
      final afterTaught = _BufferedFlushProgressStore(store: kv, clock: clock);
      expect(afterTaught.isMet(houseKey), isTrue);
      expect(afterTaught.word(houseKey)?.oida, 1);
      // Advance clock past immediate in-quest window (10 min): since ear.n == 0
      // and ear.due > nowMs while recheck/isMet hold, wordPhase must return check.
      clock.advance(const Duration(minutes: 11));
      expect(host.wordPhase('item_house'), WordPhase.check);

      // Once ear.n > 0 with ear.due > nowMs, wordPhase returns WordPhase.taught.
      store2.answer(houseKey, Skill.ear, ok: true);
      expect(host.wordPhase('item_house'), WordPhase.taught);

      // metContext(hear: false) marks met + flushes without incrementing heard.
      final heardBefore = store2.heardCount;
      final bananaKey = wordProgressKey(esPack.items['item_banana']!.lemma);
      host.metContext('item_banana', hear: false);
      expect(store2.isMet(bananaKey), isTrue);
      expect(store2.heardCount, heardBefore);
      final afterMetNoHear = _BufferedFlushProgressStore(
        store: kv,
        clock: clock,
      );
      expect(afterMetNoHear.isMet(bananaKey), isTrue);
      expect(afterMetNoHear.heardCount, heardBefore);

      // metContext(hear: true) increments heard + flushes.
      final juiceKey = wordProgressKey(esPack.items['item_juice']!.lemma);
      host.metContext('item_juice', hear: true);
      expect(store2.heardCount, heardBefore + 1);
      final afterMetHear = _BufferedFlushProgressStore(store: kv, clock: clock);
      expect(afterMetHear.isMet(juiceKey), isTrue);
      expect(afterMetHear.heardCount, heardBefore + 1);

      // heardInLine + sleepAtHome run inside a host action cycle and flush once.
      final sleepScript = _SleepTriggerScript();
      final sleepHost = RoomScriptHost(
        script: sleepScript,
        pack: esPack,
        lineDeck: deck,
        worldFlags: flags,
        onLines: (_) {},
        onPersist: (_) {},
        progress: store2,
        clock: clock,
        onSleepAtHome: (_) => sleepCalls += 1,
      );
      sleepHost.pickChoice('sleep');
      expect(sleepCalls, 1);
      expect(store2.heardCount, heardBefore + 2);
      final bedKey = wordProgressKey(esPack.items['item_bed']!.lemma);
      final afterHeardInLine = _BufferedFlushProgressStore(
        store: kv,
        clock: clock,
      );
      expect(afterHeardInLine.word(bedKey)?.oida, 1);
    });
  });

  group('2. 3D facade 4-view hit-test & priority ray non-occlusion', () {
    testWidgets(
      'SE/SW resolve door, window, open shutters, & bare wall left/right; NW/NE zero hits; priority ray non-occlusion on porch props',
      (tester) async {
        final engine = _makeHouseEngine(roomId: 'family_house_front');
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final bundle = state.currentVisualBundle!;
        final scene = bundle.scene3d;
        final frame = state.parts.renderer.frame;
        final fullCam = <int>[0, 0, frame.w, frame.h];
        const openProps = <String, String>{'porch_shutters': 'open'};

        for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          final resolvedTargets = scene.resolveHitTargets(
            bake,
            propStates: openProps,
          );
          // Bare wall left & right of window hit ta_fh_front_house.
          for (final wallPt in [
            bake.projection.project(-2.72, -2.75, 2.30),
            bake.projection.project(2.55, -2.75, 2.25),
          ]) {
            final hit = bake.hitTest(
              wallPt.sx,
              wallPt.sy,
              includeDoorways: true,
            );
            expect(hit?.touchAreaId, 'ta_fh_front_house');
          }
          // Door & window & open shutters hit their own targets.
          for (final id in [
            'ta_fh_front_door',
            'ta_fh_front_window',
            'ta_fh_front_window_shutter_left',
            'ta_fh_front_window_shutter_right',
          ]) {
            final t = resolvedTargets.firstWhere((e) => e.id == id);
            final p = bake.projection.project(
              t.worldCenter.x,
              t.worldCenter.y,
              t.worldCenter.z,
            );
            final hit = bake.hitTest(
              p.sx,
              p.sy,
              includeDoorways: id != 'ta_fh_front_door',
            );
            expect(hit?.id, id, reason: '$corner failed for $id');
            if (id == 'ta_fh_front_door') {
              final doorOrEntryHit = bake.hitTest(
                p.sx,
                p.sy,
                includeDoorways: true,
              );
              expect(doorOrEntryHit?.id, isNot('ta_fh_front_house'));
            }
          }

          // Priority ray non-occlusion on foreground porch props while
          // priorityHighlightTargetId == 'ta_fh_front_house'.
          for (final propId in [
            'ta_fh_front_chair',
            'plant_window_box',
            'plant_small_pot_1',
            'porch_side_table',
          ]) {
            final target = resolvedTargets.firstWhere((t) => t.id == propId);
            final p = bake.projection.project(
              target.worldCenter.x,
              target.worldCenter.y,
              target.worldCenter.z,
            );
            final priorityHit = TownNpcPoses.hitPriority3dTarget(
              bundle,
              p.sx,
              p.sy,
              priorityHighlightTargetId: 'ta_fh_front_house',
              corner: corner,
              block: TownTimeBlock.morning,
              npcHitRects: const {},
              excludedTouchAreaIds: const {},
              propStates: openProps,
              targets: null,
            );
            expect(
              priorityHit,
              isNull,
              reason:
                  '$corner foreground prop $propId must NOT be occluded by facade priority highlight',
            );
            final classified = RoomTapRouter.classify(
              bundle: bundle,
              dx: p.sx.floor(),
              dy: p.sy.floor(),
              cam: fullCam,
              frameW: frame.w,
              frameH: frame.h,
              corner: corner,
              block: TownTimeBlock.morning,
              npcDrawn: const {},
              npcHitRects: const {},
              listeningOptionIds: null,
              targets: const {},
              holdingThing: false,
              kidPos:
                  bundle.layout.spots['spawn'] ?? const (x: 100.0, y: 300.0),
              isHome: true,
              homeItemStates: const {},
              propStates: openProps,
              priorityHighlightTargetId: 'ta_fh_front_house',
            );
            expect(classified, isA<RoomTapProp>());
            final propAreaId = (classified as RoomTapProp).area.id;
            expect(propAreaId, isNot('ta_fh_front_house'));
            expect(
              propAreaId,
              anyOf(
                'ta_fh_front_chair',
                'ta_fh_front_chair_2',
                'plant_window_box',
                'plant_small_pot_1',
                'porch_side_table',
              ),
            );
          }

          // Bare wall still resolves ta_fh_front_house through priority ray.
          final wallP = bake.projection.project(-2.72, -2.75, 2.30);
          final wallPriority = TownNpcPoses.hitPriority3dTarget(
            bundle,
            wallP.sx,
            wallP.sy,
            priorityHighlightTargetId: 'ta_fh_front_house',
            corner: corner,
            block: TownTimeBlock.morning,
            npcHitRects: const {},
            excludedTouchAreaIds: const {},
            propStates: openProps,
            targets: null,
          );
          expect(wallPriority?.id, 'ta_fh_front_house');
        }

        // NW and NE corners: omitHitBoxWhenCutaway excludes facade from all hit tests.
        for (final corner in [TownRoomCorner.nw, TownRoomCorner.ne]) {
          final bake = scene.bakeFor(TownTimeBlock.morning, corner);
          expect(
            bake.hitTargets.where((t) => t.id == 'ta_fh_front_house'),
            isEmpty,
          );
          for (var y = 0.0; y < bake.height; y += 24.0) {
            for (var x = 0.0; x < bake.width; x += 24.0) {
              final hit = bake.hitTest(x, y, includeDoorways: true);
              expect(hit?.touchAreaId, isNot('ta_fh_front_house'));
            }
          }
        }
      },
    );
  });

  group(
    '3. Living sofa two-cushion split & kitchen abuela_table_spot geometry',
    () {
      test('living_papa_sofa_seat & living_sofa_seat separation and kitchen abuela_table_spot clearances', () {
        final papaSpot = familyHouseLivingSafeSpots['papa_sofa_spot']!;
        final kidSpot = familyHouseLivingSafeSpots['sofa_living_spot']!;
        final papaWorld = familyHouseLivingFloorSpace.toWorld(
          papaSpot.x,
          papaSpot.y,
        );
        final kidWorld = familyHouseLivingFloorSpace.toWorld(
          kidSpot.x,
          kidSpot.y,
        );
        expect(papaWorld.x, closeTo(-2.30, 0.02));
        expect(kidWorld.x, closeTo(-1.30, 0.02));
        expect((kidWorld.x - papaWorld.x).abs(), greaterThanOrEqualTo(0.95));

        final papaSeat = familyHouseLiving3dSpec.seats.firstWhere(
          (s) => s.id == 'living_papa_sofa_seat',
        );
        final kidSeat = familyHouseLiving3dSpec.seats.firstWhere(
          (s) => s.id == 'living_sofa_seat',
        );
        expect(papaSeat.touchAreaId, isNull);
        expect(papaSeat.occupantActorId, isNull);
        expect(papaSeat.wx, closeTo(-2.30, 0.01));
        expect(kidSeat.touchAreaId, 'ta_fh_living_sofa');
        expect(kidSeat.wx, closeTo(-1.30, 0.01));

        final abuelaTable = familyHouseKitchenSafeSpots['abuela_table_spot']!;
        final abuelaDoor = familyHouseKitchenSafeSpots['abuela_spot']!;
        final tableWorld = familyHouseKitchenFloorSpace.toWorld(
          abuelaTable.x,
          abuelaTable.y,
        );
        expect(tableWorld.x, closeTo(1.30, 0.02));
        expect(tableWorld.y, closeTo(1.95, 0.02));
        for (final obs in familyHouseKitchen3dSpec.obstacles) {
          final inside =
              tableWorld.x >= obs.minWx &&
              tableWorld.x <= obs.maxWx &&
              tableWorld.y >= obs.minWy &&
              tableWorld.y <= obs.maxWy;
          expect(
            inside,
            isFalse,
            reason: 'abuela_table_spot overlaps ${obs.id}',
          );
        }
        final distFromDoor = math.sqrt(
          math.pow(abuelaTable.x - abuelaDoor.x, 2) +
              math.pow(abuelaTable.y - abuelaDoor.y, 2),
        );
        expect(distFromDoor, greaterThan(10.0));
      });
    },
  );

  group('4. Waving pose, porch hidden drinks, kitchen_guineo_bunch 0..4, & RoomHandBadge consume UX', () {
    test(
      'poseFromScript(waving), porch hidden drinks, & guineo bunch 0..4',
      () async {
        expect(TownNpcPoses.poseFromScript('waving'), TownNpcPose.waving);

        final frontScene = Town3dSpecRoomScene(spec: familyHouseFront3dSpec);
        final frontBake = frontScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final frontWaterHidden = frontScene.resolveHitTargets(
          frontBake,
          propStates: const {'porch_table_water': 'hidden'},
        );
        expect(
          frontWaterHidden.where((t) => t.touchAreaId == 'ta_fh_front_water'),
          isEmpty,
        );
        final frontJuiceHidden = frontScene.resolveHitTargets(
          frontBake,
          propStates: const {'porch_table_juice': 'hidden'},
        );
        expect(
          frontJuiceHidden.where((t) => t.touchAreaId == 'ta_fh_front_juice'),
          isEmpty,
        );
        final frontBothVisible = frontScene.resolveHitTargets(
          frontBake,
          propStates: const {
            'porch_table_water': 'full_glass',
            'porch_table_juice': 'bottle',
          },
        );
        expect(
          frontBothVisible.where((t) => t.touchAreaId == 'ta_fh_front_water'),
          hasLength(1),
        );
        expect(
          frontBothVisible.where((t) => t.touchAreaId == 'ta_fh_front_juice'),
          hasLength(1),
        );
        final pxWaterHidden = await _renderDynamicFramePx(
          frontScene,
          frontBake,
          const {
            'porch_v3_drinks': 'true',
            'porch_table_water': 'hidden',
            'porch_table_juice': 'bottle',
          },
        );
        final pxJuiceHidden = await _renderDynamicFramePx(
          frontScene,
          frontBake,
          const {
            'porch_v3_drinks': 'true',
            'porch_table_water': 'full_glass',
            'porch_table_juice': 'hidden',
          },
        );
        final pxBothVisible = await _renderDynamicFramePx(
          frontScene,
          frontBake,
          const {
            'porch_v3_drinks': 'true',
            'porch_table_water': 'full_glass',
            'porch_table_juice': 'bottle',
          },
        );
        expect(buffersEqual(pxWaterHidden, pxBothVisible), isFalse);
        expect(buffersEqual(pxJuiceHidden, pxBothVisible), isFalse);

        // kitchen_guineo_bunch '0'..'4' + default unset fallback.
        expect(kitchenGuineoBunchCount(const {}), 2);
        expect(isKitchenGuineoVisible(const {}), isTrue);
        expect(kitchenGuineoBunchCount(const {'kitchen_guineo_bunch': '0'}), 0);
        expect(
          isKitchenGuineoVisible(const {'kitchen_guineo_bunch': '0'}),
          isFalse,
        );
        expect(kitchenGuineoBunchCount(const {'kitchen_guineo_bunch': '4'}), 4);

        final kitchenScene = Town3dSpecRoomScene(
          spec: familyHouseKitchen3dSpec,
        );
        final kitchenBake = kitchenScene.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final zeroTargets = kitchenScene.resolveHitTargets(
          kitchenBake,
          propStates: const {'kitchen_guineo_bunch': '0'},
        );
        expect(
          zeroTargets.where((t) => t.touchAreaId == 'ta_fh_kitchen_banana'),
          isEmpty,
        );
        final zeroPx = await _renderDynamicFramePx(
          kitchenScene,
          kitchenBake,
          const {'kitchen_guineo_bunch': '0'},
        );
        final bakes = <int, Uint32List>{};
        for (var c = 1; c <= 4; c++) {
          final state = {'kitchen_guineo_bunch': '$c'};
          final targets = kitchenScene.resolveHitTargets(
            kitchenBake,
            propStates: state,
          );
          expect(
            targets.where((t) => t.touchAreaId == 'ta_fh_kitchen_banana'),
            hasLength(1),
          );
          bakes[c] = await _renderDynamicFramePx(
            kitchenScene,
            kitchenBake,
            state,
          );
          expect(buffersEqual(zeroPx, bakes[c]!), isFalse);
        }
        for (var a = 1; a <= 4; a++) {
          for (var b = a + 1; b <= 4; b++) {
            expect(
              buffersEqual(bakes[a]!, bakes[b]!),
              isFalse,
              reason: 'guineo bunch count $a and $b must differ visually',
            );
          }
        }
      },
    );

    testWidgets(
      'RoomHandBadge shows wordless drink/eat pictogram, pulses on highlight, & resolveHeldView ignores save fallback when scripted',
      (tester) async {
        final icons = TownItemIcons(esPack.items, world);
        final scriptWithNoHeld = _InfraProbeScript(scriptHeldItem: null);
        final save = TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_front',
          money: 20,
          slumpLevel: 0,
          appearance: CreatorCatalog.defaultKidAppearance,
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-01-01',
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 3,
              heldItemId: 'item_banana',
              heldPropId: 'kitchen_guineo',
            ).toJson(),
          },
        );
        expect(
          RoomHeldItemBridge.resolveHeldView(
            script: scriptWithNoHeld,
            save: save,
            pack: esPack,
            roomId: 'family_house_front',
          ),
          isNull,
        );
        const bananaHeld = HeldItemView(
          id: 'kitchen_guineo',
          itemId: 'item_banana',
          canDrink: false,
          canConsume: true,
        );
        expect(
          RoomHeldItemBridge.preferSelfTapForHeldItem(
            script: _InfraProbeScript(scriptHeldItem: bananaHeld),
            held: bananaHeld,
            pack: esPack,
            snapshot: _makeHouseEngine(roomId: 'family_house_kitchen').state,
            layout: esPack.rooms['family_house_kitchen']!,
            isA1KidMode: true,
            lifeStage: TownLifeStage.a1Kid,
            worldFlags: const {},
          ),
          isTrue,
        );

        var drank = 0;
        await tester.pumpWidget(
          wrapRoom(
            RoomHandBadge(
              held: bananaHeld,
              pack: esPack,
              sprite: icons['item_banana'],
              glowing: true,
              reduceMotion: false,
              onDrink: () => drank += 1,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Tomar'), findsNothing);
        final eatBtn = find.byKey(TownRoomKeys.heldDrinkActionKey);
        expect(eatBtn, findsOneWidget);
        expect(tester.getSize(eatBtn).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(eatBtn).height, greaterThanOrEqualTo(48));
        expect(
          find.bySemanticsLabel(TownWording.eatActionSemantic),
          findsOneWidget,
        );
        await tester.tap(eatBtn);
        await tester.pump();
        expect(drank, 1);

        await tester.pumpWidget(
          wrapRoom(
            RoomHandBadge(
              held: const HeldItemView(
                id: 'porch_water_glass',
                itemId: 'item_water',
                canDrink: true,
              ),
              pack: esPack,
              sprite: icons['item_water'],
              glowing: false,
              reduceMotion: true,
              onDrink: () => drank += 1,
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.heldDrinkActionKey), findsOneWidget);
        expect(
          find.bySemanticsLabel(TownWording.drinkActionSemantic),
          findsOneWidget,
        );
      },
    );
  });

  group('5. 360 px HUD (RoomChoiceDock, compactMic, free-roam goalRing, iconOnly QuestCard)', () {
    testWidgets(
      'silent & live ChoiceDock + compactMic 0.75 + free-roam HudOverlay fit 360 px cleanly',
      (tester) async {
        final picked = <String>[];

        // Silent elige (!showMic && hasChoiceDock) with folded caption at 360x640.
        await tester.pumpWidget(
          wrapRoom(
            Center(
              child: TownSubtitleBar(
                pack: esPack,
                dir: TextDirection.ltr,
                locale: const Locale('es'),
                learnerLevel: CefrLevel.a1,
                quietMode: false,
                micState: NocheMicState.ready,
                previewedQuietOptionId: null,
                onTapWord: (
                  _, {
                  required fullSubtitle,
                  required wordIndex,
                  required anchor,
                }) {},
                onWalkAway: () {},
                onListeningPick: (_) {},
                onPreviewQuietOption: (_) {},
                onConfirmQuietOption: (_) {},
                hasChoiceDock: true,
                onPickChoice: picked.add,
                captionVisible: false,
                captionMounted: false,
                compactViewport: true,
              ),
            ),
            surfaceSize: const Size(360, 640),
          ),
        );
        await tester.pump();
        final nod = find.byKey(TownRoomKeys.choiceDockNodKey);
        final decline = find.byKey(TownRoomKeys.choiceDockDeclineKey);
        expect(nod, findsOneWidget);
        expect(decline, findsOneWidget);
        expect(tester.getSize(nod), const Size(56, 56));
        expect(tester.getSize(decline), const Size(56, 56));
        await tester.tap(nod);
        await tester.tap(decline);
        expect(picked, ['yes', 'no']);
        final compactBoxes = tester.widgetList<ConstrainedBox>(
          find.descendant(
            of: find.byType(TownSubtitleBar),
            matching: find.byType(ConstrainedBox),
          ),
        );
        expect(
          compactBoxes.any((b) => b.constraints.minHeight == 86.0),
          isTrue,
        );
        expect(tester.takeException(), isNull);

        // Live elige (showMic && hasChoiceDock + quiet toggle) at 360x800.
        await tester.pumpWidget(
          wrapRoom(
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
              child: TownSubtitleBar(
                pack: esPack,
                dir: TextDirection.ltr,
                locale: const Locale('es'),
                learnerLevel: CefrLevel.a1,
                quietMode: false,
                micState: NocheMicState.ready,
                previewedQuietOptionId: null,
                onTapWord: (
                  _, {
                  required fullSubtitle,
                  required wordIndex,
                  required anchor,
                }) {},
                onWalkAway: () {},
                onListeningPick: (_) {},
                onPreviewQuietOption: (_) {},
                onConfirmQuietOption: (_) {},
                scriptSpeechPrompt: const RoomSpeechPromptView(
                  id: 'prompt_1',
                  targetWordId: 'item_house',
                  isCheck: false,
                  bubbleChoices: [],
                ),
                hasChoiceDock: true,
                onPickChoice: picked.add,
                onMicPressed: () {},
                onToggleQuietMode: () {},
                compactViewport: false,
              ),
            ),
            surfaceSize: const Size(360, 800),
          ),
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.micButtonKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.choiceDockNodKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.choiceDockDeclineKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsOneWidget);
        final rowWrap = find
            .ancestor(
              of: find.byKey(TownRoomKeys.choiceDockNodKey),
              matching: find.byType(Wrap),
            )
            .first;
        expect(tester.getSize(rowWrap).width, lessThanOrEqualTo(336.0));
        final tallBoxes = tester.widgetList<ConstrainedBox>(
          find.descendant(
            of: find.byType(TownSubtitleBar),
            matching: find.byType(ConstrainedBox),
          ),
        );
        expect(tallBoxes.any((b) => b.constraints.minHeight == 88.0), isTrue);
        final compactMicAlign = tester.widget<Align>(
          find
              .ancestor(
                of: find.byKey(TownRoomKeys.micButtonKey),
                matching: find.byType(Align),
              )
              .first,
        );
        expect(compactMicAlign.widthFactor, 0.75);
        expect(compactMicAlign.heightFactor, 0.75);
        expect(tester.takeException(), isNull);

        // Verify TownSubtitleBar.willRenderContent & RoomBottomOverlay.measure on silent choiceDock.
        expect(
          TownSubtitleBar.willRenderContent(
            learnerLevel: CefrLevel.a1,
            quietMode: false,
            hasChoiceDock: true,
            captionMounted: false,
            captionVisible: false,
          ),
          isTrue,
        );
        final engine = _makeHouseEngine(roomId: 'family_house_living');
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(360, 640),
          ),
        );
        await tester.pump();
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final measured = RoomBottomOverlay.measure(
          bundle: state.currentVisualBundle!,
          snapshot: engine.state,
          prompt: null,
          cam: state.parts.renderer.cam,
          frame: state.parts.renderer.frame,
          corner: TownRoomCorner.se,
          availH: 640,
          displayH: 640,
          maxH: 640,
          padBottom: 0,
          isHome: true,
          lastTappedClosetProp: false,
          onOpenCloset: null,
          itemsDrawerOpen: false,
          holdingItem: false,
          hasChoiceDock: true,
          quietMode: false,
          freeTapLabel: null,
          dialogueText: null,
          speechFeedbackText: null,
          companionWarmReaction: false,
          companionWarmText: null,
          lockedInteractionHint: null,
          captionVisible: false,
          captionMounted: false,
          compactViewport: true,
        );
        expect(measured.clearY, greaterThan(34.0));

        // Free-roam TownRoomHudOverlay with 2 needs + gear + goalRing at 360 px.
        final goalButton = RoomGoalRing.button(
          card: const QuestCard(
            id: 'q1',
            labelKey: 'q1_card',
            iconItemIds: ['item_house'],
            isDone: false,
            stepsDone: 0,
            stepsTotal: 1,
            iconOnly: true,
          ),
          justDone: null,
          pack: esPack,
          icons: TownItemIcons(esPack.items, world),
          onPressed: () {},
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomHudOverlay(
              snapshot: copyTownSnapshot(
                engine.state,
                ownedHomeItems: const ['radio'],
              ),
              isHome: true,
              itemsDrawerOpen: false,
              onToggleItemsDrawer: () {},
              onOpenMap: () {},
              scripted: false,
              actionableNeeds: const [
                (area: NeedArea.hungry, severity: NeedSeverity.low),
                (area: NeedArea.tired, severity: NeedSeverity.high),
              ],
              goalRing: goalButton,
            ),
            surfaceSize: const Size(360, 800),
          ),
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.goalRingKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.itemsDrawerToggleKey), findsOneWidget);
        final hudWidth =
            tester.getBottomRight(find.byKey(TownRoomKeys.goalRingKey)).dx -
            tester
                .getTopLeft(
                  find.byKey(TownRoomKeys.needBadgeKey(NeedArea.hungry)),
                )
                .dx;
        expect(hudWidth, lessThanOrEqualTo(280.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'iconOnly QuestCard stays in primaryOf/fromCards without text & renders >= 56 px card tap target',
      (tester) async {
        const card = QuestCard(
          id: 'replay_1',
          labelKey: 'no_sign_for_replay',
          iconItemIds: ['item_house'],
          isDone: false,
          stepsDone: 0,
          stepsTotal: 1,
          iconOnly: true,
        );
        expect(RoomGoalRing.primaryOf([card], esPack), isNotNull);
        final items = TownQuestCardItem.fromCards([card], esPack);
        expect(items, hasLength(1));
        expect(items.single.iconOnly, isTrue);
        expect(items.single.sentence, isEmpty);

        final icons = TownItemIcons(esPack.items, world);
        String? tappedQuest;
        await tester.pumpWidget(
          wrapRoom(
            TownQuestSheet(
              items: items,
              script: 'Latin',
              dir: TextDirection.ltr,
              locale: const Locale('es'),
              onTapWord: (_, {fullSubtitle, wordIndex}) {},
              resolveItemSprite: (id) => icons[id],
              itemLabel: (id) => esPack.items[id]?.lemma ?? id,
              onTapCard: (id) => tappedQuest = id,
              wrapInNocheSheet: false,
            ),
            surfaceSize: const Size(360, 640),
          ),
        );
        await tester.pump();
        final cardFinder = find.byKey(TownQuestKeys.questCardKey('replay_1'));
        expect(cardFinder, findsOneWidget);
        expect(tester.getSize(cardFinder).height, greaterThanOrEqualTo(56.0));
        await tester.tap(cardFinder);
        expect(tappedQuest, 'replay_1');
      },
    );
  });

  group('6. Free-roam yield & 5-copy atomic persistence + rollback', () {
    testWidgets(
      'HouseLoopSave.isLoopActiveInFlags, RoomSession.hasActiveScript, TownA1Layer cast, RoomPropTaps bed sleep while yielding, & waving pose',
      (tester) async {
        expect(HouseLoopSave.isLoopActiveInFlags(const {}), isFalse);
        expect(
          HouseLoopSave.isLoopActiveInFlags({
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 15,
              scriptState: const {'step': 'q15Done'},
            ).toJson(),
          }),
          isFalse,
        );
        expect(
          HouseLoopSave.isLoopActiveInFlags({
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 15,
              scriptState: const {'step': 'q15Done', 'lapRunning': true},
            ).toJson(),
          }),
          isTrue,
        );

        final livingLayout = esPack.rooms['family_house_living']!;
        final freeNpcs = TownA1Layer.npcsForRoom(
          pack: esPack,
          snapshot: _makeHouseEngine(
            roomId: 'family_house_living',
            level: CefrLevel.a1,
          ).state,
          layout: livingLayout,
          isA1KidMode: true,
          lifeStage: TownLifeStage.a1Kid,
          worldFlags: const {},
          houseLoopActive: false,
        );
        final scriptedNpcs = TownA1Layer.npcsForRoom(
          pack: esPack,
          snapshot: _makeHouseEngine(
            roomId: 'family_house_living',
            level: CefrLevel.a1,
          ).state,
          layout: livingLayout,
          isA1KidMode: true,
          lifeStage: TownLifeStage.a1Kid,
          worldFlags: const {},
          houseLoopActive: true,
        );
        expect(
          freeNpcs.map((n) => n.id),
          isNot(equals(scriptedNpcs.map((n) => n.id))),
        );

        final engine = _makeHouseEngine(
          roomId: 'family_house_bedroom',
          block: TownTimeBlock.evening,
          level: CefrLevel.a2,
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: esPack,
                reduceMotion: true,
              ),
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledPack,
              lifeStage: TownSaveStore.lifeStageKid,
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );

        final script = _InfraProbeScript(
          scriptRoomId: 'family_house_bedroom',
          yields: true,
        );
        state.parts.session.roomHost = state.parts.bridge.createRoomHost(
          script,
          esPack,
        );
        expect(state.parts.session.hasActiveScript, isFalse);
        expect(state.parts.session.activeScript, isNull);

        script.yields = false;
        expect(state.parts.session.hasActiveScript, isTrue);
        expect(state.parts.session.activeScript, same(script));

        // Evening/night bed tap while yielding triggers sleep immediately.
        script.yields = true;
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: 'ta_fh_bedroom_bed',
          itemId: 'item_bed',
        );
        expect(state.parts.session.sleepTransitionActive, isTrue);

        // RoomCompanionSync resolves 'waving' pose in A1 kid mode inside living room.
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            currentRoomId: 'family_house_living',
            learnerLevel: CefrLevel.a1,
          ),
        );
        await tester.pump();
        await tester.pump();
        final wavingScript = _WavingScript(scriptRoomId: 'family_house_living');
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = state.parts.bridge.createRoomHost(
          wavingScript,
          esPack,
        );
        expect(state.parts.companion.pose, TownNpcPose.waving);
      },
    );

    testWidgets(
      'handleTapQuestCard 3-store verification (ok, throw, silent drop + retry, clears free-roam held item), script sleepAtHome 5-copy rollback, non-house A1 guidance, & startup pendingReplayRoomId redirect',
      (tester) async {
        final kv = _ControllableKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: kv,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 15,
              heldItemId: 'item_banana',
              heldPropId: 'kitchen_guineo',
              scriptState: const {'step': 'q15Done', 'lap': 0},
            ).toJson(),
          },
          clock: FakeClock(),
        );

        final dispatched = <TownCommand>[];
        final engine = _makeHouseEngine(
          roomId: 'family_house_kitchen',
          level: CefrLevel.a2,
          dispatched: dispatched,
        );
        final base = fakeServices(clock: FakeClock(), reduceMotion: true);
        final services = Services(
          progress: base.progress,
          course: base.course,
          clips: base.clips,
          speech: base.speech,
          call: base.call,
          nav: base.nav,
          clock: base.clock,
          rng: base.rng,
          haptics: base.haptics,
          info: base.info,
          pictures: base.pictures,
          storage: (space) =>
              space == TownSaveStore.storageSpace ? kv : base.storage(space),
          reduceMotion: true,
          entitlements: base.entitlements,
          progressStores: base.progressStores,
          availableCourses: base.availableCourses,
          townEngine: engine,
          townPack: esPack,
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
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();
        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final session = state.parts.session;

        final script = _InfraProbeScript(
          scriptRoomId: 'family_house_front',
          dialogueRoom: 'family_house',
          yields: true,
          replayTargetRoomId: 'family_house_front',
        );
        final rHost = state.parts.bridge.createRoomHost(script, esPack);
        session.roomHost = rHost;
        final preTapEncoding = rHost.lastPersistedEncoding;
        expect(rHost.houseSave.heldItemId, 'item_banana');

        HouseLoopSave? readStoredHouse() {
          final raw = TownSaveStore.read(kv)
              ?.worldFlags[HouseLoopSave.worldFlagKey];
          return raw is Map
              ? HouseLoopSave.fromJson(Map<String, Object?>.from(raw))
              : null;
        }

        // 1) Throwing store: fails, rolls back all 5 copies + no TravelTo/enter().
        kv.mode = _StoreMode.throwOnWrite;
        final prevWrites = kv.writeAttempts;
        final okThrow = await state.parts.bridge.handleTapQuestCard(
          'replay_q1',
        );
        expect(okThrow, isFalse);
        expect(script.step, 'q15Done');
        expect(rHost.houseSave.questNumber, 15);
        expect(rHost.houseSave.heldItemId, 'item_banana');
        expect(rHost.houseSave.scriptState['lapRunning'], isNot(true));
        expect(rHost.lastPersistedEncoding, preTapEncoding);
        expect(
          HouseLoopSave.isLoopActiveInFlags(
            session.cachedSave?.worldFlags ?? const {},
          ),
          isFalse,
        );
        expect(
          HouseLoopSave.isLoopActiveInFlags(rHost.currentWorldFlags),
          isFalse,
        );
        expect(readStoredHouse()?.scriptState['step'], 'q15Done');
        expect(readStoredHouse()?.scriptState['lapRunning'], isNot(true));
        expect(script.enterCalls, 0);
        expect(dispatched, isEmpty);
        expect(kv.writeAttempts, greaterThan(prevWrites));

        // 2) Silently-dropping store: fails, rolls back all 5 copies, no TravelTo/enter().
        kv.mode = _StoreMode.dropWrite;
        final okDrop = await state.parts.bridge.handleTapQuestCard('replay_q1');
        expect(okDrop, isFalse);
        expect(script.step, 'q15Done');
        expect(rHost.houseSave.questNumber, 15);
        expect(rHost.houseSave.heldItemId, 'item_banana');
        expect(rHost.lastPersistedEncoding, preTapEncoding);
        expect(readStoredHouse()?.scriptState['step'], 'q15Done');
        expect(readStoredHouse()?.scriptState['lapRunning'], isNot(true));
        expect(script.enterCalls, 0);
        expect(dispatched, isEmpty);

        // 3) Retry with working store succeeds, clears stale heldItemId in storage,
        // and dispatches TravelTo(family_house_front).
        kv.mode = _StoreMode.ok;
        final okRetry = await state.parts.bridge.handleTapQuestCard(
          'replay_q1',
        );
        expect(okRetry, isTrue);
        await tester.pump();
        expect(script.step, 'replay_1');
        expect(rHost.houseSave.scriptState['lapRunning'], isTrue);
        expect(rHost.houseSave.heldItemId, isNull);
        expect(readStoredHouse()?.heldItemId, isNull);
        expect(
          HouseLoopSave.isLoopActiveInFlags(
            TownSaveStore.read(kv)?.worldFlags ?? const {},
          ),
          isTrue,
        );
        expect(
          dispatched.whereType<TravelTo>().map((a) => a.roomId),
          contains('family_house_front'),
        );

        // 4) Script-driven sleepAtHome() rolls back pendingSleepFromDay to null
        // across all 5 copies + storage on throw and silent drop, and lands on ok.
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, learnerLevel: CefrLevel.a1),
        );
        await tester.pump();
        final sleepScript = _SleepTriggerScript(
          scriptRoomId: 'family_house_front',
          dialogueRoom: 'family_house',
          pendingDay: 1,
        );
        session.roomHost?.dispose();
        final sleepHost = state.parts.bridge.createRoomHost(
          sleepScript,
          esPack,
        );
        session.roomHost = sleepHost;
        final preSleepEncoding = sleepHost.lastPersistedEncoding;

        Object? pendingDayInFlags(Map<String, Object?>? flags) {
          final raw = flags?[HouseLoopSave.worldFlagKey];
          if (raw is! Map) return null;
          return HouseLoopSave.fromJson(Map<String, Object?>.from(raw))
              .scriptState['pendingSleepFromDay'];
        }

        for (final failMode in [
          _StoreMode.throwOnWrite,
          _StoreMode.dropWrite,
        ]) {
          kv.mode = failMode;
          state.parts.bridge.handlePickChoice('sleep');
          await tester.pump();
          expect(session.sleepTransitionActive, isFalse);
          expect(sleepScript.sleepLandedCalled, isFalse);
          expect(sleepScript.save()['pendingSleepFromDay'], isNull);
          expect(
            sleepHost.houseSave.scriptState['pendingSleepFromDay'],
            isNull,
          );
          expect(pendingDayInFlags(sleepHost.currentWorldFlags), isNull);
          expect(pendingDayInFlags(session.cachedSave?.worldFlags), isNull);
          expect(pendingDayInFlags(TownSaveStore.read(kv)?.worldFlags), isNull);
          expect(sleepHost.lastPersistedEncoding, preSleepEncoding);
        }

        kv.mode = _StoreMode.ok;
        state.parts.bridge.handlePickChoice('sleep');
        await tester.pump();
        expect(session.sleepTransitionActive, isTrue);
        expect(sleepScript.sleepLandedCalled, isTrue);
        expect(pendingDayInFlags(TownSaveStore.read(kv)?.worldFlags), 1);

        // 5) Stage taps are ignored while session.replayStarting is true.
        session.replayStarting = true;
        final tapCallsBefore = dispatched.length;
        state.parts.stageTaps.handleTapNpc('mama');
        state.parts.stageTaps.handleTapPixel(40, 40);
        expect(dispatched.length, tapCallsBefore);
        session.replayStarting = false;

        // 6) Startup pendingReplayRoomId redirect dispatches TravelTo before enter().
        dispatched.clear();
        await TownSaveStore.persistWorldFlags(
          store: kv,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 1,
              scriptState: const {
                'step': 'replay_1',
                'lap': 1,
                'lapRunning': true,
                'pendingReplayRoomId': 'family_house_front',
              },
            ).toJson(),
          },
          clock: FakeClock(),
        );
        state.parts.visit.refreshCachedSave();
        final startupScript = _InfraProbeScript(
          scriptRoomId: 'family_house_front',
          dialogueRoom: 'family_house',
        );
        session.roomHost?.dispose();
        session.roomHost = state.parts.bridge.createRoomHost(
          startupScript,
          esPack,
        );
        final redirected = RoomReplayPersistence.redirectPendingReplayIfNeeded(
          state.parts.host,
          engine.state,
          esPack.rooms['family_house_kitchen']!,
        );
        expect(redirected, isTrue);
        expect(
          dispatched.whereType<TravelTo>().map((a) => a.roomId),
          contains('family_house_front'),
        );
        expect(startupScript.enterCalls, 0);
      },
    );

    testWidgets(
      'non-house room still triggers A1 room-entry guidance while house loop is active, skipping only on pendingReplayRedirectRoomId',
      (tester) async {
        final kv = _ControllableKeyValueStore();
        await TownSaveStore.persistWorldFlags(
          store: kv,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 3,
              scriptState: const {'step': 'living_intro', 'lapRunning': true},
            ).toJson(),
          },
          clock: FakeClock(),
        );

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'town_park',
            currentRoomId: 'park_path',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 20,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {
              'family_house',
              'grocery_store',
              'town_park',
            },
          ),
        );
        final base = fakeServices(clock: FakeClock(), reduceMotion: true);
        final services = Services(
          progress: base.progress,
          course: base.course,
          clips: base.clips,
          speech: base.speech,
          call: base.call,
          nav: base.nav,
          clock: base.clock,
          rng: base.rng,
          haptics: base.haptics,
          info: base.info,
          pictures: base.pictures,
          storage: (space) =>
              space == TownSaveStore.storageSpace ? kv : base.storage(space),
          reduceMotion: true,
          entitlements: base.entitlements,
          progressStores: base.progressStores,
          availableCourses: base.availableCourses,
          townEngine: engine,
          townPack: esPack,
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
              onOpenMap: () {},
            ),
            surfaceSize: const Size(390, 844),
          ),
        );
        await tester.pump();
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          HouseLoopSave.isLoopActiveInFlags(state.parts.host.worldFlags),
          isTrue,
        );
        expect(state.parts.session.hasActiveScript, isFalse);
        expect(
          state.parts.prompts.lastAutoGreetedRoomKey,
          'town_park:park_path',
        );
        expect(state.parts.prompts.guidanceBeat, isNotNull);

        // When pendingReplayRoomId points to a different room, guidance skips.
        state.parts.prompts.lastAutoGreetedRoomKey = null;
        state.parts.prompts.guidanceBeat = null;
        await TownSaveStore.persistWorldFlags(
          store: kv,
          worldFlags: {
            HouseLoopSave.worldFlagKey: HouseLoopSave(
              questNumber: 1,
              scriptState: const {
                'step': 'replay_1',
                'lap': 1,
                'lapRunning': true,
                'pendingReplayRoomId': 'family_house_front',
              },
            ).toJson(),
          },
          clock: FakeClock(),
        );
        state.parts.visit.refreshCachedSave();
        state.parts.guidance.maybeTriggerA1RoomEntryGuidance(
          canSetState: false,
        );
        expect(state.parts.prompts.lastAutoGreetedRoomKey, isNull);
        expect(state.parts.prompts.guidanceBeat, isNull);
      },
    );
  });
}
