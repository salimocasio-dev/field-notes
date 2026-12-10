import 'package:collection/collection.dart';
import 'package:coqui_contracts/src/town/town_engine.dart';

const _listEq = ListEquality<Object?>();
const _mapEq = MapEquality<String, String>();

/// The largest whole number that is exact on both the VM and the web (2^53 - 1).
const _maxSchemaVersion = 9007199254740991;

/// How a house turn is asked.
enum HouseTurnShape {
  /// One open answer: the learner says the one expected thing.
  plain,

  /// A choice between options: the learner picks one of them.
  elige;

  /// Reads a shape from its JSON name; throws [FormatException] for anything
  /// that is not exactly one of the two names.
  static HouseTurnShape fromJson(Object? raw) {
    if (raw is String) {
      for (final shape in values) {
        if (shape.name == raw) return shape;
      }
    }
    throw FormatException('Unknown house turn shape: $raw');
  }

  /// The JSON name of this shape.
  String toJson() => name;
}

Map<String, Object?> _asMap(Object? json, String what) {
  if (json is! Map) {
    throw FormatException('$what must be a JSON object');
  }
  for (final key in json.keys) {
    if (key is! String) {
      throw FormatException('$what must have string keys');
    }
  }
  return json.cast<String, Object?>();
}

String _requiredString(Map<String, Object?> map, String field, String where) {
  final v = map[field];
  if (v is! String || v.isEmpty) {
    throw FormatException('$where: "$field" must be a non-empty string');
  }
  return v;
}

List<String> _stringList(Map<String, Object?> map, String field, String where) {
  if (!map.containsKey(field)) return const [];
  final v = map[field];
  if (v == null) {
    throw FormatException('$where: "$field" must not be null');
  }
  if (v is! List) {
    throw FormatException('$where: "$field" must be a list');
  }
  final out = <String>[];
  for (final e in v) {
    if (e is! String) {
      throw FormatException('$where: "$field" must hold only strings');
    }
    out.add(e);
  }
  return out;
}

List<Object?> _objectList(
  Map<String, Object?> map,
  String field,
  String where,
) {
  if (!map.containsKey(field)) return const [];
  final v = map[field];
  if (v == null) {
    throw FormatException('$where: "$field" must not be null');
  }
  if (v is! List) {
    throw FormatException('$where: "$field" must be a list');
  }
  return v;
}

/// The V4.1 house turns of a pack: the slots where the learner is asked to
/// answer. The data comes from the pack; the contract holds no text.
class HouseTurns {
  /// Documentation only: the schema version this code was written for. It is
  /// not enforced when reading.
  static const int currentSchemaVersion = 1;

  /// Creates the turns; [slots] is copied into an unmodifiable list.
  HouseTurns({required this.schemaVersion, required List<HouseTurnSlot> slots})
    : slots = List.unmodifiable(slots);

  /// Reads the turns from JSON; throws [FormatException] when malformed.
  factory HouseTurns.fromJson(Object? json) {
    final map = _asMap(json, 'House turns');
    final version = map['schemaVersion'];
    if (version is! num ||
        !version.isFinite ||
        version != version.truncate() ||
        version < 1 ||
        version > _maxSchemaVersion) {
      throw const FormatException(
        'House turns: "schemaVersion" must be a whole number from 1 to '
        '9007199254740991',
      );
    }
    final rawSlots = map['slots'];
    if (rawSlots is! List) {
      throw const FormatException('House turns: "slots" must be a list');
    }
    final slots = [for (final s in rawSlots) HouseTurnSlot.fromJson(s)];
    final ids = <String>{};
    final steps = <String>{};
    for (final s in slots) {
      if (!ids.add(s.id)) {
        throw FormatException('House turns: duplicate slot id "${s.id}"');
      }
      if (!steps.add(s.stepName)) {
        throw FormatException(
          'House turns: duplicate stepName "${s.stepName}" (slot "${s.id}")',
        );
      }
    }
    return HouseTurns(schemaVersion: version.toInt(), slots: slots);
  }

  /// The version of the file this was read from.
  final int schemaVersion;

  /// Every turn slot, in file order.
  final List<HouseTurnSlot> slots;

  /// The slot with this id, or null when there is none.
  HouseTurnSlot? slotById(String id) =>
      slots.firstWhereOrNull((s) => s.id == id);

  /// The slot for this step name, or null when there is none.
  HouseTurnSlot? slotForStep(String stepName) =>
      slots.firstWhereOrNull((s) => s.stepName == stepName);

  @override
  bool operator ==(Object other) =>
      other is HouseTurns &&
      other.schemaVersion == schemaVersion &&
      _listEq.equals(other.slots, slots);

  @override
  int get hashCode => Object.hash(schemaVersion, _listEq.hash(slots));

  @override
  String toString() =>
      'HouseTurns(schemaVersion: $schemaVersion, slots: $slots)';
}

/// One place in the house loop where the learner is asked to answer.
class HouseTurnSlot {
  /// Creates a slot; every collection is copied into an unmodifiable one.
  HouseTurnSlot({
    required this.id,
    required this.stepName,
    required this.shape,
    Map<String, String> modelLineKeys = const {},
    List<HouseTurnOption> options = const [],
    List<HouseTurnRedirect> redirects = const [],
    List<String> passPhrases = const [],
  }) : modelLineKeys = Map.unmodifiable(modelLineKeys),
       options = List.unmodifiable(options),
       redirects = List.unmodifiable(redirects),
       passPhrases = List.unmodifiable(passPhrases);

  /// Reads a slot from JSON; throws [FormatException] when malformed.
  factory HouseTurnSlot.fromJson(Object? json) {
    final map = _asMap(json, 'House turn slot');
    final id = _requiredString(map, 'id', 'House turn slot');
    final where = 'House turn slot "$id"';
    final stepName = _requiredString(map, 'stepName', where);
    final shape = HouseTurnShape.fromJson(map['shape']);
    final keys = <String, String>{};
    if (map.containsKey('modelLineKeys')) {
      final rawKeys = map['modelLineKeys'];
      if (rawKeys is! Map) {
        throw FormatException('$where: "modelLineKeys" must be an object');
      }
      for (final e in rawKeys.entries) {
        final k = e.key;
        final v = e.value;
        if (k is! String || v is! String) {
          throw FormatException(
            '$where: "modelLineKeys" must hold only strings',
          );
        }
        keys[k] = v;
      }
    }
    final options = [
      for (final o in _objectList(map, 'options', where))
        HouseTurnOption.fromJson(o),
    ];
    final optionIds = <String>{};
    for (final o in options) {
      if (!optionIds.add(o.id)) {
        throw FormatException('$where: duplicate option id "${o.id}"');
      }
    }
    final redirects = [
      for (final r in _objectList(map, 'redirects', where))
        HouseTurnRedirect.fromJson(r),
    ];
    return HouseTurnSlot(
      id: id,
      stepName: stepName,
      shape: shape,
      modelLineKeys: keys,
      options: options,
      redirects: redirects,
      passPhrases: _stringList(map, 'passPhrases', where),
    );
  }

  /// The id of this slot, unique in the file.
  final String id;

  /// The name of the loop step this slot belongs to, unique in the file.
  final String stepName;

  /// How the turn is asked.
  final HouseTurnShape shape;

  /// The key of the model line the speaker plays for each option, by option id.
  final Map<String, String> modelLineKeys;

  /// The answers this slot accepts, at most one per option id.
  final List<HouseTurnOption> options;

  /// Off-track answers and the line to replay for each.
  final List<HouseTurnRedirect> redirects;

  /// Phrases that let the learner move on without choosing.
  final List<String> passPhrases;

  @override
  bool operator ==(Object other) =>
      other is HouseTurnSlot &&
      other.id == id &&
      other.stepName == stepName &&
      other.shape == shape &&
      _mapEq.equals(other.modelLineKeys, modelLineKeys) &&
      _listEq.equals(other.options, options) &&
      _listEq.equals(other.redirects, redirects) &&
      _listEq.equals(other.passPhrases, passPhrases);

  @override
  int get hashCode => Object.hash(
    id,
    stepName,
    shape,
    _mapEq.hash(modelLineKeys),
    _listEq.hash(options),
    _listEq.hash(redirects),
    _listEq.hash(passPhrases),
  );

  @override
  String toString() =>
      'HouseTurnSlot(id: $id, stepName: $stepName, shape: ${shape.name}, '
      'modelLineKeys: $modelLineKeys, options: $options, '
      'redirects: $redirects, passPhrases: $passPhrases)';
}

/// One accepted answer of a [HouseTurnSlot].
class HouseTurnOption {
  /// Creates an option; both lists are copied into unmodifiable ones.
  HouseTurnOption({
    required this.id,
    required this.coreItemId,
    List<String> bonusItemIds = const [],
    List<String> phrases = const [],
  }) : bonusItemIds = List.unmodifiable(bonusItemIds),
       phrases = List.unmodifiable(phrases);

  /// Reads an option from JSON; throws [FormatException] when malformed.
  factory HouseTurnOption.fromJson(Object? json) {
    final map = _asMap(json, 'House turn option');
    final id = map['id'];
    if (id is! String || !_optionIds.contains(id)) {
      throw FormatException(
        'House turn option: "id" must be one of plain, yes, no (got $id)',
      );
    }
    final where = 'House turn option "$id"';
    return HouseTurnOption(
      id: id,
      coreItemId: _requiredString(map, 'coreItemId', where),
      bonusItemIds: _stringList(map, 'bonusItemIds', where),
      phrases: _stringList(map, 'phrases', where),
    );
  }

  static const _optionIds = {'plain', 'yes', 'no'};

  /// The kind of answer: one of `plain`, `yes` or `no`.
  final String id;

  /// The id of the item this answer earns.
  final String coreItemId;

  /// The ids of further items the answer may also earn.
  final List<String> bonusItemIds;

  /// The phrases that count as this answer.
  final List<String> phrases;

  @override
  bool operator ==(Object other) =>
      other is HouseTurnOption &&
      other.id == id &&
      other.coreItemId == coreItemId &&
      _listEq.equals(other.bonusItemIds, bonusItemIds) &&
      _listEq.equals(other.phrases, phrases);

  @override
  int get hashCode => Object.hash(
    id,
    coreItemId,
    _listEq.hash(bonusItemIds),
    _listEq.hash(phrases),
  );

  @override
  String toString() =>
      'HouseTurnOption(id: $id, coreItemId: $coreItemId, '
      'bonusItemIds: $bonusItemIds, phrases: $phrases)';
}

/// An off-track answer of a [HouseTurnSlot] and the line to replay for it.
class HouseTurnRedirect {
  /// Creates a redirect; [phrases] is copied into an unmodifiable list.
  HouseTurnRedirect({
    List<String> phrases = const [],
    required this.replayLineKey,
  }) : phrases = List.unmodifiable(phrases);

  /// Reads a redirect from JSON; throws [FormatException] when malformed.
  factory HouseTurnRedirect.fromJson(Object? json) {
    final map = _asMap(json, 'House turn redirect');
    return HouseTurnRedirect(
      phrases: _stringList(map, 'phrases', 'House turn redirect'),
      replayLineKey: _requiredString(
        map,
        'replayLineKey',
        'House turn redirect',
      ),
    );
  }

  /// The phrases that trigger this redirect.
  final List<String> phrases;

  /// The key of the line to replay.
  final String replayLineKey;

  @override
  bool operator ==(Object other) =>
      other is HouseTurnRedirect &&
      other.replayLineKey == replayLineKey &&
      _listEq.equals(other.phrases, phrases);

  @override
  int get hashCode => Object.hash(replayLineKey, _listEq.hash(phrases));

  @override
  String toString() =>
      'HouseTurnRedirect(phrases: $phrases, replayLineKey: $replayLineKey)';
}

/// Optional interface for a [TownPack] that carries V4.1 house turns.
///
/// Kept separate from [TownPack] (same pattern as [RecordedClipsTownPack]):
/// adding a member to [TownPack] would break every pack implemented in other
/// packages. Read it through [TownPackHouseTurns.houseTurns].
abstract interface class HouseTurnsTownPack {
  /// The house turns of this pack, or null when it has none.
  HouseTurns? get houseTurns;
}

/// House-turn lookup on [TownPack], delegating to [HouseTurnsTownPack].
extension TownPackHouseTurns on TownPack {
  /// The house turns when this pack implements [HouseTurnsTownPack] and has
  /// some, or null (the pack has no V4.1 turns).
  HouseTurns? get houseTurns {
    final pack = this;
    return pack is HouseTurnsTownPack
        ? (pack as HouseTurnsTownPack).houseTurns
        : null;
  }
}
