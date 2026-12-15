import 'package:coqui_contracts/coqui_contracts.dart';

/// Default minimum ASR confidence score accepted before treating a spoken
/// hypothesis as unrecognized.
const double kDefaultMinSpeechConfidence = 0.5;

const Set<String> _surfaceFormKeys = {
  'singular',
  'plural',
  'dual',
  'sg',
  'pl',
  'elided',
  'partitive',
  'spoken',
  'inflected',
};

final RegExp _whitespaceSplitRe = RegExp(r'\s+');

/// Outcome of matching a top-1 [SpeechResult] hypothesis against a target item
/// and the active scene's valid items.
final class TownSpeechMatchResult {
  const TownSpeechMatchResult({
    required this.kind,
    this.matchedItemId,
    this.spokenText,
    this.normalizedSpokenText,
  });

  final TownSpeechOutcomeKind kind;
  final String? matchedItemId;
  final String? spokenText;
  final String? normalizedSpokenText;

  @override
  bool operator ==(Object other) =>
      other is TownSpeechMatchResult &&
      other.kind == kind &&
      other.matchedItemId == matchedItemId &&
      other.spokenText == spokenText &&
      other.normalizedSpokenText == normalizedSpokenText;

  @override
  int get hashCode => Object.hash(
    TownSpeechMatchResult,
    kind,
    matchedItemId,
    spokenText,
    normalizedSpokenText,
  );

  @override
  String toString() =>
      'TownSpeechMatchResult(${kind.name}, item: $matchedItemId, spoken: $spokenText)';
}

Map<String, String> _buildDigitLookup(TownPack pack) {
  final map = <String, String>{};
  for (final entry in pack.digitWords.entries) {
    final key = entry.key.trim();
    if (key.isEmpty) continue;
    final normalizedWord = pack.language.normalize(entry.value).trim();
    if (normalizedWord.isNotEmpty) {
      map[key] = normalizedWord;
    }
  }
  for (final entry in pack.countWords.entries) {
    final key = entry.key.toString();
    if (map.containsKey(key)) continue;
    final fallback = entry.value['default'];
    if (fallback == null) continue;
    final normalizedWord = pack.language.normalize(fallback).trim();
    if (normalizedWord.isNotEmpty) {
      map[key] = normalizedWord;
    }
  }
  return map;
}

/// Normalizes [raw] speech text using [pack.language] and expands numeric digit
/// tokens using [pack.digitWords] (falling back to [pack.countWords]).
///
/// Returns `''` when no normalized tokens remain, or `' tok1 tok2 '` wrapped
/// with single spaces for exact token-boundary substring matching.
String normalizeTownSpeech(TownPack pack, String raw) {
  final base = pack.language.normalize(raw).trim();
  if (base.isEmpty) return '';

  final tokens = base
      .split(_whitespaceSplitRe)
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return '';

  final digitMap = _buildDigitLookup(pack);
  if (digitMap.isEmpty) {
    return ' ${tokens.join(' ')} ';
  }

  final expanded = <String>[];
  for (final token in tokens) {
    final replacement = digitMap[token];
    if (replacement != null && replacement.isNotEmpty) {
      for (final part in replacement.split(_whitespaceSplitRe)) {
        if (part.isNotEmpty) {
          expanded.add(part);
        }
      }
    } else {
      expanded.add(token);
    }
  }
  if (expanded.isEmpty) return '';
  return ' ${expanded.join(' ')} ';
}

/// Returns the deduplicated, normalized token-bounded surface forms for [item]
/// (`lemma`, `synonyms`, and surface-word entries in `forms`).
List<String> normalizedFormsForItem(TownPack pack, TownItem item) {
  final seen = <String>{};
  final result = <String>[];

  void addCandidate(String raw) {
    final normalized = normalizeTownSpeech(pack, raw);
    if (normalized.isNotEmpty && seen.add(normalized)) {
      result.add(normalized);
    }
  }

  addCandidate(item.lemma);
  for (final synonym in item.synonyms) {
    addCandidate(synonym);
  }
  for (final entry in item.forms.entries) {
    if (_surfaceFormKeys.contains(entry.key)) {
      addCandidate(entry.value);
    }
  }
  return List.unmodifiable(result);
}

int _tokenCount(String form) =>
    form.trim().split(_whitespaceSplitRe).where((t) => t.isNotEmpty).length;

/// Evaluates ONLY the top-1 ASR hypothesis (`result.topGuess`) against
/// [targetWordId] and valid items in [sceneItemIds].
/// A saved target contributes its surface word, and [acceptedPhrases] can
/// explicitly add other target forms.
TownSpeechMatchResult matchTopOneSpeech({
  required TownPack pack,
  required SpeechResult result,
  required String targetWordId,
  required Iterable<String> sceneItemIds,
  ProgressStore? progress,
  Iterable<String> acceptedPhrases = const [],
  double minConfidence = kDefaultMinSpeechConfidence,
}) {
  if (result.error != null && result.error!.trim().isNotEmpty) {
    return TownSpeechMatchResult(
      kind: TownSpeechOutcomeKind.unrecognized,
      spokenText: result.topGuess,
    );
  }

  final confidence = result.confidence;
  if (confidence != null &&
      (!confidence.isFinite || confidence < minConfidence)) {
    return TownSpeechMatchResult(
      kind: TownSpeechOutcomeKind.unrecognized,
      spokenText: result.topGuess,
    );
  }

  final topGuess = result.topGuess;
  if (topGuess == null) {
    return const TownSpeechMatchResult(
      kind: TownSpeechOutcomeKind.unrecognized,
    );
  }

  final normalized = normalizeTownSpeech(pack, topGuess);
  if (normalized.isEmpty) {
    return TownSpeechMatchResult(
      kind: TownSpeechOutcomeKind.unrecognized,
      spokenText: topGuess,
    );
  }

  final normalizedTrimmed = normalized.trim();
  final targetItem = pack.items[targetWordId];
  final baseForms = targetItem != null
      ? normalizedFormsForItem(pack, targetItem)
      : [
          normalizeTownSpeech(
            pack,
            progress?.addedWord(targetWordId)?.word ?? targetWordId,
          ),
        ];
  final targetForms = {
    ...baseForms,
    for (final phrase in acceptedPhrases) normalizeTownSpeech(pack, phrase),
  }..remove('');

  final pairs = <({bool isTarget, String itemId, String form, int tokenCount})>[
    for (final form in targetForms)
      (
        isTarget: true,
        itemId: targetWordId,
        form: form,
        tokenCount: _tokenCount(form),
      ),
  ];

  final candidateIds = <String>{
    for (final id in sceneItemIds)
      if (id != targetWordId && pack.items.containsKey(id)) id,
  };

  for (final itemId in candidateIds) {
    final item = pack.items[itemId]!;
    for (final form in normalizedFormsForItem(pack, item)) {
      pairs.add((
        isTarget: false,
        itemId: itemId,
        form: form,
        tokenCount: _tokenCount(form),
      ));
    }
  }

  pairs.sort((a, b) {
    final byTokens = b.tokenCount.compareTo(a.tokenCount);
    if (byTokens != 0) return byTokens;
    final byLength = b.form.length.compareTo(a.form.length);
    if (byLength != 0) return byLength;
    final byTarget = (a.isTarget ? 0 : 1).compareTo(b.isTarget ? 0 : 1);
    if (byTarget != 0) return byTarget;
    return a.itemId.compareTo(b.itemId);
  });

  for (final pair in pairs) {
    if (normalized.contains(pair.form)) {
      return TownSpeechMatchResult(
        kind: pair.isTarget
            ? TownSpeechOutcomeKind.accepted
            : TownSpeechOutcomeKind.wrongValidItem,
        matchedItemId: pair.itemId,
        spokenText: topGuess,
        normalizedSpokenText: normalizedTrimmed,
      );
    }
  }

  return TownSpeechMatchResult(
    kind: TownSpeechOutcomeKind.unrecognized,
    spokenText: topGuess,
    normalizedSpokenText: normalizedTrimmed,
  );
}
