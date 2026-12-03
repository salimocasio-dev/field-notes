// The Town bar's names that are data (`assets/shell/names.json`), and what shows without them.
import 'package:app/src/shell_names.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the bundled file names Repaso, Videos and the Town in es, fr and ar',
    () async {
      final names = await ShellNames.load(rootBundle);
      final seen = <String>{};
      for (final code in ['es', 'fr', 'ar']) {
        final language = _language(code);
        final three = [
          names.review(language),
          names.videos(language),
          names.town(language),
        ];
        for (final word in three) {
          expect(word, isNotEmpty, reason: code);
        }
        // from the file, not the map tab's name
        expect(names.town(language), isNot(_tabNames['map']), reason: code);
        seen.add(three.join('|'));
      }
      expect(seen, hasLength(3));
      expect(names.town(Language.spanish), 'Pueblo');
      // a regional code reads its language's names
      expect(names.town(_language('es-PR')), 'Pueblo');
    },
  );

  test(
    'a language the file does not have, or no file, gets the fallbacks',
    () async {
      final french = _language('fr');
      final bundled = await ShellNames.load(rootBundle);
      final missing = await ShellNames.load(_NoAssets());
      final broken = ShellNames.parse('{"fr": {"review": "", "videos": 3}}');
      for (final (names, language) in [
        (bundled, _language('it')),
        (missing, french),
        (broken, french),
        (ShellNames.none, french),
      ]) {
        expect(names.review(language), CoquiLabels.review);
        expect(names.videos(language), 'Videos');
        expect(names.town(language), _tabNames['map']);
      }
    },
  );
}
