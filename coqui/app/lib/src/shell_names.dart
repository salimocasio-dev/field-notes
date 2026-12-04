/// The bar's course-language words, read from `assets/shell/names.json`: the Town's name, and the French and Arabic
/// [Language]s. Words of a course language are data, not code. They do not come from a pack, so the bar and the
/// languages sheet are in the chosen language before any pack or course loads, and when one fails. Spanish is
/// [Language.spanish]. Each `language` in the file is a copy of the Town pack's (`content/town/<code>/manifest.json`;
/// a test keeps them the same).
library;

import 'dart:convert';

import 'package:app/src/town_runtime.dart' show townPackOptions;
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:flutter/services.dart' show AssetBundle;

typedef _Names = ({String? town, Language? language});

/// The names by language code. Immutable.
class ShellNames {
  const ShellNames._(this._byCode);

  /// No names: Spanish only, and the Town goes by the map tab's name.
  static const ShellNames none = ShellNames._({});

  /// The bundled file.
  static const String asset = 'assets/shell/names.json';

  final Map<String, _Names> _byCode;

  /// The file [source]: each language code to its `town` and, for a language that is not Spanish, its `language` (the
  /// shape of a Town manifest's). What cannot be read is left out.
  factory ShellNames.parse(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    return ShellNames._({
      for (final MapEntry(key: code, :value) in json.entries)
        if (value is Map<String, dynamic>)
          code: (
            town: switch (value['town']) {
              final String word when word.isNotEmpty => word,
              _ => null,
            },
            language: _languageOf(code, value['language']),
          ),
    });
  }

  /// The file read from [bundle]; [none] when it cannot be read: the app starts without it.
  static Future<ShellNames> load(AssetBundle bundle) async {
    try {
      return ShellNames.parse(await bundle.loadString(asset, cache: false));
    } catch (_) {
      return none;
    }
  }

  // The app's code (`fr`), not the pack's (`fr-FR`): progress is stored by it.
  static Language? _languageOf(String code, Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    Map<String, String> words(String key) =>
        Map<String, String>.from(raw[key] as Map);
    try {
      return Language(
        code: code,
        englishName: raw['englishName'] as String,
        nativeName: raw['nativeName'] as String,
        recognitionLocale: raw['recognitionLocale'] as String,
        direction: switch (raw['direction']) {
          'ltr' => LanguageDirection.ltr,
          'rtl' => LanguageDirection.rtl,
          _ => throw const FormatException('direction'),
        },
        script: raw['script'] as String,
        partnerName: raw['partnerName'] as String,
        callAgentId: raw['callAgentId'] as String,
        micWords: words('micWords'),
        tabNames: words('tabNames'),
        a11yWords: raw['a11yWords'] == null ? const {} : words('a11yWords'),
      );
    } catch (_) {
      return null;
    }
  }

  static String _base(String code) => code.split('-').first;

  /// The language [code] names; Spanish for one the file does not have.
  Language language(String code) =>
      _byCode[_base(code)]?.language ?? Language.spanish;

  /// The Town's name in [language] (else its map tab's name, which every [Language] has).
  String town(Language language) =>
      _byCode[_base(language.code)]?.town ?? language.tabNames['map']!;

  /// The languages the app offers, in the order of the Town's packs.
  List<Language> get languages => [
    for (final option in townPackOptions)
      if (option.code == Language.spanish.code)
        Language.spanish
      else
        ?_byCode[option.code]?.language,
  ];
}
