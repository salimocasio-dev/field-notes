import 'package:coqui_contracts/coqui_contracts.dart'
    show TownPoint, TownTimeBlock;
import 'package:coqui_pixel/coqui_pixel.dart' show TownObstacleRect;
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// One Meshy sprite standing in a room: [x] is its centre and [y] its bottom edge in picture px.
final class TownPlacement {
  const TownPlacement(
    this.spriteId,
    this.x,
    this.y, {
    this.facing = TownSpriteFacing.front,
    this.height,
    this.width,
    this.touchId,
    this.itemIds = const [],
    this.surface = 0,
    this.on,
    this.flag,
    this.animation,
    this.shadow = true,
    this.cut = true,
    this.glow = false,
    this.times,
    this.depthBias,
    this.crop,
    this.footprint,
    this.solid = true,
  });

  final String spriteId;
  final double x;
  final double y;
  final TownSpriteFacing facing;

  /// A size that replaces the catalogue's.
  final int? height;
  final int? width;

  /// The touch area this sprite belongs to, and the items it shows.
  final String? touchId;
  final List<String> itemIds;

  /// Px above the floor of the surface it rests on (0 on the floor).
  final double surface;

  /// The 3D part (a counter) it rests on: it is cut out together with it.
  final String? on;

  /// A dynamic flag that changes it, and a named animation (for later stories).
  final String? flag;
  final String? animation;

  /// A contact shadow under it.
  final bool shadow;

  /// Whether it is cut out as a foreground piece for y-sorting.
  final bool cut;

  /// The sprite itself gives light.
  final bool glow;

  /// Extra depth, to stand in front of a 3D part's face (goods inside a cooler).
  final double? depthBias;

  /// The time blocks it is there in (all when null).
  final Set<TownTimeBlock>? times;

  /// Shows only the columns from the first to the second fraction of the sprite's width (a sheet of cutlery shows a
  /// fork, a knife and a spoon as three things); scaled to [height].
  final (double, double)? crop;

  /// Optional solid floor footprint override relative to `(0, 0)` in kit pixels.
  final TownObstacleRect? footprint;

  /// Whether floor-standing placements block player/companion movement.
  final bool solid;
}

/// A real thing in the picture that is tappable but has no sprite of its own: a window, a door, a sink, the stairs.
final class TownHotspot {
  const TownHotspot(
    this.x,
    this.y,
    this.w,
    this.h,
    this.itemIds, {
    this.touchId,
  }) : doorwayId = null;

  /// A hotspot on one of the room's doorways (its rectangle is taken from the bake).
  const TownHotspot.door(String this.doorwayId, this.itemIds, {this.touchId})
    : x = 0,
      y = 0,
      w = 0,
      h = 0;

  final String? doorwayId;
  final double x, y, w, h;
  final List<String> itemIds;
  final String? touchId;
}

/// A place a loose item can stand: [y] is the sprite's bottom edge, [surface] the px above the floor it stands at.
final class TownSlot {
  const TownSlot(
    this.x,
    this.y, {
    this.surface = 0,
    this.on,
    this.only,
    this.maxH,
  });

  final double x, y, surface;
  final String? on;

  /// When set, only these items may take the place (a television on its stand).
  final Set<String>? only;

  /// The tallest a thing standing here may be, in px (a shelf's goods); taller sprites are scaled down to it.
  final int? maxH;
}

/// A place a small framed picture hangs on the back wall: [y] is its bottom edge, [hb] the wall height of that edge.
final class TownFrameSlot {
  const TownFrameSlot(this.x, this.hb, {this.only, this.y});

  final double x, hb;

  /// When set, only these items may hang here.
  final Set<String>? only;

  /// A picture that stands in front of something (a notice on a board) has its bottom edge at screen row [y].
  final double? y;
}

/// A room: its shape, its 3D shell and the sprites standing in it.
final class TownRoomSpec {
  const TownRoomSpec({
    required this.id,
    required this.shell,
    required this.placements,
    this.lights,
    this.overlay,
    this.y0 = 176,
    this.xl = 34,
    this.xr = 182,
    this.vpY = -260,
    this.topY = 52,
    this.hotspots = const [],
    this.spots = const {},
    this.floor,
    this.floorTop,
    this.slots = const [],
    this.frames = const [],
  });

  final String id;

  /// Builds the 3D shell into the kit (walls, floor, blocks), before the shell's shadows and edges.
  final void Function(TownRoomKit k) shell;

  /// Light pools and glows added after the light pass.
  final void Function(TownRoomKit k)? lights;

  /// Drawn after the sprites, before the light of the hour (a cooler's glass over its goods).
  final void Function(TownRoomKit k)? overlay;
  final List<TownPlacement> placements;
  final double y0, xl, xr, vpY, topY;

  /// Tappable real things, actor spots this room moves, the real floor (a polygon; derived from the walls when
  /// null, starting at [floorTop]), free places for loose items and for pictures.
  final List<TownHotspot> hotspots;

  /// An actor's spot; a null x keeps the layout's own x (the clerk stands where the content puts them).
  final Map<String, ({double? x, double y})> spots;
  final List<TownPoint>? floor;
  final double? floorTop;
  final List<TownSlot> slots;
  final List<TownFrameSlot> frames;

  /// The floor polygon, from the walls of the kit's geometry when the spec gives none.
  List<TownPoint> floorPolygon() {
    final given = floor;
    if (given != null) return given;
    final top = floorTop ?? y0 + 18;
    double lx(double y) => 108 + (xl - 108) * (y - vpY) / (y0 - vpY);
    double rx(double y) => 108 + (xr - 108) * (y - vpY) / (y0 - vpY);
    final bottom = 380.0;
    return [
      (x: lx(top).clamp(0.0, 216.0), y: top),
      (x: rx(top).clamp(0.0, 216.0), y: top),
      (x: rx(bottom).clamp(0.0, 216.0), y: bottom),
      (x: lx(bottom).clamp(0.0, 216.0), y: bottom),
    ];
  }
}
