import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

const _window = 'ta_fh_front_window';

/// The saved porch after [play], as the screen would restore it.
Map<String, Object?> _savedAfter(
  TownPack pack,
  void Function(RoomScriptHost host) play,
) {
  final host = porchHost(pack)..enter();
  play(host);
  return host.script.save();
}

/// All four plants watered, Abuela refilling the bottle, shutters closed again.
void _playThroughPlants(RoomScriptHost host) {
  playPorchThroughThirst(host);
  host
    ..tapProp(PorchRoomScript.shuttersFixtureId)
    ..tapProp(PorchRoomScript.waterBottleId);
  for (final plant in PorchRoomScript.plantIds) {
    if (host.script.heldItem?.poursLeft == 0) {
      host.tapNpc(PorchRoomScript.guestAbuelaId);
    }
    host.tapProp(plant);
  }
  host
    ..tapProp(PorchRoomScript.sideTableSurfaceId)
    // A tap on Mamá calls her away from the window, so closing is no slam.
    ..tapNpc(PorchRoomScript.companionMamaId)
    ..tapProp(PorchRoomScript.shuttersFixtureId);
}

Future<void> _settleLines(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 600));
  }
}

/// A pixel of the touch area [id] that no person's tap box covers.
({double x, double y}) _freePixel(TownRoomScreenState state, String id) {
  final bundle = state.currentVisualBundle!;
  final corner = state.activeRoomCorner;
  final rects = [
    bundle.projectedRectForItemOrTouchArea(id, corner: corner)!,
    if (bundle.scene3d != null) ...[
      for (final t in bundle.scene3d!.resolveHitTargets(
        bundle.scene3d!.bakeFor(TownTimeBlock.morning, corner),
        propStates: state.roomHost?.script.propStates ?? const {},
      ))
        if (t.touchAreaId == id && t.id != id)
          t.screenRect(
            bundle.scene3d!.bakeFor(TownTimeBlock.morning, corner).width,
            bundle.scene3d!.bakeFor(TownTimeBlock.morning, corner).height,
          ),
    ],
  ];
  const steps = [0.5, 0.3, 0.7, 0.1, 0.9];
  for (final rect in rects) {
    for (final fy in steps) {
      for (final fx in steps) {
        final x = rect.x + rect.w * fx;
        final y = rect.y + rect.h * fy;
        final hit = bundle.hitTest3d(
          x,
          y,
          corner: corner,
          block: TownTimeBlock.morning,
        );
        final isDoor =
            id == 'ta_fh_front_door' &&
            hit?.doorwayId == PorchRoomScript.livingDoorwayId;
        if (hit?.touchAreaId != id && !isDoor) continue;
        final onPerson = state.npcHitRects.values.any(
          (r) => x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h,
        );
        if (!onPerson) return (x: x, y: y);
      }
    }
  }
  fail('no free pixel for $id');
}

/// The painted pixels of the left shutter wing's strip of the window.
Future<List<int>> _shutterStrip(
  WidgetTester tester,
  TownRoomScreenState state,
) async {
  final rect = state.currentVisualBundle!.projectedRectForItemOrTouchArea(
    _window,
    corner: state.activeRoomCorner,
  )!;
  final cam = state.currentCamera;
  final frame = state.currentFrame;
  final Uint32List pixels = (await tester.runAsync(
    () => rasterize3dFrameForTest(
      state.currentFrame3d!,
      width: frame.w,
      height: frame.h,
      cam: cam,
    ),
  ))!;
  int fx(double x) => ((x - cam[0]) * frame.w / cam[2]).round();
  int fy(double y) => ((y - cam[1]) * frame.h / cam[3]).round();
  return [
    for (var y = fy(rect.y + 10); y < fy(rect.y + rect.h * 0.5); y++)
      for (var x = fx(rect.x + 2); x < fx(rect.x + 22); x++)
        pixels[y * frame.w + x],
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late FakeTownPack pack;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    pack = loadPorchEsPack();
  });

  /// A fresh porch screen restored from [saved], its arrival lines finished.
  Future<TownRoomScreenState> pumpPorch(
    WidgetTester tester,
    Map<String, Object?>? saved, {
    required FakeClipPlayer clips,
    bool reduceMotion = true,
  }) async {
    setPhoneViewport(tester);
    final store = FakeKeyValueStore();
    if (saved != null) {
      await TownSaveStore.persistWorldFlags(
        store: store,
        worldFlags: {
          RoomScriptHost.worldFlagKey(PorchRoomScript.porchRoomId): saved,
        },
        clock: FakeClock(),
      );
    }
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          key: UniqueKey(),
          services: makeRoomServices(
            engine: FakeTownEngine(initialState: porchSnapshot()),
            pack: pack,
            clips: clips,
            townStore: store,
            reduceMotion: reduceMotion,
          ),
          spritePack: creators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: () {},
        ),
      ),
    );
    await tester.pump();
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    state.setCameraZoom(1, pin: true);
    await _settleLines(tester);
    return state;
  }

  Future<void> tearDownScreen(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  group('every porch target answers a tap', () {
    final states = <String, void Function(RoomScriptHost)?>{
      'fresh': null,
      'after call_abuela': (host) => host
        ..tapProp(PorchRoomScript.shuttersFixtureId)
        ..tapDoor(PorchRoomScript.livingDoorwayId),
      'after everyone_thirsty': playPorchThroughThirst,
      'after thirsty_plants': _playThroughPlants,
      'with Mamá chatting at the window': (host) {
        _playThroughPlants(host);
        host.tapProp(PorchRoomScript.shuttersFixtureId);
      },
    };
    for (final entry in states.entries) {
      testWidgets(entry.key, (tester) async {
        final play = entry.value;
        final saved = play == null ? null : _savedAfter(pack, play);
        final clips = FakeClipPlayer();
        var state = await pumpPorch(tester, saved, clips: clips);
        final script = state.roomHost!.script;
        final targets = [
          ...script.targets.keys,
          for (final npc in script.npcs.values)
            if (npc.visible) 'npc:${npc.npcId}',
        ];
        for (final target in targets) {
          // Every tap starts from the same saved porch.
          state = await pumpPorch(tester, saved, clips: clips);
          clips.played.clear();
          clips.tones.clear();
          if (target.startsWith('npc:')) {
            await tapScenePixel(tester, 0, 0, npc: target.substring(4));
          } else {
            final p = _freePixel(state, target);
            await tapScenePixel(tester, p.x, p.y);
          }
          await _settleLines(tester);
          expect(
            clips.played.isNotEmpty || clips.tones.isNotEmpty,
            isTrue,
            reason: '$target gave no feedback',
          );
          expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);
        }
        await tearDownScreen(tester);
      });
    }
  });

  testWidgets('two slams leave the shutters drawn closed', (tester) async {
    final state = await pumpPorch(
      tester,
      _savedAfter(pack, _playThroughPlants),
      clips: FakeClipPlayer(),
    );
    Map<String, String> props() => state.roomHost!.script.propStates;
    expect(props()[PorchRoomScript.shuttersFixtureId], 'closed');

    final p = _freePixel(state, _window);
    await tapScenePixel(tester, p.x, p.y);
    await _settleLines(tester);
    expect(props()[PorchRoomScript.shuttersFixtureId], 'open');
    final open = await _shutterStrip(tester, state);

    await tapShutterFlank(tester);
    await tapShutterFlank(tester);
    await _settleLines(tester);
    expect(props()[PorchRoomScript.shuttersFixtureId], 'closed');
    final closed = await _shutterStrip(tester, state);
    var changed = 0;
    for (var i = 0; i < open.length; i++) {
      if (open[i] != closed[i]) changed++;
    }
    expect(changed, greaterThan(open.length ~/ 4));
    await tearDownScreen(tester);
  });

  testWidgets(
    'the goal ring opens the sheet and flashes when a quest is done',
    (tester) async {
      final state = await pumpPorch(tester, null, clips: FakeClipPlayer());
      TownGoalRingButton ring() => tester.widget<TownGoalRingButton>(
        find.byKey(TownRoomKeys.goalRingKey),
      );
      expect(find.byKey(TownRoomKeys.goalRingKey), findsOneWidget);
      expectNoRemovedHud();
      await tester.tap(find.byKey(TownRoomKeys.goalRingKey));
      await tester.pumpAndSettle();
      expect(find.byKey(TownQuestKeys.questSheetKey), findsOneWidget);
      await tester.tap(find.byKey(TownQuestKeys.questCloseButtonKey));
      await tester.pumpAndSettle();

      for (final id in [_window, 'ta_fh_front_door']) {
        expect(ring().completed, isFalse);
        final p = _freePixel(state, id);
        await tapScenePixel(tester, p.x, p.y);
      }
      expect(ring().completed, isTrue);
      expect(ring().completedSteps, ring().totalSteps);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(ring().completed, isFalse);
      await tearDownScreen(tester);
    },
  );

  testWidgets('a refused tap starts no sparkles and a success does', (
    tester,
  ) async {
    final state = await pumpPorch(
      tester,
      _savedAfter(pack, (host) {
        _playThroughPlants(host);
        host.tapProp(PorchRoomScript.shuttersFixtureId);
      }),
      clips: FakeClipPlayer(),
      reduceMotion: false,
    );
    Future<void> slam() async {
      await tapShutterFlank(tester);
      for (var i = 0; i < 400 && state.isWalking; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump();
    }

    await slam();
    expect(state.roomHost!.script.save()['slams'], 1);
    expect(state.sparkleTicksRemaining, 0);
    await slam();
    expect(state.roomHost!.script.save()['slams'], 2);
    expect(state.sparkleTicksRemaining, greaterThan(0));
    await tearDownScreen(tester);
  });
}
