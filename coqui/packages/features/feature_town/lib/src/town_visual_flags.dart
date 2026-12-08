import 'package:coqui_contracts/coqui_contracts.dart';

/// State flag keys and computation helpers for Town room overlays.
abstract final class TownVisualFlags {
  static const String needHungry = 'need_hungry';
  static const String needTired = 'need_tired';
  static const String needMessyHome = 'need_messy_home';
  static const String needBills = 'need_bills';
  static const String needLonely = 'need_lonely';

  /// Dynamic overlay flag for a placed functional home item.
  static String homeItemPlacedFlag(String itemId) => 'home_item_placed_$itemId';

  /// Dynamic overlay flag for an interactively toggled placed home item.
  static String homeItemActiveFlag(String itemId) => 'home_item_active_$itemId';

  /// Dynamic overlay flag for the active [TownTimeBlock].
  static String timeBlockFlag(TownTimeBlock block) => 'time_${block.name}';

  /// Returns the single highest-severity active need (tie-broken by
  /// [NeedArea.values] order), or `null` when all needs are [NeedSeverity.none].
  static NeedArea? topNeedFor(
    Map<NeedArea, NeedSeverity> areaNeeds, {
    bool suppressBillsNeed = false,
  }) {
    NeedArea? bestArea;
    var bestRank = 0;
    for (final area in NeedArea.values) {
      if (suppressBillsNeed && area == NeedArea.bills) continue;
      final severity = areaNeeds[area] ?? NeedSeverity.none;
      final rank = switch (severity) {
        NeedSeverity.none => 0,
        NeedSeverity.low => 1,
        NeedSeverity.medium => 2,
        NeedSeverity.high => 3,
      };
      if (rank > bestRank) {
        bestRank = rank;
        bestArea = area;
      }
    }
    return bestArea;
  }

  /// Whether [item] represents a functional or furniture home item.
  static bool isFunctionalHomeItem(TownItem item) {
    const specificHomeTags = {
      'bed',
      'table',
      'fridge',
      'lamp',
      'fan',
      'radio',
      'furniture',
      'home_item',
    };
    if (item.tags.any(
      (t) => specificHomeTags.contains(t) || t.startsWith('enables:'),
    )) {
      return true;
    }
    if (item.tags.contains('home') && !item.tags.contains('bills')) {
      return true;
    }
    return item.id == 'table' || item.id == 'radio' || item.id == 'fan';
  }

  /// Computes the active [DynamicOverlaySet] flags for the current room state.
  static Set<String> computeFlags({
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required bool isHomeBuilding,
    required Set<String> activeHomeItemToggles,
    bool suppressBillsNeed = false,
  }) {
    final flags = <String>{timeBlockFlag(snapshot.timeBlock)};
    final isEveningOrNight =
        snapshot.timeBlock == TownTimeBlock.evening ||
        snapshot.timeBlock == TownTimeBlock.night;

    final lonelyActive =
        isHomeBuilding &&
        (snapshot.areaNeeds[NeedArea.lonely] ?? NeedSeverity.none) !=
            NeedSeverity.none;

    if (isHomeBuilding) {
      for (final area in NeedArea.values) {
        if (suppressBillsNeed && area == NeedArea.bills) continue;
        final sev = snapshot.areaNeeds[area] ?? NeedSeverity.none;
        if (sev == NeedSeverity.none) continue;
        flags.add(switch (area) {
          NeedArea.hungry => needHungry,
          NeedArea.tired => needTired,
          NeedArea.messyHome => needMessyHome,
          NeedArea.bills => needBills,
          NeedArea.lonely => needLonely,
        });
      }
    }

    if (isHomeBuilding) {
      for (final entry in snapshot.homeItemStates.entries) {
        if (entry.value) {
          flags.add(homeItemPlacedFlag(entry.key));
        }
      }

      for (final id in activeHomeItemToggles) {
        if (snapshot.homeItemStates[id] == true ||
            layout.touchAreas.any((a) => a.itemId == id)) {
          flags.add(homeItemActiveFlag(id));
        }
      }
    }

    for (final spec in layout.dynamicOverlays) {
      final explicit = isHomeBuilding
          ? snapshot.homeItemStates[spec.stateFlag]
          : null;
      final toggled = activeHomeItemToggles.contains(spec.stateFlag);
      var active = explicit == true || toggled;
      if (!active) {
        if (spec.kind == 'light') {
          active = isEveningOrNight
              ? explicit != false
              : (explicit != false &&
                    (!lonelyActive ||
                        (isHomeBuilding &&
                            activeHomeItemToggles.any(_looksLikeLampId))));
        } else if (spec.kind == 'fan') {
          active =
              isHomeBuilding &&
              activeHomeItemToggles.any(
                (id) =>
                    _looksLikeFanId(id) &&
                    (snapshot.homeItemStates[id] ?? false),
              );
        } else if (spec.kind == 'door') {
          active = isHomeBuilding && activeHomeItemToggles.contains('door');
        } else if (spec.kind == 'umbrella') {
          active =
              explicit != false && snapshot.timeBlock != TownTimeBlock.night;
        }
      }
      if (active) {
        flags.add(spec.stateFlag);
      }
    }

    return flags;
  }

  static bool _looksLikeLampId(String id) {
    final lower = id.toLowerCase();
    return lower.contains('lamp') || lower.contains('light');
  }

  static bool _looksLikeFanId(String id) {
    final lower = id.toLowerCase();
    return lower.contains('fan') || lower.contains('cool');
  }
}
