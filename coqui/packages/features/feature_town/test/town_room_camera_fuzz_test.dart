import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/town_3d_room_canvas_view.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

enum _Tap { none, floor, prop }

typedef _Frame = ({TownRoomCorner corner, bool walking});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '200 random taps, drags and ticks: no mid-walk corner flips, no surprise zoom, camera inside the margins',
    (tester) async {
      const viewport = Size(390, 844);
      const dpr = 3.0;
      tester.view.physicalSize = viewport * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final content = TownShotContent.load('es');
      final room = content.rooms['family_house_kitchen']!;
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: 'family_house',
          currentRoomId: 'family_house_kitchen',
          learnerLevel: CefrLevel.a1,
        ),
      );
      await tester.pumpWidget(
        wrapRoom(
          MediaQuery(
            data: const MediaQueryData(size: viewport, devicePixelRatio: dpr),
            child: TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: content.castPack(room, const ['abuela', 'mama']),
              ),
              spritePack: CreatorSpritePack.decode(
                File('assets/creator_manifest.json').readAsStringSync(),
                File('assets/creator_sprites.bin').readAsBytesSync(),
              ),
              angledSpritePack: CreatorSpritePack.decode(
                File('assets/creator_angled_hd_manifest.json')
                    .readAsStringSync(),
                File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
              ),
              worldSprites: TownWorldSpritePack.decode(
                File('assets/town_world_manifest.json').readAsStringSync(),
                File('assets/town_world_sprites.bin').readAsBytesSync(),
              ),
              pointPack: TownPointPackLoader.decode(
                File('assets/town_props.tpp').readAsBytesSync(),
              ),
              angledPropPack: TownAngledPropPack.decode(
                File('assets/town_props_angled_manifest.json')
                    .readAsStringSync(),
                File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
              ),
              lifeStage: TownSaveStore.lifeStageKid,
              // Short, so Mamá's guidance also moves her during the run.
              idleNudgeDelay: const Duration(milliseconds: 300),
            ),
          ),
          surfaceSize: viewport,
        ),
      );
      await tester.pump();
      await tester.pump();

      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      final bundle = state.currentVisualBundle!;
      expect(bundle.is3dRoom, isTrue);
      expect(state.cameraZoom, 2);
      final block = engine.state.timeBlock;
      final marginX = bundle.scene3d!.marginX;
      final marginY = bundle.scene3d!.marginY;
      final stage = find.byKey(TownRoomKeys.stagePixelViewKey);

      final rng = math.Random(1015);
      var lastTap = _Tap.none;
      var previous = (corner: state.activeRoomCorner, walking: state.isWalking);
      var step = 0;
      var cornerTurns = 0;
      var idlePans = 0;
      var floorTaps = 0;
      var propTaps = 0;
      var drags = 0;
      var pumps = 0;

      void check() {
        final _Frame now = (
          corner: state.activeRoomCorner,
          walking: state.isWalking,
        );
        final reason = 'step $step';
        if (now.corner != previous.corner) {
          expect(
            previous.walking && now.walking,
            isFalse,
            reason: '$reason: corner flipped mid-walk',
          );
          expect(
            previous.walking && !now.walking,
            isTrue,
            reason: '$reason: corner turned without a walk ending',
          );
          expect(lastTap, _Tap.floor, reason: '$reason: turned after a prop');
          cornerTurns++;
        }
        previous = now;
        // The zoom button is not pressed here, so only a listening prompt may
        // change the zoom.
        final listening =
            state.effectiveActivePrompt?.kind == TownPromptKind.listening;
        expect(
          state.cameraZoom,
          listening ? 1 : 2,
          reason: '$reason: surprise zoom change',
        );
        final cam = state.currentCamera;
        if (state.cameraZoom == 1) {
          expect(cam, [0, 0, bundle.pictureW, bundle.pictureH], reason: reason);
        } else {
          expect(cam[0], greaterThanOrEqualTo(marginX), reason: reason);
          expect(
            cam[0] + cam[2],
            lessThanOrEqualTo(bundle.pictureW - marginX),
            reason: reason,
          );
          if (cam[3] <= bundle.pictureH - 2 * marginY) {
            expect(cam[1], greaterThanOrEqualTo(marginY), reason: reason);
            expect(
              cam[1] + cam[3],
              lessThanOrEqualTo(bundle.pictureH - marginY),
              reason: reason,
            );
          } else {
            expect(cam[1], greaterThanOrEqualTo(0), reason: reason);
            expect(
              cam[1] + cam[3],
              lessThanOrEqualTo(bundle.pictureH),
              reason: reason,
            );
          }
        }
        expect(identical(state.currentVisualBundle, bundle), isTrue);
        expect(engine.commands.whereType<TravelTo>(), isEmpty, reason: reason);
      }

      Offset screenOf(double picX, double picY) {
        final cam = state.currentCamera;
        final size = tester.getSize(stage);
        return tester.getTopLeft(stage) +
            Offset(
              (picX - cam[0]) * size.width / cam[2],
              (picY - cam[1]) * size.height / cam[3],
            );
      }

      // Whether a touch at [at] lands on the room picture and not on a button
      // or panel drawn over it.
      bool reachesStage(Offset at) {
        if (!(Offset.zero & viewport).contains(at)) return false;
        final picture = tester.renderObject(
          find.descendant(
            of: stage,
            matching: find.byType(Town3dRoomCanvasView),
          ),
        );
        return tester
            .hitTestOnBinding(at)
            .path
            .any((e) => identical(e.target, picture));
      }

      bool inView(double x, double y) {
        final cam = state.currentCamera;
        return x > cam[0] + 3 &&
            x < cam[0] + cam[2] - 3 &&
            y > cam[1] + 3 &&
            y < cam[1] + cam[3] - 3;
      }

      bool onPerson(double x, double y) {
        if (state.npcHitRects.values.any(
          (r) =>
              x >= r.x - 12 &&
              x <= r.x + r.w + 12 &&
              y >= r.y - 12 &&
              y <= r.y + r.h + 12,
        )) {
          return true;
        }
        // Tapping over the kid while holding an item (e.g. kitchen guineo)
        // triggers RoomTapSelf instead of a floor walk.
        final kid = bundle.projectFloorPoint(
          state.playerPosition.x,
          state.playerPosition.y,
          corner: state.activeRoomCorner,
          block: block,
        );
        return (x - kid.x).abs() <= 40 && y >= kid.y - 122 && y <= kid.y + 10;
      }

      bool nearDoorway(TownPoint p, double margin) => bundle.layout.doorways
          .any((d) => bundle.isInDoorwayTriggerZone(p, d, margin: margin));

      bool pathCrossesDoorway(TownPoint a, TownPoint b) {
        for (var i = 1; i <= 8; i++) {
          final t = i / 8.0;
          final sample = (x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t);
          if (nearDoorway(sample, 8)) return true;
        }
        return false;
      }

      Town3dHitTarget? hitAt(double x, double y) =>
          bundle.hitTest3d(x, y, corner: state.activeRoomCorner, block: block);

      // The corners of the box around the walkable floor.
      final walkable = [
        for (var y = 0.0; y < bundle.layout.sizeH; y += 4)
          for (var x = 0.0; x < bundle.layout.sizeW; x += 4)
            if (bundle.runtime.isWalkable(x, y)) (x: x, y: y),
      ];
      final xs = walkable.map((p) => p.x);
      final ys = walkable.map((p) => p.y);
      final farCorners = [
        for (final x in [xs.reduce(math.min), xs.reduce(math.max)])
          for (final y in [ys.reduce(math.min), ys.reduce(math.max)])
            (x: x, y: y),
      ];

      double distanceSquared(TownPoint a, TownPoint b) =>
          (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y);

      // The best of a few random empty-floor points in view: the farthest from
      // the player, or, with [toward], the nearest to that point. Both take
      // walks to the far parts of the room, where the corner turns.
      List<Offset> floorTargets({TownPoint? toward}) {
        Offset? chosen;
        var best = double.negativeInfinity;
        var found = 0;
        final from = state.playerPosition;
        for (var tries = 0; tries < 400 && found < 8; tries++) {
          final p = (
            x: rng.nextDouble() * bundle.layout.sizeW,
            y: rng.nextDouble() * bundle.layout.sizeH,
          );
          if (!bundle.runtime.isWalkable(p.x, p.y) ||
              nearDoorway(p, 40) ||
              pathCrossesDoorway(from, p)) {
            continue;
          }
          final at = bundle.projectFloorPoint(
            p.x,
            p.y,
            corner: state.activeRoomCorner,
            block: block,
          );
          if (!inView(at.x, at.y) || onPerson(at.x, at.y)) continue;
          final clear = const [
            (0, 0),
            (-3, 0),
            (3, 0),
            (0, -3),
            (0, 3),
          ].every((o) => hitAt(at.x + o.$1, at.y + o.$2) == null);
          if (!clear) continue;
          final screen = screenOf(at.x, at.y);
          if (!reachesStage(screen)) continue;
          found++;
          final score = toward == null
              ? distanceSquared(p, from)
              : -distanceSquared(p, toward);
          if (score > best) {
            best = score;
            chosen = screen;
          }
        }
        return [?chosen];
      }

      List<Offset> propTargets() {
        final targets = <Offset>[];
        for (final area in bundle.layout.touchAreas) {
          final rect = bundle.projectedRectForItemOrTouchArea(
            area.id,
            corner: state.activeRoomCorner,
            block: block,
          );
          if (rect == null) continue;
          final x = rect.x + rect.w * 0.5;
          final y = rect.y + rect.h * 0.5;
          if (!inView(x, y) || onPerson(x, y)) continue;
          final hit = hitAt(x, y);
          if (hit == null || hit.doorwayId != null) continue;
          final matched = bundle.layout.touchAreas.where(
            (a) =>
                a.id == hit.touchAreaId ||
                (hit.itemId != null && a.itemId == hit.itemId),
          );
          if (matched.isEmpty) continue;
          final stand = bundle.standSpotForTouchArea(
            matched.first,
            from: state.playerPosition,
          );
          if (nearDoorway(stand, 8)) continue;
          final screen = screenOf(x, y);
          if (reachesStage(screen)) targets.add(screen);
        }
        return targets;
      }

      Future<void> frame([Duration duration = Duration.zero]) async {
        await tester.pump(duration);
        check();
      }

      Future<void> pumpTicks() async {
        pumps++;
        final ticks = 1 + rng.nextInt(6);
        for (var i = 0; i < ticks; i++) {
          await frame(const Duration(milliseconds: 75));
        }
      }

      Future<void> finishWalk() async {
        for (var i = 0; i < 100 && state.isWalking; i++) {
          await frame(const Duration(milliseconds: 75));
        }
      }

      Future<void> tapOne(List<Offset> targets, _Tap kind) async {
        final at = targets[rng.nextInt(targets.length)];
        lastTap = kind;
        await tester.tapAt(at);
        await frame();
        expect(state.isWalking, isTrue, reason: 'step $step: ${kind.name} tap');
      }

      for (step = 0; step < 200; step++) {
        // Half of the steps pump, so that many walks get to finish.
        switch (rng.nextInt(8)) {
          case 0 || 1:
            // Some taps head for a far corner and let the walk arrive: other
            // taps would usually retarget it first.
            final toward = rng.nextBool()
                ? farCorners[rng.nextInt(farCorners.length)]
                : null;
            final targets = floorTargets(toward: toward);
            if (targets.isEmpty) {
              await pumpTicks();
            } else {
              floorTaps++;
              await tapOne(targets, _Tap.floor);
              if (toward != null) await finishWalk();
            }
          case 2:
            final targets = propTargets();
            if (targets.isEmpty) {
              await pumpTicks();
            } else {
              propTaps++;
              await tapOne(targets, _Tap.prop);
            }
          case 3:
            var offset = Offset.zero;
            while (offset.distance < 80) {
              offset = Offset(
                rng.nextDouble() * 400 - 200,
                rng.nextDouble() * 400 - 200,
              );
            }
            var from = Offset.zero;
            for (var tries = 0; tries < 50; tries++) {
              from = Offset(
                40 + rng.nextDouble() * 310,
                200 + rng.nextDouble() * 400,
              );
              if (reachesStage(from)) break;
            }
            expect(reachesStage(from), isTrue, reason: 'step $step: no stage');
            drags++;
            final idle = !state.isWalking;
            await tester.dragFrom(from, offset);
            await frame();
            final pan = state.cameraPan;
            if (idle && state.cameraZoom == 2 && (pan.x != 0 || pan.y != 0)) {
              idlePans++;
            }
          default:
            await pumpTicks();
        }
      }

      // The run really exercised each kind of input and an auto-turn.
      expect(floorTaps, greaterThan(10));
      expect(propTaps, greaterThan(10));
      expect(drags, greaterThan(10));
      expect(pumps, greaterThan(10));
      expect(idlePans, greaterThan(0));
      expect(cornerTurns, greaterThanOrEqualTo(3));
      // ignore: avoid_print
      print(
        'camera fuzz: floor=$floorTaps prop=$propTaps drag=$drags '
        'pump=$pumps idlePans=$idlePans cornerTurns=$cornerTurns',
      );

      state.toggleCameraZoom();
      await tester.pump();
      expect(state.cameraZoom, 1);
      for (final corner in TownRoomCorner.values) {
        state.setRoomCorner(corner, pin: true);
        await tester.pump(const Duration(milliseconds: 300));
        expect(state.activeRoomCorner, corner);
        expect(state.currentCamera, [0, 0, bundle.pictureW, bundle.pictureH]);
        final size = tester.getSize(stage);
        expect(size.width, lessThanOrEqualTo(viewport.width));
        expect(size.height, lessThanOrEqualTo(viewport.height));
      }
    },
  );
}
