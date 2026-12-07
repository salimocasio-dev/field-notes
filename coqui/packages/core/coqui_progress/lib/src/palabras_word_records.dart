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
}
