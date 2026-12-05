import 'package:coqui_contracts/coqui_contracts.dart';

/// Pure-Dart, language-agnostic shuffled-deck dialogue picker and recent-lines
/// memory for the A1 companion teacher in Town.
///
/// Guarantees:
/// - Never emits the exact same normalized sentence twice in a row.
/// - Never repeats a non-teaching line within the last 3 spoken lines when
///   eligible alternatives exist; non-teaching chatter stays silent (`null`)
///   rather than repeating back-to-back, whereas teaching prompts
///   (`isTeachingLine: true`) may still fall back to the single target-item
///   prompt when no alternate template exists.
/// - Cycles through every eligible variant in a pool before reshuffling via
///   the injected [Rng].
/// - Respects [TownDialogueRule.cooldownTicks] and tracks per-episode
///   [NeedArea] cues so each need episode speaks its cue at most once.
final class TownA1LineDeck {
  TownA1LineDeck({required this.rng});

  static const int _recentLinesCapacity = 12;
  static final RegExp _whitespaceRe = RegExp(r'\s+');

  final Rng rng;
  final Map<String, List<String>> _decks = <String, List<String>>{};
  final List<String> _recentLines = <String>[];
  final Map<String, int> _lastUsedTurnByRuleId = <String, int>{};
  final Set<NeedArea> _spokenNeeds = <NeedArea>{};
  int _turn = 0;

  /// Normalizes [text] for duplicate / recency comparison.
  static String normalizeText(String text) =>
      text.trim().replaceAll(_whitespaceRe, ' ').toLowerCase();

  /// The most recently spoken normalized line, or `null` if none yet.
  String? get lastSpokenNormalized =>
      _recentLines.isEmpty ? null : _recentLines.last;

  /// Unmodifiable view of recent normalized spoken lines (up to 12, oldest to
  /// newest).
  List<String> get recentNormalizedLines => List.unmodifiable(_recentLines);

  /// Clears any [NeedArea] from the spoken-cues set once that need returns to
  /// [NeedSeverity.none] (and for [NeedArea.tired], once [slumpTier] is
  /// [SlumpTier.none]), allowing a future need episode to speak once again.
  void syncActiveNeeds(
    Map<NeedArea, NeedSeverity> areaNeeds, {
    SlumpTier slumpTier = SlumpTier.none,
  }) {
    _spokenNeeds.removeWhere((area) {
      final severity = areaNeeds[area] ?? NeedSeverity.none;
      if (area == NeedArea.tired) {
        return severity == NeedSeverity.none && slumpTier == SlumpTier.none;
      }
      return severity == NeedSeverity.none;
    });
  }

  /// Whether a need cue for [area] has already been spoken in the current need
  /// episode.
  bool hasSpokenNeedCue(NeedArea area) => _spokenNeeds.contains(area);

  /// Marks [area] as having spoken its need cue for the current episode.
  void markNeedCueSpoken(NeedArea area) {
    _spokenNeeds.add(area);
  }

  /// Whether [text] appears in the last 3 spoken lines.
  bool isInRecent3(String text) {
    final norm = normalizeText(text);
    if (norm.isEmpty || _recentLines.isEmpty) return false;
    final start = _recentLines.length > 3 ? _recentLines.length - 3 : 0;
    for (var i = start; i < _recentLines.length; i++) {
      if (_recentLines[i] == norm) return true;
    }
    return false;
  }

  /// Records a spoken line and optionally updates rule cooldown state for
  /// [ruleId].
  void recordSpoken(String text, {String? ruleId}) {
    final norm = normalizeText(text);
    if (norm.isNotEmpty) {
      _recentLines.add(norm);
      if (_recentLines.length > _recentLinesCapacity) {
        _recentLines.removeAt(0);
      }
    }
    _turn++;
    if (ruleId != null && ruleId.isNotEmpty) {
      _lastUsedTurnByRuleId[ruleId] = _turn;
    }
  }

  /// Picks the next [TownDialogueRule] from [candidates] in [poolKey], or
  /// returns `null` when no eligible non-repeating line exists.
  TownDialogueRule? pickRule({
    required String poolKey,
    required List<TownDialogueRule> candidates,
    required bool isTeachingLine,
    String Function(TownDialogueRule rule)? renderText,
    bool recordSelection = true,
  }) {
    if (candidates.isEmpty) return null;

    final seenRuleIds = <String>{};
    final eligible =
        <({TownDialogueRule rule, String rendered, String normalized})>[];
    for (final rule in candidates) {
      if (!seenRuleIds.add(rule.id)) continue;
      final rendered = (renderText != null ? renderText(rule) : rule.template)
          .trim();
      final norm = normalizeText(rendered);
      if (norm.isEmpty) continue;
      if (rule.cooldownTicks > 0) {
        final lastTurn = _lastUsedTurnByRuleId[rule.id];
        if (lastTurn != null && (_turn - lastTurn) < rule.cooldownTicks) {
          continue;
        }
      }
      eligible.add((rule: rule, rendered: rendered, normalized: norm));
    }
    if (eligible.isEmpty) return null;

    // Hard Invariant 1: NEVER repeat the exact same sentence twice in a row.
    final lastSpoken = lastSpokenNormalized;
    final afterLast1 = lastSpoken == null
        ? eligible
        : [
            for (final c in eligible)
              if (c.normalized != lastSpoken) c,
          ];
    if (afterLast1.isEmpty) return null;

    // Hard Invariant 2: NEVER repeat a non-teaching line within the last 3
    // spoken lines when eligible alternatives exist.
    var pool = afterLast1;
    if (!isTeachingLine && _recentLines.isNotEmpty) {
      final start = _recentLines.length > 3 ? _recentLines.length - 3 : 0;
      final recent3 = _recentLines.sublist(start).toSet();
      final avoidRecent3 = [
        for (final c in afterLast1)
          if (!recent3.contains(c.normalized)) c,
      ];
      if (avoidRecent3.isNotEmpty) {
        pool = avoidRecent3;
      }
    }

    // Hard Invariant 3: Shuffled-deck cycling through every eligible variant
    // in the pool before reshuffling.
    final poolById = {for (final c in pool) c.rule.id: c};
    final deck = _decks.putIfAbsent(poolKey, () => <String>[]);

    var chosenIndex = -1;
    for (var i = 0; i < deck.length; i++) {
      if (poolById.containsKey(deck[i])) {
        chosenIndex = i;
        break;
      }
    }
    if (chosenIndex < 0) {
      deck
        ..clear()
        ..addAll(poolById.keys);
      _shuffle(deck);
      chosenIndex = 0;
    }

    final chosenId = deck.removeAt(chosenIndex);
    final picked = poolById[chosenId]!;
    if (recordSelection) {
      recordSpoken(picked.rendered, ruleId: picked.rule.id);
    }
    return picked.rule;
  }

  void _shuffle(List<String> items) {
    for (var i = items.length - 1; i > 0; i--) {
      final raw = (rng.next() * (i + 1)).floor();
      final j = raw < 0 ? 0 : (raw > i ? i : raw);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }
}
