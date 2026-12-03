/// Maps an item id of the Town content packs to the id of the world sprite that shows it, or null when nothing
/// honest exists (never a wrong stand-in: no chicken, beans or plantain sprite exists, so they stay null).
abstract final class TownItemSprites {
  /// Item ids whose English name is not the sprite's name. Used over the `item_x` -> `prop_x` rule.
  static const Map<String, String?> _alias = {
    'item_chair': 'prop_bistro_chair',
    'item_table': 'prop_dining_table',
    'item_lamp': 'prop_desk_lamp',
    'item_milk': 'prop_milk_carton',
    'item_water': 'prop_water_bottle',
    'item_juice': 'prop_glass_juice',
    'item_drinking_glass': 'prop_glass_juice',
    'item_cup': 'prop_mug',
    'item_tea': 'prop_mug',
    'item_egg': 'prop_egg_carton',
    'item_rice': 'prop_rice_bag',
    'item_coffee': 'prop_coffee_bag',
    'item_tree': 'ext_tree_shade',
    'item_dog': 'ani_dog',
    'item_cat': 'ani_cat',
    'item_bird': 'ani_bird_tropical',
    'item_duck': 'ani_bird_tropical',
    'item_phone': 'prop_phone',
    'item_cell_phone': 'prop_phone',
    'item_computer': 'prop_laptop',
    'item_book': 'prop_folders',
    'item_paper': 'prop_clipboard',
    'item_flower': 'prop_houseplant',
    'item_music': 'prop_radio',
    'item_song': 'prop_radio',
    'item_clothes': 'prop_clothes_rack',
    'item_shirt': 'prop_shirt_stack',
    'item_shoes': 'prop_shoebox',
    'item_mirror': 'prop_mirror_stand',
    'item_pillow': 'prop_blanket_folded',
    'item_morning': 'prop_alarm_clock',
    'item_clock': 'prop_alarm_clock',
    'item_key': 'prop_keys',
    'item_money_pr': 'prop_cash_register',
    'item_baguette': 'prop_bread',
    'item_loaf': 'prop_bread',
    'item_croissant': 'prop_croissant_plate',
    'item_cake': 'prop_cake_slice',
    'item_can': 'prop_canned_food',
    'item_box': 'prop_moving_box',
    'item_soda': 'prop_iced_drink',
    'item_shaved_ice': 'prop_iced_drink',
    'item_soup': 'prop_soup_bowl',
    'item_pot': 'prop_cooking_pot',
    'item_fork': 'prop_cutlery',
    'item_spoon': 'prop_cutlery',
    'item_knife': 'prop_cutlery',
    'item_trash_can': 'prop_trash_bin',
    'item_gift': 'prop_gift_box',
    'item_bus': 'veh_bus',
    'item_car': 'veh_car_sedan',
    'item_bicycle': 'veh_bicycle',
    'item_park_bench': 'ext_park_bench',
    'item_menu': 'prop_menu_board',
    'item_utility_bill': 'prop_bills_mail',
    'item_electricity': 'prop_lightbulb',
    'item_soap': 'prop_toothbrush_soap',
    'item_tooth': 'prop_toothbrush_soap',
    'item_fish_animal': null,
    // the hand-drawn sprite is the honest one: a Meshy tag or stand-in must not shadow it
    'item_beer': null,
    'item_lemonade': null,
    'item_cloud_nine': null,
  };

  /// Generic categories, used last. A tag maps to a sprite only when every item with that tag can honestly use it.
  static const Map<String, String> _tag = {'drink': 'prop_iced_drink'};

  /// The sprite id for [itemId], or null. [has] says whether the sprite pack has an id; [tags] are the item's tags.
  static String? spriteFor(
    String itemId, {
    required bool Function(String spriteId) has,
    Iterable<String> tags = const [],
  }) {
    if (_alias.containsKey(itemId)) {
      final a = _alias[itemId];
      return a != null && has(a) ? a : null;
    }
    final bare = itemId.startsWith('item_') ? itemId.substring(5) : itemId;
    final direct = 'prop_$bare';
    if (has(direct)) return direct;
    if (!itemId.startsWith('item_')) {
      final viaAlias = _alias['item_$bare'];
      if (viaAlias != null && has(viaAlias)) return viaAlias;
    }
    for (final t in tags) {
      final s = _tag[t];
      if (s != null && has(s)) return s;
    }
    return null;
  }

  /// The sprite for a prop kind name (`bed`, `table`, `fan` ...), or null.
  static String? forKindName(String kind) => const {
    'bed': 'prop_bed',
    'table': 'prop_dining_table',
    'lamp': 'prop_desk_lamp',
    'bills': 'prop_bills_mail',
    'fridge': 'prop_fridge',
    'dishes': 'prop_dirty_dishes',
    'radio': 'prop_radio',
    'fan': 'prop_fan',
    'bread': 'prop_bread',
    'drink': 'prop_water_bottle',
    'foodBowl': 'prop_soup_bowl',
    'bench': 'ext_park_bench',
    'tree': 'ext_tree_shade',
    'flower': 'prop_houseplant',
    'fountain': 'ext_plaza_fountain',
    'cart': 'veh_food_cart',
    'umbrella': 'prop_umbrella_stand',
  }[kind];

  /// Every item id the map sends to [spriteId] (the `item_x` of a `prop_x` included).
  static List<String> itemsFor(String spriteId) {
    final out = <String>{};
    if (spriteId.startsWith('prop_')) out.add('item_${spriteId.substring(5)}');
    for (final e in _alias.entries) {
      if (e.value == spriteId) out.add(e.key);
    }
    return out.toList();
  }
}
