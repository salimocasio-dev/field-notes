import 'dart:convert';
import 'dart:io';

import 'package:feature_town/src/town_drawn_items.dart';
import 'package:feature_town/src/town_item_art.dart';
import 'package:feature_town/src/town_item_sprites.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repo_root.dart';

void main() {
  late TownWorldSpritePack pack;

  setUpAll(() {
    pack = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
  });

  String? sprite(String id, {List<String> tags = const []}) =>
      TownItemSprites.spriteFor(id, has: pack.contains, tags: tags);

  test('item_x finds prop_x, the English aliases find their stand-ins', () {
    expect(sprite('item_apple'), 'prop_apple');
    expect(sprite('item_chair'), 'prop_bistro_chair');
    expect(sprite('item_table'), 'prop_dining_table');
    expect(sprite('item_lamp'), 'prop_desk_lamp');
    expect(sprite('item_milk'), 'prop_milk_carton');
    expect(sprite('item_water'), 'prop_water_bottle');
    expect(sprite('item_juice'), 'prop_glass_juice');
    // a drinking glass is its own drawing, not the juice
    expect(sprite('item_drinking_glass'), isNull);
    expect(sprite('item_cup'), 'prop_mug');
    expect(sprite('item_egg'), 'prop_egg_carton');
    expect(sprite('item_rice'), 'prop_rice_bag');
    expect(sprite('item_coffee'), 'prop_coffee_bag');
    expect(sprite('item_tree'), 'ext_tree_shade');
    expect(sprite('item_dog'), 'ani_dog');
  });

  test(
    'nothing honest means null: no chicken, beans or plantain sprite exists',
    () {
      for (final id in const [
        'item_chicken',
        'item_beans',
        'item_plantain',
        'item_beer',
        'item_mofongo',
      ]) {
        expect(sprite(id), isNull, reason: id);
      }
      expect(sprite('item_nothing_at_all'), isNull);
      // a tag only helps when its sprite exists
      expect(sprite('item_soda_pop', tags: const ['drink']), 'prop_iced_drink');
      expect(
        TownItemSprites.spriteFor(
          'item_x',
          has: (_) => false,
          tags: const ['drink'],
        ),
        isNull,
      );
    },
  );

  test('every item the three packs show in a room maps to a sprite that exists, or to null', () {
    final root = repoRoot();
    final used = <String>{};
    for (final pack in const ['es', 'fr', 'ar']) {
      for (final f in Directory(
        '${root.path}/content/town/$pack/rooms',
      ).listSync()) {
        if (f is! File || !f.path.endsWith('.json')) continue;
        final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        for (final t in (j['touchAreas'] as List<dynamic>? ?? const [])) {
          final id = (t as Map<String, dynamic>)['itemId'] as String?;
          if (id != null) used.add(id);
        }
      }
    }
    expect(used.length, greaterThan(150));
    var mapped = 0;
    for (final id in used) {
      final s = sprite(id);
      if (s == null) continue;
      mapped++;
      expect(pack.contains(s), isTrue, reason: '$id -> $s');
    }
    expect(mapped, greaterThan(60));
  });

  test(
    'every hand-drawn item resolves to its drawing, even with its content tags',
    () {
      final root = repoRoot();
      final tagsOf = <String, Set<String>>{};
      for (final p in const ['es', 'fr', 'ar']) {
        final j = jsonDecode(
          File('${root.path}/content/town/$p/items.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        for (final it in (j['items'] as List<dynamic>)) {
          final m = it as Map<String, dynamic>;
          tagsOf
              .putIfAbsent(m['id'] as String, () => {})
              .addAll((m['tags'] as List<dynamic>? ?? const []).cast<String>());
        }
      }
      expect(TownDrawnItems.itemIds, isNotEmpty);
      final shadowed = <String>[];
      for (final id in TownDrawnItems.itemIds) {
        final art = TownItemArt.choose(
          id,
          has: pack.contains,
          tags: tagsOf[id] ?? const {'drink'},
        );
        if (art.kind != TownItemArtKind.drawn ||
            !identical(art.drawn, TownDrawnItems.forItem(id))) {
          shadowed.add('$id -> ${art.kind.name} ${art.spriteId ?? ''}');
        }
      }
      expect(shadowed, isEmpty);
    },
  );

  test('itemsFor lists each item once', () {
    for (final id in const ['prop_phone', 'prop_bread', 'prop_mug']) {
      final l = TownItemSprites.itemsFor(id);
      expect(l.toSet().length, l.length, reason: '$id: $l');
    }
    expect(TownItemSprites.itemsFor('prop_phone'), [
      'item_phone',
      'item_cell_phone',
    ]);
  });
}
