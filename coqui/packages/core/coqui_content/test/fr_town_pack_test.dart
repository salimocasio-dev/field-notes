@TestOn('vm')
library;

import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// Repository root, found from where the tests run (the package folder, `coqui/`, or the repo root).
final Directory _repoRoot = () {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/content/town/fr/manifest.json').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'no content/town/fr/manifest.json above ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}();

Future<String> _fetch(String path) async {
  final file = File('${_repoRoot.path}/$path');
  if (!file.existsSync()) {
    throw FileSystemException('File not found', file.path);
  }
  return file.readAsString();
}

void main() {
  group('real content/town/fr/ pack', () {
    late final LoadedTownPack pack;

    setUpAll(() async {
      final loader = TownPackLoader(_fetch, basePath: 'content/town');
      try {
        pack = await loader.load('fr');
      } on TownPackValidationException catch (e) {
        fail(
          'TownPackLoader failed with ${e.issues.length} issue(s):\n'
          '${e.issues.join('\n')}',
        );
      }
    });

    test('loads cleanly with zero validation issues and fr-FR identity', () {
      expect(pack.packCode, 'fr');
      expect(pack.extendsPackCode, isNull);
      expect(pack.inheritanceChain, ['fr']);
      expect(pack.language.code, 'fr-FR');
      expect(pack.language.recognitionLocale, 'fr-FR');
      expect(pack.language.direction, LanguageDirection.ltr);
      expect(pack.language.script, 'Latn');
      expect(pack.language.partnerName, 'Henri');
      expect(pack.language.callAgentId, 'town_fr_proof_pack_unassigned');
    });

    test('has exact A1 and A2 item counts and metadata', () {
      expect(pack.items.length, 18);

      final a1Items = [
        for (final i in pack.items.values)
          if (i.level == CefrLevel.a1) i,
      ];
      final a2Items = [
        for (final i in pack.items.values)
          if (i.level == CefrLevel.a2) i,
      ];

      expect(a1Items.length, 14);
      expect(
        a1Items.every(
          (i) => i.situationId == null && i.speakingTier == SpeakingTier.active,
        ),
        isTrue,
      );

      expect(a2Items.length, 4);
      expect(
        a2Items.every(
          (i) => i.situationId != null && i.situationId!.isNotEmpty,
        ),
        isTrue,
      );
      expect(
        a2Items.where((i) => i.speakingTier == SpeakingTier.active).length,
        2,
      );
      expect(
        a2Items
            .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
            .length,
        2,
      );
      expect(a1Items.length + a2Items.length, pack.items.length);
    });

    test('has exact room, building, street, and NPC counts and ids', () {
      expect(pack.rooms.length, 2);
      expect(pack.rooms.keys.toSet(), {'home_living', 'corner_shop_interior'});
      expect(pack.layout.buildings.length, 2);
      expect(
        {for (final b in pack.layout.buildings) b.id},
        {'home', 'corner_shop'},
      );
      expect(pack.layout.streets.length, 1);
      expect(pack.layout.streets.single.id, 'street_rue_du_coin');
      expect(pack.npcs.length, 1);
      expect(pack.npcs.keys.toSet(), {'epicier'});
      expect(pack.npcs['epicier']?.voiceId, 'epicier__fr-FR');
    });

    test('resolves every dialogue rule and item clipId in audioManifest with consistent audio entries', () {
      expect(pack.dialogueRules.length, 19);
      expect(pack.audioManifest.length, 56);

      final rulesWithClips = [
        for (final r in pack.dialogueRules)
          if (r.clipId != null) r,
      ];
      expect(rulesWithClips.length, 8);

      final missingRuleClipIds = [
        for (final r in rulesWithClips)
          if (!pack.audioManifest.containsKey(r.clipId))
            '${r.id} -> ${r.clipId}',
      ];
      expect(missingRuleClipIds, isEmpty);

      for (final item in pack.items.values) {
        final clipId = item.forms['clipId'];
        expect(clipId, isNotNull, reason: item.id);
        expect(clipId, isNotEmpty, reason: item.id);
        expect(
          pack.audioManifest.containsKey(clipId),
          isTrue,
          reason: '${item.id} -> $clipId',
        );
      }

      for (final entry in pack.audioManifest.entries) {
        expect(entry.value.clipId, entry.key, reason: entry.key);
        expect(
          entry.value.path,
          'audio/fr-FR/${entry.key}.mp3',
          reason: entry.key,
        );
        expect(entry.value.speakerId, isNotNull, reason: entry.key);
        expect(
          pack.npcs.containsKey(entry.value.speakerId),
          isTrue,
          reason: entry.key,
        );
        expect(
          entry.value.voiceId,
          pack.npcs[entry.value.speakerId]!.voiceId,
          reason: entry.key,
        );
      }
    });
  });
}
