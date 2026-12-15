import 'package:coqui_content/src/town_pack/town_pack_data.dart'
    show MergedTownPackData;
import 'package:coqui_content/src/town_pack/town_pack_dialogue_validator.dart'
    show validateDialogueRules;
import 'package:coqui_content/src/town_pack/town_pack_json.dart'
    show parseEnum, stringKeyMap, validateNonEmptyStringList;
import 'package:coqui_content/src/town_pack/town_pack_layout_validator.dart'
    show validateLayout, validateNpcs;
import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show LoadedTownPack, TownAudioEntry, TownPackValidationIssue;
import 'package:coqui_content/src/town_pack/town_pack_room_validator.dart'
    show validateRooms;
import 'package:coqui_contracts/coqui_contracts.dart';

final RegExp _a2SituationRe = RegExp(r'^s(?:[1-9]|10)$');

LoadedTownPack? validateMergedPack({
  required String packCode,
  required String? extendsPackCode,
  required List<String> inheritanceChain,
  required MergedTownPackData merged,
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
  final buildingIds = merged.buildings.keys.toSet();
  final rooms = validateRooms(
    merged.rooms,
    buildingIds: buildingIds,
    itemIds: items.keys.toSet(),
    signs: signs,
    issues: issues,
  );
  final layout = validateLayout(
    merged.nodes,
    merged.streets,
    merged.buildings,
    roomIds: merged.rooms.keys.toSet(),
    issues: issues,
  );
  final npcs = validateNpcs(
    merged.npcs,
    buildingIds: buildingIds,
    rooms: rooms,
    requireRoomSchedule: packCode == 'es',
    issues: issues,
  );
  final dialogueRules = validateDialogueRules(
    merged.dialogueRules,
    items: items,
    countWords: numbersResult.countWords,
    issues: issues,
  );
  final audioManifest = _validateAudioManifest(merged.audioManifest, issues);
  final houseTurns = merged.houseTurns;
  if (houseTurns != null) {
    _validateHouseTurns(
      houseTurns,
      path: merged.houseTurnsPath!,
      items: items,
      dialogueRules: dialogueRules,
      issues: issues,
    );
  }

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
    houseTurns: houseTurns,
    castVoices: merged.castVoices,
  );
}

void _validateHouseTurns(
  HouseTurns houseTurns, {
  required String path,
  required Map<String, TownItem> items,
  required List<TownDialogueRule> dialogueRules,
  required List<TownPackValidationIssue> issues,
}) {
  final houseBeats = {
    for (final rule in dialogueRules)
      if (rule.criteria['quest'] == 'house_v4')
        if (rule.criteria['beat'] case final String beat) beat,
  };

  void checkItem(String itemId, String fieldPath) {
    if (items.containsKey(itemId)) return;
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_house_turns',
        path: fieldPath,
        message: 'Item "$itemId" must exist in items.',
      ),
    );
  }

  void checkLine(String lineKey, String fieldPath) {
    if (houseBeats.contains(lineKey)) return;
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_house_turns',
        path: fieldPath,
        message:
            'Line key "$lineKey" must match a dialogue rule with criteria.quest "house_v4" and criteria.beat "$lineKey".',
      ),
    );
  }

  for (final (slotIndex, slot) in houseTurns.slots.indexed) {
    final slotPath = '$path.slots[$slotIndex]';
    for (final (index, option) in slot.options.indexed) {
      final optionPath = '$slotPath.options[$index]';
      checkItem(option.coreItemId, '$optionPath.coreItemId');
      for (final (bonusIndex, itemId) in option.bonusItemIds.indexed) {
        checkItem(itemId, '$optionPath.bonusItemIds[$bonusIndex]');
      }
    }
    for (final entry in slot.modelLineKeys.entries) {
      checkLine(entry.value, '$slotPath.modelLineKeys.${entry.key}');
    }
    for (final (index, redirect) in slot.redirects.indexed) {
      checkLine(
        redirect.replayLineKey,
        '$slotPath.redirects[$index].replayLineKey',
      );
    }
  }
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
      level = parseEnum(CefrLevel.values, rawLevel);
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
      kind = parseEnum(ItemKind.values, rawKind);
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
      speakingTier = parseEnum(SpeakingTier.values, rawSpeakingTier);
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
      area = parseEnum(NeedArea.values, rawArea);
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

    final synonyms = validateNonEmptyStringList(
      raw['synonyms'],
      path: '$itemPath.synonyms',
      code: 'invalid_item_field',
      issues: issues,
    );
    final tags = validateNonEmptyStringList(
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
        metadata = stringKeyMap(rawMeta);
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
          message: 'countWords key "$rawKey" must be a positive integer >= 1.',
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
