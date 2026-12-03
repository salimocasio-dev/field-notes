// The Town bar's names that are data (`assets/shell/names.json`), that they agree with the Town packs, and what shows
// without them.
import 'dart:convert';

import 'package:app/src/shell_names.dart';
import 'package:app/src/town_runtime.dart' show townPackOptions;
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the bundled file writes the bar and names the Town in es, fr and ar',
    () async {
      final names = await ShellNames.load(rootBundle);
      final seen = <String>{};
      for (final code in ['es', 'fr', 'ar']) {
        final bar = names.bar(code);
        final words = [
          bar.library,
          bar.words,
          bar.review,
          bar.speak,
          bar.videos,
          bar.me,
          names.town(_language(code)),
        ];
        for (final word in words) {
          expect(word, isNotEmpty, reason: code);
        }
        // from the file, not the map tab's name
        expect(words.last, isNot(_tabNames['map']), reason: code);
        seen.add(words.join('|'));
      }
      expect(seen, hasLength(3));
      expect(names.town(Language.spanish), 'Pueblo');
      // a regional code reads its language's names
      expect(names.town(_language('es-PR')), 'Pueblo');
      expect(names.bar('ar').direction, TextDirection.rtl);
      expect(names.bar('ar').script, 'Arab');
    },
  );

  test(
    'the file\'s tab names, script and direction are the Town packs\' own',
    () {
      final file = jsonDecode(
        repoFile('coqui/app/assets/shell/names.json'),
      ) as Map<String, dynamic>;
      expect(file.keys.toSet(), {for (final o in townPackOptions) o.code});
      for (final option in townPackOptions) {
        final code = option.code;
        final ours = file[code] as Map<String, dynamic>;
        final pack =
            (jsonDecode(repoFile('content/town/$code/manifest.json'))
                    as Map<String, dynamic>)['language']
                as Map<String, dynamic>;
        final tabs = pack['tabNames'] as Map<String, dynamic>;
        for (final id in ['library', 'words', 'speak', 'me']) {
          expect(ours[id], tabs[id], reason: '$code $id');
        }
        expect(ours['script'], pack['script'], reason: '$code script');
        expect(ours['direction'], pack['direction'], reason: '$code direction');
      }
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
        final bar = names.bar(language.code);
        expect(bar.library, Language.spanish.tabNames['library']);
        expect(bar.words, Language.spanish.tabNames['words']);
        expect(bar.speak, Language.spanish.tabNames['speak']);
        expect(bar.me, Language.spanish.tabNames['me']);
        expect(bar.review, CoquiLabels.review);
        expect(bar.videos, 'Videos');
        expect(bar.script, 'Latn');
        expect(bar.direction, TextDirection.ltr);
        expect(names.town(language), _tabNames['map']);
      }
    },
  );
}
