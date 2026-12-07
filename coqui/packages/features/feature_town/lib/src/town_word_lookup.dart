import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/wording.dart';

/// Accent-aware and punctuation-stripping word lookup index over a [TownPack].
///
/// Builds two indexes per [TownPack] (cached via [Expando]):
/// 1. `exactLower`: accent-preserving lowercase + surrounding-punctuation-stripped.
/// 2. `folded`: accent-folded via [Language.normalize] + punctuation-stripped.
///
/// Always checks `exactLower` first and falls back to `folded` so accented
/// forms (e.g. `"Tómate"` -> `verb_drink_take`) never collide with unaccented
/// words (`"tomate"` -> `item_tomato`).
final class TownWordLookup {
  TownWordLookup._(this.language, this._exactLower, this._folded);

  static final Expando<TownWordLookup> _packCache = Expando<TownWordLookup>(
    'townWordLookup',
  );

  static final RegExp _edgePunctuationRe = RegExp(
    r'^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$',
    unicode: true,
  );
  static final RegExp _whitespaceRe = RegExp(r'\s+');

  /// Language rules used for accent-folded fallback normalization.
  final Language language;
  final Map<String, TownItem> _exactLower;
  final Map<String, TownItem> _folded;

  /// Returns the cached [TownWordLookup] for [pack].
  static TownWordLookup forPack(TownPack pack) {
    final cached = _packCache[pack];
    if (cached != null) return cached;

    final exactLower = <String, TownItem>{};
    final folded = <String, TownItem>{};

    void putIn(Map<String, TownItem> map, String key, TownItem item) {
      if (key.isEmpty) return;
      final existing = map[key];
      if (existing == null) {
        map[key] = item;
        return;
      }
      final existingExplicit = existing.meaning?.trim();
      final itemExplicit = item.meaning?.trim();
      if ((existingExplicit == null || existingExplicit.isEmpty) &&
          itemExplicit != null &&
          itemExplicit.isNotEmpty) {
        map[key] = item;
        return;
      }
      if (TownA1Layer.meaningForItem(existing) == null &&
          TownA1Layer.meaningForItem(item) != null) {
        map[key] = item;
      }
    }

    void put(String rawKey, TownItem item) {
      putIn(exactLower, normalizeExactLower(rawKey), item);
      putIn(folded, normalizeFolded(pack.language, rawKey), item);
    }

    for (final item in pack.items.values) {
      put(item.lemma, item);
      for (final entry in item.forms.entries) {
        if (entry.key == 'gender' ||
            entry.key == 'article' ||
            entry.key == 'clipId') {
          continue;
        }
        put(entry.value, item);
      }
      for (final syn in item.synonyms) {
        put(syn, item);
      }
    }

    final built = TownWordLookup._(pack.language, exactLower, folded);
    _packCache[pack] = built;
    return built;
  }

  /// Returns [dictionary] when its [WordDictionary.languageCode] matches
  /// [pack]'s [Language.code], otherwise `null`.
  static WordDictionary? dictionaryForPack(
    TownPack pack,
    WordDictionary? dictionary,
  ) {
    if (dictionary != null && dictionary.languageCode == pack.language.code) {
      return dictionary;
    }
    return null;
  }

  /// Formats up to two distinct non-empty [DictionaryMeaning] entries into a
  /// single chip gloss, or `null` when no valid entries remain.
  static String? formatDictionaryGloss(List<DictionaryMeaning> meanings) {
    final seenHeadwords = <String>{};
    final parts = <String>[];
    for (final entry in meanings) {
      final headword = entry.headword.trim();
      final meaning = entry.meaning.trim();
      if (headword.isEmpty || meaning.isEmpty) continue;
      final dedupeKey = headword.toLowerCase();
      if (!seenHeadwords.add(dedupeKey)) continue;
      parts.add(TownWording.wordMeaningGloss(headword, meaning));
      if (parts.length == 2) break;
    }
    if (parts.isEmpty) return null;
    return TownWording.joinWordMeaningGlosses(parts);
  }

  /// Strips leading and trailing punctuation/non-letter/non-digit characters
  /// while preserving interior letters, marks, digits, apostrophes, and hyphens.
  static String stripSurroundingPunctuation(String raw) =>
      raw.trim().replaceAll(_edgePunctuationRe, '').trim();

  /// Accent-preserving lowercase key with surrounding punctuation stripped per
  /// token and interior whitespace collapsed.
  static String normalizeExactLower(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final tokens = <String>[];
    for (final part in trimmed.split(_whitespaceRe)) {
      final stripped = stripSurroundingPunctuation(part);
      if (stripped.isNotEmpty) {
        tokens.add(stripped.toLowerCase());
      }
    }
    return tokens.join(' ');
  }

  /// Accent-folded key using [language.normalize] with surrounding punctuation
  /// stripped and whitespace collapsed.
  static String normalizeFolded(Language language, String raw) {
    try {
      final norm = language.normalize(raw).trim();
      if (norm.isEmpty) return '';
      return stripSurroundingPunctuation(norm).replaceAll(_whitespaceRe, ' ');
    } on UnsupportedError {
      return normalizeExactLower(raw);
    }
  }

  TownItem? _lookupKey(String rawKey) {
    final exactKey = normalizeExactLower(rawKey);
    if (exactKey.isNotEmpty) {
      final exactHit = _exactLower[exactKey];
      if (exactHit != null) return exactHit;
    }
    final foldedKey = normalizeFolded(language, rawKey);
    if (foldedKey.isNotEmpty) {
      return _folded[foldedKey];
    }
    return null;
  }

  /// Resolves [rawWord] (or an adjacent 2-word pair around [wordIndex] in
  /// [fullSubtitle] when needed) to its [TownItem], preferring exact accented
  /// lowercase matches before falling back to accent-folded matches.
  TownItem? lookup(String rawWord, {String? fullSubtitle, int? wordIndex}) {
    final direct = _lookupKey(rawWord);
    final directMeaning = direct != null
        ? TownA1Layer.meaningForItem(direct)
        : null;
    if (direct != null && directMeaning != null && directMeaning.isNotEmpty) {
      return direct;
    }

    if (fullSubtitle != null && wordIndex != null) {
      final words = fullSubtitle
          .split(_whitespaceRe)
          .where((w) => w.isNotEmpty)
          .toList();
      if (wordIndex >= 0 && wordIndex < words.length) {
        final candidates = <String>[
          if (wordIndex + 1 < words.length)
            '${words[wordIndex]} ${words[wordIndex + 1]}',
          if (wordIndex > 0) '${words[wordIndex - 1]} ${words[wordIndex]}',
        ];
        for (final pair in candidates) {
          final pairItem = _lookupKey(pair);
          final pairMeaning = pairItem != null
              ? TownA1Layer.meaningForItem(pairItem)
              : null;
          if (pairItem != null &&
              pairMeaning != null &&
              pairMeaning.isNotEmpty) {
            return pairItem;
          }
        }
      }
    }

    return direct;
  }
}
