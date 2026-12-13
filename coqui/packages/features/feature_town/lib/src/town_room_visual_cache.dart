import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_point_pack.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// Shared cache of pre-baked [TownRoomVisualBundle]s keyed by building and room
/// ID so street/drive travel can bake target interiors before arrival.
class TownRoomVisualCache {
  final Map<
    String,
    ({
      TownRoomVisualBundle bundle,
      bool isHomeBuilding,
      bool hasWorld,
      bool hasPointPack,
      bool hasAngledPropPack,
    })
  >
  _entries = {};
  TownPack? _pack;
  int _buildCount = 0;
  int _cacheHitCount = 0;
  int? _lastBakeDurationMicros;

  /// Number of [TownRoomVisualBundle.build] calls performed by this cache.
  int get buildCount => _buildCount;

  /// Number of cache hits served without re-baking.
  int get cacheHitCount => _cacheHitCount;

  /// Duration in microseconds of the most recent bake, or `null` if none yet.
  int? get lastBakeDurationMicros => _lastBakeDurationMicros;

  /// Canonical home-building classifier shared by map pre-baking and
  /// [TownRoomScreen] so cached bundles always match room entry.
  static bool isHomeBuildingFor(TownPack pack, String buildingId) {
    final building = pack.layout.buildingById(buildingId);
    final room = resolveRoomLayout(pack, buildingId);
    final looksLikeShop =
        room != null &&
        (room.spots.containsKey('clerk') || room.spots.containsKey('counter'));
    if (buildingId == 'home') return true;
    if (looksLikeShop) return false;
    if (building?.primaryArea == NeedArea.tired) return true;
    if (buildingId == 'family_house') return true;
    return pack.layout.buildings.isNotEmpty &&
        buildingId == pack.layout.buildings.first.id;
  }

  /// Resolves the [TownRoomLayout] for [buildingId] and optional [roomId].
  static TownRoomLayout? resolveRoomLayout(
    TownPack pack,
    String buildingId, {
    String? roomId,
  }) {
    final building = pack.layout.buildingById(buildingId);
    final targetRoomId = roomId ?? building?.entryRoomId;
    if (targetRoomId != null && pack.rooms.containsKey(targetRoomId)) {
      return pack.rooms[targetRoomId];
    }
    for (final room in pack.rooms.values) {
      if (room.buildingId == buildingId) return room;
    }
    return null;
  }

  static String _key(String buildingId, String roomId) => '$buildingId:$roomId';

  void _syncPack(TownPack pack) {
    if (!identical(_pack, pack)) {
      _entries.clear();
      _pack = pack;
    }
  }

  /// Whether a baked bundle for `([buildingId], [roomId])` is currently cached.
  bool hasBaked(String buildingId, String roomId, {TownPack? pack}) {
    if (pack != null && !identical(_pack, pack)) {
      return false;
    }
    return _entries.containsKey(_key(buildingId, roomId));
  }

  /// Pre-bakes and caches the bundle for [layout] if not already cached.
  TownRoomVisualBundle prebake({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
    TownWorldSpritePack? worldSprites,
    TownPointPack? pointPack,
    TownAngledPropPack? angledPropPack,
    TownTimeBlock? block,
  }) => getOrBuild(
    layout: layout,
    pack: pack,
    isHomeBuilding: isHomeBuilding,
    worldSprites: worldSprites,
    pointPack: pointPack,
    angledPropPack: angledPropPack,
    block: block,
  );

  /// Returns the cached bundle for [layout] or builds and caches it now.
  ///
  /// The key holds whether the Meshy world sprites, 3D point pack, and angled
  /// prop pack were there: a room built before any pack loaded is built again
  /// once it has them. [block] is the time block baked up front.
  TownRoomVisualBundle getOrBuild({
    required TownRoomLayout layout,
    required TownPack pack,
    required bool isHomeBuilding,
    TownWorldSpritePack? worldSprites,
    TownPointPack? pointPack,
    TownAngledPropPack? angledPropPack,
    TownTimeBlock? block,
  }) {
    _syncPack(pack);
    final effectivePointPack = pointPack ?? TownPointPackLoader.loadedOrNull;
    final effectiveAngledPropPack =
        angledPropPack ?? TownAngledPropPack.loadedOrNull;
    final key = _key(layout.buildingId, layout.id);
    final cached = _entries[key];
    if (cached != null &&
        cached.isHomeBuilding == isHomeBuilding &&
        cached.hasWorld == (worldSprites != null) &&
        cached.hasPointPack == (effectivePointPack != null) &&
        cached.hasAngledPropPack == (effectiveAngledPropPack != null)) {
      _cacheHitCount++;
      return cached.bundle;
    }

    final sw = Stopwatch()..start();
    final bundle = TownRoomVisualBundle.build(
      layout: layout,
      pack: pack,
      isHomeBuilding: isHomeBuilding,
      worldSprites: worldSprites,
      pointPack: effectivePointPack,
      angledPropPack: effectiveAngledPropPack,
      initialBlock: block ?? TownTimeBlock.morning,
    );
    sw.stop();
    _lastBakeDurationMicros = sw.elapsedMicroseconds;
    _buildCount++;
    _entries[key] = (
      bundle: bundle,
      isHomeBuilding: isHomeBuilding,
      hasWorld: worldSprites != null,
      hasPointPack: effectivePointPack != null,
      hasAngledPropPack: effectiveAngledPropPack != null,
    );
    return bundle;
  }

  /// Clears all cached room bundles (counters remain intact for inspection).
  void clear() {
    _entries.clear();
    _pack = null;
  }
}
