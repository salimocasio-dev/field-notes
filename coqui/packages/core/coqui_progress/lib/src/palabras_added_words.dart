part of 'palabras_store.dart';

extension _PalabrasAddedWords on PalabrasStore {
  static String _normalizeCanonicalWord(String raw) =>
      raw.trim().replaceAll(PalabrasStore._whitespaceRuns, ' ');

  // app.html palabras: ex=db().extra||[]
  List<String> get _added {
    final x = _db['extra'];
    return jsTruthy(x) ? [for (final w in x as List<dynamic>) w as String] : [];
  }

  // app.html: extra. The value is trimmed as JavaScript trims; an empty one is dropped (nothing is
  // changed or saved); the rest goes to the end of `extra`, with no check for a word that is
  // already there and no limit on the length or the number.
  void _add(String wordOrGoal) {
    final v = jsTrim(wordOrGoal);
    if (v.isEmpty) return;
    _db['extra'] = jsTruthy(_db['extra']) ? _db['extra'] : <Object?>[];
    (_db['extra'] as List<dynamic>).add(v);
    _save();
  }

  // ---- AddedWordsProgressStore (db.addedWords) ------------------------------------------------

  List<AddedWord> _readAddedWords() {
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

  ({String key, Map<String, dynamic> record})? _findWordRecordByKey(
    String key, {
    String? rawWord,
  }) {
    if (key.isEmpty) return null;
    if (rawWord != null && rawWord.isNotEmpty) {
      final exactRaw = _palabras[rawWord];
      if (jsTruthy(exactRaw) && exactRaw is Map<String, dynamic>) {
        return (key: rawWord, record: exactRaw);
      }
    }
    final exact = _palabras[key];
    if (jsTruthy(exact) && exact is Map<String, dynamic>) {
      return (key: key, record: exact);
    }
    for (final entry in _palabras.entries) {
      if (addedWordKey(entry.key) == key &&
          jsTruthy(entry.value) &&
          entry.value is Map<String, dynamic>) {
        return (key: entry.key, record: entry.value as Map<String, dynamic>);
      }
    }
    return null;
  }

  bool _hasEarProgress(Map<String, dynamic> r) {
    final ear = r['ear'];
    if (ear is! Map<String, dynamic>) return false;
    return jsNumberAt(ear, 'etapa') > 0 ||
        jsTruthy(ear['due']) ||
        jsNumberAt(ear, 'n') > 0 ||
        jsTruthy(ear['presunta']);
  }

  bool _isAddedOnlyRecord(Map<String, dynamic> r) =>
      jsTruthy(r['agregada']) &&
      jsNumberAt(r, 'oida') == 0 &&
      !jsTruthy(r['met']) &&
      !(r['ear'] is Map<String, dynamic> &&
          jsTruthy((r['ear'] as Map<String, dynamic>)['presunta']));

  void _scheduleAddedWordRecord(String word, int nowMs) {
    final existing = _findWordRecordByKey(addedWordKey(word), rawWord: word);
    if (existing == null) {
      final r = _rec(word);
      r['agregada'] = 1;
      final ear = _skillOf(r, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
      return;
    }
    if (!_hasEarProgress(existing.record) &&
        jsNumberAt(existing.record, 'oida') == 0) {
      existing.record['earAgregada'] = 1;
      final ear = _ensureSkill(existing.record, 'ear');
      ear['etapa'] = 1;
      ear['gap'] = 1;
      ear['due'] = nowMs;
    }
  }

  AddedWord? _addedWord(String word) {
    final key = addedWordKey(word);
    if (key.isEmpty) return null;
    for (final entry in _readAddedWords()) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  AddedWord _addAddedWord(AddedWord entry) {
    final current = _readAddedWords();
    for (final existing in current) {
      if (existing.key == entry.key) return existing;
    }
    final next = [...current, entry];
    _db['addedWords'] = [for (final e in next) e.toJson()];
    _scheduleAddedWordRecord(entry.word, _now());
    _save();
    return entry;
  }

  AddedWord? _editAddedWord(
    String word, {
    String? meaning,
    bool clearMeaning = false,
    String? sentence,
    bool clearSentence = false,
  }) {
    final key = addedWordKey(word);
    if (key.isEmpty) return null;
    final entries = [..._readAddedWords()];
    final index = entries.indexWhere((e) => e.key == key);
    if (index < 0) return null;
    final updated = entries[index].copyWith(
      meaning: meaning,
      clearMeaning: clearMeaning,
      sentence: sentence,
      clearSentence: clearSentence,
    );
    if (updated == entries[index]) return entries[index];
    entries[index] = updated;
    _db['addedWords'] = [for (final e in entries) e.toJson()];
    _save();
    return updated;
  }

  bool _removeAddedWord(String word) {
    final key = addedWordKey(word);
    if (key.isEmpty) return false;
    final entries = [..._readAddedWords()];
    final index = entries.indexWhere((e) => e.key == key);
    if (index < 0) return false;
    entries.removeAt(index);
    if (entries.isEmpty) {
      _db.remove('addedWords');
    } else {
      _db['addedWords'] = [for (final e in entries) e.toJson()];
    }
    for (final storageKey in [..._palabras.keys]) {
      if (addedWordKey(storageKey) != key) continue;
      final rawRecord = _palabras[storageKey];
      if (!jsTruthy(rawRecord) || rawRecord is! Map<String, dynamic>) continue;
      if (_isAddedOnlyRecord(rawRecord)) {
        _palabras.remove(storageKey);
      } else if (jsTruthy(rawRecord['earAgregada'])) {
        rawRecord.remove('earAgregada');
        rawRecord['ear'] = _skill();
      }
    }
    _save();
    return true;
  }

  List<AddedWord> _migrateLegacyExtra(Iterable<String> courseWords) {
    final result = _migrateLegacyExtraInPlace(courseWords);
    if (result.changed) {
      _save();
    }
    return List<AddedWord>.unmodifiable(result.migrated);
  }

  ({bool changed, List<AddedWord> migrated}) _migrateLegacyExtraInPlace(
    Iterable<String> courseWords,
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

    final entries = [..._readAddedWords()];
    final existingKeys = {for (final e in entries) e.key};
    final remainingExtra = <Object?>[];
    final migrated = <AddedWord>[];
    var changed = false;
    final nowMs = _now();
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
          _scheduleAddedWordRecord(canonical, nowMs);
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
