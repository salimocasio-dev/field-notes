part of '../town_pack_loader.dart';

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
      final parsedLevel = _parseEnum(CefrLevel.values, raw['lockedUntilLevel']);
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
            message: 'NPC "$id" references unknown homeBuildingId "$rawHome".',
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
    if (spriteId != null && (spriteId is! String || spriteId.trim().isEmpty)) {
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
