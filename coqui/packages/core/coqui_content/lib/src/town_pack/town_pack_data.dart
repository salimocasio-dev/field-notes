import 'package:coqui_content/src/town_pack/town_cast_voices.dart'
    show TownCastVoices;
import 'package:coqui_contracts/coqui_contracts.dart' show HouseTurns;

final class TownPackPlacesLayer {
  TownPackPlacesLayer({
    required this.nodes,
    required this.streets,
    required this.buildings,
    required this.signs,
  });

  final Map<String, Map<String, Object?>>? nodes;
  final Map<String, Map<String, Object?>>? streets;
  final Map<String, Map<String, Object?>>? buildings;
  final Map<String, Object?>? signs;
}

final class TownPackLayer {
  TownPackLayer({
    required this.language,
    required this.manifestSigns,
    required this.items,
    required this.places,
    required this.npcs,
    required this.dialogueRules,
    required this.rooms,
    required this.numbers,
    required this.fileSigns,
    required this.audioManifest,
    required this.houseTurns,
    required this.houseTurnsPath,
    required this.castVoices,
  });

  final Map<String, Object?>? language;
  final Map<String, Object?>? manifestSigns;
  final Map<String, Map<String, Object?>>? items;
  final TownPackPlacesLayer? places;
  final Map<String, Map<String, Object?>>? npcs;
  final Map<String, Map<String, Object?>>? dialogueRules;
  final Map<String, Map<String, Object?>> rooms;
  final Map<String, Object?>? numbers;
  final Map<String, Object?>? fileSigns;
  final Map<String, Map<String, Object?>>? audioManifest;
  final HouseTurns? houseTurns;
  final String? houseTurnsPath;
  final TownCastVoices? castVoices;
}

final class MergedTownPackData {
  MergedTownPackData({
    required this.language,
    required this.items,
    required this.dialogueRules,
    required this.nodes,
    required this.streets,
    required this.buildings,
    required this.npcs,
    required this.countWords,
    required this.digitWords,
    required this.rooms,
    required this.signs,
    required this.audioManifest,
    required this.houseTurns,
    required this.houseTurnsPath,
    required this.castVoices,
  });

  final Map<String, Object?> language;
  final Map<String, Map<String, Object?>> items;
  final Map<String, Map<String, Object?>> dialogueRules;
  final Map<String, Map<String, Object?>> nodes;
  final Map<String, Map<String, Object?>> streets;
  final Map<String, Map<String, Object?>> buildings;
  final Map<String, Map<String, Object?>> npcs;
  final Map<String, Object?> countWords;
  final Map<String, Object?> digitWords;
  final Map<String, Map<String, Object?>> rooms;
  final Map<String, Object?> signs;
  final Map<String, Map<String, Object?>> audioManifest;
  final HouseTurns? houseTurns;
  final String? houseTurnsPath;
  final TownCastVoices? castVoices;
}
