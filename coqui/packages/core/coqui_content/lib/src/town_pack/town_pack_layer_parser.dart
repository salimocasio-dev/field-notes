import 'dart:convert' show jsonDecode;

import 'package:coqui_content/src/content_catalog.dart' show FetchText;
import 'package:coqui_content/src/split_story.dart' show isSafeSegment;
import 'package:coqui_content/src/town_pack/town_cast_voices_parser.dart'
    show parseTownCastVoices;
import 'package:coqui_content/src/town_pack/town_pack_data.dart'
    show TownPackLayer, TownPackPlacesLayer;
import 'package:coqui_content/src/town_pack/town_pack_json.dart'
    show stringKeyMap;
import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show TownPackValidationIssue;
import 'package:coqui_content/src/town_pack/town_pack_room_schema.dart'
    show checkRoomSublistUniqueIds;
import 'package:coqui_contracts/coqui_contracts.dart' show HouseTurns;

const Map<String, String> _defaultFileNames = {
  'items': 'items.json',
  'places': 'places.json',
  'npcs': 'npcs.json',
  'dialogueRules': 'dialogue_rules.json',
  'numbers': 'numbers.json',
  'signs': 'signs.json',
  'audioManifest': 'audio_manifest.json',
  'houseTurns': 'house_v4_turns.json',
  'castVoices': 'cast_voices.json',
};

/// Reads manifest and layer files, reporting diagnostics before inheritance is merged.
final class TownPackLayerParser {
  const TownPackLayerParser(this._fetch, {required this._basePath});

  final FetchText _fetch;
  final String _basePath;

  String _joinPackPath(String packCode, String relativePath) {
    final prefix = _basePath.replaceAll(RegExp(r'^/+|/+$'), '');
    return prefix.isEmpty
        ? '$packCode/$relativePath'
        : '$prefix/$packCode/$relativePath';
  }

  Future<TownPackManifest?> loadManifest(
    String packCode,
    List<TownPackValidationIssue> issues,
  ) async {
    final manifestPath = _joinPackPath(packCode, 'manifest.json');
    final decoded = await _fetchJson(
      manifestPath,
      requiredFile: true,
      issues: issues,
    );
    if (decoded == null) {
      return null;
    }
    if (decoded is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_json',
          path: manifestPath,
          message: 'Manifest must decode to a JSON object.',
        ),
      );
      return null;
    }

    return _parseManifest(
      packCode,
      manifestPath,
      stringKeyMap(decoded),
      issues,
    );
  }

  Future<Object?> _fetchJson(
    String path, {
    required bool requiredFile,
    required List<TownPackValidationIssue> issues,
  }) async {
    String text;
    if (requiredFile) {
      try {
        text = await _fetch(path);
      } catch (error) {
        issues.add(
          TownPackValidationIssue(
            code: 'missing_file',
            path: path,
            message: 'Missing required file "$path": $error',
          ),
        );
        return null;
      }
    } else {
      try {
        text = await _fetch(path);
      } catch (_) {
        return null;
      }
    }

    try {
      final decoded = jsonDecode(text);
      if (decoded == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_json',
            path: path,
            message: 'JSON file "$path" must not be null.',
          ),
        );
        return null;
      }
      return decoded;
    } on FormatException catch (error) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_json',
          path: path,
          message: 'Malformed JSON in "$path": ${error.message}',
        ),
      );
      return null;
    }
  }

  TownPackManifest? _parseManifest(
    String expectedPackCode,
    String manifestPath,
    Map<String, Object?> raw,
    List<TownPackValidationIssue> issues,
  ) {
    final issueCountBefore = issues.length;

    if (raw.containsKey('schemaVersion')) {
      final version = raw['schemaVersion'];
      if (version is! int || version != 1) {
        issues.add(
          TownPackValidationIssue(
            code: 'unsupported_schema_version',
            path: '$manifestPath.schemaVersion',
            message:
                'Unsupported schemaVersion "$version"; expected integer 1.',
          ),
        );
      }
    }

    if (raw.containsKey('packCode') && raw['packCode'] != null) {
      final declaredCode = raw['packCode'];
      if (declaredCode is! String || declaredCode != expectedPackCode) {
        issues.add(
          TownPackValidationIssue(
            code: 'pack_code_mismatch',
            path: '$manifestPath.packCode',
            message:
                'Manifest packCode "$declaredCode" does not match "$expectedPackCode".',
          ),
        );
      }
    }

    String? extendsCode;
    if (raw.containsKey('extends') && raw['extends'] != null) {
      final rawExt = raw['extends'];
      if (!isSafeSegment(rawExt)) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_pack_code',
            path: '$manifestPath.extends',
            message: 'Invalid or unsafe extends pack code "$rawExt".',
          ),
        );
      } else {
        extendsCode = rawExt as String;
      }
    }

    final fileOverrides = <String, String>{};
    if (raw.containsKey('files') && raw['files'] != null) {
      final rawFiles = raw['files'];
      if (rawFiles is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_manifest',
            path: '$manifestPath.files',
            message: 'Manifest "files" must be a JSON object.',
          ),
        );
      } else {
        for (final entry in rawFiles.entries) {
          final key = entry.key.toString();
          if (!_defaultFileNames.containsKey(key)) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_manifest',
                path: '$manifestPath.files.$key',
                message: 'Unknown manifest file key "$key".',
              ),
            );
            continue;
          }
          final pathVal = entry.value;
          if (!_isSafeRelativePath(pathVal)) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_manifest',
                path: '$manifestPath.files.$key',
                message: 'Unsafe file override path "$pathVal".',
              ),
            );
            continue;
          }
          fileOverrides[key] = pathVal as String;
        }
      }
    }

    final roomPaths = <String>[];
    final seenRoomPaths = <String>{};
    final isOverlay = extendsCode != null;
    if (raw.containsKey('rooms') && raw['rooms'] != null) {
      final rawRooms = raw['rooms'];
      if (rawRooms is! List) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$manifestPath.rooms',
            message: 'Manifest "rooms" must be a JSON array.',
          ),
        );
      } else {
        if (!isOverlay && rawRooms.isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$manifestPath.rooms',
              message: 'Root base pack manifest must list at least one room.',
            ),
          );
        }
        for (var i = 0; i < rawRooms.length; i++) {
          final resolved = _resolveRoomEntry(rawRooms[i]);
          if (resolved == null) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_room_layout',
                path: '$manifestPath.rooms[$i]',
                message:
                    'Invalid room entry "${rawRooms[i]}"; expected safe room id or rooms/<id>.json.',
              ),
            );
          } else if (!seenRoomPaths.add(resolved)) {
            issues.add(
              TownPackValidationIssue(
                code: 'duplicate_id',
                path: '$manifestPath.rooms[$i]',
                message: 'Duplicate room entry "$resolved" in manifest.',
              ),
            );
          } else {
            roomPaths.add(resolved);
          }
        }
      }
    } else if (!isOverlay) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: '$manifestPath.rooms',
          message: 'Root base pack manifest must specify non-empty "rooms".',
        ),
      );
    }

    Map<String, Object?>? languageMap;
    if (raw.containsKey('language') && raw['language'] != null) {
      final rawLang = raw['language'];
      if (rawLang is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_language',
            path: '$manifestPath.language',
            message: 'Manifest "language" must be a JSON object.',
          ),
        );
      } else {
        languageMap = stringKeyMap(rawLang);
      }
    }

    Map<String, Object?>? manifestSigns;
    if (raw.containsKey('signs') && raw['signs'] != null) {
      final rawSigns = raw['signs'];
      if (rawSigns is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_signs',
            path: '$manifestPath.signs',
            message: 'Manifest "signs" must be a JSON object.',
          ),
        );
      } else {
        manifestSigns = stringKeyMap(rawSigns);
      }
    }

    if (issues.length > issueCountBefore) {
      return null;
    }

    return TownPackManifest._(
      packCode: expectedPackCode,
      extendsPackCode: extendsCode,
      fileOverrides: fileOverrides,
      roomPaths: roomPaths,
      language: languageMap,
      signs: manifestSigns,
    );
  }

  Future<TownPackLayer?> loadLayer(
    TownPackManifest manifest,
    List<TownPackValidationIssue> issues,
  ) async {
    final isOverlay = manifest.extendsPackCode != null;
    final packCode = manifest.packCode;
    final issueCountBefore = issues.length;

    const optionalFileKeys = {
      'signs',
      'audioManifest',
      'houseTurns',
      'castVoices',
    };

    final metadataPaths = {
      for (final entry in _defaultFileNames.entries)
        entry.key: _joinPackPath(
          packCode,
          manifest._fileOverrides[entry.key] ?? entry.value,
        ),
    };
    final requests = <({String? key, String path, bool requiredFile})>[
      for (final entry in metadataPaths.entries)
        if (!optionalFileKeys.contains(entry.key) ||
            manifest._fileOverrides.containsKey(entry.key))
          (
            key: entry.key,
            path: entry.value,
            requiredFile:
                !isOverlay || manifest._fileOverrides.containsKey(entry.key),
          ),
      for (final roomPath in manifest._roomPaths)
        (
          key: null,
          path: _joinPackPath(packCode, roomPath),
          requiredFile: true,
        ),
    ];
    final results = await Future.wait(
      requests.map((request) async {
        final fileIssues = <TownPackValidationIssue>[];
        final decoded = await _fetchJson(
          request.path,
          requiredFile: request.requiredFile,
          issues: fileIssues,
        );
        return (
          key: request.key,
          path: request.path,
          decoded: decoded,
          issues: fileIssues,
        );
      }),
    );

    final rawMetadata = <String, Object?>{};
    final rawRoomJsons = <String, Object>{};
    // Future.wait preserves request order even when fetches finish out of order.
    for (final result in results) {
      issues.addAll(result.issues);
      final key = result.key;
      final decoded = result.decoded;
      if (key != null) {
        rawMetadata[key] = decoded;
      } else if (decoded != null) {
        rawRoomJsons[result.path] = decoded;
      }
    }

    // If any fetch or JSON decode failed, abort before shape parsing.
    for (var i = issueCountBefore; i < issues.length; i++) {
      final code = issues[i].code;
      if (code == 'missing_file' || code == 'invalid_json') {
        return null;
      }
    }

    final rawItemsJson = rawMetadata['items'];
    final rawPlacesJson = rawMetadata['places'];
    final rawNpcsJson = rawMetadata['npcs'];
    final rawRulesJson = rawMetadata['dialogueRules'];
    final rawNumbersJson = rawMetadata['numbers'];
    final rawSignsJson = rawMetadata['signs'];
    final rawAudioJson = rawMetadata['audioManifest'];
    final rawHouseTurnsJson = rawMetadata['houseTurns'];
    final rawCastVoicesJson = rawMetadata['castVoices'];

    final items = rawItemsJson == null
        ? null
        : _parseKeyedListFile(
            rawItemsJson,
            path: metadataPaths['items']!,
            wrapperKeys: const ['items'],
            invalidCode: 'invalid_item_field',
            issues: issues,
          );

    final dialogueRules = rawRulesJson == null
        ? null
        : _parseKeyedListFile(
            rawRulesJson,
            path: metadataPaths['dialogueRules']!,
            wrapperKeys: const ['rules', 'dialogueRules'],
            invalidCode: 'invalid_dialogue_rule',
            issues: issues,
          );

    final npcs = rawNpcsJson == null
        ? null
        : _parseKeyedListFile(
            rawNpcsJson,
            path: metadataPaths['npcs']!,
            wrapperKeys: const ['npcs'],
            invalidCode: 'invalid_npc',
            issues: issues,
          );

    TownPackPlacesLayer? places;
    if (rawPlacesJson != null) {
      places = _parsePlacesLayer(
        rawPlacesJson,
        metadataPaths['places']!,
        issues,
      );
    }

    final rooms = <String, Map<String, Object?>>{};
    for (final entry in rawRoomJsons.entries) {
      final roomPath = entry.key;
      final decoded = entry.value;
      if (decoded is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: roomPath,
            message: 'Room file "$roomPath" must decode to a JSON object.',
          ),
        );
        continue;
      }
      final roomMap = stringKeyMap(decoded);
      final roomId = roomMap['id'];
      if (roomId is! String || roomId.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$roomPath.id',
            message: 'Room must have a non-empty string id.',
          ),
        );
        continue;
      }
      if (rooms.containsKey(roomId)) {
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$roomPath.id',
            message: 'Duplicate room id "$roomId" within pack "$packCode".',
          ),
        );
        continue;
      }
      checkRoomSublistUniqueIds(roomMap, roomPath, issues);
      rooms[roomId] = roomMap;
    }

    Map<String, Object?>? numbers;
    if (rawNumbersJson != null) {
      final numbersPath = metadataPaths['numbers']!;
      if (rawNumbersJson is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_numbers',
            path: numbersPath,
            message:
                'Numbers file "$numbersPath" must decode to a JSON object.',
          ),
        );
      } else {
        numbers = stringKeyMap(rawNumbersJson);
      }
    }

    Map<String, Object?>? fileSigns;
    if (rawSignsJson != null) {
      final signsPath = metadataPaths['signs']!;
      if (rawSignsJson is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_signs',
            path: signsPath,
            message: 'Signs file "$signsPath" must decode to a JSON object.',
          ),
        );
      } else {
        fileSigns = stringKeyMap(rawSignsJson);
      }
    }

    Map<String, Map<String, Object?>>? audioManifest;
    if (rawAudioJson != null) {
      audioManifest = _parseAudioLayer(
        rawAudioJson,
        metadataPaths['audioManifest']!,
        issues,
      );
    }

    final houseTurnsPath = metadataPaths['houseTurns']!;
    HouseTurns? houseTurns;
    if (rawHouseTurnsJson != null) {
      try {
        houseTurns = HouseTurns.fromJson(rawHouseTurnsJson);
      } on FormatException catch (error) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_house_turns',
            path: houseTurnsPath,
            message: error.message,
          ),
        );
      }
    }

    return TownPackLayer(
      language: manifest._language,
      manifestSigns: manifest._signs,
      items: items,
      places: places,
      npcs: npcs,
      dialogueRules: dialogueRules,
      rooms: rooms,
      numbers: numbers,
      fileSigns: fileSigns,
      audioManifest: audioManifest,
      houseTurns: houseTurns,
      houseTurnsPath: houseTurns == null ? null : houseTurnsPath,
      castVoices: rawCastVoicesJson == null
          ? null
          : parseTownCastVoices(
              rawCastVoicesJson,
              packCode: packCode,
              path: metadataPaths['castVoices']!,
              issues: issues,
            ),
    );
  }

  Map<String, Map<String, Object?>>? _parseKeyedListFile(
    Object decoded, {
    required String path,
    required List<String> wrapperKeys,
    required String invalidCode,
    required List<TownPackValidationIssue> issues,
  }) {
    List<Object?>? list;
    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map) {
      for (final key in wrapperKeys) {
        if (decoded.containsKey(key)) {
          final inner = decoded[key];
          if (inner is List) {
            list = inner;
          } else {
            issues.add(
              TownPackValidationIssue(
                code: invalidCode,
                path: '$path.$key',
                message: 'Expected "$key" in "$path" to be a JSON array.',
              ),
            );
            return null;
          }
          break;
        }
      }
    }

    if (list == null) {
      issues.add(
        TownPackValidationIssue(
          code: invalidCode,
          path: path,
          message:
              'File "$path" must be a JSON array or object containing ${wrapperKeys.join(' / ')}.',
        ),
      );
      return null;
    }

    final result = <String, Map<String, Object?>>{};
    for (var i = 0; i < list.length; i++) {
      final rawEntry = list[i];
      if (rawEntry is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: invalidCode,
            path: '$path[$i]',
            message: 'Entry at index $i must be a JSON object.',
          ),
        );
        continue;
      }
      final entry = stringKeyMap(rawEntry);
      final id = entry['id'];
      if (id is! String || id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: invalidCode,
            path: '$path[$i].id',
            message: 'Entry at index $i must have a non-empty string id.',
          ),
        );
        continue;
      }
      if (result.containsKey(id)) {
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$path[$i].id',
            message: 'Duplicate id "$id" in "$path".',
          ),
        );
        continue;
      }
      result[id] = entry;
    }
    return result;
  }

  TownPackPlacesLayer? _parsePlacesLayer(
    Object decoded,
    String placesPath,
    List<TownPackValidationIssue> issues,
  ) {
    if (decoded is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_layout',
          path: placesPath,
          message: 'Places file "$placesPath" must decode to a JSON object.',
        ),
      );
      return null;
    }

    final raw = stringKeyMap(decoded);
    Map<String, Map<String, Object?>>? nodes;
    Map<String, Map<String, Object?>>? streets;
    Map<String, Map<String, Object?>>? buildings;
    Map<String, Object?>? signs;

    if (raw.containsKey('nodes') && raw['nodes'] != null) {
      final rawNodes = raw['nodes'];
      if (rawNodes is! List) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$placesPath.nodes',
            message: 'Places "nodes" must be a JSON array.',
          ),
        );
      } else {
        nodes = _parseKeyedList(
          rawNodes,
          path: '$placesPath.nodes',
          invalidCode: 'invalid_layout',
          issues: issues,
        );
      }
    }

    if (raw.containsKey('streets') && raw['streets'] != null) {
      final rawStreets = raw['streets'];
      if (rawStreets is! List) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$placesPath.streets',
            message: 'Places "streets" must be a JSON array.',
          ),
        );
      } else {
        streets = _parseKeyedList(
          rawStreets,
          path: '$placesPath.streets',
          invalidCode: 'invalid_layout',
          issues: issues,
        );
      }
    }

    if (raw.containsKey('buildings') && raw['buildings'] != null) {
      final rawBuildings = raw['buildings'];
      if (rawBuildings is! List) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$placesPath.buildings',
            message: 'Places "buildings" must be a JSON array.',
          ),
        );
      } else {
        buildings = _parseKeyedList(
          rawBuildings,
          path: '$placesPath.buildings',
          invalidCode: 'invalid_layout',
          issues: issues,
        );
      }
    }

    if (raw.containsKey('signs') && raw['signs'] != null) {
      final rawSigns = raw['signs'];
      if (rawSigns is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_signs',
            path: '$placesPath.signs',
            message: 'Places "signs" must be a JSON object.',
          ),
        );
      } else {
        signs = stringKeyMap(rawSigns);
      }
    }

    return TownPackPlacesLayer(
      nodes: nodes,
      streets: streets,
      buildings: buildings,
      signs: signs,
    );
  }

  Map<String, Map<String, Object?>> _parseKeyedList(
    List<Object?> list, {
    required String path,
    required String invalidCode,
    required List<TownPackValidationIssue> issues,
  }) {
    final result = <String, Map<String, Object?>>{};
    for (var i = 0; i < list.length; i++) {
      final elem = list[i];
      if (elem is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: invalidCode,
            path: '$path[$i]',
            message: 'Entry at index $i must be a JSON object.',
          ),
        );
        continue;
      }
      final entry = stringKeyMap(elem);
      final id = entry['id'];
      if (id is! String || id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: invalidCode,
            path: '$path[$i].id',
            message: 'Entry at index $i must have a non-empty string id.',
          ),
        );
        continue;
      }
      if (result.containsKey(id)) {
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$path[$i].id',
            message: 'Duplicate id "$id" in "$path".',
          ),
        );
        continue;
      }
      result[id] = entry;
    }
    return result;
  }

  Map<String, Map<String, Object?>>? _parseAudioLayer(
    Object decoded,
    String audioPath,
    List<TownPackValidationIssue> issues,
  ) {
    final result = <String, Map<String, Object?>>{};

    void addListEntries(List<Object?> list, String listPath) {
      for (var i = 0; i < list.length; i++) {
        final rawEntry = list[i];
        if (rawEntry is! Map) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$listPath[$i]',
              message: 'Audio manifest entry must be a JSON object.',
            ),
          );
          continue;
        }
        final entry = stringKeyMap(rawEntry);
        final rawClipId = entry['clipId'] ?? entry['id'];
        if (rawClipId is! String || rawClipId.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$listPath[$i].clipId',
              message: 'Audio manifest entry must have a non-empty clipId/id.',
            ),
          );
          continue;
        }
        if (result.containsKey(rawClipId)) {
          issues.add(
            TownPackValidationIssue(
              code: 'duplicate_id',
              path: '$listPath[$i].clipId',
              message: 'Duplicate audio clipId "$rawClipId" in "$audioPath".',
            ),
          );
          continue;
        }
        result[rawClipId] = {...entry, 'clipId': rawClipId};
      }
    }

    void addMapEntries(Map<String, Object?> map, String mapPath) {
      for (final kv in map.entries) {
        final key = kv.key;
        final rawEntry = kv.value;
        if (key.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$mapPath.$key',
              message: 'Audio clipId key must be non-empty.',
            ),
          );
          continue;
        }
        if (rawEntry is! Map) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$mapPath.$key',
              message: 'Audio manifest entry "$key" must be a JSON object.',
            ),
          );
          continue;
        }
        final entry = stringKeyMap(rawEntry);
        final declared = entry['clipId'] ?? entry['id'];
        if (declared != null && declared != key) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$mapPath.$key',
              message:
                  'Audio entry clipId "$declared" does not match key "$key".',
            ),
          );
          continue;
        }
        result[key] = {...entry, 'clipId': key};
      }
    }

    if (decoded is List) {
      addListEntries(decoded, audioPath);
      return result;
    }

    if (decoded is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_audio_manifest',
          path: audioPath,
          message:
              'Audio manifest "$audioPath" must be a JSON array or object.',
        ),
      );
      return null;
    }

    final map = stringKeyMap(decoded);
    if (map.containsKey('clips')) {
      final clips = map['clips'];
      if (clips is List) {
        addListEntries(clips, '$audioPath.clips');
        return result;
      }
      if (clips is Map) {
        addMapEntries(stringKeyMap(clips), '$audioPath.clips');
        return result;
      }
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_audio_manifest',
          path: '$audioPath.clips',
          message: 'Audio manifest "clips" must be a JSON array or object.',
        ),
      );
      return null;
    }

    addMapEntries(map, audioPath);
    return result;
  }
}

bool _isSafeRelativePath(Object? value) {
  if (value is! String || value.isEmpty) return false;
  if (value.startsWith('/') ||
      value.endsWith('/') ||
      value.contains('\\') ||
      value.contains('..')) {
    return false;
  }
  final segments = value.split('/');
  return segments.isNotEmpty && segments.every(isSafeSegment);
}

String? _resolveRoomEntry(Object? entry) {
  if (entry is! String || entry.isEmpty) return null;
  if (isSafeSegment(entry)) return 'rooms/$entry.json';
  if (entry.startsWith('rooms/') && entry.endsWith('.json')) {
    final roomId = entry.substring('rooms/'.length, entry.length - 5);
    if (isSafeSegment(roomId)) return entry;
  }
  return null;
}

final class TownPackManifest {
  const TownPackManifest._({
    required this.packCode,
    required this.extendsPackCode,
    required this._fileOverrides,
    required this._roomPaths,
    required this._language,
    required this._signs,
  });

  final String packCode;
  final String? extendsPackCode;
  final Map<String, String> _fileOverrides;
  final List<String> _roomPaths;
  final Map<String, Object?>? _language;
  final Map<String, Object?>? _signs;
}
