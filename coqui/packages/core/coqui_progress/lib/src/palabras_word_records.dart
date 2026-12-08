import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/js.dart';

/// Access to `db.palabras` and the legacy word and skill record shapes.
class PalabrasWordRecords {
  PalabrasWordRecords(this._db, this._clock);

  final Map<String, dynamic> _db;
  final Clock _clock;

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

  // palabras.js: rec. It does not save.
  Map<String, dynamic> ensureWord(String w) {
    final p = raw;
    if (!jsTruthy(p[w])) {
      p[w] = <String, dynamic>{
        'w': w,
        'primera': _clock.nowMs(),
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

  static Map<String, dynamic> _mergeWordRecords(
    Map<String, dynamic> source,
    Map<String, dynamic> destination,
    String into,
  ) {
    final sourceFirst = _finiteNumber(source, 'primera');
    final destinationFirst = _finiteNumber(destination, 'primera');
    final first = sourceFirst == 0 || destinationFirst == 0
        ? sourceFirst + destinationFirst
        : math.min(sourceFirst, destinationFirst);
    final sourceMet = jsTruthy(source['met']);
    final destinationMet = jsTruthy(destination['met']);
    final met = sourceMet || destinationMet;
    final recheck =
        met &&
        (!sourceMet || jsTruthy(source['recheck'])) &&
        (!destinationMet || jsTruthy(destination['recheck']));
    final merged = <String, dynamic>{
      ...source,
      ...destination,
      'w': into,
      'primera': jsNumberOut(first),
      'oida': jsNumberOut(
        _finiteNumber(source, 'oida') + _finiteNumber(destination, 'oida'),
      ),
    };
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
    _mergeAddedWordMarkers(merged, source, destination, earOwner);
    return merged;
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
    Map<String, dynamic> source,
    Map<String, dynamic> destination,
    Map<String, dynamic> earOwner,
  ) {
    // Removing an added word may delete the whole record or reset its ear.
    // Keep the whole-record marker only if neither side has independent work.
    final addedOnly =
        _isAddedOnlyForMerge(source) && _isAddedOnlyForMerge(destination);
    if (!addedOnly) merged.remove('agregada');

    final other = identical(earOwner, source) ? destination : source;
    merged.remove('earAgregada');
    if (_isSyntheticEar(earOwner) && !_hasEarnedEar(other)) {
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
