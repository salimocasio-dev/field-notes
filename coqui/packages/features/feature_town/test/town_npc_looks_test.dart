import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/character_face_styling.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';

/// Ids that people in `content/town` use and the creator bundle does not hold
/// yet. It only shrinks; only the animal (`ani_coqui`, drawn from the world
/// bundle) is outside the bundle, and it is skipped by name below.
const Set<String> _notYetPacked = {};

const String _animalBody = 'ani_coqui';

CharacterAppearance _look({
  String body = 'body_work_shirt',
  String hair = 'hair_side_part',
  String hairColor = 'hair_black',
  List<String> gear = const [],
}) => CharacterAppearance(
  sex: CharacterSex.male,
  bodyId: body,
  skinToneId: 'skin_tan',
  hairId: hair,
  hairColorId: hairColor,
  primaryColorId: 'shirt_teal',
  accentColorId: 'accent_navy',
  gearIds: gear,
);

Uint32List _compose(
  CreatorSpritePack pack,
  CharacterAppearance a,
  CreatorDirection d,
) => CharacterCompositor.compose(
  pack: pack,
  rawAppearance: a,
  direction: d,
  pose: CreatorPose.idle,
  frameIndex: 0,
);

/// Indices where [a] and [b] differ.
List<int> _diff(Uint32List a, Uint32List b) => [
  for (var i = 0; i < a.length; i++)
    if (a[i] != b[i]) i,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack pack;

  setUpAll(() {
    pack = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
  });

  group('face gear in the compositor', () {
    test(
      'mustache and beard draw in front, right and left, never from behind',
      () {
        for (final id in CreatorCatalog.npcFaceGearIds) {
          final plain = _look();
          final worn = _look(gear: [id]);
          for (final d in [
            CreatorDirection.front,
            CreatorDirection.right,
            CreatorDirection.left,
          ]) {
            expect(
              _diff(_compose(pack, plain, d), _compose(pack, worn, d)),
              isNotEmpty,
              reason: '$id $d',
            );
          }
          expect(
            _diff(
              _compose(pack, plain, CreatorDirection.back),
              _compose(pack, worn, CreatorDirection.back),
            ),
            isEmpty,
            reason: '$id back',
          );
        }
      },
    );

    test('they are drawn in the hair colour and follow hairColorId', () {
      Set<int> faceColours(String hairColor) {
        final plain = _compose(
          pack,
          _look(hairColor: hairColor),
          CreatorDirection.front,
        );
        final worn = _compose(
          pack,
          _look(hairColor: hairColor, gear: ['acc_mustache']),
          CreatorDirection.front,
        );
        return {for (final i in _diff(plain, worn)) worn[i]};
      }

      final black = faceColours('hair_black');
      final blonde = faceColours('hair_blonde');
      expect(black, isNotEmpty);
      expect(blonde, isNotEmpty);
      expect(black, isNot(blonde));
      expect(black.length, greaterThan(1));
      int meanLum(Set<int> cols) {
        var sum = 0;
        for (final c in cols) {
          sum += (c & 0xFF) + ((c >>> 8) & 0xFF) + ((c >>> 16) & 0xFF);
        }
        return sum ~/ cols.length;
      }

      expect(meanLum(blonde), greaterThan(meanLum(black)));
    });

    test('the mustache is drawn over the beard', () {
      final both = _compose(
        pack,
        _look(gear: ['acc_beard_short', 'acc_mustache']),
        CreatorDirection.front,
      );
      final mustacheFirstOrder = _compose(
        pack,
        _look(gear: ['acc_mustache', 'acc_beard_short']),
        CreatorDirection.front,
      );
      // the list order in the look never changes the picture
      expect(both, mustacheFirstOrder);
      final beardOnly = _compose(
        pack,
        _look(gear: ['acc_beard_short']),
        CreatorDirection.front,
      );
      expect(_diff(both, beardOnly), isNotEmpty);
    });
  });

  group('who may wear the apron, mustache and beard', () {
    final npcLook = _look(
      body: 'body_apron',
      gear: ['acc_mustache', 'acc_beard_short', 'acc_cap'],
    );

    test('normalizing without a level keeps them (Town people)', () {
      final n = CreatorCatalog.normalizeAppearance(npcLook);
      expect(n.bodyId, 'body_apron');
      expect(n.gearIds, ['acc_cap', 'acc_beard_short', 'acc_mustache']);
    });

    test('normalizing with a level drops them', () {
      final kid = CreatorCatalog.normalizeAppearance(
        npcLook,
        learnerLevel: CefrLevel.a1,
      );
      expect(kid.bodyId, 'body_child');
      expect(kid.gearIds, ['acc_cap']);
      final adult = CreatorCatalog.normalizeAppearance(
        npcLook,
        learnerLevel: CefrLevel.a2,
      );
      expect(adult.bodyId, 'body_casual_tee');
      expect(adult.gearIds, ['acc_cap']);
    });

    test('the player look without a level drops them too', () {
      final p = CreatorCatalog.normalizePlayerAppearance(npcLook);
      expect(CreatorCatalog.npcBodyIds, isNot(contains(p.bodyId)));
      expect(p.gearIds, ['acc_cap']);
      expect(
        CreatorCatalog.normalizePlayerAppearance(
          CreatorCatalog.defaultKidAppearance.copyWith(bodyId: 'body_toddler'),
        ).bodyId,
        'body_toddler',
      );
    });

    test('the creator never lists them', () {
      final listed = {
        for (final o in [...CreatorCatalog.allBodies, ...CreatorCatalog.gear])
          o.id,
      };
      expect(listed.intersection(CreatorCatalog.npcBodyIds), isEmpty);
      expect(
        listed.intersection(CreatorCatalog.npcFaceGearIds.toSet()),
        isEmpty,
      );
      for (final level in CefrLevel.values) {
        expect({
          for (final o in CreatorCatalog.bodiesForLevel(level)) o.id,
        }, isNot(contains('body_apron')));
      }
    });

    test(
      'a saved game with them draws and saves the player without them',
      () async {
        final store = FakeKeyValueStore();
        final saved = await TownSaveStore.persistAppearance(
          store: store,
          appearance: npcLook,
          clock: FakeClock(),
        );
        expect(saved.appearance.bodyId, isNot('body_apron'));
        expect(saved.appearance.gearIds, ['acc_cap']);
        expect(
          TownSaveStore.read(store)!.appearance.gearIds,
          isNot(contains('acc_mustache')),
        );

        // the player is drawn through composeCharacter, which never shows them
        for (final d in CreatorDirection.values) {
          expect(
            TownRoomArt.composeCharacter(
              spritePack: pack,
              appearance: npcLook,
              direction: d,
              pose: CreatorPose.idle,
              frameIndex: 0,
            ),
            isNot(_compose(pack, npcLook, d)),
            reason: 'player draw differs from the NPC draw $d',
          );
        }
      },
    );
  });

  group('body_toddler', () {
    test('is offered to the kid only', () {
      expect(
        CreatorCatalog.bodiesForLevel(CefrLevel.a1).map((o) => o.id),
        contains('body_toddler'),
      );
      expect(CreatorCatalog.kidBodies.length, 5);
      expect(CreatorCatalog.kidBodies.last.id, 'body_toddler');
      expect(CreatorCatalog.kidBodies.last.label, TownWording.bodyToddler);
      for (final level in [CefrLevel.a2, CefrLevel.b1, CefrLevel.b2]) {
        expect(
          CreatorCatalog.bodiesForLevel(level).map((o) => o.id),
          isNot(contains('body_toddler')),
        );
        expect(
          CreatorCatalog.normalizeAppearance(
            CreatorCatalog.defaultKidAppearance.copyWith(
              bodyId: 'body_toddler',
            ),
            learnerLevel: level,
          ).bodyId,
          'body_casual_tee',
        );
      }
      expect(CreatorCatalog.isKidBodyId('body_toddler'), isTrue);
      expect(CreatorCatalog.isAdultBodyId('body_toddler'), isFalse);
      expect(CreatorCatalog.isAdultBodyId('body_apron'), isFalse);
    });

    test('becomes the tee as an adult', () {
      final adult = CreatorCatalog.transitionKidToAdultAppearance(
        CreatorCatalog.defaultKidAppearance.copyWith(bodyId: 'body_toddler'),
      );
      expect(adult.bodyId, 'body_casual_tee');
    });

    for (final size in const [Size(390, 844), Size(844, 360)]) {
      testWidgets('the picker shows 5 kid outfits at $size without overflow', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final services = fakeServices(
          townEngine: FakeTownEngine(),
          townPack: FakeTownPack(),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size),
              child: Scaffold(
                body: CharacterCreatorScreen(
                  services: services,
                  spritePack: pack,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        for (final o in CreatorCatalog.kidBodies) {
          final f = find.byKey(CharacterPartPicker.optionKey(o.id));
          await tester.ensureVisible(f);
          await tester.pump();
          expect(f, findsOneWidget, reason: o.id);
        }
        expect(
          find.byKey(CharacterPartPicker.optionKey('body_apron')),
          findsNothing,
        );
        expect(find.text(TownWording.bodyToddler), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('everybody in content/town is in the creator bundle', () {
    final root = repoRoot();

    List<Map<String, dynamic>> people(String lang) {
      final json = jsonDecode(
        File('${root.path}/content/town/$lang/npcs.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      return [
        for (final n in json['npcs'] as List<dynamic>)
          n as Map<String, dynamic>,
      ];
    }

    bool isAnimal(Map<String, dynamic> a) =>
        a['bodyId'] == _animalBody && a['hairId'] == 'none';

    Set<String> idsOf(Map<String, dynamic> a) => {
      a['bodyId'] as String,
      a['hairId'] as String,
      for (final g in (a['gearIds'] as List<dynamic>? ?? const [])) g as String,
    };

    bool packed(String id) =>
        pack.bodies.containsKey(id) ||
        pack.hairs.containsKey(id) ||
        pack.gears.containsKey(id);

    test('only the known ids are missing, and the set only shrinks', () {
      final missing = <String>{};
      for (final lang in const ['es', 'fr', 'ar']) {
        for (final n in people(lang)) {
          final a = n['appearance'] as Map<String, dynamic>;
          if (isAnimal(a)) continue;
          for (final id in idsOf(a)) {
            if (!packed(id)) missing.add(id);
          }
        }
      }
      expect(
        missing.difference(_notYetPacked),
        isEmpty,
        reason: 'ids that fall back to a child or are dropped',
      );
      expect(
        _notYetPacked.where(packed),
        isEmpty,
        reason: 'remove ids from _notYetPacked once they are packed',
      );
      expect(missing, _notYetPacked);
    });

    test('the shopkeepers compose with the apron, not the child body', () {
      final wanted = {
        'es': ['colmado_clerk', 'fonda_cook', 'fonda_mesera'],
        'fr': ['epicier'],
        'ar': ['baqqal'],
      };
      CharacterAppearance neutral(CharacterAppearance a) =>
          a.copyWith(hairId: 'hair_short_messy', gearIds: const []);
      for (final e in wanted.entries) {
        final byId = {for (final n in people(e.key)) n['id'] as String: n};
        for (final id in e.value) {
          final raw = CharacterAppearance.fromJson(
            byId[id]!['appearance'] as Map<String, dynamic>,
          );
          expect(raw.bodyId, 'body_apron', reason: id);
          final composed = _compose(pack, neutral(raw), CreatorDirection.front);
          expect(
            composed,
            _compose(
              pack,
              neutral(raw.copyWith(bodyId: 'body_apron')),
              CreatorDirection.front,
            ),
            reason: id,
          );
          expect(
            composed,
            isNot(
              _compose(
                pack,
                neutral(raw.copyWith(bodyId: 'body_child')),
                CreatorDirection.front,
              ),
            ),
            reason: '$id must not draw as a child',
          );
        }
      }
    });
  });

  group('gear by mount', () {
    CharacterAppearance look({
      List<String> gear = const [],
      String hair = 'hair_side_part',
      String accent = 'accent_navy',
    }) => _look(
      body: 'body_formal_suit',
      hair: hair,
      gear: gear,
    ).copyWith(accentColorId: accent);

    Uint32List walk(
      CharacterAppearance a,
      CreatorDirection d,
      int frame, [
      CreatorSpritePack? p,
    ]) => CharacterCompositor.compose(
      pack: p ?? pack,
      rawAppearance: a,
      direction: d,
      pose: CreatorPose.walk,
      frameIndex: frame,
    );

    test('the new mounts are read from the bundle', () {
      expect(pack.gears['acc_sunhat']!.mount, CreatorGearMount.hat);
      expect(pack.gears['acc_beanie']!.mount, CreatorGearMount.hat);
      expect(pack.gears['acc_tote_bag']!.mount, CreatorGearMount.hand);
      expect(pack.gears['acc_briefcase']!.mount, CreatorGearMount.hand);
      expect(pack.gears['acc_glasses_rect']!.mount, CreatorGearMount.head);
      expect(pack.gears['acc_sunglasses']!.mount, CreatorGearMount.head);
      final frame = pack.bodies['body_child']!.framesFor(
        CreatorPose.walk,
        CreatorDirection.front,
      );
      for (final c in frame) {
        expect(c.handX, isNotNull);
        expect(c.handY, isNotNull);
      }
      for (final g in pack.gears.values) {
        for (final c in g.directions.values) {
          expect(c.handX, isNull, reason: g.id);
        }
      }
    });

    test('glasses and sunglasses draw in three views, never from behind', () {
      for (final id in CreatorCatalog.npcGlassesIds) {
        for (final d in CreatorDirection.values) {
          final changed = _diff(
            _compose(pack, look(), d),
            _compose(pack, look(gear: [id]), d),
          );
          expect(changed.isEmpty, d == CreatorDirection.back, reason: '$id $d');
        }
      }
    });

    test('hats draw in every view, in the accent colour', () {
      for (final id in CreatorCatalog.npcHatIds) {
        for (final d in CreatorDirection.values) {
          Set<int> hatColours(String accent) {
            final plain = _compose(pack, look(accent: accent), d);
            final worn = _compose(pack, look(gear: [id], accent: accent), d);
            return {for (final i in _diff(plain, worn)) worn[i]};
          }

          final navy = hatColours('accent_navy');
          expect(navy, isNotEmpty, reason: '$id $d');
          expect(hatColours('accent_plum'), isNot(navy), reason: '$id $d');
        }
      }
    });

    test('a hat clips the crown hair like the cap does', () {
      for (final id in [...CreatorCatalog.npcHatIds, 'acc_cap']) {
        final body = pack.bodies['body_formal_suit']!;
        final frame = body.framesFor(
          CreatorPose.idle,
          CreatorDirection.front,
        )[0];
        final face = faceMetricsForCell(
          frame,
          body.palette,
          pack.cellWidth,
          pack.cellHeight,
          direction: CharacterDirection8.front,
        );
        final clipY = pack.isAngled
            ? (face.headTopY + 0.50 * (face.eyeY - face.headTopY)).round()
            : CharacterCompositor.capCrownClipY(
                frame,
                cellHeight: pack.cellHeight,
              );
        Uint32List top(String hair, List<String> gear) =>
            Uint32List.sublistView(
              _compose(
                pack,
                look(hair: hair, gear: gear),
                CreatorDirection.front,
              ),
              0,
              clipY * pack.cellWidth,
            );
        // with the hat, no hair shows above the clip row: two hairstyles agree
        expect(top('hair_curly_afro', [id]), top('hair_bob', [id]), reason: id);
        // without it they differ there
        expect(
          top('hair_curly_afro', const []),
          isNot(top('hair_bob', const [])),
          reason: id,
        );
      }
    });

    test('hand gear draws in every view and hides behind the body on the left', () {
      for (final id in CreatorCatalog.npcHandGearIds) {
        for (final d in CreatorDirection.values) {
          final plain = _compose(pack, look(), d);
          final worn = _compose(pack, look(gear: [id]), d);
          final changed = _diff(plain, worn);
          final overBody = [
            for (final i in changed)
              if ((plain[i] >>> 24) == 255) i,
          ];
          if (d == CreatorDirection.left) {
            // the right hand is on the far side: the body covers what it holds
            expect(overBody, isEmpty, reason: '$id left is behind the body');
          } else {
            expect(changed, isNotEmpty, reason: '$id $d');
            expect(overBody, isNotEmpty, reason: '$id $d is in front');
          }
        }
      }
    });

    test('the bag follows the hand through the walk frames', () {
      for (final id in CreatorCatalog.npcHandGearIds) {
        final frames = pack.bodies['body_formal_suit']!.framesFor(
          CreatorPose.walk,
          CreatorDirection.front,
        );
        var lo = 0, hi = 0;
        for (var i = 0; i < frames.length; i++) {
          if (frames[i].handY! < frames[lo].handY!) lo = i;
          if (frames[i].handY! > frames[hi].handY!) hi = i;
        }
        final dy = frames[hi].handY! - frames[lo].handY!;
        expect(dy, greaterThan(1), reason: 'the hand moves in the walk');
        double meanY(int f) {
          final plain = walk(look(), CreatorDirection.front, f);
          final worn = walk(look(gear: [id]), CreatorDirection.front, f);
          final ch = _diff(plain, worn);
          expect(ch, isNotEmpty);
          return ch.map((i) => i ~/ pack.cellWidth).reduce((a, b) => a + b) /
              ch.length;
        }

        expect(meanY(hi) - meanY(lo), closeTo(dy, 2.5), reason: id);
      }
    });

    test('a bundle without hands loads and draws no hand gear', () {
      final manifest = jsonDecode(
        File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      void strip(Object? n) {
        if (n is Map<String, dynamic>) {
          n.remove('handX');
          n.remove('handY');
          n.values.forEach(strip);
        } else if (n is List) {
          n.forEach(strip);
        }
      }

      strip(manifest);
      final old = CreatorSpritePack.decode(
        jsonEncode(manifest),
        File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
      );
      for (final c in old.bodies['body_child']!.idleFrames.values.expand(
        (e) => e,
      )) {
        expect(c.handX, isNull);
      }
      for (final id in CreatorCatalog.npcHandGearIds) {
        for (final d in CreatorDirection.values) {
          expect(
            _compose(old, look(gear: [id]), d),
            _compose(old, look(), d),
            reason: '$id $d',
          );
        }
      }
      // other gear still draws
      expect(
        _compose(old, look(gear: ['acc_sunhat']), CreatorDirection.front),
        isNot(_compose(old, look(), CreatorDirection.front)),
      );
    });

    test('gear never reaches the left or right cell edge', () {
      final all = <CharacterAppearance>[];
      for (final lang in const ['es', 'fr', 'ar']) {
        final json = jsonDecode(
          File('${repoRoot().path}/content/town/$lang/npcs.json')
              .readAsStringSync(),
        ) as Map<String, dynamic>;
        for (final n in json['npcs'] as List<dynamic>) {
          final a = CharacterAppearance.fromJson(
            (n as Map<String, dynamic>)['appearance'] as Map<String, dynamic>,
          );
          // the animal is not in this bundle; the backpack (not new) is wide
          if (a.bodyId.startsWith('ani_') ||
              a.gearIds.contains('acc_backpack')) {
            continue;
          }
          all.add(a);
        }
      }
      for (final a in all) {
        final body = pack.bodies[a.bodyId] ?? pack.bodies.values.first;
        for (final d in CreatorDirection.values) {
          for (final pose in CreatorPose.values) {
            final frameCount = body.frameCountFor(pose);
            for (var f = 0; f < frameCount; f++) {
              final px = CharacterCompositor.compose(
                pack: pack,
                rawAppearance: a,
                direction: d,
                pose: pose,
                frameIndex: f,
              );
              final bare = CharacterCompositor.compose(
                pack: pack,
                rawAppearance: a.copyWith(gearIds: const []),
                direction: d,
                pose: pose,
                frameIndex: f,
              );
              // the gear adds nothing on the outermost columns
              for (var y = 0; y < pack.cellHeight; y++) {
                expect(
                  [
                    px[y * pack.cellWidth],
                    px[y * pack.cellWidth + pack.cellWidth - 1],
                  ],
                  [
                    bare[y * pack.cellWidth],
                    bare[y * pack.cellWidth + pack.cellWidth - 1],
                  ],
                  reason: '${a.bodyId} ${a.gearIds} $d $pose side row $y',
                );
              }
            }
          }
        }
      }
    });

    test('the coqui mascot is a frog from the world bundle, not a person', () {
      final world = TownWorldSpritePack.decode(
        File('assets/town_world_smooth_angled_manifest.json')
            .readAsStringSync(),
        File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
      );
      expect(world.contains(_animalBody), isTrue);
      expect(pack.bodies.containsKey(_animalBody), isFalse);
    });
  });

  group('the player never gets any NPC-only piece', () {
    final everything = _look(
      body: 'body_formal_suit',
      hair: 'hair_ponytail',
      gear: [...CreatorCatalog.npcGearIds, 'acc_cap'],
    );

    test('through the creator, a level change and a saved game', () async {
      for (final level in [CefrLevel.a1, CefrLevel.a2, CefrLevel.b1]) {
        final n = CreatorCatalog.normalizeAppearance(
          everything,
          learnerLevel: level,
        );
        expect(CreatorCatalog.npcBodyIds, isNot(contains(n.bodyId)));
        expect(CreatorCatalog.npcHairIds, isNot(contains(n.hairId)));
        expect(n.hairId, CreatorCatalog.defaultAppearance.hairId);
        expect(n.gearIds, ['acc_cap']);
      }
      for (final body in CreatorCatalog.npcBodyIds) {
        final adult = CreatorCatalog.transitionKidToAdultAppearance(
          everything.copyWith(bodyId: body),
        );
        expect(CreatorCatalog.npcBodyIds, isNot(contains(adult.bodyId)));
        expect(adult.hairId, isNot('hair_ponytail'));
        expect(adult.gearIds, ['acc_cap']);
      }
      final p = CreatorCatalog.normalizePlayerAppearance(everything);
      expect(p.bodyId, 'body_casual_tee');
      expect(p.hairId, 'hair_short_messy');
      expect(p.gearIds, ['acc_cap']);

      final store = FakeKeyValueStore();
      final saved = await TownSaveStore.persistAppearance(
        store: store,
        appearance: everything,
        clock: FakeClock(),
      );
      expect(saved.appearance.gearIds, ['acc_cap']);
      expect(saved.appearance.hairId, 'hair_short_messy');
      expect(
        CreatorCatalog.npcBodyIds,
        isNot(contains(TownSaveStore.read(store)!.appearance.bodyId)),
      );

      // drawing the player from an old save that still holds them
      for (final d in CreatorDirection.values) {
        expect(
          TownRoomArt.composeCharacter(
            spritePack: pack,
            appearance: everything,
            direction: d,
            pose: CreatorPose.idle,
            frameIndex: 0,
          ),
          TownRoomArt.composeCharacter(
            spritePack: pack,
            appearance: p,
            direction: d,
            pose: CreatorPose.idle,
            frameIndex: 0,
          ),
          reason: '$d',
        );
      }
    });

    test('the creator never lists any of them', () {
      final listed = {
        for (final o in [
          ...CreatorCatalog.allBodies,
          ...CreatorCatalog.hairStyles,
          ...CreatorCatalog.gear,
        ])
          o.id,
      };
      expect(
        listed.intersection({
          ...CreatorCatalog.npcBodyIds,
          ...CreatorCatalog.npcHairIds,
          ...CreatorCatalog.npcGearIds,
        }),
        isEmpty,
      );
    });
  });
}
