import 'package:coqui_content/src/town_pack/town_cast_voices.dart'
    show TownCastVoices;
import 'package:coqui_content/src/town_pack/town_pack_data.dart'
    show MergedTownPackData, TownPackLayer;
import 'package:coqui_content/src/town_pack/town_pack_json.dart'
    show stringKeyMap;
import 'package:coqui_content/src/town_pack/town_pack_room_schema.dart'
    show roomSublistFields;
import 'package:coqui_contracts/coqui_contracts.dart' show HouseTurns;

MergedTownPackData mergeLayers(List<TownPackLayer> layers) {
  final language = <String, Object?>{};
  final items = <String, Map<String, Object?>>{};
  final dialogueRules = <String, Map<String, Object?>>{};
  final nodes = <String, Map<String, Object?>>{};
  final streets = <String, Map<String, Object?>>{};
  final buildings = <String, Map<String, Object?>>{};
  final npcs = <String, Map<String, Object?>>{};
  final countWords = <String, Object?>{};
  final digitWords = <String, Object?>{};
  final rooms = <String, Map<String, Object?>>{};
  final signs = <String, Object?>{};
  final audioManifest = <String, Map<String, Object?>>{};
  HouseTurns? houseTurns;
  String? houseTurnsPath;
  TownCastVoices? castVoices;

  for (final layer in layers) {
    if (layer.language != null) {
      _mergeLanguage(language, layer.language!);
    }

    if (layer.items != null) {
      for (final entry in layer.items!.entries) {
        final existing = items[entry.key];
        items[entry.key] = existing == null
            ? _cloneItemMap(entry.value)
            : _mergeWithNullableSubmap(
                existing,
                entry.value,
                submapKey: 'forms',
              );
      }
    }

    if (layer.dialogueRules != null) {
      for (final entry in layer.dialogueRules!.entries) {
        final existing = dialogueRules[entry.key];
        dialogueRules[entry.key] = existing == null
            ? _cloneRuleMap(entry.value)
            : _mergeWithNullableSubmap(
                existing,
                entry.value,
                submapKey: 'criteria',
              );
      }
    }

    if (layer.places != null) {
      final places = layer.places!;
      if (places.nodes != null) {
        _mergeKeyedRecords(nodes, places.nodes!);
      }
      if (places.streets != null) {
        _mergeKeyedRecords(streets, places.streets!);
      }
      if (places.buildings != null) {
        _mergeKeyedRecords(buildings, places.buildings!);
      }
    }

    if (layer.npcs != null) {
      for (final entry in layer.npcs!.entries) {
        final existing = npcs[entry.key];
        npcs[entry.key] = existing == null
            ? _cloneNpcMap(entry.value)
            : _mergeNpcMap(existing, entry.value);
      }
    }

    if (layer.numbers != null) {
      _mergeNumbers(countWords, digitWords, layer.numbers!);
    }

    for (final entry in layer.rooms.entries) {
      final existing = rooms[entry.key];
      rooms[entry.key] = existing == null
          ? _cloneRoomMap(entry.value)
          : _mergeRoomMap(existing, entry.value);
    }

    if (layer.manifestSigns != null) {
      _mergeSignMap(signs, layer.manifestSigns!);
    }
    if (layer.places?.signs != null) {
      _mergeSignMap(signs, layer.places!.signs!);
    }
    if (layer.fileSigns != null) {
      _mergeSignMap(signs, layer.fileSigns!);
    }

    if (layer.audioManifest != null) {
      _mergeKeyedRecords(audioManifest, layer.audioManifest!);
    }
    if (layer.houseTurns != null) {
      houseTurns = layer.houseTurns;
      houseTurnsPath = layer.houseTurnsPath;
    }
    castVoices = layer.castVoices ?? castVoices;
  }

  return MergedTownPackData(
    language: language,
    items: items,
    dialogueRules: dialogueRules,
    nodes: nodes,
    streets: streets,
    buildings: buildings,
    npcs: npcs,
    countWords: countWords,
    digitWords: digitWords,
    rooms: rooms,
    signs: signs,
    audioManifest: audioManifest,
    houseTurns: houseTurns,
    houseTurnsPath: houseTurnsPath,
    castVoices: castVoices,
  );
}

void _mergeLanguage(Map<String, Object?> target, Map<String, Object?> overlay) {
  for (final entry in overlay.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key == 'micWords' || key == 'tabNames' || key == 'a11yWords') {
      if (value is Map) {
        final baseSub = target[key];
        final mergedSub = baseSub is Map
            ? stringKeyMap(baseSub)
            : <String, Object?>{};
        for (final subEntry in value.entries) {
          mergedSub[subEntry.key.toString()] = subEntry.value;
        }
        target[key] = mergedSub;
      } else {
        target[key] = value;
      }
    } else {
      target[key] = value;
    }
  }
}

Map<String, Object?> _cloneItemMap(Map<String, Object?> source) {
  final copy = Map<String, Object?>.from(source);
  final rawForms = copy['forms'];
  if (rawForms is Map) {
    copy['forms'] = {
      for (final entry in rawForms.entries)
        if (entry.value != null) entry.key.toString(): entry.value,
    };
  }
  return copy;
}

Map<String, Object?> _cloneRuleMap(Map<String, Object?> source) {
  final copy = Map<String, Object?>.from(source);
  final rawCriteria = copy['criteria'];
  if (rawCriteria is Map) {
    copy['criteria'] = {
      for (final entry in rawCriteria.entries)
        if (entry.value != null) entry.key.toString(): entry.value,
    };
  }
  return copy;
}

Map<String, Object?> _mergeWithNullableSubmap(
  Map<String, Object?> base,
  Map<String, Object?> overlay, {
  required String submapKey,
}) {
  final merged = Map<String, Object?>.from(base);
  for (final entry in overlay.entries) {
    if (entry.key == submapKey) {
      final rawSub = entry.value;
      if (rawSub is Map) {
        final baseSub = merged[submapKey];
        final nextSub = baseSub is Map
            ? stringKeyMap(baseSub)
            : <String, Object?>{};
        for (final subEntry in rawSub.entries) {
          final subKey = subEntry.key.toString();
          if (subEntry.value == null) {
            nextSub.remove(subKey);
          } else {
            nextSub[subKey] = subEntry.value;
          }
        }
        merged[submapKey] = nextSub;
      } else {
        merged[submapKey] = rawSub;
      }
    } else {
      merged[entry.key] = entry.value;
    }
  }
  return merged;
}

void _mergeKeyedRecords(
  Map<String, Map<String, Object?>> target,
  Map<String, Map<String, Object?>> overlay,
) {
  for (final entry in overlay.entries) {
    final existing = target[entry.key];
    if (existing == null) {
      target[entry.key] = Map<String, Object?>.from(entry.value);
    } else {
      target[entry.key] = {...existing, ...entry.value};
    }
  }
}

Map<String, Object?> _cloneNpcMap(Map<String, Object?> source) {
  final copy = Map<String, Object?>.from(source);
  final rawApp = copy['appearance'];
  if (rawApp is Map) {
    copy['appearance'] = stringKeyMap(rawApp);
  }
  return copy;
}

Map<String, Object?> _mergeNpcMap(
  Map<String, Object?> base,
  Map<String, Object?> overlay,
) {
  final merged = Map<String, Object?>.from(base);
  for (final entry in overlay.entries) {
    if (entry.key == 'appearance' && entry.value is Map) {
      final baseApp = merged['appearance'];
      final nextApp = baseApp is Map
          ? stringKeyMap(baseApp)
          : <String, Object?>{};
      for (final sub in (entry.value as Map).entries) {
        nextApp[sub.key.toString()] = sub.value;
      }
      merged['appearance'] = nextApp;
    } else {
      merged[entry.key] = entry.value;
    }
  }
  return merged;
}

void _mergeNumbers(
  Map<String, Object?> targetCounts,
  Map<String, Object?> targetDigits,
  Map<String, Object?> overlay,
) {
  if (overlay.containsKey('countWords')) {
    final rawCounts = overlay['countWords'];
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        final countKey = entry.key.toString();
        final rawForms = entry.value;
        if (rawForms == null) {
          targetCounts.remove(countKey);
        } else if (rawForms is Map) {
          final existing = targetCounts[countKey];
          final nextForms = existing is Map
              ? stringKeyMap(existing)
              : <String, Object?>{};
          for (final formEntry in rawForms.entries) {
            final formKey = formEntry.key.toString();
            if (formEntry.value == null) {
              nextForms.remove(formKey);
            } else {
              nextForms[formKey] = formEntry.value;
            }
          }
          targetCounts[countKey] = nextForms;
        } else {
          targetCounts[countKey] = rawForms;
        }
      }
    } else if (rawCounts != null) {
      targetCounts['__invalid__'] = rawCounts;
    }
  }

  if (overlay.containsKey('digitWords')) {
    final rawDigits = overlay['digitWords'];
    if (rawDigits is Map) {
      for (final entry in rawDigits.entries) {
        final digitKey = entry.key.toString();
        if (entry.value == null) {
          targetDigits.remove(digitKey);
        } else {
          targetDigits[digitKey] = entry.value;
        }
      }
    } else if (rawDigits != null) {
      targetDigits['__invalid__'] = rawDigits;
    }
  }
}

Map<String, Object?> _cloneRoomMap(Map<String, Object?> source) {
  final copy = Map<String, Object?>.from(source);
  if (copy['spots'] is Map) {
    copy['spots'] = stringKeyMap(copy['spots'] as Map);
  }
  for (final listKey in roomSublistFields) {
    final rawList = copy[listKey];
    if (rawList is List) {
      copy[listKey] = [
        for (final item in rawList) item is Map ? stringKeyMap(item) : item,
      ];
    }
  }
  return copy;
}

Map<String, Object?> _mergeRoomMap(
  Map<String, Object?> base,
  Map<String, Object?> overlay,
) {
  final merged = Map<String, Object?>.from(base);
  for (final entry in overlay.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key == 'spots' && value is Map) {
      final baseSpots = merged['spots'];
      final nextSpots = baseSpots is Map
          ? stringKeyMap(baseSpots)
          : <String, Object?>{};
      for (final spotEntry in value.entries) {
        nextSpots[spotEntry.key.toString()] = spotEntry.value;
      }
      merged['spots'] = nextSpots;
    } else if (roomSublistFields.contains(key) && value is List) {
      merged[key] = _mergeRoomSublist(merged[key], value);
    } else {
      merged[key] = value;
    }
  }
  return merged;
}

List<Object?> _mergeRoomSublist(Object? baseRaw, List<Object?> overlayList) {
  final mergedById = <String, Map<String, Object?>>{};
  final unkeyed = <Object?>[];
  if (baseRaw is List) {
    for (final item in baseRaw) {
      if (item is Map) {
        final map = stringKeyMap(item);
        final id = map['id'];
        if (id is String && id.trim().isNotEmpty) {
          mergedById[id] = map;
        } else {
          unkeyed.add(map);
        }
      } else {
        unkeyed.add(item);
      }
    }
  }
  for (final item in overlayList) {
    if (item is Map) {
      final map = stringKeyMap(item);
      final id = map['id'];
      if (id is String && id.trim().isNotEmpty) {
        final existing = mergedById[id];
        mergedById[id] = existing == null ? map : {...existing, ...map};
      } else {
        unkeyed.add(map);
      }
    } else {
      unkeyed.add(item);
    }
  }
  return [...mergedById.values, ...unkeyed];
}

void _mergeSignMap(Map<String, Object?> target, Map<String, Object?> overlay) {
  for (final entry in overlay.entries) {
    if (entry.value == null) {
      target.remove(entry.key);
    } else {
      target[entry.key] = entry.value;
    }
  }
}
