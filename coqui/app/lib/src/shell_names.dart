/// The names a course's tab names do not have (Repaso, the Videos page, the Town), read from
/// `assets/shell/names.json`: course-language words are data, not code.
library;

import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart' show Language;
import 'package:coqui_ui/coqui_ui.dart' show CoquiLabels;
import 'package:flutter/services.dart' show AssetBundle;

/// The Videos page's own title (feature_video's, which it does not export), for a language with no word of its own.
const String _videosPageTitle = 'Videos';

/// The names by language code. Immutable.
class ShellNames {
  const ShellNames._(this._byCode);

  /// No names: every language gets the fallbacks.
  static const ShellNames none = ShellNames._({});

  /// The bundled file.
  static const String asset = 'assets/shell/names.json';

  final Map<String, Map<String, String>> _byCode;

  /// The file [source]: each language code to its `review`, `videos` and `town`. A name that is not a text, or is
  /// empty, is left out.
  factory ShellNames.parse(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    return ShellNames._({
      for (final entry in json.entries)
        if (entry.value case final Map<String, dynamic> names)
          entry.key: {
            for (final name in names.entries)
              if (name.value case final String word when word.isNotEmpty)
                name.key: word,
          },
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

  String? _of(Language language, String name) =>
      _byCode[language.code.split('-').first]?[name];

  /// Repaso's name in [language].
  String review(Language language) =>
      _of(language, 'review') ?? CoquiLabels.review;

  /// The Videos page's name in [language].
  String videos(Language language) =>
      _of(language, 'videos') ?? _videosPageTitle;

  /// The Town's name in [language] (else its map tab's name, which every [Language] has).
  String town(Language language) =>
      _of(language, 'town') ?? language.tabNames['map']!;
}
