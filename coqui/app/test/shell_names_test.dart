// The shell's course-language names that are data (`assets/shell/names.json`), that they agree with the Town packs,
// and what shows without them.
import 'dart:convert';

import 'package:app/src/shell_names.dart';
import 'package:app/src/town_runtime.dart'
    show storeLanguageForPack, townPackOptions;
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart' show repoFile;

/// Tab names of a language of its own.
const _tabNames = {
  'library': 'a',
  'words': 'b',
  'map': 'c',
  'speak': 'd',
  'me': 'e',
};

Language _language(String code) => Language(
  code: code,
  englishName: code,
  nativeName: code,
  recognitionLocale: code,
  direction: LanguageDirection.ltr,
  script: 'Latn',
  partnerName: Language.spanish.partnerName,
  callAgentId: Language.spanish.callAgentId,
  micWords: Language.spanish.micWords,
  tabNames: _tabNames,
  a11yWords: Language.spanish.a11yWords,
);

class _NoAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => Future.error(StateError('404 $key'));
}

/// A manifest's `language` object.
Map<String, dynamic> _manifestLanguage(String code) =>
    (jsonDecode(repoFile('content/town/$code/manifest.json'))
            as Map<String, dynamic>)['language']
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the bundled file gives es, fr and ar: the language and the Town\'s name',
    () async {
      final names = await ShellNames.load(rootBundle);
      expect([for (final l in names.languages) l.code], ['es', 'fr', 'ar']);
      expect(names.language('es'), Language.spanish);
      // a regional code reads its language
      expect(names.language('es-PR'), Language.spanish);
      expect(names.language('fr-FR').code, 'fr');
      expect(names.language('ar').direction, LanguageDirection.rtl);
      expect(names.language('ar').script, 'Arab');
      expect(names.town(Language.spanish), 'Pueblo');
      expect(names.town(_language('es-PR')), 'Pueblo');
      final towns = [for (final l in names.languages) names.town(l)];
      expect(towns.toSet(), hasLength(3));
      for (final l in names.languages) {
        // from the file, not the map tab's name
        expect(names.town(l), isNot(l.tabNames['map']), reason: l.code);
      }
    },
  );

  test('the file\'s languages are the Town packs\' own', () async {
    final file = jsonDecode(
      repoFile('coqui/app/assets/shell/names.json'),
    ) as Map<String, dynamic>;
    expect(file.keys.toSet(), {for (final o in townPackOptions) o.code});
    final names = await ShellNames.load(rootBundle);
    for (final option in townPackOptions) {
      final code = option.code;
      final ours = file[code] as Map<String, dynamic>;
      if (code == Language.spanish.code) {
        // Spanish is Language.spanish: the file only names its Town
        expect(ours.keys, ['town']);
        continue;
      }
      final pack = _manifestLanguage(code);
      expect(ours['language'], pack, reason: code);
      // read as the app stores progress for the pack
      final language = names.language(code);
      expect(language.code, code);
      expect(language.englishName, pack['englishName'], reason: code);
      expect(
        language,
        storeLanguageForPack(
          code,
          Language(
            code: pack['code'] as String,
            englishName: pack['englishName'] as String,
            nativeName: pack['nativeName'] as String,
            recognitionLocale: pack['recognitionLocale'] as String,
            direction: pack['direction'] == 'rtl'
                ? LanguageDirection.rtl
                : LanguageDirection.ltr,
            script: pack['script'] as String,
            partnerName: pack['partnerName'] as String,
            callAgentId: pack['callAgentId'] as String,
            micWords: Map.from(pack['micWords'] as Map),
            tabNames: Map.from(pack['tabNames'] as Map),
            a11yWords: Map.from(pack['a11yWords'] as Map? ?? const {}),
          ),
        ),
        reason: code,
      );
    }
  });

  test('a language the file does not have, or cannot give, is Spanish, and without a name the Town goes by the map tab\'s', () async {
    final french = _language('fr');
    final bundled = await ShellNames.load(rootBundle);
    expect(bundled.language('it'), Language.spanish);
    expect(bundled.town(_language('it')), _tabNames['map']);

    final missing = await ShellNames.load(_NoAssets());
    final broken = ShellNames.parse(
      '{"fr": {"town": "", "language": {"englishName": 3}}, "ar": 4}',
    );
    for (final names in [missing, broken, ShellNames.none]) {
      expect(names.language('fr'), Language.spanish);
      expect(names.language('ar'), Language.spanish);
      expect(names.languages, [Language.spanish]);
      expect(names.town(french), _tabNames['map']);
    }
  });
}
