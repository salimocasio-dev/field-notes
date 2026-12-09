import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Shared icon category for `family_house_*` doors and floor-plan tiles.
enum HouseDoorIconKind {
  frontGlass,
  livingSofa,
  kitchenPlateFork,
  patioFlowerSun,
  bedroomBed,
  bathroomTapSoap,
}

/// Pure graph, shortest-path routing, room metadata, and drop-target mappings
/// for the 6 `family_house_*` rooms. Lives under `play/` (with zero Flutter
/// dependencies) so both scripts and `room/` widgets share one source of truth.
abstract final class HouseFloorPlanGraph {
  static const List<String> houseRoomIds = [
    'family_house_front',
    'family_house_living',
    'family_house_kitchen',
    'family_house_patio',
    'family_house_bedroom',
    'family_house_bathroom',
  ];

  static String get frontRoomId => houseRoomIds[0];
  static String get livingRoomId => houseRoomIds[1];
  static String get kitchenRoomId => houseRoomIds[2];
  static String get patioRoomId => houseRoomIds[3];
  static String get bedroomRoomId => houseRoomIds[4];
  static String get bathroomRoomId => houseRoomIds[5];

  static const Map<String, Map<String, String>> _adjacency = {
    'family_house_front': {'door_to_living': 'family_house_living'},
    'family_house_living': {
      'door_to_front': 'family_house_front',
      'door_to_kitchen': 'family_house_kitchen',
      'door_to_patio': 'family_house_patio',
      'door_to_bedroom': 'family_house_bedroom',
      'door_to_bathroom': 'family_house_bathroom',
    },
    'family_house_kitchen': {'door_to_living': 'family_house_living'},
    'family_house_patio': {'door_to_living': 'family_house_living'},
    'family_house_bedroom': {'door_to_living': 'family_house_living'},
    'family_house_bathroom': {'door_to_living': 'family_house_living'},
  };

  static const Map<String, String> signKeys = {
    'family_house_front': 'sign_family_front',
    'family_house_living': 'sign_family_living',
    'family_house_kitchen': 'sign_family_kitchen',
    'family_house_patio': 'sign_family_patio',
    'family_house_bedroom': 'sign_family_bedroom',
    'family_house_bathroom': 'sign_family_bathroom',
  };

  /// Whether [roomId] is one of the 6 `family_house_*` rooms.
  static bool isHouseRoom(String roomId) => _adjacency.containsKey(roomId);

  /// Computes the shortest sequence of room IDs to walk from [fromRoomId] to
  /// [toRoomId] (excluding [fromRoomId], including [toRoomId]). Returns `[]`
  /// when already at [toRoomId] or either room is outside the house.
  static List<String> shortestPath(String fromRoomId, String toRoomId) {
    if (fromRoomId == toRoomId ||
        !isHouseRoom(fromRoomId) ||
        !isHouseRoom(toRoomId)) {
      return const [];
    }
    final queue = Queue<String>()..add(fromRoomId);
    final parent = <String, String?>{fromRoomId: null};
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      final edges = _adjacency[current];
      if (edges == null) continue;
      for (final next in edges.values) {
        if (parent.containsKey(next)) continue;
        parent[next] = current;
        if (next == toRoomId) {
          final reversed = <String>[];
          String? cursor = toRoomId;
          while (cursor != null && cursor != fromRoomId) {
            reversed.add(cursor);
            cursor = parent[cursor];
          }
          return reversed.reversed.toList(growable: false);
        }
        queue.add(next);
      }
    }
    return const [];
  }

  /// Returns the doorway ID directly connecting [fromRoomId] to [toRoomId], or
  /// `null` if they do not share a doorway.
  static String? doorwayBetween(String fromRoomId, String toRoomId) {
    final edges = _adjacency[fromRoomId];
    if (edges == null) return null;
    for (final entry in edges.entries) {
      if (entry.value == toRoomId) return entry.key;
    }
    return null;
  }

  /// Resolves the next doorway ID from [layout] along the shortest path toward
  /// [targetRoomId], or `null` if already there or disconnected.
  static String? nextDoorwayId(TownRoomLayout layout, String targetRoomId) {
    final path = shortestPath(layout.id, targetRoomId);
    if (path.isEmpty) return null;
    final nextRoomId = path.first;
    for (final d in layout.doorways) {
      if (d.targetRoomId == nextRoomId) return d.id;
    }
    return doorwayBetween(layout.id, nextRoomId);
  }

  /// Whether moving from [fromRoomId] to [enteredRoomId] stays on a shortest
  /// path toward [targetRoomId].
  static bool isOnShortestPath(
    String fromRoomId,
    String enteredRoomId,
    String targetRoomId,
  ) {
    if (enteredRoomId == targetRoomId) return true;
    final path = shortestPath(fromRoomId, targetRoomId);
    return path.isNotEmpty && path.first == enteredRoomId;
  }

  /// Icon category for [roomId].
  static HouseDoorIconKind iconKindForRoom(String roomId) => switch (roomId) {
    'family_house_front' => HouseDoorIconKind.frontGlass,
    'family_house_living' => HouseDoorIconKind.livingSofa,
    'family_house_kitchen' => HouseDoorIconKind.kitchenPlateFork,
    'family_house_patio' => HouseDoorIconKind.patioFlowerSun,
    'family_house_bedroom' => HouseDoorIconKind.bedroomBed,
    'family_house_bathroom' => HouseDoorIconKind.bathroomTapSoap,
    _ => HouseDoorIconKind.frontGlass,
  };

  /// Icon category for a doorway given its [doorwayId] and optional [targetRoomId].
  static HouseDoorIconKind iconKindForDoorway(
    String doorwayId, {
    String? targetRoomId,
  }) {
    if (targetRoomId != null && isHouseRoom(targetRoomId)) {
      return iconKindForRoom(targetRoomId);
    }
    return switch (doorwayId) {
      'door_to_front' => HouseDoorIconKind.frontGlass,
      'door_to_living' => HouseDoorIconKind.livingSofa,
      'door_to_kitchen' => HouseDoorIconKind.kitchenPlateFork,
      'door_to_patio' => HouseDoorIconKind.patioFlowerSun,
      'door_to_bedroom' => HouseDoorIconKind.bedroomBed,
      'door_to_bathroom' => HouseDoorIconKind.bathroomTapSoap,
      _ => HouseDoorIconKind.frontGlass,
    };
  }

  /// Spanish display title for [roomId] read from `pack.signs` (never hardcoded).
  static String labelForRoom(String roomId, TownPack pack) {
    final key = signKeys[roomId];
    if (key != null) {
      final raw = pack.signs[key]?.trim();
      if (raw != null && raw.isNotEmpty) {
        final concise = raw.split(' — ').first.trim();
        if (concise.isNotEmpty) return concise;
      }
    }
    final room = pack.rooms[roomId];
    if (room != null) {
      for (final anchor in room.signAnchors) {
        final raw = pack.signs[anchor.textKey]?.trim();
        if (raw != null && raw.isNotEmpty) {
          final concise = raw.split(' — ').first.trim();
          if (concise.isNotEmpty) return concise;
        }
      }
    }
    return roomId;
  }

  /// Guide spot ID for Mamá on the doorway frame side away from any other
  /// adult in [roomId].
  static String? mamaGuideSpotIdFor({
    required String roomId,
    required String doorwayId,
  }) {
    if (roomId == 'family_house_living') {
      return switch (doorwayId) {
        'door_to_patio' => 'mama_guide_patio',
        'door_to_kitchen' => 'mama_guide_kitchen',
        'door_to_bedroom' => 'mama_guide_bedroom',
        'door_to_bathroom' => 'mama_guide_bathroom',
        'door_to_front' => 'mama_guide_front',
        _ => null,
      };
    }
    if (roomId == 'family_house_front') return 'mama_door_spot';
    return null;
  }

  /// Guide spot ID for Mamá on the doorway frame side away from any other
  /// adult in [layout.id].
  static String? mamaGuideSpotForDoorway(
    TownRoomLayout layout,
    String doorwayId,
  ) => mamaGuideSpotIdFor(roomId: layout.id, doorwayId: doorwayId);

  /// Canonical item ID mapping between house V3 props and pack items.
  static String? canonicalItemId(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return switch (raw) {
      'kitchen_guineo' => 'item_banana',
      'living_empty_glass' => 'item_drinking_glass',
      'porch_water_glass_full' => 'item_water',
      'porch_juice_glass_full' => 'item_juice',
      'porch_umbrella' => 'item_umbrella',
      _ => raw,
    };
  }

  /// Valid drop/give targets in [roomId] while holding [heldItemId].
  static Set<String> validDropTargets({
    required String? heldItemId,
    required String roomId,
    Set<String> presentNpcIds = const {},
    String? heldLiquidId,
  }) {
    final item = canonicalItemId(heldItemId);
    if (item == null || !isHouseRoom(roomId)) return const {};
    return switch ((item, roomId)) {
      ('item_drinking_glass', 'family_house_living') =>
        heldLiquidId == null ? const {'ta_fh_living_table'} : const {},
      ('item_drinking_glass', 'family_house_front') => const {
        'porch_side_table',
      },
      ('item_water', 'family_house_front') => {
        'ta_fh_front_water',
        if (presentNpcIds.contains('mama')) 'mama',
        if (presentNpcIds.contains('abuela')) 'abuela',
      },
      ('item_juice', 'family_house_front') => {
        'ta_fh_front_juice',
        if (presentNpcIds.contains('mama')) 'mama',
      },
      ('item_banana', 'family_house_front') => const {},
      ('item_banana', 'family_house_kitchen') => {
        'ta_fh_kitchen_table',
        if (presentNpcIds.contains('abuela')) 'abuela',
        if (presentNpcIds.contains('mama')) 'mama',
      },
      ('item_banana', _) => {
        if (presentNpcIds.contains('mama')) 'mama',
        if (presentNpcIds.contains('papa')) 'papa',
        if (presentNpcIds.contains('abuela')) 'abuela',
        if (presentNpcIds.contains('hermana')) 'hermana',
      },
      _ => const {},
    };
  }
}
