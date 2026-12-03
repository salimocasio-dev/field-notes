import 'package:coqui_pixel/coqui_pixel.dart' show Sprite;
import 'package:feature_town/src/town_drawn_items.dart';
import 'package:feature_town/src/town_frame_art.dart';
import 'package:feature_town/src/town_item_sprites.dart';

/// How an item is made visible in a room.
enum TownItemArtKind {
  /// A Meshy world sprite.
  meshy,

  /// A small hand-drawn pixel sprite.
  drawn,

  /// A part of the building: a hotspot on the real thing.
  hotspot,

  /// A small framed picture on the wall.
  frame,
}

/// What a touch area's item shows: [kind] and, for Meshy and drawn art, the sprite.
final class TownItemArtChoice {
  const TownItemArtChoice(this.kind, {this.spriteId, this.drawn});

  final TownItemArtKind kind;
  final String? spriteId;
  final Sprite? drawn;
}

abstract final class TownItemArt {
  /// Words for parts of a building or a place: tappable on the real thing.
  static const Set<String> architecture = {
    'house',
    'door',
    'window',
    'kitchen',
    'bedroom',
    'bathroom',
    'hallway',
    'stairs',
    'balcony',
    'carport',
    'kitchen_sink',
    'drawer',
    'shower',
    'building',
    'corner',
    'street',
    'apartment',
    'room',
    'wall',
    'roof',
    'garden',
    'yard',
    'porch',
    'floor',
    'ceiling',
    'sea',
    'sand',
    'beach',
    'park',
    'fort',
    'fort_wall',
    'bus_stop',
    'shop',
    'bank',
    'school',
    'hospital',
    'pharmacy',
    'restaurant',
    'post_office',
    'diner',
    'sky',
    'cloud',
    'wind',
    'wave',
  };

  static bool isArchitecture(String itemId) =>
      itemId.startsWith('item_') && architecture.contains(itemId.substring(5));

  /// The art for [itemId]: a Meshy sprite when the pack has one for it, else a hand-drawn sprite, else a hotspot for
  /// architecture, else a framed picture.
  static TownItemArtChoice choose(
    String itemId, {
    required bool Function(String) has,
    Iterable<String> tags = const [],
  }) {
    final s = TownItemSprites.spriteFor(itemId, has: has, tags: tags);
    if (s != null) return TownItemArtChoice(TownItemArtKind.meshy, spriteId: s);
    final d = TownDrawnItems.forItem(itemId);
    if (d != null) return TownItemArtChoice(TownItemArtKind.drawn, drawn: d);
    if (isArchitecture(itemId)) {
      return const TownItemArtChoice(TownItemArtKind.hotspot);
    }
    return TownItemArtChoice(
      TownItemArtKind.frame,
      drawn: TownFrameArt.forItem(itemId),
    );
  }

  /// A sprite id that can show [spriteId]'s items: the Meshy id and every item id that maps to it.
  static List<String> itemsFor(String spriteId, bool Function(String) has) =>
      TownItemSprites.itemsFor(spriteId);
}
