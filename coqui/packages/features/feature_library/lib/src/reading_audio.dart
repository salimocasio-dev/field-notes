import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_library/src/reading.dart';

/// Indexes existing recordings. A sentence never substitutes for a tapped word.
class ReadingAudio {
  ReadingAudio(CourseCatalog course) : _language = course.language {
    final catalog = course as Object;
    final review = catalog is RepasoCatalog ? catalog.repaso : null;
    final useNormalized = _language.script != 'Latn';

    void indexWord(String word, String clipId) {
      final rawKey = readingExactKey(word, language: _language);
      if (rawKey.isNotEmpty) {
        _exactWords.putIfAbsent(rawKey, () => (clip: clipId, word: word));
      }
      if (useNormalized) {
        final normKey = _norm(word);
        if (normKey.isNotEmpty) {
          _words.putIfAbsent(normKey, () => (clip: clipId, word: word));
        }
      }
    }

    bool matchesWord(String word, String clipText) {
      final rawWord = readingExactKey(word, language: _language);
      final rawClip = readingExactKey(clipText, language: _language);
      if (rawWord.isNotEmpty && rawClip == rawWord) return true;
      if (!useNormalized) return false;
      final normWord = _norm(word);
      final normClip = _norm(clipText);
      return normWord.isNotEmpty && normClip == normWord;
    }

    String? fallbackWordClip(RepasoWord word) {
      for (final line in word.pairLines) {
        if (course.clip(line.clip) != null &&
            matchesWord(word.word, line.text)) {
          return line.clip;
        }
      }
      for (final say in word.say) {
        if (course.clip(say.clip) != null && matchesWord(word.word, say.text)) {
          return say.clip;
        }
      }
      return null;
    }

    for (final word in review?.words ?? const <RepasoWord>[]) {
      final recording = word.solo;
      if (recording != null && course.clip(recording) != null) {
        indexWord(word.word, recording);
      } else {
        final fallback = fallbackWordClip(word);
        if (fallback != null) {
          indexWord(word.word, fallback);
        }
      }
    }
    for (final pair in course.pairs) {
      final clip = course.clip(pair.say);
      if (clip == null) continue;
      if (matchesWord(pair.word, clip.text)) {
        indexWord(pair.word, pair.say);
      }
    }
    for (final sentence in review?.sentences ?? const <RepasoSentence>[]) {
      if (course.clip(sentence.clip) != null) {
        final normKey = _norm(sentence.text);
        if (normKey.isNotEmpty) {
          _lines.putIfAbsent(normKey, () => sentence.clip);
        }
        final rawKey = readingExactKey(sentence.text, language: _language);
        if (rawKey.isNotEmpty) {
          _exactLines.putIfAbsent(rawKey, () => sentence.clip);
        }
      }
    }
  }

  final Language _language;
  final _words = <String, ({String clip, String word})>{};
  final _exactWords = <String, ({String clip, String word})>{};
  final _lines = <String, String>{};
  final _exactLines = <String, String>{};

  String _norm(String text) => _language.normalize(text).trim();

  ({String clip, String word})? word(String token) {
    final rawKey = readingExactKey(token, language: _language);
    if (rawKey.isNotEmpty) {
      final exact = _exactWords[rawKey];
      if (exact != null) return exact;
    }
    if (_language.script == 'Latn') return null;
    final normKey = _norm(token);
    if (normKey.isEmpty) return null;
    return _words[normKey];
  }

  String? line(String text) {
    final rawKey = readingExactKey(text, language: _language);
    if (rawKey.isNotEmpty) {
      final exact = _exactLines[rawKey] ?? _exactWords[rawKey]?.clip;
      if (exact != null) return exact;
    }
    final normKey = _norm(text);
    if (normKey.isEmpty) return null;
    return _lines[normKey] ?? _words[normKey]?.clip;
  }
}
