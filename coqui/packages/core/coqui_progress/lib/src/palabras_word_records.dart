import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/js.dart';

/// Access to `db.palabras` and the legacy word and skill record shapes.
class PalabrasWordRecords {
  PalabrasWordRecords(this._db, this._clock, {required this._legacyScheduler});

  final Map<String, dynamic> _db;
  final Clock _clock;
  final bool _legacyScheduler;

  Map<String, dynamic> get raw => _db['palabras'] as Map<String, dynamic>;
  // Object.values(db.palabras)
  List<dynamic> get inJsOrder => [for (final k in jsKeys(raw)) raw[k]];

  // r[sk] / r.ear: reading a field of a record that is not there throws, as in JavaScript.
  Map<String, dynamic> skillOf(Object? r, String sk) =>
      (r as Map<String, dynamic>)[sk] as Map<String, dynamic>;

  Map<String, dynamic> ensureSkill(Map<String, dynamic> r, String sk) {
    final existing = r[sk];
    if (existing is Map<String, dynamic>) return existing;
    if (existing is Map) {
      final copy = Map<String, dynamic>.from(existing);
      r[sk] = copy;
      return copy;
    }
    final created = newSkill();
    r[sk] = created;
    return created;
  }

  // ---- palabras.js lines 23 and 24: rec, skill ----------------------------------------------

  // palabras.js: skill
  static Map<String, dynamic> newSkill() => <String, dynamic>{
    'etapa': 0,
    'paso': 1,
    'seguidas': 0,
    'fallos': 0,
    'gap': 0,
    'due': 0,
    'aciertos': <Object?>[],
    'ultima': 0,
    'aparcada': 0,
    'marca': 0,
    'n': 0,
    'bien': 0,
  };

  String _scheduleKey(String word) {
    if (_legacyScheduler) return word;
    final canonical = wordProgressKey(word);
    return canonical.isNotEmpty && raw[canonical] is Map<String, dynamic>
        ? canonical
        : word;
  }

  Object? scheduledWord(String word) => raw[_scheduleKey(word)];

  // palabras.js: rec. It does not save.
  Map<String, dynamic> ensureWord(String word, {int? at}) {
    final w = _scheduleKey(word);
    final p = raw;
    if (!jsTruthy(p[w])) {
      p[w] = <String, dynamic>{
        'w': w,
        'primera': at ?? _clock.nowMs(),
        'oida': 0,
        'ear': newSkill(),
        'mouth': newSkill(),
      };
    }
    return p[w] as Map<String, dynamic>;
  }

  Iterable<WordRecord> get words => [
    for (final r in inJsOrder) WordRecord.fromJson(r as Map<String, dynamic>),
  ];

  WordRecord? word(String w) {
    final r = raw[w];
    return jsTruthy(r) ? WordRecord.fromJson(r as Map<String, dynamic>) : null;
  }

  bool mergeWordKey(String from, String into) {
    if (from == into) return false;
    final records = raw;
    final source = records[from];
    if (source is! Map<String, dynamic>) return false;
    final destination = records[into];
    records[into] = destination is Map<String, dynamic>
        ? _mergeWordRecords(source, destination, into)
        : <String, dynamic>{...source, 'w': into};
    records.remove(from);
    return true;
  }

  /// Folds added spellings and, on load, duplicate keys that differ only by case.
  bool foldWordAliases(
    Set<String> addedKeys, {
    bool includeCaseDuplicates = false,
  }) {
    final records = _db['palabras'];
    if (records is! Map<String, dynamic>) return false;
    final groups = <String, Map<String, Map<String, dynamic>>>{};
    for (final entry in records.entries) {
      final key = wordProgressKey(entry.key);
      final value = entry.value;
      if (key.isEmpty || value is! Map<String, dynamic>) continue;
      final spelling = value['w'];
      if (spelling is! String || spelling.trim().isEmpty) continue;
      if (!addedKeys.contains(key) &&
          (!includeCaseDuplicates || entry.key.toLowerCase() != key)) {
        continue;
      }
      (groups[key] ??= {})[entry.key] = value;
    }

    var changed = false;
    for (final entry in groups.entries) {
      final key = entry.key;
      final aliases = entry.value;
      final canonical = aliases.remove(key);
      // A malformed destination must stay exactly where it was saved.
      if (canonical == null && records.containsKey(key)) continue;
      if (canonical != null) aliases[key] = canonical;
      if (aliases.length == 1 &&
          (canonical?['w'] == key || !addedKeys.contains(key))) {
        continue;
      }
      records[key] = aliases.length == 1
          ? <String, dynamic>{...aliases.values.single, 'w': key}
          : _mergeCaseAliases(aliases.values, canonical, key);
      for (final alias in aliases.keys) {
        if (alias != key) records.remove(alias);
      }
      changed = true;
    }
    return changed;
  }

  static void _mergeWordFields(
    Map<String, dynamic> merged,
    Map<String, dynamic> destination,
    String into,
  ) {
    final sourceFirst = _finiteNumber(merged, 'primera');
    final destinationFirst = _finiteNumber(destination, 'primera');
    final first = sourceFirst == 0 || destinationFirst == 0
        ? sourceFirst + destinationFirst
        : math.min(sourceFirst, destinationFirst);
    final sourceMet = jsTruthy(merged['met']);
    final destinationMet = jsTruthy(destination['met']);
    final met = sourceMet || destinationMet;
    final recheck =
        met &&
        (!sourceMet || jsTruthy(merged['recheck'])) &&
        (!destinationMet || jsTruthy(destination['recheck']));
    final heard =
        _finiteNumber(merged, 'oida') + _finiteNumber(destination, 'oida');
    merged.addAll({
      ...destination,
      'w': into,
      'primera': jsNumberOut(first),
      'oida': jsNumberOut(heard),
    });
    if (met) {
      merged['met'] = true;
    } else {
      merged.remove('met');
    }
    if (recheck) {
      merged['recheck'] = true;
    } else {
      merged.remove('recheck');
    }
  }

  static Map<String, dynamic> _mergeWordRecords(
    Map<String, dynamic> source,
    Map<String, dynamic> destination,
    String into,
  ) {
    final merged = Map<String, dynamic>.of(source);
    _mergeWordFields(merged, destination, into);
    var earOwner = destination;
    for (final skill in Skill.values) {
      final key = skill.name;
      final sourceSkill = _skillMap(source, skill);
      final destinationSkill = _skillMap(destination, skill);
      if (sourceSkill != null && _preferSource(sourceSkill, destinationSkill)) {
        merged[key] = sourceSkill;
        if (skill == Skill.ear) earOwner = source;
      } else if (destinationSkill != null) {
        merged[key] = destinationSkill;
      } else {
        merged.remove(key);
      }
    }
    _mergeAddedWordMarkers(merged, [source, destination], earOwner);
    return merged;
  }

  static Map<String, dynamic> _mergeCaseAliases(
    Iterable<Map<String, dynamic>> records,
    Map<String, dynamic>? canonical,
    String key,
  ) {
    final merged = Map<String, dynamic>.of(records.first);
    for (final record in records.skip(1)) {
      _mergeWordFields(merged, record, key);
    }
    var earOwner = records.first;
    for (final skill in Skill.values) {
      final result = _mergeAliasSkill(records, canonical, skill);
      if (result == null) {
        merged.remove(skill.name);
      } else {
        merged[skill.name] = result.schedule;
        if (skill == Skill.ear) earOwner = result.owner;
      }
    }
    _mergeAddedWordMarkers(merged, records, earOwner);
    return merged;
  }

  static final _scheduleFields = {...newSkill().keys, 'presunta'};

  // Case aliases contribute lifetime counters and chronological successes to
  // the latest earned schedule. The explicit Town ID merge keeps one whole
  // skill using its separate stage-first policy.
  static ({Map<String, dynamic> owner, Map<String, dynamic> schedule})?
  _mergeAliasSkill(
    Iterable<Map<String, dynamic>> records,
    Map<String, dynamic>? canonical,
    Skill skill,
  ) {
    var owner = canonical;
    var selected = canonical == null ? null : _skillMap(canonical, skill);
    final fields = <String, dynamic>{};
    var attempts = 0.0;
    var correct = 0.0;
    List<Object?>? history;
    for (final record in records) {
      final candidate = _skillMap(record, skill);
      if (candidate == null) continue;
      if (selected == null ||
          _preferAliasSchedule(candidate, record, selected, owner!, skill)) {
        owner = record;
        selected = candidate;
      }
      fields.addAll(candidate);
      attempts += _finiteNumber(candidate, 'n');
      correct += _finiteNumber(candidate, 'bien');
      final successes = candidate['aciertos'];
      if (successes is List) (history ??= []).addAll(successes);
    }
    if (selected == null) return null;
    final schedule = <String, dynamic>{
      for (final field in fields.entries)
        if (!_scheduleFields.contains(field.key)) field.key: field.value,
      ...selected,
      if (fields.containsKey('n')) 'n': jsNumberOut(attempts),
      if (fields.containsKey('bien')) 'bien': jsNumberOut(correct),
      'aciertos': ?history,
    };
    if (history != null) {
      mergeSort(
        history,
        compare: (a, b) {
          final left = jsToNumber(a);
          final right = jsToNumber(b);
          return (left.isFinite ? left : double.negativeInfinity).compareTo(
            right.isFinite ? right : double.negativeInfinity,
          );
        },
      );
    }
    return (owner: owner!, schedule: schedule);
  }

  static bool _preferAliasSchedule(
    Map<String, dynamic> candidate,
    Map<String, dynamic> candidateOwner,
    Map<String, dynamic> selected,
    Map<String, dynamic> selectedOwner,
    Skill skill,
  ) {
    if (skill == Skill.ear) {
      if (_isSyntheticEar(candidateOwner) && _hasEarnedEar(selectedOwner)) {
        return false;
      }
      if (_isSyntheticEar(selectedOwner) && _hasEarnedEar(candidateOwner)) {
        return true;
      }
    }
    final candidateReview = _finiteNumber(candidate, 'ultima');
    final selectedReview = _finiteNumber(selected, 'ultima');
    if (candidateReview != selectedReview) {
      return candidateReview > selectedReview;
    }
    return _preferSource(candidate, selected);
  }

  static Map<String, dynamic>? _skillMap(
    Map<String, dynamic> record,
    Skill skill,
  ) {
    final value = record[skill.name];
    return value is Map<String, dynamic> ? value : null;
  }

  static double _finiteNumber(Map<String, dynamic> record, String key) {
    final value = jsNumberAt(record, key);
    return value.isFinite ? value : 0;
  }

  static bool _preferSource(
    Map<String, dynamic> source,
    Map<String, dynamic>? destination,
  ) {
    if (destination == null) return true;
    for (final field in const ['etapa', 'bien', 'ultima']) {
      final from = _finiteNumber(source, field);
      final into = _finiteNumber(destination, field);
      if (from != into) return from > into;
    }
    return false;
  }

  static bool isAddedOnlyRecord(Map<String, dynamic> record) =>
      jsTruthy(record['agregada']) &&
      jsNumberAt(record, 'oida') == 0 &&
      !jsTruthy(record['met']) &&
      !jsTruthy(_skillMap(record, Skill.ear)?['presunta']);

  static bool _hasSkillProgress(Map<String, dynamic>? skill) =>
      skill != null &&
      (_finiteNumber(skill, 'etapa') > 0 ||
          _finiteNumber(skill, 'n') > 0 ||
          _finiteNumber(skill, 'bien') > 0 ||
          _finiteNumber(skill, 'ultima') != 0 ||
          jsTruthy(skill['due']) ||
          jsTruthy(skill['presunta']));

  static bool _isSyntheticEar(Map<String, dynamic> record) {
    final ear = _skillMap(record, Skill.ear);
    return ear != null &&
        _finiteNumber(record, 'oida') == 0 &&
        !jsTruthy(ear['presunta']) &&
        _finiteNumber(ear, 'n') == 0 &&
        _finiteNumber(ear, 'bien') == 0 &&
        _finiteNumber(ear, 'ultima') == 0 &&
        (isAddedOnlyRecord(record) || jsTruthy(record['earAgregada']));
  }

  static bool _hasEarnedEar(Map<String, dynamic> record) =>
      _finiteNumber(record, 'oida') != 0 ||
      (!_isSyntheticEar(record) &&
          _hasSkillProgress(_skillMap(record, Skill.ear)));

  static bool _isAddedOnlyForMerge(Map<String, dynamic> record) =>
      isAddedOnlyRecord(record) &&
      !_hasEarnedEar(record) &&
      !_hasSkillProgress(_skillMap(record, Skill.mouth)) &&
      !_hasSkillProgress(_skillMap(record, Skill.read));

  static void _mergeAddedWordMarkers(
    Map<String, dynamic> merged,
    Iterable<Map<String, dynamic>> records,
    Map<String, dynamic> earOwner,
  ) {
    // Removing an added word may delete the whole record or reset its ear.
    // Keep the whole-record marker only if neither side has independent work.
    final addedOnly = records.every(_isAddedOnlyForMerge);
    if (!addedOnly) merged.remove('agregada');

    merged.remove('earAgregada');
    if (_isSyntheticEar(earOwner) &&
        !records.any(
          (record) => !identical(record, earOwner) && _hasEarnedEar(record),
        )) {
      final marker = earOwner['earAgregada'];
      if (jsTruthy(marker)) {
        merged['earAgregada'] = marker;
      } else if (!addedOnly) {
        // The word must stay, but its add-only ear can still be cleaned up.
        merged['earAgregada'] = 1;
      }
    }
  }
}
