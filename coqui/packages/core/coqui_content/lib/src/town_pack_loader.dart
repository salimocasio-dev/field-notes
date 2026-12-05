import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:coqui_content/src/content_catalog.dart';
import 'package:coqui_content/src/split_story.dart';
import 'package:coqui_contracts/coqui_contracts.dart';

const _deepEq = DeepCollectionEquality();
const _maxInheritanceDepth = 8;

const _roomSublistFields = {
  'touchAreas',
  'signAnchors',
  'dynamicOverlays',
  'doorways',
};

const Set<String> _supportedFileKeys = {
  'items',
  'places',
  'npcs',
  'dialogueRules',
  'numbers',
  'signs',
  'audioManifest',
};

const Map<String, String> _defaultFileNames = {
  'items': 'items.json',
  'places': 'places.json',
  'npcs': 'npcs.json',
  'dialogueRules': 'dialogue_rules.json',
  'numbers': 'numbers.json',
  'signs': 'signs.json',
  'audioManifest': 'audio_manifest.json',
};

const Set<String> _contextSlots = {
  'count',
  'speaker',
  'npc',
  'player',
  'place',
  'building',
  'room',
  'timeBlock',
  'day',
  'money',
  'price',
};

const Set<String> _implicitItemForms = {
  'singular',
  'plural',
  'dual',
  'gender',
  'article',
  'measureWord',
  'elided',
  'partitive',
  'sg',
  'pl',
};

final RegExp _a2SituationRe = RegExp(r'^s(?:[1-9]|10)$');
final RegExp _placeholderInnerRe = RegExp(
  r'^([A-Za-z_][A-Za-z0-9_]*)(?:[:.]([A-Za-z_][A-Za-z0-9_]*))?$',
);
final RegExp _dueSlotDelimiterRe = RegExp(r'[,;|\s]');
final RegExp _dueSlotSplitRe = RegExp(r'[,;|\s]+');

Map<String, Object?> _freezeMap(Map<String, Object?> source) =>
    Map.unmodifiable({
      for (final e in source.entries) e.key: _freezeValue(e.value),
    });

Object? _freezeValue(Object? value) => switch (value) {
  Map<String, Object?> m => _freezeMap(m),
  Map m => Map.unmodifiable({
    for (final e in m.entries) e.key: _freezeValue(e.value),
  }),
  List l => List.unmodifiable([for (final v in l) _freezeValue(v)]),
  Set s => Set.unmodifiable({for (final v in s) _freezeValue(v)}),
  _ => value,
};

/// A single schema or semantic validation failure found while loading a Town pack.
final class TownPackValidationIssue {
  const TownPackValidationIssue({
    required this.code,
    required this.path,
    required this.message,
  });

  final String code;
  final String path;
  final String message;

  @override
  bool operator ==(Object other) =>
      other is TownPackValidationIssue &&
      other.code == code &&
      other.path == path &&
      other.message == message;

  @override
  int get hashCode => Object.hash(TownPackValidationIssue, code, path, message);

  @override
  String toString() => '[$code] $path: $message';
}

/// Exception thrown by [TownPackLoader.load] when a Town pack fails loading or validation.
final class TownPackValidationException implements FormatException {
  TownPackValidationException(
    this.packCode,
    List<TownPackValidationIssue> issues,
  ) : issues = List.unmodifiable(issues);

  final String packCode;
  final List<TownPackValidationIssue> issues;

  @override
  String get message => issues.map((issue) => issue.toString()).join('; ');

  @override
  Object? get source => packCode;

  @override
  int? get offset => null;

  @override
  String toString() => 'TownPackValidationException($packCode): $message';
}

/// An immutable audio clip entry loaded from `audio_manifest.json`.
final class TownAudioEntry {
  TownAudioEntry({
    required this.clipId,
    required this.path,
    this.speakerId,
    this.voiceId,
    this.text,
    this.style,
    Map<String, Object?> metadata = const {},
  }) : metadata = _freezeMap(metadata);

  final String clipId;
  final String path;
  final String? speakerId;
  final String? voiceId;
  final String? text;
  final String? style;
  final Map<String, Object?> metadata;

  @override
  bool operator ==(Object other) =>
      other is TownAudioEntry &&
      other.clipId == clipId &&
      other.path == path &&
      other.speakerId == speakerId &&
      other.voiceId == voiceId &&
      other.text == text &&
      other.style == style &&
      _deepEq.equals(other.metadata, metadata);

  @override
  int get hashCode => Object.hash(
    TownAudioEntry,
    clipId,
    path,
    speakerId,
    voiceId,
    text,
    style,
    _deepEq.hash(metadata),
  );

  @override
  String toString() => 'TownAudioEntry($clipId, $path)';
}

/// A validated, deeply immutable [TownPack] resolved through its `"extends"` chain.
final class LoadedTownPack implements TownPack {
  LoadedTownPack({
    required this.packCode,
    this.extendsPackCode,
    required List<String> inheritanceChain,
    required this.language,
    required this.layout,
    required Map<String, TownItem> items,
    required Map<String, TownRoomLayout> rooms,
    required Map<String, TownNpc> npcs,
    required List<TownDialogueRule> dialogueRules,
    required Map<int, Map<String, String>> countWords,
    required Map<String, String> digitWords,
    required Map<String, String> signs,
    Map<String, TownAudioEntry> audioManifest = const {},
  }) : inheritanceChain = List.unmodifiable(inheritanceChain),
       items = Map.unmodifiable(items),
       rooms = Map.unmodifiable(rooms),
       npcs = Map.unmodifiable(npcs),
       dialogueRules = List.unmodifiable(dialogueRules),
       countWords = Map.unmodifiable({
         for (final entry in countWords.entries)
           entry.key: Map<String, String>.unmodifiable(entry.value),
       }),
       digitWords = Map.unmodifiable(digitWords),
       signs = Map.unmodifiable(signs),
       audioManifest = Map.unmodifiable(audioManifest);

  final String packCode;
  final String? extendsPackCode;
  final List<String> inheritanceChain;
  final Map<String, TownAudioEntry> audioManifest;

  @override
  final Language language;

  @override
  final TownLayout layout;

  @override
  final Map<String, TownItem> items;

  @override
  final Map<String, TownRoomLayout> rooms;

  @override
  final Map<String, TownNpc> npcs;

  @override
  final List<TownDialogueRule> dialogueRules;

  @override
  final Map<int, Map<String, String>> countWords;

  @override
  final Map<String, String> digitWords;

  @override
  final Map<String, String> signs;

  @override
  bool operator ==(Object other) =>
      other is LoadedTownPack &&
      other.packCode == packCode &&
      other.extendsPackCode == extendsPackCode &&
      _deepEq.equals(other.inheritanceChain, inheritanceChain) &&
      other.language == language &&
      other.layout == layout &&
      _deepEq.equals(other.items, items) &&
      _deepEq.equals(other.rooms, rooms) &&
      _deepEq.equals(other.npcs, npcs) &&
      _deepEq.equals(other.dialogueRules, dialogueRules) &&
      _deepEq.equals(other.countWords, countWords) &&
      _deepEq.equals(other.digitWords, digitWords) &&
      _deepEq.equals(other.signs, signs) &&
      _deepEq.equals(other.audioManifest, audioManifest);

  @override
  int get hashCode => Object.hash(
    LoadedTownPack,
    packCode,
    extendsPackCode,
    _deepEq.hash(inheritanceChain),
    language,
    layout,
    _deepEq.hash(items),
    _deepEq.hash(rooms),
    _deepEq.hash(npcs),
    _deepEq.hash(dialogueRules),
    _deepEq.hash(countWords),
    _deepEq.hash(digitWords),
    _deepEq.hash(signs),
    _deepEq.hash(audioManifest),
  );

  @override
  String toString() =>
      'LoadedTownPack($packCode, items: ${items.length}, rooms: ${rooms.length}, '
      'npcs: ${npcs.length}, rules: ${dialogueRules.length})';
}

/// Loads, merges (`"extends"`), and strictly validates Town content packs.
///
/// For optional overlay files not explicitly named in `manifest.files`, any
/// error thrown by [FetchText] is treated as file absence (matching
/// [ContentCatalog]), whereas listing a file in `manifest.files` or
/// `manifest.rooms` makes fetch errors hard `missing_file` validation failures.
final class TownPackLoader {
  const TownPackLoader(this._fetch, {this.basePath = ''});

  final FetchText _fetch;
  final String basePath;

  String _joinPackPath(String packCode, String relativePath) {
    final prefix = basePath.replaceAll(RegExp(r'^/+|/+$'), '');
    return prefix.isEmpty
        ? '$packCode/$relativePath'
        : '$prefix/$packCode/$relativePath';
  }

  /// Loads and validates [packCode] along with any `"extends"` base layers.
  Future<LoadedTownPack> load(String packCode) async {
    final issues = <TownPackValidationIssue>[];
    if (!isSafeSegment(packCode)) {
      throw TownPackValidationException(packCode, [
        TownPackValidationIssue(
          code: 'invalid_pack_code',
          path: 'packCode',
          message: 'Unsafe or empty pack code "$packCode".',
        ),
      ]);
    }

    final manifestsBottomUp = <_ParsedManifest>[];
    final visited = <String>{};
    String? currentCode = packCode;

    while (currentCode != null) {
      if (!visited.add(currentCode)) {
        issues.add(
          TownPackValidationIssue(
            code: 'circular_extends',
            path: '$currentCode/manifest.json',
            message: 'Circular pack inheritance involving "$currentCode".',
          ),
        );
        throw TownPackValidationException(packCode, issues);
      }
      if (visited.length > _maxInheritanceDepth) {
        issues.add(
          TownPackValidationIssue(
            code: 'extends_too_deep',
            path: '$currentCode/manifest.json',
            message:
                'Pack inheritance chain exceeds maximum depth of $_maxInheritanceDepth.',
          ),
        );
        throw TownPackValidationException(packCode, issues);
      }

      final manifestPath = _joinPackPath(currentCode, 'manifest.json');
      final decoded = await _fetchJson(
        manifestPath,
        requiredFile: true,
        issues: issues,
      );
      if (decoded == null) {
        throw TownPackValidationException(packCode, issues);
      }
      if (decoded is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_json',
            path: manifestPath,
            message: 'Manifest must decode to a JSON object.',
          ),
        );
        throw TownPackValidationException(packCode, issues);
      }

      final parsed = _parseManifest(
        currentCode,
        manifestPath,
        _stringKeyMap(decoded),
        issues,
      );
      if (parsed == null) {
        throw TownPackValidationException(packCode, issues);
      }
      manifestsBottomUp.add(parsed);
      currentCode = parsed.extendsPackCode;
    }

    if (issues.isNotEmpty) {
      throw TownPackValidationException(packCode, issues);
    }

    final manifestsTopDown = manifestsBottomUp.reversed.toList(growable: false);
    final inheritanceChain = [for (final m in manifestsTopDown) m.packCode];
    final leafManifest = manifestsTopDown.last;

    final layers = <_LayerData>[];
    var hasFatalLoadIssue = false;

    for (final manifest in manifestsTopDown) {
      final layer = await _loadLayer(manifest, issues);
      if (layer == null) {
        hasFatalLoadIssue = true;
      } else {
        layers.add(layer);
      }
    }

    if (hasFatalLoadIssue) {
      throw TownPackValidationException(packCode, issues);
    }

    final merged = _mergeLayers(layers);
    final validated = _validateMergedPack(
      packCode: packCode,
      extendsPackCode: leafManifest.extendsPackCode,
      inheritanceChain: inheritanceChain,
      merged: merged,
      issues: issues,
    );

    if (issues.isNotEmpty || validated == null) {
      throw TownPackValidationException(packCode, issues);
    }
    return validated;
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

  _ParsedManifest? _parseManifest(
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
          if (!_supportedFileKeys.contains(key)) {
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
        languageMap = _stringKeyMap(rawLang);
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
        manifestSigns = _stringKeyMap(rawSigns);
      }
    }

    if (issues.length > issueCountBefore) {
      return null;
    }

    return _ParsedManifest(
      packCode: expectedPackCode,
      extendsPackCode: extendsCode,
      fileOverrides: fileOverrides,
      roomPaths: roomPaths,
      language: languageMap,
      signs: manifestSigns,
    );
  }

  Future<_LayerData?> _loadLayer(
    _ParsedManifest manifest,
    List<TownPackValidationIssue> issues,
  ) async {
    final isOverlay = manifest.extendsPackCode != null;
    final packCode = manifest.packCode;
    final issueCountBefore = issues.length;

    bool isFileRequired(String key) {
      if (manifest.fileOverrides.containsKey(key)) return true;
      if (isOverlay) return false;
      return key != 'signs' && key != 'audioManifest';
    }

    String filePath(String key) => _joinPackPath(
      packCode,
      manifest.fileOverrides[key] ?? _defaultFileNames[key]!,
    );

    final itemsPath = filePath('items');
    final placesPath = filePath('places');
    final npcsPath = filePath('npcs');
    final rulesPath = filePath('dialogueRules');
    final numbersPath = filePath('numbers');
    final signsPath = filePath('signs');
    final audioPath = filePath('audioManifest');

    final rawItemsJson = await _fetchJson(
      itemsPath,
      requiredFile: isFileRequired('items'),
      issues: issues,
    );
    final rawPlacesJson = await _fetchJson(
      placesPath,
      requiredFile: isFileRequired('places'),
      issues: issues,
    );
    final rawNpcsJson = await _fetchJson(
      npcsPath,
      requiredFile: isFileRequired('npcs'),
      issues: issues,
    );
    final rawRulesJson = await _fetchJson(
      rulesPath,
      requiredFile: isFileRequired('dialogueRules'),
      issues: issues,
    );
    final rawNumbersJson = await _fetchJson(
      numbersPath,
      requiredFile: isFileRequired('numbers'),
      issues: issues,
    );
    final rawSignsJson = await _fetchJson(
      signsPath,
      requiredFile: isFileRequired('signs'),
      issues: issues,
    );
    final rawAudioJson = await _fetchJson(
      audioPath,
      requiredFile: isFileRequired('audioManifest'),
      issues: issues,
    );

    final rawRoomJsons = <String, Object?>{};
    for (final relRoomPath in manifest.roomPaths) {
      final fullRoomPath = _joinPackPath(packCode, relRoomPath);
      final roomDecoded = await _fetchJson(
        fullRoomPath,
        requiredFile: true,
        issues: issues,
      );
      if (roomDecoded != null) {
        rawRoomJsons[fullRoomPath] = roomDecoded;
      }
    }

    // If any fetch or JSON decode failed, abort before shape parsing.
    for (var i = issueCountBefore; i < issues.length; i++) {
      final code = issues[i].code;
      if (code == 'missing_file' || code == 'invalid_json') {
        return null;
      }
    }

    final items = rawItemsJson == null
        ? null
        : _parseKeyedListFile(
            rawItemsJson,
            path: itemsPath,
            wrapperKeys: const ['items'],
            invalidCode: 'invalid_item_field',
            issues: issues,
          );

    final dialogueRules = rawRulesJson == null
        ? null
        : _parseKeyedListFile(
            rawRulesJson,
            path: rulesPath,
            wrapperKeys: const ['rules', 'dialogueRules'],
            invalidCode: 'invalid_dialogue_rule',
            issues: issues,
          );

    final npcs = rawNpcsJson == null
        ? null
        : _parseKeyedListFile(
            rawNpcsJson,
            path: npcsPath,
            wrapperKeys: const ['npcs'],
            invalidCode: 'invalid_npc',
            issues: issues,
          );

    _PlacesLayer? places;
    if (rawPlacesJson != null) {
      places = _parsePlacesLayer(rawPlacesJson, placesPath, issues);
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
      final roomMap = _stringKeyMap(decoded);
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
      _checkRoomSublistUniqueIds(roomMap, roomPath, issues);
      rooms[roomId] = roomMap;
    }

    Map<String, Object?>? numbers;
    if (rawNumbersJson != null) {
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
        numbers = _stringKeyMap(rawNumbersJson);
      }
    }

    Map<String, Object?>? fileSigns;
    if (rawSignsJson != null) {
      if (rawSignsJson is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_signs',
            path: signsPath,
            message: 'Signs file "$signsPath" must decode to a JSON object.',
          ),
        );
      } else {
        fileSigns = _stringKeyMap(rawSignsJson);
      }
    }

    Map<String, Map<String, Object?>>? audioManifest;
    if (rawAudioJson != null) {
      audioManifest = _parseAudioLayer(rawAudioJson, audioPath, issues);
    }

    return _LayerData(
      packCode: packCode,
      language: manifest.language,
      manifestSigns: manifest.signs,
      items: items,
      places: places,
      npcs: npcs,
      dialogueRules: dialogueRules,
      rooms: rooms,
      numbers: numbers,
      fileSigns: fileSigns,
      audioManifest: audioManifest,
      manifestPath: _joinPackPath(packCode, 'manifest.json'),
      placesPath: placesPath,
      signsPath: signsPath,
      numbersPath: numbersPath,
    );
  }

  void _checkRoomSublistUniqueIds(
    Map<String, Object?> roomMap,
    String roomPath,
    List<TownPackValidationIssue> issues,
  ) {
    for (final field in _roomSublistFields) {
      final rawList = roomMap[field];
      if (rawList == null) continue;
      if (rawList is! List) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$roomPath.$field',
            message: 'Room "$field" must be a JSON array.',
          ),
        );
        continue;
      }
      final seen = <String>{};
      for (var i = 0; i < rawList.length; i++) {
        final elem = rawList[i];
        if (elem is! Map) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$roomPath.$field[$i]',
              message: 'Element must be a JSON object.',
            ),
          );
          continue;
        }
        final id = elem['id'];
        if (id is! String || id.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$roomPath.$field[$i].id',
              message: 'Entry in "$field" must have a non-empty string id.',
            ),
          );
          continue;
        }
        if (!seen.add(id)) {
          issues.add(
            TownPackValidationIssue(
              code: 'duplicate_id',
              path: '$roomPath.$field[$i].id',
              message: 'Duplicate id "$id" in room "$field".',
            ),
          );
        }
      }
    }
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
      final entry = _stringKeyMap(rawEntry);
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

  _PlacesLayer? _parsePlacesLayer(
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

    final raw = _stringKeyMap(decoded);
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
        signs = _stringKeyMap(rawSigns);
      }
    }

    return _PlacesLayer(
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
      final entry = _stringKeyMap(elem);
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
        final entry = _stringKeyMap(rawEntry);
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
        final entry = _stringKeyMap(rawEntry);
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

    final map = _stringKeyMap(decoded);
    if (map.containsKey('clips')) {
      final clips = map['clips'];
      if (clips is List) {
        addListEntries(clips, '$audioPath.clips');
        return result;
      }
      if (clips is Map) {
        addMapEntries(_stringKeyMap(clips), '$audioPath.clips');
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

  _MergedPackData _mergeLayers(List<_LayerData> layers) {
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
    }

    return _MergedPackData(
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
    );
  }

  void _mergeLanguage(
    Map<String, Object?> target,
    Map<String, Object?> overlay,
  ) {
    for (final entry in overlay.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key == 'micWords' || key == 'tabNames' || key == 'a11yWords') {
        if (value is Map) {
          final baseSub = target[key];
          final mergedSub = baseSub is Map
              ? _stringKeyMap(baseSub)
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
              ? _stringKeyMap(baseSub)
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
      copy['appearance'] = _stringKeyMap(rawApp);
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
            ? _stringKeyMap(baseApp)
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
                ? _stringKeyMap(existing)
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
      copy['spots'] = _stringKeyMap(copy['spots'] as Map);
    }
    for (final listKey in _roomSublistFields) {
      final rawList = copy[listKey];
      if (rawList is List) {
        copy[listKey] = [
          for (final item in rawList) item is Map ? _stringKeyMap(item) : item,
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
            ? _stringKeyMap(baseSpots)
            : <String, Object?>{};
        for (final spotEntry in value.entries) {
          nextSpots[spotEntry.key.toString()] = spotEntry.value;
        }
        merged['spots'] = nextSpots;
      } else if (_roomSublistFields.contains(key) && value is List) {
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
          final map = _stringKeyMap(item);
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
        final map = _stringKeyMap(item);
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

  void _mergeSignMap(
    Map<String, Object?> target,
    Map<String, Object?> overlay,
  ) {
    for (final entry in overlay.entries) {
      if (entry.value == null) {
        target.remove(entry.key);
      } else {
        target[entry.key] = entry.value;
      }
    }
  }

  LoadedTownPack? _validateMergedPack({
    required String packCode,
    required String? extendsPackCode,
    required List<String> inheritanceChain,
    required _MergedPackData merged,
    required List<TownPackValidationIssue> issues,
  }) {
    final language = _validateLanguage(merged.language, issues);
    final items = _validateItems(merged.items, issues);
    final signs = _validateSigns(merged.signs, issues);
    final numbersResult = _validateNumbers(
      merged.countWords,
      merged.digitWords,
      issues,
    );
    final rooms = _validateRooms(
      merged.rooms,
      buildings: merged.buildings,
      items: items,
      signs: signs,
      issues: issues,
    );
    final layout = _validateLayout(
      merged.nodes,
      merged.streets,
      merged.buildings,
      roomIds: merged.rooms.keys.toSet(),
      issues: issues,
    );
    final npcs = _validateNpcs(
      merged.npcs,
      buildingIds: merged.buildings.keys.toSet(),
      rooms: rooms,
      requireRoomSchedule: packCode == 'es',
      issues: issues,
    );
    final dialogueRules = _validateDialogueRules(
      merged.dialogueRules,
      items: items,
      countWords: numbersResult.countWords,
      issues: issues,
    );
    final audioManifest = _validateAudioManifest(merged.audioManifest, issues);

    if (issues.isNotEmpty || language == null || layout == null) {
      return null;
    }

    return LoadedTownPack(
      packCode: packCode,
      extendsPackCode: extendsPackCode,
      inheritanceChain: inheritanceChain,
      language: language,
      layout: layout,
      items: items,
      rooms: rooms,
      npcs: npcs,
      dialogueRules: dialogueRules,
      countWords: numbersResult.countWords,
      digitWords: numbersResult.digitWords,
      signs: signs,
      audioManifest: audioManifest,
    );
  }

  Language? _validateLanguage(
    Map<String, Object?> raw,
    List<TownPackValidationIssue> issues,
  ) {
    final issueCountBefore = issues.length;

    String? reqString(String key) {
      final val = raw[key];
      if (val is! String || val.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_language',
            path: 'language.$key',
            message: 'Language field "$key" must be a non-empty string.',
          ),
        );
        return null;
      }
      return val;
    }

    final code = reqString('code');
    final englishName = reqString('englishName');
    final nativeName = reqString('nativeName');
    final recognitionLocale = reqString('recognitionLocale');
    final script = reqString('script');
    final partnerName = reqString('partnerName');
    final callAgentId = reqString('callAgentId');

    LanguageDirection? direction;
    final rawDir = raw['direction'];
    if (rawDir == 'ltr') {
      direction = LanguageDirection.ltr;
    } else if (rawDir == 'rtl') {
      direction = LanguageDirection.rtl;
    } else {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_language',
          path: 'language.direction',
          message: 'Language direction "$rawDir" must be "ltr" or "rtl".',
        ),
      );
    }

    final micWords = _validateExactStringMap(
      raw['micWords'],
      path: 'language.micWords',
      expectedKeys: languageMicKeys,
      issues: issues,
    );
    final tabNames = _validateExactStringMap(
      raw['tabNames'],
      path: 'language.tabNames',
      expectedKeys: languageTabKeys,
      issues: issues,
    );

    final a11yWords = <String, String>{};
    if (raw.containsKey('a11yWords') && raw['a11yWords'] != null) {
      final rawA11y = raw['a11yWords'];
      if (rawA11y is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_language',
            path: 'language.a11yWords',
            message: 'Language "a11yWords" must be a JSON object.',
          ),
        );
      } else {
        for (final entry in rawA11y.entries) {
          final k = entry.key;
          final v = entry.value;
          if (k is! String || v is! String) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_language',
                path: 'language.a11yWords.$k',
                message:
                    'Language a11yWords entries must map strings to strings.',
              ),
            );
          } else {
            a11yWords[k] = v;
          }
        }
      }
    }

    if (issues.length > issueCountBefore ||
        code == null ||
        englishName == null ||
        nativeName == null ||
        recognitionLocale == null ||
        direction == null ||
        script == null ||
        partnerName == null ||
        callAgentId == null ||
        micWords == null ||
        tabNames == null) {
      return null;
    }

    return Language(
      code: code,
      englishName: englishName,
      nativeName: nativeName,
      recognitionLocale: recognitionLocale,
      direction: direction,
      script: script,
      partnerName: partnerName,
      callAgentId: callAgentId,
      micWords: micWords,
      tabNames: tabNames,
      a11yWords: a11yWords,
    );
  }

  Map<String, String>? _validateExactStringMap(
    Object? raw, {
    required String path,
    required List<String> expectedKeys,
    required List<TownPackValidationIssue> issues,
  }) {
    if (raw is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_language',
          path: path,
          message: '"$path" must be a JSON object.',
        ),
      );
      return null;
    }
    final map = <String, String>{};
    var ok = true;
    for (final entry in raw.entries) {
      final k = entry.key.toString();
      if (!expectedKeys.contains(k)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_language',
            path: '$path.$k',
            message: 'Unexpected key "$k" in "$path".',
          ),
        );
      }
    }
    for (final key in expectedKeys) {
      if (!raw.containsKey(key)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_language',
            path: '$path.$key',
            message: 'Missing required key "$key" in "$path".',
          ),
        );
        continue;
      }
      final val = raw[key];
      if (val is! String || val.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_language',
            path: '$path.$key',
            message: 'Value for "$path.$key" must be a non-empty string.',
          ),
        );
        continue;
      }
      map[key] = val;
    }
    return ok ? map : null;
  }

  Map<String, TownItem> _validateItems(
    Map<String, Map<String, Object?>> rawItems,
    List<TownPackValidationIssue> issues,
  ) {
    final result = <String, TownItem>{};
    if (rawItems.isEmpty) {
      issues.add(
        const TownPackValidationIssue(
          code: 'invalid_item_field',
          path: 'items',
          message: 'Town pack must contain at least one item.',
        ),
      );
      return result;
    }

    for (final entry in rawItems.entries) {
      final id = entry.key;
      final raw = entry.value;
      final itemPath = 'items.$id';
      final issueCountBefore = issues.length;

      if (id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_item_field',
            path: '$itemPath.id',
            message: 'Item id must be a non-empty string.',
          ),
        );
      }

      final rawLemma = raw['lemma'];
      if (rawLemma is! String || rawLemma.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_item_field',
            path: '$itemPath.lemma',
            message: 'Item "$id" must have a non-empty string lemma.',
          ),
        );
      }

      String? meaning;
      final rawMeaning = raw['meaning'];
      if (rawMeaning != null) {
        if (rawMeaning is! String || rawMeaning.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_field',
              path: '$itemPath.meaning',
              message:
                  'Item "$id" field "meaning" must be a non-empty string when provided.',
            ),
          );
        } else {
          meaning = rawMeaning;
        }
      }

      CefrLevel? level;
      final rawLevel = raw['level'];
      if (rawLevel == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'missing_item_level',
            path: '$itemPath.level',
            message: 'Item "$id" is missing required "level".',
          ),
        );
      } else {
        level = _parseEnum(CefrLevel.values, rawLevel);
        if (level == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_level',
              path: '$itemPath.level',
              message:
                  'Item "$id" has invalid level "$rawLevel"; expected a1, a2, b1, or b2.',
            ),
          );
        }
      }

      ItemKind? kind;
      final rawKind = raw['kind'];
      if (rawKind == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'missing_item_kind',
            path: '$itemPath.kind',
            message: 'Item "$id" is missing required "kind".',
          ),
        );
      } else {
        kind = _parseEnum(ItemKind.values, rawKind);
        if (kind == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_kind',
              path: '$itemPath.kind',
              message:
                  'Item "$id" has invalid kind "$rawKind"; expected word, phrase, pattern, or verbForm.',
            ),
          );
        }
      }

      SpeakingTier? speakingTier;
      final rawSpeakingTier = raw['speakingTier'];
      if (rawSpeakingTier != null) {
        speakingTier = _parseEnum(SpeakingTier.values, rawSpeakingTier);
        if (speakingTier == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_speaking_tier',
              path: '$itemPath.speakingTier',
              message:
                  'Item "$id" has invalid speakingTier "$rawSpeakingTier".',
            ),
          );
        }
      } else if (level == CefrLevel.a2) {
        issues.add(
          TownPackValidationIssue(
            code: 'missing_speaking_tier',
            path: '$itemPath.speakingTier',
            message: 'A2 item "$id" must declare "speakingTier".',
          ),
        );
      } else {
        speakingTier = SpeakingTier.active;
      }

      String? situationId;
      final rawSituation = raw['situationId'];
      if (level == CefrLevel.a2) {
        if (rawSituation == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'missing_situation_id',
              path: '$itemPath.situationId',
              message: 'A2 item "$id" must declare "situationId" (s1..s10).',
            ),
          );
        } else if (rawSituation is! String ||
            !_a2SituationRe.hasMatch(rawSituation)) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_situation_id',
              path: '$itemPath.situationId',
              message:
                  'A2 item "$id" has invalid situationId "$rawSituation"; expected s1..s10.',
            ),
          );
        } else {
          situationId = rawSituation;
        }
      } else if (rawSituation != null) {
        if (rawSituation is! String || rawSituation.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_situation_id',
              path: '$itemPath.situationId',
              message:
                  'Item "$id" situationId must be a non-empty string when provided.',
            ),
          );
        } else {
          situationId = rawSituation;
        }
      }

      var isCore = false;
      if (raw.containsKey('isCore')) {
        final rawCore = raw['isCore'];
        if (rawCore is! bool) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_field',
              path: '$itemPath.isCore',
              message: 'Item "$id" field "isCore" must be a boolean.',
            ),
          );
        } else {
          isCore = rawCore;
        }
      }

      var isFalseFriend = false;
      if (raw.containsKey('isFalseFriend')) {
        final rawFf = raw['isFalseFriend'];
        if (rawFf is! bool) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_field',
              path: '$itemPath.isFalseFriend',
              message: 'Item "$id" field "isFalseFriend" must be a boolean.',
            ),
          );
        } else {
          isFalseFriend = rawFf;
        }
      }

      NeedArea? area;
      final rawArea = raw['area'];
      if (rawArea != null) {
        area = _parseEnum(NeedArea.values, rawArea);
        if (area == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_area',
              path: '$itemPath.area',
              message: 'Item "$id" has invalid NeedArea "$rawArea".',
            ),
          );
        }
      } else if (isCore) {
        issues.add(
          TownPackValidationIssue(
            code: 'core_item_missing_area',
            path: '$itemPath.area',
            message: 'Core item "$id" must specify a valid NeedArea.',
          ),
        );
      }

      final forms = <String, String>{};
      final rawForms = raw['forms'];
      if (rawForms != null) {
        if (rawForms is! Map) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_item_field',
              path: '$itemPath.forms',
              message: 'Item "$id" field "forms" must be a JSON object.',
            ),
          );
        } else {
          for (final formEntry in rawForms.entries) {
            final fk = formEntry.key;
            final fv = formEntry.value;
            if (fk is! String ||
                fk.trim().isEmpty ||
                fv is! String ||
                fv.trim().isEmpty) {
              issues.add(
                TownPackValidationIssue(
                  code: 'invalid_item_field',
                  path: '$itemPath.forms.$fk',
                  message:
                      'Item "$id" form "$fk" must have non-empty key and string value.',
                ),
              );
            } else {
              forms[fk] = fv;
            }
          }
        }
      }

      final synonyms = _validateNonEmptyStringList(
        raw['synonyms'],
        path: '$itemPath.synonyms',
        code: 'invalid_item_field',
        issues: issues,
      );
      final tags = _validateNonEmptyStringList(
        raw['tags'],
        path: '$itemPath.tags',
        code: 'invalid_item_field',
        issues: issues,
      );

      if (issues.length == issueCountBefore &&
          rawLemma is String &&
          level != null &&
          kind != null &&
          speakingTier != null) {
        result[id] = TownItem(
          id: id,
          lemma: rawLemma,
          kind: kind,
          level: level,
          speakingTier: speakingTier,
          situationId: situationId,
          area: area,
          isFalseFriend: isFalseFriend,
          forms: forms,
          synonyms: synonyms,
          tags: tags.toSet(),
          isCore: isCore,
          meaning: meaning,
        );
      }
    }

    return result;
  }

  TownLayout? _validateLayout(
    Map<String, Map<String, Object?>> rawNodes,
    Map<String, Map<String, Object?>> rawStreets,
    Map<String, Map<String, Object?>> rawBuildings, {
    required Set<String> roomIds,
    required List<TownPackValidationIssue> issues,
  }) {
    final issueCountBefore = issues.length;
    final nodes = <TownNode>[];
    final nodeIds = <String>{};

    for (final entry in rawNodes.entries) {
      final id = entry.key;
      final raw = entry.value;
      final path = 'places.nodes.$id';
      if (id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.id',
            message: 'Node id must be non-empty.',
          ),
        );
        continue;
      }
      final x = _readFiniteDouble(raw['x']);
      final y = _readFiniteDouble(raw['y']);
      if (x == null || y == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: path,
            message: 'Node "$id" must have finite numeric x and y.',
          ),
        );
        continue;
      }
      nodeIds.add(id);
      nodes.add(TownNode(id: id, x: x, y: y));
    }

    final streets = <TownStreet>[];
    for (final entry in rawStreets.entries) {
      final id = entry.key;
      final raw = entry.value;
      final path = 'places.streets.$id';
      if (id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.id',
            message: 'Street id must be non-empty.',
          ),
        );
        continue;
      }
      final fromId = raw['fromNodeId'];
      final toId = raw['toNodeId'];
      var streetOk = true;
      if (fromId is! String || !nodeIds.contains(fromId)) {
        streetOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.fromNodeId',
            message: 'Street "$id" references unknown fromNodeId "$fromId".',
          ),
        );
      }
      if (toId is! String || !nodeIds.contains(toId)) {
        streetOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.toNodeId',
            message: 'Street "$id" references unknown toNodeId "$toId".',
          ),
        );
      }

      final waypoints = <TownPoint>[];
      final rawWaypoints = raw['waypoints'];
      if (rawWaypoints != null) {
        if (rawWaypoints is! List) {
          streetOk = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_layout',
              path: '$path.waypoints',
              message: 'Street "$id" waypoints must be a JSON array.',
            ),
          );
        } else {
          for (var i = 0; i < rawWaypoints.length; i++) {
            final pt = _readPoint(rawWaypoints[i]);
            if (pt == null) {
              streetOk = false;
              issues.add(
                TownPackValidationIssue(
                  code: 'invalid_layout',
                  path: '$path.waypoints[$i]',
                  message:
                      'Street "$id" waypoint $i must have finite numeric x and y.',
                ),
              );
            } else {
              waypoints.add(pt);
            }
          }
        }
      }

      if (streetOk && fromId is String && toId is String) {
        streets.add(
          TownStreet(
            id: id,
            fromNodeId: fromId,
            toNodeId: toId,
            waypoints: waypoints,
          ),
        );
      }
    }

    final buildings = <TownBuilding>[];
    for (final entry in rawBuildings.entries) {
      final id = entry.key;
      final raw = entry.value;
      final path = 'places.buildings.$id';
      var buildingOk = true;

      if (id.trim().isEmpty) {
        buildingOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.id',
            message: 'Building id must be non-empty.',
          ),
        );
      }

      final nodeId = raw['nodeId'];
      if (nodeId is! String || !nodeIds.contains(nodeId)) {
        buildingOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.nodeId',
            message: 'Building "$id" references unknown nodeId "$nodeId".',
          ),
        );
      }

      var lockedUntilLevel = CefrLevel.a1;
      if (raw['lockedUntilLevel'] != null) {
        final parsedLevel = _parseEnum(
          CefrLevel.values,
          raw['lockedUntilLevel'],
        );
        if (parsedLevel == null) {
          buildingOk = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_layout',
              path: '$path.lockedUntilLevel',
              message:
                  'Building "$id" has invalid lockedUntilLevel "${raw['lockedUntilLevel']}".',
            ),
          );
        } else {
          lockedUntilLevel = parsedLevel;
        }
      }

      NeedArea? primaryArea;
      if (raw['primaryArea'] != null) {
        primaryArea = _parseEnum(NeedArea.values, raw['primaryArea']);
        if (primaryArea == null) {
          buildingOk = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_layout',
              path: '$path.primaryArea',
              message:
                  'Building "$id" has invalid primaryArea "${raw['primaryArea']}".',
            ),
          );
        }
      }

      final entryRoomId = raw['entryRoomId'];
      if (entryRoomId is! String || entryRoomId.trim().isEmpty) {
        buildingOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.entryRoomId',
            message: 'Building "$id" must have a non-empty entryRoomId.',
          ),
        );
      }

      final unlockWords = _validateNonEmptyStringList(
        raw['unlockWords'],
        path: '$path.unlockWords',
        code: 'invalid_layout',
        issues: issues,
      );

      if (lockedUntilLevel == CefrLevel.a1 &&
          unlockWords.isEmpty &&
          entryRoomId is String &&
          entryRoomId.trim().isNotEmpty &&
          !roomIds.contains(entryRoomId)) {
        buildingOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_layout',
            path: '$path.entryRoomId',
            message:
                'Initially unlocked building "$id" references missing entryRoomId "$entryRoomId".',
          ),
        );
      }

      if (buildingOk && nodeId is String && entryRoomId is String) {
        buildings.add(
          TownBuilding(
            id: id,
            nodeId: nodeId,
            lockedUntilLevel: lockedUntilLevel,
            unlockWords: unlockWords,
            entryRoomId: entryRoomId,
            primaryArea: primaryArea,
          ),
        );
      }
    }

    if (issues.length > issueCountBefore) {
      return null;
    }
    return TownLayout(nodes: nodes, streets: streets, buildings: buildings);
  }

  Map<String, TownNpc> _validateNpcs(
    Map<String, Map<String, Object?>> rawNpcs, {
    required Set<String> buildingIds,
    required Map<String, TownRoomLayout> rooms,
    required bool requireRoomSchedule,
    required List<TownPackValidationIssue> issues,
  }) {
    final result = <String, TownNpc>{};

    for (final entry in rawNpcs.entries) {
      final id = entry.key;
      final raw = entry.value;
      final path = 'npcs.$id';
      final issueCountBefore = issues.length;

      if (id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: '$path.id',
            message: 'NPC id must be non-empty.',
          ),
        );
      }

      final name = raw['name'];
      if (name is! String || name.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: '$path.name',
            message: 'NPC "$id" must have a non-empty string name.',
          ),
        );
      }

      final role = raw['role'];
      if (role is! String || role.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: '$path.role',
            message: 'NPC "$id" must have a non-empty string role.',
          ),
        );
      }

      var level = CefrLevel.a1;
      if (raw['level'] != null) {
        final parsed = _parseEnum(CefrLevel.values, raw['level']);
        if (parsed == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_npc',
              path: '$path.level',
              message: 'NPC "$id" has invalid level "${raw['level']}".',
            ),
          );
        } else {
          level = parsed;
        }
      }

      String? homeBuildingId;
      if (raw['homeBuildingId'] != null) {
        final rawHome = raw['homeBuildingId'];
        if (rawHome is! String || !buildingIds.contains(rawHome)) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_npc',
              path: '$path.homeBuildingId',
              message:
                  'NPC "$id" references unknown homeBuildingId "$rawHome".',
            ),
          );
        } else {
          homeBuildingId = rawHome;
        }
      }

      String? voiceId;
      if (raw['voiceId'] != null) {
        final rawVoice = raw['voiceId'];
        if (rawVoice is! String || rawVoice.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_npc',
              path: '$path.voiceId',
              message: 'NPC "$id" voiceId must be a non-empty string.',
            ),
          );
        } else {
          voiceId = rawVoice;
        }
      }

      final homeRoomId = raw['homeRoomId'];
      if (homeRoomId != null) {
        final room = homeRoomId is String ? rooms[homeRoomId] : null;
        if (room == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_npc',
              path: '$path.homeRoomId',
              message: 'NPC homeRoomId must identify a known room.',
            ),
          );
        } else if (room.buildingId != homeBuildingId) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_npc',
              path: '$path.homeRoomId',
              message: 'NPC homeRoomId must be in its homeBuildingId.',
            ),
          );
        }
      }

      final roomSchedule = _validateRoomSchedule(
        raw['roomSchedule'],
        path: '$path.roomSchedule',
        rooms: rooms,
        requiredForPack: requireRoomSchedule,
        issues: issues,
      );

      final rawLifeStage = raw['minLifeStage'];
      final minLifeStage = TownLifeStage.values.firstWhereOrNull(
        (stage) => stage.id == rawLifeStage,
      );
      if (rawLifeStage != null && minLifeStage == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: '$path.minLifeStage',
            message: 'Unknown NPC life stage "$rawLifeStage".',
          ),
        );
      }

      final spriteId = raw['spriteId'];
      if (spriteId != null &&
          (spriteId is! String || spriteId.trim().isEmpty)) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: '$path.spriteId',
            message: 'NPC spriteId must be a non-empty string.',
          ),
        );
      }

      final requiresFlag = _validateNpcFlagCondition(
        raw['requiresFlag'],
        path: '$path.requiresFlag',
        issues: issues,
      );

      final tags = _validateNonEmptyStringList(
        raw['tags'],
        path: '$path.tags',
        code: 'invalid_npc',
        issues: issues,
      );

      final appearance = _validateAppearance(
        raw['appearance'],
        path: '$path.appearance',
        issues: issues,
      );

      if (issues.length == issueCountBefore &&
          name is String &&
          role is String &&
          appearance != null) {
        result[id] = TownNpc(
          id: id,
          name: name,
          role: role,
          level: level,
          homeBuildingId: homeBuildingId,
          appearance: appearance,
          voiceId: voiceId,
          tags: tags.toSet(),
          homeRoomId: homeRoomId is String ? homeRoomId : null,
          roomSchedule: roomSchedule,
          minLifeStage: minLifeStage,
          spriteId: spriteId is String ? spriteId : null,
          requiresFlag: requiresFlag,
        );
      }
    }

    return result;
  }

  Map<TownTimeBlock, String?> _validateRoomSchedule(
    Object? raw, {
    required String path,
    required Map<String, TownRoomLayout> rooms,
    required bool requiredForPack,
    required List<TownPackValidationIssue> issues,
  }) {
    if (requiredForPack && (raw == null || raw is Map && raw.isEmpty)) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_npc',
          path: path,
          message: 'NPC roomSchedule must be non-empty for the es pack.',
        ),
      );
      return const {};
    }
    if (raw == null) return const {};
    if (raw is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_npc',
          path: path,
          message: 'NPC roomSchedule must be a JSON object.',
        ),
      );
      return const {};
    }

    final schedule = <TownTimeBlock, String?>{};
    for (final entry in raw.entries) {
      final block = _parseEnum(TownTimeBlock.values, entry.key);
      final roomId = entry.value;
      final entryPath = '$path.${entry.key}';
      if (block == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: entryPath,
            message: 'Unknown time block "${entry.key}".',
          ),
        );
      } else if (roomId == null) {
        schedule[block] = null;
      } else if (roomId is String && rooms.containsKey(roomId)) {
        schedule[block] = roomId;
      } else {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: entryPath,
            message: 'Scheduled room must identify a known room or be null.',
          ),
        );
      }
    }
    return schedule;
  }

  TownFlagCondition? _validateNpcFlagCondition(
    Object? raw, {
    required String path,
    required List<TownPackValidationIssue> issues,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_npc',
          path: path,
          message: 'NPC requiresFlag must be a JSON object.',
        ),
      );
      return null;
    }
    final key = raw['key'];
    if (key is! String || key.trim().isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_npc',
          path: '$path.key',
          message: 'NPC requiresFlag key must be a non-empty string.',
        ),
      );
      return null;
    }
    return TownFlagCondition(key: key, equals: raw['equals']);
  }

  CharacterAppearance? _validateAppearance(
    Object? raw, {
    required String path,
    required List<TownPackValidationIssue> issues,
  }) {
    if (raw is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_npc',
          path: path,
          message: 'NPC appearance must be a JSON object.',
        ),
      );
      return null;
    }

    final issueCountBefore = issues.length;
    String? reqField(String key) {
      final v = raw[key];
      if (v is! String || v.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_npc',
            path: '$path.$key',
            message: 'Appearance field "$key" must be a non-empty string.',
          ),
        );
        return null;
      }
      return v;
    }

    final bodyId = reqField('bodyId');
    final skinToneId = reqField('skinToneId');
    final hairId = reqField('hairId');
    final hairColorId = reqField('hairColorId');
    final accentColorId = reqField('accentColorId');
    final gearIds = _validateNonEmptyStringList(
      raw['gearIds'],
      path: '$path.gearIds',
      code: 'invalid_npc',
      issues: issues,
    );

    if (issues.length > issueCountBefore ||
        bodyId == null ||
        skinToneId == null ||
        hairId == null ||
        hairColorId == null ||
        accentColorId == null) {
      return null;
    }

    return CharacterAppearance(
      bodyId: bodyId,
      skinToneId: skinToneId,
      hairId: hairId,
      hairColorId: hairColorId,
      accentColorId: accentColorId,
      gearIds: gearIds,
    );
  }

  ({Map<int, Map<String, String>> countWords, Map<String, String> digitWords})
  _validateNumbers(
    Map<String, Object?> rawCountWords,
    Map<String, Object?> rawDigitWords,
    List<TownPackValidationIssue> issues,
  ) {
    final countWords = <int, Map<String, String>>{};
    final digitWords = <String, String>{};

    for (final entry in rawCountWords.entries) {
      final rawKey = entry.key;
      final parsedInt = int.tryParse(rawKey);
      if (parsedInt == null ||
          parsedInt < 1 ||
          parsedInt.toString() != rawKey ||
          countWords.containsKey(parsedInt)) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_numbers',
            path: 'numbers.countWords.$rawKey',
            message:
                'countWords key "$rawKey" must be a positive integer >= 1.',
          ),
        );
        continue;
      }
      final rawForms = entry.value;
      if (rawForms is! Map || rawForms.isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_numbers',
            path: 'numbers.countWords.$rawKey',
            message: 'countWords["$rawKey"] must be a non-empty JSON object.',
          ),
        );
        continue;
      }
      final forms = <String, String>{};
      var formsOk = true;
      for (final formEntry in rawForms.entries) {
        final fk = formEntry.key;
        final fv = formEntry.value;
        if (fk is! String ||
            fk.trim().isEmpty ||
            fv is! String ||
            fv.trim().isEmpty) {
          formsOk = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_numbers',
              path: 'numbers.countWords.$rawKey.$fk',
              message:
                  'countWords["$rawKey"]["$fk"] must have non-empty key and string value.',
            ),
          );
        } else {
          forms[fk] = fv;
        }
      }
      if (formsOk) {
        countWords[parsedInt] = forms;
      }
    }

    for (final entry in rawDigitWords.entries) {
      final k = entry.key;
      final v = entry.value;
      if (k.trim().isEmpty || v is! String || v.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_numbers',
            path: 'numbers.digitWords.$k',
            message:
                'digitWords["$k"] must have a non-empty key and non-empty string value.',
          ),
        );
      } else {
        digitWords[k] = v;
      }
    }

    return (countWords: countWords, digitWords: digitWords);
  }

  Map<String, String> _validateSigns(
    Map<String, Object?> rawSigns,
    List<TownPackValidationIssue> issues,
  ) {
    final signs = <String, String>{};
    for (final entry in rawSigns.entries) {
      final k = entry.key;
      final v = entry.value;
      if (k.trim().isEmpty || v is! String || v.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_signs',
            path: 'signs.$k',
            message:
                'Sign "$k" must have a non-empty key and non-empty string text.',
          ),
        );
      } else {
        signs[k] = v;
      }
    }
    return signs;
  }

  Map<String, TownRoomLayout> _validateRooms(
    Map<String, Map<String, Object?>> rawRooms, {
    required Map<String, Map<String, Object?>> buildings,
    required Map<String, TownItem> items,
    required Map<String, String> signs,
    required List<TownPackValidationIssue> issues,
  }) {
    final result = <String, TownRoomLayout>{};
    if (rawRooms.isEmpty) {
      issues.add(
        const TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: 'rooms',
          message: 'Town pack must contain at least one room.',
        ),
      );
      return result;
    }

    final roomIds = rawRooms.keys.toSet();
    for (final entry in rawRooms.entries) {
      final id = entry.key;
      final raw = entry.value;
      final path = 'rooms.$id';
      final issueCountBefore = issues.length;

      if (id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$path.id',
            message: 'Room id must be non-empty.',
          ),
        );
      }

      final buildingId = raw['buildingId'];
      if (buildingId is! String ||
          buildingId.trim().isEmpty ||
          !buildings.containsKey(buildingId)) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$path.buildingId',
            message:
                'Room "$id" references unknown or empty buildingId "$buildingId".',
          ),
        );
      }

      final level = _parseEnum(CefrLevel.values, raw['level']);
      if (level == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$path.level',
            message:
                'Room "$id" has missing or invalid level "${raw['level']}".',
          ),
        );
      }

      final rawW = raw['sizeW'];
      final rawH = raw['sizeH'];
      final sizeW = rawW is int && rawW > 0 ? rawW : null;
      final sizeH = rawH is int && rawH > 0 ? rawH : null;
      if (sizeW == null || sizeH == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: path,
            message: 'Room "$id" must have positive integer sizeW and sizeH.',
          ),
        );
      }

      final polygon = _validateWalkablePolygon(
        raw['walkablePolygon'],
        roomId: id,
        path: '$path.walkablePolygon',
        sizeW: sizeW,
        sizeH: sizeH,
        issues: issues,
      );

      final touchAreas = _validateTouchAreas(
        raw['touchAreas'],
        roomId: id,
        path: '$path.touchAreas',
        sizeW: sizeW,
        sizeH: sizeH,
        items: items,
        issues: issues,
      );

      final signAnchors = _validateSignAnchors(
        raw['signAnchors'],
        roomId: id,
        path: '$path.signAnchors',
        sizeW: sizeW,
        sizeH: sizeH,
        signs: signs,
        issues: issues,
      );

      final spots = _validateSpots(
        raw['spots'],
        roomId: id,
        path: '$path.spots',
        sizeW: sizeW,
        sizeH: sizeH,
        issues: issues,
      );

      final dynamicOverlays = _validateDynamicOverlays(
        raw['dynamicOverlays'],
        roomId: id,
        path: '$path.dynamicOverlays',
        sizeW: sizeW,
        sizeH: sizeH,
        issues: issues,
      );

      final doorways = _validateDoorways(
        raw['doorways'],
        path: '$path.doorways',
        sizeW: sizeW,
        sizeH: sizeH,
        roomIds: roomIds,
        signs: signs,
        issues: issues,
      );

      if (issues.length == issueCountBefore &&
          buildingId is String &&
          level != null &&
          sizeW != null &&
          sizeH != null) {
        result[id] = TownRoomLayout(
          id: id,
          buildingId: buildingId,
          level: level,
          sizeW: sizeW,
          sizeH: sizeH,
          spots: spots,
          touchAreas: touchAreas,
          signAnchors: signAnchors,
          walkablePolygon: polygon,
          dynamicOverlays: dynamicOverlays,
          doorways: doorways,
        );
      }
    }

    return result;
  }

  List<TownRoomDoorway> _validateDoorways(
    Object? rawList, {
    required String path,
    required int? sizeW,
    required int? sizeH,
    required Set<String> roomIds,
    required Map<String, String> signs,
    required List<TownPackValidationIssue> issues,
  }) {
    // Each layer already checks the list shape, entry shape and ids.
    if (rawList is! List) return const [];
    final doorways = <TownRoomDoorway>[];
    for (var i = 0; i < rawList.length; i++) {
      final raw = rawList[i];
      if (raw is! Map) continue;
      final doorway = _stringKeyMap(raw);
      final doorwayPath = '$path[$i]';
      final issueCountBefore = issues.length;

      final direction = _parseEnum(
        TownDoorwayDirection.values,
        doorway['direction'],
      );
      if (direction == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$doorwayPath.direction',
            message: 'Doorway must have a valid direction.',
          ),
        );
      }

      final targetKind = _parseEnum(
        TownDoorwayTargetKind.values,
        doorway['targetKind'],
      );
      final targetRoomId = doorway['targetRoomId'];
      switch (targetKind) {
        case TownDoorwayTargetKind.room:
          if (targetRoomId is! String || !roomIds.contains(targetRoomId)) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_room_layout',
                path: '$doorwayPath.targetRoomId',
                message:
                    'Room doorway targetRoomId must identify a known room.',
              ),
            );
          }
        case TownDoorwayTargetKind.townMap:
          if (targetRoomId != null) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_room_layout',
                path: '$doorwayPath.targetRoomId',
                message: 'Town map doorway must omit targetRoomId or set it to null.',
              ),
            );
          }
        case null:
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$doorwayPath.targetKind',
              message: 'Doorway must have a valid targetKind.',
            ),
          );
      }

      final labelKey = doorway['labelKey'];
      if (labelKey != null &&
          (labelKey is! String || !signs.containsKey(labelKey))) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$doorwayPath.labelKey',
            message: 'Doorway labelKey must identify a known sign.',
          ),
        );
      }

      final rect = _validateRect(
        doorway,
        path: doorwayPath,
        outOfBoundsCode: 'doorway_out_of_bounds',
        sizeW: sizeW,
        sizeH: sizeH,
        issues: issues,
      );

      final id = doorway['id'];
      if (issues.length == issueCountBefore &&
          id is String &&
          id.trim().isNotEmpty &&
          direction != null &&
          targetKind != null &&
          rect != null) {
        doorways.add(
          TownRoomDoorway(
            id: id,
            targetKind: targetKind,
            targetRoomId: targetRoomId is String ? targetRoomId : null,
            x: rect.x,
            y: rect.y,
            w: rect.w,
            h: rect.h,
            direction: direction,
            labelKey: labelKey is String ? labelKey : null,
          ),
        );
      }
    }
    return doorways;
  }

  List<TownPoint> _validateWalkablePolygon(
    Object? rawPoly, {
    required String roomId,
    required String path,
    required int? sizeW,
    required int? sizeH,
    required List<TownPackValidationIssue> issues,
  }) {
    if (rawPoly is! List || rawPoly.length < 3) {
      issues.add(
        TownPackValidationIssue(
          code: 'empty_walkable_polygon',
          path: path,
          message:
              'Room "$roomId" walkablePolygon must contain at least 3 vertices.',
        ),
      );
      return const [];
    }

    final points = <TownPoint>[];
    var allPointsOk = true;
    for (var i = 0; i < rawPoly.length; i++) {
      final pt = _readPoint(rawPoly[i]);
      if (pt == null) {
        allPointsOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'empty_walkable_polygon',
            path: '$path[$i]',
            message:
                'Room "$roomId" walkablePolygon vertex $i must have finite numeric x and y.',
          ),
        );
        continue;
      }
      if (sizeW != null &&
          sizeH != null &&
          (pt.x < 0 || pt.x > sizeW || pt.y < 0 || pt.y > sizeH)) {
        allPointsOk = false;
        issues.add(
          TownPackValidationIssue(
            code: 'empty_walkable_polygon',
            path: '$path[$i]',
            message:
                'Room "$roomId" walkablePolygon vertex (${pt.x}, ${pt.y}) is outside [0, $sizeW] x [0, $sizeH].',
          ),
        );
        continue;
      }
      points.add(pt);
    }

    if (allPointsOk && points.length >= 3) {
      var twiceArea = 0.0;
      for (var i = 0; i < points.length; i++) {
        final a = points[i];
        final b = points[(i + 1) % points.length];
        twiceArea += a.x * b.y - b.x * a.y;
      }
      if (twiceArea.abs() <= 1e-9) {
        issues.add(
          TownPackValidationIssue(
            code: 'empty_walkable_polygon',
            path: path,
            message: 'Room "$roomId" walkablePolygon has zero/collinear area.',
          ),
        );
      }
    }

    return points;
  }

  List<TownTouchArea> _validateTouchAreas(
    Object? rawList, {
    required String roomId,
    required String path,
    required int? sizeW,
    required int? sizeH,
    required Map<String, TownItem> items,
    required List<TownPackValidationIssue> issues,
  }) {
    if (rawList == null) return const [];
    if (rawList is! List) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: path,
          message: 'Room "$roomId" touchAreas must be a JSON array.',
        ),
      );
      return const [];
    }

    final areas = <TownTouchArea>[];
    final seenIds = <String>{};
    for (var i = 0; i < rawList.length; i++) {
      final rawElem = rawList[i];
      final elemPath = '$path[$i]';
      if (rawElem is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: elemPath,
            message: 'Touch area must be a JSON object.',
          ),
        );
        continue;
      }
      final map = _stringKeyMap(rawElem);
      var ok = true;

      final id = map['id'];
      if (id is! String || id.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.id',
            message: 'Touch area must have a non-empty string id.',
          ),
        );
      } else if (!seenIds.add(id)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$elemPath.id',
            message: 'Duplicate touchArea id "$id" in room "$roomId".',
          ),
        );
      }

      String? itemId;
      if (map.containsKey('itemId') && map['itemId'] != null) {
        final rawItemId = map['itemId'];
        if (rawItemId is! String ||
            rawItemId.trim().isEmpty ||
            !items.containsKey(rawItemId)) {
          ok = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_room_layout',
              path: '$elemPath.itemId',
              message:
                  'Touch area in room "$roomId" references unknown itemId "$rawItemId".',
            ),
          );
        } else {
          itemId = rawItemId;
        }
      }

      final rect = _validateRect(
        map,
        path: elemPath,
        outOfBoundsCode: 'touch_area_out_of_bounds',
        sizeW: sizeW,
        sizeH: sizeH,
        issues: issues,
      );
      if (rect == null) ok = false;

      if (ok && id is String && rect != null) {
        areas.add(
          TownTouchArea(
            id: id,
            itemId: itemId,
            x: rect.x,
            y: rect.y,
            w: rect.w,
            h: rect.h,
          ),
        );
      }
    }
    return areas;
  }

  List<TownSignAnchor> _validateSignAnchors(
    Object? rawList, {
    required String roomId,
    required String path,
    required int? sizeW,
    required int? sizeH,
    required Map<String, String> signs,
    required List<TownPackValidationIssue> issues,
  }) {
    if (rawList == null) return const [];
    if (rawList is! List) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: path,
          message: 'Room "$roomId" signAnchors must be a JSON array.',
        ),
      );
      return const [];
    }

    final anchors = <TownSignAnchor>[];
    final seenIds = <String>{};
    for (var i = 0; i < rawList.length; i++) {
      final rawElem = rawList[i];
      final elemPath = '$path[$i]';
      if (rawElem is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: elemPath,
            message: 'Sign anchor must be a JSON object.',
          ),
        );
        continue;
      }
      final map = _stringKeyMap(rawElem);
      var ok = true;

      final id = map['id'];
      if (id is! String || id.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.id',
            message: 'Sign anchor must have a non-empty string id.',
          ),
        );
      } else if (!seenIds.add(id)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$elemPath.id',
            message: 'Duplicate signAnchor id "$id" in room "$roomId".',
          ),
        );
      }

      final textKey = map['textKey'];
      if (textKey is! String ||
          textKey.trim().isEmpty ||
          (signs[textKey] ?? '').trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.textKey',
            message:
                'Sign anchor in room "$roomId" references missing or empty sign "$textKey".',
          ),
        );
      }

      final rect = _validateRect(
        map,
        path: elemPath,
        outOfBoundsCode: 'sign_anchor_out_of_bounds',
        sizeW: sizeW,
        sizeH: sizeH,
        issues: issues,
      );
      if (rect == null) ok = false;

      if (ok && id is String && textKey is String && rect != null) {
        anchors.add(
          TownSignAnchor(
            id: id,
            textKey: textKey,
            x: rect.x,
            y: rect.y,
            w: rect.w,
            h: rect.h,
          ),
        );
      }
    }
    return anchors;
  }

  Map<String, TownPoint> _validateSpots(
    Object? rawSpots, {
    required String roomId,
    required String path,
    required int? sizeW,
    required int? sizeH,
    required List<TownPackValidationIssue> issues,
  }) {
    if (rawSpots == null) return const {};
    if (rawSpots is! Map) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: path,
          message: 'Room "$roomId" spots must be a JSON object.',
        ),
      );
      return const {};
    }

    final spots = <String, TownPoint>{};
    for (final entry in rawSpots.entries) {
      final key = entry.key;
      final spotPath = '$path.$key';
      if (key is! String || key.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: spotPath,
            message: 'Spot key in room "$roomId" must be a non-empty string.',
          ),
        );
        continue;
      }
      final pt = _readPoint(entry.value);
      if (pt == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: spotPath,
            message:
                'Spot "$key" in room "$roomId" must have finite numeric x and y.',
          ),
        );
        continue;
      }
      if (sizeW != null &&
          sizeH != null &&
          (pt.x < 0 || pt.x > sizeW || pt.y < 0 || pt.y > sizeH)) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: spotPath,
            message:
                'Spot "$key" (${pt.x}, ${pt.y}) in room "$roomId" is outside [0, $sizeW] x [0, $sizeH].',
          ),
        );
        continue;
      }
      spots[key] = pt;
    }
    return spots;
  }

  List<TownOverlaySpec> _validateDynamicOverlays(
    Object? rawList, {
    required String roomId,
    required String path,
    required int? sizeW,
    required int? sizeH,
    required List<TownPackValidationIssue> issues,
  }) {
    if (rawList == null) return const [];
    if (rawList is! List) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: path,
          message: 'Room "$roomId" dynamicOverlays must be a JSON array.',
        ),
      );
      return const [];
    }

    final overlays = <TownOverlaySpec>[];
    final seenIds = <String>{};
    for (var i = 0; i < rawList.length; i++) {
      final rawElem = rawList[i];
      final elemPath = '$path[$i]';
      if (rawElem is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: elemPath,
            message: 'Dynamic overlay must be a JSON object.',
          ),
        );
        continue;
      }
      final map = _stringKeyMap(rawElem);
      var ok = true;

      final id = map['id'];
      if (id is! String || id.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.id',
            message: 'Dynamic overlay must have a non-empty string id.',
          ),
        );
      } else if (!seenIds.add(id)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'duplicate_id',
            path: '$elemPath.id',
            message: 'Duplicate dynamicOverlay id "$id" in room "$roomId".',
          ),
        );
      }

      final kind = map['kind'];
      if (kind is! String || kind.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.kind',
            message: 'Dynamic overlay must have a non-empty string kind.',
          ),
        );
      }

      final stateFlag = map['stateFlag'];
      if (stateFlag is! String || stateFlag.trim().isEmpty) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: '$elemPath.stateFlag',
            message: 'Dynamic overlay must have a non-empty string stateFlag.',
          ),
        );
      }

      final pt = _readPoint(map);
      if (pt == null) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: elemPath,
            message: 'Dynamic overlay must have finite numeric x and y.',
          ),
        );
      } else if (sizeW != null &&
          sizeH != null &&
          (pt.x < 0 || pt.x > sizeW || pt.y < 0 || pt.y > sizeH)) {
        ok = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_room_layout',
            path: elemPath,
            message:
                'Dynamic overlay (${pt.x}, ${pt.y}) in room "$roomId" is outside [0, $sizeW] x [0, $sizeH].',
          ),
        );
      }

      if (ok &&
          id is String &&
          kind is String &&
          stateFlag is String &&
          pt != null) {
        overlays.add(
          TownOverlaySpec(
            id: id,
            kind: kind,
            stateFlag: stateFlag,
            x: pt.x,
            y: pt.y,
          ),
        );
      }
    }
    return overlays;
  }

  ({double x, double y, double w, double h})? _validateRect(
    Map<String, Object?> raw, {
    required String path,
    required String outOfBoundsCode,
    required int? sizeW,
    required int? sizeH,
    required List<TownPackValidationIssue> issues,
  }) {
    final x = _readFiniteDouble(raw['x']);
    final y = _readFiniteDouble(raw['y']);
    final w = _readFiniteDouble(raw['w']);
    final h = _readFiniteDouble(raw['h']);
    if (x == null || y == null || w == null || h == null) {
      issues.add(
        TownPackValidationIssue(
          code: outOfBoundsCode,
          path: path,
          message: 'Bounds must have finite numeric x, y, w, h.',
        ),
      );
      return null;
    }
    if (w <= 0 || h <= 0 || x < 0 || y < 0) {
      issues.add(
        TownPackValidationIssue(
          code: outOfBoundsCode,
          path: path,
          message:
              'Bounds ($x, $y, $w, $h) must have w > 0, h > 0, x >= 0, y >= 0.',
        ),
      );
      return null;
    }
    if (sizeW != null && sizeH != null && (x + w > sizeW || y + h > sizeH)) {
      issues.add(
        TownPackValidationIssue(
          code: outOfBoundsCode,
          path: path,
          message:
              'Bounds ($x, $y, $w, $h) exceed room dimensions ${sizeW}x$sizeH.',
        ),
      );
      return null;
    }
    return (x: x, y: y, w: w, h: h);
  }

  List<TownDialogueRule> _validateDialogueRules(
    Map<String, Map<String, Object?>> rawRules, {
    required Map<String, TownItem> items,
    required Map<int, Map<String, String>> countWords,
    required List<TownPackValidationIssue> issues,
  }) {
    final result = <TownDialogueRule>[];

    for (final entry in rawRules.entries) {
      final id = entry.key;
      final raw = entry.value;
      final path = 'dialogueRules.$id';
      final issueCountBefore = issues.length;

      if (id.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.id',
            message: 'Dialogue rule id must be non-empty.',
          ),
        );
      }

      final rawTemplate = raw['template'];
      String? template;
      if (rawTemplate is! String || rawTemplate.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.template',
            message: 'Dialogue rule "$id" must have a non-empty template.',
          ),
        );
      } else {
        template = rawTemplate;
      }

      String? clipId;
      if (raw['clipId'] != null) {
        final rawClip = raw['clipId'];
        if (rawClip is! String || rawClip.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.clipId',
              message:
                  'Dialogue rule "$id" clipId must be a non-empty string when present.',
            ),
          );
        } else {
          clipId = rawClip;
        }
      }

      var cooldownTicks = 0;
      if (raw['cooldownTicks'] != null) {
        final rawCooldown = raw['cooldownTicks'];
        if (rawCooldown is! int || rawCooldown < 0) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.cooldownTicks',
              message:
                  'Dialogue rule "$id" cooldownTicks must be a non-negative integer.',
            ),
          );
        } else {
          cooldownTicks = rawCooldown;
        }
      }

      String? dueWordSlot;
      if (raw['dueWordSlot'] != null) {
        final rawSlot = raw['dueWordSlot'];
        if (rawSlot is! String || rawSlot.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.dueWordSlot',
              message:
                  'Dialogue rule "$id" dueWordSlot must be a non-empty string when present.',
            ),
          );
        } else {
          dueWordSlot = rawSlot;
        }
      }

      var criteria = <String, Object?>{};
      if (raw['criteria'] != null) {
        final rawCriteria = raw['criteria'];
        if (rawCriteria is! Map) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.criteria',
              message: 'Dialogue rule "$id" criteria must be a JSON object.',
            ),
          );
        } else {
          criteria = _stringKeyMap(rawCriteria);
        }
      }

      final placeholders = template == null
          ? const <_TemplatePlaceholder>[]
          : _parseTemplatePlaceholders(template, '$path.template', issues);

      if (placeholders != null) {
        _checkGradedDueWordCount(
          ruleId: id,
          path: path,
          raw: raw,
          criteria: criteria,
          dueWordSlot: dueWordSlot,
          placeholders: placeholders,
          issues: issues,
        );

        _checkMorphologicalForms(
          ruleId: id,
          path: path,
          criteria: criteria,
          placeholders: placeholders,
          items: items,
          countWords: countWords,
          issues: issues,
        );
      } else {
        // Still validate item-scoped criteria even if template braces were malformed.
        _resolveEligibleItems(
          ruleId: id,
          path: '$path.criteria',
          criteria: criteria,
          items: items,
          issues: issues,
        );
      }

      if (issues.length == issueCountBefore && template != null) {
        result.add(
          TownDialogueRule(
            id: id,
            criteria: criteria,
            template: template,
            clipId: clipId,
            cooldownTicks: cooldownTicks,
            dueWordSlot: dueWordSlot,
          ),
        );
      }
    }

    return result;
  }

  List<_TemplatePlaceholder>? _parseTemplatePlaceholders(
    String template,
    String path,
    List<TownPackValidationIssue> issues,
  ) {
    final result = <_TemplatePlaceholder>[];
    var i = 0;
    while (i < template.length) {
      final ch = template.codeUnitAt(i);
      if (ch == 0x7D /* } */ ) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: path,
            message: 'Unmatched "}" at offset $i in template "$template".',
          ),
        );
        return null;
      }
      if (ch == 0x7B /* { */ ) {
        final closeIndex = template.indexOf('}', i + 1);
        final nextOpen = template.indexOf('{', i + 1);
        if (closeIndex == -1 || (nextOpen != -1 && nextOpen < closeIndex)) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: path,
              message: 'Unmatched "{" at offset $i in template "$template".',
            ),
          );
          return null;
        }
        final inner = template.substring(i + 1, closeIndex);
        if (inner.isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: path,
              message: 'Empty placeholder "{}" in template "$template".',
            ),
          );
          return null;
        }
        final match = _placeholderInnerRe.firstMatch(inner);
        if (match == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: path,
              message:
                  'Invalid placeholder "{$inner}" in template "$template".',
            ),
          );
          return null;
        }
        result.add(
          _TemplatePlaceholder(root: match.group(1)!, modifier: match.group(2)),
        );
        i = closeIndex + 1;
      } else {
        i++;
      }
    }
    return result;
  }

  void _checkGradedDueWordCount({
    required String ruleId,
    required String path,
    required Map<String, Object?> raw,
    required Map<String, Object?> criteria,
    required String? dueWordSlot,
    required List<_TemplatePlaceholder> placeholders,
    required List<TownPackValidationIssue> issues,
  }) {
    final promptKind = criteria['promptKind'];
    final isGraded =
        dueWordSlot != null ||
        raw['dueWordSlots'] != null ||
        criteria['dueWordSlots'] != null ||
        criteria['graded'] == true ||
        promptKind == 'listening' ||
        promptKind == 'speaking' ||
        placeholders.any((p) {
          final lower = p.root.toLowerCase();
          return lower.startsWith('dueword') || lower.startsWith('due_word');
        });

    if (!isGraded) return;

    if (dueWordSlot != null && _dueSlotDelimiterRe.hasMatch(dueWordSlot)) {
      issues.add(
        TownPackValidationIssue(
          code: 'multiple_due_words',
          path: '$path.dueWordSlot',
          message:
              'Graded rule "$ruleId" dueWordSlot "$dueWordSlot" contains multiple slots.',
        ),
      );
      return;
    }

    final maxDue = criteria['maxDueWords'];
    final dueCount = criteria['dueWordCount'];
    if ((maxDue is num && maxDue > 1) || (dueCount is num && dueCount > 1)) {
      issues.add(
        TownPackValidationIssue(
          code: 'multiple_due_words',
          path: '$path.criteria',
          message: 'Graded rule "$ruleId" declares more than 1 due word.',
        ),
      );
      return;
    }

    final distinctSlots = <String>{};
    if (dueWordSlot != null) {
      distinctSlots.add(dueWordSlot);
    }

    void addSlotsField(Object? value) {
      if (value is List) {
        for (final entry in value) {
          if (entry is String && entry.trim().isNotEmpty) {
            distinctSlots.add(entry.trim());
          }
        }
      } else if (value is String && value.trim().isNotEmpty) {
        for (final part in value.trim().split(_dueSlotSplitRe)) {
          if (part.isNotEmpty) {
            distinctSlots.add(part);
          }
        }
      }
    }

    addSlotsField(raw['dueWordSlots']);
    addSlotsField(criteria['dueWordSlots']);

    for (final p in placeholders) {
      if (_contextSlots.contains(p.root)) continue;
      if (p.modifier == null && _implicitItemForms.contains(p.root)) continue;
      distinctSlots.add(p.root);
    }

    if (distinctSlots.length > 1) {
      issues.add(
        TownPackValidationIssue(
          code: 'multiple_due_words',
          path: path,
          message:
              'Graded rule "$ruleId" binds ${distinctSlots.length} due word slots '
              '(${distinctSlots.join(', ')}); at most 1 is allowed.',
        ),
      );
    }
  }

  void _checkMorphologicalForms({
    required String ruleId,
    required String path,
    required Map<String, Object?> criteria,
    required List<_TemplatePlaceholder> placeholders,
    required Map<String, TownItem> items,
    required Map<int, Map<String, String>> countWords,
    required List<TownPackValidationIssue> issues,
  }) {
    final eligibleItems = _resolveEligibleItems(
      ruleId: ruleId,
      path: '$path.criteria',
      criteria: criteria,
      items: items,
      issues: issues,
    );

    final requiredForms = <String>{};
    for (final p in placeholders) {
      if (p.modifier != null && !_contextSlots.contains(p.root)) {
        requiredForms.add(p.modifier!);
      } else if (p.modifier == null && _implicitItemForms.contains(p.root)) {
        requiredForms.add(p.root);
      }
    }

    final rawRequiredForms = criteria['requiredForms'];
    if (rawRequiredForms != null) {
      if (rawRequiredForms is! List) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.criteria.requiredForms',
            message:
                'Dialogue rule "$ruleId" criteria.requiredForms must be a list of strings.',
          ),
        );
      } else {
        for (var i = 0; i < rawRequiredForms.length; i++) {
          final f = rawRequiredForms[i];
          if (f is! String || f.trim().isEmpty) {
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_dialogue_rule',
                path: '$path.criteria.requiredForms[$i]',
                message:
                    'Dialogue rule "$ruleId" requiredForms entries must be non-empty strings.',
              ),
            );
          } else {
            requiredForms.add(f);
          }
        }
      }
    }

    final hasCountPlaceholder = placeholders.any((p) => p.root == 'count');
    final genderRequiredCounts = <int>[];
    if (hasCountPlaceholder) {
      for (var n = 1; n <= 5; n++) {
        final formsForN = countWords[n];
        if (formsForN == null) {
          issues.add(
            TownPackValidationIssue(
              code: 'missing_morphological_form',
              path: path,
              message:
                  'Rule "$ruleId" uses {count}, but countWords[$n] is missing.',
            ),
          );
        } else if (!formsForN.containsKey('default')) {
          genderRequiredCounts.add(n);
        }
      }

      final hasBareItemSlot = placeholders.any(
        (p) =>
            p.modifier == null &&
            !_contextSlots.contains(p.root) &&
            !_implicitItemForms.contains(p.root),
      );
      if (hasBareItemSlot) {
        requiredForms.add('singular');
        requiredForms.add('plural');
      }
    }

    final needsMorphCheck =
        requiredForms.isNotEmpty || genderRequiredCounts.isNotEmpty;
    if (!needsMorphCheck) return;

    if (eligibleItems == null) {
      // Invalid item-scoped criteria already recorded as invalid_dialogue_rule.
      return;
    }

    if (eligibleItems.isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: 'missing_morphological_form',
          path: path,
          message:
              'Rule "$ruleId" requires morphological forms (${requiredForms.join(', ')}), '
              'but no eligible items match its criteria.',
        ),
      );
      return;
    }

    for (final item in eligibleItems) {
      for (final form in requiredForms) {
        if ((item.forms[form] ?? '').trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'missing_morphological_form',
              path: '$path.forms.$form',
              message:
                  'Rule "$ruleId" requires form "$form", missing on eligible item "${item.id}".',
            ),
          );
        }
      }

      if (genderRequiredCounts.isNotEmpty) {
        final itemGender = (item.forms['gender'] ?? '').trim();
        for (final n in genderRequiredCounts) {
          final countMap = countWords[n]!;
          if (itemGender.isEmpty || !countMap.containsKey(itemGender)) {
            issues.add(
              TownPackValidationIssue(
                code: 'missing_morphological_form',
                path: '$path.forms.gender',
                message:
                    'Rule "$ruleId" uses {count} and countWords[$n] lacks "default", '
                    'so item "${item.id}" needs a "gender" form matching one of '
                    '(${countMap.keys.join(', ')}).',
              ),
            );
          }
        }
      }
    }
  }

  List<TownItem>? _resolveEligibleItems({
    required String ruleId,
    required String path,
    required Map<String, Object?> criteria,
    required Map<String, TownItem> items,
    required List<TownPackValidationIssue> issues,
  }) {
    var criteriaValid = true;

    String? requiredItemId;
    if (criteria.containsKey('itemId') && criteria['itemId'] != null) {
      final rawId = criteria['itemId'];
      if (rawId is! String ||
          rawId.trim().isEmpty ||
          !items.containsKey(rawId)) {
        criteriaValid = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.itemId',
            message:
                'Dialogue rule "$ruleId" references unknown itemId "$rawId".',
          ),
        );
      } else {
        requiredItemId = rawId;
      }
    }

    Set<String>? requiredItemIds;
    if (criteria.containsKey('itemIds') && criteria['itemIds'] != null) {
      final rawIds = criteria['itemIds'];
      if (rawIds is! List) {
        criteriaValid = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.itemIds',
            message:
                'Dialogue rule "$ruleId" criteria.itemIds must be a list of strings.',
          ),
        );
      } else {
        final ids = <String>{};
        for (var i = 0; i < rawIds.length; i++) {
          final entryId = rawIds[i];
          if (entryId is! String ||
              entryId.trim().isEmpty ||
              !items.containsKey(entryId)) {
            criteriaValid = false;
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_dialogue_rule',
                path: '$path.itemIds[$i]',
                message:
                    'Dialogue rule "$ruleId" references unknown itemIds entry "$entryId".',
              ),
            );
          } else {
            ids.add(entryId);
          }
        }
        requiredItemIds = ids;
      }
    }

    Set<String>? readStringOrList(String key) {
      if (!criteria.containsKey(key) || criteria[key] == null) return null;
      final val = criteria[key];
      if (val is String) {
        if (val.trim().isEmpty) {
          criteriaValid = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.$key',
              message:
                  'Dialogue rule "$ruleId" criteria.$key must be non-empty.',
            ),
          );
          return null;
        }
        return {val};
      }
      if (val is List) {
        final set = <String>{};
        for (var i = 0; i < val.length; i++) {
          final elem = val[i];
          if (elem is! String || elem.trim().isEmpty) {
            criteriaValid = false;
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_dialogue_rule',
                path: '$path.$key[$i]',
                message:
                    'Dialogue rule "$ruleId" criteria.$key entries must be non-empty strings.',
              ),
            );
          } else {
            set.add(elem);
          }
        }
        return set;
      }
      criteriaValid = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.$key',
          message:
              'Dialogue rule "$ruleId" criteria.$key must be a string or list of strings.',
        ),
      );
      return null;
    }

    final kinds = readStringOrList('itemKind');
    final levels = readStringOrList('itemLevel');
    final areas = readStringOrList('itemArea');
    final situations = readStringOrList('itemSituationId');
    final tiers = readStringOrList('itemSpeakingTier');

    String? singleTag;
    if (criteria.containsKey('itemTag') && criteria['itemTag'] != null) {
      final rawTag = criteria['itemTag'];
      if (rawTag is! String || rawTag.trim().isEmpty) {
        criteriaValid = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.itemTag',
            message:
                'Dialogue rule "$ruleId" criteria.itemTag must be a non-empty string.',
          ),
        );
      } else {
        singleTag = rawTag;
      }
    }

    Set<String>? multiTags;
    if (criteria.containsKey('itemTags') && criteria['itemTags'] != null) {
      final rawTags = criteria['itemTags'];
      if (rawTags is! List) {
        criteriaValid = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.itemTags',
            message:
                'Dialogue rule "$ruleId" criteria.itemTags must be a list of strings.',
          ),
        );
      } else {
        final tags = <String>{};
        for (var i = 0; i < rawTags.length; i++) {
          final t = rawTags[i];
          if (t is! String || t.trim().isEmpty) {
            criteriaValid = false;
            issues.add(
              TownPackValidationIssue(
                code: 'invalid_dialogue_rule',
                path: '$path.itemTags[$i]',
                message:
                    'Dialogue rule "$ruleId" criteria.itemTags entries must be non-empty strings.',
              ),
            );
          } else {
            tags.add(t);
          }
        }
        multiTags = tags;
      }
    }

    bool? isCore;
    if (criteria.containsKey('itemIsCore') && criteria['itemIsCore'] != null) {
      final rawCore = criteria['itemIsCore'];
      if (rawCore is! bool) {
        criteriaValid = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.itemIsCore',
            message:
                'Dialogue rule "$ruleId" criteria.itemIsCore must be a boolean.',
          ),
        );
      } else {
        isCore = rawCore;
      }
    }

    if (!criteriaValid) return null;

    return [
      for (final item in items.values)
        if ((requiredItemId == null || item.id == requiredItemId) &&
            (requiredItemIds == null || requiredItemIds.contains(item.id)) &&
            (kinds == null || kinds.contains(item.kind.name)) &&
            (levels == null || levels.contains(item.level.name)) &&
            (areas == null ||
                (item.area != null && areas.contains(item.area!.name))) &&
            (situations == null ||
                (item.situationId != null &&
                    situations.contains(item.situationId))) &&
            (tiers == null || tiers.contains(item.speakingTier.name)) &&
            (singleTag == null || item.tags.contains(singleTag)) &&
            (multiTags == null || item.tags.containsAll(multiTags)) &&
            (isCore == null || item.isCore == isCore))
          item,
    ];
  }

  Map<String, TownAudioEntry> _validateAudioManifest(
    Map<String, Map<String, Object?>> rawEntries,
    List<TownPackValidationIssue> issues,
  ) {
    final result = <String, TownAudioEntry>{};

    for (final entry in rawEntries.entries) {
      final clipId = entry.key;
      final raw = entry.value;
      final path = 'audioManifest.$clipId';
      final issueCountBefore = issues.length;

      if (clipId.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_audio_manifest',
            path: '$path.clipId',
            message: 'Audio entry clipId must be a non-empty string.',
          ),
        );
      }

      final audioPath = raw['path'];
      if (audioPath is! String || audioPath.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_audio_manifest',
            path: '$path.path',
            message: 'Audio entry "$clipId" must have a non-empty string path.',
          ),
        );
      }

      String? optionalString(String key) {
        final val = raw[key];
        if (val == null) return null;
        if (val is! String) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$path.$key',
              message:
                  'Audio entry "$clipId" field "$key" must be a string when present.',
            ),
          );
          return null;
        }
        return val;
      }

      final speakerId = optionalString('speakerId');
      final voiceId = optionalString('voiceId');
      final text = optionalString('text');
      final style = optionalString('style');
      final recordedVoice = optionalString('recordedVoice');

      var metadata = const <String, Object?>{};
      if (raw['metadata'] != null) {
        final rawMeta = raw['metadata'];
        if (rawMeta is! Map) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_audio_manifest',
              path: '$path.metadata',
              message:
                  'Audio entry "$clipId" metadata must be a JSON object when present.',
            ),
          );
        } else {
          metadata = _stringKeyMap(rawMeta);
        }
      }

      if (recordedVoice != null && recordedVoice.trim().isNotEmpty) {
        metadata = {
          ...metadata,
          'recordedVoice': recordedVoice,
          if (metadata['recorded'] != false) 'recorded': true,
        };
      }

      if (issues.length == issueCountBefore && audioPath is String) {
        result[clipId] = TownAudioEntry(
          clipId: clipId,
          path: audioPath,
          speakerId: speakerId,
          voiceId: voiceId,
          text: text,
          style: style,
          metadata: metadata,
        );
      }
    }

    return result;
  }

  List<String> _validateNonEmptyStringList(
    Object? raw, {
    required String path,
    required String code,
    required List<TownPackValidationIssue> issues,
  }) {
    if (raw == null) return const [];
    if (raw is! List) {
      issues.add(
        TownPackValidationIssue(
          code: code,
          path: path,
          message: '"$path" must be a JSON array.',
        ),
      );
      return const [];
    }
    final result = <String>[];
    for (var i = 0; i < raw.length; i++) {
      final elem = raw[i];
      if (elem is! String || elem.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: code,
            path: '$path[$i]',
            message: '"$path[$i]" must be a non-empty string.',
          ),
        );
      } else {
        result.add(elem);
      }
    }
    return result;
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

  Map<String, Object?> _stringKeyMap(Map<Object?, Object?> source) => {
    for (final entry in source.entries) entry.key.toString(): entry.value,
  };

  T? _parseEnum<T extends Enum>(List<T> values, Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }

  double? _readFiniteDouble(Object? raw) =>
      raw is num && raw.isFinite ? raw.toDouble() : null;

  TownPoint? _readPoint(Object? raw) {
    if (raw is! Map) return null;
    final x = _readFiniteDouble(raw['x']);
    final y = _readFiniteDouble(raw['y']);
    if (x == null || y == null) return null;
    return (x: x, y: y);
  }
}

final class _ParsedManifest {
  _ParsedManifest({
    required this.packCode,
    required this.extendsPackCode,
    required this.fileOverrides,
    required this.roomPaths,
    required this.language,
    required this.signs,
  });

  final String packCode;
  final String? extendsPackCode;
  final Map<String, String> fileOverrides;
  final List<String> roomPaths;
  final Map<String, Object?>? language;
  final Map<String, Object?>? signs;
}

final class _PlacesLayer {
  _PlacesLayer({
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

final class _LayerData {
  _LayerData({
    required this.packCode,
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
    required this.manifestPath,
    required this.placesPath,
    required this.signsPath,
    required this.numbersPath,
  });

  final String packCode;
  final Map<String, Object?>? language;
  final Map<String, Object?>? manifestSigns;
  final Map<String, Map<String, Object?>>? items;
  final _PlacesLayer? places;
  final Map<String, Map<String, Object?>>? npcs;
  final Map<String, Map<String, Object?>>? dialogueRules;
  final Map<String, Map<String, Object?>> rooms;
  final Map<String, Object?>? numbers;
  final Map<String, Object?>? fileSigns;
  final Map<String, Map<String, Object?>>? audioManifest;
  final String manifestPath;
  final String placesPath;
  final String signsPath;
  final String numbersPath;
}

final class _MergedPackData {
  _MergedPackData({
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
}

final class _TemplatePlaceholder {
  const _TemplatePlaceholder({required this.root, this.modifier});

  final String root;
  final String? modifier;
}
