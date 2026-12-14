import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

const _block = TownTimeBlock.morning;
final _silhouette = Sprite(100, 140, Uint32List(100 * 140));

Town3dSpriteOp _standing(Town3dCornerBake bake, double x, double y) {
  final foot = bake.projection.toCameraSpace(x, y, 0);
  final p = bake.projectWorld(x, y, 0);
  return Town3dSpriteOp(
    layer: Town3dDrawLayer.interior,
    minCx: foot.cx,
    maxCx: foot.cx,
    minCy: foot.cy,
    maxCy: foot.cy,
    minZ: 0,
    maxZ: 1.35,
    minSx: p.x - 50,
    maxSx: p.x + 50,
    minSy: p.y - 140,
    maxSy: p.y,
    sortDepth: p.d,
    order: 0,
    cacheKey: 'test-actor',
    sprite: _silhouette,
    sx: p.x,
    sy: p.y,
    anchorX: 50,
    anchorY: 140,
    dstW: 100,
    dstH: 140,
    sortAtFoot: true,
  );
}

bool _at(double value, double expected) => (value - expected).abs() < .001;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TownShotContent content;
  setUpAll(() => content = TownShotContent.load('es'));

  Town3dRoomScene scene(String id) =>
      createTown3dRoomScene(id, layout: content.rooms[id]!);

  bool overlaps(Town3dDrawOp a, Town3dDrawOp b) =>
      a.minSx < b.maxSx &&
      a.maxSx > b.minSx &&
      a.minSy < b.maxSy &&
      a.maxSy > b.minSy;

  test('porch door states preserve the planter and put the actor on the correct side', () {
    final front = scene('family_house_front');
    for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
      final bake = front.bakeFor(_block, corner);
      final statics = bake.canvasScene.interior;
      final planter = statics.whereType<Town3dBoxOp>().singleWhere(
        (op) => _at(op.maxZ, .36) && _at(op.minZ, 0),
      );
      for (final state in ['closed', 'open']) {
        final dynamic = front.resolveDynamicPreOps(
          bake,
          const {},
          0,
          propStates: {'porch_door': state},
        );
        final door = dynamic.whereType<Town3dTexturedQuadOp>().singleWhere(
          (op) => _at(op.minZ, 0) && _at(op.maxZ, 2.13),
        );
        final soil = dynamic.whereType<Town3dBoxOp>().singleWhere(
          (op) => _at(op.minZ, .36) && _at(op.maxZ, .42),
        );
        final windowBox = statics.whereType<Town3dBoxOp>().singleWhere(
          (op) => _at(op.minZ, 0) && _at(op.maxZ, .34),
        );
        final leaves = dynamic
            .where((op) => _at(op.minZ, .40) && _at(op.maxZ, .64))
            .toList();
        expect(leaves, hasLength(4));
        for (final (y, inFront) in [(-2.50, true), (-2.84, false)]) {
          final actor = _standing(bake, 0.19, y);
          expect(overlaps(actor, door), isTrue);
          final sorted = mergeDynamicOpsIntoSorted(statics, [
            ...dynamic,
            actor,
          ]);
          expect(sorted.where(statics.contains), orderedEquals(statics));
          expect(
            sorted.indexOf(planter),
            lessThan(sorted.indexOf(soil)),
            reason: '$corner $state',
          );
          for (final leaf in leaves) {
            expect(
              sorted.indexOf(leaf),
              greaterThan(sorted.indexOf(windowBox)),
            );
          }
          expect(
            sorted.indexOf(door) < sorted.indexOf(actor),
            inFront,
            reason: '$corner $state',
          );
        }
      }
    }
  });

  test('the tiled kitchen wall precedes the cooktop and actors can pass on either side', () {
    final kitchen = scene('family_house_kitchen');
    for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
      final bake = kitchen.bakeFor(_block, corner);
      final statics = bake.canvasScene.interior;
      final cooktop = statics.whereType<Town3dBoxOp>().firstWhere(
        (op) => _at(op.minZ, .9) && _at(op.maxZ, .94),
      );
      final tiles = statics.where(
        (op) => op.layer == Town3dDrawLayer.backWall && overlaps(op, cooktop),
      );
      expect(tiles, isNotEmpty);
      final dynamic = kitchen.resolveDynamicPreOps(bake, const {
        'need_messy_home',
      }, 0);
      for (final (y, inFront) in [(-1.74, true), (-2.61, false)]) {
        final actor = _standing(bake, -.49, y);
        expect(overlaps(actor, cooktop), isTrue);
        final sorted = mergeDynamicOpsIntoSorted(statics, [...dynamic, actor]);
        for (final tile in tiles) {
          expect(sorted.indexOf(tile), lessThan(sorted.indexOf(cooktop)));
        }
        expect(
          sorted.indexOf(cooktop) < sorted.indexOf(actor),
          inFront,
          reason: '$corner $y',
        );
      }
    }
  });

  test('the patio tabletop still occludes the actor behind it', () {
    final patio = scene('family_house_patio');
    final bake = patio.bakeFor(_block, TownRoomCorner.se);
    final statics = bake.canvasScene.interior;
    final table = statics.whereType<Town3dDrumOp>().singleWhere(
      (op) => _at(op.minZ, .73) && _at(op.maxZ, .78),
    );
    for (final (y, inFront) in [(.54, true), (-.62, false)]) {
      final actor = _standing(bake, 1.06, y);
      expect(overlaps(actor, table), isTrue);
      final sorted = mergeDynamicOpsIntoSorted(statics, [actor]);
      expect(sorted.indexOf(table) < sorted.indexOf(actor), inFront);
    }
  });

  test('the colmado backing cannot cover the three grocery shelves', () {
    final shop = scene('colmado_interior');
    for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
      final ops = shop.bakeFor(_block, corner).canvasScene.interior;
      final boxes = ops.whereType<Town3dBoxOp>();
      final backing = boxes.singleWhere(
        (op) => _at(op.minZ, .14) && _at(op.maxZ, 2.38),
      );
      for (final height in [.76, 1.40, 2.02]) {
        final shelf = boxes.singleWhere(
          (op) => _at(op.maxZ, height) && op.maxSx - op.minSx > 300,
        );
        expect(overlaps(backing, shelf), isTrue);
        expect(
          ops.indexOf(shelf),
          greaterThan(ops.indexOf(backing)),
          reason: '$corner shelf at $height',
        );
      }
    }
  });

  test('a transient occlusion cycle cannot change the baked order', () {
    final bake = scene('family_house_front').bakeFor(_block, TownRoomCorner.se);
    final engine = Town3dCanvasEngine(bake.projection);
    final b = Town3dCanvasBuilder(engine);
    b.fastBlock(-.5, .25, .02, .5, .40, .22, const [92, 64, 48]);
    b.fastBlock(-.5, -.40, .02, .5, -.25, .22, const [92, 64, 48]);
    // Opposite relations against the supplied baked chain create a cycle.
    final staticOrder = engine.ops;
    final actor = _standing(bake, 0, 0);
    final merged = mergeDynamicOpsIntoSorted(staticOrder, [actor]);
    expect(merged, hasLength(3));
    expect(merged.where(staticOrder.contains), orderedEquals(staticOrder));
    expect(
      mergeDynamicOpsIntoSorted(staticOrder, [actor]),
      orderedEquals(merged),
    );
  });

  test(
    'the upright guest extends below the projected sill in both porch views',
    () {
      final front = scene('family_house_front');
      final guest = Sprite(54, 90, Uint32List(54 * 90));
      for (final corner in [TownRoomCorner.se, TownRoomCorner.sw]) {
        final bake = front.bakeFor(_block, corner);
        final engine = Town3dCanvasEngine(bake.projection);
        Town3dSpecRoomScene.blitWindowGuestInOpening(
          engine,
          guest,
          front.windowOpening!,
        );
        final op = engine.ops.single as Town3dSpriteOp;
        final [Offset a, Offset b, ...] = op.clipQuad!;
        expect(op.sy, greaterThan(a.dy > b.dy ? a.dy : b.dy));
        expect(op.srcRect!.height, lessThan(guest.h));
      }
    },
  );
}
