import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/rooms/specs/colmado_interior.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

typedef _W = ({double x, double y});

/// A closed world-space rectangle of `colmado_interior` floor that the
/// player must never stand on: the furniture footprint together with the
/// floor behind it, up to the walls (#1564, #1566).
typedef _Pocket = ({
  String name,
  double minX,
  double minY,
  double maxX,
  double maxY,
});

const List<_Pocket> _pockets = [
  // Behind (and under) the north shelving, back wall to its front face.
  (name: 'north_shelves', minX: -2.60, minY: -2.80, maxX: 1.76, maxY: -2.22),
  // West wall to the west end of the shelving, hidden behind the rack.
  (
    name: 'north_shelves_west_nook',
    minX: -3.25,
    minY: -2.80,
    maxX: -2.60,
    maxY: -2.22,
  ),
  // West wall to the front of each produce bin.
  (
    name: 'produce_bins_north',
    minX: -3.25,
    minY: -1.35,
    maxX: -2.18,
    maxY: -0.05,
  ),
  (
    name: 'produce_bins_south',
    minX: -3.25,
    minY: 0.25,
    maxX: -2.18,
    maxY: 1.55,
  ),
  // The supply crate to the east wall.
  (name: 'supply_crate_se', minX: 2.15, minY: 0.56, maxX: 3.25, maxY: 1.44),
  // The cooler and the whole alley behind it (#1564).
  (name: 'beverage_cooler', minX: 1.10, minY: -2.80, maxX: 3.25, maxY: -0.44),
];

/// The pocket [w] is in, or `null`.
String? _pocketAt(_W w, {double tol = 1e-9}) {
  for (final p in _pockets) {
    if (w.x >= p.minX - tol &&
        w.x <= p.maxX + tol &&
        w.y >= p.minY - tol &&
        w.y <= p.maxY + tol) {
      return p.name;
    }
  }
  return null;
}

/// World x of floor grid column [i] at [stepCm] centimetres, computed from
/// whole centimetres so the grid lands exactly on the walls and footprints.
double _gx(int i, int stepCm) => (-325 + i * stepCm) / 100;
double _gy(int j, int stepCm) => (-280 + j * stepCm) / 100;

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

  TownRoomVisualBundle colmado() {
    final room = esContent.rooms['colmado_interior']!;
    return TownRoomVisualBundle.build(
      layout: room,
      pack: esContent.castPack(room, const []),
      isHomeBuilding: false,
      angledPropPack: angledProps,
    );
  }

  /// Every walkable point of an exact world grid at [stepCm] centimetres.
  List<({_W world, TownPoint layout})> walkableGrid(
    TownRoomVisualBundle bundle,
    int stepCm,
  ) {
    final space = bundle.scene3d.roomFloorSpace;
    return [
      for (var i = 0; i <= 650 ~/ stepCm; i++)
        for (var j = 0; j <= 560 ~/ stepCm; j++)
          if (bundle.runtime.isWalkable(
            space.toLayout(_gx(i, stepCm), _gy(j, stepCm)).x,
            space.toLayout(_gx(i, stepCm), _gy(j, stepCm)).y,
          ))
            (
              world: (x: _gx(i, stepCm), y: _gy(j, stepCm)),
              layout: space.toLayout(_gx(i, stepCm), _gy(j, stepCm)),
            ),
    ];
  }

  /// Fails when any point on [path] (sampled every layout pixel) or the
  /// tick-by-tick walk from its start to its end enters a pocket.
  void expectRouteClear(
    TownRoomVisualBundle bundle,
    TownPoint start,
    TownPoint dest,
    String why,
  ) {
    final space = bundle.scene3d.roomFloorSpace;
    void at(TownPoint p, String what) {
      final pocket = _pocketAt(space.toWorld(p.x, p.y), tol: -1e-6);
      if (pocket != null) {
        fail('$why: $what ${space.toWorld(p.x, p.y)} is inside $pocket');
      }
    }

    final path = bundle.runtime.findPath(start, dest);
    expect(path, isNotEmpty, reason: '$why: no route');
    for (var i = 1; i < path.length; i++) {
      final a = path[i - 1];
      final b = path[i];
      final n = math.max(1, _dist(a, b).ceil());
      for (var k = 0; k <= n; k++) {
        final t = k / n;
        at((x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), 'route');
      }
    }
    var pos = start;
    for (var tick = 0; tick < 600; tick++) {
      pos = bundle.runtime.moveTowards(pos, dest, RoomActorsController.speed);
      at(pos, 'walk tick $tick');
      if (_dist(pos, dest) <= 1e-6) break;
    }
  }

  group('(a) colmado_interior wall-back slits are sealed', () {
    test('north_shelves, the produce bins and the supply crate reach the '
        'walls, the shelf-back strip is gone, and no footprints overlap', () {
      final spec = colmadoInterior3dSpec();
      final floor = spec.floorSpace;
      final byId = {for (final o in spec.obstacles) o.id: o};

      expect(byId.containsKey('behind_cooler_alley_shelf_back'), isFalse);
      expect(byId['north_shelves']!.minWy, floor.minWy);
      expect(byId['north_shelves_west_nook']!.minWx, floor.minWx);
      expect(byId['north_shelves_west_nook']!.minWy, floor.minWy);
      expect(
        byId['north_shelves_west_nook']!.maxWx,
        byId['north_shelves']!.minWx,
      );
      expect(
        byId['north_shelves_west_nook']!.maxWy,
        byId['north_shelves']!.maxWy,
      );
      expect(byId['produce_bins_north']!.minWx, floor.minWx);
      expect(byId['produce_bins_south']!.minWx, floor.minWx);
      expect(byId['supply_crate_se']!.maxWx, floor.maxWx);

      for (var i = 0; i < spec.obstacles.length; i++) {
        final a = spec.obstacles[i];
        expect(a.minWx, greaterThanOrEqualTo(floor.minWx), reason: a.id);
        expect(a.maxWx, lessThanOrEqualTo(floor.maxWx), reason: a.id);
        expect(a.minWy, greaterThanOrEqualTo(floor.minWy), reason: a.id);
        expect(a.maxWy, lessThanOrEqualTo(floor.maxWy), reason: a.id);
        for (var j = i + 1; j < spec.obstacles.length; j++) {
          final b = spec.obstacles[j];
          final overlaps =
              a.minWx < b.maxWx &&
              a.maxWx > b.minWx &&
              a.minWy < b.maxWy &&
              a.maxWy > b.minWy;
          expect(overlaps, isFalse, reason: '${a.id} overlaps ${b.id}');
        }
      }
    });

    test('no floor point behind north_shelves, the produce bins, the supply '
        'crate or the cooler is walkable (1 cm scan, walls included)', () {
      final bundle = colmado();
      final space = bundle.scene3d.roomFloorSpace;
      var sampled = 0;
      for (final p in _pockets) {
        final nx = ((p.maxX - p.minX) * 100).round();
        final ny = ((p.maxY - p.minY) * 100).round();
        for (var i = 0; i <= nx; i++) {
          final wx = i == nx ? p.maxX : p.minX + i / 100;
          for (var j = 0; j <= ny; j++) {
            final wy = j == ny ? p.maxY : p.minY + j / 100;
            final l = space.toLayout(wx, wy);
            sampled++;
            if (bundle.runtime.isWalkable(l.x, l.y)) {
              fail('world ($wx, $wy) in ${p.name} is walkable');
            }
          }
        }
      }
      expect(sampled, greaterThan(60000));
    });

    test('every walkable floor point (5 cm grid) is outside the pockets, sits '
        'in open floor at least 20 cm wide, and is reachable from spawn', () {
      final bundle = colmado();
      final space = bundle.scene3d.roomFloorSpace;
      final spawn = bundle.layout.spots['spawn']!;
      const step = 5;
      const nx = 650 ~/ step;
      const ny = 560 ~/ step;
      final open = List.generate(
        nx + 1,
        (i) => List.generate(ny + 1, (j) {
          final l = space.toLayout(_gx(i, step), _gy(j, step));
          return bundle.runtime.isWalkable(l.x, l.y);
        }),
      );
      // A 5 x 5 block of grid points spans 20 cm in each direction.
      const k = 5;
      bool blockOpen(int i0, int j0) {
        if (i0 < 0 || j0 < 0 || i0 + k - 1 > nx || j0 + k - 1 > ny) {
          return false;
        }
        for (var i = i0; i < i0 + k; i++) {
          for (var j = j0; j < j0 + k; j++) {
            if (!open[i][j]) return false;
          }
        }
        return true;
      }

      var walkable = 0;
      for (var i = 0; i <= nx; i++) {
        for (var j = 0; j <= ny; j++) {
          if (!open[i][j]) continue;
          walkable++;
          final w = (x: _gx(i, step), y: _gy(j, step));
          expect(_pocketAt(w), isNull, reason: 'walkable $w in a pocket');
          var roomy = false;
          for (var di = 0; di < k && !roomy; di++) {
            for (var dj = 0; dj < k && !roomy; dj++) {
              roomy = blockOpen(i - di, j - dj);
            }
          }
          expect(roomy, isTrue, reason: 'walkable $w is in a slit < 20 cm');
          if (i % 2 == 0 && j % 2 == 0) {
            final l = space.toLayout(w.x, w.y);
            final path = bundle.runtime.findPath(spawn, l);
            expect(
              path.isNotEmpty && _dist(path.last, l) < 1e-6,
              isTrue,
              reason: 'walkable $w unreachable from spawn',
            );
          }
        }
      }
      expect(walkable, greaterThan(9000));
    });

    test('free taps anywhere on the floor never place or route the player '
        'into a pocket', () {
      final bundle = colmado();
      final space = bundle.scene3d.roomFloorSpace;
      final spec = colmadoInterior3dSpec(layout: bundle.layout);
      final egg = spec.props.singleWhere((p) => p.id == 'ta_colmado_egg');
      final starts = <TownPoint>[
        bundle.layout.spots['spawn']!,
        space.toLayout(egg.standWorld!.x, egg.standWorld!.y),
        colmadoInteriorSafeSpots['produce']!,
        colmadoInteriorSafeSpots['cooler']!,
      ];
      var taps = 0;
      for (var i = 0; i <= 650 ~/ 10; i++) {
        for (var j = 0; j <= 560 ~/ 10; j++) {
          final tap = space.toLayout(_gx(i, 10), _gy(j, 10));
          // What `RoomActorsController.movePlayerTo` does with a free tap.
          final dest = bundle.runtime.clampToWalkable(tap.x, tap.y);
          final w = space.toWorld(dest.x, dest.y);
          expect(
            _pocketAt(w, tol: -1e-6),
            isNull,
            reason: 'tap ${(_gx(i, 10), _gy(j, 10))} lands at $w',
          );
          // Routes along the back of the room, where the slits were.
          if (_gy(j, 10) <= -1.30 || _gx(i, 10) <= -2.10 || _gx(i, 10) >= 2.1) {
            for (final start in starts) {
              expectRouteClear(bundle, start, dest, 'tap $tap from $start');
            }
          }
          taps++;
        }
      }
      expect(taps, greaterThan(3500));
    });

    test('screen taps across the whole 390x844 and 1280x800 viewports, '
        'including the QA taps below the eggs, never reach a pocket', () {
      final bundle = colmado();
      final space = bundle.scene3d.roomFloorSpace;
      final frame = StoryFrame(bundle.pictureW, bundle.pictureH, 1);
      final bake = bundle.scene3d.bakeFor(
        TownTimeBlock.morning,
        TownRoomCorner.se,
      );
      final eggTarget = bake.hitTargets.singleWhere(
        (t) => t.touchAreaId == 'ta_colmado_egg',
      );
      final eggStand = eggTarget.standPoint!;
      final eggPic = bake.projectWorld(
        eggTarget.worldCenter.x,
        eggTarget.worldCenter.y,
        eggTarget.worldCenter.z,
      );
      final spawn = bundle.layout.spots['spawn']!;
      // One route check per 5 cm cell of destinations.
      final checkedDest = <(int, int)>{};
      var taps = 0;
      for (final (viewW, viewH, stride, qaTap) in const [
        (390, 844, 3, (290, 423)),
        (1280, 800, 6, (854, 400)),
      ]) {
        final cams = <List<int>>[
          bundle.cameraAt(
            eggStand.x,
            eggStand.y,
            frame: frame,
            overview: true,
            viewW: viewW,
            viewH: viewH,
          ),
          bundle.cameraAt(
            eggStand.x,
            eggStand.y,
            frame: frame,
            viewW: viewW,
            viewH: viewH,
          ),
          bundle.cameraAt(
            eggStand.x,
            eggStand.y,
            frame: frame,
            focusPicX: eggPic.x,
            focusPicY: eggPic.y,
            viewW: viewW,
            viewH: viewH,
          ),
          bundle.cameraAt(
            spawn.x,
            spawn.y,
            frame: frame,
            viewW: viewW,
            viewH: viewH,
          ),
        ];
        for (final cam in cams) {
          TownPoint destFor(int sx, int sy) {
            // What `RoomStageView` and `RoomTapRouter` do with a tap.
            final pic = (
              x: cam[0] + (sx + 0.5) * cam[2] / viewW,
              y: cam[1] + (sy + 0.5) * cam[3] / viewH,
            );
            final floor = bundle.unprojectFloor(pic.x, pic.y);
            return bundle.runtime.clampToWalkable(floor.x, floor.y);
          }

          for (var sy = 0; sy < viewH; sy += stride) {
            for (var sx = 0; sx < viewW; sx += stride) {
              final dest = destFor(sx, sy);
              final w = space.toWorld(dest.x, dest.y);
              expect(
                _pocketAt(w, tol: -1e-6),
                isNull,
                reason: '${viewW}x$viewH cam $cam tap ($sx, $sy) lands at $w',
              );
              taps++;
              // Route checks for the back half of the room, eggs to cooler.
              if (w.y <= -0.30 &&
                  checkedDest.add(((w.x * 20).round(), (w.y * 20).round()))) {
                expectRouteClear(
                  bundle,
                  eggStand,
                  dest,
                  '${viewW}x$viewH tap ($sx, $sy)',
                );
              }
            }
          }
          final qa = destFor(qaTap.$1, qaTap.$2);
          expectRouteClear(bundle, eggStand, qa, 'QA tap $qaTap');
          expectRouteClear(bundle, spawn, qa, 'QA tap $qaTap from spawn');
        }
      }
      expect(taps, greaterThan(100000));
    });

    test('every prop stand spot, safe spot, and the doorway stay walkable '
        'and reachable from spawn, outside every pocket', () {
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
        expect(runtime.isWalkable(p.x, p.y), isTrue, reason: '$name blocked');
        expect(
          _pocketAt(space.toWorld(p.x, p.y)),
          isNull,
          reason: '$name is in a pocket',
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

    test(
      'at every walkable floor point (20 cm grid) the kid shows in the SE '
      'view: most of the head and a quarter of the body are unoccluded '
      'pixels',
      timeout: const Timeout(Duration(minutes: 2)),
      () async {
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
        final cam = [0, 0, bundle.pictureW, bundle.pictureH];
        const headBand = 0.35;
        bool overlapsPlayer(Town3dDrawOp op, Town3dDrawOp player) =>
            op.minSx < player.maxSx + 2 &&
            op.maxSx > player.minSx - 2 &&
            op.minSy < player.maxSy + 2 &&
            op.maxSy > player.minSy - 2;
        var checked = 0;
        var rasterized = 0;
        for (final pt in walkableGrid(bundle, 20)) {
          bundle.renderFrame(
            frame: frame,
            cam: cam,
            snapshot: snap,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: flags,
            activeHomeItemToggles: const {},
            playerX: pt.layout.x,
            playerY: pt.layout.y,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: creators,
            angledSpritePack: creators,
            playerWorldYaw: TownRoomCorner.se.yaw + math.pi * 0.5,
            isA1KidMode: true,
            corner: TownRoomCorner.se,
          );
          final f = bundle.last3dFrame!;
          final playerIdx = f.sortedInteriorOps.indexWhere(
            (op) => op is Town3dSpriteOp && op.slotKey == 'actor:player',
          );
          expect(playerIdx, greaterThanOrEqualTo(0));
          final playerOp = f.sortedInteriorOps[playerIdx] as Town3dSpriteOp;
          // Fast path: if nothing draws after the kid within their screen rect,
          // 100% of the kid's sprite is unoccluded without rasterizing.
          final hasForegroundOverlap =
              f.sortedInteriorOps
                  .skip(playerIdx + 1)
                  .any((op) => overlapsPlayer(op, playerOp)) ||
              f.dynamicPostOps.any((op) => overlapsPlayer(op, playerOp));
          if (!hasForegroundOverlap) {
            checked++;
            continue;
          }
          rasterized++;
          final x0 = playerOp.minSx.floor();
          final y0 = playerOp.minSy.floor();
          final w = playerOp.maxSx.ceil() - x0;
          final h = playerOp.maxSy.ceil() - y0;
          // The same frame with and without the kid, shadows left out, cropped
          // to the kid's sprite: the differing pixels are the kid's visible
          // ones.
          Town3dFrameState crop({required bool withKid}) => Town3dFrameState(
            bake: f.bake,
            scene3d: f.scene3d,
            cam: [x0, y0, w, h],
            dynamicPreOps: [
              for (final op in f.dynamicPreOps)
                if (op.layer != Town3dDrawLayer.shadow) op,
            ],
            actorOps: withKid ? f.actorOps : const [],
            dynamicPostOps: f.dynamicPostOps,
            sortedInteriorOps: [
              for (final op in f.sortedInteriorOps)
                if (withKid || !identical(op, playerOp)) op,
            ],
            dimLonely: f.dimLonely,
            feedback: f.feedback,
          );
          final a = await rasterize3dFrameForTest(
            crop(withKid: true),
            width: w,
            height: h,
          );
          final b = await rasterize3dFrameForTest(
            crop(withKid: false),
            width: w,
            height: h,
          );
          var shown = 0;
          var headShown = 0;
          for (var i = 0; i < a.length; i++) {
            if (a[i] != b[i]) {
              shown++;
              if (i ~/ w < h * headBand) headShown++;
            }
          }
          final sprite = playerOp.sprite;
          var opaque = 0;
          var headOpaque = 0;
          for (var i = 0; i < sprite.px.length; i++) {
            if ((sprite.px[i] >>> 24) == 0) continue;
            opaque++;
            if (i ~/ sprite.w < sprite.h * headBand) headOpaque++;
          }
          final scale = (w * h) / (sprite.w * sprite.h);
          final body = shown / (opaque * scale);
          final head = headShown / (headOpaque * scale);
          expect(
            body,
            greaterThan(0.25),
            reason:
                'only ${(body * 100).toStringAsFixed(1)}% of the kid shows at '
                'world ${pt.world}',
          );
          expect(
            head,
            greaterThan(0.60),
            reason:
                'only ${(head * 100).toStringAsFixed(1)}% of the kid\'s head '
                'shows at world ${pt.world}',
          );
          checked++;
        }
        expect(checked, greaterThan(550));
        expect(rasterized, greaterThan(20));
      },
    );
  });
}
