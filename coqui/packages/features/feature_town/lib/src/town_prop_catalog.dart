import 'package:feature_town/src/town_floor_navigation.dart'
    show TownObstacleRect;
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// The size a sprite is shown at: the opaque bbox height or width in picture pixels. Both null: native size.
final class TownSpriteSize {
  const TownSpriteSize.tall(int this.height) : width = null;
  const TownSpriteSize.wide(int this.width) : height = null;
  const TownSpriteSize.native() : height = null, width = null;

  final int? height;
  final int? width;
}

/// One world scale for every prop. Every baked cell fills 44 px whatever the object is (an apple is as tall as a
/// fridge), so each sprite id has its own display size here, in picture pixels, of the opaque bbox. An adult
/// character is about 60 px tall.
abstract final class TownPropCatalog {
  static const Map<String, TownSpriteSize> _sizes = {
    // furniture and big things
    'prop_fridge': TownSpriteSize.tall(58),
    'prop_stove': TownSpriteSize.tall(42),
    'prop_sofa': TownSpriteSize.wide(70),
    'prop_dining_table': TownSpriteSize.wide(54),
    'prop_bistro_chair': TownSpriteSize.tall(36),
    'prop_office_chair': TownSpriteSize.tall(36),
    'prop_fan': TownSpriteSize.tall(34),
    'prop_houseplant': TownSpriteSize.tall(30),
    'prop_clothes_rack': TownSpriteSize.wide(42),
    'prop_mirror_stand': TownSpriteSize.tall(42),
    'prop_trash_bin': TownSpriteSize.tall(26),
    'prop_mop': TownSpriteSize.tall(36),
    'prop_broom': TownSpriteSize.tall(38),
    'prop_bucket': TownSpriteSize.tall(18),
    'prop_umbrella_stand': TownSpriteSize.tall(25),
    'prop_mailbox': TownSpriteSize.tall(36),
    'prop_moving_box': TownSpriteSize.tall(26),
    'prop_suitcase': TownSpriteSize.tall(28),
    'prop_menu_board': TownSpriteSize.tall(26),
    'prop_cash_register': TownSpriteSize.wide(26),
    'prop_pastry_case': TownSpriteSize.wide(32),
    'prop_for_sale_sign': TownSpriteSize.tall(30),
    'prop_espresso_machine': TownSpriteSize.tall(22),
    // small things
    'prop_desk_lamp': TownSpriteSize.tall(22),
    'prop_radio': TownSpriteSize.wide(20),
    'prop_laptop': TownSpriteSize.wide(20),
    'prop_phone': TownSpriteSize.tall(12),
    'prop_folders': TownSpriteSize.wide(16),
    'prop_clipboard': TownSpriteSize.tall(18),
    'prop_alarm_clock': TownSpriteSize.tall(13),
    'prop_lightbulb': TownSpriteSize.tall(14),
    'prop_shirt_stack': TownSpriteSize.wide(20),
    'prop_shoebox': TownSpriteSize.wide(18),
    'prop_blanket_folded': TownSpriteSize.wide(22),
    'prop_tissue_box': TownSpriteSize.wide(14),
    'prop_toothbrush_soap': TownSpriteSize.wide(14),
    'prop_keys': TownSpriteSize.wide(13),
    'prop_bills_mail': TownSpriteSize.wide(17),
    'prop_dirty_dishes': TownSpriteSize.wide(20),
    'prop_paper_grocery_bag': TownSpriteSize.tall(20),
    'prop_cooking_pot': TownSpriteSize.wide(20),
    'prop_frying_pan': TownSpriteSize.wide(20),
    'prop_plate': TownSpriteSize.wide(16),
    'prop_mug': TownSpriteSize.wide(12),
    'prop_cutlery': TownSpriteSize.wide(14),
    'prop_soup_bowl': TownSpriteSize.wide(15),
    'prop_serving_tray': TownSpriteSize.wide(20),
    'prop_bandage_box': TownSpriteSize.wide(14),
    'prop_gift_box': TownSpriteSize.tall(16),
    'prop_hammer': TownSpriteSize.tall(14),
    'prop_screwdriver': TownSpriteSize.tall(14),
    'prop_wrench': TownSpriteSize.wide(16),
    'prop_toolbox': TownSpriteSize.wide(22),
    'prop_padlock': TownSpriteSize.tall(12),
    'prop_paint_can': TownSpriteSize.tall(14),
    'prop_medicine_bottle': TownSpriteSize.tall(14),
    'prop_thermometer': TownSpriteSize.wide(16),
    'prop_wedding_cake': TownSpriteSize.tall(24),
    // food and drink
    'prop_apple': TownSpriteSize.tall(15),
    'prop_avocado': TownSpriteSize.tall(16),
    'prop_banana': TownSpriteSize.wide(17),
    'prop_orange': TownSpriteSize.tall(15),
    'prop_tomato': TownSpriteSize.tall(15),
    'prop_onion': TownSpriteSize.tall(15),
    'prop_bread': TownSpriteSize.wide(19),
    'prop_butter': TownSpriteSize.wide(15),
    'prop_cheese': TownSpriteSize.wide(15),
    'prop_cake_slice': TownSpriteSize.wide(16),
    'prop_croissant_plate': TownSpriteSize.wide(19),
    'prop_egg_carton': TownSpriteSize.wide(17),
    'prop_rice_bag': TownSpriteSize.tall(20),
    'prop_coffee_bag': TownSpriteSize.tall(16),
    'prop_canned_food': TownSpriteSize.tall(14),
    'prop_milk_carton': TownSpriteSize.tall(17),
    'prop_water_bottle': TownSpriteSize.tall(17),
    'prop_glass_juice': TownSpriteSize.tall(16),
    'prop_iced_drink': TownSpriteSize.tall(17),
    'prop_coffee_cup_takeaway': TownSpriteSize.tall(16),
    // animals
    'ani_coqui': TownSpriteSize.native(),
    'ani_dog': TownSpriteSize.tall(30),
    'ani_cat': TownSpriteSize.tall(25),
    'ani_bird_pigeon': TownSpriteSize.tall(17),
    'ani_bird_tropical': TownSpriteSize.tall(19),
    // outside
    'ext_tree_shade': TownSpriteSize.tall(92),
    'ext_plaza_fountain': TownSpriteSize.wide(84),
    'ext_park_bench': TownSpriteSize.wide(56),
    'ext_sidewalk_planter': TownSpriteSize.wide(36),
    'ext_street_lamp': TownSpriteSize.tall(92),
    'ext_apartment_home': TownSpriteSize.wide(84),
    'ext_corner_shop': TownSpriteSize.wide(90),
    'ext_street_set': TownSpriteSize.wide(100),
    'veh_food_cart': TownSpriteSize.tall(78),
    'veh_car_sedan': TownSpriteSize.wide(100),
    'veh_bus': TownSpriteSize.wide(110),
    'veh_delivery_van': TownSpriteSize.wide(96),
    'veh_bicycle': TownSpriteSize.wide(50),
    'veh_moto_red': TownSpriteSize.wide(56),
    'veh_moto_smooth': TownSpriteSize.wide(56),
  };

  /// The ids with a size entry.
  static Iterable<String> get ids => _sizes.keys;

  /// A bed is shown by its side along a wall (w74) or from the front (w42).
  static TownSpriteSize sizeOf(
    String id, [
    TownSpriteFacing facing = TownSpriteFacing.front,
  ]) {
    if (id == 'prop_bed') {
      return facing == TownSpriteFacing.front || facing == TownSpriteFacing.back
          ? const TownSpriteSize.wide(42)
          : const TownSpriteSize.wide(74);
    }
    return _sizes[id] ?? const TownSpriteSize.tall(16);
  }

  /// True for a sprite with an explicit size.
  static bool has(String id) => id == 'prop_bed' || _sizes.containsKey(id);

  /// Default solid footprint for a floor-standing [spriteId] relative to its
  /// bottom-centre anchor `(0, 0)` in 216x384 kit pixels, or `null` when
  /// non-blocking.
  static TownObstacleRect? defaultFootprint(
    String spriteId, {
    int? width,
    int? height,
  }) {
    TownObstacleRect box(double halfW, double top) => TownObstacleRect(
      left: -halfW,
      top: top,
      right: halfW,
      bottom: 0.0,
      id: spriteId,
    );

    return switch (spriteId) {
      'prop_bed' => box(
        ((width ?? 86) * 0.43).clamp(18.0, 44.0).toDouble(),
        -22.0,
      ),
      'prop_sofa' => box(
        ((width ?? 70) * 0.43).clamp(16.0, 36.0).toDouble(),
        -12.0,
      ),
      'prop_dining_table' => box(
        ((width ?? 54) * 0.42).clamp(14.0, 34.0).toDouble(),
        -16.0,
      ),
      'prop_bistro_chair' || 'prop_office_chair' => box(9.0, -9.0),
      'prop_fridge' => box(12.0, -12.0),
      'prop_stove' => box(13.0, -12.0),
      'prop_clothes_rack' => box(
        ((width ?? 42) * 0.38).clamp(12.0, 20.0).toDouble(),
        -10.0,
      ),
      'prop_mirror_stand' => box(9.0, -8.0),
      'prop_fan' => box(7.0, -8.0),
      'prop_houseplant' => box(8.0, -8.0),
      'prop_trash_bin' => box(7.0, -8.0),
      'prop_umbrella_stand' => box(6.0, -7.0),
      'prop_mailbox' => box(7.0, -8.0),
      'prop_moving_box' => box(10.0, -9.0),
      'prop_suitcase' => box(10.0, -8.0),
      'prop_menu_board' || 'prop_for_sale_sign' => box(8.0, -8.0),
      'ext_park_bench' => box(
        ((width ?? 56) * 0.42).clamp(16.0, 28.0).toDouble(),
        -12.0,
      ),
      'ext_plaza_fountain' => box(
        ((width ?? 84) * 0.40).clamp(24.0, 38.0).toDouble(),
        -20.0,
      ),
      'ext_sidewalk_planter' => box(
        ((width ?? 36) * 0.40).clamp(10.0, 18.0).toDouble(),
        -10.0,
      ),
      'ext_street_lamp' => box(6.0, -7.0),
      'ext_tree_shade' => box(10.0, -10.0),
      'veh_food_cart' => box(20.0, -14.0),
      'veh_car_sedan' => box(
        ((width ?? 100) * 0.42).clamp(28.0, 44.0).toDouble(),
        -20.0,
      ),
      'veh_bus' || 'veh_delivery_van' => box(
        ((width ?? 100) * 0.42).clamp(30.0, 48.0).toDouble(),
        -22.0,
      ),
      'veh_bicycle' || 'veh_moto_red' || 'veh_moto_smooth' => box(
        ((width ?? 54) * 0.38).clamp(14.0, 24.0).toDouble(),
        -10.0,
      ),
      _ => null,
    };
  }
}
