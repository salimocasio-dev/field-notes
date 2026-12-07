// Page 38, section 6 (docs/proyecto/38-offline-dictionary.md).

/// One meaning the offline dictionary gives for a word.
class DictionaryMeaning {
  const DictionaryMeaning({required this.headword, required this.meaning});

  /// The word the meaning belongs to: the word itself, or its headword
  /// when the word is a form (`fue` gives `ir` and `ser`).
  final String headword;

  /// Short English meaning, at most 80 characters.
  final String meaning;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DictionaryMeaning &&
          other.headword == headword &&
          other.meaning == meaning;

  @override
  int get hashCode => Object.hash(headword, meaning);

  @override
  String toString() =>
      'DictionaryMeaning(headword: $headword, meaning: $meaning)';
}

/// Word meanings kept on the device. Never uses a network, never calls a
/// language model, never throws, and no returned future fails.
abstract interface class WordDictionary {
  /// The `Language.code` of the words it holds (`es`).
  String get languageCode;

  /// Up to two meanings for [word] as typed or tapped, more used first.
  /// Empty when the dictionary does not have it.
  Future<List<DictionaryMeaning>> lookup(String word);
}
