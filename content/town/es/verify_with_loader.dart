import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';

void _assert(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

Directory _findRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final marker = File('${dir.path}/content/town/es/manifest.json');
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/town/es/manifest.json from ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

bool _rectsOverlap(TownTouchArea a, TownTouchArea b) =>
    a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;

bool _pointInPolygon(double x, double y, List<TownPoint> poly) {
  var inside = false;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i];
    final b = poly[(i + 1) % poly.length];
    final cross = (x - a.x) * (b.y - a.y) - (y - a.y) * (b.x - a.x);
    final minX = a.x < b.x ? a.x : b.x;
    final maxX = a.x > b.x ? a.x : b.x;
    final minY = a.y < b.y ? a.y : b.y;
    final maxY = a.y > b.y ? a.y : b.y;
    if (cross.abs() <= 1e-9 &&
        x >= minX - 1e-9 &&
        x <= maxX + 1e-9 &&
        y >= minY - 1e-9 &&
        y <= maxY + 1e-9) {
      return true;
    }
    if (((a.y > y) != (b.y > y)) &&
        (x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x)) {
      inside = !inside;
    }
  }
  return inside;
}

final _storedCustomVoiceIdRx = RegExp(r'^voice_[a-z0-9]+$');
final _prebuiltVoiceIdRx = RegExp(r'^[A-Za-z][A-Za-z0-9_-]*$');
const _requiredCastVoiceKeys = <String>{
  'slotId',
  'characterId',
  'dialect',
  'earTrainingDialect',
  'languageCode',
  'fallbackLanguageCode',
  'voiceId',
  'voiceKind',
  'speed',
  'speedMultiplier',
  'status',
  'wave',
  'overrideDialects',
  'notes',
};

Map<String, dynamic> _deepCopyJsonMap(Map<String, dynamic> source) =>
    jsonDecode(jsonEncode(source)) as Map<String, dynamic>;

void _assertThrowsStateError(void Function() fn, String message) {
  var threw = false;
  try {
    fn();
  } on StateError {
    threw = true;
  }
  _assert(threw, message);
}

({
  Map<String, Map<String, dynamic>> byChar,
  Map<String, Map<String, dynamic>> bySlot,
})
_validateCastVoicesConfig(
  String packCode,
  Map<String, dynamic> voicesJson,
  List<dynamic> npcs,
  Map<String, dynamic> audioClips,
) {
  _assert(voicesJson['schemaVersion'] == 1, '$packCode voices schemaVersion');
  _assert(voicesJson['packCode'] == packCode, '$packCode voices packCode');
  _assert(
    voicesJson['provider'] == 'google_gemini_tts',
    '$packCode voices provider',
  );
  _assert(
    voicesJson['model'] == 'gemini-3.8-flash-tts',
    '$packCode voices model',
  );
  final rawPresets = voicesJson['speedPresets'];
  _assert(
    rawPresets is Map<String, dynamic> && rawPresets.isNotEmpty,
    '$packCode speedPresets empty',
  );
  final presets = rawPresets as Map<String, dynamic>;
  for (final presetEntry in presets.entries) {
    final pval = presetEntry.value;
    _assert(
      pval is Map<String, dynamic>,
      '$packCode.${presetEntry.key} must be map',
    );
    final presetMap = pval as Map<String, dynamic>;
    final mult = presetMap['multiplier'];
    final guidance = presetMap['styleGuidance'];
    _assert(
      mult is num && mult > 0,
      '$packCode.${presetEntry.key} invalid multiplier',
    );
    _assert(
      guidance is String && guidance.trim().isNotEmpty,
      '$packCode.${presetEntry.key} missing styleGuidance',
    );
  }
  final rawEntries = voicesJson['voices'];
  _assert(rawEntries is List<dynamic>, '$packCode voices must be list');
  final entries = rawEntries as List<dynamic>;
  final seenPairs = <String>{};
  final seenSlots = <String>{};
  final byChar = <String, Map<String, dynamic>>{};
  final bySlot = <String, Map<String, dynamic>>{};
  for (final raw in entries) {
    final entry = raw as Map<String, dynamic>;
    _assert(
      entry.keys.length == _requiredCastVoiceKeys.length &&
          entry.keys.toSet().containsAll(_requiredCastVoiceKeys),
      '$packCode entry keys mismatch',
    );
    final cid = entry['characterId'] as String;
    final dialect = entry['dialect'] as String;
    final slotId = entry['slotId'] as String;
    _assert(slotId == '${cid}__$dialect', '$packCode slotId $slotId');
    _assert(
      seenPairs.add('$cid::$dialect'),
      '$packCode duplicate ($cid, $dialect)',
    );
    _assert(seenSlots.add(slotId), '$packCode duplicate slotId $slotId');
    final speed = entry['speed'] as String;
    _assert(presets.containsKey(speed), '$packCode $slotId unknown speed');
    final preset = presets[speed] as Map<String, dynamic>;
    _assert(
      entry['speedMultiplier'] == preset['multiplier'],
      '$packCode $slotId speedMultiplier mismatch',
    );
    _assert(
      entry['overrideDialects'] is List<dynamic>,
      '$packCode $slotId overrideDialects must be list',
    );
    final status = entry['status'];
    final voiceKind = entry['voiceKind'];
    final voiceId = entry['voiceId'];
    if (status == 'active') {
      _assert(
        voiceKind == 'stored_custom' || voiceKind == 'prebuilt',
        '$packCode $slotId active voiceKind $voiceKind',
      );
      _assert(
        voiceId is String && voiceId.trim().isNotEmpty,
        '$packCode $slotId active missing voiceId',
      );
      final vid = voiceId as String;
      if (voiceKind == 'stored_custom') {
        _assert(
          _storedCustomVoiceIdRx.hasMatch(vid),
          '$packCode $slotId invalid stored_custom voiceId $vid',
        );
      } else {
        _assert(
          _prebuiltVoiceIdRx.hasMatch(vid) && !vid.startsWith('voice_'),
          '$packCode $slotId invalid prebuilt voiceId $vid',
        );
      }
    } else {
      _assert(status == 'pending', '$packCode $slotId status');
      _assert(
        voiceId == null,
        '$packCode $slotId pending voiceId must be null',
      );
      _assert(
        voiceKind == 'unassigned',
        '$packCode $slotId pending voiceKind must be unassigned',
      );
    }
    byChar[cid] = entry;
    bySlot[slotId] = entry;
  }
  for (final rawNpc in npcs) {
    final npcMap = rawNpc as Map<String, dynamic>;
    final nid = npcMap['id'] as String;
    final npcVoiceId = npcMap['voiceId'] as String;
    _assert(
      byChar.containsKey(nid),
      '$packCode/cast_voices.json missing NPC $nid',
    );
    _assert(
      bySlot.containsKey(npcVoiceId),
      '$packCode/cast_voices.json missing slotId $npcVoiceId for $nid',
    );
    _assert(
      bySlot[npcVoiceId]!['characterId'] == nid,
      '$packCode slot $npcVoiceId characterId mismatch',
    );
  }
  for (final clipEntry in audioClips.entries) {
    final clip = clipEntry.value as Map<String, dynamic>;
    final clipSlot = clip['voiceId'];
    _assert(
      clipSlot is String && bySlot.containsKey(clipSlot),
      '$packCode audio_manifest clip ${clipEntry.key} voiceId $clipSlot missing from cast_voices.json',
    );
    _assert(
      bySlot[clipSlot]!['characterId'] == clip['speakerId'],
      '$packCode audio_manifest clip ${clipEntry.key} speakerId mismatch',
    );
  }
  return (byChar: byChar, bySlot: bySlot);
}

Future<void> main() async {
  final repoRoot = _findRepoRoot();

  Future<String> diskFetch(String path) async {
    final file = File('${repoRoot.path}/$path');
    if (!file.existsSync()) {
      throw FileSystemException('File not found', file.path);
    }
    return file.readAsString();
  }

  final loader = TownPackLoader(diskFetch, basePath: 'content/town');
  final LoadedTownPack pack;
  try {
    pack = await loader.load('es');
  } on TownPackValidationException catch (e) {
    stderr.writeln('TownPackLoader failed with ${e.issues.length} issue(s):');
    for (final issue in e.issues) {
      stderr.writeln('  - $issue');
    }
    exitCode = 1;
    return;
  }

  _assert(
    pack.packCode == 'es' &&
        pack.language.code == 'es-PR' &&
        pack.language.recognitionLocale == 'es-PR',
    'es/es-PR language check',
  );
  _assert(
    pack.items.length == 923,
    'expected 923 items, got ${pack.items.length}',
  );
  for (final item in pack.items.values) {
    _assert(
      item.meaning != null &&
          item.meaning!.trim().isNotEmpty &&
          item.meaning == item.meaning!.trim(),
      '${item.id} missing non-empty trimmed meaning',
    );
  }
  final a1Items = [
    for (final i in pack.items.values)
      if (i.level == CefrLevel.a1) i,
  ];
  final a2Items = [
    for (final i in pack.items.values)
      if (i.level == CefrLevel.a2) i,
  ];
  _assert(
    a1Items.length == 497 && a2Items.length == 426,
    'a1=${a1Items.length}, a2=${a2Items.length}',
  );
  _assert(!pack.items.containsKey('item_the_night'), 'item_the_night removed');
  _assert(
    pack.items['item_night']?.lemma == 'noche' &&
        (pack.items['item_night']?.synonyms.contains('la noche') ?? false),
    'item_night covers la noche',
  );
  _assert(
    pack.items['phrase_hello']?.synonyms.contains('buenas') ?? false,
    'phrase_hello includes synonym buenas',
  );
  _assert(
    (pack.items['phrase_how_are_you']?.synonyms.contains('como estas') ??
            false) &&
        (pack.items['phrase_how_are_you']?.synonyms.contains('¿cómo está?') ??
            false) &&
        (pack.items['phrase_how_are_you']?.synonyms.contains('como esta') ??
            false),
    'phrase_how_are_you includes PR speech synonyms',
  );
  _assert(
    a1Items.every((i) => i.situationId == null) &&
        a2Items.every((i) => i.situationId != null),
    'situationId check',
  );
  final a2Active = a2Items
      .where((i) => i.speakingTier == SpeakingTier.active)
      .length;
  final a2Receptive = a2Items
      .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
      .length;
  _assert(
    a2Active >= 256 &&
        a2Active <= 298 &&
        a2Receptive >= 128 &&
        a2Receptive <= 170,
    'tier split $a2Active/$a2Receptive',
  );
  final verbForms = a2Items.where((i) => i.kind == ItemKind.verbForm).toList();
  _assert(
    verbForms.length == 48 &&
        verbForms.where((i) => i.speakingTier == SpeakingTier.active).length ==
            34 &&
        verbForms
                .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
                .length ==
            14,
    'verbForms check',
  );
  _assert(
    pack.items.values.where((i) => i.isFalseFriend).length == 33,
    '33 false friends',
  );
  _assert(
    pack.items.values.where((i) => i.tags.contains('pcic_a1_gap')).length == 14,
    '14 pcic_a1_gap',
  );
  _assert(
    pack.items.values.where((i) => i.tags.contains('pr_confirm')).length == 45,
    '45 pr_confirm',
  );
  _assert(
    pack.rooms.length == 25 &&
        pack.layout.nodes.length == 15 &&
        pack.layout.streets.length == 19 &&
        pack.layout.buildings.length == 15 &&
        pack.npcs.length == 26,
    'rooms/nodes/streets/buildings/npcs counts',
  );
  _assert(
    {for (final n in pack.npcs.values) n.voiceId}.length == 26,
    '26 unique voiceIds',
  );
  _assert(
    pack.npcs['coqui_mascota']?.level == CefrLevel.a1 &&
        pack.npcs['fonda_cook']?.level == CefrLevel.a1 &&
        pack.npcs.values.where((n) => n.level == CefrLevel.a1).length == 13 &&
        pack.npcs.values.where((n) => n.level == CefrLevel.a2).length == 9 &&
        pack.npcs.values.where((n) => n.level == CefrLevel.b1).length == 2 &&
        pack.npcs.values.where((n) => n.level == CefrLevel.b2).length == 2,
    'NPC level counts check',
  );

  const expectedA1Buildings = {
    'home',
    'family_house',
    'bus_stop',
    'grocery_store',
    'diner',
    'town_square',
    'town_park',
    'town_beach',
    'town_fort',
  };
  final actualA1Buildings = {
    for (final b in pack.layout.buildings)
      if (b.lockedUntilLevel == CefrLevel.a1 && b.unlockWords.isEmpty) b.id,
  };
  _assert(
    actualA1Buildings.length == expectedA1Buildings.length &&
        actualA1Buildings.containsAll(expectedA1Buildings),
    'A1 unlocked buildings mismatch: $actualA1Buildings',
  );

  const newA1Rooms = {
    'family_house_front',
    'family_house_living',
    'family_house_kitchen',
    'family_house_bedroom',
    'family_house_bathroom',
    'family_house_patio',
    'park_path',
    'park_grounds',
    'bus_stop_platform',
    'beach_shore',
    'beach_shade',
    'diner_interior',
    'fort_approach',
    'fort_wall',
  };
  const v1Rooms = {
    'family_house_front',
    'family_house_living',
    'family_house_kitchen',
    'family_house_bedroom',
    'family_house_bathroom',
    'family_house_patio',
    'home_living',
    'home_kitchen',
    'home_doorstep',
    'colmado_interior',
    'plaza_square',
  };
  const quietRooms = {
    'family_house_bedroom',
    'family_house_bathroom',
    'home_living',
    'home_kitchen',
  };
  for (final roomId in {...newA1Rooms, 'colmado_interior', 'plaza_square'}) {
    final rm = pack.rooms[roomId];
    _assert(rm != null, 'missing room $roomId');
    _assert(
      rm!.spots.containsKey('mama_spot'),
      'room $roomId missing mama_spot',
    );
  }
  for (final roomId in newA1Rooms.difference(v1Rooms)) {
    final rm = pack.rooms[roomId]!;
    for (var i = 0; i < rm.touchAreas.length; i++) {
      for (var j = i + 1; j < rm.touchAreas.length; j++) {
        _assert(
          !_rectsOverlap(rm.touchAreas[i], rm.touchAreas[j]),
          'overlapping touchAreas in $roomId: ${rm.touchAreas[i].id} & ${rm.touchAreas[j].id}',
        );
      }
    }
  }
  for (final roomId in v1Rooms) {
    final rm = pack.rooms[roomId]!;
    _assert(rm.doorways.isNotEmpty, '$roomId missing doorways');
    for (final ta in rm.touchAreas) {
      _assert(
        ta.w >= 24 &&
            ta.h >= 24 &&
            ta.x >= 0 &&
            ta.y >= 0 &&
            ta.x + ta.w <= rm.sizeW &&
            ta.y + ta.h <= rm.sizeH,
        '$roomId ${ta.id} out of bounds or <24x24',
      );
      final isGrid =
          (ta.x == 14 || ta.x == 62 || ta.x == 110 || ta.x == 158) &&
          ta.w == 42 &&
          ta.h == 24;
      _assert(!isGrid, '$roomId ${ta.id} uses 4-column grid');
    }
    for (var i = 0; i < rm.touchAreas.length; i++) {
      for (var j = i + 1; j < rm.touchAreas.length; j++) {
        final a = rm.touchAreas[i];
        final b = rm.touchAreas[j];
        if (a.itemId == b.itemId) continue;
        final dx = (a.x + a.w / 2) - (b.x + b.w / 2);
        final dy = (a.y + a.h / 2) - (b.y + b.h / 2);
        _assert(
          dx * dx + dy * dy >= 64,
          'distinct-item touchAreas <8px apart in $roomId: ${a.id} & ${b.id}',
        );
      }
    }
  }

  final stageItems = <String, Set<String>>{};
  var stagedA1ItemCount = 0;
  var a1CoreCount = 0;
  var a1CoreStagedCount = 0;
  final stageTagRe = RegExp(r'^stage:a1_(?:[1-9]|10)$');
  for (final item in a1Items) {
    final hasStage = item.tags.any(stageTagRe.hasMatch);
    if (hasStage) stagedA1ItemCount++;
    if (item.isCore) {
      a1CoreCount++;
      if (hasStage) a1CoreStagedCount++;
    }
    final sortedTags = item.tags.toList()..sort();
    for (final tag in sortedTags) {
      if (tag.startsWith('stage:')) {
        (stageItems[tag.substring(6)] ??= <String>{}).add(item.id);
        break;
      }
    }
  }
  _assert(
    stagedA1ItemCount == 497,
    'expected 497 stage-tagged A1 items, got $stagedA1ItemCount',
  );
  _assert(
    a1CoreCount == 281 && a1CoreStagedCount == 281,
    'expected 281/281 A1 core items to carry stage:a1_* tags, got $a1CoreStagedCount/$a1CoreCount',
  );
  for (final item in a1Items) {
    if (item.tags.contains('quest_lookup')) {
      _assert(
        !item.forms.containsKey('clipId'),
        '${item.id} quest_lookup must stay silent (no forms.clipId)',
      );
      continue;
    }
    final cid = item.forms['clipId'];
    _assert(
      cid != null && cid.isNotEmpty && pack.audioManifest.containsKey(cid),
      '${item.id} missing valid forms.clipId ($cid)',
    );
    final clip = pack.audioManifest[cid]!;
    _assert(clip.metadata['wave'] == 1, '${item.id} clip $cid must be wave 1');
    _assert(
      pack.npcs[clip.speakerId]?.level == CefrLevel.a1,
      '${item.id} clip $cid speaker ${clip.speakerId} must be wave 1 A1',
    );
  }
  final sortedStageKeys = stageItems.keys.toList()
    ..sort(
      (a, b) =>
          int.parse(a.split('_')[1]).compareTo(int.parse(b.split('_')[1])),
    );
  _assert(
    sortedStageKeys.length == 10 &&
        sortedStageKeys.first == 'a1_1' &&
        sortedStageKeys.last == 'a1_10',
    'stage keys=$sortedStageKeys',
  );
  final buildingsById = {for (final b in pack.layout.buildings) b.id: b};
  final earliestBuildingIdx = <String, int>{};
  for (var i = 0; i < sortedStageKeys.length; i++) {
    final ids = stageItems[sortedStageKeys[i]]!;
    for (final room in pack.rooms.values) {
      if (room.buildingId == 'home' ||
          buildingsById[room.buildingId]?.lockedUntilLevel != CefrLevel.a1) {
        continue;
      }
      if (room.touchAreas.any(
        (ta) => ta.itemId != null && ids.contains(ta.itemId),
      )) {
        earliestBuildingIdx.putIfAbsent(room.buildingId, () => i);
      }
    }
  }
  const expectedBuildingIdx = {
    'family_house': 0,
    'town_park': 0,
    'grocery_store': 0,
    'bus_stop': 4,
    'town_square': 5,
    'town_beach': 6,
    'diner': 7,
    'town_fort': 9,
  };
  _assert(
    earliestBuildingIdx.length == expectedBuildingIdx.length &&
        expectedBuildingIdx.entries.every(
          (e) => earliestBuildingIdx[e.key] == e.value,
        ),
    'building stage unlock indices mismatch: $earliestBuildingIdx',
  );

  _assert(
    pack.dialogueRules.length >= 493,
    'rules=${pack.dialogueRules.length}',
  );
  final ruleIds = [for (final r in pack.dialogueRules) r.id];
  _assert(
    ruleIds.indexOf('rule_a1_mama_intro_countable_pl') <
            ruleIds.indexOf('rule_a1_mama_intro_countable') &&
        ruleIds.indexOf('rule_a1_mama_listen_countable_pl') <
            ruleIds.indexOf('rule_a1_mama_listen_countable'),
    'plural mama rules must precede singular fallback rules',
  );
  _assert(
    pack.dialogueRules
        .where(
          (r) =>
              r.criteria['level'] == 'a1' &&
              r.criteria['promptKind'] == 'quietChoice',
        )
        .isEmpty,
    'zero quietChoice at a1',
  );
  for (final area in const [
    'hungry',
    'tired',
    'messyHome',
    'lonely',
    'bills',
  ]) {
    _assert(
      pack.dialogueRules.any(
        (r) =>
            r.criteria['level'] == 'a1' &&
            r.criteria['speaker'] == 'mama' &&
            r.criteria['event'] == 'need_cue' &&
            r.criteria['activeNeed'] == area,
      ),
      'missing A1 mama need_cue rule for $area',
    );
  }

  _assert(
    pack.audioManifest.length >= 1230,
    'audio=${pack.audioManifest.length}',
  );
  var wave1Count = 0;
  var wave2Count = 0;
  var cntCount = 0;
  var tapCount = 0;
  var a1TapCount = 0;
  var a1WordCount = 0;
  var signCount = 0;
  for (final e in pack.audioManifest.entries) {
    final c = e.value;
    final sp = c.speakerId;
    _assert(c.clipId == e.key && c.path == 'audio/es-PR/${e.key}.mp3', e.key);
    _assert((c.style ?? '').trim().isNotEmpty, '${e.key} missing style');
    _assert(
      sp != null &&
          c.voiceId == '${sp}__es-PR' &&
          c.voiceId == pack.npcs[sp]?.voiceId,
      '${e.key} voiceId=${c.voiceId}',
    );
    if (e.key.startsWith('cnt_')) cntCount++;
    if (e.key.startsWith('tap_')) tapCount++;
    if (e.key.startsWith('a1_tap_')) a1TapCount++;
    if (e.key.startsWith('a1_word_')) a1WordCount++;
    if (c.metadata['cat'] == 'a1_sign') signCount++;
    final wave = c.metadata['wave'] ?? 2;
    if (wave == 1) {
      wave1Count++;
    } else if (wave == 2) {
      wave2Count++;
    } else {
      throw StateError('${e.key} invalid wave metadata: $wave');
    }
  }
  _assert(
    wave1Count >= 860 && wave1Count <= 3200 && wave2Count == 370,
    'wave1=$wave1Count, wave2=$wave2Count',
  );
  _assert(
    cntCount == 275 &&
        tapCount >= 195 &&
        a1TapCount >= 42 &&
        a1WordCount >= 312 &&
        signCount >= 17,
    'cnt=$cntCount, tap=$tapCount, a1_tap=$a1TapCount, a1_word=$a1WordCount, sign=$signCount',
  );
  final wave1Speakers = [
    for (final npc in pack.npcs.values)
      if (npc.level == CefrLevel.a1) npc.id,
  ]..sort();
  final rawAudioManifest = jsonDecode(
    await diskFetch('content/town/es/audio_manifest.json'),
  ) as Map<String, dynamic>;
  final rawClips = rawAudioManifest['clips'] as Map<String, dynamic>;
  for (final item in a1Items) {
    if (item.tags.contains('quest_lookup')) {
      _assert(
        !item.forms.containsKey('clipId'),
        '${item.id} quest_lookup must stay silent (no forms.clipId)',
      );
      continue;
    }
    final concept = item.id.startsWith('item_')
        ? item.id.substring(5)
        : item.id;
    final baseCands = ['a1_tap_$concept', 'tap_$concept', 'a1_word_$concept'];
    final candidates = [
      ...baseCands,
      for (final base in baseCands)
        for (final sp in wave1Speakers) '${base}_$sp',
    ];
    final matches = [
      for (final cid in candidates)
        if (pack.audioManifest[cid]?.metadata['wave'] == 1) cid,
    ];
    _assert(
      matches.isNotEmpty,
      '${item.id} expected >= 1 wave-1 clip in $baseCands, got $matches',
    );
    for (final cid in matches) {
      final clip = pack.audioManifest[cid]!;
      _assert(
        pack.npcs[clip.speakerId]?.level == CefrLevel.a1,
        '${item.id} clip $cid speaker ${clip.speakerId} must be wave 1 A1',
      );
    }
  }
  for (final r in pack.dialogueRules) {
    if (r.clipId != null) {
      final clip = pack.audioManifest[r.clipId];
      _assert(clip != null, 'missing ${r.clipId}');
      final ruleSpeaker = r.criteria['speaker'];
      if (ruleSpeaker is String) {
        _assert(
          clip!.speakerId == ruleSpeaker,
          '${r.id} speaker mismatch: ${clip.speakerId} != $ruleSpeaker',
        );
      }
      _assert(
        clip!.voiceId == pack.npcs[clip.speakerId]?.voiceId,
        '${r.clipId} voiceId mismatch',
      );
    }
  }
  for (final roomId in newA1Rooms) {
    for (final sa in pack.rooms[roomId]!.signAnchors) {
      if (sa.textKey != 'sign_bus_stop' && sa.textKey != 'sign_diner') {
        _assert(
          pack.audioManifest.containsKey(sa.textKey),
          'missing sign clip ${sa.textKey}',
        );
      }
    }
  }

  _assert(
    pack.items['item_glasses']?.lemma == 'espejuelos' &&
        (pack.items['item_glasses']?.synonyms.contains('gafas') ?? false) &&
        (pack.items['item_glasses']?.synonyms.contains('lentes') ?? false),
    'glasses',
  );
  _assert(
    pack.items['item_dress']?.lemma == 'traje' &&
        (pack.items['item_dress']?.synonyms.contains('vestido') ?? false),
    'dress',
  );
  _assert(
    pack.items['item_hair_formal']?.lemma == 'cabello' &&
        (pack.items['item_hair_formal']?.synonyms.isEmpty ?? false),
    'hair_formal',
  );
  _assert(
    pack.items['item_fiance']?.lemma == 'novio' &&
        (pack.items['item_fiance']?.synonyms.contains('novia') ?? false),
    'fiance',
  );
  _assert(pack.items['item_bun']?.isCore == false, 'item_bun isCore');
  _assert(
    pack.items['adv_there']?.lemma == 'allá' &&
        (pack.items['adv_there']?.synonyms.contains('allí') ?? false),
    'adv_there',
  );
  _assert(
    pack.items['item_ball']?.lemma == 'bola' &&
        (pack.items['item_ball']?.synonyms.contains('pelota') ?? false),
    'item_ball',
  );
  _assert(
    pack.items['item_comb']?.lemma == 'peinilla' &&
        (pack.items['item_comb']?.synonyms.contains('peine') ?? false) &&
        (pack.items['item_comb']?.tags.contains('regional:pr') ?? false),
    'item_comb',
  );
  _assert(
    pack.items['item_lemonade']?.forms['measureWord'] == 'vaso de limonada' &&
        (pack.items['item_lemonade']?.tags.contains('measure_m') ?? false),
    'item_lemonade',
  );
  _assert(
    (pack.items['item_drink']?.tags.contains('countable') ?? false) &&
        !(pack.items['item_drink']?.tags.contains('drink') ?? false),
    'item_drink',
  );

  // Verify thin es-419 dialect overlay extending es loads cleanly through TownPackLoader.
  final clerkApp = jsonEncode(pack.npcs['colmado_clerk']!.appearance.toJson());
  final overlayFiles = <String, String>{
    'content/town/es-419/manifest.json': '{"schemaVersion":1,"packCode":"es-419","extends":"es","files":{"audioManifest":"audio_manifest.json"},"language":{"code":"es-419","englishName":"Spanish (Latin America)","nativeName":"Español (LatAm)","recognitionLocale":"es-419"}}',
    'content/town/es-419/items.json': '{"items":[{"id":"item_orange","lemma":"naranja","kind":"word","level":"a1","area":"hungry","isCore":true,"forms":{"singular":"naranja","plural":"naranjas","gender":"f","article":"la"},"synonyms":["china"],"tags":["colmado","countable","stage:a1_3"]},{"id":"item_glasses","lemma":"gafas","kind":"word","level":"a2","speakingTier":"active","situationId":"s4","area":"messyHome","isCore":true,"forms":{"singular":"gafa","plural":"gafas","gender":"f","article":"las"},"synonyms":["espejuelos"],"tags":["countable"]},{"id":"item_dress","lemma":"vestido","kind":"word","level":"a2","speakingTier":"active","situationId":"s4","area":"messyHome","isCore":true,"forms":{"singular":"vestido","plural":"vestidos","gender":"m","article":"el"},"synonyms":["traje"],"tags":["countable"]}]}',
    'content/town/es-419/npcs.json':
        '{"npcs":[{"id":"colmado_clerk","name":"Don Luis","role":"grocer","level":"a1","homeBuildingId":"grocery_store","voiceId":"colmado_clerk__es-419","appearance":$clerkApp}]}',
    'content/town/es-419/dialogue_rules.json': '{"rules":[{"id":"rule_quiet_grocery_juice","criteria":{"building":"grocery_store","speaker":"colmado_clerk","promptKind":"quietChoice","level":"a2"},"template":"Me da un jugo de naranja frío, por favor.","cooldownTicks":1}]}',
    'content/town/es-419/audio_manifest.json': '{"clips":{"tap_orange":{"path":"audio/es-419/tap_orange.mp3","speakerId":"colmado_clerk","voiceId":"colmado_clerk__es-419","text":"la naranja"}}}',
  };

  Future<String> overlayFetch(String path) async =>
      overlayFiles[path] ?? await diskFetch(path);
  final overlayPack = await TownPackLoader(
    overlayFetch,
    basePath: 'content/town',
  ).load('es-419');

  _assert(
    overlayPack.extendsPackCode == 'es' &&
        overlayPack.inheritanceChain.join('->') == 'es->es-419',
    'overlay chain',
  );
  _assert(
    overlayPack.language.code == 'es-419' &&
        overlayPack.items.length == 923 &&
        overlayPack.rooms.length == 25 &&
        overlayPack.npcs.length == 26 &&
        overlayPack.dialogueRules.length == pack.dialogueRules.length &&
        overlayPack.audioManifest.length == pack.audioManifest.length,
    'overlay counts',
  );
  _assert(
    overlayPack.items['item_orange']?.lemma == 'naranja' &&
        overlayPack.items['item_glasses']?.lemma == 'gafas' &&
        overlayPack.items['item_dress']?.lemma == 'vestido',
    'overlay swaps',
  );
  _assert(
    overlayPack.npcs['colmado_clerk']?.voiceId == 'colmado_clerk__es-419' &&
        overlayPack.audioManifest['tap_orange']?.voiceId ==
            'colmado_clerk__es-419' &&
        overlayPack.audioManifest['tap_orange']?.text == 'la naranja',
    'overlay voiceId and clip override',
  );

  // Hard CI checks for NPC schedules, life-stage/CEFR gates, props, and spot geometry.
  final rawNpcsJson = jsonDecode(
    await diskFetch('content/town/es/npcs.json'),
  ) as Map<String, dynamic>;
  for (final rawNpc in rawNpcsJson['npcs'] as List<dynamic>) {
    final npcMap = rawNpc as Map<String, dynamic>;
    final nid = npcMap['id'] as String;
    final sched = npcMap['roomSchedule'] as Map<String, dynamic>?;
    _assert(sched != null, '$nid missing raw roomSchedule');
    for (final tb in TownTimeBlock.values) {
      _assert(sched!.containsKey(tb.name), '$nid missing ${tb.name}');
      _assert(sched[tb.name] != 'off_stage', '$nid uses string off_stage');
    }
  }

  for (final npc in pack.npcs.values) {
    _assert(
      npc.homeRoomId != null && pack.rooms.containsKey(npc.homeRoomId),
      '${npc.id} missing valid homeRoomId',
    );
    _assert(npc.minLifeStage != null, '${npc.id} missing minLifeStage');
    _assert(
      npc.roomSchedule.keys.toSet().containsAll(TownTimeBlock.values) &&
          npc.roomSchedule.length == TownTimeBlock.values.length,
      '${npc.id} missing one or more roomSchedule blocks',
    );
  }

  final coquiNpc = pack.npcs['coqui_mascota']!;
  _assert(
    coquiNpc.spriteId == 'ani_coqui' && coquiNpc.tags.contains('animal'),
    'coqui_mascota must have spriteId ani_coqui and animal tag',
  );

  for (final spouseId in const ['spouse_f', 'spouse_m']) {
    final sp = pack.npcs[spouseId]!;
    _assert(
      sp.level == CefrLevel.b2 &&
          sp.minLifeStage == TownLifeStage.a2Adult &&
          sp.requiresFlag?.key == 'chosenSpouseId' &&
          sp.requiresFlag?.equals == spouseId,
      '$spouseId gating mismatch',
    );
  }

  final worldManifest = jsonDecode(
    await diskFetch(
      'coqui/packages/features/feature_town/assets/town_world_smooth_angled_manifest.json',
    ),
  ) as Map<String, dynamic>;
  final worldSprites = (worldManifest['sprites'] as Map<String, dynamic>).keys
      .toSet();
  final manifestJson = jsonDecode(
    await diskFetch('content/town/es/manifest.json'),
  ) as Map<String, dynamic>;
  for (final rel in manifestJson['rooms'] as List<dynamic>) {
    final rmJson = jsonDecode(
      await diskFetch('content/town/es/$rel'),
    ) as Map<String, dynamic>;
    final rid = rmJson['id'] as String;
    var propCount = 0;
    for (final rawTa in rmJson['touchAreas'] as List<dynamic>) {
      final ta = rawTa as Map<String, dynamic>;
      final pid = ta['propId'];
      if (pid != null) {
        _assert(
          pid is String && worldSprites.contains(pid),
          '$rid ${ta['id']} unknown propId=$pid',
        );
        propCount++;
      }
    }
    if (v1Rooms.contains(rid)) {
      _assert(propCount > 0, '$rid has zero propIds');
    }
  }

  const forbiddenInA1 = {
    'spouse_f',
    'spouse_m',
    'duena',
    'vecino',
    'vecina',
    'friend_m',
    'friend_f',
    'tienda_clerk',
    'mechanic',
    'bank_clerk',
    'pharmacist',
    'boss',
    'coworker',
  };
  for (final npc in pack.npcs.values) {
    final visA1 = npc.isVisibleFor(
      learnerLevel: CefrLevel.a1,
      lifeStage: TownLifeStage.a1Kid,
    );
    if (npc.level.index >= CefrLevel.a2.index ||
        npc.minLifeStage == TownLifeStage.a2Adult ||
        forbiddenInA1.contains(npc.id)) {
      _assert(!visA1, '${npc.id} must not be visible in (a1, a1_kid)');
    }
  }

  for (final nid in const ['duena', 'vecino', 'vecina']) {
    final npc = pack.npcs[nid]!;
    final roomsUsed = {
      npc.homeRoomId,
      for (final r in npc.roomSchedule.values)
        if (r != null) r,
    };
    _assert(
      roomsUsed.every((r) => r == 'home_doorstep' || r == 'plaza_square'),
      '$nid scheduled outside home_doorstep/plaza_square: $roomsUsed',
    );
  }

  for (final rm in pack.rooms.values) {
    for (final entry in rm.spots.entries) {
      final k = entry.key;
      if (k == 'spawn' || k == 'mama_spot' || pack.npcs.containsKey(k)) {
        if (rm.id == 'colmado_interior' &&
            (k == 'clerk' || k == 'colmado_clerk')) {
          continue;
        }
        _assert(
          _pointInPolygon(entry.value.x, entry.value.y, rm.walkablePolygon),
          '${rm.id}.spots.$k (${entry.value.x}, ${entry.value.y}) outside walkablePolygon',
        );
      }
    }
  }

  final testedStates =
      <({CefrLevel level, TownLifeStage stage, Map<String, Object?> flags})>[
        (level: CefrLevel.a1, stage: TownLifeStage.a1Kid, flags: const {}),
        (level: CefrLevel.a2, stage: TownLifeStage.a2Adult, flags: const {}),
        (level: CefrLevel.b1, stage: TownLifeStage.a2Adult, flags: const {}),
        (level: CefrLevel.b2, stage: TownLifeStage.a2Adult, flags: const {}),
        (
          level: CefrLevel.b2,
          stage: TownLifeStage.a2Adult,
          flags: const {'chosenSpouseId': 'spouse_f'},
        ),
        (
          level: CefrLevel.b2,
          stage: TownLifeStage.a2Adult,
          flags: const {'chosenSpouseId': 'spouse_m'},
        ),
      ];

  for (final tb in TownTimeBlock.values) {
    for (final qrid in quietRooms) {
      final schedHere = [
        for (final npc in pack.npcs.values)
          if (npc.roomForBlock(tb) == qrid) npc.id,
      ];
      _assert(
        schedHere.isEmpty,
        'Quiet room $qrid at ${tb.name} has $schedHere',
      );
    }

    for (final st in testedStates) {
      final mama = pack.npcs['mama']!;
      final mamaAwake =
          st.level == CefrLevel.a1 &&
          st.stage == TownLifeStage.a1Kid &&
          mama.isVisibleFor(
            learnerLevel: st.level,
            lifeStage: st.stage,
            worldFlags: st.flags,
          ) &&
          mama.roomForBlock(tb) != null;

      for (final rm in pack.rooms.values) {
        final scheduled = [
          for (final npc in pack.npcs.values)
            if (npc.roomForBlock(tb) == rm.id &&
                npc.isVisibleFor(
                  learnerLevel: st.level,
                  lifeStage: st.stage,
                  worldFlags: st.flags,
                ))
              npc.id,
        ];
        _assert(
          !(scheduled.contains('spouse_f') && scheduled.contains('spouse_m')),
          'Both spouses visible in ${rm.id} at ${tb.name}',
        );
        final active = [...scheduled];
        if (mamaAwake &&
            rm.level == CefrLevel.a1 &&
            !quietRooms.contains(rm.id) &&
            scheduled.length < 2 &&
            !scheduled.contains('mama')) {
          active.add('mama');
        }
        _assert(
          active.length <= 2,
          '${rm.id} at ${tb.name} (${st.level.name}, ${st.stage.id}): $active',
        );
        if (rm.id == 'family_house_front' &&
            st.level == CefrLevel.a1 &&
            st.stage == TownLifeStage.a1Kid &&
            tb == TownTimeBlock.morning) {
          _assert(
            scheduled.length == 1 &&
                scheduled.first == 'mama' &&
                active.length == 1 &&
                active.first == 'mama',
            'family_house_front morning must have only [mama], got $active',
          );
        }
        if (rm.id == 'colmado_interior' && tb != TownTimeBlock.night) {
          if (st.stage == TownLifeStage.a2Adult) {
            _assert(
              active.length == 1 && active.first == 'colmado_clerk',
              'colmado_interior ${tb.name} a2_adult expected [colmado_clerk], got $active',
            );
          } else {
            _assert(
              active.contains('colmado_clerk') && active.length <= 2,
              'colmado_interior ${tb.name} a1_kid got $active',
            );
          }
        }

        final actors = <({String id, double x, double y})>[];
        final spawn = rm.spots['spawn'];
        if (spawn != null) {
          actors.add((id: 'spawn', x: spawn.x, y: spawn.y));
        }
        for (final nid in active) {
          final spotKey = nid == 'mama' ? 'mama_spot' : nid;
          final pt = rm.spots[spotKey];
          _assert(
            pt != null,
            '${rm.id} missing spot $spotKey for $nid at ${tb.name}',
          );
          actors.add((id: nid, x: pt!.x, y: pt.y));
        }
        for (var i = 0; i < actors.length; i++) {
          for (var j = i + 1; j < actors.length; j++) {
            final a = actors[i];
            final b = actors[j];
            final dx = a.x - b.x;
            final dy = a.y - b.y;
            _assert(
              dx * dx + dy * dy >= 28 * 28,
              'Separation < 28px in ${rm.id} at ${tb.name}: ${a.id} & ${b.id}',
            );
            if (dy.abs() < 20) {
              _assert(
                dx.abs() >= 34,
                'Same-band horizontal separation < 34px in ${rm.id} at ${tb.name}: ${a.id} & ${b.id}',
              );
            }
          }
        }
      }
    }
  }

  const expectedQuestSigns = {
    'quest_fh_front_call_abuela': 'Llama a Abuela.',
    'quest_fh_front_thirsty': 'Todos tienen sed.',
    'quest_fh_front_plants': 'Las matas tienen sed.',
    'quest_fh_front_juice_prank': 'Tómate el jugo de Mamá.',
    'quest_fh_front_shutter_prank': 'Cierra la ventana. ¡Adiós, Abuela!',
    'quest_fh_front_enter': 'Entra a la casa.',
  };
  for (final entry in expectedQuestSigns.entries) {
    _assert(
      pack.signs[entry.key] == entry.value,
      'quest sign mismatch for ${entry.key}: ${pack.signs[entry.key]}',
    );
  }

  const expectedHeldSigns = {
    'town_held_drink': 'Tomar',
    'town_held_put_down': 'Soltar',
  };
  for (final entry in expectedHeldSigns.entries) {
    _assert(
      pack.signs[entry.key] == entry.value,
      'held sign mismatch for ${entry.key}: ${pack.signs[entry.key]}',
    );
  }

  final porchQuestRules = [
    for (final r in pack.dialogueRules)
      if (r.criteria['event'] == 'quest' &&
          r.criteria['room'] == 'family_house_front')
        r,
  ];
  _assert(
    porchQuestRules.length == 49,
    'expected 49 family_house_front quest rules, got ${porchQuestRules.length}',
  );
  for (final r in porchQuestRules) {
    _assert(
      r.criteria['building'] == 'family_house' && r.criteria['level'] == 'a1',
      '${r.id} building/level mismatch',
    );
    final provesWords = r.criteria['provesWords'];
    _assert(provesWords is List, '${r.id} missing provesWords list');
    for (final w in provesWords as List) {
      _assert(
        w is String && pack.items.containsKey(w),
        '${r.id} unknown provesWords item $w',
      );
    }
    final cid = r.clipId;
    _assert(
      cid != null && pack.audioManifest.containsKey(cid),
      '${r.id} missing audioManifest clip $cid',
    );
    _assert(
      cid != 'a1_asr_abuela' &&
          cid != 'a1_asr_mama' &&
          !cid!.startsWith('a1_mama_asr_'),
      '${r.id} must not use ASR failure clip $cid',
    );
    final clip = pack.audioManifest[cid]!;
    _assert(clip.metadata['wave'] == 1, '${r.id} clip $cid must be wave 1');
    _assert(
      clip.speakerId == r.criteria['speaker'],
      '${r.id} speaker mismatch: ${clip.speakerId} != ${r.criteria['speaker']}',
    );
    final rawClip = rawClips[cid] as Map<String, dynamic>?;
    final recordedVoice = rawClip?['recordedVoice'];
    _assert(
      recordedVoice is String && recordedVoice.trim().isNotEmpty,
      '${r.id} clip $cid missing recordedVoice',
    );
  }
  final rulesById = {for (final r in pack.dialogueRules) r.id: r};
  const expectedPorchRuleClips = <String, ({String clipId, String template})>{
    'rule_quest_fh_front_call_abuela_knock_unheard': (
      clipId: 'a1_abuela_context_02',
      template: '¡Qué rico huele la comida!',
    ),
    'rule_quest_fh_front_mama_juice_prank_catch_reclaim': (
      clipId: 'a1_mama_ask_juice_v2',
      template: '¿Me das el jugo?',
    ),
    'rule_quest_fh_front_mama_juice_prank_spots_moustache': (
      clipId: 'a1_mama_repeat_tap_01',
      template: '¡Te gustó mucho!',
    ),
    'rule_quest_fh_front_shutter_prank_first_slam_abuela': (
      clipId: 'a1_word_verb_wait',
      template: 'espera',
    ),
    'rule_quest_fh_front_shutter_prank_first_slam_mama': (
      clipId: 'a1_mama_poke_16',
      template: 'Con calma, sin prisa.',
    ),
    'rule_quest_fh_front_idle_beckon': (
      clipId: 'a1_mama_come_12',
      template: 'Por aquí, ven.',
    ),
  };

  List<String> normWords(String raw) {
    final stripped = raw
        .toLowerCase()
        .replaceAll(RegExp(r'''[¿¡?!.,:;"'()«»…—–-]+'''), ' ')
        .trim();
    if (stripped.isEmpty) return const [];
    return stripped.split(RegExp(r'\s+'));
  }

  bool containsWordSeq(List<String> haystack, List<String> needle) {
    if (needle.isEmpty || needle.length > haystack.length) return false;
    for (var i = 0; i <= haystack.length - needle.length; i++) {
      var matched = true;
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          matched = false;
          break;
        }
      }
      if (matched) return true;
    }
    return false;
  }

  for (final entry in expectedPorchRuleClips.entries) {
    final rule = rulesById[entry.key];
    _assert(rule != null, 'missing Porch rule ${entry.key}');
    _assert(
      rule!.clipId == entry.value.clipId &&
          rule.template == entry.value.template,
      '${entry.key} mismatch: clip=${rule.clipId}, template=${rule.template}',
    );
    final templateWords = normWords(rule.template);
    final provesWords = rule.criteria['provesWords'] as List;
    for (final wordId in provesWords) {
      final item = pack.items[wordId as String];
      _assert(item != null, '${entry.key} unknown provesWords item $wordId');
      final candidates = <String>[
        item!.lemma,
        ...item.synonyms,
        for (final formEntry in item.forms.entries)
          if (formEntry.key != 'gender' &&
              formEntry.key != 'article' &&
              formEntry.key != 'clipId')
            formEntry.value,
      ];
      final matchesTemplate = candidates.any(
        (cand) => containsWordSeq(templateWords, normWords(cand)),
      );
      _assert(
        matchesTemplate,
        '${entry.key} provesWords $wordId does not appear in template "${rule.template}"',
      );
    }
  }
  const expectedIntroTableRules = <String, ({String clipId, String template})>{
    'rule_a1_mama_intro_table_v1': (
      clipId: 'a1_mama_intro_table_v1',
      template: '¡Mira! La mesa.',
    ),
    'rule_a1_mama_intro_table_v2': (
      clipId: 'a1_mama_intro_table_v2',
      template: 'Aquí está la mesa.',
    ),
  };
  for (final entry in expectedIntroTableRules.entries) {
    final rule = rulesById[entry.key];
    _assert(rule != null, 'missing intro table rule ${entry.key}');
    _assert(
      rule!.clipId == entry.value.clipId &&
          rule.template == entry.value.template,
      '${entry.key} mismatch: clip=${rule.clipId}, template=${rule.template}',
    );
  }

  String normClipText(String raw) {
    final noTags = raw.replaceAll(RegExp(r'<[^>]+>'), '');
    final noPunct = noTags.replaceAll(RegExp(r'''[¿¡?!.,:;"'()]+'''), '');
    final collapsed = noPunct
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    return collapsed.replaceFirst(RegExp(r'^(?:el|la|los|las)\s+'), '');
  }

  for (final item in pack.items.values) {
    final cid = item.forms['clipId'];
    if (cid == null || cid.isEmpty) continue;
    final clip = pack.audioManifest[cid];
    _assert(
      clip != null && clip.text != null && clip.text!.trim().isNotEmpty,
      '${item.id} forms.clipId $cid missing from audioManifest or missing text',
    );
    final rawClip = rawClips[cid] as Map<String, dynamic>?;
    final recordedVoice = rawClip?['recordedVoice'];
    _assert(
      recordedVoice is String && recordedVoice.trim().isNotEmpty,
      '${item.id} forms.clipId $cid missing non-empty recordedVoice',
    );
    final clipFile = File('${repoRoot.path}/content/town/es/${clip!.path}');
    _assert(
      clipFile.existsSync() && clipFile.lengthSync() > 0,
      '${item.id} forms.clipId $cid missing non-empty audio file ${clipFile.path}',
    );
    final clipNorm = normClipText(clip.text!);
    final candidates = <String>[
      item.lemma,
      ...item.synonyms,
      for (final entry in item.forms.entries)
        if (entry.key != 'gender' &&
            entry.key != 'article' &&
            entry.key != 'clipId')
          entry.value,
    ];
    final candNorms = {
      for (final c in candidates)
        if (c.trim().isNotEmpty) normClipText(c),
    };
    _assert(
      candNorms.contains(clipNorm),
      '${item.id} clip $cid text "${clip.text}" ($clipNorm) does not match lemma/synonyms/forms $candNorms',
    );
  }
  _assert(
    pack.items['item_sofa']?.forms['clipId'] == 'a1_tap_sofa_mama',
    'item_sofa forms.clipId must be a1_tap_sofa_mama',
  );
  _assert(
    pack.items['item_stove']?.forms['clipId'] == 'a1_tap_stove_abuela',
    'item_stove forms.clipId must be a1_tap_stove_abuela',
  );
  const expectedPorchStagedItems =
      <
        String,
        ({
          String lemma,
          String meaning,
          String plural,
          String gender,
          String article,
        })
      >{
        'item_mailbox': (
          lemma: 'buzón',
          meaning: 'mailbox',
          plural: 'buzones',
          gender: 'm',
          article: 'el',
        ),
        'item_umbrella': (
          lemma: 'paraguas',
          meaning: 'umbrella',
          plural: 'paraguas',
          gender: 'm',
          article: 'el',
        ),
      };
  for (final entry in expectedPorchStagedItems.entries) {
    final item = pack.items[entry.key];
    _assert(item != null, 'missing staged Porch item ${entry.key}');
    _assert(
      item!.level == CefrLevel.a1 &&
          item.lemma == entry.value.lemma &&
          item.meaning == entry.value.meaning &&
          item.forms['plural'] == entry.value.plural &&
          item.forms['gender'] == entry.value.gender &&
          item.forms['article'] == entry.value.article,
      '${entry.key} staged Porch item fields mismatch',
    );
  }
  const expectedA1PorchWired = <String, String>{
    'item_plant': 'a1_tap_plant',
    'item_mailbox': 'a1_tap_mailbox',
    'item_umbrella': 'a1_tap_umbrella',
  };
  for (final entry in expectedA1PorchWired.entries) {
    final item = pack.items[entry.key];
    _assert(item != null, 'missing A1 Porch item ${entry.key}');
    _assert(
      item!.forms['clipId'] == entry.value,
      '${entry.key} forms.clipId must be ${entry.value}, got ${item.forms['clipId']}',
    );
    _assert(
      item.tags.contains('countable') &&
          item.tags.contains('stage:a1_1') &&
          !item.tags.contains('quest_lookup'),
      '${entry.key} tags mismatch: ${item.tags}',
    );
  }
  _assert(
    pack.items['item_dress']?.forms['clipId'] == 'tap_dress',
    'item_dress forms.clipId must be tap_dress',
  );
  _assert(
    pack.items['item_glasses']?.forms['clipId'] == 'tap_glasses',
    'item_glasses forms.clipId must be tap_glasses',
  );
  const expectedPorchTapClips = <String, String>{
    'a1_tap_plant': 'la mata',
    'a1_tap_mailbox': 'el buzón',
    'a1_tap_umbrella': 'el paraguas',
    'tap_dress': 'el traje',
    'tap_glasses': 'los espejuelos',
  };
  for (final entry in expectedPorchTapClips.entries) {
    final clip = pack.audioManifest[entry.key];
    _assert(clip != null, 'missing Wave 1 Porch tap clip ${entry.key}');
    final rawClip = rawClips[entry.key] as Map<String, dynamic>?;
    _assert(
      rawClip?['recordedVoice'] == 'voice_thlgpp3y3u7y',
      '${entry.key} recordedVoice mismatch: ${rawClip?['recordedVoice']}',
    );
    _assert(
      clip!.speakerId == 'mama' &&
          clip.voiceId == 'mama__es-PR' &&
          clip.style == 'A1 Gentle Slow.' &&
          clip.text == entry.value &&
          clip.metadata['wave'] == 1,
      '${entry.key} Wave 1 Porch tap clip mismatch',
    );
    final mp3File = File('${repoRoot.path}/content/town/es/${clip.path}');
    _assert(
      mp3File.existsSync() && mp3File.lengthSync() > 0,
      '${entry.key} missing non-empty mp3 at ${mp3File.path}',
    );
  }
  const familyHouseRooms = <String>[
    'family_house_front',
    'family_house_living',
    'family_house_kitchen',
    'family_house_bedroom',
    'family_house_bathroom',
    'family_house_patio',
  ];
  for (final roomId in familyHouseRooms) {
    final room = pack.rooms[roomId]!;
    for (final ta in room.touchAreas) {
      final item = pack.items[ta.itemId];
      final cid = item?.forms['clipId'];
      _assert(
        cid != null && cid.trim().isNotEmpty,
        '$roomId.${ta.id} -> ${ta.itemId} missing non-empty forms.clipId',
      );
    }
  }

  final frontRoom = pack.rooms['family_house_front']!;
  final frontTouchAreas = frontRoom.touchAreas;
  _assert(
    !frontTouchAreas.any(
      (ta) =>
          ta.id == 'ta_fh_front_grandparent' || ta.itemId == 'item_grandparent',
    ),
    'family_house_front must not contain ta_fh_front_grandparent or item_grandparent touch area',
  );
  final chair2 = frontTouchAreas.where((ta) => ta.id == 'ta_fh_front_chair_2');
  _assert(
    chair2.length == 1 && chair2.single.itemId == 'item_chair',
    'family_house_front must include ta_fh_front_chair_2 with itemId item_chair',
  );
  final frontPoly = frontRoom.walkablePolygon;
  final minFrontX = frontPoly.map((p) => p.x).reduce((a, b) => a < b ? a : b);
  final maxFrontX = frontPoly.map((p) => p.x).reduce((a, b) => a > b ? a : b);
  final minFrontY = frontPoly.map((p) => p.y).reduce((a, b) => a < b ? a : b);
  _assert(
    minFrontY >= 203 &&
        minFrontX >= 36 &&
        maxFrontX <= 180 &&
        !_pointInPolygon(40, 360, frontPoly) &&
        !_pointInPolygon(176, 360, frontPoly) &&
        _pointInPolygon(108, 362, frontPoly),
    'family_house_front walkablePolygon bounds mismatch',
  );
  final abuelaNpc = pack.npcs['abuela'];
  _assert(
    abuelaNpc != null &&
        abuelaNpc.level == CefrLevel.a1 &&
        abuelaNpc.homeBuildingId == 'family_house',
    'abuela NPC must exist at a1 in family_house',
  );
  final callAbuelaRules = [
    for (final r in porchQuestRules)
      if (r.criteria['quest'] == 'call_abuela') r,
  ];
  _assert(
    callAbuelaRules.any((r) => r.criteria['speaker'] == 'abuela'),
    'call_abuela quest must include at least one beat with speaker abuela',
  );
  final callAbuelaProved = <String>{
    for (final r in callAbuelaRules)
      for (final w in (r.criteria['provesWords'] as List))
        if (w is String) w,
  };
  _assert(
    callAbuelaProved.contains('item_grandparent') &&
        callAbuelaProved.contains('item_grandmother'),
    'call_abuela provesWords must cover item_grandparent and item_grandmother',
  );

  _assert(
    pack.items['item_grandmother']?.lemma == 'abuela' &&
        pack.items['item_grandmother']?.meaning == 'grandmother',
    'item_grandmother meaning/lemma mismatch',
  );
  _assert(
    !(pack.items['item_grandparent']?.synonyms.contains('abuela') ?? false),
    'item_grandparent must not contain abuela synonym',
  );
  _assert(
    pack.items['item_plant']?.lemma == 'mata' &&
        pack.items['item_plant']?.meaning == 'plant',
    'item_plant meaning/lemma mismatch',
  );
  _assert(
    pack.items['item_thirst']?.lemma == 'sed' &&
        pack.items['item_thirst']?.meaning == 'thirst',
    'item_thirst meaning/lemma mismatch',
  );

  // Mirror _wordIndexForPack: index exact accent-preserving lowercase first, then pack.language.normalize fallback.
  final exactWordIdx = <String, TownItem>{};
  final foldedWordIdx = <String, TownItem>{};
  void indexKey(String rawKey, TownItem item) {
    final ex = rawKey.trim().toLowerCase();
    if (ex.isNotEmpty) {
      final existing = exactWordIdx[ex];
      if (existing == null ||
          ((existing.meaning?.trim().isEmpty ?? true) &&
              (item.meaning?.trim().isNotEmpty ?? false))) {
        exactWordIdx[ex] = item;
      }
    }
    final fl = pack.language.normalize(rawKey).trim();
    if (fl.isNotEmpty) {
      final existing = foldedWordIdx[fl];
      if (existing == null ||
          ((existing.meaning?.trim().isEmpty ?? true) &&
              (item.meaning?.trim().isNotEmpty ?? false))) {
        foldedWordIdx[fl] = item;
      }
    }
  }

  for (final item in pack.items.values) {
    indexKey(item.lemma, item);
    for (final entry in item.forms.entries) {
      if (entry.key == 'gender' ||
          entry.key == 'article' ||
          entry.key == 'clipId') {
        continue;
      }
      indexKey(entry.value, item);
    }
    for (final syn in item.synonyms) {
      indexKey(syn, item);
    }
  }

  TownItem? resolveQuestWord(String rawWord) {
    final ex = rawWord.trim().toLowerCase();
    return exactWordIdx[ex] ??
        foldedWordIdx[pack.language.normalize(rawWord).trim()];
  }

  const expectedQuestWordResolutions = <String, String>{
    'llama': 'verb_call',
    'abuela': 'item_grandmother',
    'todos': 'pron_everyone',
    'tienen': 'verb_have_3sg',
    'sed': 'item_thirst',
    'matas': 'item_plant',
    'tómate': 'verb_drink_take',
    'tomate': 'item_tomato',
    'jugo': 'item_juice',
    'mamá': 'item_mom',
    'cierra': 'verb_close',
    'ventana': 'item_window',
    'adiós': 'phrase_goodbye',
    'entra': 'verb_enter',
    'casa': 'item_house',
    'siéntate': 'verb_sit_down',
    'grande': 'adj_big',
    'pequeña': 'adj_small',
    'pequeñas': 'adj_small',
  };
  for (final entry in expectedQuestWordResolutions.entries) {
    final resolved = resolveQuestWord(entry.key);
    _assert(resolved != null, 'quest word "${entry.key}" failed to resolve');
    _assert(
      resolved!.id == entry.value,
      'quest word "${entry.key}" resolved to ${resolved.id}, expected ${entry.value}',
    );
    _assert(
      (resolved.meaning?.trim().isNotEmpty ?? false),
      'resolved item ${resolved.id} for "${entry.key}" missing meaning',
    );
  }
  final resolvedAbuela = resolveQuestWord('abuela')!;
  _assert(
    resolvedAbuela.id == 'item_grandmother' &&
        resolvedAbuela.lemma == 'abuela' &&
        resolvedAbuela.meaning == 'grandmother' &&
        resolvedAbuela.id != 'item_grandparent',
    'abuela must resolve to item_grandmother (never item_grandparent)',
  );
  _assert(
    resolveQuestWord('tómate')?.id == 'verb_drink_take' &&
        resolveQuestWord('tomate')?.id == 'item_tomato',
    'accent-aware tómate vs tomate lookup mismatch',
  );

  // V3 house_v3 staged clips & dialogue rules assertions.
  _assert(
    wave1Count == 2419 && wave2Count == 370,
    'expected 2419 Wave 1 and 370 Wave 2 clips, got $wave1Count/$wave2Count',
  );
  final v3Clips = [
    for (final e in pack.audioManifest.entries)
      if (e.key.startsWith('a1_house_v3_')) e,
  ];
  _assert(
    v3Clips.length == 187,
    'expected 187 a1_house_v3 clips, got ${v3Clips.length}',
  );
  final v3SpeakerCounts = <String, int>{};
  final elderRx = RegExp(
    r'(?:70-year-old|elder\s+grandmother)',
    caseSensitive: false,
  );
  final contrastRx = RegExp(
    r'(?:deeper|lower-pitched|weathered|raspy\s+elder\s+alto)',
    caseSensitive: false,
  );
  const expectedV3Voices = <String, String>{
    'mama': 'voice_thlgpp3y3u7y',
    'abuela': 'voice_470806xpb2y3',
    'papa': 'Algieba',
    'hermana': 'Leda',
  };
  for (final e in v3Clips) {
    final cid = e.key;
    final clip = e.value;
    final rawClip = rawClips[cid] as Map<String, dynamic>?;
    final sp = clip.speakerId!;
    final expectedVoice = expectedV3Voices[sp];
    _assert(expectedVoice != null, '$cid unexpected V3 speakerId: $sp');
    _assert(
      rawClip != null && rawClip['recordedVoice'] == expectedVoice,
      '$cid recordedVoice mismatch for $sp: expected $expectedVoice, got ${rawClip?['recordedVoice']}',
    );
    final mp3File = File('${repoRoot.path}/content/town/es/${clip.path}');
    _assert(
      mp3File.existsSync() && mp3File.lengthSync() > 0,
      '$cid missing non-empty mp3 at ${mp3File.path}',
    );
    _assert(
      clip.metadata['wave'] == 1 && clip.metadata['cat'] == 'a1_house_v3',
      '$cid metadata mismatch',
    );
    final clipText = clip.text ?? '';
    _assert(
      clipText.isNotEmpty && !clipText.contains('{') && !clipText.contains('}'),
      '$cid invalid or unexpanded text in ${clip.text}',
    );
    final style = clip.style ?? '';
    _assert(
      style.startsWith('A1 Gentle Slow. ') &&
          style.substring('A1 Gentle Slow. '.length).trim().length >= 45,
      '$cid missing bespoke style direction',
    );
    v3SpeakerCounts[sp] = (v3SpeakerCounts[sp] ?? 0) + 1;
    if (sp == 'abuela') {
      _assert(
        elderRx.hasMatch(style) && contrastRx.hasMatch(style),
        '$cid abuela missing elder vocal contrast cue',
      );
    }
  }
  _assert(
    v3SpeakerCounts['mama'] == 106 &&
        v3SpeakerCounts['abuela'] == 50 &&
        v3SpeakerCounts['papa'] == 15 &&
        v3SpeakerCounts['hermana'] == 16,
    'unexpected V3 speaker counts: $v3SpeakerCounts',
  );

  final houseV3Rules = [
    for (final r in pack.dialogueRules)
      if (r.criteria['quest'] == 'house_v3') r,
  ];
  _assert(
    houseV3Rules.length == 200,
    'expected 200 house_v3 rules, got ${houseV3Rules.length}',
  );
  final v3RuleSpeakers = <String>{};
  final v3BoyClips = <String>{};
  final v3GirlClips = <String>{};
  var v3BoyCount = 0;
  var v3GirlCount = 0;
  for (final r in houseV3Rules) {
    _assert(
      r.criteria['event'] == 'quest' &&
          r.criteria['level'] == 'a1' &&
          r.criteria['building'] == 'family_house' &&
          r.criteria['room'] == 'family_house_v3',
      '${r.id} criteria mismatch',
    );
    final sp = r.criteria['speaker'] as String?;
    _assert(
      sp != null && {'mama', 'abuela', 'papa', 'hermana'}.contains(sp),
      '${r.id} invalid speaker $sp',
    );
    v3RuleSpeakers.add(sp!);
    final cid = r.clipId;
    _assert(
      cid != null &&
          cid.startsWith('a1_house_v3_') &&
          pack.audioManifest.containsKey(cid),
      '${r.id} missing V3 clipId $cid',
    );
    _assert(
      !r.template.contains('{') && !r.template.contains('}'),
      '${r.id} unexpanded placeholder',
    );
    _assert(
      r.template == pack.audioManifest[cid]!.text,
      '${r.id} template != clip text',
    );
    final lg = r.criteria['learnerGender'];
    if (lg == 'boy') {
      _assert(cid!.endsWith('_boy'), '${r.id} boy rule must use _boy clip');
      v3BoyClips.add(cid);
      v3BoyCount++;
    } else if (lg == 'girl') {
      _assert(cid!.endsWith('_girl'), '${r.id} girl rule must use _girl clip');
      v3GirlClips.add(cid);
      v3GirlCount++;
    } else {
      _assert(lg == null, '${r.id} unexpected learnerGender $lg');
    }
  }
  _assert(
    v3RuleSpeakers.length == 4 &&
        v3BoyCount == 15 &&
        v3GirlCount == 15 &&
        v3BoyClips.length == 14 &&
        v3GirlClips.length == 14,
    'V3 speakers=$v3RuleSpeakers, boy=$v3BoyCount (${v3BoyClips.length} clips), girl=$v3GirlCount (${v3GirlClips.length} clips)',
  );

  // V4.1 house_v4 staged/recorded clips & dialogue rules assertions.
  final v4Clips = [
    for (final e in pack.audioManifest.entries)
      if (e.key.startsWith('a1_house_v4_')) e,
  ];
  _assert(
    v4Clips.length == 75,
    'expected 75 a1_house_v4 clips, got ${v4Clips.length}',
  );
  final v4SpeakerCounts = <String, int>{};
  for (final e in v4Clips) {
    final cid = e.key;
    final clip = e.value;
    final rawClip = rawClips[cid] as Map<String, dynamic>?;
    final sp = clip.speakerId!;
    final expectedVoice = expectedV3Voices[sp];
    _assert(expectedVoice != null, '$cid unexpected V4 speakerId: $sp');
    if (rawClip != null && rawClip.containsKey('recordedVoice')) {
      _assert(
        rawClip['recordedVoice'] == expectedVoice,
        '$cid recordedVoice mismatch for $sp: expected $expectedVoice, got ${rawClip['recordedVoice']}',
      );
      final mp3File = File('${repoRoot.path}/content/town/es/${clip.path}');
      _assert(
        mp3File.existsSync() && mp3File.lengthSync() > 0,
        '$cid missing non-empty mp3 at ${mp3File.path}',
      );
    }
    _assert(
      clip.metadata['wave'] == 1 && clip.metadata['cat'] == 'a1_house_v4',
      '$cid metadata mismatch',
    );
    final clipText = clip.text ?? '';
    _assert(
      clipText.isNotEmpty && !clipText.contains('{') && !clipText.contains('}'),
      '$cid invalid or unexpanded text in ${clip.text}',
    );
    final style = clip.style ?? '';
    _assert(
      style.startsWith('A1 Gentle Slow. ') &&
          style.substring('A1 Gentle Slow. '.length).trim().length >= 45,
      '$cid missing bespoke style direction',
    );
    v4SpeakerCounts[sp] = (v4SpeakerCounts[sp] ?? 0) + 1;
    if (sp == 'abuela') {
      _assert(
        elderRx.hasMatch(style) && contrastRx.hasMatch(style),
        '$cid abuela missing elder vocal contrast cue',
      );
    }
  }
  _assert(
    v4SpeakerCounts['mama'] == 42 &&
        v4SpeakerCounts['abuela'] == 19 &&
        v4SpeakerCounts['papa'] == 6 &&
        v4SpeakerCounts['hermana'] == 8,
    'unexpected V4 speaker counts: $v4SpeakerCounts',
  );

  final houseV4Rules = [
    for (final r in pack.dialogueRules)
      if (r.criteria['quest'] == 'house_v4') r,
  ];
  _assert(
    houseV4Rules.length == 252,
    'expected 252 house_v4 rules, got ${houseV4Rules.length}',
  );
  final v4RuleSpeakers = <String>{};
  final v4BoyClips = <String>{};
  final v4GirlClips = <String>{};
  final v4ReferencedNewClips = <String>{};
  var v4BoyCount = 0;
  var v4GirlCount = 0;
  for (final r in houseV4Rules) {
    _assert(
      r.criteria['event'] == 'quest' &&
          r.criteria['level'] == 'a1' &&
          r.criteria['building'] == 'family_house' &&
          r.criteria['room'] == 'family_house_v4',
      '${r.id} criteria mismatch',
    );
    final sp = r.criteria['speaker'] as String?;
    _assert(
      sp != null && {'mama', 'abuela', 'papa', 'hermana'}.contains(sp),
      '${r.id} invalid speaker $sp',
    );
    v4RuleSpeakers.add(sp!);
    final cid = r.clipId;
    _assert(
      cid != null && pack.audioManifest.containsKey(cid),
      '${r.id} missing V4 clipId $cid',
    );
    if (cid!.startsWith('a1_house_v4_')) {
      v4ReferencedNewClips.add(cid);
    }
    _assert(
      !r.template.contains('{') && !r.template.contains('}'),
      '${r.id} unexpanded placeholder',
    );
    _assert(
      r.template == pack.audioManifest[cid]!.text,
      '${r.id} template != clip text',
    );
    final lg = r.criteria['learnerGender'];
    if (lg == 'boy') {
      _assert(cid.endsWith('_boy'), '${r.id} boy rule must use _boy clip');
      v4BoyClips.add(cid);
      v4BoyCount++;
    } else if (lg == 'girl') {
      _assert(cid.endsWith('_girl'), '${r.id} girl rule must use _girl clip');
      v4GirlClips.add(cid);
      v4GirlCount++;
    } else {
      _assert(lg == null, '${r.id} unexpected learnerGender $lg');
    }
  }
  _assert(
    v4ReferencedNewClips.length == 75 &&
        v4RuleSpeakers.length == 4 &&
        v4BoyCount == 14 &&
        v4GirlCount == 14 &&
        v4BoyClips.length == 13 &&
        v4GirlClips.length == 13,
    'V4 speakers=$v4RuleSpeakers, newClips=${v4ReferencedNewClips.length}, boy=$v4BoyCount (${v4BoyClips.length} clips), girl=$v4GirlCount (${v4GirlClips.length} clips)',
  );

  for (final drinkId in const ['item_water', 'item_juice']) {
    final drink = pack.items[drinkId];
    _assert(
      drink != null &&
          drink.tags.contains('stage:a1_1') &&
          !drink.tags.contains('stage:a1_4'),
      '$drinkId must have stage:a1_1 and not stage:a1_4: ${drink?.tags}',
    );
  }
  const v3PorchWords = <String>[
    'phrase_hello',
    'verb_knock',
    'item_door',
    'item_window',
    'item_grandmother',
    'phrase_how_are_you',
    'adv_well',
    'verb_open',
    'item_water',
    'item_drinking_glass',
    'phrase_youre_welcome',
    'item_juice',
    'verb_want_1sg',
    'adj_big',
    'adj_small',
    'verb_drink_take',
    'phrase_please',
    'phrase_thank_you',
    'verb_close',
    'phrase_goodbye',
    'item_house',
    'adv_yes',
    'adv_no',
    'item_chair',
    'verb_sit_down',
  ];
  for (final wordId in v3PorchWords) {
    final w = pack.items[wordId];
    _assert(
      w != null && w.tags.contains('stage:a1_1'),
      '$wordId missing stage:a1_1 tag: ${w?.tags}',
    );
  }

  final mamaNpc = pack.npcs['mama'];
  _assert(
    mamaNpc != null &&
        mamaNpc.name == 'Mami (Elena)' &&
        mamaNpc.voiceId == 'mama__es-PR',
    'mama NPC polish mismatch: ${mamaNpc?.name} / ${mamaNpc?.voiceId}',
  );
  final papaNpc = pack.npcs['papa'];
  _assert(
    papaNpc != null &&
        papaNpc.name == 'Papi (Carlos)' &&
        papaNpc.voiceId == 'papa__es-PR',
    'papa NPC polish mismatch: ${papaNpc?.name} / ${papaNpc?.voiceId}',
  );

  const abuelaV3Spots = <String>[
    'abuela_window_a1',
    'abuela_door_a2',
    'abuela_planter_a3',
  ];
  const mamaRightV3Spots = <String>[
    'mama_steps_m0',
    'mama_door_m1',
    'mama_table_m2',
  ];
  const allFrontV3Spots = <String>[
    ...abuelaV3Spots,
    ...mamaRightV3Spots,
    'mama_window_mw',
  ];
  _assert(
    frontRoom.spots['spawn']?.x == 108 &&
        frontRoom.spots['spawn']?.y == 332 &&
        frontRoom.spots['mama_spot']?.x == 68 &&
        frontRoom.spots['mama_spot']?.y == 326 &&
        frontRoom.spots['balcony_chair']?.x == 54 &&
        frontRoom.spots['balcony_chair']?.y == 250,
    'family_house_front baseline spots changed unexpectedly: ${frontRoom.spots}',
  );
  for (final k in allFrontV3Spots) {
    final pt = frontRoom.spots[k];
    _assert(pt != null, 'family_house_front missing V3 spot $k');
    _assert(
      _pointInPolygon(pt!.x, pt.y, frontPoly),
      'family_house_front.spots.$k (${pt.x}, ${pt.y}) outside walkablePolygon',
    );
    for (final ta in frontRoom.touchAreas) {
      final insideTa =
          pt.x >= ta.x &&
          pt.x <= ta.x + ta.w &&
          pt.y >= ta.y &&
          pt.y <= ta.y + ta.h;
      _assert(
        !insideTa,
        'family_house_front.spots.$k (${pt.x}, ${pt.y}) overlaps touchArea ${ta.id}',
      );
    }
  }
  for (final k in abuelaV3Spots) {
    _assert(
      frontRoom.spots[k]!.x < 88,
      'family_house_front.spots.$k must be left of door (x < 88)',
    );
  }
  for (final k in mamaRightV3Spots) {
    _assert(
      frontRoom.spots[k]!.x > 128,
      'family_house_front.spots.$k must be right of door (x > 128)',
    );
  }
  (double, double) frontToWorld(TownPoint pt) {
    const minLx = 20.0;
    const maxLx = 196.0;
    const minLy = 196.0;
    const maxLy = 372.0;
    const minWx = -3.0;
    const maxWx = 3.0;
    const minWy = -2.6;
    const maxWy = 2.6;
    final wx = minWx + (pt.x - minLx) / (maxLx - minLx) * (maxWx - minWx);
    final wy = minWy + (pt.y - minLy) / (maxLy - minLy) * (maxWy - minWy);
    return (wx, wy);
  }

  // mama_window_mw is used exclusively while shutters hide Abuela (per V3 Section 3),
  // which is why simultaneous Abuela-vs-Mami >= 2.2m checks compare abuelaV3Spots against mamaRightV3Spots.
  for (final ak in abuelaV3Spots) {
    final (ax, ay) = frontToWorld(frontRoom.spots[ak]!);
    for (final mk in mamaRightV3Spots) {
      final (mx, my) = frontToWorld(frontRoom.spots[mk]!);
      final dist = math.sqrt((ax - mx) * (ax - mx) + (ay - my) * (ay - my));
      _assert(
        dist >= 2.2,
        'family_house_front $ak vs $mk too close: ${dist.toStringAsFixed(3)}m < 2.2m',
      );
    }
  }

  final livingRoom = pack.rooms['family_house_living']!;
  final papaSpot = livingRoom.spots['papa'];
  _assert(
    papaSpot != null &&
        papaSpot.x == 144 &&
        papaSpot.y == 268 &&
        papaSpot.x <= 158 &&
        _pointInPolygon(papaSpot.x, papaSpot.y, livingRoom.walkablePolygon),
    'family_house_living.spots.papa invalid: $papaSpot',
  );
  for (final ta in livingRoom.touchAreas) {
    final insideTa =
        papaSpot!.x >= ta.x &&
        papaSpot.x <= ta.x + ta.w &&
        papaSpot.y >= ta.y &&
        papaSpot.y <= ta.y + ta.h;
    _assert(
      !insideTa,
      'family_house_living.spots.papa (${papaSpot.x}, ${papaSpot.y}) overlaps touchArea ${ta.id}',
    );
  }

  const expectedNightRooms = {
    'mama': 'family_house_living',
    'papa': 'family_house_living',
    'abuela': 'family_house_kitchen',
    'abuelo': 'plaza_square',
    'hermana': 'family_house_patio',
    'duena': 'home_doorstep',
    'colmado_clerk': 'colmado_interior',
    'fonda_cook': 'diner_interior',
    'fonda_mesera': 'diner_interior',
    'vecino': 'home_doorstep',
    'tienda_clerk': 'clothing_shop_interior',
    'guagua_driver': 'bus_stop_platform',
    'mechanic': 'garage_bay',
    'bank_clerk': 'bank_lobby',
    'friend_m': 'park_grounds',
    'friend_f': 'park_grounds',
    'doctor': 'clinic_reception',
    'pharmacist': 'pharmacy_counter',
    'boss': 'workplace_office',
    'coworker': 'workplace_office',
    'police_civic': 'plaza_square',
    'vendor_plaza': 'beach_shade',
    'coqui_mascota': 'family_house_patio',
  };
  final nightScheduledCount = pack.npcs.values
      .where((n) => n.roomForBlock(TownTimeBlock.night) != null)
      .length;
  _assert(
    nightScheduledCount >= 15,
    'expected >= 15 NPCs scheduled at night, got $nightScheduledCount',
  );
  for (final entry in expectedNightRooms.entries) {
    final actualRoom = pack.npcs[entry.key]?.roomForBlock(TownTimeBlock.night);
    _assert(
      actualRoom == entry.value,
      '${entry.key} night schedule expected ${entry.value}, got $actualRoom',
    );
  }
  for (final nid in const ['vecina', 'spouse_f', 'spouse_m']) {
    _assert(
      pack.npcs[nid]?.roomForBlock(TownTimeBlock.night) == null,
      '$nid night schedule must be null',
    );
  }
  const expectedEveningRooms = {
    'tienda_clerk': 'clothing_shop_interior',
    'mechanic': 'garage_bay',
    'bank_clerk': 'bank_lobby',
    'doctor': 'clinic_reception',
    'boss': 'workplace_office',
    'coworker': 'workplace_office',
    'vendor_plaza': 'beach_shade',
    'friend_f': 'park_grounds',
  };
  for (final entry in expectedEveningRooms.entries) {
    final actualRoom = pack.npcs[entry.key]?.roomForBlock(
      TownTimeBlock.evening,
    );
    _assert(
      actualRoom == entry.value,
      '${entry.key} evening schedule expected ${entry.value}, got $actualRoom',
    );
  }
  for (final nid in const ['hermana', 'duena', 'police_civic']) {
    _assert(
      pack.npcs[nid]?.roomForBlock(TownTimeBlock.evening) == null,
      '$nid evening schedule must be null',
    );
  }
  for (final continuousRoom in const [
    'clinic_reception',
    'clothing_shop_interior',
    'garage_bay',
    'bank_lobby',
    'workplace_office',
    'beach_shade',
    'park_grounds',
  ]) {
    _assert(
      pack.npcs.values.any(
        (n) => n.roomForBlock(TownTimeBlock.evening) == continuousRoom,
      ),
      '$continuousRoom must stay populated in evening',
    );
    _assert(
      pack.npcs.values.any(
        (n) => n.roomForBlock(TownTimeBlock.night) == continuousRoom,
      ),
      '$continuousRoom must stay populated at night',
    );
  }

  const adultRoomIds = [
    'bank_lobby',
    'clinic_reception',
    'clothing_shop_interior',
    'garage_bay',
    'pharmacy_counter',
    'workplace_office',
  ];
  for (final rid in adultRoomIds) {
    final rm = pack.rooms[rid]!;
    _assert(rm.touchAreas.isNotEmpty, '$rid must have non-empty touchAreas');
    for (var i = 0; i < rm.touchAreas.length; i++) {
      final ta = rm.touchAreas[i];
      _assert(
        ta.itemId != null && pack.items.containsKey(ta.itemId),
        '$rid ${ta.id} unknown itemId ${ta.itemId}',
      );
      _assert(
        ta.w >= 24 &&
            ta.h >= 24 &&
            ta.x >= 0 &&
            ta.y >= 0 &&
            ta.x + ta.w <= rm.sizeW &&
            ta.y + ta.h <= rm.sizeH,
        '$rid ${ta.id} out of bounds or <24x24',
      );
      for (var j = i + 1; j < rm.touchAreas.length; j++) {
        _assert(
          !_rectsOverlap(ta, rm.touchAreas[j]),
          '$rid overlapping touchAreas ${ta.id} & ${rm.touchAreas[j].id}',
        );
      }
      for (final sp in rm.spots.entries) {
        final inSpot =
            sp.value.x >= ta.x &&
            sp.value.x <= ta.x + ta.w &&
            sp.value.y >= ta.y &&
            sp.value.y <= ta.y + ta.h;
        _assert(!inSpot, '$rid ${ta.id} overlaps spot ${sp.key}');
      }
      for (final dw in rm.doorways) {
        final overlapDoor =
            ta.x < dw.x + dw.w &&
            dw.x < ta.x + ta.w &&
            ta.y < dw.y + dw.h &&
            dw.y < ta.y + ta.h;
        _assert(!overlapDoor, '$rid ${ta.id} overlaps doorway ${dw.id}');
      }
    }
  }

  const expectedEsEarTraining = <String, String>{
    'vecina': 'es-DO',
    'tienda_clerk': 'es-CO',
    'mechanic': 'es-MX',
    'bank_clerk': 'es-PE',
    'friend_m': 'es-VE',
    'friend_f': 'es-AR',
    'pharmacist': 'es-CU',
    'coworker': 'es-MX',
    'spouse_m': 'es-CO',
  };
  late Map<String, dynamic> esVoicesJson;
  late List<dynamic> esNpcsList;

  for (final packCode in const ['es', 'fr', 'ar']) {
    final voicesJson = jsonDecode(
      await diskFetch('content/town/$packCode/cast_voices.json'),
    ) as Map<String, dynamic>;
    final npcsRaw = jsonDecode(
      await diskFetch('content/town/$packCode/npcs.json'),
    ) as Map<String, dynamic>;
    final npcsList = npcsRaw['npcs'] as List<dynamic>;
    final clipsMap = packCode == 'es'
        ? rawClips
        : (jsonDecode(
                await diskFetch('content/town/$packCode/audio_manifest.json'),
              ) as Map<String, dynamic>)['clips']
              as Map<String, dynamic>;
    final validated = _validateCastVoicesConfig(
      packCode,
      voicesJson,
      npcsList,
      clipsMap,
    );
    final byChar = validated.byChar;
    final bySlot = validated.bySlot;
    final entries = voicesJson['voices'] as List<dynamic>;

    if (packCode == 'es') {
      esVoicesJson = voicesJson;
      esNpcsList = npcsList;
      _assert(entries.length == 26, 'es voices count=${entries.length}');
      _assert(
        byChar['mama']?['voiceId'] == 'voice_thlgpp3y3u7y' &&
            byChar['mama']?['status'] == 'active',
        'es mama voiceId mismatch',
      );
      _assert(
        byChar['abuela']?['voiceId'] == 'voice_470806xpb2y3' &&
            byChar['abuela']?['status'] == 'active' &&
            (byChar['abuela']?['speedMultiplier'] as num) > 1.0 &&
            byChar['abuela']?['speed'] == 'a1_gentle_slow_faster',
        'es abuela voice config mismatch',
      );
      for (final clipEntry in pack.audioManifest.entries) {
        final clipSlot = clipEntry.value.voiceId;
        _assert(
          clipSlot != null && bySlot.containsKey(clipSlot),
          'es audio_manifest clip ${clipEntry.key} voiceId $clipSlot missing from cast_voices.json',
        );
        _assert(
          bySlot[clipSlot]!['characterId'] == clipEntry.value.speakerId,
          'es audio_manifest clip ${clipEntry.key} speakerId mismatch',
        );
      }
      var wave1ActiveCount = 0;
      for (final raw in entries) {
        final entry = raw as Map<String, dynamic>;
        final cid = entry['characterId'] as String;
        _assert(entry['dialect'] == 'es-PR', '$cid dialect must be es-PR');
        _assert(
          entry['slotId'] == '${cid}__es-PR',
          '$cid slotId must be ${cid}__es-PR',
        );
        final expectedEt = expectedEsEarTraining[cid];
        _assert(
          entry['earTrainingDialect'] == expectedEt,
          '$cid earTrainingDialect expected $expectedEt, got ${entry['earTrainingDialect']}',
        );
        _assert(
          entry['languageCode'] == (expectedEt ?? 'es-PR'),
          '$cid languageCode mismatch',
        );
        if (entry['wave'] == 1 && entry['status'] == 'active') {
          wave1ActiveCount++;
        }
      }
      _assert(
        wave1ActiveCount == 13,
        'expected 13 Wave 1 active voices, got $wave1ActiveCount',
      );
    } else if (packCode == 'fr') {
      _assert(
        byChar.keys.toSet().length == 2 &&
            byChar.keys.toSet().containsAll(const {'epicier', 'voisine'}),
        'fr cast_voices characters mismatch',
      );
      for (final raw in entries) {
        final entry = raw as Map<String, dynamic>;
        _assert(
          entry['earTrainingDialect'] == null,
          '$packCode ${entry['slotId']} earTrainingDialect must be null',
        );
      }
    } else if (packCode == 'ar') {
      _assert(
        byChar.keys.toSet().length == 2 &&
            byChar.keys.toSet().containsAll(const {'baqqal', 'jara'}),
        'ar cast_voices characters mismatch',
      );
      _assert(
        byChar['jara']?['voiceId'] == 'voice_8sux89qs7ga5' &&
            byChar['jara']?['status'] == 'active' &&
            byChar['jara']?['dialect'] == 'ar-EG',
        'ar jara voice config mismatch',
      );
      for (final raw in entries) {
        final entry = raw as Map<String, dynamic>;
        _assert(
          entry['earTrainingDialect'] == null,
          '$packCode ${entry['slotId']} earTrainingDialect must be null',
        );
      }
    }
  }

  // Config-only voice-swap regression checks (zero file/audio mutations).
  final swappedPrebuilt = _deepCopyJsonMap(esVoicesJson);
  final papaPrebuilt = (swappedPrebuilt['voices'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((e) => e['slotId'] == 'papa__es-PR');
  papaPrebuilt['voiceKind'] = 'prebuilt';
  papaPrebuilt['voiceId'] = 'Aoede';
  _validateCastVoicesConfig('es', swappedPrebuilt, esNpcsList, rawClips);

  final swappedCustom = _deepCopyJsonMap(esVoicesJson);
  final papaCustom = (swappedCustom['voices'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((e) => e['slotId'] == 'papa__es-PR');
  papaCustom['voiceKind'] = 'stored_custom';
  papaCustom['voiceId'] = 'voice_newcompany123';
  _validateCastVoicesConfig('es', swappedCustom, esNpcsList, rawClips);

  final badSlot = _deepCopyJsonMap(esVoicesJson);
  final vecinaBad = (badSlot['voices'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((e) => e['slotId'] == 'vecina__es-PR');
  vecinaBad['slotId'] = 'vecina__es-DO';
  _assertThrowsStateError(
    () => _validateCastVoicesConfig('es', badSlot, esNpcsList, rawClips),
    'mutating vecina__es-PR slotId to vecina__es-DO must fail validation',
  );

  final badCustom = _deepCopyJsonMap(esVoicesJson);
  final mamaBad = (badCustom['voices'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((e) => e['slotId'] == 'mama__es-PR');
  mamaBad['voiceKind'] = 'stored_custom';
  mamaBad['voiceId'] = 'bad_id';
  _assertThrowsStateError(
    () => _validateCastVoicesConfig('es', badCustom, esNpcsList, rawClips),
    'setting active stored_custom voiceId to bad_id must fail validation',
  );

  stdout.writeln(
    'VERIFIED TownPackLoader(es): ${pack.items.length} items '
    '(${a1Items.length} A1, ${a2Items.length} A2: $a2Active active / $a2Receptive receptiveFirst), '
    '${pack.rooms.length} rooms, ${pack.layout.buildings.length} buildings, '
    '${pack.npcs.length} NPCs, ${pack.dialogueRules.length} dialogue rules, '
    '${pack.audioManifest.length} audio entries ($wave1Count Wave 1, $wave2Count Wave 2); '
    'thin es-419 overlay verified cleanly (${overlayPack.inheritanceChain.join(" -> ")}).',
  );
}
