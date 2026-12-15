import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/character_face_styling.dart';
import 'package:feature_town/src/character_preview_stage.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_hand_badge.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:feature_town/src/town_sprite_image.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

FakeTownPack _packWithMirror() {
  final base = FakeTownPack();
  final rooms = Map<String, TownRoomLayout>.of(base.rooms);
  final home = rooms['home_room'];
  if (home != null) {
    rooms['home_room'] = TownRoomLayout(
      id: home.id,
      buildingId: home.buildingId,
      level: home.level,
      sizeW: home.sizeW,
      sizeH: home.sizeH,
      spots: home.spots,
      touchAreas: [
        ...home.touchAreas,
        const TownTouchArea(
          id: 'ta_home_mirror',
          itemId: 'item_mirror',
          x: 60,
          y: 170,
          w: 30,
          h: 40,
        ),
      ],
      signAnchors: home.signAnchors,
      walkablePolygon: home.walkablePolygon,
      dynamicOverlays: home.dynamicOverlays,
      doorways: home.doorways,
    );
  }
  final items = Map<String, TownItem>.of(base.items)
    ..['item_mirror'] = TownItem(
      id: 'item_mirror',
      lemma: 'espejo',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      tags: const {'mirror'},
    );
  return FakeTownPack(rooms: rooms, items: items);
}

Future<void> _tapMirrorProp(WidgetTester tester) async {
  final finder = find.byKey(TownRoomKeys.stageViewKey);
  await tester.ensureVisible(finder);
  await tester.pump();
  final state = tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  final bundle = state.currentVisualBundle!;
  final block = state.snapshot?.timeBlock ?? TownTimeBlock.morning;
  final rect = bundle.projectedRectForItemOrTouchArea(
    'ta_home_mirror',
    corner: state.activeRoomCorner,
    block: block,
  )!;
  final picX = rect.x + rect.w / 2;
  final picY = rect.y + rect.h / 2;
  final cam = state.currentCamera;
  final topLeft = tester.getTopLeft(finder);
  final size = tester.getSize(finder);
  final dx = (picX - cam[0]) * size.width / cam[2];
  final dy = (picY - cam[1]) * size.height / cam[3];
  await tester.tapAt(topLeft + Offset(dx, dy));
  await tester.pump();
}

Services _makeTownServices({
  required FakeTownEngine engine,
  FakeKeyValueStore? townStore,
  FakeNavigator? nav,
  bool reduceMotion = false,
}) {
  final store = townStore ?? FakeKeyValueStore();
  final otherStores = <String, FakeKeyValueStore>{};
  return fakeServices(
    nav: nav,
    reduceMotion: reduceMotion,
    storage: (space) => space == TownSaveStore.storageSpace
        ? store
        : otherStores.putIfAbsent(space, FakeKeyValueStore.new),
    townEngine: engine,
    townPack: _packWithMirror(),
  );
}

FakeTownEngine _makeUpdatingEngine({CefrLevel learnerLevel = CefrLevel.a1}) {
  final def = FakeTownEngine.defaultSnapshot();
  return FakeTownEngine(
    initialState: TownSnapshot(
      currentBuildingId: def.currentBuildingId,
      currentRoomId: def.currentRoomId,
      timeBlock: def.timeBlock,
      townDay: def.townDay,
      learnerLevel: learnerLevel,
      money: def.money,
      appearance: def.appearance,
      unlockedBuildingIds: def.unlockedBuildingIds,
    ),
    onDispatch: (cmd, eng) {
      if (cmd case UpdateAppearance(:final appearance)) {
        final s = eng.state;
        eng.emitSnapshot(
          TownSnapshot(
            currentBuildingId: s.currentBuildingId,
            currentRoomId: s.currentRoomId,
            timeBlock: s.timeBlock,
            townDay: s.townDay,
            learnerLevel: s.learnerLevel,
            areaNeeds: s.areaNeeds,
            buildingNeeds: s.buildingNeeds,
            slumpTier: s.slumpTier,
            activePrompt: s.activePrompt,
            homeItemStates: s.homeItemStates,
            ownedHomeItems: s.ownedHomeItems,
            activePlans: s.activePlans,
            money: s.money,
            appearance: appearance,
            unlockedBuildingIds: s.unlockedBuildingIds,
            quietMode: s.quietMode,
          ),
        );
        return TownAppearanceUpdatedEvent(appearance: appearance);
      }
      return const TownNoOpEvent(reason: 'fake');
    },
  );
}

Set<int> _diffIndices(Uint32List a, Uint32List b) {
  final diffs = <int>{};
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) diffs.add(i);
  }
  return diffs;
}

bool _buffersEqual(Uint32List a, Uint32List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int _nonTransparentCount(Uint32List pixels) {
  var count = 0;
  for (final px in pixels) {
    if ((px >>> 24) != 0) count++;
  }
  return count;
}

Widget _wrapApp(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  Size surfaceSize = const Size(390, 844),
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: surfaceSize),
    child: Directionality(
      textDirection: textDirection,
      child: Scaffold(body: child),
    ),
  ),
);

Future<void> _tapPicker(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack pack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    pack = await CreatorSpritePack.load();
  });

  group('CreatorCatalog', () {
    test(
      'normalizes legacy/unknown IDs and preserves sex & primaryColorId',
      () {
        final legacy = CreatorCatalog.normalizeAppearance(
          FakeTownPack.defaultPlayerAppearance,
        );
        expect(legacy, CreatorCatalog.defaultAppearance);

        final valid = CreatorCatalog.normalizeAppearance(
          CharacterAppearance(
            sex: CharacterSex.female,
            bodyId: 'body_hoodie',
            skinToneId: 'skin_deep',
            hairId: 'hair_braids',
            hairColorId: 'hair_blonde',
            primaryColorId: 'shirt_coral',
            accentColorId: 'accent_plum',
            gearIds: const [
              'acc_backpack',
              'unknown_gear',
              'acc_glasses_round',
            ],
          ),
        );
        expect(valid.sex, CharacterSex.female);
        expect(valid.bodyId, 'body_hoodie');
        expect(valid.skinToneId, 'skin_deep');
        expect(valid.hairId, 'hair_braids');
        expect(valid.hairColorId, 'hair_blonde');
        expect(valid.primaryColorId, 'shirt_coral');
        expect(valid.accentColorId, 'accent_plum');
        expect(valid.gearIds, const ['acc_glasses_round', 'acc_backpack']);

        // hair_ponytail is NPC-only: the player's look falls back cleanly.
        final legacyPonytail = CreatorCatalog.normalizePlayerAppearance(
          CreatorCatalog.defaultAppearance.copyWith(hairId: 'hair_ponytail'),
        );
        expect(legacyPonytail.hairId, 'hair_short_messy');
      },
    );

    test('enforces stage-appropriate bodies for A1 kid vs A2+ adult', () {
      expect(CreatorCatalog.isKidLevel(CefrLevel.a1), isTrue);
      expect(CreatorCatalog.isKidLevel(CefrLevel.a2), isFalse);
      expect(CreatorCatalog.isKidLevel(CefrLevel.b1), isFalse);
      expect(CreatorCatalog.isKidLevel(CefrLevel.b2), isFalse);

      expect(
        CreatorCatalog.defaultAppearanceForLevel(CefrLevel.a1).bodyId,
        'body_child',
      );
      expect(
        CreatorCatalog.defaultAppearanceForLevel(CefrLevel.a2).bodyId,
        'body_casual_tee',
      );

      // A1 accepts all 5 kid bodies, rejects adult body back to body_child.
      for (final opt in CreatorCatalog.kidBodies) {
        final norm = CreatorCatalog.normalizeAppearance(
          CreatorCatalog.defaultKidAppearance.copyWith(bodyId: opt.id),
          learnerLevel: CefrLevel.a1,
        );
        expect(norm.bodyId, opt.id);
      }
      expect(
        CreatorCatalog.normalizeAppearance(
          CreatorCatalog.defaultAdultAppearance,
          learnerLevel: CefrLevel.a1,
        ).bodyId,
        'body_child',
      );

      // A2+ accepts all 5 adult bodies, rejects kid body back to body_casual_tee.
      for (final opt in CreatorCatalog.adultBodies) {
        final norm = CreatorCatalog.normalizeAppearance(
          CreatorCatalog.defaultAdultAppearance.copyWith(bodyId: opt.id),
          learnerLevel: CefrLevel.a2,
        );
        expect(norm.bodyId, opt.id);
      }
      expect(
        CreatorCatalog.normalizeAppearance(
          CreatorCatalog.defaultKidAppearance,
          learnerLevel: CefrLevel.a2,
        ).bodyId,
        'body_casual_tee',
      );

      // learnerLevel: null accepts all 10 player bodies.
      for (final opt in CreatorCatalog.allBodies) {
        final norm = CreatorCatalog.normalizeAppearance(
          CreatorCatalog.defaultAppearance.copyWith(bodyId: opt.id),
        );
        expect(norm.bodyId, opt.id);
      }
    });
  });

  group('CreatorSpritePack', () {
    test(
      'loads all 14 bodies, 10 hairs, and 11 gear items with smooth pixels',
      () {
        expect(pack.isSmooth, isTrue);
        expect(pack.cellWidth, 144);
        expect(pack.cellHeight, 192);

        expect(pack.bodies.length, 14);
        expect(CreatorCatalog.bodies.length, 10);
        expect(pack.bodies.keys, containsAll(CreatorCatalog.npcBodyIds));
        for (final option in CreatorCatalog.bodies) {
          final body = pack.bodies[option.id];
          expect(body, isNotNull, reason: 'Missing body ${option.id}');
          expect(body!.idleFps, 2);
          expect(body.walkFps, 13);
          expect(body.idleFrameDurationMs, closeTo(500.0, 1.0));
          expect(body.walkFrameDurationMs, closeTo(75.0, 1.0));
          for (final dir in CreatorDirection.values) {
            final idle = body.framesFor(CreatorPose.idle, dir);
            final walk = body.framesFor(CreatorPose.walk, dir);
            expect(idle.length, 4, reason: '${option.id} idle $dir');
            expect(walk.length, 8, reason: '${option.id} walk $dir');
            for (final cell in [...idle, ...walk]) {
              expect(cell.isSmooth, isTrue);
              expect(cell.smoothColorPixels.length, 144 * 192);
              expect(cell.smoothMaskRgba.length, 144 * 192 * 4);
              expect(cell.smoothColorPixels.any((v) => v != 0), isTrue);
            }
          }
        }

        expect(pack.hairs.length, 10);
        expect(CreatorCatalog.hairStyles.length, 9);
        expect(pack.hairs.containsKey('hair_ponytail'), isTrue);
        expect(
          CreatorCatalog.hairStyles.any((h) => h.id == 'hair_ponytail'),
          isFalse,
        );
        for (final option in CreatorCatalog.hairStyles) {
          final hair = pack.hairs[option.id];
          expect(hair, isNotNull, reason: 'Missing hair ${option.id}');
          for (final dir in CreatorDirection.values) {
            final d = hair!.forDirection(dir);
            expect(d, isNotNull, reason: '${option.id} $dir');
            expect(d!.isSmooth, isTrue);
            final backPx = d.smoothBackColorPixels;
            final frontPx = d.smoothFrontColorPixels;
            expect(backPx.length, 144 * 192);
            expect(frontPx.length, 144 * 192);
            final hasPixels =
                backPx.any((v) => v != 0) || frontPx.any((v) => v != 0);
            expect(hasPixels, isTrue, reason: '${option.id} $dir empty');
          }
        }

        expect(pack.gears.length, 11);
        for (final id in CreatorCatalog.npcFaceGearIds) {
          expect(pack.gears[id]!.mount, CreatorGearMount.face, reason: id);
        }
        for (final option in CreatorCatalog.gear) {
          final gear = pack.gears[option.id];
          expect(gear, isNotNull, reason: 'Missing gear ${option.id}');
          for (final dir in CreatorDirection.values) {
            final cell = gear!.forDirection(dir);
            expect(cell, isNotNull, reason: '${option.id} $dir');
            expect(cell!.isSmooth, isTrue);
            expect(cell.smoothColorPixels.length, 144 * 192);
            expect(cell.smoothColorPixels.any((v) => v != 0), isTrue);
          }
        }
        expect(pack.gears['acc_glasses_round']!.mount, CreatorGearMount.head);
        expect(pack.gears['acc_cap']!.mount, CreatorGearMount.head);
        expect(pack.gears['acc_backpack']!.mount, CreatorGearMount.backpack);
      },
    );

    test(
      're-packed body_casual_skirt has >100 primary top pixels (band 3)',
      () {
        final skirtCell = pack.bodies['body_casual_skirt']!
            .framesFor(CreatorPose.idle, CreatorDirection.front)
            .first;
        final colorPx = skirtCell.smoothColorPixels;
        final mask = skirtCell.smoothMaskRgba;
        var primaryCount = 0;
        for (var i = 0; i < colorPx.length; i++) {
          if ((colorPx[i] >>> 24) > 0 && mask[i * 4] == 3) {
            primaryCount++;
          }
        }
        expect(primaryCount, greaterThan(100));
      },
    );

    test(
      'throws FormatException when bodies or body pose frames are empty',
      () {
        final emptyBodiesManifest = jsonEncode({
          'cellWidth': 48,
          'cellHeight': 64,
          'bodies': <String, dynamic>{},
          'hairs': <String, dynamic>{},
          'gears': <String, dynamic>{},
        });
        expect(
          () => CreatorSpritePack.decode(emptyBodiesManifest, Uint8List(0)),
          throwsFormatException,
        );

        final emptyFramesManifest = jsonEncode({
          'cellWidth': 48,
          'cellHeight': 64,
          'bodies': {
            'body_1': {
              'palette': [0],
              'poses': {
                'idle': {
                  'fps': 4,
                  'front': <dynamic>[],
                  'right': <dynamic>[],
                  'back': <dynamic>[],
                  'left': <dynamic>[],
                },
                'walk': {
                  'fps': 10,
                  'front': <dynamic>[],
                  'right': <dynamic>[],
                  'back': <dynamic>[],
                  'left': <dynamic>[],
                },
              },
            },
          },
          'hairs': <String, dynamic>{},
          'gears': <String, dynamic>{},
        });
        expect(
          () => CreatorSpritePack.decode(emptyFramesManifest, Uint8List(0)),
          throwsFormatException,
        );
      },
    );

    test('decode accepts synthetic manifests with an optional run pose', () {
      final cell = {
        'offset': 0,
        'length': 2,
        'headX': 1,
        'headY': 1,
        'headRadiusPx': 1,
      };
      final dirs = {
        'front': [cell],
        'right': [cell],
        'back': [cell],
        'left': [cell],
      };
      final synthetic = jsonEncode({
        'cellWidth': 1,
        'cellHeight': 1,
        'bodies': {
          'body_test': {
            'palette': [0, 0xFFFFFFFF],
            'poses': {
              'idle': {'fps': 2, ...dirs},
              'walk': {'fps': 10, ...dirs},
              'run': {'fps': 14, ...dirs},
            },
          },
        },
        'hairs': <String, dynamic>{},
        'gears': <String, dynamic>{},
      });
      final decoded = CreatorSpritePack.decode(
        synthetic,
        Uint8List.fromList([1, 1]),
      );
      expect(decoded.bodies.containsKey('body_test'), isTrue);
    });
  });

  group('CharacterCompositor', () {
    test('validates output buffer length and bounds', () {
      final base = CreatorCatalog.defaultAppearance;
      final pxCount = pack.cellWidth * pack.cellHeight;
      expect(
        () => CharacterCompositor.compose(
          pack: pack,
          rawAppearance: base,
          direction: CreatorDirection.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
          out: Uint32List(pxCount - 1),
        ),
        throwsRangeError,
      );

      const sentinel = 0xDEADBEEF;
      final oversized = Uint32List(pxCount + 32);
      oversized.fillRange(pxCount, oversized.length, sentinel);
      final result = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base,
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
        out: oversized,
      );
      expect(identical(result, oversized), isTrue);
      expect(
        _nonTransparentCount(result.sublist(0, pxCount)),
        greaterThan(100),
      );
      for (var i = pxCount; i < oversized.length; i++) {
        expect(oversized[i], sentinel);
      }
    });
    test('swaps skin, hair, and outfit accent palettes cleanly', () {
      final base = CreatorCatalog.defaultAppearance;
      final baseBuf = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base,
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_nonTransparentCount(baseBuf), greaterThan(100));

      final skinChanged = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(skinToneId: 'skin_deep'),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(baseBuf, skinChanged), isFalse);

      final hairChanged = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(hairColorId: 'hair_blonde'),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(baseBuf, hairChanged), isFalse);

      final primaryChanged = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(primaryColorId: 'shirt_coral'),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(baseBuf, primaryChanged), isFalse);

      final accentChanged = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(accentColorId: 'accent_plum'),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(baseBuf, accentChanged), isFalse);
    });

    test('primaryColorId and accentColorId swap disjoint pixel sets on kid and adult bodies', () {
      for (final bodyId in [
        'body_child',
        'body_kid_overalls',
        'body_casual_tee',
        'body_casual_skirt',
      ]) {
        final base = CreatorCatalog.defaultAppearance.copyWith(
          bodyId: bodyId,
          primaryColorId: 'shirt_teal',
          accentColorId: 'accent_navy',
        );
        final baseBuf = CharacterCompositor.compose(
          pack: pack,
          rawAppearance: base,
          direction: CreatorDirection.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final topSwapped = CharacterCompositor.compose(
          pack: pack,
          rawAppearance: base.copyWith(primaryColorId: 'shirt_coral'),
          direction: CreatorDirection.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final bottomSwapped = CharacterCompositor.compose(
          pack: pack,
          rawAppearance: base.copyWith(accentColorId: 'accent_plum'),
          direction: CreatorDirection.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final pDiffs = _diffIndices(baseBuf, topSwapped);
        final aDiffs = _diffIndices(baseBuf, bottomSwapped);
        expect(pDiffs, isNotEmpty, reason: '$bodyId primary pixels empty');
        expect(aDiffs, isNotEmpty, reason: '$bodyId accent pixels empty');
        expect(
          pDiffs.intersection(aDiffs),
          isEmpty,
          reason: '$bodyId primary and accent pixels overlap',
        );
      }
    });

    test('cap clips overlapping crown hair across tall/wide styles while preserving lower hanging hair', () {
      const crownStyles = [
        'hair_bun',
        'hair_curly_afro',
        'hair_short_messy',
        'hair_braids',
      ];
      for (final bodyId in ['body_child', 'body_casual_tee']) {
        final bodyAsset = pack.bodies[bodyId]!;
        for (final dir in CreatorDirection.values) {
          final bodyFrame = bodyAsset.framesFor(CreatorPose.idle, dir).first;
          final face = faceMetricsForCell(
            bodyFrame,
            bodyAsset.palette,
            pack.cellWidth,
            pack.cellHeight,
            direction: CharacterDirection8.fromCardinal(dir),
          );
          final clipY = pack.isAngled
              ? (face.headTopY + 0.50 * (face.eyeY - face.headTopY)).round()
              : CharacterCompositor.capCrownClipY(
                  bodyFrame,
                  cellHeight: pack.cellHeight,
                );
          Uint32List? referenceCrown;

          for (final hairId in crownStyles) {
            final composed = CharacterCompositor.compose(
              pack: pack,
              rawAppearance: CreatorCatalog.defaultAppearance.copyWith(
                bodyId: bodyId,
                hairId: hairId,
                gearIds: const ['acc_cap'],
              ),
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );
            final crownSlice = composed.sublist(0, clipY * pack.cellWidth);
            if (referenceCrown == null) {
              referenceCrown = crownSlice;
            } else {
              expect(
                _buffersEqual(referenceCrown, crownSlice),
                isTrue,
                reason:
                    'Crown hair poked past cap for $bodyId / $hairId / $dir',
              );
            }
          }

          // Lower hanging locks (hair_braids) still render below clipY.
          final shortWithCap = CharacterCompositor.compose(
            pack: pack,
            rawAppearance: CreatorCatalog.defaultAppearance.copyWith(
              bodyId: bodyId,
              hairId: 'hair_short_messy',
              gearIds: const ['acc_cap'],
            ),
            direction: dir,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final braidsWithCap = CharacterCompositor.compose(
            pack: pack,
            rawAppearance: CreatorCatalog.defaultAppearance.copyWith(
              bodyId: bodyId,
              hairId: 'hair_braids',
              gearIds: const ['acc_cap'],
            ),
            direction: dir,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final belowClipDiffs = _diffIndices(
            shortWithCap.sublist(clipY * pack.cellWidth),
            braidsWithCap.sublist(clipY * pack.cellWidth),
          );
          expect(
            belowClipDiffs,
            isNotEmpty,
            reason:
                'Expected lower hanging braids below clipY for $bodyId / $dir',
          );
        }
      }
    });

    test('composites hair, glasses (hidden in back), cap, and backpack', () {
      final base = CreatorCatalog.defaultAppearance;

      final withHairStyle = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(hairId: 'hair_curly_afro'),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      final defaultFront = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base,
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(defaultFront, withHairStyle), isFalse);

      // Glasses affect front, but are hidden in back.
      final frontGlasses = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(gearIds: const ['acc_glasses_round']),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(defaultFront, frontGlasses), isFalse);

      final backDefault = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base,
        direction: CreatorDirection.back,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      final backGlasses = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(gearIds: const ['acc_glasses_round']),
        direction: CreatorDirection.back,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(backDefault, backGlasses), isTrue);

      // Cap affects output.
      final frontCap = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(gearIds: const ['acc_cap']),
        direction: CreatorDirection.front,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(defaultFront, frontCap), isFalse);

      // Backpack renders behind in side views (right/left) and in front in back.
      final rightDefault = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base,
        direction: CreatorDirection.right,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      final rightBackpack = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(gearIds: const ['acc_backpack']),
        direction: CreatorDirection.right,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(rightDefault, rightBackpack), isFalse);

      final backBackpack = CharacterCompositor.compose(
        pack: pack,
        rawAppearance: base.copyWith(gearIds: const ['acc_backpack']),
        direction: CreatorDirection.back,
        pose: CreatorPose.idle,
        frameIndex: 0,
      );
      expect(_buffersEqual(backDefault, backBackpack), isFalse);
    });
  });

  group('CharacterCreatorScreen & TownEntryScreen', () {
    testWidgets('first Town entry opens Character Creator directly', (
      tester,
    ) async {
      final engine = _makeUpdatingEngine();
      final services = _makeTownServices(engine: engine);

      await tester.pumpWidget(
        _wrapApp(TownEntryScreen(services: services, spritePack: pack)),
      );
      await tester.pump();

      expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
      expect(find.text(TownWording.creatorTitle), findsOneWidget);
      expect(find.text(TownWording.startButton), findsOneWidget);
      expect(find.byKey(TownEntryScreen.homeScreenKey), findsNothing);
    });

    testWidgets('picking every category updates live preview pixels', (
      tester,
    ) async {
      final engine = _makeUpdatingEngine();
      final services = _makeTownServices(engine: engine);

      await tester.pumpWidget(
        _wrapApp(CharacterCreatorScreen(services: services, spritePack: pack)),
      );
      await tester.pump();

      Uint32List snapshot() {
        final state = tester.state<CharacterPreviewStageState>(
          find.byKey(CharacterCreatorScreen.previewStageKey),
        );
        return Uint32List.fromList(state.currentPixels);
      }

      var prev = snapshot();

      // Skin tone
      await _tapPicker(
        tester,
        find.byKey(CharacterSwatchBar.optionKey('skin_deep')),
      );
      var next = snapshot();
      expect(_buffersEqual(prev, next), isFalse);
      prev = next;

      // Hair color
      await _tapPicker(
        tester,
        find.byKey(CharacterSwatchBar.optionKey('hair_blonde')),
      );
      next = snapshot();
      expect(_buffersEqual(prev, next), isFalse);
      prev = next;

      // Top color
      await _tapPicker(
        tester,
        find.byKey(CharacterSwatchBar.optionKey('shirt_coral')),
      );
      next = snapshot();
      expect(_buffersEqual(prev, next), isFalse);
      prev = next;

      // Bottom color
      await _tapPicker(
        tester,
        find.byKey(CharacterSwatchBar.optionKey('accent_plum')),
      );
      next = snapshot();
      expect(_buffersEqual(prev, next), isFalse);
      prev = next;

      // Outfit / kid body on default A1 stage
      await _tapPicker(
        tester,
        find.byKey(CharacterPartPicker.optionKey('body_kid_overalls')),
      );
      next = snapshot();
      expect(_buffersEqual(prev, next), isFalse);
      prev = next;

      // Hair style
      await _tapPicker(
        tester,
        find.byKey(CharacterPartPicker.optionKey('hair_braids')),
      );
      next = snapshot();
      expect(_buffersEqual(prev, next), isFalse);
      prev = next;

      // Starter gear toggle on & off
      final glassesFinder = find.byKey(
        CharacterPartPicker.optionKey('acc_glasses_round'),
      );
      await _tapPicker(tester, glassesFinder);
      final withGlasses = snapshot();
      expect(_buffersEqual(prev, withGlasses), isFalse);

      await _tapPicker(tester, glassesFinder);
      final withoutGlasses = snapshot();
      expect(_buffersEqual(withGlasses, withoutGlasses), isFalse);
      expect(_buffersEqual(prev, withoutGlasses), isTrue);

      final capFinder = find.byKey(CharacterPartPicker.optionKey('acc_cap'));
      await _tapPicker(tester, capFinder);
      final withCap = snapshot();
      expect(_buffersEqual(withoutGlasses, withCap), isFalse);

      // Turn to side view so backpack behind torso is visibly rendered.
      await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
      await tester.pump();
      final sideBeforeBackpack = snapshot();

      final backpackFinder = find.byKey(
        CharacterPartPicker.optionKey('acc_backpack'),
      );
      await _tapPicker(tester, backpackFinder);
      final sideWithBackpack = snapshot();
      expect(_buffersEqual(sideBeforeBackpack, sideWithBackpack), isFalse);
    });

    testWidgets(
      'turn buttons rotate all 4 directions and pose toggle animates walk frames',
      (tester) async {
        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine);

        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(services: services, spritePack: pack),
          ),
        );
        await tester.pump();

        Uint32List snapshot() {
          final state = tester.state<CharacterPreviewStageState>(
            find.byKey(CharacterCreatorScreen.previewStageKey),
          );
          return Uint32List.fromList(state.currentPixels);
        }

        final front = snapshot();

        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        final right = snapshot();
        expect(_buffersEqual(front, right), isFalse);

        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        final back = snapshot();
        expect(_buffersEqual(right, back), isFalse);
        expect(_buffersEqual(front, back), isFalse);

        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        final left = snapshot();
        expect(_buffersEqual(back, left), isFalse);
        expect(_buffersEqual(right, left), isFalse);

        // Turn right brings us back to back, then right, then front.
        await tester.tap(find.byKey(CharacterCreatorScreen.turnRightKey));
        await tester.pump();
        expect(_buffersEqual(snapshot(), back), isTrue);

        await tester.tap(find.byKey(CharacterCreatorScreen.turnRightKey));
        await tester.pump();
        expect(_buffersEqual(snapshot(), right), isTrue);

        await tester.tap(find.byKey(CharacterCreatorScreen.turnRightKey));
        await tester.pump();
        expect(_buffersEqual(snapshot(), front), isTrue);

        // Switch to Walk pose and verify frames animate over time.
        await tester.tap(find.text(TownWording.poseWalk));
        await tester.pump();
        final walkFrame0 = snapshot();
        await tester.pump(const Duration(milliseconds: 120));
        final walkFrameLater = snapshot();
        expect(_buffersEqual(walkFrame0, walkFrameLater), isFalse);
      },
    );

    testWidgets(
      'horizontal drag with touch and mouse rotates character across directions',
      (tester) async {
        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine);

        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(services: services, spritePack: pack),
          ),
        );
        await tester.pump();

        Uint32List snapshot() {
          final state = tester.state<CharacterPreviewStageState>(
            find.byKey(CharacterCreatorScreen.previewStageKey),
          );
          return Uint32List.fromList(state.currentPixels);
        }

        // Capture expected direction pixel buffers via turn buttons.
        final front = snapshot();
        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        final right = snapshot();
        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        final back = snapshot();
        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        final left = snapshot();
        await tester.tap(find.byKey(CharacterCreatorScreen.turnLeftKey));
        await tester.pump();
        expect(_buffersEqual(snapshot(), front), isTrue);

        final dragTarget = find.byKey(CharacterPreviewStage.dragRotateKey);
        final center = tester.getCenter(dragTarget);

        // Touch drag right -> rotates front -> right -> back.
        await tester.drag(dragTarget, const Offset(80, 0));
        await tester.pump();
        expect(_buffersEqual(snapshot(), back), isTrue);

        // Touch drag left -> rotates back -> right -> front.
        await tester.drag(dragTarget, const Offset(-80, 0));
        await tester.pump();
        expect(_buffersEqual(snapshot(), front), isTrue);

        // Mouse drag left -> rotates front -> left.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: center);
        await tester.pump();
        await mouse.down(center);
        await mouse.moveBy(const Offset(-48, 0));
        await mouse.up();
        await tester.pump();
        expect(_buffersEqual(snapshot(), left), isTrue);

        // Mouse drag right -> rotates left -> front -> right.
        await mouse.down(center);
        await mouse.moveBy(const Offset(80, 0));
        await mouse.up();
        await tester.pump();
        expect(_buffersEqual(snapshot(), right), isTrue);
        await mouse.removePointer();
      },
    );

    testWidgets(
      'tapping Start dispatches UpdateAppearance, persists TownSave, and enters Home; reload restores state & mirror edit works',
      (tester) async {
        final store = FakeKeyValueStore();
        final firstEngine = _makeUpdatingEngine();
        final firstServices = _makeTownServices(
          engine: firstEngine,
          townStore: store,
        );

        await tester.pumpWidget(
          _wrapApp(TownEntryScreen(services: firstServices, spritePack: pack)),
        );
        await tester.pump();

        // Default A1 entry shows Boy/Girl and kid outfits starting on body_child.
        expect(find.text(TownWording.sexBoy), findsOneWidget);
        expect(find.text(TownWording.sexGirl), findsOneWidget);
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_child')),
          findsOneWidget,
        );
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_kid_overalls')),
          findsOneWidget,
        );
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_casual_tee')),
          findsNothing,
        );

        // Pick custom options across every category (including Sex & Top/Bottom color).
        await _tapPicker(tester, find.text(TownWording.sexGirl));
        await _tapPicker(
          tester,
          find.byKey(CharacterSwatchBar.optionKey('skin_brown')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterSwatchBar.optionKey('hair_auburn')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterSwatchBar.optionKey('shirt_gold')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterSwatchBar.optionKey('accent_olive')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterPartPicker.optionKey('body_kid_overalls')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterPartPicker.optionKey('hair_bun')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterPartPicker.optionKey('acc_cap')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterPartPicker.optionKey('acc_backpack')),
        );

        await tester.tap(find.byKey(CharacterCreatorScreen.confirmButtonKey));
        await tester.pump();

        final expectedAppearance = CharacterAppearance(
          sex: CharacterSex.female,
          bodyId: 'body_kid_overalls',
          skinToneId: 'skin_brown',
          hairId: 'hair_bun',
          hairColorId: 'hair_auburn',
          primaryColorId: 'shirt_gold',
          accentColorId: 'accent_olive',
          gearIds: const ['acc_cap', 'acc_backpack'],
        );

        // Dispatched UpdateAppearance
        expect(
          firstEngine.commands,
          contains(UpdateAppearance(expectedAppearance)),
        );

        // Persisted valid TownSave JSON
        final rawJson = store.read(TownSaveStore.saveKey);
        expect(rawJson, isNotNull);
        final decoded = TownSave.fromJson(
          jsonDecode(rawJson!) as Map<String, dynamic>,
        );
        expect(decoded.appearance, expectedAppearance);
        expect(decoded.worldFlags[TownSaveStore.characterCreatedFlag], isTrue);

        // Transitioned to Home cleanly with no top-bar Mirror & closet clutter;
        // neither player sprite nor room chrome shows closetButtonKey until
        // an actual mirror/closet prop is tapped.
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        expect(find.byKey(TownEntryScreen.closetButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.closetActionButtonKey), findsNothing);
        expect(find.text(TownWording.closetButton), findsNothing);
        final homePixels = Uint32List.fromList(
          tester
              .state<TownRoomScreenState>(find.byType(TownRoomScreen))
              .currentPlayerPixels,
        );
        await _tapMirrorProp(tester);
        expect(find.byKey(TownEntryScreen.closetButtonKey), findsOneWidget);
        expect(find.byKey(TownRoomKeys.closetActionButtonKey), findsOneWidget);
        expect(find.text(TownWording.closetButton), findsOneWidget);

        // Reload with fresh TownEntryScreen + fresh FakeTownEngine on same store.
        final reloadedEngine = _makeUpdatingEngine();
        final reloadedServices = _makeTownServices(
          engine: reloadedEngine,
          townStore: store,
        );
        await tester.pumpWidget(
          _wrapApp(
            TownEntryScreen(
              key: const ValueKey<String>('reloaded_town_entry'),
              services: reloadedServices,
              spritePack: pack,
            ),
          ),
        );
        await tester.pump();

        expect(reloadedEngine.loadedSaves.length, 1);
        expect(
          reloadedEngine.loadedSaves.single.appearance,
          expectedAppearance,
        );
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        expect(
          _buffersEqual(
            tester
                .state<TownRoomScreenState>(find.byType(TownRoomScreen))
                .currentPlayerPixels,
            homePixels,
          ),
          isTrue,
        );

        // Open Mirror & closet in edit mode via in-world mirror prop.
        await _tapMirrorProp(tester);
        await tester.tap(find.byKey(TownRoomKeys.closetActionButtonKey));
        await tester.pump();

        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(find.text(TownWording.saveButton), findsOneWidget);

        // Live preview matches saved appearance in front creator view.
        final editPixels = Uint32List.fromList(
          tester
              .state<CharacterPreviewStageState>(
                find.byKey(CharacterCreatorScreen.previewStageKey),
              )
              .currentPixels,
        );
        expect(_nonTransparentCount(homePixels), greaterThan(100));
        expect(
          _buffersEqual(
            editPixels,
            CharacterCompositor.compose8(
              pack: pack,
              rawAppearance: expectedAppearance,
              direction: CharacterDirection8.front,
              pose: CreatorPose.idle,
              frameIndex: 0,
            ),
          ),
          isTrue,
        );

        // Sex segmented control reflects saved Female/Girl selection.
        final sexSegmented = tester.widget<NocheSegmented<CharacterSex>>(
          find.byKey(CharacterCreatorScreen.sexPickerKey),
        );
        expect(sexSegmented.selected, CharacterSex.female);

        // Pickers reflect every saved category via Semantics toggled=true.
        for (final finder in [
          find.byKey(CharacterSwatchBar.optionKey('skin_brown')),
          find.byKey(CharacterSwatchBar.optionKey('hair_auburn')),
          find.byKey(CharacterSwatchBar.optionKey('shirt_gold')),
          find.byKey(CharacterSwatchBar.optionKey('accent_olive')),
          find.byKey(CharacterPartPicker.optionKey('body_kid_overalls')),
          find.byKey(CharacterPartPicker.optionKey('hair_bun')),
          find.byKey(CharacterPartPicker.optionKey('acc_cap')),
          find.byKey(CharacterPartPicker.optionKey('acc_backpack')),
        ]) {
          final semantics = tester.getSemantics(finder);
          expect(
            semantics.flagsCollection.isToggled,
            Tristate.isTrue,
            reason: 'Expected $finder to be selected',
          );
        }

        // Make an unsaved edit, then tap Back to cancel.
        await _tapPicker(
          tester,
          find.byKey(CharacterSwatchBar.optionKey('skin_light')),
        );
        final writeCountBeforeBack = store.writes.length;
        await tester.tap(find.byKey(CharacterCreatorScreen.backButtonKey));
        await tester.pump();

        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        expect(reloadedEngine.commands.whereType<UpdateAppearance>(), isEmpty);
        expect(store.writes.length, writeCountBeforeBack);
        expect(TownSaveStore.read(store)?.appearance, expectedAppearance);
      },
    );

    testWidgets(
      'A2+ stage shows Male/Female, starts on body_casual_tee, and picks adult outfits',
      (tester) async {
        final engine = _makeUpdatingEngine(learnerLevel: CefrLevel.a2);
        final services = _makeTownServices(engine: engine);

        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(
              services: services,
              learnerLevel: CefrLevel.a2,
              spritePack: pack,
            ),
          ),
        );
        await tester.pump();

        expect(find.text(TownWording.sexMale), findsOneWidget);
        expect(find.text(TownWording.sexFemale), findsOneWidget);
        expect(find.text(TownWording.sexBoy), findsNothing);
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_casual_tee')),
          findsOneWidget,
        );
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_casual_skirt')),
          findsOneWidget,
        );
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_child')),
          findsNothing,
        );

        await _tapPicker(tester, find.text(TownWording.sexFemale));
        await _tapPicker(
          tester,
          find.byKey(CharacterPartPicker.optionKey('body_casual_skirt')),
        );
        await tester.tap(find.byKey(CharacterCreatorScreen.confirmButtonKey));
        await tester.pump();

        expect(
          engine.commands,
          contains(
            UpdateAppearance(
              CreatorCatalog.defaultAdultAppearance.copyWith(
                sex: CharacterSex.female,
                bodyId: 'body_casual_skirt',
              ),
            ),
          ),
        );
      },
    );

    testWidgets(
      'uses showPanel: false on CharacterSwatchBar and scrollableRow: true on CharacterPartPicker',
      (tester) async {
        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine);

        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(services: services, spritePack: pack),
          ),
        );
        await tester.pump();

        final swatchBars = tester.widgetList<CharacterSwatchBar>(
          find.byType(CharacterSwatchBar),
        );
        expect(swatchBars.length, 4);
        for (final bar in swatchBars) {
          expect(bar.showPanel, isFalse);
        }

        final partPickers = tester.widgetList<CharacterPartPicker>(
          find.byType(CharacterPartPicker),
        );
        expect(partPickers.length, 3);
        for (final picker in partPickers) {
          expect(picker.scrollableRow, isTrue);
        }
      },
    );

    testWidgets(
      'renders cleanly in RTL without layout overflow or exceptions',
      (tester) async {
        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine);

        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(services: services, spritePack: pack),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(find.text(TownWording.creatorTitle), findsOneWidget);
        expect(find.text(TownWording.startButton), findsOneWidget);
      },
    );

    testWidgets(
      'short landscape viewport scrolls cleanly without overflow and Start works',
      (tester) async {
        tester.view.physicalSize = const Size(844, 360);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = FakeKeyValueStore();
        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine, townStore: store);

        await tester.pumpWidget(
          _wrapApp(
            TownEntryScreen(services: services, spritePack: pack),
            surfaceSize: const Size(844, 360),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        // Scroll to and tap pickers on the short viewport.
        await _tapPicker(
          tester,
          find.byKey(CharacterSwatchBar.optionKey('skin_deep')),
        );
        await _tapPicker(
          tester,
          find.byKey(CharacterPartPicker.optionKey('body_kid_hoodie')),
        );
        expect(tester.takeException(), isNull);

        // Scroll to and tap Start button.
        final startButton = find.byKey(CharacterCreatorScreen.confirmButtonKey);
        await tester.ensureVisible(startButton);
        await tester.pump();
        await tester.tap(startButton);
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        expect(
          engine.commands,
          contains(
            UpdateAppearance(
              CreatorCatalog.defaultAppearance.copyWith(
                skinToneId: 'skin_deep',
                bodyId: 'body_kid_hoodie',
              ),
            ),
          ),
        );

        // Home entry view also stays overflow-free and mirror prop reveals closet button cleanly.
        expect(find.byKey(TownEntryScreen.closetButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.closetActionButtonKey), findsNothing);
        await _tapMirrorProp(tester);
        expect(find.byKey(TownEntryScreen.closetButtonKey), findsOneWidget);
        final closetButton = find.byKey(TownRoomKeys.closetActionButtonKey);
        await tester.ensureVisible(closetButton);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'first-run creator hides Back button and blocks handlePopRoute without calling nav.back(), while edit and grow-up modes show Back and invoke onBack',
      (tester) async {
        final nav = FakeNavigator();
        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine, nav: nav);

        // 1. First-run CharacterCreatorScreen: no Back button, handlePopRoute blocked.
        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(services: services, spritePack: pack),
          ),
        );
        await tester.pump();

        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(find.byKey(CharacterCreatorScreen.backButtonKey), findsNothing);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
        expect(nav.backs, 0);

        // 2. Edit-mode creator: shows Back button, invokes onBack on tap and handlePopRoute.
        var editBackCalls = 0;
        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(
              services: services,
              spritePack: pack,
              isEditMode: true,
              onBack: () => editBackCalls++,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(CharacterCreatorScreen.backButtonKey),
          findsOneWidget,
        );
        await tester.tap(find.byKey(CharacterCreatorScreen.backButtonKey));
        await tester.pump();
        expect(editBackCalls, 1);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        expect(editBackCalls, 2);

        // 3. Grow-up creator: shows Back button, invokes onBack on tap and handlePopRoute.
        var growUpBackCalls = 0;
        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(
              services: services,
              spritePack: pack,
              learnerLevel: CefrLevel.a2,
              isGrowUpTransition: true,
              onBack: () => growUpBackCalls++,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(CharacterCreatorScreen.backButtonKey),
          findsOneWidget,
        );
        await tester.tap(find.byKey(CharacterCreatorScreen.backButtonKey));
        await tester.pump();
        expect(growUpBackCalls, 1);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        expect(growUpBackCalls, 2);
      },
    );

    testWidgets(
      'CharacterPreviewStage renders smooth GPU RawImage with HD 144x192 pack and 48x64 fallback without the old pixel view',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);
        expect(angledPack!.isAngled, isTrue);
        expect(angledPack.cellWidth, 144);
        expect(angledPack.cellHeight, 192);

        for (final activePack in [angledPack, pack]) {
          await tester.pumpWidget(
            _wrapApp(
              SizedBox(
                width: 144,
                height: 192,
                child: CharacterPreviewStage(
                  appearance: CreatorCatalog.defaultKidAppearance,
                  direction: CreatorDirection.front,
                  pose: CreatorPose.idle,
                  spritePack: activePack,
                  reduceMotion: true,
                ),
              ),
            ),
          );
          await tester.pump();

          final state = tester.state<CharacterPreviewStageState>(
            find.byType(CharacterPreviewStage),
          );
          expect(
            state.currentPixels.length,
            activePack.cellWidth * activePack.cellHeight,
          );

          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();

          final raw = tester.widget<RawImage>(find.byType(RawImage));
          expect(raw.filterQuality, FilterQuality.medium);
          expect(raw.isAntiAlias, isTrue);
        }

        // Clearing spritePack back to null clears currentPixels and GPU image.
        await tester.pumpWidget(
          _wrapApp(
            SizedBox(
              width: 144,
              height: 192,
              child: CharacterPreviewStage(
                appearance: CreatorCatalog.defaultKidAppearance,
                direction: CreatorDirection.front,
                pose: CreatorPose.idle,
                spritePack: null,
                reduceMotion: true,
              ),
            ),
          ),
        );
        await tester.pump();
        final clearedState = tester.state<CharacterPreviewStageState>(
          find.byType(CharacterPreviewStage),
        );
        expect(clearedState.currentPixels, isEmpty);
        expect(find.byType(RawImage), findsNothing);
      },
    );

    testWidgets(
      'RoomHandBadge and TownSpriteImage render smooth GPU RawImage without the old pixel view',
      (tester) async {
        final testSprite = Sprite(
          18,
          18,
          Uint32List(18 * 18)..fillRange(0, 18 * 18, 0xFF3366AA),
        );
        await tester.pumpWidget(
          _wrapApp(
            RoomHandBadge(
              held: const HeldItemView(
                id: 'item_apple',
                itemId: 'item_apple',
                liquidId: null,
              ),
              pack: FakeTownPack(),
              sprite: testSprite,
              glowing: false,
              reduceMotion: true,
              onDrink: () {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(TownSpriteImage), findsOneWidget);

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();

        final raw = tester.widget<RawImage>(find.byType(RawImage));
        expect(raw.filterQuality, FilterQuality.medium);
        expect(raw.isAntiAlias, isTrue);
      },
    );

    testWidgets(
      'Boy vs Girl and Male vs Female produce clear pixel diffs in compose8 and compose and update live preview',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        for (final pair in const [
          ('body_child', 40),
          ('body_casual_tee', 20),
        ]) {
          final bodyId = pair.$1;
          final minAngledDiff = pair.$2;
          final maleApp = CreatorCatalog.defaultAppearance.copyWith(
            sex: CharacterSex.male,
            bodyId: bodyId,
            hairId: 'hair_short_messy',
          );
          final femaleApp = maleApp.copyWith(sex: CharacterSex.female);

          final male8 = CharacterCompositor.compose8(
            pack: angledPack!,
            rawAppearance: maleApp,
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final female8 = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: femaleApp,
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          expect(
            _diffIndices(male8, female8).length,
            greaterThanOrEqualTo(minAngledDiff),
            reason:
                'Expected >= $minAngledDiff changed pixels in compose8 for $bodyId',
          );

          final male4 = CharacterCompositor.compose(
            pack: pack,
            rawAppearance: maleApp,
            direction: CreatorDirection.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final female4 = CharacterCompositor.compose(
            pack: pack,
            rawAppearance: femaleApp,
            direction: CreatorDirection.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          expect(
            _diffIndices(male4, female4).length,
            greaterThanOrEqualTo(8),
            reason: 'Expected >= 8 changed pixels in compose for $bodyId',
          );
        }

        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine);
        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(services: services, spritePack: angledPack),
          ),
        );
        await tester.pump();

        final stageState = tester.state<CharacterPreviewStageState>(
          find.byKey(CharacterCreatorScreen.previewStageKey),
        );
        final boyPixels = Uint32List.fromList(stageState.currentPixels);
        await _tapPicker(tester, find.text(TownWording.sexGirl));
        final girlPixels = Uint32List.fromList(stageState.currentPixels);
        expect(
          _diffIndices(boyPixels, girlPixels).length,
          greaterThanOrEqualTo(40),
        );
        await _tapPicker(tester, find.text(TownWording.sexBoy));
        final backToBoyPixels = Uint32List.fromList(stageState.currentPixels);
        expect(_buffersEqual(boyPixels, backToBoyPixels), isTrue);
      },
    );

    testWidgets(
      'angledPack Cap + Hair + Glasses keeps lower hair visible, prevents crown poke-through, keeps glasses visible in front & right, and aligns hair_braids',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        const styles = [
          'hair_short_messy',
          'hair_braids',
          'hair_bob',
          'hair_curly_afro',
          'hair_bun',
        ];
        final bodyFrame = angledPack!.bodies['body_child']!
            .framesFor8(CreatorPose.idle, CharacterDirection8.front)
            .first;
        // Crown band (rows above mid-forehead cap line) must be identical across
        // all cap-wearing hairstyles (zero crown poke-through).
        const crownBandEndRow = 52;
        Uint32List? capCrownRef;
        for (final hairId in styles) {
          final withCap = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
              hairId: hairId,
              gearIds: const ['acc_cap'],
            ),
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final crown = withCap.sublist(
            0,
            crownBandEndRow * angledPack.cellWidth,
          );
          if (capCrownRef == null) {
            capCrownRef = crown;
          } else {
            expect(
              _buffersEqual(capCrownRef, crown),
              isTrue,
              reason: 'Crown hair poked past cap on angledPack for $hairId',
            );
          }

          // Lower/side hair remains visible below the cap band vs a bald/short compare.
          final withoutCap = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
              hairId: 'hair_fade',
              gearIds: const ['acc_cap'],
            ),
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          if (hairId != 'hair_fade') {
            final lowerDiff = _diffIndices(
              withCap,
              withoutCap,
            ).where((idx) => (idx ~/ angledPack.cellWidth) >= crownBandEndRow);
            expect(
              lowerDiff,
              isNotEmpty,
              reason: 'Lower hair vanished under cap for $hairId',
            );
          }

          // Glasses stay visibly rendered over cap in BOTH front and right profiles.
          for (final dir in const [
            CharacterDirection8.front,
            CharacterDirection8.right,
          ]) {
            final capOnly = CharacterCompositor.compose8(
              pack: angledPack,
              rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
                hairId: hairId,
                gearIds: const ['acc_cap'],
              ),
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );
            final capAndGlasses = CharacterCompositor.compose8(
              pack: angledPack,
              rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
                hairId: hairId,
                gearIds: const ['acc_cap', 'acc_glasses_round'],
              ),
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );
            expect(
              _diffIndices(capOnly, capAndGlasses),
              isNotEmpty,
              reason: 'Glasses vanished under cap for $hairId in $dir',
            );
          }
        }

        // hair_braids aligns snugly with skull (top non-zero pixel stays near headTopY,
        // not floating in a giant double-head oval near row 6).
        final braidsBuf = CharacterCompositor.compose8(
          pack: angledPack,
          rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
            sex: CharacterSex.female,
            hairId: 'hair_braids',
            hairColorId: 'hair_blonde',
          ),
          direction: CharacterDirection8.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        var topNonZeroY = angledPack.cellHeight;
        for (var y = 0; y < angledPack.cellHeight; y++) {
          for (var x = 0; x < angledPack.cellWidth; x++) {
            if ((braidsBuf[y * angledPack.cellWidth + x] >>> 24) != 0) {
              topNonZeroY = y;
              break;
            }
          }
          if (topNonZeroY < angledPack.cellHeight) break;
        }
        expect(topNonZeroY, greaterThanOrEqualTo(18));
        expect(topNonZeroY, lessThanOrEqualTo(bodyFrame.headY.round()));
      },
    );

    testWidgets(
      'body_kid_overalls in angledPack tints undershirt via primaryColorId and overalls via accentColorId with disjoint pixel sets',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        final base = CreatorCatalog.defaultKidAppearance.copyWith(
          bodyId: 'body_kid_overalls',
          primaryColorId: 'shirt_teal',
          accentColorId: 'accent_navy',
        );
        final baseBuf = CharacterCompositor.compose8(
          pack: angledPack!,
          rawAppearance: base,
          direction: CharacterDirection8.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final topSwap = CharacterCompositor.compose8(
          pack: angledPack,
          rawAppearance: base.copyWith(primaryColorId: 'shirt_coral'),
          direction: CharacterDirection8.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final bottomSwap = CharacterCompositor.compose8(
          pack: angledPack,
          rawAppearance: base.copyWith(accentColorId: 'accent_plum'),
          direction: CharacterDirection8.front,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final pDiffs = _diffIndices(baseBuf, topSwap);
        final aDiffs = _diffIndices(baseBuf, bottomSwap);
        expect(pDiffs.length, greaterThan(100));
        expect(aDiffs.length, greaterThan(400));
        expect(pDiffs.intersection(aDiffs), isEmpty);

        // Multi-band adult/kid bodies with >400 pixels in both primary (band 3)
        // and accent (band 4) stay disjoint.
        for (final bodyId in const ['body_child', 'body_casual_skirt']) {
          final b = base.copyWith(bodyId: bodyId);
          final ref = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: b,
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final pSwap = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: b.copyWith(primaryColorId: 'shirt_coral'),
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final aSwap = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: b.copyWith(accentColorId: 'accent_plum'),
            direction: CharacterDirection8.front,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          final pd = _diffIndices(ref, pSwap);
          final ad = _diffIndices(ref, aSwap);
          expect(pd.length, greaterThan(400), reason: '$bodyId primary');
          expect(
            ad.length,
            greaterThan(bodyId == 'body_child' ? 350 : 400),
            reason: '$bodyId accent',
          );
          expect(pd.intersection(ad), isEmpty, reason: '$bodyId overlap');
        }
      },
    );

    testWidgets(
      'body_child bottom shoe silhouette in angledPack has zero bright white halo fringe pixels',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        final w = angledPack!.cellWidth;
        final h = angledPack.cellHeight;
        final footStartY = (h * 0.78).floor();
        for (final dir in const [
          CharacterDirection8.front,
          CharacterDirection8.frontRight,
          CharacterDirection8.right,
          CharacterDirection8.back,
        ]) {
          final frame = angledPack.bodies['body_child']!
              .framesFor8(CreatorPose.idle, dir)
              .first;
          final buf = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: CreatorCatalog.defaultKidAppearance,
            direction: dir,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          for (var y = footStartY; y < h; y++) {
            for (var x = 0; x < w; x++) {
              final i = y * w + x;
              if (frame.isSmooth) {
                final srcPx = frame.smoothColorPixels[i];
                if ((srcPx >>> 24) < 220) continue;
                final col = buf[i];
                final r = col & 0xFF;
                final g = (col >>> 8) & 0xFF;
                final b = (col >>> 16) & 0xFF;
                if (r < 210 || g < 210 || b < 210) continue;
                final bordersEmpty =
                    (y + 1 >= h ||
                        (frame.smoothColorPixels[(y + 1) * w + x] >>> 24) ==
                            0) ||
                    (x - 1 < 0 ||
                        (frame.smoothColorPixels[y * w + x - 1] >>> 24) == 0) ||
                    (x + 1 >= w ||
                        (frame.smoothColorPixels[y * w + x + 1] >>> 24) == 0);
                expect(
                  bordersEmpty,
                  isFalse,
                  reason: 'White shoe halo pixel remained at ($x,$y) in $dir',
                );
              } else {
                final idx = frame.indices[i];
                if (idx < 22) continue;
                final col = buf[i];
                final r = col & 0xFF;
                final g = (col >>> 8) & 0xFF;
                final b = (col >>> 16) & 0xFF;
                if (r < 210 || g < 210 || b < 210) continue;
                final bordersEdge =
                    (y + 1 >= h ||
                        frame.indices[(y + 1) * w + x] == 0 ||
                        frame.indices[(y + 1) * w + x] == 1) ||
                    (x - 1 < 0 ||
                        frame.indices[y * w + x - 1] == 0 ||
                        frame.indices[y * w + x - 1] == 1) ||
                    (x + 1 >= w ||
                        frame.indices[y * w + x + 1] == 0 ||
                        frame.indices[y * w + x + 1] == 1);
                expect(
                  bordersEdge,
                  isFalse,
                  reason: 'White shoe halo pixel remained at ($x,$y) in $dir',
                );
              }
            }
          }
        }
      },
    );

    testWidgets(
      'Desktop 1280x800 renders 2-column layout with generous controls scroll, horizontal scroll affordances, and zero exceptions in LTR and RTL',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final textDir in const [TextDirection.ltr, TextDirection.rtl]) {
          final engine = _makeUpdatingEngine();
          final services = _makeTownServices(engine: engine);
          await tester.pumpWidget(
            _wrapApp(
              CharacterCreatorScreen(services: services, spritePack: pack),
              textDirection: textDir,
              surfaceSize: const Size(1280, 800),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(CharacterCreatorScreen.twoColumnLayoutKey),
            findsOneWidget,
          );
          expect(
            find.byKey(CharacterCreatorScreen.controlsScrollKey),
            findsOneWidget,
          );

          final previewRect = tester.getRect(
            find.byKey(CharacterCreatorScreen.previewStageKey),
          );
          final controlsRect = tester.getRect(
            find.byKey(CharacterCreatorScreen.controlsScrollKey),
          );
          expect(controlsRect.height, greaterThanOrEqualTo(450.0));
          if (textDir == TextDirection.ltr) {
            expect(previewRect.right, lessThanOrEqualTo(controlsRect.left));
          } else {
            expect(controlsRect.right, lessThanOrEqualTo(previewRect.left));
          }

          expect(
            find.byKey(
              CharacterCreatorScreen.horizontalAffordanceKey(
                CharacterPartCategory.hairStyle,
              ),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'angledPack profile glasses align to visible eyeCenterX/eyeY and capVisorBottomY prevents glasses from overwriting cap brim in 3/4 views',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        final w = angledPack!.cellWidth;
        final h = angledPack.cellHeight;
        final childAsset = angledPack.bodies['body_child']!;

        for (final dir in const [
          CharacterDirection8.right,
          CharacterDirection8.left,
        ]) {
          final frame = childAsset.framesFor8(CreatorPose.idle, dir).first;
          final face = faceMetricsForCell(
            frame,
            childAsset.palette,
            w,
            h,
            direction: dir,
          );
          expect(face.hasDetectedEyes, isTrue, reason: '$dir eye detection');

          for (final gearCombo in const [
            <String>[],
            <String>['acc_cap'],
          ]) {
            final baseApp = CreatorCatalog.defaultKidAppearance.copyWith(
              hairId: 'hair_fade',
              gearIds: gearCombo,
            );
            final withoutGlasses = CharacterCompositor.compose8(
              pack: angledPack,
              rawAppearance: baseApp,
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );
            final withGlasses = CharacterCompositor.compose8(
              pack: angledPack,
              rawAppearance: baseApp.copyWith(
                gearIds: [...gearCombo, 'acc_glasses_round'],
              ),
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );
            final diffs = _diffIndices(withoutGlasses, withGlasses);
            expect(
              diffs,
              isNotEmpty,
              reason: 'Glasses missing in $dir with $gearCombo',
            );
            var sumX = 0;
            var sumY = 0;
            for (final idx in diffs) {
              sumX += idx % w;
              sumY += idx ~/ w;
            }
            final centroidX = sumX / diffs.length;
            final centroidY = sumY / diffs.length;
            expect(
              (centroidX - face.eyeCenterX).abs(),
              lessThanOrEqualTo(4.0),
              reason:
                  '$dir $gearCombo centroidX=$centroidX vs eyeCenterX=${face.eyeCenterX}',
            );
            expect(
              (centroidY - face.eyeY).abs(),
              lessThanOrEqualTo(4.0),
              reason:
                  '$dir $gearCombo centroidY=$centroidY vs eyeY=${face.eyeY}',
            );
          }
        }

        for (final dir in const [
          CharacterDirection8.frontRight,
          CharacterDirection8.frontLeft,
        ]) {
          final frame = childAsset.framesFor8(CreatorPose.idle, dir).first;
          final face = faceMetricsForCell(
            frame,
            childAsset.palette,
            w,
            h,
            direction: dir,
          );
          final capVisorBottomY = (face.eyeY - 0.24 * frame.headRadiusPx)
              .floor();
          final capOnly = CharacterCompositor.compose8(
            pack: angledPack,
            rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
              gearIds: const ['acc_cap'],
            ),
            direction: dir,
            pose: CreatorPose.idle,
            frameIndex: 0,
          );
          for (final glassesId in const [
            'acc_glasses_round',
            'acc_glasses_rect',
          ]) {
            final capAndGlasses = CharacterCompositor.compose8(
              pack: angledPack,
              rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
                gearIds: ['acc_cap', glassesId],
              ),
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );
            final diffs = _diffIndices(capOnly, capAndGlasses);
            expect(
              diffs,
              isNotEmpty,
              reason: '$dir $glassesId must be visible',
            );
            final aboveBrimDiffs = [
              for (final idx in diffs)
                if ((idx ~/ w) < capVisorBottomY) idx,
            ];
            expect(
              aboveBrimDiffs,
              isEmpty,
              reason: '$dir $glassesId overwrote cap above y=$capVisorBottomY',
            );
          }
        }
      },
    );

    testWidgets(
      'Fix 2: angledPack glasses stay inside character silhouette (<=5% outside) and keep detected eye pixels visible in front and 3/4 views',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        final w = angledPack!.cellWidth;
        final h = angledPack.cellHeight;
        final childAsset = angledPack.bodies['body_child']!;

        const frontFacingDirs = [
          CharacterDirection8.front,
          CharacterDirection8.frontRight,
          CharacterDirection8.frontLeft,
          CharacterDirection8.right,
          CharacterDirection8.left,
        ];

        for (final dir in frontFacingDirs) {
          final frame = childAsset.framesFor8(CreatorPose.idle, dir).first;
          final face = faceMetricsForCell(
            frame,
            childAsset.palette,
            w,
            h,
            direction: dir,
          );
          expect(face.hasDetectedEyes, isTrue, reason: '$dir eye detection');

          for (final hasCap in const [false, true]) {
            final gearBase = hasCap ? const ['acc_cap'] : const <String>[];
            final baseApp = CreatorCatalog.defaultKidAppearance.copyWith(
              hairId: 'hair_fade',
              gearIds: gearBase,
            );
            final noGlasses = CharacterCompositor.compose8(
              pack: angledPack,
              rawAppearance: baseApp,
              direction: dir,
              pose: CreatorPose.idle,
              frameIndex: 0,
            );

            for (final glassesId in const [
              'acc_glasses_round',
              'acc_glasses_rect',
            ]) {
              final withGlasses = CharacterCompositor.compose8(
                pack: angledPack,
                rawAppearance: baseApp.copyWith(
                  gearIds: [...gearBase, glassesId],
                ),
                direction: dir,
                pose: CreatorPose.idle,
                frameIndex: 0,
              );
              final diffs = _diffIndices(noGlasses, withGlasses);
              expect(
                diffs,
                isNotEmpty,
                reason: '$dir $glassesId cap=$hasCap produced no pixels',
              );

              // (a) <= 5% of glasses-changed pixels may land outside the plain silhouette.
              var outsideCount = 0;
              for (final idx in diffs) {
                if ((noGlasses[idx] >>> 24) == 0) {
                  outsideCount++;
                }
              }
              final outsideRatio = outsideCount / diffs.length;
              expect(
                outsideRatio,
                lessThanOrEqualTo(0.05),
                reason:
                    '$dir $glassesId cap=$hasCap had $outsideCount/${diffs.length} '
                    '(${(outsideRatio * 100).toStringAsFixed(1)}%) pixels outside silhouette',
              );

              // (b) On front / frontRight / frontLeft, at least half of detected eye pixels
              // remain visible (not overwritten by opaque frame colors).
              if (dir == CharacterDirection8.front ||
                  dir == CharacterDirection8.frontRight ||
                  dir == CharacterDirection8.frontLeft) {
                final gearAsset = angledPack.gears[glassesId]!;
                final opaqueFrameColors = <int>{};
                if (!frame.isSmooth) {
                  final translucentPal = translucentGlassPalette(
                    gearAsset.palette,
                  );
                  for (var pi = 1; pi < translucentPal.length; pi++) {
                    final c = translucentPal[pi];
                    if (((c >>> 24) & 0xFF) == 255) {
                      opaqueFrameColors.add(c);
                    }
                  }
                }

                bool isSkinAt(int idx) {
                  if (frame.isSmooth) {
                    return (frame.smoothColorPixels[idx] >>> 24) > 128 &&
                        frame.smoothMaskRgba[idx * 4] == 1;
                  }
                  final v = frame.indices[idx];
                  return v >= 2 && v <= 5;
                }

                int? nonSkinColorAt(int idx) {
                  if (frame.isSmooth) {
                    final c = frame.smoothColorPixels[idx];
                    if ((c >>> 24) == 0 || frame.smoothMaskRgba[idx * 4] == 1) {
                      return null;
                    }
                    return c;
                  }
                  final v = frame.indices[idx];
                  if (v == 0 ||
                      (v >= 2 && v <= 5) ||
                      v >= childAsset.palette.length) {
                    return null;
                  }
                  return childAsset.palette[v];
                }

                final r = math.max(1.0, frame.headRadiusPx);
                final eyeScanStart = math.max(
                  0,
                  (face.headTopY + 0.45 * r).floor(),
                );
                final eyeScanEnd = math.min(
                  h - 1,
                  (frame.headY + 0.85 * r).ceil(),
                );
                final eyeIndices = <int>[];
                for (var y = eyeScanStart; y <= eyeScanEnd; y++) {
                  final row = y * w;
                  var minSkinX = w;
                  var maxSkinX = -1;
                  for (var x = 0; x < w; x++) {
                    if (isSkinAt(row + x)) {
                      if (x < minSkinX) minSkinX = x;
                      if (x > maxSkinX) maxSkinX = x;
                    }
                  }
                  if (maxSkinX - minSkinX < 4) continue;
                  for (var x = minSkinX + 2; x <= maxSkinX - 2; x++) {
                    if (dir == CharacterDirection8.frontRight &&
                        (x < frame.headX - 0.15 * r ||
                            x > frame.headX + 0.80 * r)) {
                      continue;
                    }
                    if (dir == CharacterDirection8.frontLeft &&
                        (x > frame.headX + 0.15 * r ||
                            x < frame.headX - 0.80 * r)) {
                      continue;
                    }
                    final col = nonSkinColorAt(row + x);
                    if (col == null) continue;
                    final a = (col >>> 24) & 0xFF;
                    final red = col & 0xFF;
                    final green = (col >>> 8) & 0xFF;
                    final blue = (col >>> 16) & 0xFF;
                    if (a > 200 && red < 65 && green < 65 && blue < 65) {
                      var topSkin = false;
                      var botSkin = false;
                      for (var dy = 1; dy <= 5; dy++) {
                        if (y - dy >= 0 && isSkinAt((y - dy) * w + x)) {
                          topSkin = true;
                        }
                        if (y + dy < h && isSkinAt((y + dy) * w + x)) {
                          botSkin = true;
                        }
                      }
                      if (topSkin && botSkin) {
                        eyeIndices.add(row + x);
                      }
                    }
                  }
                }
                expect(
                  eyeIndices,
                  isNotEmpty,
                  reason: '$dir detected eye indices should not be empty',
                );
                var visibleEyePixels = 0;
                for (final ei in eyeIndices) {
                  final dressedCol = withGlasses[ei];
                  final isOpaqueFrame = opaqueFrameColors.contains(dressedCol);
                  final dr = dressedCol & 0xFF;
                  final dg = (dressedCol >>> 8) & 0xFF;
                  final db = (dressedCol >>> 16) & 0xFF;
                  if (!isOpaqueFrame && dr < 130 && dg < 130 && db < 130) {
                    visibleEyePixels++;
                  }
                }
                expect(
                  visibleEyePixels * 2,
                  greaterThanOrEqualTo(eyeIndices.length),
                  reason:
                      '$dir $glassesId cap=$hasCap left only $visibleEyePixels/${eyeIndices.length} '
                      'eye pixels visible through glass',
                );
              }
            }
          }
        }
      },
    );

    test('Fix 3: profile eyes detected cleanly and cap covers forehead skin without covering profile eyes', () {
      final w = pack.cellWidth;
      final h = pack.cellHeight;
      final childAsset = pack.bodies['body_child']!;

      for (final dir in const [CreatorDirection.right, CreatorDirection.left]) {
        final dir8 = CharacterDirection8.fromCardinal(dir);
        final frame = childAsset.framesFor(CreatorPose.idle, dir).first;
        final face = faceMetricsForCell(
          frame,
          childAsset.palette,
          w,
          h,
          direction: dir8,
        );
        final baseApp = CreatorCatalog.defaultKidAppearance.copyWith(
          hairId: 'hair_fade',
        );
        expect(
          face.hasDetectedEyes,
          isTrue,
          reason: '$dir should detect profile eye',
        );
        expect(
          face.eyeY,
          inInclusiveRange(h * 0.20, h * 0.45),
          reason: '$dir eyeY=${face.eyeY} in ${w}x$h',
        );

        final plain = CharacterCompositor.compose(
          pack: pack,
          rawAppearance: baseApp,
          direction: dir,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );
        final withCap = CharacterCompositor.compose(
          pack: pack,
          rawAppearance: baseApp.copyWith(gearIds: const ['acc_cap']),
          direction: dir,
          pose: CreatorPose.idle,
          frameIndex: 0,
        );

        // Zero bare skin pixels remain above the cap brim (forehead).
        final capEndY = (face.headTopY + 0.35 * (face.eyeY - face.headTopY))
            .floor()
            .clamp(0, h - 1);
        var bareForeheadSkin = 0;
        for (var y = 0; y <= capEndY; y++) {
          final row = y * w;
          for (var x = 0; x < w; x++) {
            final idx = row + x;
            final isSkin = frame.isSmooth
                ? ((frame.smoothColorPixels[idx] >>> 24) > 128 &&
                      frame.smoothMaskRgba[idx * 4] == 1)
                : (frame.indices[idx] >= 2 && frame.indices[idx] <= 5);
            if (isSkin && withCap[idx] == plain[idx]) {
              bareForeheadSkin++;
            }
          }
        }
        expect(
          bareForeheadSkin,
          0,
          reason:
              '$dir had $bareForeheadSkin bare skin pixels at y <= $capEndY',
        );

        // Detected profile eye pixels near face.eyeCenterX / face.eyeY stay visible.
        var uncoveredEyePixels = 0;
        final eyeYStart = (face.eyeY - 4).floor().clamp(0, h - 1);
        final eyeYEnd = (face.eyeY + 4).ceil().clamp(0, h - 1);
        final eyeXStart = (face.eyeCenterX - 6).floor().clamp(0, w - 1);
        final eyeXEnd = (face.eyeCenterX + 6).ceil().clamp(0, w - 1);
        for (var y = eyeYStart; y <= eyeYEnd; y++) {
          for (var x = eyeXStart; x <= eyeXEnd; x++) {
            final i = y * w + x;
            final plainCol = plain[i];
            if ((plainCol >>> 24) <= 200) continue;
            final pr = plainCol & 0xFF;
            final pg = (plainCol >>> 8) & 0xFF;
            final pb = (plainCol >>> 16) & 0xFF;
            if (pr < 65 && pg < 65 && pb < 65) {
              final capCol = withCap[i];
              final cr = capCol & 0xFF;
              final cg = (capCol >>> 8) & 0xFF;
              final cb = (capCol >>> 16) & 0xFF;
              if (cr < 120 && cg < 120 && cb < 120) {
                uncoveredEyePixels++;
              }
            }
          }
        }
        expect(
          uncoveredEyePixels,
          greaterThan(0),
          reason:
              '$dir expected uncovered dark profile eye pixels near (${face.eyeCenterX}, ${face.eyeY})',
        );
      }
    });

    testWidgets(
      'all 9 selectable hairstyles retain surviving lower hair under cap and translucent glasses keep eye pixels dark on 48x64 and 144x192',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        expect(CreatorCatalog.hairStyles.length, 9);

        for (final activePack in [pack, angledPack!]) {
          final w = activePack.cellWidth;
          final h = activePack.cellHeight;
          for (final bodyId in const ['body_child', 'body_casual_tee']) {
            final bodyAsset = activePack.bodies[bodyId]!;
            final bodyFrame = activePack.isAngled
                ? bodyAsset
                      .framesFor8(CreatorPose.idle, CharacterDirection8.front)
                      .first
                : bodyAsset
                      .framesFor(CreatorPose.idle, CreatorDirection.front)
                      .first;
            final face = faceMetricsForCell(
              bodyFrame,
              bodyAsset.palette,
              w,
              h,
              direction: CharacterDirection8.front,
            );
            final clipY = activePack.isAngled
                ? (face.headTopY + 0.50 * (face.eyeY - face.headTopY)).round()
                : CharacterCompositor.capCrownClipY(bodyFrame, cellHeight: h);

            for (final style in CreatorCatalog.hairStyles) {
              Uint32List render(String hairColorId) {
                final app = CreatorCatalog.defaultAppearance.copyWith(
                  sex: CharacterSex.female,
                  bodyId: bodyId,
                  hairId: style.id,
                  hairColorId: hairColorId,
                  gearIds: const ['acc_cap', 'acc_glasses_round'],
                );
                return activePack.isAngled
                    ? CharacterCompositor.compose8(
                        pack: activePack,
                        rawAppearance: app,
                        direction: CharacterDirection8.front,
                        pose: CreatorPose.idle,
                        frameIndex: 0,
                      )
                    : CharacterCompositor.compose(
                        pack: activePack,
                        rawAppearance: app,
                        direction: CreatorDirection.front,
                        pose: CreatorPose.idle,
                        frameIndex: 0,
                      );
              }

              final blonde = render('hair_blonde');
              final black = render('hair_black');
              final belowClipDiffs = _diffIndices(
                blonde,
                black,
              ).where((idx) => (idx ~/ w) >= clipY);
              expect(
                belowClipDiffs,
                isNotEmpty,
                reason:
                    '${activePack.isAngled ? '144x192' : '48x64'} $bodyId ${style.id} lost all visible hair below y=$clipY',
              );
            }

            if (bodyId == 'body_child') {
              // Dark eye pixels on body_child front must remain dark (never buried
              // by opaque cap brim or opaque grey lenses).
              final plain = activePack.isAngled
                  ? CharacterCompositor.compose8(
                      pack: activePack,
                      rawAppearance: CreatorCatalog.defaultKidAppearance,
                      direction: CharacterDirection8.front,
                      pose: CreatorPose.idle,
                      frameIndex: 0,
                    )
                  : CharacterCompositor.compose(
                      pack: activePack,
                      rawAppearance: CreatorCatalog.defaultKidAppearance,
                      direction: CreatorDirection.front,
                      pose: CreatorPose.idle,
                      frameIndex: 0,
                    );
              final withCapGlasses = activePack.isAngled
                  ? CharacterCompositor.compose8(
                      pack: activePack,
                      rawAppearance: CreatorCatalog.defaultKidAppearance
                          .copyWith(
                            gearIds: const ['acc_cap', 'acc_glasses_round'],
                          ),
                      direction: CharacterDirection8.front,
                      pose: CreatorPose.idle,
                      frameIndex: 0,
                    )
                  : CharacterCompositor.compose(
                      pack: activePack,
                      rawAppearance: CreatorCatalog.defaultKidAppearance
                          .copyWith(
                            gearIds: const ['acc_cap', 'acc_glasses_round'],
                          ),
                      direction: CreatorDirection.front,
                      pose: CreatorPose.idle,
                      frameIndex: 0,
                    );
              final ey = face.eyeY.round();
              var darkEyeCount = 0;
              for (var y = ey - 1; y <= ey + 1; y++) {
                if (y < 0 || y >= h) continue;
                for (var x = 0; x < w; x++) {
                  final baseCol = plain[y * w + x];
                  if ((baseCol >>> 24) < 200) continue;
                  final br = baseCol & 0xFF;
                  final bg = (baseCol >>> 8) & 0xFF;
                  final bb = (baseCol >>> 16) & 0xFF;
                  if (br >= 65 || bg >= 65 || bb >= 65) continue;
                  // Skip outer silhouette edges: only count interior eye pixels.
                  if ((x - face.eyeCenterX).abs() > bodyFrame.headRadiusPx) {
                    continue;
                  }
                  final dressedCol = withCapGlasses[y * w + x];
                  final dr = dressedCol & 0xFF;
                  final dg = (dressedCol >>> 8) & 0xFF;
                  final db = (dressedCol >>> 16) & 0xFF;
                  if (dr < 120 && dg < 120 && db < 120) {
                    darkEyeCount++;
                  }
                }
              }
              expect(
                darkEyeCount,
                greaterThanOrEqualTo(4),
                reason:
                    '${activePack.isAngled ? '144x192' : '48x64'} body_child eyes buried by cap/glasses',
              );
            }
          }
        }
      },
    );

    testWidgets(
      'frontal adult and kid bodies center glasses cleanly across idle frames and keep both left and right eyes visible through acc_glasses_round',
      (tester) async {
        final angledPack = await tester.runAsync(CreatorSpritePack.loadAngled);
        expect(angledPack, isNotNull);

        final w = angledPack!.cellWidth;
        final h = angledPack.cellHeight;
        final glassesAsset = angledPack.gears['acc_glasses_round']!;
        final opaqueFrameColors = <int>{};
        if (!angledPack.isSmooth) {
          final translucentPal = translucentGlassPalette(glassesAsset.palette);
          for (var pi = 1; pi < translucentPal.length; pi++) {
            final c = translucentPal[pi];
            if (((c >>> 24) & 0xFF) == 255) {
              opaqueFrameColors.add(c);
            }
          }
        }

        int? nonSkinColor(
          CreatorBodyAsset asset,
          CreatorSpriteCell frame,
          int idx,
        ) {
          if (frame.isSmooth) {
            final c = frame.smoothColorPixels[idx];
            if ((c >>> 24) == 0) return null;
            // Some baked smooth models quantize a dark pupil inside band 1;
            // keep very dark interior eye pixels while skipping normal skin.
            final r = c & 0xFF;
            final g = (c >>> 8) & 0xFF;
            final b = (c >>> 16) & 0xFF;
            if (frame.smoothMaskRgba[idx * 4] == 1 && (r + g + b) >= 160) {
              return null;
            }
            return c;
          }
          final v = frame.indices[idx];
          if (v <= 1 || (v >= 2 && v <= 5) || v >= asset.palette.length) {
            return null;
          }
          return asset.palette[v];
        }

        bool isSkinCell(CreatorSpriteCell frame, int idx) {
          if (frame.isSmooth) {
            return (frame.smoothColorPixels[idx] >>> 24) > 128 &&
                frame.smoothMaskRgba[idx * 4] == 1;
          }
          final v = frame.indices[idx];
          return v >= 2 && v <= 5;
        }

        for (final bodyId in const ['body_hoodie', 'body_cardigan']) {
          final bodyAsset = angledPack.bodies[bodyId]!;
          final frames = bodyAsset.framesFor8(
            CreatorPose.idle,
            CharacterDirection8.front,
          );
          expect(frames.length, greaterThanOrEqualTo(2));

          final face0 = faceMetricsForCell(
            frames[0],
            bodyAsset.palette,
            w,
            h,
            direction: CharacterDirection8.front,
          );
          final face1 = faceMetricsForCell(
            frames[1],
            bodyAsset.palette,
            w,
            h,
            direction: CharacterDirection8.front,
          );

          if (bodyId == 'body_cardigan') {
            expect(
              (face0.eyeY - face1.eyeY).abs(),
              lessThanOrEqualTo(2.0),
              reason:
                  'body_cardigan eyeY drifted between frame 0 (${face0.eyeY}) and frame 1 (${face1.eyeY})',
            );
          }

          for (var frameIndex = 0; frameIndex < 2; frameIndex++) {
            final bodyFrame = frames[frameIndex];
            final face = frameIndex == 0 ? face0 : face1;
            expect(
              face.hasDetectedEyes,
              isTrue,
              reason: '$bodyId frame $frameIndex should detect eyes',
            );
            expect(
              (face.eyeCenterX - bodyFrame.headX).abs(),
              lessThanOrEqualTo(2.5),
              reason:
                  '$bodyId frame $frameIndex eyeCenterX=${face.eyeCenterX} vs headX=${bodyFrame.headX}',
            );

            // Find darkest eye pixels independently on left and right sides of the face.
            final ey = face.eyeY.round();
            final hx = bodyFrame.headX.round();
            final leftCandidates = <({int idx, int lum})>[];
            final rightCandidates = <({int idx, int lum})>[];
            for (var y = ey - 2; y <= ey + 2; y++) {
              if (y < 0 || y >= h) continue;
              final row = y * w;
              for (var dx = 1; dx <= 8; dx++) {
                final lx = hx - dx;
                if (lx >= 0) {
                  final c = nonSkinColor(bodyAsset, bodyFrame, row + lx);
                  if (c != null && ((c >>> 24) & 0xFF) > 200) {
                    final lum =
                        (c & 0xFF) + ((c >>> 8) & 0xFF) + ((c >>> 16) & 0xFF);
                    if (lum < 360) {
                      leftCandidates.add((idx: row + lx, lum: lum));
                    }
                  }
                }
                final rx = hx + dx;
                if (rx < w) {
                  final c = nonSkinColor(bodyAsset, bodyFrame, row + rx);
                  if (c != null && ((c >>> 24) & 0xFF) > 200) {
                    final lum =
                        (c & 0xFF) + ((c >>> 8) & 0xFF) + ((c >>> 16) & 0xFF);
                    if (lum < 360) {
                      rightCandidates.add((idx: row + rx, lum: lum));
                    }
                  }
                }
              }
            }
            leftCandidates.sort((a, b) => a.lum.compareTo(b.lum));
            rightCandidates.sort((a, b) => a.lum.compareTo(b.lum));
            expect(
              leftCandidates,
              isNotEmpty,
              reason: '$bodyId frame $frameIndex missing left eye pixels',
            );
            if (frameIndex == 0) {
              expect(
                rightCandidates,
                isNotEmpty,
                reason: '$bodyId frame $frameIndex missing right eye pixels',
              );
            }

            for (final hasCap in const [false, true]) {
              final gearIds = hasCap
                  ? const ['acc_cap', 'acc_glasses_round']
                  : const ['acc_glasses_round'];
              final dressed = CharacterCompositor.compose8(
                pack: angledPack,
                rawAppearance: CreatorCatalog.defaultAppearance.copyWith(
                  bodyId: bodyId,
                  hairId: 'hair_fade',
                  gearIds: gearIds,
                ),
                direction: CharacterDirection8.front,
                pose: CreatorPose.idle,
                frameIndex: frameIndex,
              );

              bool isVisibleThroughGlass(int pixelIdx) {
                final col = dressed[pixelIdx];
                if (opaqueFrameColors.contains(col)) return false;
                final r = col & 0xFF;
                final g = (col >>> 8) & 0xFF;
                final b = (col >>> 16) & 0xFF;
                return r < 140 && g < 140 && b < 140;
              }

              final leftVisible = leftCandidates.any(
                (p) => isVisibleThroughGlass(p.idx),
              );
              final rightVisible = rightCandidates.any(
                (p) => isVisibleThroughGlass(p.idx),
              );
              expect(
                leftVisible,
                isTrue,
                reason:
                    '$bodyId frame $frameIndex cap=$hasCap left eye occluded by opaque glasses frame',
              );
              if (rightCandidates.isNotEmpty) {
                expect(
                  rightVisible,
                  isTrue,
                  reason:
                      '$bodyId frame $frameIndex cap=$hasCap right eye occluded by opaque glasses frame',
                );
              }

              if (bodyId == 'body_hoodie') {
                expect(
                  isVisibleThroughGlass(52 * w + 68),
                  isTrue,
                  reason:
                      'body_hoodie frame $frameIndex cap=$hasCap (68, 52) left eye occluded',
                );
                expect(
                  opaqueFrameColors.contains(dressed[52 * w + 75]),
                  isFalse,
                  reason:
                      'body_hoodie frame $frameIndex cap=$hasCap (75, 52) right eye position overwritten by opaque frame',
                );
                if (frameIndex == 0) {
                  expect(
                    isVisibleThroughGlass(52 * w + 75),
                    isTrue,
                    reason:
                        'body_hoodie frame 0 cap=$hasCap (75, 52) right eye occluded',
                  );
                }
              } else if (bodyId == 'body_cardigan') {
                expect(
                  opaqueFrameColors.contains(dressed[55 * w + 67]),
                  isFalse,
                  reason:
                      'body_cardigan frame $frameIndex cap=$hasCap (67, 55) left eye position overwritten by opaque frame',
                );
                expect(
                  isVisibleThroughGlass(54 * w + 76),
                  isTrue,
                  reason:
                      'body_cardigan frame $frameIndex cap=$hasCap (76, 54) right eye occluded',
                );
              }
            }
          }
        }

        const kidPupilRows = <String, ({int minY, int maxY})>{
          'body_kid_hoodie': (minY: 61, maxY: 63),
          'body_kid_overalls': (minY: 64, maxY: 66),
          'body_child': (minY: 73, maxY: 76),
          'body_kid_dress': (minY: 73, maxY: 76),
          'body_toddler': (minY: 72, maxY: 75),
        };

        for (final entry in kidPupilRows.entries) {
          final bodyId = entry.key;
          final minY = entry.value.minY;
          final maxY = entry.value.maxY;
          final bodyAsset = angledPack.bodies[bodyId]!;
          final frames = bodyAsset.framesFor8(
            CreatorPose.idle,
            CharacterDirection8.front,
          );
          expect(frames.length, greaterThanOrEqualTo(2));

          for (var frameIndex = 0; frameIndex < 2; frameIndex++) {
            final bodyFrame = frames[frameIndex];
            final hx = bodyFrame.headX;
            final leftPupilIndices = <int>[];
            final rightPupilIndices = <int>[];

            for (var y = minY; y <= maxY; y++) {
              final row = y * w;
              var minSkinX = w;
              var maxSkinX = -1;
              for (var x = 0; x < w; x++) {
                if (isSkinCell(bodyFrame, row + x)) {
                  if (x < minSkinX) minSkinX = x;
                  if (x > maxSkinX) maxSkinX = x;
                }
              }
              if (maxSkinX - minSkinX < 4) continue;
              for (var x = minSkinX + 2; x <= maxSkinX - 2; x++) {
                final c = nonSkinColor(bodyAsset, bodyFrame, row + x);
                if (c == null) continue;
                final a = (c >>> 24) & 0xFF;
                final r = c & 0xFF;
                final g = (c >>> 8) & 0xFF;
                final b = (c >>> 16) & 0xFF;
                if (a > 200 && r < 65 && g < 65 && b < 65) {
                  if (x < hx) {
                    leftPupilIndices.add(row + x);
                  } else {
                    rightPupilIndices.add(row + x);
                  }
                }
              }
            }

            expect(
              leftPupilIndices,
              isNotEmpty,
              reason:
                  '$bodyId frame $frameIndex missing source left pupil pixels',
            );
            expect(
              rightPupilIndices,
              isNotEmpty,
              reason:
                  '$bodyId frame $frameIndex missing source right pupil pixels',
            );

            for (final hasCap in const [false, true]) {
              final gearIds = hasCap
                  ? const ['acc_cap', 'acc_glasses_round']
                  : const ['acc_glasses_round'];
              final dressed = CharacterCompositor.compose8(
                pack: angledPack,
                rawAppearance: CreatorCatalog.defaultKidAppearance.copyWith(
                  bodyId: bodyId,
                  hairId: 'hair_fade',
                  gearIds: gearIds,
                ),
                direction: CharacterDirection8.front,
                pose: CreatorPose.idle,
                frameIndex: frameIndex,
              );

              bool isVisibleThroughGlass(int pixelIdx) {
                final col = dressed[pixelIdx];
                if (opaqueFrameColors.contains(col)) return false;
                final r = col & 0xFF;
                final g = (col >>> 8) & 0xFF;
                final b = (col >>> 16) & 0xFF;
                return r < 140 && g < 140 && b < 140;
              }

              final leftVisibleCount = leftPupilIndices
                  .where(isVisibleThroughGlass)
                  .length;
              final rightVisibleCount = rightPupilIndices
                  .where(isVisibleThroughGlass)
                  .length;
              expect(
                leftVisibleCount * 10,
                greaterThanOrEqualTo(leftPupilIndices.length * 7),
                reason:
                    '$bodyId frame $frameIndex cap=$hasCap left pupil only '
                    '$leftVisibleCount/${leftPupilIndices.length} visible through glass',
              );
              expect(
                rightVisibleCount * 10,
                greaterThanOrEqualTo(rightPupilIndices.length * 7),
                reason:
                    '$bodyId frame $frameIndex cap=$hasCap right pupil only '
                    '$rightVisibleCount/${rightPupilIndices.length} visible through glass',
              );
            }
          }
        }
      },
    );

    testWidgets(
      '760x520 2-column layout with errorText renders without overflow and keeps error banner and confirm button visible',
      (tester) async {
        const size = Size(760, 520);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final engine = _makeUpdatingEngine();
        final services = _makeTownServices(engine: engine);
        const errKey = ValueKey<String>('save_err');

        await tester.pumpWidget(
          _wrapApp(
            CharacterCreatorScreen(
              services: services,
              spritePack: pack,
              errorText: TownWording.growUpSaveError,
              errorBannerKey: errKey,
            ),
            surfaceSize: size,
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(CharacterCreatorScreen.twoColumnLayoutKey),
          findsOneWidget,
        );
        expect(find.byKey(errKey), findsOneWidget);
        expect(
          find.byKey(CharacterCreatorScreen.confirmButtonKey),
          findsOneWidget,
        );
        expect(
          tester.getRect(find.byType(RawImage)).bottom,
          lessThanOrEqualTo(
            tester.getRect(find.byKey(CharacterPreviewStage.poseToggleKey)).top,
          ),
        );
      },
    );

    testWidgets(
      'CharacterPreviewStage animates all 8 v2 walk frames and 4 v2 idle frames at baked cadence',
      (tester) async {
        final distinctIdleHashes = <int>{};
        await tester.pumpWidget(
          _wrapApp(
            CharacterPreviewStage(
              spritePack: pack,
              appearance: CreatorCatalog.defaultKidAppearance,
              direction: CreatorDirection.front,
              pose: CreatorPose.idle,
              showControls: false,
            ),
          ),
        );
        final stage = tester.state<CharacterPreviewStageState>(
          find.byType(CharacterPreviewStage),
        );
        // Idle frameDurationMs is 500ms -> advance 4 steps to visit all 4 frames.
        for (var i = 0; i < 4; i++) {
          distinctIdleHashes.add(Object.hashAll(stage.currentPixels));
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(distinctIdleHashes.length, greaterThanOrEqualTo(3));

        // Switch to walk (8 frames @ 75ms) -> advance across all 8 steps.
        final distinctWalkHashes = <int>{};
        await tester.pumpWidget(
          _wrapApp(
            CharacterPreviewStage(
              spritePack: pack,
              appearance: CreatorCatalog.defaultKidAppearance,
              direction: CreatorDirection.front,
              pose: CreatorPose.walk,
              showControls: false,
            ),
          ),
        );
        await tester.pump();
        for (var i = 0; i < 8; i++) {
          distinctWalkHashes.add(Object.hashAll(stage.currentPixels));
          await tester.pump(const Duration(milliseconds: 75));
        }
        expect(distinctWalkHashes.length, 8);
      },
    );
  });
}
