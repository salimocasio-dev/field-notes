import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/src/town_interactions.dart';
import 'package:coqui_world/src/town_slot_renderer.dart';

/// World, speaker, item, and pedagogical context used by [DialogueSelector].
final class DialogueContext {
  DialogueContext({
    this.event,
    this.speaker,
    this.place,
    this.room,
    this.timeBlock,
    this.activeNeed,
    this.recentEvent,
    this.level,
    Map<String, Object?> worldFlags = const {},
    Set<String> itemTags = const {},
    this.item,
    this.promptKind,
    this.count,
    Set<String> dueWordIds = const {},
    this.graded,
  }) : worldFlags = worldFlags.isEmpty
           ? const {}
           : Map.unmodifiable(worldFlags),
       itemTags = itemTags.isEmpty ? const {} : Set.unmodifiable(itemTags),
       dueWordIds = dueWordIds.isEmpty
           ? const {}
           : Set.unmodifiable(dueWordIds);

  final String? event;
  final String? speaker;
  final String? place;
  final String? room;
  final TownTimeBlock? timeBlock;
  final NeedArea? activeNeed;
  final String? recentEvent;
  final CefrLevel? level;
  final Map<String, Object?> worldFlags;
  final Set<String> itemTags;
  final TownItem? item;
  final TownPromptKind? promptKind;
  final int? count;
  final Set<String> dueWordIds;
  final bool? graded;
}

/// Selected dialogue rule along with its computed specificity and rendered line.
final class DialogueSelection {
  const DialogueSelection({
    required this.rule,
    required this.specificity,
    required this.renderedText,
  });

  final TownDialogueRule rule;
  final int specificity;
  final String renderedText;
}

/// L4D2-style rule-based dialogue selector with specificity ranking, anti-repeat
/// cooldowns, deterministic RNG tie-breaking, and max-1-due-word enforcement.
final class DialogueSelector {
  DialogueSelector(this.pack, {Map<String, int> initialCooldowns = const {}}) {
    setCooldowns(initialCooldowns);
  }

  static const Set<String> _metadataCriteriaKeys = {
    'maxDueWords',
    'dueWordCount',
    'dueWordSlots',
    'graded',
    'wordIds',
    'lineWordIds',
  };

  static final RegExp _countRangeRe = RegExp(r'^\s*(-?\d+)\s*-\s*(-?\d+)\s*$');

  final TownPack pack;
  final Map<String, int> _cooldowns = {};
  final Map<TownDialogueRule, bool> _structuralViolationCache =
      Map<TownDialogueRule, bool>.identity();
  Map<String, String>? _lemmaLookup;
  Map<String, String>? _normalizedLookup;

  /// Unmodifiable view of active rule cooldowns (`ruleId -> remainingTicks`).
  Map<String, int> get cooldowns => Map.unmodifiable(_cooldowns);

  int remainingCooldown(String ruleId) => _cooldowns[ruleId] ?? 0;

  bool isOnCooldown(String ruleId) => remainingCooldown(ruleId) > 0;

  /// Replaces tracked cooldowns, keeping only entries with ticks `> 0`.
  void setCooldowns(Map<String, int> cooldowns) {
    _cooldowns
      ..clear()
      ..addEntries(cooldowns.entries.where((entry) => entry.value > 0));
  }

  void clearCooldowns() => _cooldowns.clear();

  /// Decrements all active cooldowns by [ticks], removing entries that hit `<= 0`.
  void tickCooldowns({int ticks = 1}) {
    if (ticks <= 0) return;
    final keys = _cooldowns.keys.toList();
    for (final key in keys) {
      final next = _cooldowns[key]! - ticks;
      if (next > 0) {
        _cooldowns[key] = next;
      } else {
        _cooldowns.remove(key);
      }
    }
  }

  /// Applies [rule]'s `cooldownTicks` if `> 0`.
  void recordSelected(TownDialogueRule rule) {
    if (rule.cooldownTicks > 0) {
      _cooldowns[rule.id] = rule.cooldownTicks;
    }
  }

  /// Selects the most specific eligible rule matching [context], breaking ties
  /// deterministically with [rng] (or lexicographically when `rng == null`).
  TownDialogueRule? select(
    DialogueContext context, {
    Rng? rng,
    bool applyCooldown = true,
    Map<String, int>? cooldownsOverride,
  }) => _selectWithScore(
    context,
    rng: rng,
    applyCooldown: applyCooldown,
    cooldownsOverride: cooldownsOverride,
  )?.rule;

  /// Selects a matching rule and renders its template via [SlotRenderer].
  DialogueSelection? selectAndRender(
    DialogueContext context, {
    Rng? rng,
    bool applyCooldown = true,
    Map<String, int>? cooldownsOverride,
    bool? useMeasure,
    TownItem? verbItem,
    String? speakerName,
    String? playerName,
    String? placeName,
    int? townDay,
    int? money,
    int? price,
    Map<String, String> extraSlots = const {},
  }) {
    final picked = _selectWithScore(
      context,
      rng: rng,
      applyCooldown: applyCooldown,
      cooldownsOverride: cooldownsOverride,
    );
    if (picked == null) return null;

    final rendered = SlotRenderer(pack).render(
      picked.rule.template,
      item: context.item,
      dueWordSlot: picked.rule.dueWordSlot,
      count: context.count,
      useMeasure: useMeasure,
      verbItem: verbItem,
      speakerId: context.speaker,
      speakerName: speakerName,
      playerName: playerName,
      buildingId: context.place,
      placeName: placeName,
      roomId: context.room,
      timeBlock: context.timeBlock,
      townDay: townDay,
      money: money,
      price: price,
      extraSlots: extraSlots,
    );

    return DialogueSelection(
      rule: picked.rule,
      specificity: picked.specificity,
      renderedText: rendered,
    );
  }

  ({TownDialogueRule rule, int specificity})? _selectWithScore(
    DialogueContext context, {
    required Rng? rng,
    required bool applyCooldown,
    required Map<String, int>? cooldownsOverride,
  }) {
    final activeCooldowns = cooldownsOverride ?? _cooldowns;
    Set<String>? canonicalDueWords;

    var bestScore = -1;
    var tied = <TownDialogueRule>[];

    for (final rule in pack.dialogueRules) {
      if ((activeCooldowns[rule.id] ?? 0) > 0) continue;

      final score = _scoreRule(rule, context);
      if (score == null) continue;

      if (_isGradedRule(rule, context)) {
        final violatesStructure = _structuralViolationCache[rule] ??=
            ruleViolatesMaxOneDueWord(rule);
        if (violatesStructure) continue;
        if (context.dueWordIds.isNotEmpty &&
            (rule.criteria.containsKey('wordIds') ||
                rule.criteria.containsKey('lineWordIds'))) {
          canonicalDueWords ??= <String>{
            for (final id in context.dueWordIds)
              if (id.trim().isNotEmpty) _canonicalizeId(id),
          };
          if (_violatesRuntimeDueWordBudget(rule, context, canonicalDueWords)) {
            continue;
          }
        }
      }

      if (score > bestScore) {
        bestScore = score;
        tied = [rule];
      } else if (score == bestScore) {
        tied.add(rule);
      }
    }

    if (tied.isEmpty) return null;

    tied.sort((a, b) => a.id.compareTo(b.id));
    final TownDialogueRule chosen;
    if (tied.length == 1) {
      chosen = tied.first;
    } else if (rng != null) {
      final index = (rng.next() * tied.length).floor().clamp(
        0,
        tied.length - 1,
      );
      chosen = tied[index];
    } else {
      chosen = tied.first;
    }

    if (applyCooldown && cooldownsOverride == null) {
      recordSelected(chosen);
    }

    return (rule: chosen, specificity: bestScore);
  }

  int? _scoreRule(TownDialogueRule rule, DialogueContext context) {
    final criteria = rule.criteria;

    if (criteria.containsKey('event')) {
      if (context.event == null ||
          !_matchesCriterion(criteria['event'], context.event)) {
        return null;
      }
    } else if (context.event != null && context.event != 'greet') {
      if (!criteria.containsKey('promptKind')) {
        return null;
      }
    }

    Set<String>? effectiveTags;
    Set<String> resolveTags() => effectiveTags ??= context.itemTags.isEmpty
        ? (context.item?.tags ?? const <String>{})
        : <String>{...?context.item?.tags, ...context.itemTags};

    var score = 0;
    for (final entry in criteria.entries) {
      final key = entry.key;
      final value = entry.value;
      if (_metadataCriteriaKeys.contains(key)) continue;

      switch (key) {
        case 'event':
          score += 1;
        case 'speaker' || 'npc':
          if (!_matchesCriterion(value, context.speaker)) return null;
          score += 1;
        case 'place' || 'building':
          if (!_matchesCriterion(value, context.place)) return null;
          score += 1;
        case 'room':
          if (!_matchesCriterion(value, context.room)) return null;
          score += 1;
        case 'timeBlock':
          if (!_matchesCriterion(value, context.timeBlock?.name)) return null;
          score += 1;
        case 'activeNeed' || 'need':
          final effectiveNeed =
              (context.activeNeed ?? context.item?.area)?.name;
          if (!_matchesCriterion(value, effectiveNeed)) return null;
          score += 1;
        case 'recentEvent':
          if (!_matchesCriterion(value, context.recentEvent)) return null;
          score += 1;
        case 'level':
          if (!_matchesCriterion(value, context.level?.name)) return null;
          score += 1;
        case 'promptKind':
          if (!_matchesCriterion(value, context.promptKind?.name)) return null;
          score += 1;
        case 'count':
          if (!_matchesCount(value, context.count)) return null;
          score += 1;
        case 'countRange':
          if (!_matchesCountRange(value, context.count)) return null;
          score += 1;
        case 'agreement':
          if (context.count == null) return null;
          final supportsDual = (context.item?.forms['dual'] ?? '')
              .trim()
              .isNotEmpty;
          final tag = SlotRenderer.agreementTagForCount(
            context.count,
            supportsDual: supportsDual,
          );
          if (!_matchesCriterion(value, tag)) return null;
          score += 1;
        case 'itemId':
          if (context.item == null ||
              !_matchesCriterion(value, context.item!.id)) {
            return null;
          }
          score += 1;
        case 'itemIds':
          if (context.item == null ||
              value is! List ||
              !value.contains(context.item!.id)) {
            return null;
          }
          score += 1;
        case 'itemKind':
          if (context.item == null ||
              !_matchesCriterion(value, context.item!.kind.name)) {
            return null;
          }
          score += 1;
        case 'itemLevel':
          if (context.item == null ||
              !_matchesCriterion(value, context.item!.level.name)) {
            return null;
          }
          score += 1;
        case 'itemArea':
          if (context.item == null ||
              !_matchesCriterion(value, context.item!.area?.name)) {
            return null;
          }
          score += 1;
        case 'itemSituationId':
          if (context.item == null ||
              !_matchesCriterion(value, context.item!.situationId)) {
            return null;
          }
          score += 1;
        case 'itemSpeakingTier':
          if (context.item == null ||
              !_matchesCriterion(value, context.item!.speakingTier.name)) {
            return null;
          }
          score += 1;
        case 'itemTag':
          if (value is! String || !resolveTags().contains(value)) return null;
          score += 1;
        case 'itemTags':
          if (value is String) {
            if (!resolveTags().contains(value)) return null;
            score += 1;
          } else if (value is List) {
            final tags = resolveTags();
            if (!value.every((t) => t is String && tags.contains(t))) {
              return null;
            }
            score += value.length;
          } else {
            return null;
          }
        case 'requiredForms':
          if (context.item == null || value is! List) return null;
          if (!value.every(
            (f) =>
                f is String &&
                (context.item!.forms[f]?.trim().isNotEmpty ?? false),
          )) {
            return null;
          }
          score += value.length;
        case 'worldFlags':
          if (value is Map) {
            for (final flagEntry in value.entries) {
              final flagKey = flagEntry.key;
              if (flagKey is! String ||
                  !context.worldFlags.containsKey(flagKey)) {
                return null;
              }
              if (!_matchesFlagValue(
                flagEntry.value,
                context.worldFlags[flagKey],
              )) {
                return null;
              }
            }
            score += value.length;
          } else if (value is List) {
            if (!value.every(
              (flagName) =>
                  flagName is String && context.worldFlags[flagName] == true,
            )) {
              return null;
            }
            score += value.length;
          } else if (value is String) {
            if (context.worldFlags[value] != true) return null;
            score += 1;
          } else {
            return null;
          }
        default:
          if (!context.worldFlags.containsKey(key)) return null;
          if (!_matchesFlagValue(value, context.worldFlags[key])) return null;
          score += 1;
      }
    }

    return score;
  }

  bool _isGradedRule(TownDialogueRule rule, DialogueContext context) {
    return context.graded == true ||
        rule.dueWordSlot != null ||
        rule.criteria['graded'] == true ||
        rule.criteria['dueWordSlots'] != null ||
        rule.criteria['promptKind'] == 'listening' ||
        rule.criteria['promptKind'] == 'speaking' ||
        context.promptKind == TownPromptKind.listening ||
        context.promptKind == TownPromptKind.speaking;
  }

  String _canonicalizeId(String rawWordId) {
    final trimmed = rawWordId.trim();
    if (trimmed.isEmpty) return '';
    if (pack.items.containsKey(trimmed)) return trimmed;

    var lemmaLookup = _lemmaLookup;
    var normalizedLookup = _normalizedLookup;
    if (lemmaLookup == null || normalizedLookup == null) {
      lemmaLookup = <String, String>{};
      normalizedLookup = <String, String>{};
      for (final item in pack.items.values) {
        lemmaLookup.putIfAbsent(item.lemma, () => item.id);
        final normId = pack.language.normalize(item.id).trim();
        if (normId.isNotEmpty) {
          normalizedLookup.putIfAbsent(normId, () => item.id);
        }
        final normLemma = pack.language.normalize(item.lemma).trim();
        if (normLemma.isNotEmpty) {
          normalizedLookup.putIfAbsent(normLemma, () => item.id);
        }
      }
      _lemmaLookup = lemmaLookup;
      _normalizedLookup = normalizedLookup;
    }

    final byLemma = lemmaLookup[trimmed];
    if (byLemma != null) return byLemma;

    final normalized = pack.language.normalize(trimmed).trim();
    if (normalized.isNotEmpty) {
      final byNorm = normalizedLookup[normalized];
      if (byNorm != null) return byNorm;
    }
    return trimmed;
  }

  bool _violatesRuntimeDueWordBudget(
    TownDialogueRule rule,
    DialogueContext context,
    Set<String> canonicalDueWords,
  ) {
    final lineWords = <String>{};

    void addWordList(Object? raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        lineWords.add(_canonicalizeId(raw));
      } else if (raw is List) {
        for (final entry in raw) {
          if (entry is String && entry.trim().isNotEmpty) {
            lineWords.add(_canonicalizeId(entry));
          }
        }
      }
    }

    addWordList(rule.criteria['wordIds']);
    addWordList(rule.criteria['lineWordIds']);

    if (context.item != null &&
        (rule.dueWordSlot != null ||
            _templateReferencesItemPlaceholder(
              rule.template,
              dueWordSlot: rule.dueWordSlot,
            ))) {
      lineWords.add(_canonicalizeId(context.item!.id));
    }

    final overlap = lineWords.intersection(canonicalDueWords);
    return overlap.length > 1;
  }

  bool _templateReferencesItemPlaceholder(
    String template, {
    String? dueWordSlot,
  }) {
    final declaredSlot = dueWordSlot?.trim();
    for (final match in SlotRenderer.placeholderPattern.allMatches(template)) {
      final root = match.group(1)!;
      final modifier = match.group(2);
      if (root == 'item') return true;
      if (declaredSlot != null &&
          declaredSlot.isNotEmpty &&
          root == declaredSlot) {
        return true;
      }
      if (modifier == null && SlotRenderer.implicitItemForms.contains(root)) {
        return true;
      }
    }
    return false;
  }

  bool _matchesCriterion(Object? expected, String? actual) {
    if (actual == null) return false;
    if (expected is String) return expected == actual;
    if (expected is List) {
      return expected.any((entry) => entry is String && entry == actual);
    }
    return false;
  }

  bool _matchesCount(Object? expected, int? actual) {
    if (actual == null) return false;
    if (expected is num) return expected == actual;
    if (expected is String) return int.tryParse(expected.trim()) == actual;
    if (expected is List) {
      return expected.any((entry) => _matchesCount(entry, actual));
    }
    return false;
  }

  bool _matchesCountRange(Object? expected, int? actual) {
    if (actual == null) return false;
    if (expected is String) {
      final m = _countRangeRe.firstMatch(expected);
      if (m == null) return false;
      final min = int.parse(m.group(1)!);
      final max = int.parse(m.group(2)!);
      return actual >= min && actual <= max;
    }
    if (expected is List) {
      if (expected.length == 2 && expected[0] is num && expected[1] is num) {
        return actual >= (expected[0] as num) && actual <= (expected[1] as num);
      }
      return false;
    }
    if (expected is Map) {
      final min = expected['min'];
      final max = expected['max'];
      if (min != null && min is! num) return false;
      if (max != null && max is! num) return false;
      if (min == null && max == null) return false;
      if (min is num && actual < min) return false;
      if (max is num && actual > max) return false;
      return true;
    }
    return false;
  }

  bool _matchesFlagValue(Object? expected, Object? actual) {
    if (expected == null) return actual == null;
    if (actual == null) return false;
    if (expected is List) {
      return expected.any((entry) => _matchesFlagValue(entry, actual));
    }
    if (expected is num && actual is num) return expected == actual;
    if (expected is bool && actual is bool) return expected == actual;
    if (expected is String && actual is String) return expected == actual;
    return expected == actual;
  }
}
