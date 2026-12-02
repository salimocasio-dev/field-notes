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
    pack.items.length == 594,
    'expected 594 items, got ${pack.items.length}',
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
    a1Items.length == 168 && a2Items.length == 426,
    'a1=${a1Items.length}, a2=${a2Items.length}',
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
    pack.rooms.length == 5 &&
        pack.layout.buildings.length == 12 &&
        pack.npcs.length == 25,
    'rooms/buildings/npcs counts',
  );
  _assert(
    {for (final n in pack.npcs.values) n.voiceId}.length == 25,
    '25 unique voiceIds',
  );
  _assert(
    pack.dialogueRules.length == 260,
    'rules=${pack.dialogueRules.length}',
  );
  _assert(
    pack.audioManifest.length == 369,
    'audio=${pack.audioManifest.length}',
  );
  for (final e in pack.audioManifest.entries) {
    final c = e.value;
    final sp = c.speakerId;
    _assert(c.clipId == e.key && c.path == 'audio/es-PR/${e.key}.mp3', e.key);
    _assert(
      sp != null &&
          c.voiceId == '${sp}__es-PR' &&
          c.voiceId == pack.npcs[sp]?.voiceId,
      '${e.key} voiceId=${c.voiceId}',
    );
  }
  for (final r in pack.dialogueRules) {
    if (r.clipId != null)
      _assert(pack.audioManifest.containsKey(r.clipId), 'missing ${r.clipId}');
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

  // Verify thin es-419 dialect overlay extending es loads cleanly through TownPackLoader.
  final clerkApp = jsonEncode(pack.npcs['colmado_clerk']!.appearance.toJson());
  final overlayFiles = <String, String>{
    'content/town/es-419/manifest.json': '{"schemaVersion":1,"packCode":"es-419","extends":"es","language":{"code":"es-419","englishName":"Spanish (Latin America)","nativeName":"Español (LatAm)","recognitionLocale":"es-419"}}',
    'content/town/es-419/items.json': '{"items":[{"id":"item_orange","lemma":"naranja","kind":"word","level":"a1","area":"hungry","isCore":true,"forms":{"singular":"naranja","plural":"naranjas","gender":"f","article":"la"},"synonyms":["china"],"tags":["colmado","countable"]},{"id":"item_glasses","lemma":"gafas","kind":"word","level":"a2","speakingTier":"active","situationId":"s4","area":"messyHome","isCore":true,"forms":{"singular":"gafa","plural":"gafas","gender":"f","article":"las"},"synonyms":["espejuelos"],"tags":["countable"]},{"id":"item_dress","lemma":"vestido","kind":"word","level":"a2","speakingTier":"active","situationId":"s4","area":"messyHome","isCore":true,"forms":{"singular":"vestido","plural":"vestidos","gender":"m","article":"el"},"synonyms":["traje"],"tags":["countable"]}]}',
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
        overlayPack.items.length == 594 &&
        overlayPack.rooms.length == 5,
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
    '${pack.audioManifest.length} audio entries; '
    'thin es-419 overlay verified cleanly (${overlayPack.inheritanceChain.join(" -> ")}).',
  );
}
