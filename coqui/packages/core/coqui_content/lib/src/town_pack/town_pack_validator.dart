part of '../town_pack_loader.dart';

const _roomSublistFields = {
  'touchAreas',
  'signAnchors',
  'dynamicOverlays',
  'doorways',
};

final RegExp _a2SituationRe = RegExp(r'^s(?:[1-9]|10)$');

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
            message: 'Item "$id" has invalid speakingTier "$rawSpeakingTier".',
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

T? _parseEnum<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}
