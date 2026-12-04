import 'package:collection/collection.dart';
import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/language.dart';
import 'package:coqui_contracts/src/speech.dart';

/// A 2D point in Town layout or room coordinates.
typedef TownPoint = ({double x, double y});

const _stringListEq = ListEquality<String>();
const _stringSetEq = SetEquality<String>();
const _stringMapEq = MapEquality<String, String>();
const _pointMapEq = MapEquality<String, TownPoint>();
const _deepEq = DeepCollectionEquality();
const _scheduleEq = MapEquality<TownTimeBlock, String?>();

Map<String, dynamic> _pointToJson(TownPoint p) => {
  'x': jsonNumber(p.x),
  'y': jsonNumber(p.y),
};

TownPoint _pointFromJson(Object? v) {
  final m = jsonMap(v);
  return (x: jsonDouble(m['x']), y: jsonDouble(m['y']));
}

List<TownPoint> _pointListFromJson(Object? v) => [
  for (final p in (v as List?) ?? const []) _pointFromJson(p),
];

T _enumByName<T extends Enum>(List<T> values, Object? raw, {T? orElse}) {
  if (raw == null && orElse != null) return orElse;
  return values.byName(raw as String);
}

Map<String, Object?> _freezeMap(Map<String, Object?> source) =>
    Map.unmodifiable({
      for (final e in source.entries) e.key: _freezeValue(e.value),
    });

Object? _freezeValue(Object? value) => switch (value) {
  Map<String, Object?> m => _freezeMap(m),
  Map m => Map.unmodifiable({
    for (final e in m.entries) e.key: _freezeValue(e.value),
  }),
  List l => List.unmodifiable([for (final v in l) _freezeValue(v)]),
  Set s => Set.unmodifiable({for (final v in s) _freezeValue(v)}),
  _ => value,
};

/// Common European Framework of Reference (CEFR) proficiency levels in Town.
enum CefrLevel { a1, a2, b1, b2 }

/// Pedagogical item kind for Town vocabulary and patterns.
enum ItemKind { word, phrase, pattern, verbForm }

/// Whether an item is expected for active speech production or receptive first.
enum SpeakingTier { active, receptiveFirst }

/// The five personal/household need areas tracked in Town.
enum NeedArea { hungry, tired, messyHome, bills, lonely }

/// Scheduling cadence for a Town plan.
///
/// [laterToday] is the next time block today, or the morning of the next day
/// when it is already night. [tomorrow] is the morning of the next day.
/// [recurring] is the same time block on the next day.
enum TownPlanKind { laterToday, tomorrow, recurring }

/// Time-of-day blocks in the Town simulation clock.
enum TownTimeBlock { morning, midday, afternoon, evening, night }

/// Qualitative severity of a [NeedArea] exposed in [TownSnapshot].
enum NeedSeverity { none, low, medium, high }

/// Qualitative slump state exposed in [TownSnapshot].
enum SlumpTier { none, mild, heavy, passedOut }

/// Interaction prompt modes surfaced by [TownActivePrompt].
enum TownPromptKind {
  dialogue,
  listening,
  speaking,
  quietChoice,
  wrongItemConfirm,
}

/// Outcome classification for a learner speech turn in Town.
enum TownSpeechOutcomeKind { accepted, wrongValidItem, unrecognized, missed }

/// Sex selection for a character in Town.
enum CharacterSex { male, female }

/// A vocabulary item, phrase, pattern, or verb form in a [TownPack].
final class TownItem {
  TownItem({
    required this.id,
    required this.lemma,
    required this.kind,
    required this.level,
    this.speakingTier = SpeakingTier.active,
    this.situationId,
    this.area,
    this.isFalseFriend = false,
    Map<String, String> forms = const {},
    List<String> synonyms = const [],
    Set<String> tags = const {},
    this.isCore = false,
    this.meaning,
  }) : forms = Map.unmodifiable(forms),
       synonyms = List.unmodifiable(synonyms),
       tags = Set.unmodifiable(tags);

  factory TownItem.fromJson(Map<String, dynamic> j) => TownItem(
    id: j['id'] as String,
    lemma: j['lemma'] as String,
    kind: _enumByName(ItemKind.values, j['kind']),
    level: _enumByName(CefrLevel.values, j['level']),
    speakingTier: _enumByName(
      SpeakingTier.values,
      j['speakingTier'],
      orElse: SpeakingTier.active,
    ),
    situationId: j['situationId'] as String?,
    area: j['area'] == null ? null : _enumByName(NeedArea.values, j['area']),
    isFalseFriend: j['isFalseFriend'] == true,
    forms: {
      for (final e in jsonMap(j['forms']).entries) e.key: e.value as String,
    },
    synonyms: jsonStrings(j['synonyms']),
    tags: jsonStrings(j['tags']).toSet(),
    isCore: j['isCore'] == true,
    meaning: j['meaning'] as String?,
  );

  final String id;
  final String lemma;
  final ItemKind kind;
  final CefrLevel level;
  final SpeakingTier speakingTier;
  final String? situationId;
  final NeedArea? area;
  final bool isFalseFriend;
  final Map<String, String> forms;
  final List<String> synonyms;
  final Set<String> tags;
  final bool isCore;

  /// The item's meaning in the learner's own language (English today), shown
  /// when the learner taps the word. One word or a short phrase, never a
  /// translated sentence. Null when the pack has none (the French and Arabic
  /// proof packs); it is then left out of the JSON.
  final String? meaning;

  Map<String, dynamic> toJson() => {
    'id': id,
    'lemma': lemma,
    'kind': kind.name,
    'level': level.name,
    'speakingTier': speakingTier.name,
    if (situationId != null) 'situationId': situationId,
    if (area != null) 'area': area!.name,
    'isFalseFriend': isFalseFriend,
    'forms': Map<String, String>.from(forms),
    'synonyms': [...synonyms],
    'tags': [...tags],
    'isCore': isCore,
    if (meaning != null) 'meaning': meaning,
  };

  @override
  bool operator ==(Object other) =>
      other is TownItem &&
      other.id == id &&
      other.lemma == lemma &&
      other.kind == kind &&
      other.level == level &&
      other.speakingTier == speakingTier &&
      other.situationId == situationId &&
      other.area == area &&
      other.isFalseFriend == isFalseFriend &&
      _stringMapEq.equals(other.forms, forms) &&
      _stringListEq.equals(other.synonyms, synonyms) &&
      _stringSetEq.equals(other.tags, tags) &&
      other.isCore == isCore &&
      other.meaning == meaning;

  @override
  int get hashCode => Object.hash(
    TownItem,
    id,
    lemma,
    kind,
    level,
    speakingTier,
    situationId,
    area,
    isFalseFriend,
    _stringMapEq.hash(forms),
    _stringListEq.hash(synonyms),
    _stringSetEq.hash(tags),
    isCore,
    meaning,
  );

  @override
  String toString() => 'TownItem($id, $lemma, ${level.name})';
}

/// A template-based NPC dialogue rule with cooldown and optional due-word slot.
final class TownDialogueRule {
  TownDialogueRule({
    required this.id,
    Map<String, Object?> criteria = const {},
    required this.template,
    this.clipId,
    this.cooldownTicks = 0,
    this.dueWordSlot,
  }) : criteria = _freezeMap(criteria);

  factory TownDialogueRule.fromJson(Map<String, dynamic> j) => TownDialogueRule(
    id: j['id'] as String,
    criteria: jsonMap(j['criteria']),
    template: j['template'] as String,
    clipId: j['clipId'] as String?,
    cooldownTicks: jsonInt(j['cooldownTicks']),
    dueWordSlot: j['dueWordSlot'] as String?,
  );

  final String id;
  final Map<String, Object?> criteria;
  final String template;
  final String? clipId;
  final int cooldownTicks;
  final String? dueWordSlot;

  Map<String, dynamic> toJson() => {
    'id': id,
    'criteria': Map<String, Object?>.from(criteria),
    'template': template,
    if (clipId != null) 'clipId': clipId,
    'cooldownTicks': cooldownTicks,
    if (dueWordSlot != null) 'dueWordSlot': dueWordSlot,
  };

  @override
  bool operator ==(Object other) =>
      other is TownDialogueRule &&
      other.id == id &&
      _deepEq.equals(other.criteria, criteria) &&
      other.template == template &&
      other.clipId == clipId &&
      other.cooldownTicks == cooldownTicks &&
      other.dueWordSlot == dueWordSlot;

  @override
  int get hashCode => Object.hash(
    TownDialogueRule,
    id,
    _deepEq.hash(criteria),
    template,
    clipId,
    cooldownTicks,
    dueWordSlot,
  );

  @override
  String toString() => 'TownDialogueRule($id)';
}

/// Visual customization spec for the player character and NPCs.
final class CharacterAppearance {
  CharacterAppearance({
    this.sex = CharacterSex.male,
    required this.bodyId,
    required this.skinToneId,
    required this.hairId,
    required this.hairColorId,
    this.primaryColorId = defaultPrimaryColorId,
    required this.accentColorId,
    List<String> gearIds = const [],
  }) : gearIds = List.unmodifiable(gearIds);

  factory CharacterAppearance.fromJson(Map<String, dynamic> j) =>
      CharacterAppearance(
        sex: _enumByName(
          CharacterSex.values,
          j['sex'],
          orElse: CharacterSex.male,
        ),
        bodyId: j['bodyId'] as String,
        skinToneId: j['skinToneId'] as String,
        hairId: j['hairId'] as String,
        hairColorId: j['hairColorId'] as String,
        primaryColorId: j['primaryColorId'] as String? ?? defaultPrimaryColorId,
        accentColorId: j['accentColorId'] as String,
        gearIds: jsonStrings(j['gearIds']),
      );

  static const String defaultPrimaryColorId = 'shirt_teal';

  final CharacterSex sex;
  final String bodyId;
  final String skinToneId;
  final String hairId;
  final String hairColorId;
  final String primaryColorId;
  final String accentColorId;
  final List<String> gearIds;

  CharacterAppearance copyWith({
    CharacterSex? sex,
    String? bodyId,
    String? skinToneId,
    String? hairId,
    String? hairColorId,
    String? primaryColorId,
    String? accentColorId,
    List<String>? gearIds,
  }) => CharacterAppearance(
    sex: sex ?? this.sex,
    bodyId: bodyId ?? this.bodyId,
    skinToneId: skinToneId ?? this.skinToneId,
    hairId: hairId ?? this.hairId,
    hairColorId: hairColorId ?? this.hairColorId,
    primaryColorId: primaryColorId ?? this.primaryColorId,
    accentColorId: accentColorId ?? this.accentColorId,
    gearIds: gearIds ?? this.gearIds,
  );

  Map<String, dynamic> toJson() => {
    'sex': sex.name,
    'bodyId': bodyId,
    'skinToneId': skinToneId,
    'hairId': hairId,
    'hairColorId': hairColorId,
    'primaryColorId': primaryColorId,
    'accentColorId': accentColorId,
    'gearIds': [...gearIds],
  };

  @override
  bool operator ==(Object other) =>
      other is CharacterAppearance &&
      other.sex == sex &&
      other.bodyId == bodyId &&
      other.skinToneId == skinToneId &&
      other.hairId == hairId &&
      other.hairColorId == hairColorId &&
      other.primaryColorId == primaryColorId &&
      other.accentColorId == accentColorId &&
      _stringListEq.equals(other.gearIds, gearIds);

  @override
  int get hashCode => Object.hash(
    CharacterAppearance,
    sex,
    bodyId,
    skinToneId,
    hairId,
    hairColorId,
    primaryColorId,
    accentColorId,
    _stringListEq.hash(gearIds),
  );

  @override
  String toString() =>
      'CharacterAppearance(${sex.name}, $bodyId, $skinToneId, $hairId, primary: $primaryColorId, accent: $accentColorId, gear: ${gearIds.length})';
}

/// The learner's life stage in Town, in progression order.
///
/// The ids are the values stored in `TownSave.worldFlags['lifeStage']`.
enum TownLifeStage {
  a1Kid('a1_kid'),
  a2Adult('a2_adult');

  const TownLifeStage(this.id);

  /// The id written to JSON and to the world flag.
  final String id;

  /// Reads an id; throws [ArgumentError] on anything unknown.
  static TownLifeStage fromJson(Object? raw) {
    for (final stage in values) {
      if (stage.id == raw) return stage;
    }
    throw ArgumentError.value(raw, 'raw', 'Unknown TownLifeStage');
  }

  /// The id written to JSON.
  String toJson() => id;
}

/// A condition on one world flag, as a value.
final class TownFlagCondition {
  TownFlagCondition({required this.key, Object? equals})
    : equals = _freezeValue(equals);

  factory TownFlagCondition.fromJson(Map<String, dynamic> j) =>
      TownFlagCondition(key: j['key'] as String, equals: j['equals']);

  /// The world flag to read.
  final String key;

  /// The value the flag must equal. Null means the flag must be exactly true.
  final Object? equals;

  /// Whether [worldFlags] satisfy this condition.
  bool isMetBy(Map<String, Object?> worldFlags) => equals == null
      ? worldFlags[key] == true
      : _deepEq.equals(worldFlags[key], equals);

  Map<String, dynamic> toJson() => {
    'key': key,
    if (equals != null) 'equals': equals,
  };

  @override
  bool operator ==(Object other) =>
      other is TownFlagCondition &&
      other.key == key &&
      _deepEq.equals(other.equals, equals);

  @override
  int get hashCode => Object.hash(TownFlagCondition, key, _deepEq.hash(equals));

  @override
  String toString() => 'TownFlagCondition($key, equals: $equals)';
}

/// A non-player character defined in a [TownPack].
final class TownNpc {
  TownNpc({
    required this.id,
    required this.name,
    required this.role,
    this.level = CefrLevel.a1,
    this.homeBuildingId,
    required this.appearance,
    this.voiceId,
    Set<String> tags = const {},
    this.homeRoomId,
    Map<TownTimeBlock, String?> roomSchedule = const {},
    this.minLifeStage,
    this.spriteId,
    this.requiresFlag,
  }) : tags = Set.unmodifiable(tags),
       roomSchedule = _checkedSchedule(roomSchedule);

  factory TownNpc.fromJson(Map<String, dynamic> j) => TownNpc(
    id: j['id'] as String,
    name: j['name'] as String,
    role: j['role'] as String,
    level: _enumByName(CefrLevel.values, j['level'], orElse: CefrLevel.a1),
    homeBuildingId: j['homeBuildingId'] as String?,
    appearance: CharacterAppearance.fromJson(jsonMap(j['appearance'])),
    voiceId: j['voiceId'] as String?,
    tags: jsonStrings(j['tags']).toSet(),
    homeRoomId: j['homeRoomId'] as String?,
    roomSchedule: {
      for (final e in jsonMap(j['roomSchedule']).entries)
        _enumByName(TownTimeBlock.values, e.key): e.value as String?,
    },
    minLifeStage: j['minLifeStage'] == null
        ? null
        : TownLifeStage.fromJson(j['minLifeStage']),
    spriteId: j['spriteId'] as String?,
    requiresFlag: j['requiresFlag'] == null
        ? null
        : TownFlagCondition.fromJson(jsonMap(j['requiresFlag'])),
  );

  static Map<TownTimeBlock, String?> _checkedSchedule(
    Map<TownTimeBlock, String?> schedule,
  ) {
    for (final e in schedule.entries) {
      final room = e.value;
      if (room != null && room.trim().isEmpty) {
        throw ArgumentError.value(
          room,
          'roomSchedule',
          'Blank room id for ${e.key.name}; use null for off-stage',
        );
      }
    }
    return Map.unmodifiable(schedule);
  }

  final String id;
  final String name;
  final String role;
  final CefrLevel level;
  final String? homeBuildingId;
  final CharacterAppearance appearance;
  final String? voiceId;
  final Set<String> tags;

  /// The room this NPC is in by default, inside [homeBuildingId].
  final String? homeRoomId;

  /// The room per time block. A non-empty schedule is complete: a null or
  /// omitted block means the NPC is off-stage then.
  final Map<TownTimeBlock, String?> roomSchedule;

  /// The first life stage this NPC appears in. Null means any stage.
  final TownLifeStage? minLifeStage;

  /// A non-human world sprite id, for animals and mascots.
  final String? spriteId;

  /// A world flag that must be met for this NPC to appear.
  final TownFlagCondition? requiresFlag;

  /// Whether this NPC is placed by room. False only for packs that do not
  /// place NPCs by room, where the caller may fall back to [homeBuildingId].
  /// When true, a null [roomForBlock] means off-stage and the caller must not
  /// fall back.
  bool get hasRoomPlacement => homeRoomId != null || roomSchedule.isNotEmpty;

  /// The room for [block], or null when off-stage. A non-empty schedule is
  /// complete: an omitted or null block is off-stage and never falls back to
  /// [homeRoomId].
  String? roomForBlock(TownTimeBlock block) =>
      roomSchedule.isEmpty ? homeRoomId : roomSchedule[block];

  /// Whether this NPC may appear for the learner. It says who may appear, not
  /// where (see [roomForBlock]). Without [worldFlags], an NPC with
  /// [requiresFlag] stays hidden.
  bool isVisibleFor({
    required CefrLevel learnerLevel,
    required TownLifeStage lifeStage,
    Map<String, Object?> worldFlags = const {},
  }) {
    if (learnerLevel.index < level.index) return false;
    final minStage = minLifeStage;
    if (minStage != null && lifeStage.index < minStage.index) return false;
    final flag = requiresFlag;
    if (flag != null && !flag.isMetBy(worldFlags)) return false;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'role': role,
    'level': level.name,
    if (homeBuildingId != null) 'homeBuildingId': homeBuildingId,
    'appearance': appearance.toJson(),
    if (voiceId != null) 'voiceId': voiceId,
    'tags': [...tags],
    if (homeRoomId != null) 'homeRoomId': homeRoomId,
    if (roomSchedule.isNotEmpty)
      'roomSchedule': {
        for (final e in roomSchedule.entries) e.key.name: e.value,
      },
    if (minLifeStage != null) 'minLifeStage': minLifeStage!.toJson(),
    if (spriteId != null) 'spriteId': spriteId,
    if (requiresFlag != null) 'requiresFlag': requiresFlag!.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is TownNpc &&
      other.id == id &&
      other.name == name &&
      other.role == role &&
      other.level == level &&
      other.homeBuildingId == homeBuildingId &&
      other.appearance == appearance &&
      other.voiceId == voiceId &&
      _stringSetEq.equals(other.tags, tags) &&
      other.homeRoomId == homeRoomId &&
      _scheduleEq.equals(other.roomSchedule, roomSchedule) &&
      other.minLifeStage == minLifeStage &&
      other.spriteId == spriteId &&
      other.requiresFlag == requiresFlag;

  @override
  int get hashCode => Object.hash(
    TownNpc,
    id,
    name,
    role,
    level,
    homeBuildingId,
    appearance,
    voiceId,
    _stringSetEq.hash(tags),
    homeRoomId,
    _scheduleEq.hash(roomSchedule),
    minLifeStage,
    spriteId,
    requiresFlag,
  );

  @override
  String toString() => 'TownNpc($id, $name)';
}

/// A street-graph node in [TownLayout].
final class TownNode {
  const TownNode({required this.id, required this.x, required this.y});

  factory TownNode.fromJson(Map<String, dynamic> j) => TownNode(
    id: j['id'] as String,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
  );

  final String id;
  final double x;
  final double y;

  Map<String, dynamic> toJson() => {
    'id': id,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
  };

  @override
  bool operator ==(Object other) =>
      other is TownNode && other.id == id && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(TownNode, id, x, y);

  @override
  String toString() => 'TownNode($id, $x, $y)';
}

/// A street edge connecting two [TownNode]s in [TownLayout].
final class TownStreet {
  TownStreet({
    required this.id,
    required this.fromNodeId,
    required this.toNodeId,
    List<TownPoint> waypoints = const [],
  }) : waypoints = List.unmodifiable(waypoints);

  factory TownStreet.fromJson(Map<String, dynamic> j) => TownStreet(
    id: j['id'] as String,
    fromNodeId: j['fromNodeId'] as String,
    toNodeId: j['toNodeId'] as String,
    waypoints: _pointListFromJson(j['waypoints']),
  );

  final String id;
  final String fromNodeId;
  final String toNodeId;
  final List<TownPoint> waypoints;

  Map<String, dynamic> toJson() => {
    'id': id,
    'fromNodeId': fromNodeId,
    'toNodeId': toNodeId,
    'waypoints': [for (final p in waypoints) _pointToJson(p)],
  };

  @override
  bool operator ==(Object other) =>
      other is TownStreet &&
      other.id == id &&
      other.fromNodeId == fromNodeId &&
      other.toNodeId == toNodeId &&
      _deepEq.equals(other.waypoints, waypoints);

  @override
  int get hashCode => Object.hash(
    TownStreet,
    id,
    fromNodeId,
    toNodeId,
    _deepEq.hash(waypoints),
  );

  @override
  String toString() => 'TownStreet($id: $fromNodeId -> $toNodeId)';
}

/// A building entry on the Town street graph.
final class TownBuilding {
  TownBuilding({
    required this.id,
    required this.nodeId,
    this.lockedUntilLevel = CefrLevel.a1,
    List<String> unlockWords = const [],
    required this.entryRoomId,
    this.primaryArea,
  }) : unlockWords = List.unmodifiable(unlockWords);

  factory TownBuilding.fromJson(Map<String, dynamic> j) => TownBuilding(
    id: j['id'] as String,
    nodeId: j['nodeId'] as String,
    lockedUntilLevel: _enumByName(
      CefrLevel.values,
      j['lockedUntilLevel'],
      orElse: CefrLevel.a1,
    ),
    unlockWords: jsonStrings(j['unlockWords']),
    entryRoomId: j['entryRoomId'] as String,
    primaryArea: j['primaryArea'] == null
        ? null
        : _enumByName(NeedArea.values, j['primaryArea']),
  );

  final String id;
  final String nodeId;
  final CefrLevel lockedUntilLevel;
  final List<String> unlockWords;
  final String entryRoomId;
  final NeedArea? primaryArea;

  Map<String, dynamic> toJson() => {
    'id': id,
    'nodeId': nodeId,
    'lockedUntilLevel': lockedUntilLevel.name,
    'unlockWords': [...unlockWords],
    'entryRoomId': entryRoomId,
    if (primaryArea != null) 'primaryArea': primaryArea!.name,
  };

  @override
  bool operator ==(Object other) =>
      other is TownBuilding &&
      other.id == id &&
      other.nodeId == nodeId &&
      other.lockedUntilLevel == lockedUntilLevel &&
      _stringListEq.equals(other.unlockWords, unlockWords) &&
      other.entryRoomId == entryRoomId &&
      other.primaryArea == primaryArea;

  @override
  int get hashCode => Object.hash(
    TownBuilding,
    id,
    nodeId,
    lockedUntilLevel,
    _stringListEq.hash(unlockWords),
    entryRoomId,
    primaryArea,
  );

  @override
  String toString() => 'TownBuilding($id, node: $nodeId, room: $entryRoomId)';
}

/// Coherent small-town street graph with nodes, streets, and buildings.
final class TownLayout {
  TownLayout({
    List<TownNode> nodes = const [],
    List<TownStreet> streets = const [],
    List<TownBuilding> buildings = const [],
  }) : nodes = List.unmodifiable(nodes),
       streets = List.unmodifiable(streets),
       buildings = List.unmodifiable(buildings);

  factory TownLayout.fromJson(Map<String, dynamic> j) => TownLayout(
    nodes: [
      for (final n in (j['nodes'] as List?) ?? const [])
        TownNode.fromJson(jsonMap(n)),
    ],
    streets: [
      for (final s in (j['streets'] as List?) ?? const [])
        TownStreet.fromJson(jsonMap(s)),
    ],
    buildings: [
      for (final b in (j['buildings'] as List?) ?? const [])
        TownBuilding.fromJson(jsonMap(b)),
    ],
  );

  final List<TownNode> nodes;
  final List<TownStreet> streets;
  final List<TownBuilding> buildings;

  /// Looks up a node by [id], or returns `null` if absent.
  TownNode? nodeById(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// Looks up a building by [id], or returns `null` if absent.
  TownBuilding? buildingById(String id) {
    for (final b in buildings) {
      if (b.id == id) return b;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'nodes': [for (final n in nodes) n.toJson()],
    'streets': [for (final s in streets) s.toJson()],
    'buildings': [for (final b in buildings) b.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TownLayout &&
      _deepEq.equals(other.nodes, nodes) &&
      _deepEq.equals(other.streets, streets) &&
      _deepEq.equals(other.buildings, buildings);

  @override
  int get hashCode => Object.hash(
    TownLayout,
    _deepEq.hash(nodes),
    _deepEq.hash(streets),
    _deepEq.hash(buildings),
  );

  @override
  String toString() =>
      'TownLayout(nodes: ${nodes.length}, streets: ${streets.length}, buildings: ${buildings.length})';
}

/// An interactive touch hitbox inside a [TownRoomLayout].
final class TownTouchArea {
  const TownTouchArea({
    required this.id,
    this.itemId,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  factory TownTouchArea.fromJson(Map<String, dynamic> j) => TownTouchArea(
    id: j['id'] as String,
    itemId: j['itemId'] as String?,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
    w: jsonDouble(j['w']),
    h: jsonDouble(j['h']),
  );

  final String id;
  final String? itemId;
  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, dynamic> toJson() => {
    'id': id,
    if (itemId != null) 'itemId': itemId,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
    'w': jsonNumber(w),
    'h': jsonNumber(h),
  };

  @override
  bool operator ==(Object other) =>
      other is TownTouchArea &&
      other.id == id &&
      other.itemId == itemId &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(TownTouchArea, id, itemId, x, y, w, h);

  @override
  String toString() => 'TownTouchArea($id, item: $itemId)';
}

/// Where a [TownRoomDoorway] leads.
enum TownDoorwayTargetKind { room, townMap }

/// The direction a [TownRoomDoorway] points the learner.
enum TownDoorwayDirection { north, south, east, west, exit }

/// A doorway hitbox inside a [TownRoomLayout], in picture space.
///
/// [labelKey] is a key in the pack's signs.
final class TownRoomDoorway {
  TownRoomDoorway({
    required this.id,
    required this.targetKind,
    this.targetRoomId,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.direction,
    this.labelKey,
  }) {
    switch (targetKind) {
      case TownDoorwayTargetKind.room:
        if (targetRoomId == null || targetRoomId!.trim().isEmpty) {
          throw ArgumentError.value(
            targetRoomId,
            'targetRoomId',
            'A room doorway needs a non-blank targetRoomId',
          );
        }
      case TownDoorwayTargetKind.townMap:
        if (targetRoomId != null) {
          throw ArgumentError.value(
            targetRoomId,
            'targetRoomId',
            'A townMap doorway must not have a targetRoomId',
          );
        }
    }
  }

  factory TownRoomDoorway.fromJson(Map<String, dynamic> j) => TownRoomDoorway(
    id: j['id'] as String,
    targetKind: _enumByName(TownDoorwayTargetKind.values, j['targetKind']),
    targetRoomId: j['targetRoomId'] as String?,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
    w: jsonDouble(j['w']),
    h: jsonDouble(j['h']),
    direction: _enumByName(TownDoorwayDirection.values, j['direction']),
    labelKey: j['labelKey'] as String?,
  );

  final String id;
  final TownDoorwayTargetKind targetKind;
  final String? targetRoomId;
  final double x;
  final double y;
  final double w;
  final double h;
  final TownDoorwayDirection direction;
  final String? labelKey;

  Map<String, dynamic> toJson() => {
    'id': id,
    'targetKind': targetKind.name,
    if (targetRoomId != null) 'targetRoomId': targetRoomId,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
    'w': jsonNumber(w),
    'h': jsonNumber(h),
    'direction': direction.name,
    if (labelKey != null) 'labelKey': labelKey,
  };

  @override
  bool operator ==(Object other) =>
      other is TownRoomDoorway &&
      other.id == id &&
      other.targetKind == targetKind &&
      other.targetRoomId == targetRoomId &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.direction == direction &&
      other.labelKey == labelKey;

  @override
  int get hashCode => Object.hash(
    TownRoomDoorway,
    id,
    targetKind,
    targetRoomId,
    x,
    y,
    w,
    h,
    direction,
    labelKey,
  );

  @override
  String toString() =>
      'TownRoomDoorway($id, ${targetKind.name}: $targetRoomId, ${direction.name})';
}

/// An in-world readable sign anchor inside a [TownRoomLayout].
final class TownSignAnchor {
  const TownSignAnchor({
    required this.id,
    required this.textKey,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  factory TownSignAnchor.fromJson(Map<String, dynamic> j) => TownSignAnchor(
    id: j['id'] as String,
    textKey: j['textKey'] as String,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
    w: jsonDouble(j['w']),
    h: jsonDouble(j['h']),
  );

  final String id;
  final String textKey;
  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, dynamic> toJson() => {
    'id': id,
    'textKey': textKey,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
    'w': jsonNumber(w),
    'h': jsonNumber(h),
  };

  @override
  bool operator ==(Object other) =>
      other is TownSignAnchor &&
      other.id == id &&
      other.textKey == textKey &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(TownSignAnchor, id, textKey, x, y, w, h);

  @override
  String toString() => 'TownSignAnchor($id, key: $textKey)';
}

/// A state-driven visual overlay placement inside a [TownRoomLayout].
final class TownOverlaySpec {
  const TownOverlaySpec({
    required this.id,
    required this.kind,
    required this.stateFlag,
    required this.x,
    required this.y,
  });

  factory TownOverlaySpec.fromJson(Map<String, dynamic> j) => TownOverlaySpec(
    id: j['id'] as String,
    kind: j['kind'] as String,
    stateFlag: j['stateFlag'] as String,
    x: jsonDouble(j['x']),
    y: jsonDouble(j['y']),
  );

  final String id;
  final String kind;
  final String stateFlag;
  final double x;
  final double y;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'stateFlag': stateFlag,
    'x': jsonNumber(x),
    'y': jsonNumber(y),
  };

  @override
  bool operator ==(Object other) =>
      other is TownOverlaySpec &&
      other.id == id &&
      other.kind == kind &&
      other.stateFlag == stateFlag &&
      other.x == x &&
      other.y == y;

  @override
  int get hashCode => Object.hash(TownOverlaySpec, id, kind, stateFlag, x, y);

  @override
  String toString() => 'TownOverlaySpec($id, $kind, flag: $stateFlag)';
}

/// Data-driven room layout (interior or exterior) for a Town building.
final class TownRoomLayout {
  TownRoomLayout({
    required this.id,
    required this.buildingId,
    required this.level,
    required this.sizeW,
    required this.sizeH,
    Map<String, TownPoint> spots = const {},
    List<TownTouchArea> touchAreas = const [],
    List<TownSignAnchor> signAnchors = const [],
    List<TownPoint> walkablePolygon = const [],
    List<TownOverlaySpec> dynamicOverlays = const [],
    List<TownRoomDoorway> doorways = const [],
  }) : spots = Map.unmodifiable(spots),
       touchAreas = List.unmodifiable(touchAreas),
       signAnchors = List.unmodifiable(signAnchors),
       walkablePolygon = List.unmodifiable(walkablePolygon),
       dynamicOverlays = List.unmodifiable(dynamicOverlays),
       doorways = List.unmodifiable(doorways);

  factory TownRoomLayout.fromJson(Map<String, dynamic> j) => TownRoomLayout(
    id: j['id'] as String,
    buildingId: j['buildingId'] as String,
    level: _enumByName(CefrLevel.values, j['level']),
    sizeW: jsonInt(j['sizeW']),
    sizeH: jsonInt(j['sizeH']),
    spots: {
      for (final e in jsonMap(j['spots']).entries)
        e.key: _pointFromJson(e.value),
    },
    touchAreas: [
      for (final a in (j['touchAreas'] as List?) ?? const [])
        TownTouchArea.fromJson(jsonMap(a)),
    ],
    signAnchors: [
      for (final s in (j['signAnchors'] as List?) ?? const [])
        TownSignAnchor.fromJson(jsonMap(s)),
    ],
    walkablePolygon: _pointListFromJson(j['walkablePolygon']),
    dynamicOverlays: [
      for (final o in (j['dynamicOverlays'] as List?) ?? const [])
        TownOverlaySpec.fromJson(jsonMap(o)),
    ],
    doorways: [
      for (final d in (j['doorways'] as List?) ?? const [])
        TownRoomDoorway.fromJson(jsonMap(d)),
    ],
  );

  final String id;
  final String buildingId;
  final CefrLevel level;
  final int sizeW;
  final int sizeH;
  final Map<String, TownPoint> spots;
  final List<TownTouchArea> touchAreas;
  final List<TownSignAnchor> signAnchors;
  final List<TownPoint> walkablePolygon;
  final List<TownOverlaySpec> dynamicOverlays;

  /// The doorways out of this room. Empty for rooms without any.
  final List<TownRoomDoorway> doorways;

  Map<String, dynamic> toJson() => {
    'id': id,
    'buildingId': buildingId,
    'level': level.name,
    'sizeW': sizeW,
    'sizeH': sizeH,
    'spots': {for (final e in spots.entries) e.key: _pointToJson(e.value)},
    'touchAreas': [for (final a in touchAreas) a.toJson()],
    'signAnchors': [for (final s in signAnchors) s.toJson()],
    'walkablePolygon': [for (final p in walkablePolygon) _pointToJson(p)],
    'dynamicOverlays': [for (final o in dynamicOverlays) o.toJson()],
    if (doorways.isNotEmpty) 'doorways': [for (final d in doorways) d.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TownRoomLayout &&
      other.id == id &&
      other.buildingId == buildingId &&
      other.level == level &&
      other.sizeW == sizeW &&
      other.sizeH == sizeH &&
      _pointMapEq.equals(other.spots, spots) &&
      _deepEq.equals(other.touchAreas, touchAreas) &&
      _deepEq.equals(other.signAnchors, signAnchors) &&
      _deepEq.equals(other.walkablePolygon, walkablePolygon) &&
      _deepEq.equals(other.dynamicOverlays, dynamicOverlays) &&
      _deepEq.equals(other.doorways, doorways);

  @override
  int get hashCode => Object.hash(
    TownRoomLayout,
    id,
    buildingId,
    level,
    sizeW,
    sizeH,
    _pointMapEq.hash(spots),
    _deepEq.hash(touchAreas),
    _deepEq.hash(signAnchors),
    _deepEq.hash(walkablePolygon),
    _deepEq.hash(dynamicOverlays),
    _deepEq.hash(doorways),
  );

  @override
  String toString() =>
      'TownRoomLayout($id, building: $buildingId, ${sizeW}x$sizeH)';
}

/// An active intention/plan linking a due word to a Town place and time block.
final class TownPlan {
  const TownPlan({
    required this.id,
    required this.wordId,
    required this.buildingId,
    required this.townDay,
    required this.timeBlock,
  });

  factory TownPlan.fromJson(Map<String, dynamic> j) => TownPlan(
    id: j['id'] as String,
    wordId: j['wordId'] as String,
    buildingId: j['buildingId'] as String,
    townDay: jsonInt(j['townDay']),
    timeBlock: _enumByName(TownTimeBlock.values, j['timeBlock']),
  );

  final String id;
  final String wordId;
  final String buildingId;
  final int townDay;
  final TownTimeBlock timeBlock;

  Map<String, dynamic> toJson() => {
    'id': id,
    'wordId': wordId,
    'buildingId': buildingId,
    'townDay': townDay,
    'timeBlock': timeBlock.name,
  };

  @override
  bool operator ==(Object other) =>
      other is TownPlan &&
      other.id == id &&
      other.wordId == wordId &&
      other.buildingId == buildingId &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock;

  @override
  int get hashCode =>
      Object.hash(TownPlan, id, wordId, buildingId, townDay, timeBlock);

  @override
  String toString() =>
      'TownPlan($id, word: $wordId, building: $buildingId, day: $townDay)';
}

/// Versioned serializable save state for the Town simulation.
final class TownSave {
  TownSave({
    this.schemaVersion = currentSchemaVersion,
    required this.townDay,
    required this.timeBlock,
    required this.currentBuildingId,
    this.currentRoomId,
    required this.money,
    required this.slumpLevel,
    List<String> ownedHomeItems = const [],
    List<TownPlan> activePlans = const [],
    required this.appearance,
    Map<String, int> dialogueCooldowns = const {},
    Map<String, Object?> worldFlags = const {},
    required this.normalDailyNeedTarget,
    required this.lastRealDayUtc,
  }) : ownedHomeItems = List.unmodifiable(ownedHomeItems),
       activePlans = List.unmodifiable(activePlans),
       dialogueCooldowns = Map.unmodifiable(dialogueCooldowns),
       worldFlags = _freezeMap(worldFlags);

  factory TownSave.fromJson(Map<String, dynamic> j) {
    final schemaVersion = jsonInt(j['schemaVersion'], currentSchemaVersion);
    if (schemaVersion != currentSchemaVersion) {
      throw FormatException(
        'Unsupported TownSave schemaVersion: $schemaVersion',
      );
    }
    return TownSave(
      schemaVersion: schemaVersion,
      townDay: jsonInt(j['townDay']),
      timeBlock: _enumByName(TownTimeBlock.values, j['timeBlock']),
      currentBuildingId: j['currentBuildingId'] as String,
      currentRoomId: j['currentRoomId'] as String?,
      money: jsonInt(j['money']),
      slumpLevel: jsonInt(j['slumpLevel']),
      ownedHomeItems: jsonStrings(j['ownedHomeItems']),
      activePlans: [
        for (final p in (j['activePlans'] as List?) ?? const [])
          TownPlan.fromJson(jsonMap(p)),
      ],
      appearance: CharacterAppearance.fromJson(jsonMap(j['appearance'])),
      dialogueCooldowns: {
        for (final e in jsonMap(j['dialogueCooldowns']).entries)
          e.key: jsonInt(e.value),
      },
      worldFlags: jsonMap(j['worldFlags']),
      normalDailyNeedTarget: jsonInt(j['normalDailyNeedTarget']),
      lastRealDayUtc: j['lastRealDayUtc'] as String,
    );
  }

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final int townDay;
  final TownTimeBlock timeBlock;
  final String currentBuildingId;
  final String? currentRoomId;
  final int money;
  final int slumpLevel;
  final List<String> ownedHomeItems;
  final List<TownPlan> activePlans;
  final CharacterAppearance appearance;
  final Map<String, int> dialogueCooldowns;
  final Map<String, Object?> worldFlags;
  final int normalDailyNeedTarget;
  final String lastRealDayUtc;

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'townDay': townDay,
    'timeBlock': timeBlock.name,
    'currentBuildingId': currentBuildingId,
    if (currentRoomId != null) 'currentRoomId': currentRoomId,
    'money': money,
    'slumpLevel': slumpLevel,
    'ownedHomeItems': [...ownedHomeItems],
    'activePlans': [for (final p in activePlans) p.toJson()],
    'appearance': appearance.toJson(),
    'dialogueCooldowns': Map<String, int>.from(dialogueCooldowns),
    'worldFlags': Map<String, Object?>.from(worldFlags),
    'normalDailyNeedTarget': normalDailyNeedTarget,
    'lastRealDayUtc': lastRealDayUtc,
  };

  @override
  bool operator ==(Object other) =>
      other is TownSave &&
      other.schemaVersion == schemaVersion &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock &&
      other.currentBuildingId == currentBuildingId &&
      other.currentRoomId == currentRoomId &&
      other.money == money &&
      other.slumpLevel == slumpLevel &&
      _stringListEq.equals(other.ownedHomeItems, ownedHomeItems) &&
      _deepEq.equals(other.activePlans, activePlans) &&
      other.appearance == appearance &&
      _deepEq.equals(other.dialogueCooldowns, dialogueCooldowns) &&
      _deepEq.equals(other.worldFlags, worldFlags) &&
      other.normalDailyNeedTarget == normalDailyNeedTarget &&
      other.lastRealDayUtc == lastRealDayUtc;

  @override
  int get hashCode => Object.hash(
    TownSave,
    schemaVersion,
    townDay,
    timeBlock,
    currentBuildingId,
    currentRoomId,
    money,
    slumpLevel,
    _stringListEq.hash(ownedHomeItems),
    _deepEq.hash(activePlans),
    appearance,
    _deepEq.hash(dialogueCooldowns),
    _deepEq.hash(worldFlags),
    normalDailyNeedTarget,
    lastRealDayUtc,
  );

  @override
  String toString() =>
      'TownSave(v$schemaVersion, day: $townDay ${timeBlock.name}, building: $currentBuildingId)';
}

/// Commands dispatched by the UI/shell to [TownEngine.dispatch].
sealed class TownCommand {
  const TownCommand();
}

/// Learner tapped an interactive touch area in the current room.
final class TapObject extends TownCommand {
  const TapObject(this.touchAreaId, {this.itemId});

  final String touchAreaId;
  final String? itemId;

  @override
  bool operator ==(Object other) =>
      other is TapObject &&
      other.touchAreaId == touchAreaId &&
      other.itemId == itemId;

  @override
  int get hashCode => Object.hash(TapObject, touchAreaId, itemId);

  @override
  String toString() => 'TapObject($touchAreaId, itemId: $itemId)';
}

/// Learner tapped an NPC in the current room.
final class TapPerson extends TownCommand {
  const TapPerson(this.npcId);

  final String npcId;

  @override
  bool operator ==(Object other) => other is TapPerson && other.npcId == npcId;

  @override
  int get hashCode => Object.hash(TapPerson, npcId);

  @override
  String toString() => 'TapPerson($npcId)';
}

/// Learner picked an item during a listening prompt.
final class SubmitListeningPick extends TownCommand {
  const SubmitListeningPick(this.itemId);

  final String itemId;

  @override
  bool operator ==(Object other) =>
      other is SubmitListeningPick && other.itemId == itemId;

  @override
  int get hashCode => Object.hash(SubmitListeningPick, itemId);

  @override
  String toString() => 'SubmitListeningPick($itemId)';
}

/// Learner submitted an ASR [SpeechResult] for the active speaking prompt.
final class SubmitSpeech extends TownCommand {
  const SubmitSpeech(this.result);

  final SpeechResult result;

  @override
  bool operator ==(Object other) =>
      other is SubmitSpeech &&
      _stringListEq.equals(other.result.alternatives, result.alternatives) &&
      other.result.error == result.error &&
      other.result.msToSound == result.msToSound &&
      other.result.confidence == result.confidence;

  @override
  int get hashCode => Object.hash(
    SubmitSpeech,
    _stringListEq.hash(result.alternatives),
    result.error,
    result.msToSound,
    result.confidence,
  );

  @override
  String toString() =>
      'SubmitSpeech(top: ${result.topGuess}, error: ${result.error})';
}

/// Learner selected a Quiet-mode bubble option.
///
/// Allowed only at `A2+` when an interaction cannot be acted out with room
/// objects; rejected at `A1`. Dispatches dialogue progression only and never
/// calls `ProgressStore.answer` or awards listening/speaking/mastery credit.
final class SubmitQuietBubble extends TownCommand {
  const SubmitQuietBubble(this.optionId);

  final String optionId;

  @override
  bool operator ==(Object other) =>
      other is SubmitQuietBubble && other.optionId == optionId;

  @override
  int get hashCode => Object.hash(SubmitQuietBubble, optionId);

  @override
  String toString() => 'SubmitQuietBubble($optionId)';
}

/// Learner requested a replay of the current prompt's audio/text.
final class RepeatPrompt extends TownCommand {
  const RepeatPrompt();

  @override
  bool operator ==(Object other) => other is RepeatPrompt;

  @override
  int get hashCode => (RepeatPrompt).hashCode;

  @override
  String toString() => 'RepeatPrompt()';
}

/// Learner stepped away from the active interaction/prompt.
final class WalkAway extends TownCommand {
  const WalkAway();

  @override
  bool operator ==(Object other) => other is WalkAway;

  @override
  int get hashCode => (WalkAway).hashCode;

  @override
  String toString() => 'WalkAway()';
}

/// Learner requested travel to another building (and optional target room).
final class TravelTo extends TownCommand {
  const TravelTo(this.buildingId, {this.roomId});

  final String buildingId;
  final String? roomId;

  @override
  bool operator ==(Object other) =>
      other is TravelTo &&
      other.buildingId == buildingId &&
      other.roomId == roomId;

  @override
  int get hashCode => Object.hash(TravelTo, buildingId, roomId);

  @override
  String toString() => 'TravelTo($buildingId, roomId: $roomId)';
}

/// Learner chose to sleep at home, advancing the town day/rest cycle.
final class SleepAtHome extends TownCommand {
  const SleepAtHome();

  @override
  bool operator ==(Object other) => other is SleepAtHome;

  @override
  int get hashCode => (SleepAtHome).hashCode;

  @override
  String toString() => 'SleepAtHome()';
}

/// Learner bought an item (and optional quantity) in a shop.
final class BuyItem extends TownCommand {
  const BuyItem(this.itemId, {this.count = 1});

  final String itemId;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is BuyItem && other.itemId == itemId && other.count == count;

  @override
  int get hashCode => Object.hash(BuyItem, itemId, count);

  @override
  String toString() => 'BuyItem($itemId, count: $count)';
}

/// Learner placed an owned item in their home (optionally at [spotId]).
final class PlaceHomeItem extends TownCommand {
  const PlaceHomeItem(this.itemId, {this.spotId});

  final String itemId;
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is PlaceHomeItem &&
      other.itemId == itemId &&
      other.spotId == spotId;

  @override
  int get hashCode => Object.hash(PlaceHomeItem, itemId, spotId);

  @override
  String toString() => 'PlaceHomeItem($itemId, spotId: $spotId)';
}

/// Learner updated their character appearance.
final class UpdateAppearance extends TownCommand {
  const UpdateAppearance(this.appearance);

  final CharacterAppearance appearance;

  @override
  bool operator ==(Object other) =>
      other is UpdateAppearance && other.appearance == appearance;

  @override
  int get hashCode => Object.hash(UpdateAppearance, appearance);

  @override
  String toString() => 'UpdateAppearance($appearance)';
}

/// Learner toggled Quiet mode (mutes the mic while keeping audio on;
/// enables Quiet reply bubbles at A2+ only, never A1).
final class SetQuietMode extends TownCommand {
  const SetQuietMode(this.enabled);

  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is SetQuietMode && other.enabled == enabled;

  @override
  int get hashCode => Object.hash(SetQuietMode, enabled);

  @override
  String toString() => 'SetQuietMode($enabled)';
}

/// Learner finished a stop or errand. Moves the Town clock one time block on
/// (it stays at night).
///
/// [rewardMoney] is money handed over for it, for example by a parent for a
/// kid's errand in A1; 0 means none. When [countsAsNeed] is false the stop
/// moves the clock but clears no need.
final class CompleteStop extends TownCommand {
  const CompleteStop({
    this.clearedNeedArea,
    this.rewardMoney = 0,
    this.countsAsNeed = true,
  });

  final NeedArea? clearedNeedArea;
  final int rewardMoney;
  final bool countsAsNeed;

  @override
  bool operator ==(Object other) =>
      other is CompleteStop &&
      other.clearedNeedArea == clearedNeedArea &&
      other.rewardMoney == rewardMoney &&
      other.countsAsNeed == countsAsNeed;

  @override
  int get hashCode =>
      Object.hash(CompleteStop, clearedNeedArea, rewardMoney, countsAsNeed);

  @override
  String toString() =>
      'CompleteStop(clearedNeedArea: $clearedNeedArea, rewardMoney: $rewardMoney, countsAsNeed: $countsAsNeed)';
}

/// Learner paid an expense such as rent or a bill. An expense is paid once per
/// [expenseId].
final class PayExpense extends TownCommand {
  const PayExpense(
    this.expenseId, {
    required this.amount,
    this.clearedNeedArea,
    this.advanceTownClock = true,
  });

  final String expenseId;
  final int amount;
  final NeedArea? clearedNeedArea;
  final bool advanceTownClock;

  @override
  bool operator ==(Object other) =>
      other is PayExpense &&
      other.expenseId == expenseId &&
      other.amount == amount &&
      other.clearedNeedArea == clearedNeedArea &&
      other.advanceTownClock == advanceTownClock;

  @override
  int get hashCode => Object.hash(
    PayExpense,
    expenseId,
    amount,
    clearedNeedArea,
    advanceTownClock,
  );

  @override
  String toString() =>
      'PayExpense($expenseId, amount: $amount, clearedNeedArea: $clearedNeedArea, advanceTownClock: $advanceTownClock)';
}

/// Learner scheduled a visit to a place.
///
/// An explicit [townDay] or [timeBlock] wins over the slot that [kind]
/// implies. With none of the three, the plan is for now. A null [id] lets the
/// engine name the plan. The answer is [TownPlanScheduledEvent], or
/// [TownNoOpEvent] when the engine cannot schedule it: an engine must not throw
/// out of `dispatch` for bad input.
final class SchedulePlan extends TownCommand {
  const SchedulePlan({
    required this.wordId,
    required this.buildingId,
    this.kind,
    this.townDay,
    this.timeBlock,
    this.id,
  });

  final String wordId;
  final String buildingId;
  final TownPlanKind? kind;
  final int? townDay;
  final TownTimeBlock? timeBlock;
  final String? id;

  @override
  bool operator ==(Object other) =>
      other is SchedulePlan &&
      other.wordId == wordId &&
      other.buildingId == buildingId &&
      other.kind == kind &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock &&
      other.id == id;

  @override
  int get hashCode => Object.hash(
    SchedulePlan,
    wordId,
    buildingId,
    kind,
    townDay,
    timeBlock,
    id,
  );

  @override
  String toString() =>
      'SchedulePlan($wordId, $buildingId, kind: $kind, townDay: $townDay, timeBlock: $timeBlock, id: $id)';
}

/// Events emitted synchronously by [TownEngine.dispatch].
sealed class TownEvent {
  const TownEvent();
}

/// Command produced no state transition or feedback event.
final class TownNoOpEvent extends TownEvent {
  const TownNoOpEvent({this.reason});

  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is TownNoOpEvent && other.reason == reason;

  @override
  int get hashCode => Object.hash(TownNoOpEvent, reason);

  @override
  String toString() => 'TownNoOpEvent(reason: $reason)';
}

/// An interactive room object reacted to a tap.
final class TownObjectReactedEvent extends TownEvent {
  const TownObjectReactedEvent({
    required this.touchAreaId,
    this.itemId,
    this.clipId,
    this.label,
  });

  final String touchAreaId;
  final String? itemId;
  final String? clipId;
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is TownObjectReactedEvent &&
      other.touchAreaId == touchAreaId &&
      other.itemId == itemId &&
      other.clipId == clipId &&
      other.label == label;

  @override
  int get hashCode =>
      Object.hash(TownObjectReactedEvent, touchAreaId, itemId, clipId, label);

  @override
  String toString() => 'TownObjectReactedEvent($touchAreaId, item: $itemId)';
}

/// An NPC spoke a line of dialogue.
final class TownDialogueEvent extends TownEvent {
  const TownDialogueEvent({
    required this.speakerId,
    required this.text,
    this.clipId,
    this.ruleId,
    this.dueWordId,
  });

  final String speakerId;
  final String text;
  final String? clipId;
  final String? ruleId;
  final String? dueWordId;

  @override
  bool operator ==(Object other) =>
      other is TownDialogueEvent &&
      other.speakerId == speakerId &&
      other.text == text &&
      other.clipId == clipId &&
      other.ruleId == ruleId &&
      other.dueWordId == dueWordId;

  @override
  int get hashCode => Object.hash(
    TownDialogueEvent,
    speakerId,
    text,
    clipId,
    ruleId,
    dueWordId,
  );

  @override
  String toString() => 'TownDialogueEvent($speakerId: $text)';
}

/// Result of a listening comprehension pick.
final class TownListeningOutcomeEvent extends TownEvent {
  const TownListeningOutcomeEvent({
    required this.targetWordId,
    required this.pickedItemId,
    required this.correct,
    this.correctionClipId,
  });

  final String targetWordId;
  final String pickedItemId;
  final bool correct;
  final String? correctionClipId;

  @override
  bool operator ==(Object other) =>
      other is TownListeningOutcomeEvent &&
      other.targetWordId == targetWordId &&
      other.pickedItemId == pickedItemId &&
      other.correct == correct &&
      other.correctionClipId == correctionClipId;

  @override
  int get hashCode => Object.hash(
    TownListeningOutcomeEvent,
    targetWordId,
    pickedItemId,
    correct,
    correctionClipId,
  );

  @override
  String toString() =>
      'TownListeningOutcomeEvent($targetWordId, picked: $pickedItemId, correct: $correct)';
}

/// Result of a spoken prompt attempt.
final class TownSpeechOutcomeEvent extends TownEvent {
  const TownSpeechOutcomeEvent({
    required this.targetWordId,
    required this.kind,
    this.matchedItemId,
    this.spokenText,
    this.responseText,
    this.clipId,
  });

  final String targetWordId;
  final TownSpeechOutcomeKind kind;
  final String? matchedItemId;
  final String? spokenText;
  final String? responseText;
  final String? clipId;

  @override
  bool operator ==(Object other) =>
      other is TownSpeechOutcomeEvent &&
      other.targetWordId == targetWordId &&
      other.kind == kind &&
      other.matchedItemId == matchedItemId &&
      other.spokenText == spokenText &&
      other.responseText == responseText &&
      other.clipId == clipId;

  @override
  int get hashCode => Object.hash(
    TownSpeechOutcomeEvent,
    targetWordId,
    kind,
    matchedItemId,
    spokenText,
    responseText,
    clipId,
  );

  @override
  String toString() =>
      'TownSpeechOutcomeEvent($targetWordId, kind: ${kind.name})';
}

/// Quiet-mode reply progression (dialogue only, zero mastery credit).
final class TownQuietReplyEvent extends TownEvent {
  const TownQuietReplyEvent({
    required this.optionId,
    required this.text,
    this.clipId,
  });

  final String optionId;
  final String text;
  final String? clipId;

  @override
  bool operator ==(Object other) =>
      other is TownQuietReplyEvent &&
      other.optionId == optionId &&
      other.text == text &&
      other.clipId == clipId;

  @override
  int get hashCode => Object.hash(TownQuietReplyEvent, optionId, text, clipId);

  @override
  String toString() => 'TownQuietReplyEvent($optionId)';
}

/// Learner travelled from one building to another along street segments.
final class TownTravelledEvent extends TownEvent {
  const TownTravelledEvent({
    required this.fromBuildingId,
    required this.toBuildingId,
    required this.roomId,
    this.routeStreetIds = const [],
  });

  final String fromBuildingId;
  final String toBuildingId;
  final String roomId;
  final List<String> routeStreetIds;

  @override
  bool operator ==(Object other) =>
      other is TownTravelledEvent &&
      other.fromBuildingId == fromBuildingId &&
      other.toBuildingId == toBuildingId &&
      other.roomId == roomId &&
      _stringListEq.equals(other.routeStreetIds, routeStreetIds);

  @override
  int get hashCode => Object.hash(
    TownTravelledEvent,
    fromBuildingId,
    toBuildingId,
    roomId,
    _stringListEq.hash(routeStreetIds),
  );

  @override
  String toString() =>
      'TownTravelledEvent($fromBuildingId -> $toBuildingId, room: $roomId)';
}

/// Simulation clock moved to a new time block or town day.
final class TownDayAdvancedEvent extends TownEvent {
  const TownDayAdvancedEvent({
    required this.townDay,
    required this.timeBlock,
    this.passedOut = false,
  });

  final int townDay;
  final TownTimeBlock timeBlock;
  final bool passedOut;

  @override
  bool operator ==(Object other) =>
      other is TownDayAdvancedEvent &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock &&
      other.passedOut == passedOut;

  @override
  int get hashCode =>
      Object.hash(TownDayAdvancedEvent, townDay, timeBlock, passedOut);

  @override
  String toString() =>
      'TownDayAdvancedEvent(day: $townDay, ${timeBlock.name}, passedOut: $passedOut)';
}

/// Player inventory or home placement changed.
final class TownInventoryChangedEvent extends TownEvent {
  const TownInventoryChangedEvent({
    required this.itemId,
    required this.money,
    required this.placed,
    this.spotId,
  });

  final String itemId;
  final int money;
  final bool placed;
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is TownInventoryChangedEvent &&
      other.itemId == itemId &&
      other.money == money &&
      other.placed == placed &&
      other.spotId == spotId;

  @override
  int get hashCode =>
      Object.hash(TownInventoryChangedEvent, itemId, money, placed, spotId);

  @override
  String toString() =>
      'TownInventoryChangedEvent($itemId, money: $money, placed: $placed)';
}

/// Player character appearance changed.
final class TownAppearanceUpdatedEvent extends TownEvent {
  const TownAppearanceUpdatedEvent({required this.appearance});

  final CharacterAppearance appearance;

  @override
  bool operator ==(Object other) =>
      other is TownAppearanceUpdatedEvent && other.appearance == appearance;

  @override
  int get hashCode => Object.hash(TownAppearanceUpdatedEvent, appearance);

  @override
  String toString() => 'TownAppearanceUpdatedEvent($appearance)';
}

/// A [SchedulePlan] was accepted. [plan] carries the resolved day and time
/// block.
final class TownPlanScheduledEvent extends TownEvent {
  const TownPlanScheduledEvent({required this.plan});

  final TownPlan plan;

  @override
  bool operator ==(Object other) =>
      other is TownPlanScheduledEvent && other.plan == plan;

  @override
  int get hashCode => Object.hash(TownPlanScheduledEvent, plan);

  @override
  String toString() => 'TownPlanScheduledEvent(${plan.id})';
}

/// An active [TownPlan] resolved upon arrival or expiration.
final class TownPlanResolvedEvent extends TownEvent {
  const TownPlanResolvedEvent({
    required this.plan,
    required this.remembered,
    required this.gradedOnRealClock,
  });

  final TownPlan plan;
  final bool remembered;
  final bool gradedOnRealClock;

  @override
  bool operator ==(Object other) =>
      other is TownPlanResolvedEvent &&
      other.plan == plan &&
      other.remembered == remembered &&
      other.gradedOnRealClock == gradedOnRealClock;

  @override
  int get hashCode =>
      Object.hash(TownPlanResolvedEvent, plan, remembered, gradedOnRealClock);

  @override
  String toString() =>
      'TownPlanResolvedEvent(${plan.id}, remembered: $remembered)';
}

/// One selectable option inside a [TownActivePrompt].
final class TownPromptOption {
  const TownPromptOption({
    required this.id,
    required this.label,
    this.clipId,
    this.itemId,
  });

  final String id;
  final String label;
  final String? clipId;
  final String? itemId;

  @override
  bool operator ==(Object other) =>
      other is TownPromptOption &&
      other.id == id &&
      other.label == label &&
      other.clipId == clipId &&
      other.itemId == itemId;

  @override
  int get hashCode => Object.hash(TownPromptOption, id, label, clipId, itemId);

  @override
  String toString() => 'TownPromptOption($id, $label)';
}

/// The active interaction prompt presented to the learner.
final class TownActivePrompt {
  TownActivePrompt({
    required this.kind,
    this.speakerId,
    required this.text,
    this.clipId,
    this.dueWordId,
    List<TownPromptOption> options = const [],
    this.allowQuietBubbles = false,
  }) : options = List.unmodifiable(options);

  final TownPromptKind kind;
  final String? speakerId;
  final String text;
  final String? clipId;
  final String? dueWordId;
  final List<TownPromptOption> options;
  final bool allowQuietBubbles;

  @override
  bool operator ==(Object other) =>
      other is TownActivePrompt &&
      other.kind == kind &&
      other.speakerId == speakerId &&
      other.text == text &&
      other.clipId == clipId &&
      other.dueWordId == dueWordId &&
      _deepEq.equals(other.options, options) &&
      other.allowQuietBubbles == allowQuietBubbles;

  @override
  int get hashCode => Object.hash(
    TownActivePrompt,
    kind,
    speakerId,
    text,
    clipId,
    dueWordId,
    _deepEq.hash(options),
    allowQuietBubbles,
  );

  @override
  String toString() => 'TownActivePrompt(${kind.name}, $text)';
}

/// Immutable view of the current Town world state (no raw need numbers).
final class TownSnapshot {
  TownSnapshot({
    required this.currentBuildingId,
    this.currentRoomId,
    required this.timeBlock,
    required this.townDay,
    this.learnerLevel = CefrLevel.a1,
    Map<NeedArea, NeedSeverity> areaNeeds = const {},
    Map<String, Set<NeedArea>> buildingNeeds = const {},
    this.slumpTier = SlumpTier.none,
    this.activePrompt,
    Map<String, bool> homeItemStates = const {},
    List<String> ownedHomeItems = const [],
    List<TownPlan> activePlans = const [],
    required this.money,
    required this.appearance,
    Set<String> unlockedBuildingIds = const {},
    this.quietMode = false,
  }) : areaNeeds = Map.unmodifiable(areaNeeds),
       buildingNeeds = Map.unmodifiable({
         for (final e in buildingNeeds.entries)
           e.key: Set.unmodifiable(e.value),
       }),
       homeItemStates = Map.unmodifiable(homeItemStates),
       ownedHomeItems = List.unmodifiable(ownedHomeItems),
       activePlans = List.unmodifiable(activePlans),
       unlockedBuildingIds = Set.unmodifiable(unlockedBuildingIds);

  final String currentBuildingId;
  final String? currentRoomId;
  final TownTimeBlock timeBlock;
  final int townDay;
  final CefrLevel learnerLevel;
  final Map<NeedArea, NeedSeverity> areaNeeds;
  final Map<String, Set<NeedArea>> buildingNeeds;
  final SlumpTier slumpTier;
  final TownActivePrompt? activePrompt;
  final Map<String, bool> homeItemStates;
  final List<String> ownedHomeItems;
  final List<TownPlan> activePlans;
  final int money;
  final CharacterAppearance appearance;
  final Set<String> unlockedBuildingIds;
  final bool quietMode;

  @override
  bool operator ==(Object other) =>
      other is TownSnapshot &&
      other.currentBuildingId == currentBuildingId &&
      other.currentRoomId == currentRoomId &&
      other.timeBlock == timeBlock &&
      other.townDay == townDay &&
      other.learnerLevel == learnerLevel &&
      _deepEq.equals(other.areaNeeds, areaNeeds) &&
      _deepEq.equals(other.buildingNeeds, buildingNeeds) &&
      other.slumpTier == slumpTier &&
      other.activePrompt == activePrompt &&
      _deepEq.equals(other.homeItemStates, homeItemStates) &&
      _stringListEq.equals(other.ownedHomeItems, ownedHomeItems) &&
      _deepEq.equals(other.activePlans, activePlans) &&
      other.money == money &&
      other.appearance == appearance &&
      _stringSetEq.equals(other.unlockedBuildingIds, unlockedBuildingIds) &&
      other.quietMode == quietMode;

  @override
  int get hashCode => Object.hash(
    TownSnapshot,
    currentBuildingId,
    currentRoomId,
    timeBlock,
    townDay,
    learnerLevel,
    _deepEq.hash(areaNeeds),
    _deepEq.hash(buildingNeeds),
    slumpTier,
    activePrompt,
    _deepEq.hash(homeItemStates),
    _stringListEq.hash(ownedHomeItems),
    _deepEq.hash(activePlans),
    money,
    appearance,
    _stringSetEq.hash(unlockedBuildingIds),
    quietMode,
  );

  @override
  String toString() =>
      'TownSnapshot(day: $townDay ${timeBlock.name}, building: $currentBuildingId, room: $currentRoomId)';
}

/// Language-specific Town content pack consumed by [TownEngine] and renderers.
abstract interface class TownPack {
  Language get language;
  TownLayout get layout;
  Map<String, TownItem> get items;
  Map<String, TownRoomLayout> get rooms;
  Map<String, TownNpc> get npcs;
  List<TownDialogueRule> get dialogueRules;
  Map<int, Map<String, String>> get countWords;
  Map<String, String> get digitWords;
  Map<String, String> get signs;
}

/// Core pure-Dart Town world state machine.
abstract interface class TownEngine {
  TownSnapshot get state;
  Stream<TownSnapshot> get changes;
  TownEvent dispatch(TownCommand cmd);
  TownSave exportSave();
  void loadSave(TownSave save);
}
