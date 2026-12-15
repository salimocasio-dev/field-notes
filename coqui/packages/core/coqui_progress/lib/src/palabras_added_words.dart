import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/js.dart';
import 'package:coqui_progress/src/palabras_word_records.dart';

/// Maintains added words, their initial review records, and legacy extras.
class PalabrasAddedWords {
  PalabrasAddedWords(this._db, this._records, this._clock);

  final Map<String, dynamic> _db;
  final PalabrasWordRecords _records;
  final Clock _clock;

  static final RegExp _whitespaceRuns = RegExp(r'\s+');

  static String _normalizeCanonicalWord(String raw) =>
      raw.trim().replaceAll(_whitespaceRuns, ' ');

  // app.html palabras: ex=db().extra||[]
  List<String> get added {
    final x = _db['extra'];
    return jsTruthy(x) ? [for (final w in x as List<dynamic>) w as String] : [];
  }

  // app.html: extra. The value is trimmed as JavaScript trims; an empty one is dropped (nothing is
  // changed or saved); the rest goes to the end of `extra`, with no check for a word that is
  // already there and no limit on the length or the number.
  bool add(String wordOrGoal) {
    final v = jsTrim(wordOrGoal);
    if (v.isEmpty) return false;
    _db['extra'] = jsTruthy(_db['extra']) ? _db['extra'] : <Object?>[];
    (_db['extra'] as List<dynamic>).add(v);
    return true;
  }

  // ---- AddedWordsProgressStore (db.addedWords) ------------------------------------------------

  List<AddedWord> readAddedWords() {
    final rawList = _db['addedWords'];
    if (rawList is! List) return const [];
    final parsed = <AddedWord>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      try {
        parsed.add(AddedWord.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // Skip malformed added word entries gracefully.
      }
    }
    return deduplicateAddedWords(parsed);
  }

  bool _hasEarProgress(Map<String, dynamic> r) {
    final ear = r['ear'];
    if (ear is! Map<String, dynamic>) return false;
    return jsNumberAt(ear, 'etapa') > 0 ||
        jsTruthy(ear['due']) ||
        jsNumberAt(ear, 'n') > 0 ||
        jsTruthy(ear['presunta']);
  }

  void _scheduleAddedWordRecord(String word, int nowMs) {
    final key = addedWordKey(word);
    final records = _db['palabras'];
    if (key.isEmpty || records is! Map<String, dynamic>) return;
    if (!records.containsKey(key)) {
      final r = _records.ensureWord(key);
      r['agregada'] = 1;
      final ear = _records.skillOf(r, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
      return;
    }
    final existing = records[key];
    if (existing is Map<String, dynamic> &&
        existing['w'] is String &&
        (existing['w'] as String).trim().isNotEmpty &&
        !_hasEarProgress(existing) &&
        jsNumberAt(existing, 'oida') == 0) {
      existing['earAgregada'] = 1;
      final ear = _records.ensureSkill(existing, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
    }
  }

  AddedWord? addedWord(String word) {
    final key = addedWordKey(word);
    if (key.isEmpty) return null;
    for (final entry in readAddedWords()) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  ({AddedWord entry, bool changed}) addAddedWord(AddedWord entry) {
    final current = readAddedWords();
    for (final existing in current) {
      if (existing.key == entry.key) return (entry: existing, changed: false);
    }
    final next = [...current, entry];
    _db['addedWords'] = [for (final e in next) e.toJson()];
    _records.foldWordAliases({entry.key});
    _scheduleAddedWordRecord(entry.word, _clock.nowMs());
    return (entry: entry, changed: true);
  }

  ({AddedWord? entry, bool changed}) editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  }) {
    final key = addedWordKey(word);
    if (key.isEmpty) return (entry: null, changed: false);
    final entries = [...readAddedWords()];
    final index = entries.indexWhere((e) => e.key == key);
    if (index < 0) return (entry: null, changed: false);
    final updated = entries[index].copyWith(
      meaning: meaning,
      clearMeaning: clearMeaning,
      sentence: sentence,
      clearSentence: clearSentence,
    );
    if (updated == entries[index]) {
      return (entry: entries[index], changed: false);
    }
    entries[index] = updated;
    _db['addedWords'] = [for (final e in entries) e.toJson()];
    return (entry: updated, changed: true);
  }

  bool removeAddedWord(String word) {
    final key = addedWordKey(word);
    if (key.isEmpty) return false;
    final entries = [...readAddedWords()];
    final index = entries.indexWhere((e) => e.key == key);
    if (index < 0) return false;
    entries.removeAt(index);
    if (entries.isEmpty) {
      _db.remove('addedWords');
    } else {
      _db['addedWords'] = [for (final e in entries) e.toJson()];
    }
    for (final storageKey in [..._records.raw.keys]) {
      if (addedWordKey(storageKey) != key) continue;
      final rawRecord = _records.raw[storageKey];
      if (!jsTruthy(rawRecord) || rawRecord is! Map<String, dynamic>) continue;
      if (PalabrasWordRecords.isAddedOnlyRecord(rawRecord)) {
        _records.raw.remove(storageKey);
      } else if (jsTruthy(rawRecord['earAgregada'])) {
        rawRecord.remove('earAgregada');
        rawRecord['ear'] = PalabrasWordRecords.newSkill();
      }
    }
    return true;
  }

  ({bool changed, List<AddedWord> migrated}) migrateLegacyExtra(
    Iterable<String> courseWords, {
    bool foldOnLoad = false,
  }) {
    final nowMs = _clock.nowMs();
    final result = _collectLegacyExtra(courseWords, nowMs);
    final toFold = foldOnLoad ? readAddedWords() : result.migrated;
    final folded =
        (foldOnLoad || toFold.isNotEmpty) &&
        _records.foldWordAliases({
          for (final entry in toFold) entry.key,
        }, includeCaseDuplicates: foldOnLoad);
    for (final entry in result.migrated) {
      _scheduleAddedWordRecord(entry.word, nowMs);
    }
    return (changed: folded || result.changed, migrated: result.migrated);
  }

  ({bool changed, List<AddedWord> migrated}) _collectLegacyExtra(
    Iterable<String> courseWords,
    int nowMs,
  ) {
    final rawExtra = _db['extra'];
    if (rawExtra is! List || rawExtra.isEmpty) {
      return (changed: false, migrated: const <AddedWord>[]);
    }
    final courseByKey = <String, String>{};
    for (final raw in courseWords) {
      final canonical = _normalizeCanonicalWord(raw);
      if (canonical.isEmpty) continue;
      courseByKey.putIfAbsent(addedWordKey(canonical), () => canonical);
    }
    if (courseByKey.isEmpty) {
      return (changed: false, migrated: const <AddedWord>[]);
    }

    final entries = [...readAddedWords()];
    final existingKeys = {for (final e in entries) e.key};
    final remainingExtra = <Object?>[];
    final migrated = <AddedWord>[];
    var changed = false;
    final addedAt = nowMs < 0 ? 0 : nowMs;

    for (final item in rawExtra) {
      if (item is! String) {
        remainingExtra.add(item);
        continue;
      }
      final key = addedWordKey(item);
      if (key.isNotEmpty && courseByKey.containsKey(key)) {
        changed = true;
        if (!existingKeys.contains(key)) {
          final canonical = courseByKey[key]!;
          final added = AddedWord(
            word: canonical,
            source: AddedWordSource.migrated,
            addedAt: addedAt,
          );
          entries.add(added);
          existingKeys.add(key);
          migrated.add(added);
        }
      } else {
        remainingExtra.add(item);
      }
    }

    if (!changed) {
      return (changed: false, migrated: const <AddedWord>[]);
    }

    if (remainingExtra.isEmpty) {
      _db.remove('extra');
    } else {
      _db['extra'] = remainingExtra;
    }
    if (entries.isNotEmpty) {
      _db['addedWords'] = [for (final e in entries) e.toJson()];
    }
    return (changed: true, migrated: migrated);
  }
}
