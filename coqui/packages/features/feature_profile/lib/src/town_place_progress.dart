/// Pure helper aligning Me (`YoScreen`) and `LanguagesSheet` place count,
/// current place name, and place dashes with the live Town layout.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_profile/src/texts.dart';

/// Retired Town building excluded from the live Town Map layout.
const String retiredTownBuildingId = 'town_fort';

const String _familyHouseBuildingId = 'family_house';
const String _adultHomeBuildingId = 'home';

/// Extracts the normalized primary language subtag from a BCP-47 code
/// (e.g. `'es-PR'` -> `'es'`, `'ar_XA'` -> `'ar'`).
String primaryLanguageSubtag(String code) {
  final trimmed = code.trim().toLowerCase();
  if (trimmed.isEmpty) return '';
  return trimmed.split(RegExp(r'[-_]')).first;
}

/// Whether [a] and [b] share a non-empty primary language subtag.
bool samePrimaryLanguageCode(String a, String b) {
  final subA = primaryLanguageSubtag(a);
  final subB = primaryLanguageSubtag(b);
  return subA.isNotEmpty && subA == subB;
}

/// Active buildings shown on the live Town Map, excluding retired buildings.
List<TownBuilding> activeTownMapBuildings(TownLayout layout) => [
  for (final b in layout.buildings)
    if (b.id != retiredTownBuildingId) b,
];

/// Resolves the localized display name for [building] from [pack.signs] or
/// its entry room sign anchors, falling back to a humanized building id.
String townBuildingDisplayName(TownBuilding building, TownPack pack) {
  final signText = pack.signs['sign_${building.id}']?.trim();
  if (signText != null && signText.isNotEmpty) {
    return signText;
  }
  final entryRoom = pack.rooms[building.entryRoomId];
  if (entryRoom != null) {
    for (final anchor in entryRoom.signAnchors) {
      final anchorText = pack.signs[anchor.textKey]?.trim();
      if (anchorText != null && anchorText.isNotEmpty) {
        return anchorText;
      }
    }
  }
  final parts = building.id
      .split('_')
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.isEmpty) return building.id;
  final joined = parts.join(' ');
  return '${joined[0].toUpperCase()}${joined.substring(1)}';
}

/// Town-aligned place progress for the active language.
class TownPlaceProgress {
  const TownPlaceProgress({
    required this.currentPlace,
    required this.placeTotal,
    required this.placeDashes,
    required this.placeDashesSemanticLabel,
  });

  final Place currentPlace;
  final int placeTotal;
  final List<NocheDashState> placeDashes;
  final String placeDashesSemanticLabel;
}

/// Resolves live Town place progress when [townPack] is available and matches
/// [courseLanguageCode], or returns `null` to fall back to `course.places`.
TownPlaceProgress? resolveTownPlaceProgress({
  required TownPack? townPack,
  required TownEngine? townEngine,
  required ProgressStore progress,
  required String resolvedLevel,
  required String courseLanguageCode,
}) {
  if (townPack == null ||
      !samePrimaryLanguageCode(courseLanguageCode, townPack.language.code)) {
    return null;
  }
  final active = activeTownMapBuildings(townPack.layout);
  if (active.isEmpty) return null;

  final isA1Kid =
      resolvedLevel.trim().toUpperCase() == 'A1' &&
      !progress.a1Done &&
      active.any(
        (b) =>
            b.id == _familyHouseBuildingId &&
            b.lockedUntilLevel == CefrLevel.a1,
      );
  final startBuildingId = isA1Kid
      ? _familyHouseBuildingId
      : (active.any((b) => b.id == _adultHomeBuildingId)
            ? _adultHomeBuildingId
            : active.first.id);

  int tierFor(TownBuilding b) {
    if (b.id == startBuildingId) return 0;
    if (isA1Kid && b.id == _adultHomeBuildingId) return 2;
    if (b.lockedUntilLevel == CefrLevel.a1) return 1;
    return b.lockedUntilLevel.index + 2;
  }

  final indexed =
      [for (var i = 0; i < active.length; i++) (index: i, building: active[i])]
        ..sort((a, b) {
          final tierCmp = tierFor(a.building).compareTo(tierFor(b.building));
          if (tierCmp != 0) return tierCmp;
          return a.index.compareTo(b.index);
        });
  final ordered = [for (final pair in indexed) pair.building];

  TownBuilding? findById(String id) {
    for (final b in ordered) {
      if (b.id == id) return b;
    }
    return null;
  }

  final currentBuilding =
      (townEngine != null
          ? findById(townEngine.state.currentBuildingId)
          : null) ??
      findById(startBuildingId) ??
      ordered.first;
  final currentIndex = ordered.indexOf(currentBuilding);
  final placeNumber = currentIndex + 1;

  final activeIds = {for (final b in ordered) b.id};
  final unlockedIds = townEngine != null
      ? <String>{
          for (final id in townEngine.state.unlockedBuildingIds)
            if (activeIds.contains(id)) id,
          currentBuilding.id,
        }
      : <String>{currentBuilding.id};

  final placeDashes = <NocheDashState>[];
  for (var i = 0; i < ordered.length; i++) {
    if (i == currentIndex) {
      placeDashes.add(NocheDashState.current);
    } else if (unlockedIds.contains(ordered[i].id)) {
      placeDashes.add(NocheDashState.done);
    } else {
      placeDashes.add(NocheDashState.notYet);
    }
  }

  final openCount = unlockedIds.length;
  final lockedCount = ordered.length - openCount;
  final label = townBuildingDisplayName(currentBuilding, townPack);
  return TownPlaceProgress(
    currentPlace: Place(
      id: currentBuilding.id,
      n: placeNumber,
      name: label,
      en: label,
    ),
    placeTotal: ordered.length,
    placeDashes: List.unmodifiable(placeDashes),
    placeDashesSemanticLabel: meTownPlaceDashesLabel(
      open: openCount,
      currentNumber: placeNumber,
      total: ordered.length,
      locked: lockedCount,
    ),
  );
}
