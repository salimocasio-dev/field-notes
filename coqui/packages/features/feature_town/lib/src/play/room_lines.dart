import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';

/// Which lines can be spoken: recorded clips, stage-length filters, and the
/// shared deck pick for scored rule pools.
abstract final class RoomLines {
  static final Expando<Map<String, bool>> _manifestRecordedCache =
      Expando<Map<String, bool>>('townPackManifestRecorded');
  static final RegExp _trailingIntRe = RegExp(r'(\d+)$');
  static final RegExp _whitespaceRe = RegExp(r'\s+');

  static Map<String, bool> _packManifestRecordedMap(TownPack pack) {
    final cached = _manifestRecordedCache[pack];
    if (cached != null) return cached;
    final map = <String, bool>{};
    try {
      final rawManifest = (pack as dynamic).audioManifest;
      if (rawManifest is Map) {
        for (final entry in rawManifest.entries) {
          final key = entry.key.toString().trim();
          if (key.isEmpty) continue;
          final val = entry.value;
          var recorded = false;
          if (val is Map) {
            final meta = val['metadata'];
            if (meta is Map) {
              recorded = meta['recorded'] == true;
            } else {
              recorded = val['recorded'] == true;
            }
          } else if (val != null) {
            try {
              final meta = (val as dynamic).metadata;
              if (meta is Map) {
                recorded = meta['recorded'] == true;
              }
            } on NoSuchMethodError catch (_) {}
          }
          map[key] = recorded;
        }
      }
    } on NoSuchMethodError catch (_) {
      // TownPack implementation does not expose audioManifest yet.
    }
    _manifestRecordedCache[pack] = map;
    return map;
  }

  /// Returns all clip IDs in [pack]'s `audioManifest` whose
  /// `metadata['recorded']` is not `true`.
  static Set<String> unrecordedManifestClipIds(TownPack pack) => {
    for (final entry in _packManifestRecordedMap(pack).entries)
      if (!entry.value) entry.key,
  };

  /// Returns `true` when [clipId] is non-empty, not in [unrecordedClipIds],
  /// and marked recorded in [recordedClipIds] or [pack]'s manifest when
  /// available.
  static bool isClipRecorded(
    TownPack pack,
    String? clipId, {
    Set<String>? unrecordedClipIds,
    Set<String>? recordedClipIds,
  }) {
    if (clipId == null || clipId.trim().isEmpty) return false;
    final trimmed = clipId.trim();
    if (unrecordedClipIds != null && unrecordedClipIds.contains(trimmed)) {
      return false;
    }
    if (recordedClipIds != null) {
      return recordedClipIds.contains(trimmed);
    }
    final manifestMap = _packManifestRecordedMap(pack);
    if (manifestMap.isNotEmpty) {
      return manifestMap[trimmed] == true;
    }
    return true;
  }

  /// Language-agnostic spoken display label for [item], combining its
  /// `article` and `singular` form when both exist.
  static String spokenItemLabel(TownItem item) {
    final article = nonEmpty(item.forms['article']);
    final singular = nonEmpty(item.forms['singular']);
    if (article != null && singular != null) {
      if (singular.toLowerCase().startsWith('${article.toLowerCase()} ')) {
        return singular;
      }
      return '$article $singular';
    }
    return singular ?? item.lemma;
  }

  /// Resolves the preferred playable clip ID from [ruleClipId] and [item],
  /// favoring recorded clips over unrecorded ones.
  static String? preferredClipId(
    TownPack pack, {
    String? ruleClipId,
    TownItem? item,
    Set<String>? unrecordedClipIds,
  }) {
    final trimmedRule = nonEmpty(ruleClipId);
    final trimmedItem = nonEmpty(item?.forms['clipId']);
    if (isClipRecorded(
      pack,
      trimmedRule,
      unrecordedClipIds: unrecordedClipIds,
    )) {
      return trimmedRule;
    }
    if (isClipRecorded(
      pack,
      trimmedItem,
      unrecordedClipIds: unrecordedClipIds,
    )) {
      return trimmedItem;
    }
    return trimmedRule ?? trimmedItem;
  }

  static int? _parseStageOrder(Object? raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) {
      final trimmed = raw.trim();
      final direct = int.tryParse(trimmed);
      if (direct != null) return direct;
      final match = _trailingIntRe.firstMatch(trimmed);
      if (match != null) {
        final oneBased = int.parse(match.group(1)!);
        return oneBased > 0 ? oneBased - 1 : 0;
      }
    }
    return null;
  }

  static int _wordCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(_whitespaceRe).where((w) => w.isNotEmpty).length;
  }

  /// Filters [rules] for stage-appropriate length: at A1-1 / A1-2
  /// (`activeStageOrder <= 1`), skips future-stage `a1Stage` rules and prefers
  /// short toddler lines (`<= toddlerMaxWords`), falling back to shortest-first
  /// when no candidate is short enough.
  static List<TownDialogueRule> filterForStageLength(
    List<TownDialogueRule> rules, {
    required int activeStageOrder,
    int toddlerMaxWords = 6,
  }) {
    if (rules.isEmpty) return const [];
    if (activeStageOrder >= 2) {
      return [
        for (final r in rules)
          if ((_parseStageOrder(r.criteria['a1Stage']) ?? 0) <=
              activeStageOrder)
            r,
      ];
    }
    final stageFiltered = <TownDialogueRule>[];
    for (final r in rules) {
      final ruleStage = _parseStageOrder(r.criteria['a1Stage']);
      if (ruleStage != null && ruleStage > activeStageOrder) continue;
      stageFiltered.add(r);
    }
    final base = stageFiltered.isNotEmpty ? stageFiltered : rules;
    final shortOnes = [
      for (final r in base)
        if (_wordCount(r.template) <= toddlerMaxWords) r,
    ];
    if (shortOnes.isNotEmpty) return shortOnes;
    final sorted = List<TownDialogueRule>.of(
      base,
    )..sort((a, b) => _wordCount(a.template).compareTo(_wordCount(b.template)));
    return sorted;
  }

  /// The shared pick for a scored rule pool: lines with a clip come first,
  /// then the stage-length filter, then [lineDeck]. Without a deck, the first
  /// highest score of all [matches] wins.
  static TownDialogueRule? pickScored(
    List<({TownDialogueRule rule, int score, bool hasClip})> matches, {
    required String poolKey,
    TownA1LineDeck? lineDeck,
    int? activeStageOrder,
  }) {
    if (matches.isEmpty) return null;
    final clipped = [
      for (final m in matches)
        if (m.hasClip) m,
    ];
    var pool = [
      for (final m in (clipped.isNotEmpty ? clipped : matches)) m.rule,
    ];
    if (activeStageOrder != null) {
      pool = filterForStageLength(pool, activeStageOrder: activeStageOrder);
    }
    if (pool.isEmpty) return null;
    if (lineDeck != null) {
      return lineDeck.pickRule(
        poolKey: poolKey,
        candidates: pool,
        isTeachingLine: false,
      );
    }
    var best = matches.first;
    for (final m in matches.skip(1)) {
      if (m.score > best.score) best = m;
    }
    return best.rule;
  }

  /// Whether a rule's [criteria] name [speaker], by speaker id first and by
  /// role otherwise; a rule naming neither does not match.
  static bool matchesSpeakerOrRole(
    Map<String, Object?> criteria,
    TownNpc speaker,
  ) {
    final ruleSpeaker = criteria['speaker'];
    final ruleRole = criteria['role'];
    if (ruleSpeaker is String && ruleSpeaker.isNotEmpty) {
      return ruleSpeaker == speaker.id;
    }
    if (ruleRole is String && ruleRole.isNotEmpty) {
      return ruleRole == speaker.role;
    }
    return false;
  }

  /// The [CefrLevel] named by [raw] (any case), or `null` when unknown.
  static CefrLevel? parseLevel(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final level in CefrLevel.values) {
      if (level.name == norm) return level;
    }
    return null;
  }

  /// [value] trimmed, or `null` when it is `null` or blank.
  static String? nonEmpty(String? value) =>
      value != null && value.trim().isNotEmpty ? value.trim() : null;
}
