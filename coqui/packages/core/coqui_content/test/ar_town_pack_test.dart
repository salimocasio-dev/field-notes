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
    if (File('${dir.path}/content/town/ar/manifest.json').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'no content/town/ar/manifest.json above ${Directory.current.path}',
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
  group('real content/town/ar/ pack', () {
    late final LoadedTownPack pack;

    setUpAll(() async {
      final loader = TownPackLoader(_fetch, basePath: 'content/town');
      try {
        pack = await loader.load('ar');
      } on TownPackValidationException catch (e) {
        fail(
          'TownPackLoader failed with ${e.issues.length} issue(s):\n'
          '${e.issues.join('\n')}',
        );
      }
    });

    test('loads cleanly with zero validation issues and ar-XA identity', () {
      expect(pack.packCode, 'ar');
      expect(pack.extendsPackCode, isNull);
      expect(pack.inheritanceChain, ['ar']);
      expect(pack.language.code, 'ar-XA');
      expect(pack.language.recognitionLocale, 'ar-SA');
      expect(pack.language.direction, LanguageDirection.rtl);
      expect(pack.language.script, 'Arab');
      expect(pack.language.partnerName, 'أبو كريم');
      expect(pack.language.callAgentId, 'town_ar_proof_pack_unassigned');
      expect(pack.language.callAgentId, isNot(spanishCallAgentId));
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
          (i) =>
              i.situationId != null &&
              i.situationId!.isNotEmpty &&
              i.speakingTier == SpeakingTier.active,
        ),
        isTrue,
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
      expect(pack.layout.streets.single.id, 'street_suq_al_hayy');
      expect(pack.npcs.length, 1);
      expect(pack.npcs.keys.toSet(), {'baqqal'});
      expect(pack.npcs['baqqal']?.voiceId, 'baqqal__ar-XA');
    });

    test('has Arabic countWords 1-5 with reverse gender polarity and all 58 digitWords', () {
      const expectedCountWords = <int, Map<String, String>>{
        1: {'m': 'واحد', 'f': 'واحدة', 'default': 'واحد'},
        2: {'m': 'اثنان', 'f': 'اثنتان', 'default': 'اثنان'},
        3: {'m': 'ثلاثة', 'f': 'ثلاث', 'default': 'ثلاثة'},
        4: {'m': 'أربعة', 'f': 'أربع', 'default': 'أربعة'},
        5: {'m': 'خمسة', 'f': 'خمس', 'default': 'خمسة'},
      };
      expect(pack.countWords, expectedCountWords);

      const expectedDigitWords = <String, String>{
        '0': 'صفر',
        '1': 'واحد',
        '2': 'اثنان',
        '3': 'ثلاثة',
        '4': 'أربعة',
        '5': 'خمسة',
        '6': 'ستة',
        '7': 'سبعة',
        '8': 'ثمانية',
        '9': 'تسعة',
        '10': 'عشرة',
        '11': 'أحد عشر',
        '12': 'اثنا عشر',
        '13': 'ثلاثة عشر',
        '14': 'أربعة عشر',
        '15': 'خمسة عشر',
        '16': 'ستة عشر',
        '17': 'سبعة عشر',
        '18': 'ثمانية عشر',
        '19': 'تسعة عشر',
        '20': 'عشرون',
        '30': 'ثلاثون',
        '40': 'أربعون',
        '50': 'خمسون',
        '60': 'ستون',
        '70': 'سبعون',
        '80': 'ثمانون',
        '90': 'تسعون',
        '100': 'مائة',
        '٠': 'صفر',
        '١': 'واحد',
        '٢': 'اثنان',
        '٣': 'ثلاثة',
        '٤': 'أربعة',
        '٥': 'خمسة',
        '٦': 'ستة',
        '٧': 'سبعة',
        '٨': 'ثمانية',
        '٩': 'تسعة',
        '١٠': 'عشرة',
        '١١': 'أحد عشر',
        '١٢': 'اثنا عشر',
        '١٣': 'ثلاثة عشر',
        '١٤': 'أربعة عشر',
        '١٥': 'خمسة عشر',
        '١٦': 'ستة عشر',
        '١٧': 'سبعة عشر',
        '١٨': 'ثمانية عشر',
        '١٩': 'تسعة عشر',
        '٢٠': 'عشرون',
        '٣٠': 'ثلاثون',
        '٤٠': 'أربعون',
        '٥٠': 'خمسون',
        '٦٠': 'ستون',
        '٧٠': 'سبعون',
        '٨٠': 'ثمانون',
        '٩٠': 'تسعون',
        '١٠٠': 'مائة',
      };
      expect(pack.digitWords.length, 58);
      expect(pack.digitWords, expectedDigitWords);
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
          'audio/ar-XA/${entry.key}.mp3',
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
