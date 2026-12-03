/// Pure Dart text & digit normalizer matching `coqui_contracts`'s `Language.normalize`.
///
/// Supports `Latn` (Latin script, mirroring `normalize_table.dart` + `latin_rules.dart`)
/// and `Arab` (Arabic script, mirroring `_normalizeArabic`), plus whole-token digit
/// mapping and `SpeechResult.normalizeConfidence` semantics.
library;

/// Folding table for Latin-script characters, matching `coqui_contracts` `normalizeTable`.
const Map<String, String> _latinNormalizeTable = {
  '': '\u{300}\u{301}\u{302}\u{303}\u{304}\u{305}\u{306}\u{307}\u{308}\u{309}\u{30a}\u{30b}\u{30c}\u{30d}\u{30e}\u{30f}\u{310}\u{311}\u{312}\u{313}\u{314}\u{315}\u{316}\u{317}\u{318}\u{319}\u{31a}\u{31b}\u{31c}\u{31d}\u{31e}\u{31f}\u{320}\u{321}\u{322}\u{323}\u{324}\u{325}\u{326}\u{327}\u{328}\u{329}\u{32a}\u{32b}\u{32c}\u{32d}\u{32e}\u{32f}\u{330}\u{331}\u{332}\u{333}\u{334}\u{335}\u{336}\u{337}\u{338}\u{339}\u{33a}\u{33b}\u{33c}\u{33d}\u{33e}\u{33f}\u{340}\u{341}\u{342}\u{343}\u{344}\u{345}\u{346}\u{347}\u{348}\u{349}\u{34a}\u{34b}\u{34c}\u{34d}\u{34e}\u{34f}\u{350}\u{351}\u{352}\u{353}\u{354}\u{355}\u{356}\u{357}\u{358}\u{359}\u{35a}\u{35b}\u{35c}\u{35d}\u{35e}\u{35f}\u{360}\u{361}\u{362}\u{363}\u{364}\u{365}\u{366}\u{367}\u{368}\u{369}\u{36a}\u{36b}\u{36c}\u{36d}\u{36e}\u{36f}',
  'a': '\u{41}\u{c0}\u{c1}\u{c2}\u{c3}\u{c4}\u{c5}\u{e0}\u{e1}\u{e2}\u{e3}\u{e4}\u{e5}\u{100}\u{101}\u{102}\u{103}\u{104}\u{105}\u{1cd}\u{1ce}\u{1de}\u{1df}\u{1e0}\u{1e1}\u{1fa}\u{1fb}\u{200}\u{201}\u{202}\u{203}\u{226}\u{227}\u{1e00}\u{1e01}\u{1ea0}\u{1ea1}\u{1ea2}\u{1ea3}\u{1ea4}\u{1ea5}\u{1ea6}\u{1ea7}\u{1ea8}\u{1ea9}\u{1eaa}\u{1eab}\u{1eac}\u{1ead}\u{1eae}\u{1eaf}\u{1eb0}\u{1eb1}\u{1eb2}\u{1eb3}\u{1eb4}\u{1eb5}\u{1eb6}\u{1eb7}\u{212b}',
  'b': '\u{42}\u{1e02}\u{1e03}\u{1e04}\u{1e05}\u{1e06}\u{1e07}',
  'c': '\u{43}\u{c7}\u{e7}\u{106}\u{107}\u{108}\u{109}\u{10a}\u{10b}\u{10c}\u{10d}\u{1e08}\u{1e09}',
  'd': '\u{44}\u{10e}\u{10f}\u{1e0a}\u{1e0b}\u{1e0c}\u{1e0d}\u{1e0e}\u{1e0f}\u{1e10}\u{1e11}\u{1e12}\u{1e13}',
  'e': '\u{45}\u{c8}\u{c9}\u{ca}\u{cb}\u{e8}\u{e9}\u{ea}\u{eb}\u{112}\u{113}\u{114}\u{115}\u{116}\u{117}\u{118}\u{119}\u{11a}\u{11b}\u{204}\u{205}\u{206}\u{207}\u{228}\u{229}\u{1e14}\u{1e15}\u{1e16}\u{1e17}\u{1e18}\u{1e19}\u{1e1a}\u{1e1b}\u{1e1c}\u{1e1d}\u{1eb8}\u{1eb9}\u{1eba}\u{1ebb}\u{1ebc}\u{1ebd}\u{1ebe}\u{1ebf}\u{1ec0}\u{1ec1}\u{1ec2}\u{1ec3}\u{1ec4}\u{1ec5}\u{1ec6}\u{1ec7}',
  'f': '\u{46}\u{1e1e}\u{1e1f}',
  'g': '\u{47}\u{11c}\u{11d}\u{11e}\u{11f}\u{120}\u{121}\u{122}\u{123}\u{1e6}\u{1e7}\u{1f4}\u{1f5}\u{1e20}\u{1e21}',
  'h': '\u{48}\u{124}\u{125}\u{21e}\u{21f}\u{1e22}\u{1e23}\u{1e24}\u{1e25}\u{1e26}\u{1e27}\u{1e28}\u{1e29}\u{1e2a}\u{1e2b}\u{1e96}',
  'i': '\u{49}\u{cc}\u{cd}\u{ce}\u{cf}\u{ec}\u{ed}\u{ee}\u{ef}\u{128}\u{129}\u{12a}\u{12b}\u{12c}\u{12d}\u{12e}\u{12f}\u{130}\u{1cf}\u{1d0}\u{208}\u{209}\u{20a}\u{20b}\u{1e2c}\u{1e2d}\u{1e2e}\u{1e2f}\u{1ec8}\u{1ec9}\u{1eca}\u{1ecb}',
  'j': '\u{4a}\u{134}\u{135}\u{1f0}',
  'k': '\u{4b}\u{136}\u{137}\u{1e8}\u{1e9}\u{1e30}\u{1e31}\u{1e32}\u{1e33}\u{1e34}\u{1e35}\u{212a}',
  'l': '\u{4c}\u{139}\u{13a}\u{13b}\u{13c}\u{13d}\u{13e}\u{1e36}\u{1e37}\u{1e38}\u{1e39}\u{1e3a}\u{1e3b}\u{1e3c}\u{1e3d}',
  'm': '\u{4d}\u{1e3e}\u{1e3f}\u{1e40}\u{1e41}\u{1e42}\u{1e43}',
  'n': '\u{4e}\u{d1}\u{f1}\u{143}\u{144}\u{145}\u{146}\u{147}\u{148}\u{1f8}\u{1f9}\u{1e44}\u{1e45}\u{1e46}\u{1e47}\u{1e48}\u{1e49}\u{1e4a}\u{1e4b}',
  'o': '\u{4f}\u{d2}\u{d3}\u{d4}\u{d5}\u{d6}\u{f2}\u{f3}\u{f4}\u{f5}\u{f6}\u{14c}\u{14d}\u{14e}\u{14f}\u{150}\u{151}\u{1a0}\u{1a1}\u{1d1}\u{1d2}\u{1ea}\u{1eb}\u{1ec}\u{1ed}\u{20c}\u{20d}\u{20e}\u{20f}\u{22a}\u{22b}\u{22c}\u{22d}\u{22e}\u{22f}\u{230}\u{231}\u{1e4c}\u{1e4d}\u{1e4e}\u{1e4f}\u{1e50}\u{1e51}\u{1e52}\u{1e53}\u{1ecc}\u{1ecd}\u{1ece}\u{1ecf}\u{1ed0}\u{1ed1}\u{1ed2}\u{1ed3}\u{1ed4}\u{1ed5}\u{1ed6}\u{1ed7}\u{1ed8}\u{1ed9}\u{1eda}\u{1edb}\u{1edc}\u{1edd}\u{1ede}\u{1edf}\u{1ee0}\u{1ee1}\u{1ee2}\u{1ee3}',
  'oe': '\u{152}\u{153}',
  'p': '\u{50}\u{1e54}\u{1e55}\u{1e56}\u{1e57}',
  'q': '\u{51}',
  'r': '\u{52}\u{154}\u{155}\u{156}\u{157}\u{158}\u{159}\u{210}\u{211}\u{212}\u{213}\u{1e58}\u{1e59}\u{1e5a}\u{1e5b}\u{1e5c}\u{1e5d}\u{1e5e}\u{1e5f}',
  's': '\u{53}\u{15a}\u{15b}\u{15c}\u{15d}\u{15e}\u{15f}\u{160}\u{161}\u{218}\u{219}\u{1e60}\u{1e61}\u{1e62}\u{1e63}\u{1e64}\u{1e65}\u{1e66}\u{1e67}\u{1e68}\u{1e69}',
  't': '\u{54}\u{162}\u{163}\u{164}\u{165}\u{21a}\u{21b}\u{1e6a}\u{1e6b}\u{1e6c}\u{1e6d}\u{1e6e}\u{1e6f}\u{1e70}\u{1e71}\u{1e97}',
  'u': '\u{55}\u{d9}\u{da}\u{db}\u{dc}\u{f9}\u{fa}\u{fb}\u{fc}\u{168}\u{169}\u{16a}\u{16b}\u{16c}\u{16d}\u{16e}\u{16f}\u{170}\u{171}\u{172}\u{173}\u{1af}\u{1b0}\u{1d3}\u{1d4}\u{1d5}\u{1d6}\u{1d7}\u{1d8}\u{1d9}\u{1da}\u{1db}\u{1dc}\u{214}\u{215}\u{216}\u{217}\u{1e72}\u{1e73}\u{1e74}\u{1e75}\u{1e76}\u{1e77}\u{1e78}\u{1e79}\u{1e7a}\u{1e7b}\u{1ee4}\u{1ee5}\u{1ee6}\u{1ee7}\u{1ee8}\u{1ee9}\u{1eea}\u{1eeb}\u{1eec}\u{1eed}\u{1eee}\u{1eef}\u{1ef0}\u{1ef1}',
  'v': '\u{56}\u{1e7c}\u{1e7d}\u{1e7e}\u{1e7f}',
  'w': '\u{57}\u{174}\u{175}\u{1e80}\u{1e81}\u{1e82}\u{1e83}\u{1e84}\u{1e85}\u{1e86}\u{1e87}\u{1e88}\u{1e89}\u{1e98}',
  'x': '\u{58}\u{1e8a}\u{1e8b}\u{1e8c}\u{1e8d}',
  'y': '\u{59}\u{dd}\u{fd}\u{ff}\u{176}\u{177}\u{178}\u{232}\u{233}\u{1e8e}\u{1e8f}\u{1e99}\u{1ef2}\u{1ef3}\u{1ef4}\u{1ef5}\u{1ef6}\u{1ef7}\u{1ef8}\u{1ef9}',
  'z': '\u{5a}\u{179}\u{17a}\u{17b}\u{17c}\u{17d}\u{17e}\u{1e90}\u{1e91}\u{1e92}\u{1e93}\u{1e94}\u{1e95}',
};

final Map<int, String> _latinFold = {
  for (final e in _latinNormalizeTable.entries)
    for (final rune in e.value.runes) rune: e.key,
};

final RegExp _notLatinWord = RegExp('[^a-z0-9]+');
final RegExp _notArabicWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Normalizes [text] for the given ISO 15924 [script] (`'Latn'` or `'Arab'`),
/// returning a trimmed, lowercase, punctuation-collapsed string.
///
/// Throws [UnsupportedError] for unknown scripts.
String normalizeText(String? text, {String script = 'Latn'}) {
  switch (script) {
    case 'Latn':
      return _normalizeLatin(text);
    case 'Arab':
      return _normalizeArabic(text);
    default:
      throw UnsupportedError('No word rules for script "$script".');
  }
}

String _normalizeLatin(String? s) {
  final out = StringBuffer();
  for (final rune in (s ?? '').runes) {
    if ((rune >= 0x61 && rune <= 0x7a) || (rune >= 0x30 && rune <= 0x39)) {
      out.writeCharCode(rune);
    } else {
      out.write(_latinFold[rune] ?? ' ');
    }
  }
  return out.toString().replaceAll(_notLatinWord, ' ').trim();
}

String _normalizeArabic(String? s) {
  final out = StringBuffer();
  for (final rune in (s ?? '').toLowerCase().runes) {
    if ((rune >= 0x0610 && rune <= 0x061a) ||
        (rune >= 0x064b && rune <= 0x065f) ||
        rune == 0x0670 ||
        (rune >= 0x06d6 && rune <= 0x06ed) ||
        rune == 0x0640) {
      continue;
    }
    if (rune == 0x0622 || rune == 0x0623 || rune == 0x0625 || rune == 0x0671) {
      out.writeCharCode(0x0627);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString().replaceAll(_notArabicWord, ' ').trim();
}

/// Normalizes [text] for [script] and splits on `' '` (dropping empties),
/// applying [digitWords] at the **whole-token level ONLY**.
List<String> tokenizeNormalized(
  String? text, {
  String script = 'Latn',
  Map<String, String> digitWords = const {},
}) {
  final normalized = normalizeText(text, script: script);
  if (normalized.isEmpty) return const [];

  final normalizedDigits = <String, List<String>>{};
  if (digitWords.isNotEmpty) {
    for (final entry in digitWords.entries) {
      final normKey = normalizeText(entry.key, script: script);
      if (normKey.isEmpty) continue;
      final valueTokens = normalizeText(
        entry.value,
        script: script,
      ).split(' ').where((t) => t.isNotEmpty).toList();
      if (valueTokens.isEmpty) continue;
      normalizedDigits[normKey] = valueTokens;
    }
  }

  final out = <String>[];
  for (final token in normalized.split(' ')) {
    if (token.isEmpty) continue;
    final replacement = normalizedDigits[token];
    if (replacement != null) {
      out.addAll(replacement);
    } else {
      out.add(token);
    }
  }
  return List<String>.unmodifiable(out);
}

/// Returns `true` iff [needle] is non-empty and occurs as a contiguous slice
/// of [haystack].
bool containsTokenSequence(List<String> haystack, List<String> needle) {
  if (needle.isEmpty || needle.length > haystack.length) {
    return false;
  }
  final maxStart = haystack.length - needle.length;
  for (var i = 0; i <= maxStart; i++) {
    var matches = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matches = false;
        break;
      }
    }
    if (matches) return true;
  }
  return false;
}

/// Mirrors `SpeechResult.normalizeConfidence`: returns `null` when
/// `!hasRating || raw == null || !raw.isFinite || raw <= 0.0`; clamps `> 1.0`
/// to `1.0`.
double? normalizeConfidence(num? raw, {bool hasRating = true}) {
  if (!hasRating || raw == null || !raw.isFinite || raw <= 0.0) {
    return null;
  }
  final d = raw.toDouble();
  return d > 1.0 ? 1.0 : d;
}
