import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_dialogue_selector.dart';
import 'package:coqui_world/src/town_slot_renderer.dart';
import 'package:coqui_world/src/town_speech_matcher.dart';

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

final RegExp _dueSlotDelimiterRe = RegExp(r'[,;|\s]');
final RegExp _dueSlotSplitRe = RegExp(r'[,;|\s]+');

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

({String message, List<String> dueWordIds})? _findRuleDueWordViolation(
  TownDialogueRule rule,
) {
  final rawSlot = rule.dueWordSlot;
  if (rawSlot != null && _dueSlotDelimiterRe.hasMatch(rawSlot.trim())) {
    final parts = rawSlot
        .trim()
        .split(_dueSlotSplitRe)
        .where((p) => p.isNotEmpty)
        .toList();
    final ids = parts.isNotEmpty ? parts : [rawSlot.trim()];
    return (
      message:
          'Graded interaction may hold at most 1 due word (${rule.id}): '
          '${ids.join(', ')}',
      dueWordIds: ids,
    );
  }

  final maxDue = rule.criteria['maxDueWords'];
  final dueCount = rule.criteria['dueWordCount'];
  if ((maxDue is num && maxDue > 1) || (dueCount is num && dueCount > 1)) {
    return (
      message: 'Graded interaction may hold at most 1 due word (${rule.id})',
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

  for (final match in SlotRenderer.placeholderPattern.allMatches(
    rule.template,
  )) {
    final root = match.group(1)!;
    final modifier = match.group(2);
    if (SlotRenderer.contextSlots.contains(root)) continue;
    if (root == 'verb' || root == 'agree') continue;
    if (modifier == null && SlotRenderer.implicitItemForms.contains(root)) {
      continue;
    }
    distinctSlots.add(root);
  }

  if (distinctSlots.length > 1) {
    final unique = distinctSlots.toList()..sort();
    return (
      message:
          'Graded interaction may hold at most 1 due word (${rule.id}): '
          '${unique.join(', ')}',
      dueWordIds: unique,
    );
  }

  return null;
}

/// Returns `true` when [rule] declares or binds more than one due word slot.
bool ruleViolatesMaxOneDueWord(TownDialogueRule rule) =>
    _findRuleDueWordViolation(rule) != null;

/// Validates that [rule] never declares or binds more than one due word slot.
void assertRuleMaxOneDueWord(TownDialogueRule rule) {
  final violation = _findRuleDueWordViolation(rule);
  if (violation != null) {
    throw TownDueWordGuardError(
      violation.message,
      dueWordIds: violation.dueWordIds,
    );
  }
}

final Map<String, String> _cachedProgressKeysByLemma = <String, String>{};

/// Returns the canonical saved progress key for [item], cached by lemma so
/// tight per-item loops avoid re-running whitespace regexes and lowercasing.
String cachedItemProgressKey(TownItem item) {
  final lemma = item.lemma;
  final cached = _cachedProgressKeysByLemma[lemma];
  if (cached != null) return cached;
  final computed = item.progressKey;
  if (_cachedProgressKeysByLemma.length < 4096) {
    _cachedProgressKeysByLemma[lemma] = computed;
  }
  return computed;
}

/// Resolves a pack item ID or a saved word to its progress key.
/// Unknown words keep their original spelling.
String canonicalProgressKey(
  ProgressStore progress,
  TownPack pack,
  String wordId,
) {
  final item = pack.items[wordId];
  if (item != null) return cachedItemProgressKey(item);
  return progress.addedWord(wordId)?.key ?? wordId;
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
  final key = canonicalProgressKey(progress, pack, wordId);

  if (skill != null) return progress.due(skill, at: atMs).contains(key);

  return progress.due(Skill.ear, at: atMs).contains(key) ||
      progress.due(Skill.mouth, at: atMs).contains(key) ||
      (progress is TownProgressStore &&
          progress.due(Skill.read, at: atMs).contains(key));
}

/// Resolves [rawWordId] to its canonical [TownItem.id] in [pack] if known.
String canonicalItemId(TownPack pack, String rawWordId) {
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

/// Resolves a dialogue word to a due key. Saved-word identity takes precedence
/// over fuzzy pack aliases so accents still distinguish separate records.
String dialogueDueWordKey(
  TownPack pack,
  String wordId, {
  ProgressStore? progress,
}) {
  final directItem = pack.items[wordId];
  if (directItem != null) return cachedItemProgressKey(directItem);
  final added = progress?.addedWord(wordId);
  if (added != null) return added.key;
  final id = canonicalItemId(pack, wordId);
  final item = pack.items[id];
  return item == null ? id : cachedItemProgressKey(item);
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

  String dueWordKey(String id) =>
      dialogueDueWordKey(pack, id, progress: progress);

  final conflicting = <String>{};
  for (final id in dueWordIds) {
    if (id.trim().isNotEmpty) conflicting.add(dueWordKey(id));
  }
  if (targetWordId != null && targetWordId.trim().isNotEmpty) {
    conflicting.add(dueWordKey(targetWordId));
  }

  if (lineWordIds.any((w) => w.trim().isNotEmpty)) {
    final earDue = progress.due(Skill.ear, at: atMs).toSet();
    final mouthDue = progress.due(Skill.mouth, at: atMs).toSet();
    final readDue = progress is TownProgressStore
        ? progress.due(Skill.read, at: atMs).toSet()
        : const <String>{};

    for (final rawWordId in lineWordIds) {
      if (rawWordId.trim().isEmpty) continue;
      final key = dueWordKey(rawWordId);
      if (earDue.contains(key) ||
          mouthDue.contains(key) ||
          readDue.contains(key)) {
        conflicting.add(key);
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
  bool Function(TownItem item)? isItemAllowed,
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

  final allowedP1 = <String>[];
  final allowedP2 = <String>[];
  final disallowedP1 = <String>[];
  final disallowedP2 = <String>[];
  for (final id in roomItemIds) {
    final item = pack.items[id]!;
    final allowed = isItemAllowed == null || isItemAllowed(item);
    if (sharesAreaOrTag(item)) {
      (allowed ? allowedP1 : disallowedP1).add(id);
    } else {
      (allowed ? allowedP2 : disallowedP2).add(id);
    }
  }

  final neededDistractors = targetCount - 1;
  final allowedP3 = <String>[];
  final allowedP4 = <String>[];
  final disallowedP3 = <String>[];
  final disallowedP4 = <String>[];
  if (allowedP1.length + allowedP2.length < neededDistractors) {
    for (final entry in pack.items.entries) {
      final id = entry.key;
      if (id == targetWordId || roomItemIds.contains(id)) continue;
      final allowed = isItemAllowed == null || isItemAllowed(entry.value);
      if (sharesAreaOrTag(entry.value)) {
        (allowed ? allowedP3 : disallowedP3).add(id);
      } else {
        (allowed ? allowedP4 : disallowedP4).add(id);
      }
    }
  }

  final distractors = <String>[];
  for (final bucket in [
    allowedP1,
    allowedP2,
    allowedP3,
    allowedP4,
    disallowedP1,
    disallowedP2,
    disallowedP3,
    disallowedP4,
  ]) {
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

/// Deterministically selects the most specific matching [TownDialogueRule] from
/// [pack.dialogueRules] whose cooldown is `<= 0`.
TownDialogueRule? selectDialogueRule({
  required TownPack pack,
  required String event,
  String? speakerId,
  String? buildingId,
  String? placeId,
  String? roomId,
  TownTimeBlock? timeBlock,
  NeedArea? needArea,
  NeedArea? activeNeed,
  String? recentEvent,
  TownItem? item,
  CefrLevel? learnerLevel,
  TownPromptKind? promptKind,
  int? count,
  Set<String> itemTags = const {},
  Map<String, Object?> worldFlags = const {},
  Set<String> dueWordIds = const {},
  bool? graded,
  Map<String, int> cooldowns = const {},
  Rng? rng,
}) => DialogueSelector(pack, initialCooldowns: cooldowns).select(
  DialogueContext(
    event: event,
    speaker: speakerId,
    place: placeId ?? buildingId,
    room: roomId,
    timeBlock: timeBlock,
    activeNeed: activeNeed ?? needArea,
    recentEvent: recentEvent,
    level: learnerLevel,
    worldFlags: worldFlags,
    itemTags: itemTags,
    item: item,
    promptKind: promptKind,
    count: count,
    dueWordIds: dueWordIds,
    graded: graded,
  ),
  rng: rng,
  applyCooldown: false,
);

/// Renders [template] using pack item forms and context values.
String renderDialogueTemplate(
  TownPack pack,
  String template, {
  TownItem? item,
  String? dueWordSlot,
  int? count,
  bool? useMeasure,
  TownItem? verbItem,
  String? speakerId,
  String? speakerName,
  String? playerName,
  String? buildingId,
  String? placeName,
  String? roomId,
  TownTimeBlock? timeBlock,
  int? townDay,
  int? money,
  int? price,
  Map<String, String> extraSlots = const {},
}) => SlotRenderer(pack).render(
  template,
  item: item,
  dueWordSlot: dueWordSlot,
  count: count,
  useMeasure: useMeasure,
  verbItem: verbItem,
  speakerId: speakerId,
  speakerName: speakerName,
  playerName: playerName,
  buildingId: buildingId,
  placeName: placeName,
  roomId: roomId,
  timeBlock: timeBlock,
  townDay: townDay,
  money: money,
  price: price,
  extraSlots: extraSlots,
);
