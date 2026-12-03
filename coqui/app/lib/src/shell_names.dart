/// The Town bar's names, script and direction for each language, and the Town's name, read from
/// `assets/shell/names.json`: course-language words are data, not code. They do not come from a pack, so the bar is in
/// the chosen language while its pack loads and when it fails. The four tab names, the script and the direction are
/// the Town packs' own (`content/town/<code>/manifest.json`; a test keeps them the same).
library;

import 'dart:convert';
import 'dart:ui' show TextDirection;

import 'package:coqui_contracts/coqui_contracts.dart' show Language;
import 'package:coqui_ui/coqui_ui.dart' show CoquiLabels;
import 'package:flutter/services.dart' show AssetBundle;

/// The Videos page's own title (feature_video's, which it does not export), for a language with no word of its own.
const String _videosPageTitle = 'Videos';

/// What the Town bar writes for one language: the six parts' names, and how they are written.
typedef TownBarNames = ({
  String library,
  String words,
  String review,
  String speak,
  String videos,
  String me,
  String script,
  TextDirection direction,
});

/// The names by language code. Immutable.
class ShellNames {
  const ShellNames._(this._byCode);

  /// No names: every language gets the fallbacks.
  static const ShellNames none = ShellNames._({});

  /// The bundled file.
  static const String asset = 'assets/shell/names.json';

  final Map<String, Map<String, String>> _byCode;

  /// The file [source]: each language code to its `library`, `words`, `review`, `speak`, `videos`, `me`, `town`,
  /// `script` and `direction`. A value that is not a text, or is empty, is left out.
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

  /// The bar's names for the language [code]. What the file does not give is Spanish: the course's tab names, Repaso's
  /// title and the Videos page's, written left to right in Latin script.
  TownBarNames bar(String code) {
    final names = _byCode[code] ?? const <String, String>{};
    String tab(String id) => names[id] ?? Language.spanish.tabNames[id]!;
    return (
      library: tab('library'),
      words: tab('words'),
      review: names['review'] ?? CoquiLabels.review,
      speak: tab('speak'),
      videos: names['videos'] ?? _videosPageTitle,
      me: tab('me'),
      script: names['script'] ?? Language.spanish.script,
      direction: names['direction'] == 'rtl'
          ? TextDirection.rtl
          : TextDirection.ltr,
    );
  }

  /// The Town's name in [language] (else its map tab's name, which every [Language] has).
  String town(Language language) =>
      _byCode[language.code.split('-').first]?['town'] ??
      language.tabNames['map']!;
}
