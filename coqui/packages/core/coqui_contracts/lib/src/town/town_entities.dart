import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/town/town_enums.dart';
import 'package:coqui_contracts/src/town/town_codec.dart';
import 'package:coqui_contracts/src/town/town_engine.dart';
import 'package:coqui_contracts/src/word_progress_key.dart';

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
    kind: townEnumByName(ItemKind.values, j['kind']),
    level: townEnumByName(CefrLevel.values, j['level']),
    speakingTier: townEnumByName(
      SpeakingTier.values,
      j['speakingTier'],
      orElse: SpeakingTier.active,
    ),
    situationId: j['situationId'] as String?,
    area: j['area'] == null ? null : townEnumByName(NeedArea.values, j['area']),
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
      townStringMapEq.equals(other.forms, forms) &&
      townStringListEq.equals(other.synonyms, synonyms) &&
      townStringSetEq.equals(other.tags, tags) &&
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
    townStringMapEq.hash(forms),
    townStringListEq.hash(synonyms),
    townStringSetEq.hash(tags),
    isCore,
    meaning,
  );

  @override
  String toString() => 'TownItem($id, $lemma, ${level.name})';
}

/// The saved name of a [TownItem] in the progress store.
extension TownItemProgressKey on TownItem {
  /// `wordProgressKey(lemma)`: the word itself, never the item id
  /// (`item_bed`, `verb_rent`, ...). Items with the same spelling share one
  /// saved name and one record: `item_bank` and `item_park_bench` are both
  /// `banco`.
  String get progressKey => wordProgressKey(lemma);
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
  }) : criteria = townFreezeMap(criteria);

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
      townDeepEq.equals(other.criteria, criteria) &&
      other.template == template &&
      other.clipId == clipId &&
      other.cooldownTicks == cooldownTicks &&
      other.dueWordSlot == dueWordSlot;

  @override
  int get hashCode => Object.hash(
    TownDialogueRule,
    id,
    townDeepEq.hash(criteria),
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
        sex: townEnumByName(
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
      townStringListEq.equals(other.gearIds, gearIds);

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
    townStringListEq.hash(gearIds),
  );

  @override
  String toString() =>
      'CharacterAppearance(${sex.name}, $bodyId, $skinToneId, $hairId, primary: $primaryColorId, accent: $accentColorId, gear: ${gearIds.length})';
}

/// A condition on one world flag, as a value.
final class TownFlagCondition {
  TownFlagCondition({required this.key, Object? equals})
    : equals = townFreezeValue(equals);

  factory TownFlagCondition.fromJson(Map<String, dynamic> j) =>
      TownFlagCondition(key: j['key'] as String, equals: j['equals']);

  /// The world flag to read.
  final String key;

  /// The value the flag must equal. Null means the flag must be exactly true.
  final Object? equals;

  /// Whether [worldFlags] satisfy this condition.
  bool isMetBy(Map<String, Object?> worldFlags) => equals == null
      ? worldFlags[key] == true
      : townDeepEq.equals(worldFlags[key], equals);

  Map<String, dynamic> toJson() => {
    'key': key,
    if (equals != null) 'equals': equals,
  };

  @override
  bool operator ==(Object other) =>
      other is TownFlagCondition &&
      other.key == key &&
      townDeepEq.equals(other.equals, equals);

  @override
  int get hashCode =>
      Object.hash(TownFlagCondition, key, townDeepEq.hash(equals));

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
    level: townEnumByName(CefrLevel.values, j['level'], orElse: CefrLevel.a1),
    homeBuildingId: j['homeBuildingId'] as String?,
    appearance: CharacterAppearance.fromJson(jsonMap(j['appearance'])),
    voiceId: j['voiceId'] as String?,
    tags: jsonStrings(j['tags']).toSet(),
    homeRoomId: j['homeRoomId'] as String?,
    roomSchedule: {
      for (final e in jsonMap(j['roomSchedule']).entries)
        townEnumByName(TownTimeBlock.values, e.key): e.value as String?,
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
      townStringSetEq.equals(other.tags, tags) &&
      other.homeRoomId == homeRoomId &&
      townScheduleEq.equals(other.roomSchedule, roomSchedule) &&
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
    townStringSetEq.hash(tags),
    homeRoomId,
    townScheduleEq.hash(roomSchedule),
    minLifeStage,
    spriteId,
    requiresFlag,
  );

  @override
  String toString() => 'TownNpc($id, $name)';
}
