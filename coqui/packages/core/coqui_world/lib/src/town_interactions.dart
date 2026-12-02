import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_speech_matcher.dart';
import 'package:coqui_world/src/town_unlocks.dart';

/// Option ID recorded when the learner confirms a wrong spoken valid item.
const String kWrongItemConfirmOptionId = 'confirm_wrong';

/// Option ID recorded when the learner chooses to retry after a wrong spoken
/// valid item.
const String kWrongItemRetryOptionId = 'retry';

/// Minimum number of object choices presented in a listening prompt.
const int kMinListeningChoices = 3;

/// Maximum number of object choices presented in a listening prompt.
const int kMaxListeningChoices = 4;

/// Minimum number of reply bubble choices in an A2+ Quiet-mode prompt.
const int kMinQuietBubbleChoices = 2;

/// Maximum number of reply bubble choices in an A2+ Quiet-mode prompt.
const int kMaxQuietBubbleChoices = 3;

const Set<String> _contextSlots = {
  'count',
  'speaker',
  'npc',
  'player',
  'place',
  'building',
  'room',
  'timeBlock',
  'day',
  'money',
  'price',
};

const Set<String> _implicitItemForms = {
  'singular',
  'plural',
  'dual',
  'gender',
  'article',
  'measureWord',
  'elided',
  'partitive',
  'sg',
  'pl',
};

final RegExp _dueSlotDelimiterRe = RegExp(r'[,;|\s]');
final RegExp _dueSlotSplitRe = RegExp(r'[,;|\s]+');
final RegExp _placeholderRe = RegExp(
  r'\{([A-Za-z_][A-Za-z0-9_]*)(?:[:.]([A-Za-z_][A-Za-z0-9_]*))?\}',
);

/// Language-agnostic configuration for Town interaction grading and prompts.
final class TownInteractionConfig {
  const TownInteractionConfig({
    this.minSpeechConfidence = kDefaultMinSpeechConfidence,
    int defaultListeningChoiceCount = 4,
    this.unrecognizedSignKey = 'prompt_unrecognized',
    this.wrongItemSignKey = 'prompt_wrong_item',
    this.retryOptionSignKey = 'option_retry',
    this.confirmWrongOptionSignKey = 'option_confirm_wrong',
    this.quietReplyOptionsBySpeaker = const {},
  }) : defaultListeningChoiceCount =
           defaultListeningChoiceCount < kMinListeningChoices
           ? kMinListeningChoices
           : (defaultListeningChoiceCount > kMaxListeningChoices
                 ? kMaxListeningChoices
                 : defaultListeningChoiceCount);

  final double minSpeechConfidence;
  final int defaultListeningChoiceCount;
  final String unrecognizedSignKey;
  final String wrongItemSignKey;
  final String retryOptionSignKey;
  final String confirmWrongOptionSignKey;
  final Map<String, List<TownPromptOption>> quietReplyOptionsBySpeaker;
}

/// Thrown when a graded Town line or rule attempts to hold more than one due
/// word at a time.
final class TownDueWordGuardError extends StateError {
  TownDueWordGuardError(super.message, {required List<String> dueWordIds})
    : dueWordIds = List.unmodifiable(dueWordIds);

  final List<String> dueWordIds;
}

/// Ensures [dueWordIds] contains at most one distinct non-empty word ID/slot.
void assertMaxOneDueWord(Iterable<String> dueWordIds, {String? context}) {
  final unique = <String>{
    for (final id in dueWordIds)
      if (id.trim().isNotEmpty) id.trim(),
  }.toList()..sort();

  if (unique.length > 1) {
    throw TownDueWordGuardError(
      'Graded interaction may hold at most 1 due word'
      '${context == null ? '' : ' ($context)'}: ${unique.join(', ')}',
      dueWordIds: unique,
    );
  }
}

/// Validates that [rule] never declares or binds more than one due word slot.
void assertRuleMaxOneDueWord(TownDialogueRule rule) {
  final rawSlot = rule.dueWordSlot;
  if (rawSlot != null && _dueSlotDelimiterRe.hasMatch(rawSlot.trim())) {
    final parts = rawSlot
        .trim()
        .split(_dueSlotSplitRe)
        .where((p) => p.isNotEmpty)
        .toList();
    final ids = parts.isNotEmpty ? parts : [rawSlot.trim()];
    throw TownDueWordGuardError(
      'Graded interaction may hold at most 1 due word (${rule.id}): '
      '${ids.join(', ')}',
      dueWordIds: ids,
    );
  }

  final maxDue = rule.criteria['maxDueWords'];
  final dueCount = rule.criteria['dueWordCount'];
  if ((maxDue is num && maxDue > 1) || (dueCount is num && dueCount > 1)) {
    throw TownDueWordGuardError(
      'Graded interaction may hold at most 1 due word (${rule.id})',
      dueWordIds: const [],
    );
  }

  final distinctSlots = <String>{};
  if (rawSlot != null && rawSlot.trim().isNotEmpty) {
    distinctSlots.add(rawSlot.trim());
  }

  final rawSlots = rule.criteria['dueWordSlots'];
  if (rawSlots is List) {
    for (final entry in rawSlots) {
      if (entry is String && entry.trim().isNotEmpty) {
        distinctSlots.add(entry.trim());
      }
    }
  } else if (rawSlots is String && rawSlots.trim().isNotEmpty) {
    for (final part in rawSlots.trim().split(_dueSlotSplitRe)) {
      if (part.isNotEmpty) {
        distinctSlots.add(part);
      }
    }
  }

  for (final match in _placeholderRe.allMatches(rule.template)) {
    final root = match.group(1)!;
    final modifier = match.group(2);
    if (_contextSlots.contains(root)) continue;
    if (modifier == null && _implicitItemForms.contains(root)) continue;
    distinctSlots.add(root);
  }

  assertMaxOneDueWord(distinctSlots, context: rule.id);
}

/// Resolves the canonical key under which [wordId] is tracked in [progress].
String canonicalProgressKey(
  ProgressStore progress,
  TownPack pack,
  String wordId,
) {
  final item = pack.items[wordId];
  if (item == null) return wordId;
  if (progress.isMet(item.id) || progress.word(item.id) != null) {
    return item.id;
  }
  if (progress.isMet(item.lemma) || progress.word(item.lemma) != null) {
    return item.lemma;
  }
  return item.id;
}

/// Returns whether [wordId] is currently due in [progress] at [atMs] for
/// [skill] (or across `ear`, `mouth`, and `read` when [skill] is `null`).
bool isWordDueInProgress(
  ProgressStore progress,
  TownPack pack,
  String wordId, {
  required int atMs,
  Skill? skill,
}) {
  final item = pack.items[wordId];
  final keys = item == null ? [wordId] : itemWordKeys(item);

  if (skill != null) {
    final dueSet = progress.due(skill, at: atMs).toSet();
    return keys.any(dueSet.contains);
  }

  final earDue = progress.due(Skill.ear, at: atMs).toSet();
  if (keys.any(earDue.contains)) return true;

  final mouthDue = progress.due(Skill.mouth, at: atMs).toSet();
  if (keys.any(mouthDue.contains)) return true;

  if (progress is TownProgressStore) {
    final readDue = progress.due(Skill.read, at: atMs).toSet();
    if (keys.any(readDue.contains)) return true;
  }
  return false;
}

String _canonicalItemId(TownPack pack, String rawWordId) {
  final trimmed = rawWordId.trim();
  if (trimmed.isEmpty) return '';
  if (pack.items.containsKey(trimmed)) return trimmed;
  for (final item in pack.items.values) {
    if (item.lemma == trimmed) return item.id;
  }
  final normalized = pack.language.normalize(trimmed).trim();
  if (normalized.isNotEmpty) {
    for (final item in pack.items.values) {
      if (pack.language.normalize(item.lemma).trim() == normalized ||
          pack.language.normalize(item.id).trim() == normalized) {
        return item.id;
      }
    }
  }
  return trimmed;
}

/// Enforces the max-1-due-word invariant across a graded interaction's
/// [rule], [targetWordId], explicit [dueWordIds], and [lineWordIds].
void assertGradedLineMaxOneDueWord({
  required TownPack pack,
  required ProgressStore progress,
  required int atMs,
  String? targetWordId,
  Iterable<String> lineWordIds = const [],
  Iterable<String> dueWordIds = const [],
  TownDialogueRule? rule,
}) {
  if (rule != null) {
    assertRuleMaxOneDueWord(rule);
  }

  final conflicting = <String>{
    for (final id in dueWordIds)
      if (id.trim().isNotEmpty) _canonicalItemId(pack, id),
  };

  if (targetWordId != null && targetWordId.trim().isNotEmpty) {
    conflicting.add(_canonicalItemId(pack, targetWordId));
  }

  if (lineWordIds.any((w) => w.trim().isNotEmpty)) {
    final earDue = progress.due(Skill.ear, at: atMs).toSet();
    final mouthDue = progress.due(Skill.mouth, at: atMs).toSet();
    final readDue = progress is TownProgressStore
        ? progress.due(Skill.read, at: atMs).toSet()
        : const <String>{};

    for (final rawWordId in lineWordIds) {
      if (rawWordId.trim().isEmpty) continue;
      final canonicalId = _canonicalItemId(pack, rawWordId);
      final item = pack.items[canonicalId];
      final keys = item == null ? [canonicalId] : itemWordKeys(item);
      final isDue = keys.any(
        (k) =>
            earDue.contains(k) || mouthDue.contains(k) || readDue.contains(k),
      );
      if (isDue) {
        conflicting.add(canonicalId);
      }
    }
  }

  assertMaxOneDueWord(conflicting, context: rule?.id ?? targetWordId);
}

void _shuffleDeterministic(List<String> items, Rng rng) {
  for (var i = items.length - 1; i > 0; i--) {
    final j = (rng.next() * (i + 1)).floor().clamp(0, i);
    final tmp = items[i];
    items[i] = items[j];
    items[j] = tmp;
  }
}

/// Builds 3-4 plausible on-screen [TownPromptOption] choices for a listening
/// prompt targeting [targetWordId], shuffled deterministically with [rng].
List<TownPromptOption> buildListeningOptions({
  required TownPack pack,
  required Rng rng,
  required String targetWordId,
  String? currentRoomId,
  List<String>? explicitOptionItemIds,
  int desiredCount = 4,
}) {
  if (explicitOptionItemIds != null) {
    final seen = <String>{};
    final unique = <String>[];
    for (final id in explicitOptionItemIds) {
      if (seen.add(id)) {
        unique.add(id);
      }
    }
    if (unique.length < kMinListeningChoices ||
        unique.length > kMaxListeningChoices ||
        !unique.contains(targetWordId)) {
      throw ArgumentError.value(
        explicitOptionItemIds,
        'explicitOptionItemIds',
        'Listening prompts require $kMinListeningChoices-$kMaxListeningChoices '
            'distinct options including target "$targetWordId".',
      );
    }
    return [
      for (final id in unique)
        TownPromptOption(
          id: id,
          label: displayLabelForItem(pack, id),
          clipId: clipIdForItem(pack, id),
          itemId: id,
        ),
    ];
  }

  final targetCount = desiredCount.clamp(
    kMinListeningChoices,
    kMaxListeningChoices,
  );
  final targetItem = pack.items[targetWordId];

  bool sharesAreaOrTag(TownItem candidate) {
    if (targetItem == null) return false;
    if (targetItem.area != null && candidate.area == targetItem.area) {
      return true;
    }
    if (targetItem.tags.isNotEmpty &&
        candidate.tags.any(targetItem.tags.contains)) {
      return true;
    }
    return false;
  }

  final roomItemIds = <String>{};
  final room = currentRoomId == null ? null : pack.rooms[currentRoomId];
  if (room != null) {
    for (final area in room.touchAreas) {
      final itemId = area.itemId;
      if (itemId != null &&
          itemId != targetWordId &&
          pack.items.containsKey(itemId)) {
        roomItemIds.add(itemId);
      }
    }
  }

  final priority1 = <String>[];
  final priority2 = <String>[];
  for (final id in roomItemIds) {
    final item = pack.items[id]!;
    if (sharesAreaOrTag(item)) {
      priority1.add(id);
    } else {
      priority2.add(id);
    }
  }

  // priority1 and priority2 are disjoint deduplicated sets from roomItemIds.
  final neededDistractors = targetCount - 1;
  final priority3 = <String>[];
  final priority4 = <String>[];
  if (priority1.length + priority2.length < neededDistractors) {
    for (final entry in pack.items.entries) {
      final id = entry.key;
      if (id == targetWordId || roomItemIds.contains(id)) continue;
      if (sharesAreaOrTag(entry.value)) {
        priority3.add(id);
      } else {
        priority4.add(id);
      }
    }
  }

  final distractors = <String>[];
  for (final bucket in [priority1, priority2, priority3, priority4]) {
    if (distractors.length >= neededDistractors) break;
    if (bucket.isEmpty) continue;
    bucket.sort();
    _shuffleDeterministic(bucket, rng);
    for (final id in bucket) {
      if (distractors.length >= neededDistractors) break;
      distractors.add(id);
    }
  }

  final chosen = <String>[...distractors, targetWordId]..sort();
  _shuffleDeterministic(chosen, rng);

  return [
    for (final id in chosen)
      TownPromptOption(
        id: id,
        label: displayLabelForItem(pack, id),
        clipId: clipIdForItem(pack, id),
        itemId: id,
      ),
  ];
}

/// Returns the preferred surface display label for [itemId] in [pack].
String displayLabelForItem(TownPack pack, String itemId) {
  final item = pack.items[itemId];
  return item?.forms['singular'] ?? item?.lemma ?? itemId;
}

/// Returns the audio clip ID registered on [itemId]'s forms in [pack], if any.
String? clipIdForItem(TownPack pack, String itemId) {
  final item = pack.items[itemId];
  return item?.forms['clipId'] ?? item?.forms['audio'];
}

bool _matchesCriterion(Object? criterionValue, String? actualValue) {
  if (criterionValue == null) return true;
  if (actualValue == null) return false;
  if (criterionValue is String) {
    return criterionValue == actualValue;
  }
  if (criterionValue is List) {
    return criterionValue.any((entry) => entry == actualValue);
  }
  return false;
}

bool _matchesItemCriteria(Map<String, Object?> criteria, TownItem? item) {
  final itemId = criteria['itemId'];
  if (itemId != null &&
      (item == null || itemId is! String || item.id != itemId)) {
    return false;
  }
  final itemIds = criteria['itemIds'];
  if (itemIds != null &&
      (item == null || itemIds is! List || !itemIds.contains(item.id))) {
    return false;
  }
  final itemKind = criteria['itemKind'];
  if (itemKind != null &&
      (item == null || !_matchesCriterion(itemKind, item.kind.name))) {
    return false;
  }
  final itemLevel = criteria['itemLevel'];
  if (itemLevel != null &&
      (item == null || !_matchesCriterion(itemLevel, item.level.name))) {
    return false;
  }
  final itemArea = criteria['itemArea'];
  if (itemArea != null &&
      (item == null || !_matchesCriterion(itemArea, item.area?.name))) {
    return false;
  }
  final itemSituationId = criteria['itemSituationId'];
  if (itemSituationId != null &&
      (item == null || !_matchesCriterion(itemSituationId, item.situationId))) {
    return false;
  }
  final itemSpeakingTier = criteria['itemSpeakingTier'];
  if (itemSpeakingTier != null &&
      (item == null ||
          !_matchesCriterion(itemSpeakingTier, item.speakingTier.name))) {
    return false;
  }
  final itemTag = criteria['itemTag'];
  if (itemTag != null &&
      (item == null || itemTag is! String || !item.tags.contains(itemTag))) {
    return false;
  }
  final itemTags = criteria['itemTags'];
  if (itemTags != null) {
    if (item == null) return false;
    if (itemTags is String) {
      if (!item.tags.contains(itemTags)) return false;
    } else if (itemTags is List) {
      if (!itemTags.every((t) => t is String && item.tags.contains(t))) {
        return false;
      }
    } else {
      return false;
    }
  }
  final requiredForms = criteria['requiredForms'];
  if (requiredForms != null) {
    if (item == null || requiredForms is! List) return false;
    if (!requiredForms.every(
      (f) => f is String && (item.forms[f]?.trim().isNotEmpty ?? false),
    )) {
      return false;
    }
  }
  return true;
}

/// Deterministically selects the most specific matching [TownDialogueRule] from
/// [pack.dialogueRules] whose cooldown is `<= 0`.
TownDialogueRule? selectDialogueRule({
  required TownPack pack,
  required String event,
  String? speakerId,
  String? buildingId,
  TownTimeBlock? timeBlock,
  NeedArea? needArea,
  TownItem? item,
  CefrLevel? learnerLevel,
  Map<String, int> cooldowns = const {},
}) {
  final effectiveNeedArea = needArea ?? item?.area;
  TownDialogueRule? best;
  var bestScore = -1;

  for (final rule in pack.dialogueRules) {
    if ((cooldowns[rule.id] ?? 0) > 0) continue;

    final criteria = rule.criteria;
    if (criteria.containsKey('event')) {
      if (!_matchesCriterion(criteria['event'], event)) continue;
    } else if (event != 'greet') {
      continue;
    }

    if (criteria.containsKey('speaker') &&
        !_matchesCriterion(criteria['speaker'], speakerId)) {
      continue;
    }
    if (criteria.containsKey('npc') &&
        !_matchesCriterion(criteria['npc'], speakerId)) {
      continue;
    }
    if (criteria.containsKey('building') &&
        !_matchesCriterion(criteria['building'], buildingId)) {
      continue;
    }
    if (criteria.containsKey('place') &&
        !_matchesCriterion(criteria['place'], buildingId)) {
      continue;
    }
    if (criteria.containsKey('timeBlock') &&
        !_matchesCriterion(criteria['timeBlock'], timeBlock?.name)) {
      continue;
    }
    if (criteria.containsKey('need') &&
        !_matchesCriterion(criteria['need'], effectiveNeedArea?.name)) {
      continue;
    }
    if (criteria.containsKey('level') &&
        !_matchesCriterion(criteria['level'], learnerLevel?.name)) {
      continue;
    }
    if (!_matchesItemCriteria(criteria, item)) {
      continue;
    }

    final score = criteria.length;
    if (score > bestScore ||
        (score == bestScore &&
            best != null &&
            rule.id.compareTo(best.id) < 0)) {
      best = rule;
      bestScore = score;
    }
  }

  return best;
}

/// Renders [template] using pack item forms and context values.
String renderDialogueTemplate(
  TownPack pack,
  String template, {
  TownItem? item,
  String? dueWordSlot,
  String? speakerName,
  String? buildingId,
}) {
  final declaredSlot = dueWordSlot?.trim();
  return template.replaceAllMapped(_placeholderRe, (match) {
    final root = match.group(1)!;
    final modifier = match.group(2);
    if (root == 'item' ||
        (declaredSlot != null &&
            declaredSlot.isNotEmpty &&
            root == declaredSlot)) {
      if (item == null) return match.group(0)!;
      if (modifier != null) {
        return item.forms[modifier] ?? item.lemma;
      }
      return item.forms['singular'] ?? item.lemma;
    }
    if (root == 'speaker' || root == 'npc') {
      return speakerName ?? match.group(0)!;
    }
    if (root == 'building' || root == 'place') {
      return buildingId ?? match.group(0)!;
    }
    if (item != null && modifier == null && _implicitItemForms.contains(root)) {
      return item.forms[root] ?? item.lemma;
    }
    if (item != null && modifier != null) {
      return item.forms[modifier] ?? item.lemma;
    }
    return match.group(0)!;
  });
}
