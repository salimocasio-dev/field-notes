import 'package:collection/collection.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_a1.dart';

const _deepEq = DeepCollectionEquality();

/// Language-agnostic Town economy, shop catalog, home capability, and
/// progression thresholds.
final class TownEconomyConfig {
  const TownEconomyConfig({
    this.itemPrices = const {},
    this.defaultItemPrice = 5,
    this.homeItemCapabilities = const {},
    this.shopCatalogByBuilding = const {},
    this.buildingSituationRequirements = const {},
    this.maxDailyShopStock = 6,
    this.weatherPool = const ['sunny', 'breezy', 'cloudy', 'rainy', 'stormy'],
    this.defaultErrandReward = 10,
    this.rentAmount = 25,
    this.billAmount = 10,
    this.rentPeriodTownDays = 7,
    double situationUnlockThreshold = 0.5,
    double a1StageUnlockThreshold = kDefaultA1StageUnlockThreshold,
    this.receptiveFirstMinPasses = 2,
  }) : situationUnlockThreshold = situationUnlockThreshold <= 0.0
           ? 1e-9
           : (situationUnlockThreshold > 1.0 ? 1.0 : situationUnlockThreshold),
       a1StageUnlockThreshold = a1StageUnlockThreshold <= 0.0
           ? 1e-9
           : (a1StageUnlockThreshold > 1.0 ? 1.0 : a1StageUnlockThreshold);

  final Map<String, int> itemPrices;
  final int defaultItemPrice;
  final Map<String, Set<String>> homeItemCapabilities;
  final Map<String, List<String>> shopCatalogByBuilding;
  final Map<String, String> buildingSituationRequirements;
  final int maxDailyShopStock;
  final List<String> weatherPool;
  final int defaultErrandReward;
  final int rentAmount;
  final int billAmount;
  final int rentPeriodTownDays;
  final double situationUnlockThreshold;
  final double a1StageUnlockThreshold;
  final int receptiveFirstMinPasses;

  /// Returns the configured price for [itemId], or [defaultItemPrice],
  /// clamped to non-negative values.
  int priceFor(String itemId) {
    final price = itemPrices[itemId] ?? defaultItemPrice;
    return price < 0 ? 0 : price;
  }

  /// Returns all functional capabilities unlocked by placing [item] at home.
  Set<String> capabilitiesForItem(TownItem item) {
    final caps = <String>{...?homeItemCapabilities[item.id]};
    for (final tag in item.tags) {
      if (tag.startsWith('enables:')) {
        final cap = tag.substring('enables:'.length);
        if (cap.isNotEmpty) {
          caps.add(cap);
        }
      }
    }
    return Set<String>.unmodifiable(caps);
  }

  /// Whether [item] can be owned and placed in the player's home.
  bool isHomeItem(TownItem item) =>
      homeItemCapabilities.containsKey(item.id) ||
      item.tags.contains('home_item') ||
      capabilitiesForItem(item).isNotEmpty;
}

/// Deterministic daily Town state (weather, shop stock, and NPC presence)
/// refreshed on sleep or pass-out.
final class TownDailyState {
  TownDailyState({
    required this.weather,
    Map<String, List<String>> shopStock = const {},
    Map<String, List<String>> npcPresence = const {},
  }) : shopStock = Map<String, List<String>>.unmodifiable({
         for (final e in shopStock.entries)
           e.key: List<String>.unmodifiable(e.value),
       }),
       npcPresence = Map<String, List<String>>.unmodifiable({
         for (final e in npcPresence.entries)
           e.key: List<String>.unmodifiable(e.value),
       });

  factory TownDailyState.fromJson(Map<String, dynamic> j) {
    final rawStock = j['shopStock'];
    final stock = <String, List<String>>{};
    if (rawStock is Map) {
      for (final e in rawStock.entries) {
        if (e.key is String && e.value is List) {
          stock[e.key as String] = [
            for (final v in e.value as List)
              if (v is String) v,
          ];
        }
      }
    }
    final rawPresence = j['npcPresence'];
    final presence = <String, List<String>>{};
    if (rawPresence is Map) {
      for (final e in rawPresence.entries) {
        if (e.key is String && e.value is List) {
          presence[e.key as String] = [
            for (final v in e.value as List)
              if (v is String) v,
          ];
        }
      }
    }
    return TownDailyState(
      weather: (j['weather'] as String?) ?? 'sunny',
      shopStock: stock,
      npcPresence: presence,
    );
  }

  final String weather;
  final Map<String, List<String>> shopStock;
  final Map<String, List<String>> npcPresence;

  Map<String, dynamic> toJson() => {
    'weather': weather,
    'shopStock': {
      for (final e in shopStock.entries) e.key: [...e.value],
    },
    'npcPresence': {
      for (final e in npcPresence.entries) e.key: [...e.value],
    },
  };

  @override
  bool operator ==(Object other) =>
      other is TownDailyState &&
      other.weather == weather &&
      _deepEq.equals(other.shopStock, shopStock) &&
      _deepEq.equals(other.npcPresence, npcPresence);

  @override
  int get hashCode => Object.hash(
    TownDailyState,
    weather,
    _deepEq.hash(shopStock),
    _deepEq.hash(npcPresence),
  );

  @override
  String toString() =>
      'TownDailyState(weather: $weather, shops: ${shopStock.length}, buildingsWithNpcs: ${npcPresence.length})';
}

/// Computes a new [TownDailyState] using only [rng.next()] and sorted inputs so
/// Dart VM and Chrome produce identical results.
TownDailyState refreshDailyState({
  required TownPack pack,
  required Rng rng,
  required TownEconomyConfig config,
  required Set<String> unlockedBuildingIds,
}) {
  final String weather;
  if (config.weatherPool.isEmpty) {
    weather = 'sunny';
  } else {
    final idx = (rng.next() * config.weatherPool.length).floor().clamp(
      0,
      config.weatherPool.length - 1,
    );
    weather = config.weatherPool[idx];
  }

  final buildingIds = [for (final b in pack.layout.buildings) b.id]..sort();
  final shopStock = <String, List<String>>{};
  final maxStock = config.maxDailyShopStock < 0 ? 0 : config.maxDailyShopStock;

  for (final buildingId in buildingIds) {
    final configured = config.shopCatalogByBuilding[buildingId];
    final List<String> candidates;
    if (configured != null) {
      candidates = configured.toSet().toList();
    } else {
      final fromRooms = <String>{};
      for (final room in pack.rooms.values) {
        if (room.buildingId != buildingId) continue;
        for (final area in room.touchAreas) {
          final itemId = area.itemId;
          if (itemId != null && pack.items.containsKey(itemId)) {
            fromRooms.add(itemId);
          }
        }
      }
      candidates = fromRooms.toList();
    }

    if (candidates.isEmpty) continue;
    candidates.sort();
    for (var i = candidates.length - 1; i > 0; i--) {
      final j = (rng.next() * (i + 1)).floor().clamp(0, i);
      final tmp = candidates[i];
      candidates[i] = candidates[j];
      candidates[j] = tmp;
    }
    shopStock[buildingId] = candidates.take(maxStock).toList();
  }

  final candidateBuildings = unlockedBuildingIds.isNotEmpty
      ? (unlockedBuildingIds.toList()..sort())
      : List<String>.from(buildingIds);

  final npcPresence = <String, List<String>>{};
  if (candidateBuildings.isNotEmpty) {
    final npcIds = pack.npcs.keys.toList()..sort();
    for (final npcId in npcIds) {
      final npc = pack.npcs[npcId]!;
      final homeBuildingId = npc.homeBuildingId;
      String? chosenBuilding;
      if (homeBuildingId != null &&
          candidateBuildings.contains(homeBuildingId)) {
        if (rng.next() < 0.7) {
          chosenBuilding = homeBuildingId;
        } else {
          final idx = (rng.next() * candidateBuildings.length).floor().clamp(
            0,
            candidateBuildings.length - 1,
          );
          chosenBuilding = candidateBuildings[idx];
        }
      } else {
        if (rng.next() < 0.8) {
          final idx = (rng.next() * candidateBuildings.length).floor().clamp(
            0,
            candidateBuildings.length - 1,
          );
          chosenBuilding = candidateBuildings[idx];
        }
      }
      if (chosenBuilding != null) {
        npcPresence.putIfAbsent(chosenBuilding, () => []).add(npcId);
      }
    }
    for (final npcs in npcPresence.values) {
      npcs.sort();
    }
  }

  return TownDailyState(
    weather: weather,
    shopStock: shopStock,
    npcPresence: npcPresence,
  );
}
