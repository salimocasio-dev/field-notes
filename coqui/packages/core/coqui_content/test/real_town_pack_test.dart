@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

/// Repository root, found from where the tests run (the package folder, `coqui/`, or the repo root).
final Directory _repoRoot = () {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/content/town/es/manifest.json').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'no content/town/es/manifest.json above ${Directory.current.path}',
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
  for (final code in ['es', 'fr', 'ar']) {
    test('fetches only declared optional Town files for $code', () async {
      final paths = <String>[];
      final loader = TownPackLoader((path) {
        paths.add(path);
        return _fetch(path);
      }, basePath: 'content/town');

      final pack = await loader.load(code);

      const optionalNames = {
        'signs.json',
        'audio_manifest.json',
        'house_v4_turns.json',
        'cast_voices.json',
      };
      expect(
        paths.where((path) => optionalNames.contains(path.split('/').last)),
        unorderedEquals([
          'content/town/$code/signs.json',
          'content/town/$code/audio_manifest.json',
          if (code == 'es') 'content/town/es/house_v4_turns.json',
        ]),
      );
      expect(pack.signs, isNotEmpty);
      expect(pack.audioManifest, isNotEmpty);
      expect(pack.houseTurns, code == 'es' ? isNotNull : isNull);
      expect(pack.castVoices, isNull);
    });
  }

  for (final code in ['es', 'fr', 'ar']) {
    test(
      'loads real $code cast voices when declared in the manifest',
      () async {
        final source = jsonDecode(
          await _fetch('content/town/$code/cast_voices.json'),
        ) as Map<String, Object?>;
        final loader = TownPackLoader((path) async {
          final data = await _fetch(path);
          if (path != 'content/town/$code/manifest.json') return data;
          final manifest = jsonDecode(data) as Map<String, Object?>;
          final files = manifest['files'] as Map<String, Object?>;
          return jsonEncode({
            ...manifest,
            'files': {...files, 'castVoices': 'cast_voices.json'},
          });
        }, basePath: 'content/town');

        final cast = (await loader.load(code)).castVoices!;
        expect(cast.packCode, code);
        expect(cast.defaultDialect, source['defaultDialect']);
        expect(cast.voices.map((voice) => voice.slotId), [
          for (final voice in source['voices'] as List)
            (voice as Map)['slotId'],
        ]);
      },
    );
  }

  group('real content/town/es/ pack', () {
    late final LoadedTownPack pack;

    setUpAll(() async {
      final loader = TownPackLoader(_fetch, basePath: 'content/town');
      try {
        pack = await loader.load('es');
      } on TownPackValidationException catch (e) {
        fail(
          'TownPackLoader failed with ${e.issues.length} issue(s):\n'
          '${e.issues.join('\n')}',
        );
      }
    });

    test('loads cleanly with zero validation issues and es-PR identity', () {
      expect(pack.packCode, 'es');
      expect(pack.extendsPackCode, isNull);
      expect(pack.inheritanceChain, ['es']);
      expect(pack.language.code, 'es-PR');
      expect(pack.language.recognitionLocale, 'es-PR');
      final bread = pack.rooms['colmado_interior']!.touchAreas.singleWhere(
        (area) => area.id == 'ta_colmado_bread',
      );
      expect(bread.propId, 'prop_bread');
    });

    test('exposes all 14 house turn slots through TownPack', () {
      final TownPack townPack = pack;
      expect(townPack, isA<HouseTurnsTownPack>());
      final turns = townPack.houseTurns!;
      expect(turns.schemaVersion, 1);
      expect(turns.slots.map((slot) => slot.id), [
        for (var i = 1; i <= 14; i++) 'S${i.toString().padLeft(2, '0')}',
      ]);

      final juice = turns.slotById('S05')!;
      expect(juice.shape, HouseTurnShape.elige);
      final yes = juice.options.singleWhere((option) => option.id == 'yes');
      final no = juice.options.singleWhere((option) => option.id == 'no');
      expect(yes.coreItemId, 'adv_yes');
      expect(yes.phrases, ['quiero jugo', 'jugo, por favor']);
      expect(no.coreItemId, 'adv_no');
      expect(no.phrases, ['no quiero']);
      expect(turns.slotById('S12')!.passPhrases, ['nos vemos']);
      final waterRedirect = turns.slotById('S04')!.redirects.single;
      expect(waterRedirect.phrases, ['agua', 'quiero agua']);
      expect(waterRedirect.replayLineKey, 'q06_2_u2');
      final greetingRedirect = turns.slotById('S14')!.redirects.single;
      expect(greetingRedirect.phrases, ['hola']);
      expect(greetingRedirect.replayLineKey, 'q14_5_u3');
    });

    test('exposes the recorded voices for Spanish Wave 1 audio', () async {
      expect(pack.audioManifest['a1_tap_door']!.metadata['recorded'], isTrue);
      expect(
        pack.audioManifest['a1_mama_intro_door']!.metadata['recorded'],
        isTrue,
      );
      expect(
        pack.audioManifest['a1_sendoff_duena']!.metadata['recorded'],
        isNot(isTrue),
      );

      final manifest = jsonDecode(
        await _fetch('content/town/es/audio_manifest.json'),
      ) as Map<String, dynamic>;
      final clips = (manifest['clips'] as Map<String, dynamic>)
          .cast<String, Map<String, dynamic>>();
      final waveOneRecordings = clips.entries.where((clip) {
        final metadata = clip.value['metadata'] as Map<String, dynamic>?;
        final voice = clip.value['recordedVoice'];
        return metadata?['wave'] == 1 &&
            voice is String &&
            voice.trim().isNotEmpty;
      });
      expect(waveOneRecordings.length, greaterThanOrEqualTo(860));

      for (final clip in waveOneRecordings) {
        final loaded = pack.audioManifest[clip.key];
        expect(loaded, isNotNull, reason: clip.key);
        expect(loaded!.metadata['recorded'], isTrue, reason: clip.key);
        expect(
          loaded.metadata['recordedVoice'],
          clip.value['recordedVoice'],
          reason: clip.key,
        );
      }
    });

    test('preserves exact A2 curriculum invariants and A1 item floor', () {
      expect(pack.items.length, greaterThanOrEqualTo(594));

      final a1Items = [
        for (final i in pack.items.values)
          if (i.level == CefrLevel.a1) i,
      ];
      final a2Items = [
        for (final i in pack.items.values)
          if (i.level == CefrLevel.a2) i,
      ];

      expect(a1Items.length, greaterThanOrEqualTo(168));
      expect(a1Items.every((i) => i.situationId == null), isTrue);
      expect(a2Items.length, 426);
      expect(a2Items.every((i) => i.situationId != null), isTrue);
      expect(a1Items.length + a2Items.length, pack.items.length);

      final verbForms = a2Items
          .where((i) => i.kind == ItemKind.verbForm)
          .toList();
      expect(verbForms.length, 48);
      expect(
        verbForms.where((i) => i.speakingTier == SpeakingTier.active).length,
        34,
      );
      expect(
        verbForms
            .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
            .length,
        14,
      );

      final pcicA1Gap = a2Items
          .where((i) => i.tags.contains('pcic_a1_gap'))
          .toList();
      expect(pcicA1Gap.length, 14);
      expect(pcicA1Gap.where((i) => i.kind == ItemKind.verbForm), isEmpty);
      expect(a1Items.where((i) => i.tags.contains('pcic_a1_gap')), isEmpty);

      final coreA2 = a2Items
          .where(
            (i) =>
                i.kind != ItemKind.verbForm && !i.tags.contains('pcic_a1_gap'),
          )
          .toList();
      expect(coreA2.length, 364);
      expect(
        coreA2.length + pcicA1Gap.length + verbForms.length,
        a2Items.length,
      );

      final a2Active = a2Items
          .where((i) => i.speakingTier == SpeakingTier.active)
          .length;
      final a2Receptive = a2Items
          .where((i) => i.speakingTier == SpeakingTier.receptiveFirst)
          .length;
      expect(a2Active + a2Receptive, 426);
      expect(a2Active, inInclusiveRange(256, 298));
      expect(a2Receptive, inInclusiveRange(128, 170));
    });

    test('has exact false-friend and pr_confirm counts', () {
      expect(pack.items.values.where((i) => i.isFalseFriend).length, 33);
      expect(
        pack.items.values.where((i) => i.tags.contains('pr_confirm')).length,
        45,
      );
    });

    test('has room, building, and NPC floors with unique voiceIds', () {
      expect(pack.rooms.length, greaterThanOrEqualTo(5));
      expect(pack.layout.buildings.length, greaterThanOrEqualTo(12));
      expect(pack.npcs.length, greaterThanOrEqualTo(25));
      expect(
        pack.npcs.values.every(
          (n) => n.voiceId != null && n.voiceId!.isNotEmpty,
        ),
        isTrue,
      );
      expect(
        {for (final n in pack.npcs.values) n.voiceId}.length,
        pack.npcs.length,
      );
    });

    test('resolves every dialogueRules clipId in audioManifest with consistent audio entries', () {
      expect(pack.dialogueRules.length, greaterThanOrEqualTo(260));
      expect(pack.audioManifest.length, greaterThanOrEqualTo(369));

      final rulesWithClips = [
        for (final r in pack.dialogueRules)
          if (r.clipId != null) r,
      ];
      expect(rulesWithClips, isNotEmpty);

      final missingClipIds = [
        for (final r in rulesWithClips)
          if (!pack.audioManifest.containsKey(r.clipId))
            '${r.id} -> ${r.clipId}',
      ];
      expect(missingClipIds, isEmpty);

      for (final entry in pack.audioManifest.entries) {
        expect(entry.value.clipId, entry.key, reason: entry.key);
        expect(
          entry.value.path,
          'audio/es-PR/${entry.key}.mp3',
          reason: entry.key,
        );
        expect(entry.value.speakerId, isNotNull, reason: entry.key);
        expect(
          entry.value.voiceId,
          pack.npcs[entry.value.speakerId]?.voiceId,
          reason: entry.key,
        );
      }
    });
  });
}
