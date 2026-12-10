import 'dart:ui' show Rect;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/foundation.dart' show immutable;

/// The word the learner tapped in the caption, for the bubble over it.
@immutable
final class RoomWordSelection {
  const RoomWordSelection({
    required this.word,
    required this.meaning,
    required this.index,
    this.anchor,
    this.clipId,
    this.captionText,
  });

  final String word;
  final String meaning;

  /// The word's place in the caption line.
  final int? index;

  /// The word's box in the room's own coordinates; null when the tap came
  /// from somewhere that has none.
  final Rect? anchor;

  /// The clip the bubble's replay button plays.
  final String? clipId;

  /// The full caption line active when this selection was opened.
  final String? captionText;
}

/// One display token in a caption line, grouping em-dash syllable chunks into
/// a single indivisible word with its collapsed lookup form.
final class TownCaptionToken {
  const TownCaptionToken({
    required this.displayText,
    required this.lookupText,
    required this.syllableParts,
  });

  final String displayText;
  final String lookupText;
  final List<String> syllableParts;

  bool get hasSyllables => syllableParts.length > 1;
}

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
  TownWordLookup._(
    this.language,
    this._exactLower,
    this._folded,
    this._spacelessExact,
    this._spacelessFolded,
  );

  static final Expando<TownWordLookup> _packCache = Expando<TownWordLookup>(
    'townWordLookup',
  );

  static final RegExp _edgePunctuationRe = RegExp(
    r'^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$',
    unicode: true,
  );
  static final RegExp _whitespaceRe = RegExp(r'\s+');
  static final RegExp _emDashRunRe = RegExp(r'\s*—\s*');

  static const Map<String, String> _npcFamilyItemIds = {
    'mama': 'item_mom',
    'papa': 'item_dad',
    'abuela': 'item_grandmother',
    'abuelo': 'item_grandparent',
    'hermana': 'item_sister',
    'hermano': 'item_brother',
  };

  /// Language rules used for accent-folded fallback normalization.
  final Language language;
  final Map<String, TownItem> _exactLower;
  final Map<String, TownItem> _folded;
  final Map<String, TownItem> _spacelessExact;
  final Map<String, TownItem> _spacelessFolded;

  /// Returns the cached [TownWordLookup] for [pack].
  static TownWordLookup forPack(TownPack pack) {
    final cached = _packCache[pack];
    if (cached != null) return cached;

    final exactLower = <String, TownItem>{};
    final folded = <String, TownItem>{};
    final spacelessExact = <String, TownItem>{};
    final spacelessFolded = <String, TownItem>{};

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
      final exact = normalizeExactLower(rawKey);
      putIn(exactLower, exact, item);
      if (exact.contains(' ')) {
        putIn(spacelessExact, exact.replaceAll(' ', ''), item);
      }
      final fold = normalizeFolded(pack.language, rawKey);
      putIn(folded, fold, item);
      if (fold.contains(' ')) {
        putIn(spacelessFolded, fold.replaceAll(' ', ''), item);
      }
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

    for (final entry in _npcFamilyItemIds.entries) {
      final npc = pack.npcs[entry.key];
      final item = pack.items[entry.value];
      if (npc == null || item == null) continue;
      final shortName = npc.name.split(' (').first.trim();
      if (shortName.isNotEmpty) {
        put(shortName, item);
      }
    }

    final built = TownWordLookup._(
      pack.language,
      exactLower,
      folded,
      spacelessExact,
      spacelessFolded,
    );
    _packCache[pack] = built;
    return built;
  }

  /// Strips em-dash syllable separators and their surrounding spacing to form
  /// a single lookup string (e.g. `'Ma — mi?'` -> `'Mami?'`).
  static String collapseSyllableToken(String raw) =>
      raw.replaceAll(_emDashRunRe, '');

  /// Splits [text] into display tokens, grouping em-dash syllable chunks (and
  /// immediately preceding short particles that form a known multi-word phrase)
  /// into single indivisible [TownCaptionToken] entries.
  static List<TownCaptionToken> tokenizeCaption(
    String text, {
    TownWordLookup? lookup,
  }) {
    final rawParts = text
        .trim()
        .split(_whitespaceRe)
        .where((w) => w.isNotEmpty)
        .toList();
    if (rawParts.isEmpty) return const [];

    final grouped = <String>[];
    var i = 0;
    while (i < rawParts.length) {
      var current = rawParts[i];
      while (i + 2 < rawParts.length && rawParts[i + 1] == '—') {
        current = '$current — ${rawParts[i + 2]}';
        i += 2;
      }
      if (current.contains('—') &&
          grouped.isNotEmpty &&
          !grouped.last.contains('—')) {
        final prevClean = stripSurroundingPunctuation(grouped.last);
        if (prevClean.isNotEmpty && prevClean.length <= 4 && lookup != null) {
          final joined =
              '${collapseSyllableToken(grouped.last)} ${collapseSyllableToken(current)}';
          if (lookup._lookupKey(joined) != null) {
            grouped[grouped.length - 1] = '${grouped.last} $current';
            i++;
            continue;
          }
        }
      }
      grouped.add(current);
      i++;
    }

    return [
      for (final g in grouped)
        TownCaptionToken(
          displayText: g,
          lookupText: g.contains('—') ? collapseSyllableToken(g) : g,
          syllableParts: g.contains('—')
              ? g.split(_emDashRunRe).where((p) => p.isNotEmpty).toList()
              : <String>[g],
        ),
    ];
  }

  /// Tokenizes [text] using this pack's index for phrase-aware syllable merges.
  List<TownCaptionToken> tokenize(String text) =>
      tokenizeCaption(text, lookup: this);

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
    final collapsed = rawKey.contains('—')
        ? collapseSyllableToken(rawKey)
        : rawKey;
    final exactKey = normalizeExactLower(collapsed);
    if (exactKey.isNotEmpty) {
      final exactHit = _exactLower[exactKey];
      if (exactHit != null) return exactHit;
    }
    final foldedKey = normalizeFolded(language, collapsed);
    if (foldedKey.isNotEmpty) {
      final foldedHit = _folded[foldedKey];
      if (foldedHit != null) return foldedHit;
    }
    if (exactKey.isNotEmpty) {
      final spacelessHit = _spacelessExact[exactKey.replaceAll(' ', '')];
      if (spacelessHit != null) return spacelessHit;
    }
    if (foldedKey.isNotEmpty) {
      return _spacelessFolded[foldedKey.replaceAll(' ', '')];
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
      final words = tokenize(fullSubtitle);
      if (wordIndex >= 0 && wordIndex < words.length) {
        final candidates = <String>[
          if (wordIndex + 1 < words.length)
            '${words[wordIndex].lookupText} ${words[wordIndex + 1].lookupText}',
          if (wordIndex > 0)
            '${words[wordIndex - 1].lookupText} ${words[wordIndex].lookupText}',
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

  static const Set<String> _familySpeakerIds = {
    'mama',
    'abuela',
    'papa',
    'hermana',
  };

  /// Returns whether [rawWord] is used vocatively in [fullSubtitle].
  static bool isVocativeUse(
    String rawWord,
    String? fullSubtitle,
    String lemma, {
    int? wordIndex,
    TownWordLookup? lookup,
  }) {
    var trimmedRaw = rawWord.trim();
    if (trimmedRaw.isEmpty) return false;
    final hasSubtitle = fullSubtitle != null && fullSubtitle.trim().isNotEmpty;
    List<TownCaptionToken>? tokens;
    int? resolvedTokenIndex = wordIndex;
    if (hasSubtitle && wordIndex != null) {
      tokens = lookup != null
          ? lookup.tokenize(fullSubtitle)
          : tokenizeCaption(fullSubtitle);
      final normTarget = normalizeExactLower(trimmedRaw);
      if (wordIndex >= 0 &&
          wordIndex < tokens.length &&
          normalizeExactLower(tokens[wordIndex].displayText) == normTarget) {
        trimmedRaw = tokens[wordIndex].displayText.trim();
      } else {
        final splitWords = fullSubtitle
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
        if (wordIndex >= 0 &&
            wordIndex < splitWords.length &&
            normalizeExactLower(splitWords[wordIndex]) == normTarget) {
          trimmedRaw = splitWords[wordIndex].trim();
          resolvedTokenIndex = null;
          for (var i = 0; i < tokens.length; i++) {
            if (tokens[i].displayText.trim() == trimmedRaw) {
              resolvedTokenIndex = i;
              break;
            }
          }
        }
      }
    }
    final stripped = stripSurroundingPunctuation(trimmedRaw);
    if (stripped.isEmpty) return false;

    final isStandaloneExclamation =
        trimmedRaw.startsWith('¡') && trimmedRaw.endsWith('!');
    if (!hasSubtitle) {
      return isStandaloneExclamation;
    }

    if (isStandaloneExclamation) {
      final isInitial = resolvedTokenIndex != null
          ? resolvedTokenIndex == 0
          : fullSubtitle.trimLeft().startsWith(trimmedRaw);
      if (isInitial) return true;
    }

    final firstChar = stripped[0];
    final startsLowercase =
        firstChar == firstChar.toLowerCase() &&
        firstChar != firstChar.toUpperCase();
    final endsSentence =
        trimmedRaw.endsWith('.') ||
        trimmedRaw.endsWith('!') ||
        trimmedRaw.endsWith('?');
    if (!startsLowercase || !endsSentence) return false;

    if (resolvedTokenIndex != null) {
      tokens ??= lookup != null
          ? lookup.tokenize(fullSubtitle)
          : tokenizeCaption(fullSubtitle);
      if (resolvedTokenIndex > 0 && resolvedTokenIndex < tokens.length) {
        return tokens[resolvedTokenIndex - 1].displayText.trimRight().endsWith(
          ',',
        );
      }
      return false;
    }

    return fullSubtitle.contains(', $trimmedRaw');
  }

  /// Resolves Puerto Rican child-address gloss overrides (`papá`/`mamá`) when
  /// spoken vocatively by a family member inside the family house.
  static String? prVocativeMeaningOverride({
    required TownPack pack,
    required TownItem item,
    required String rawWord,
    required String? roomId,
    required String? speakerId,
    required String? fullSubtitle,
    int? wordIndex,
    TownWordLookup? lookup,
  }) {
    if (!pack.language.code.toLowerCase().startsWith('es')) return null;
    if (item.id != 'item_dad' && item.id != 'item_mom') return null;
    if (roomId == null || !HouseFloorPlanGraph.isHouseRoom(roomId)) return null;
    if (speakerId == null || !_familySpeakerIds.contains(speakerId)) {
      return null;
    }
    if (normalizeExactLower(rawWord) != normalizeExactLower(item.lemma)) {
      return null;
    }
    if (!isVocativeUse(
      rawWord,
      fullSubtitle,
      item.lemma,
      wordIndex: wordIndex,
      lookup: lookup ?? forPack(pack),
    )) {
      return null;
    }
    return item.id == 'item_dad'
        ? TownWording.prVocativePapaMeaning
        : TownWording.prVocativeMamaMeaning;
  }

  /// Whether [spokenNorm] matches [item]'s lemma, inflections, or synonyms.
  static bool matchesSpokenItem(
    Language language,
    String spokenNorm,
    TownItem item,
  ) {
    if (language.normalize(item.lemma).trim() == spokenNorm) return true;
    for (final entry in item.forms.entries) {
      if (entry.key == 'gender' || entry.key == 'article') continue;
      if (language.normalize(entry.value).trim() == spokenNorm) return true;
    }
    for (final syn in item.synonyms) {
      if (language.normalize(syn).trim() == spokenNorm) return true;
    }
    return false;
  }

  /// Normalizes a raw caption word token (collapsing em-dash syllables and
  /// stripping surrounding punctuation) for dictionary display/lookup.
  static String normalizedDisplayWord(String rawWord) {
    final collapsedRaw = rawWord.contains('—')
        ? collapseSyllableToken(rawWord)
        : rawWord;
    final stripped = stripSurroundingPunctuation(collapsedRaw);
    return stripped.isNotEmpty ? stripped : collapsedRaw.trim();
  }

  /// Resolves a pack word's gloss and clip when [rawWord] maps to a known item.
  static ({String? gloss, String word, String? meaning, String? clipId})?
  resolvePackWordGloss({
    required TownPack pack,
    required String rawWord,
    String? fullSubtitle,
    int? wordIndex,
    String? roomId,
    String? speakerId,
  }) {
    final lookup = forPack(pack);
    final item = lookup.lookup(
      rawWord,
      fullSubtitle: fullSubtitle,
      wordIndex: wordIndex,
    );
    if (item == null) return null;
    final clipId = item.forms['clipId']?.trim();
    final packMeaning = TownA1Layer.meaningForItem(item)?.trim();
    if (packMeaning == null || packMeaning.isEmpty) {
      return (gloss: null, word: item.lemma, meaning: null, clipId: clipId);
    }
    final meaning =
        prVocativeMeaningOverride(
          pack: pack,
          item: item,
          rawWord: rawWord,
          roomId: roomId,
          speakerId: speakerId,
          fullSubtitle: fullSubtitle,
          wordIndex: wordIndex,
          lookup: lookup,
        ) ??
        packMeaning;
    return (
      gloss: TownWording.wordMeaningGloss(item.lemma, meaning),
      word: item.lemma,
      meaning: meaning,
      clipId: clipId,
    );
  }

  /// Whether [r] carries a usable speech hypothesis without recognition errors.
  static bool isUsableSpeechResult(SpeechResult r) =>
      (r.error == null || r.error!.trim().isEmpty) &&
      (r.confidence == null ||
          (r.confidence!.isFinite && r.confidence! >= 0.5)) &&
      (r.topGuess?.trim().isNotEmpty ?? false);

  /// Grades [result] against [targetId] in an A1 local room prompt.
  static ({TownSpeechOutcomeKind kind, String? matchedItemId})
  evaluateLocalA1Speech({
    required TownPack pack,
    required SpeechResult result,
    required String targetId,
    required Iterable<TownTouchArea> touchAreas,
    required Set<String> lockedTouchAreaIds,
    required Iterable<String> homeItemIds,
  }) {
    if (!isUsableSpeechResult(result)) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final spokenNorm = pack.language.normalize(result.topGuess!).trim();
    if (spokenNorm.isEmpty) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final targetItem = pack.items[targetId];
    if (targetItem != null &&
        matchesSpokenItem(pack.language, spokenNorm, targetItem)) {
      return (kind: TownSpeechOutcomeKind.accepted, matchedItemId: targetId);
    }
    final roomItems = <String>{
      for (final ta in touchAreas)
        if (!lockedTouchAreaIds.contains(ta.id) && ta.itemId != null)
          ta.itemId!,
      ...homeItemIds,
    }..remove(targetId);
    for (final id in roomItems.toList()..sort()) {
      final item = pack.items[id];
      if (item != null && matchesSpokenItem(pack.language, spokenNorm, item)) {
        return (kind: TownSpeechOutcomeKind.wrongValidItem, matchedItemId: id);
      }
    }
    return (kind: TownSpeechOutcomeKind.missed, matchedItemId: null);
  }
}
