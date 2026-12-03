import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repo_root.dart';

/// Ids that people in `content/town` use and the creator bundle does not hold
/// yet. It only shrinks: the follow-up story packs them and deletes them here.
const Set<String> _notYetPacked = {
  'body_coat_medical',
  'body_formal_suit',
  'body_formal_dress',
  'hair_ponytail',
  'acc_tote_bag',
  'acc_sunhat',
  'acc_glasses_rect',
  'acc_sunglasses',
  'acc_beanie',
  'acc_briefcase',
};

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
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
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

      final swatch = {
        for (final h in TownCharacterSwatches.hairColors) h.id: h.color,
      };
      final black = faceColours('hair_black');
      final blonde = faceColours('hair_blonde');
      expect(black, isNotEmpty);
      expect(blonde, isNotEmpty);
      expect(black, isNot(blonde));
      expect(black.length, greaterThan(1));
      for (final entry in {
        'hair_black': black,
        'hair_blonde': blonde,
      }.entries) {
        // slot 1 is the fixed outline; every other pixel is a hair-ramp shade
        final ramp = {
          pack.gears['acc_mustache']!.palette[1],
          ...CharacterCompositor.rampFromColor(swatch[entry.key]!),
        };
        expect(ramp.containsAll(entry.value), isTrue, reason: entry.key);
        expect(
          entry.value.difference({pack.gears['acc_mustache']!.palette[1]}),
          isNotEmpty,
        );
      }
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
}
