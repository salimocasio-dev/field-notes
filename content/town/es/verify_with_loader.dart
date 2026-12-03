import 'dart:convert';
import 'dart:io';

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
    pack.items.length == 918,
    'expected 918 items, got ${pack.items.length}',
  );
  final a1Items = [
    for (final i in pack.items.values)
      if (i.level == CefrLevel.a1) i,
  ];
  final a2Items = [
    for (final i in pack.items.values)
      if (i.level == CefrLevel.a2) i,
  ];
  _assert(
    a1Items.length == 492 && a2Items.length == 426,
    'a1=${a1Items.length}, a2=${a2Items.length}',
  );
  _assert(!pack.items.containsKey('item_the_night'), 'item_the_night removed');
  _assert(
    pack.items['item_night']?.lemma == 'noche' &&
        (pack.items['item_night']?.synonyms.contains('la noche') ?? false),
    'item_night covers la noche',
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
    pack.rooms.length == 19 &&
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
        pack.npcs['fonda_cook']?.level == CefrLevel.a1,
    'Wave 1 A1 cast check',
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
  for (final roomId in {...newA1Rooms, 'colmado_interior', 'plaza_square'}) {
    final rm = pack.rooms[roomId];
    _assert(rm != null, 'missing room $roomId');
    _assert(
      rm!.spots.containsKey('mama_spot'),
      'room $roomId missing mama_spot',
    );
  }
  for (final roomId in {...newA1Rooms, 'colmado_interior', 'plaza_square'}) {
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
    stagedA1ItemCount == 492,
    'expected 492 stage-tagged A1 items, got $stagedA1ItemCount',
  );
  _assert(
    a1CoreCount == 281 && a1CoreStagedCount == 281,
    'expected 281/281 A1 core items to carry stage:a1_* tags, got $a1CoreStagedCount/$a1CoreCount',
  );
  for (final item in a1Items) {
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
  final earliestBuildingIdx = <String, int>{};
  for (var i = 0; i < sortedStageKeys.length; i++) {
    final ids = stageItems[sortedStageKeys[i]]!;
    for (final room in pack.rooms.values) {
      if (room.buildingId == 'home') continue;
      if (room.touchAreas.any(
        (ta) => ta.itemId != null && ids.contains(ta.itemId),
      )) {
        earliestBuildingIdx.putIfAbsent(room.buildingId, () => i);
      }
    }
  }
  const expectedBuildingIdx = {
    'family_house': 0,
    'town_park': 1,
    'grocery_store': 3,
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
    pack.dialogueRules.length == 469,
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
  _assert(
    pack.dialogueRules
        .where(
          (r) =>
              r.criteria['level'] == 'a1' &&
              r.criteria['activeNeed'] == 'bills',
        )
        .isEmpty,
    'zero bills at a1',
  );

  _assert(
    pack.audioManifest.length == 1206,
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
    wave1Count == 836 && wave2Count == 370,
    'wave1=$wave1Count, wave2=$wave2Count',
  );
  _assert(
    cntCount == 275 &&
        tapCount == 195 &&
        a1TapCount == 42 &&
        a1WordCount == 312 &&
        signCount == 17,
    'cnt=$cntCount, tap=$tapCount, a1_tap=$a1TapCount, a1_word=$a1WordCount, sign=$signCount',
  );
  for (final item in a1Items) {
    final concept = item.id.startsWith('item_')
        ? item.id.substring(5)
        : item.id;
    final candidates = ['a1_tap_$concept', 'tap_$concept', 'a1_word_$concept'];
    final matches = [
      for (final cid in candidates)
        if (pack.audioManifest[cid]?.metadata['wave'] == 1) cid,
    ];
    _assert(
      matches.length == 1,
      '${item.id} expected 1 wave-1 clip in $candidates, got $matches',
    );
    final clip = pack.audioManifest[matches.first]!;
    _assert(
      pack.npcs[clip.speakerId]?.level == CefrLevel.a1,
      '${item.id} clip ${matches.first} speaker ${clip.speakerId} must be wave 1 A1',
    );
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
    'content/town/es-419/manifest.json': '{"schemaVersion":1,"packCode":"es-419","extends":"es","language":{"code":"es-419","englishName":"Spanish (Latin America)","nativeName":"Español (LatAm)","recognitionLocale":"es-419"}}',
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
        overlayPack.items.length == 918 &&
        overlayPack.rooms.length == 19 &&
        overlayPack.npcs.length == 26 &&
        overlayPack.dialogueRules.length == 469 &&
        overlayPack.audioManifest.length == 1206,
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

  stdout.writeln(
    'VERIFIED TownPackLoader(es): ${pack.items.length} items '
    '(${a1Items.length} A1, ${a2Items.length} A2: $a2Active active / $a2Receptive receptiveFirst), '
    '${pack.rooms.length} rooms, ${pack.layout.buildings.length} buildings, '
    '${pack.npcs.length} NPCs, ${pack.dialogueRules.length} dialogue rules, '
    '${pack.audioManifest.length} audio entries ($wave1Count Wave 1, $wave2Count Wave 2); '
    'thin es-419 overlay verified cleanly (${overlayPack.inheritanceChain.join(" -> ")}).',
  );
}
