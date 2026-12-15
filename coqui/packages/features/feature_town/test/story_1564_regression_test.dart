import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/rooms/specs/colmado_interior.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_npc_layout.dart';
import 'package:feature_town/src/town_room_art.dart' show TownNpcPose;
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

/// The floor hidden behind the tall beverage cooler (#1564).
bool _behindCooler(({double x, double y}) w) => w.x > 1.10 && w.y < -0.46;

bool _opsOverlapScreen(Town3dDrawOp a, Town3dDrawOp b) =>
    a.minSx < b.maxSx &&
    a.maxSx > b.minSx &&
    a.minSy < b.maxSy &&
    a.maxSy > b.minSy;

double _dist(TownPoint a, TownPoint b) {
  final dx = a.x - b.x;
  final dy = a.y - b.y;
  return math.sqrt(dx * dx + dy * dy);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack creators;
  late TownAngledPropPack angledProps;
  late TownShotContent esContent;

  setUpAll(() {
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    esContent = TownShotContent.load('es');
  });

  TownRoomVisualBundle colmado({List<String> cast = const []}) {
    final room = esContent.rooms['colmado_interior']!;
    return TownRoomVisualBundle.build(
      layout: room,
      pack: esContent.castPack(room, cast),
      isHomeBuilding: false,
      angledPropPack: angledProps,
    );
  }

  group('(a) colmado_interior behind-cooler alley is solid floor', () {
    test('no floor point behind the cooler is walkable', () {
      final bundle = colmado();
      final space = bundle.scene3d.roomFloorSpace;
      var sampled = 0;
      for (var wx = 1.1005; wx <= 3.25; wx += 0.025) {
        for (var wy = -2.80; wy < -0.46; wy += 0.025) {
          final l = space.toLayout(wx, wy);
          sampled++;
          expect(
            bundle.runtime.isWalkable(l.x, l.y),
            isFalse,
            reason: 'world ($wx, $wy) behind beverage_cooler is walkable',
          );
        }
      }
      expect(sampled, greaterThan(5000));
    });

    test('free taps and walks into the alley never place or route the player '
        'behind the cooler', () {
      final bundle = colmado();
      final runtime = bundle.runtime;
      final space = bundle.scene3d.roomFloorSpace;
      final spawn = bundle.layout.spots['spawn']!;
      final starts = <TownPoint>[
        spawn,
        colmadoInteriorSafeSpots['produce']!,
        colmadoInteriorSafeSpots['cooler']!,
        colmadoInteriorSafeSpots['counter']!,
        space.toLayout(0.48, -0.58),
      ];
      final taps = <TownPoint>[
        // Straight into the alley, along its length.
        for (final wy in const [-0.50, -0.80, -1.20, -1.60, -2.00, -2.40])
          for (final wx in const [1.15, 1.45, 1.80, 2.10])
            space.toLayout(wx, wy),
        // Just below the eggs and in the east gap beside the cooler.
        space.toLayout(0.48, -0.70),
        space.toLayout(0.90, -0.50),
        space.toLayout(1.20, -0.42),
        space.toLayout(2.30, -0.40),
        // Behind the cooler itself and in the slits by the east wall.
        space.toLayout(2.60, -1.50),
        space.toLayout(3.22, -1.50),
        space.toLayout(2.60, -2.70),
        space.toLayout(1.90, -2.70),
      ];

      void expectVisible(TownPoint p, String why) {
        final w = space.toWorld(p.x, p.y);
        expect(
          _behindCooler(w),
          isFalse,
          reason: '$why lands behind beverage_cooler at world $w',
        );
      }

      for (final start in starts) {
        for (final tap in taps) {
          // What `RoomActorsController.movePlayerTo` does with a free tap.
          final dest = runtime.clampToWalkable(tap.x, tap.y);
          expectVisible(dest, 'tap $tap destination');
          final path = runtime.findPath(start, dest);
          expect(path, isNotEmpty);
          for (var i = 1; i < path.length; i++) {
            for (var k = 0; k <= 20; k++) {
              final t = k / 20;
              expectVisible((
                x: path[i - 1].x + (path[i].x - path[i - 1].x) * t,
                y: path[i - 1].y + (path[i].y - path[i - 1].y) * t,
              ), 'route $start -> $tap');
            }
          }
          // The walk itself, tick by tick at the kid's speed.
          var pos = start;
          for (var tick = 0; tick < 400; tick++) {
            pos = runtime.moveTowards(pos, dest, RoomActorsController.speed);
            expectVisible(pos, 'walk $start -> $tap tick $tick');
            if (_dist(pos, dest) <= 1e-6) break;
          }
        }
      }
    });

    test('screen taps on the alley floor from every corner unproject to '
        'visible floor', () {
      final bundle = colmado();
      final space = bundle.scene3d.roomFloorSpace;
      for (final corner in TownRoomCorner.values) {
        final bake = bundle.scene3d.bakeFor(TownTimeBlock.morning, corner);
        for (final (wx, wy) in const [
          (1.20, -0.60),
          (1.50, -1.20),
          (1.90, -1.90),
          (2.00, -0.60),
          (1.40, -2.40),
        ]) {
          final pic = bake.projectWorld(wx, wy, 0.0);
          final floor = bundle.unprojectFloor(pic.x, pic.y, corner: corner);
          final dest = bundle.runtime.clampToWalkable(floor.x, floor.y);
          expect(
            _behindCooler(space.toWorld(dest.x, dest.y)),
            isFalse,
            reason: '$corner tap at world ($wx, $wy) lands behind the cooler',
          );
        }
      }
    });

    test('every prop stand spot, safe spot, and the doorway stay walkable, '
        'reachable from spawn, and out of the alley', () {
      final bundle = colmado();
      final runtime = bundle.runtime;
      final space = bundle.scene3d.roomFloorSpace;
      final spawn = bundle.layout.spots['spawn']!;
      final spec = colmadoInterior3dSpec(layout: bundle.layout);
      final points = <String, TownPoint>{
        for (final p in spec.props)
          if (p.standWorld != null)
            'prop ${p.id}': space.toLayout(p.standWorld!.x, p.standWorld!.y),
        for (final t
            in bundle.scene3d
                .bakeFor(TownTimeBlock.morning, TownRoomCorner.se)
                .hitTargets)
          if (t.standPoint != null) 'target ${t.id}': t.standPoint!,
        for (final e in colmadoInteriorSafeSpots.entries)
          if (e.key != 'clerk' && e.key != 'colmado_clerk')
            'safe ${e.key}': e.value,
        for (final e in bundle.layout.spots.entries) 'layout ${e.key}': e.value,
        for (final d in spec.doorways) ...{
          'door ${d.id} stand': space.toLayout(d.standWorld.x, d.standWorld.y),
          'door ${d.id} threshold': space.toLayout(
            d.thresholdWorld.x,
            d.thresholdWorld.y,
          ),
        },
      };
      expect(points.keys.where((k) => k.startsWith('prop ')), hasLength(28));
      for (final MapEntry(key: name, value: p) in points.entries) {
        if (name.contains('clerk')) continue;
        expect(runtime.isWalkable(p.x, p.y), isTrue, reason: '$name blocked');
        expect(
          _behindCooler(space.toWorld(p.x, p.y)),
          isFalse,
          reason: '$name is behind beverage_cooler',
        );
        final path = runtime.findPath(spawn, p);
        expect(path, isNotEmpty, reason: '$name unreachable');
        expect(
          _dist(path.last, p),
          lessThan(1e-6),
          reason: '$name unreachable from spawn (route ends at ${path.last})',
        );
      }
    });

    test('the kid standing at every east-side stand spot draws in front of '
        'the cooler in the SE and SW views', () {
      final bundle = colmado();
      final room = bundle.layout;
      final pack = esContent.castPack(room, const []);
      final snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 100,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      final flags = TownVisualFlags.computeFlags(
        layout: room,
        snapshot: snap,
        isHomeBuilding: false,
        activeHomeItemToggles: const {},
      );
      final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
      final space = bundle.scene3d.roomFloorSpace;
      var checked = 0;
      for (final corner in const [TownRoomCorner.se, TownRoomCorner.sw]) {
        final bake = bundle.scene3d.bakeFor(TownTimeBlock.morning, corner);
        final spawn = room.spots['spawn']!;
        final cam = bundle.cameraAt(
          spawn.x,
          spawn.y,
          zoom: 1,
          frame: frame,
          corner: corner,
          overview: true,
        );
        for (final target in bake.hitTargets) {
          final stand = target.standPoint;
          if (stand == null) continue;
          if (space.toWorld(stand.x, stand.y).x < 1.0) continue;
          bundle.renderFrame(
            frame: frame,
            cam: cam,
            snapshot: snap,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: flags,
            activeHomeItemToggles: const {},
            playerX: stand.x,
            playerY: stand.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
            angledSpritePack: creators,
            playerWorldYaw: corner.yaw + math.pi * 0.5,
            isA1KidMode: true,
            corner: corner,
          );
          final f = bundle.last3dFrame!;
          final playerOp = f.actorOps.whereType<Town3dSpriteOp>().singleWhere(
            (op) =>
                op.layer == Town3dDrawLayer.interior &&
                op.slotKey == 'actor:player',
          );
          final merged = mergeDynamicOpsIntoSorted(
            f.bake.canvasScene.interior,
            [playerOp],
          );
          final playerIdx = merged.indexOf(playerOp);
          for (var i = playerIdx + 1; i < merged.length; i++) {
            final after = merged[i];
            if (after is Town3dBoxOp &&
                after.maxZ > 0.20 &&
                after.minCx >= 2.20 &&
                after.minCy <= -0.44 &&
                _opsOverlapScreen(after, playerOp)) {
              fail(
                '$corner: cooler box cx=[${after.minCx}..${after.maxCx}] '
                'cy=[${after.minCy}..${after.maxCy}] draws over the kid at '
                '${target.id}',
              );
            }
          }
          checked++;
        }
      }
      expect(checked, greaterThanOrEqualTo(10));
    });
  });

  group('(b) live companion never jumps at render time', () {
    late TownRoomVisualBundle bundle;
    late TownSnapshot snap;
    late Set<String> flags;
    late StoryFrame frame;
    late List<int> cam;
    late TownPack pack;

    setUp(() {
      bundle = colmado(cast: const ['mama']);
      final room = bundle.layout;
      pack = esContent.castPack(room, const ['mama']);
      snap = TownSnapshot(
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        learnerLevel: CefrLevel.a1,
        money: 100,
        appearance: CreatorCatalog.defaultKidAppearance,
      );
      flags = TownVisualFlags.computeFlags(
        layout: room,
        snapshot: snap,
        isHomeBuilding: false,
        activeHomeItemToggles: const {},
      );
      frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
      final spawn = room.spots['spawn']!;
      cam = bundle.cameraAt(
        spawn.x,
        spawn.y,
        zoom: 1,
        frame: frame,
        corner: TownRoomCorner.se,
        overview: true,
      );
    });

    TownPoint renderMami({
      required TownPoint player,
      required CreatorPose playerPose,
      required TownPoint mami,
      TownPoint? drawnAt,
      TownNpcPose mamiPose = TownNpcPose.idle,
      int tick = 0,
    }) {
      final spots = <String, TownPoint>{};
      bundle.renderFrame(
        frame: frame,
        cam: cam,
        snapshot: snap,
        pack: pack,
        isHomeBuilding: false,
        activeFlags: flags,
        activeHomeItemToggles: const {},
        playerX: player.x,
        playerY: player.y,
        playerDirection: CreatorDirection.front,
        playerPose: playerPose,
        animTick: tick,
        spritePack: creators,
        angledSpritePack: creators,
        playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
        isA1KidMode: true,
        corner: TownRoomCorner.se,
        companionNpcId: 'mama',
        companionPosition: mami,
        companionDrawnAt: drawnAt,
        companionPose: mamiPose,
        npcSpotsOut: spots,
      );
      return spots['mama']!;
    }

    test('the kid walks from produce onto Mami by the cooler and stops: her '
        'rendered spot never moves', () {
      final space = bundle.scene3d.roomFloorSpace;
      final mami = bundle.runtime.clampToWalkable(
        colmadoInteriorSafeSpots['cooler']!.x,
        colmadoInteriorSafeSpots['cooler']!.y,
      );
      // The kid stops right on her tile, then just beside her.
      for (final stop in [mami, space.toLayout(1.60, -0.30)]) {
        var kid = colmadoInteriorSafeSpots['produce']!;
        TownPoint? last;
        for (var tick = 0; tick < 400; tick++) {
          final next = bundle.runtime.moveTowards(
            kid,
            stop,
            RoomActorsController.speed,
          );
          final arrived = _dist(next, stop) <= 1e-6;
          kid = next;
          final at = renderMami(
            player: kid,
            playerPose: arrived ? CreatorPose.idle : CreatorPose.walk,
            mami: mami,
            tick: tick,
          );
          if (last != null) {
            expect(
              _dist(at, last),
              lessThan(1e-9),
              reason: 'Mami jumped ${_dist(at, last)} px at tick $tick',
            );
          }
          expect(_dist(at, mami), lessThan(1e-9));
          last = at;
          if (arrived) {
            // A few idle frames after the stop: still no jump.
            for (var idle = 1; idle <= 3; idle++) {
              final still = renderMami(
                player: kid,
                playerPose: CreatorPose.idle,
                mami: mami,
                tick: tick + idle,
              );
              expect(_dist(still, mami), lessThan(1e-9));
            }
            break;
          }
        }
      }
    });

    test('when the kid stops on a shown Mami her body walks aside one step '
        'per tick to a separated, visible spot while her spot stays put', () {
      final space = bundle.scene3d.roomFloorSpace;
      for (final (wx, wy) in const [
        (1.82, -0.35), // cooler safe spot
        (1.42, -0.40), // right-shelf stand spot
        (-1.72, 0.45), // produce
        (0.0, -0.58), // counter
      ]) {
        final start = bundle.runtime.clampToWalkable(
          space.toLayout(wx, wy).x,
          space.toLayout(wx, wy).y,
        );
        final npc = RoomNpcRoutine()..placeAt(start);
        // First frame: the kid is still walking, so she is shown as placed.
        expect(npc.standClear(bundle, null), start);
        expect(npc.drawnAt, start);
        // The kid stops right on her: no jump this frame, a walk instead.
        final kid = start;
        expect(npc.standClear(bundle, kid), start);
        expect(npc.drawnAt, start, reason: 'making room never jumps');
        expect(npc.target, isNotNull, reason: 'Mami at ($wx, $wy) walks aside');
        var rendered = renderMami(
          player: kid,
          playerPose: CreatorPose.idle,
          mami: npc.position!,
          drawnAt: npc.drawnAt,
          mamiPose: TownNpcPose.walk,
        );
        expect(_dist(rendered, start), lessThan(1e-9));
        var ticks = 0;
        while (npc.target != null && ticks < 100) {
          final before = npc.drawnAt!;
          npc.step(bundle);
          ticks++;
          expect(npc.standClear(bundle, kid), start, reason: 'spot stays');
          final after = npc.drawnAt!;
          expect(
            _dist(before, after),
            lessThanOrEqualTo(RoomNpcRoutine.speed + 1e-6),
            reason: 'tick $ticks moved ${_dist(before, after)} px',
          );
          final next = renderMami(
            player: kid,
            playerPose: CreatorPose.idle,
            mami: npc.position!,
            drawnAt: after,
            mamiPose: npc.target == null ? TownNpcPose.idle : TownNpcPose.walk,
            tick: ticks,
          );
          expect(
            _dist(next, rendered),
            lessThanOrEqualTo(RoomNpcRoutine.speed + 1e-6),
            reason: 'rendered Mami jumped at tick $ticks',
          );
          expect(_dist(next, after), lessThan(1e-9));
          rendered = next;
        }
        expect(ticks, greaterThan(1), reason: 'she walks, not snaps');
        expect(npc.target, isNull, reason: 'she arrives within 100 ticks');
        expect(npc.position, start);
        final end = npc.drawnAt!;
        expect(TownNpcLayout.floorSeparated(end, kid), isTrue);
        expect(bundle.runtime.isWalkable(end.x, end.y), isTrue);
        expect(bundle.scene3d.isDisfavoredApproachPoint(end), isFalse);
        expect(_behindCooler(space.toWorld(end.x, end.y)), isFalse);
        // Once aside, she stays put, whatever the kid's pose does.
        expect(npc.stepAsideFrom(bundle, kid, reduceMotion: false), isFalse);
        expect(npc.standClear(bundle, null), start);
        expect(npc.standClear(bundle, kid), start);
        expect(npc.drawnAt, end);
        // Her next real walk sets off from where she is drawn.
        final away = space.toLayout(0.0, 1.6);
        npc.leadTo(bundle, away, reduceMotion: false);
        expect(npc.position, end);
        expect(npc.drawnAt, end);
      }
    });

    test('stepAsideFrom leaves her alone when already apart or walking, and '
        'draws her aside at once only with reduce motion', () {
      final space = bundle.scene3d.roomFloorSpace;
      final mami = space.toLayout(-1.68, 0.33);
      final npc = RoomNpcRoutine()..placeAt(mami);
      final far = space.toLayout(1.0, 1.5);
      expect(npc.stepAsideFrom(bundle, far, reduceMotion: false), isFalse);
      expect(npc.drawnAt, mami);

      npc.target = space.toLayout(0.0, 1.0);
      expect(npc.stepAsideFrom(bundle, mami, reduceMotion: false), isFalse);
      expect(npc.target, space.toLayout(0.0, 1.0));

      npc.placeAt(mami);
      expect(npc.stepAsideFrom(bundle, mami, reduceMotion: true), isTrue);
      expect(npc.target, isNull);
      expect(npc.position, mami);
      expect(TownNpcLayout.floorSeparated(npc.drawnAt!, mami), isTrue);
    });

    test('standClear: placed on the standing kid, the first frame already '
        'draws her apart (no walk), and later frames never move her', () {
      final space = bundle.scene3d.roomFloorSpace;
      final kid = bundle.runtime.clampToWalkable(
        colmadoInteriorSafeSpots['cooler']!.x,
        colmadoInteriorSafeSpots['cooler']!.y,
      );
      final npc = RoomNpcRoutine()..placeAt(kid);
      expect(npc.standClear(bundle, kid), kid);
      expect(npc.target, isNull);
      final first = npc.drawnAt!;
      expect(TownNpcLayout.floorSeparated(first, kid), isTrue);
      expect(bundle.runtime.isWalkable(first.x, first.y), isTrue);
      expect(bundle.scene3d.isDisfavoredApproachPoint(first), isFalse);
      expect(_behindCooler(space.toWorld(first.x, first.y)), isFalse);
      expect(
        renderMami(
          player: kid,
          playerPose: CreatorPose.idle,
          mami: kid,
          drawnAt: first,
        ),
        first,
      );
      // The kid walks off and stops again: walk -> idle never moves her.
      for (final kidStanding in [null, kid, null, kid]) {
        expect(npc.standClear(bundle, kidStanding), kid);
        expect(npc.drawnAt, first);
        expect(npc.target, isNull);
        expect(
          renderMami(
            player: kid,
            playerPose: kidStanding == null
                ? CreatorPose.walk
                : CreatorPose.idle,
            mami: kid,
            drawnAt: npc.drawnAt,
          ),
          first,
        );
      }
    });

    test('standClear honors reduceMotion when toggled on after initial show', () {
      final start = bundle.runtime.clampToWalkable(
        colmadoInteriorSafeSpots['cooler']!.x,
        colmadoInteriorSafeSpots['cooler']!.y,
      );
      final npc = RoomNpcRoutine()..placeAt(start);
      // Initial frame clears _landed while kid is walking.
      expect(npc.standClear(bundle, null), start);
      expect(npc.drawnAt, start);
      // Reduce motion turns on and the kid snaps onto her spot: resolve at once
      // without starting an animated step-aside walk (ticker is stopped).
      expect(npc.standClear(bundle, start, reduceMotion: true), start);
      expect(npc.target, isNull);
      expect(TownNpcLayout.floorSeparated(npc.drawnAt!, start), isTrue);
    });

    test(
      'standClear does not unseat a seated companion when the kid stops nearby',
      () {
        final frontLayout = esContent.rooms['family_house_front']!;
        final frontBundle = TownRoomVisualBundle.build(
          layout: frontLayout,
          pack: esContent.castPack(frontLayout, const ['mama']),
          isHomeBuilding: true,
          angledPropPack: angledProps,
        );
        final seatSpot = familyHouseFrontSafeSpots['chair_mama_spot']!;
        final npc = RoomNpcRoutine()..placeAt(seatSpot);
        expect(
          npc.standClear(frontBundle, null, companionNpcId: 'mama'),
          seatSpot,
        );
        expect(
          npc.standClear(frontBundle, seatSpot, companionNpcId: 'mama'),
          seatSpot,
        );
        expect(npc.target, isNull);
        expect(npc.drawnAt, seatSpot);
      },
    );
  });
}
