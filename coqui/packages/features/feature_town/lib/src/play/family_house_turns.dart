import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_speech.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/room_script.dart';

T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// Result of matching a spoken utterance against an `elige` slot.
sealed class EligeMatch {
  const EligeMatch();
}

final class EligePicked extends EligeMatch {
  const EligePicked({required this.optionId, required this.gradedCoreId});

  final String optionId;

  /// Non-null only when a form of the picked option's core was actually spoken.
  final String? gradedCoreId;
}

final class EligeMiss extends EligeMatch {
  const EligeMiss();
}

/// Result of matching a spoken utterance against a `plain` slot.
sealed class PlainMatch {
  const PlainMatch();
}

final class PlainCore extends PlainMatch {
  const PlainCore(this.coreItemId);

  final String coreItemId;
}

final class PlainPass extends PlainMatch {
  const PlainPass();
}

final class PlainRedirect extends PlainMatch {
  const PlainRedirect(this.replayLineKey);

  final String replayLineKey;
}

final class PlainMiss extends PlainMatch {
  const PlainMiss();
}

/// Data-driven V4.1 turn-deck planner and utterance matcher.
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
/// All slots, phrases, redirects, pass phrases, and negator forms come from
/// [TownPack.houseTurns] and [TownPack.items].
abstract final class FamilyHouseTurns {
  static final RegExp _unicodeLetter = RegExp(r'\p{L}', unicode: true);

  /// The 30 distinct branch paths through the loop:
  /// Q06.4 (yes/no) × Q09.3 (no, or yes × Q09.6 yes/no) ×
  /// Q12.5 (no, or yes × {GG, GP, PG, PP}).
  static final List<({bool q06, bool q09, bool q09b, bool q12, String? balls})>
  _branchPaths = [
    for (final q06 in [true, false])
      for (final q09 in [true, false])
        for (final q09b in (q09 ? [true, false] : [false]))
          for (final q12 in [true, false])
            for (final balls in (q12 ? ['GG', 'GP', 'PG', 'PP'] : [null]))
              (q06: q06, q09: q09, q09b: q09b, q12: q12, balls: balls),
  ];

  static bool _stepPlaysOnPath(
    FamilyHouseStep step,
    ({bool q06, bool q09, bool q09b, bool q12, String? balls}) path,
  ) => switch (step) {
    FamilyHouseStep.q6DrinkJuice => path.q06,
    FamilyHouseStep.q9TakeGuineo ||
    FamilyHouseStep.q9EatGuineo ||
    FamilyHouseStep.q9AnotherGuineo => path.q09,
    FamilyHouseStep.q9EatSecondGuineo => path.q09 && path.q09b,
    FamilyHouseStep.q12Ball1 || FamilyHouseStep.q12Ball2 => path.q12,
    FamilyHouseStep.q12Ball3 =>
      path.q12 && (path.balls == 'GG' || path.balls == 'PP'),
    FamilyHouseStep.q12SofiaPlays => !path.q12,
    _ => true,
  };

  static final Set<(FamilyHouseStep, FamilyHouseStep)> _adjacentSteps =
      _buildAdjacentSteps();

  static Set<(FamilyHouseStep, FamilyHouseStep)> _buildAdjacentSteps() {
    final out = <(FamilyHouseStep, FamilyHouseStep)>{};
    for (final path in _branchPaths) {
      final seq = [
        for (final s in FamilyHouseStep.values)
          if (_stepPlaysOnPath(s, path)) s,
      ];
      for (var i = 0; i + 1 < seq.length; i++) {
        out.add((seq[i], seq[i + 1]));
        out.add((seq[i + 1], seq[i]));
      }
    }
    return Set.unmodifiable(out);
  }

  /// Looks up the [HouseTurnSlot] owning [step] in [pack], or `null` if [pack]
  /// carries no `houseTurns` or the step is not a slot.
  static HouseTurnSlot? slotForStep(TownPack pack, FamilyHouseStep step) =>
      pack.houseTurns?.slotForStep(step.name);

  /// Looks up a [HouseTurnSlot] by [slotId] in [pack].
  static HouseTurnSlot? slotById(TownPack pack, String slotId) =>
      pack.houseTurns?.slotById(slotId);

  /// Whether a planned [slot] can currently run as a live speaking turn (§2.1).
  static bool isSlotLive(RoomCtx c, FamilyHouseState s, HouseTurnSlot slot) {
    if (!s.firstHouseVisitDone) return false;
    if (!s.lapPlan.contains(slot.id)) return false;
    if (c.isQuietMode || !c.speaksInStories || !c.isSpeechAvailable) {
      return false;
    }
    for (final opt in slot.options) {
      if (!c.openForSpeaking(opt.coreItemId)) return false;
    }
    return true;
  }

  /// Plans up to 4 non-adjacent, distinct-quest slots for the next lap (§2.4).
  ///
  /// Updates [roundServed] in place ONLY when `pending` is empty and `eligible`
  /// is non-empty (starting a new deck round). Never tops up from outside
  /// `pending`. Returns picked slot IDs sorted by loop step order.
  static List<String> planLap({
    required TownPack pack,
    required bool Function(String itemId) openForSpeaking,
    required int Function(String itemId) mouthAttempts,
    required int Function(String itemId) mouthCorrect,
    required Set<String> roundServed,
  }) {
    final turns = pack.houseTurns;
    if (turns == null || turns.slots.isEmpty) return const [];

    final indexed =
        <
          ({HouseTurnSlot slot, FamilyHouseStep step, int stepIndex, int quest})
        >[];
    for (final slot in turns.slots) {
      final step = FamilyHouseStep.fromName(slot.stepName);
      if (step.name != slot.stepName) continue;
      final isEligible =
          slot.options.isNotEmpty &&
          slot.options.every((o) => openForSpeaking(o.coreItemId));
      if (!isEligible) continue;
      indexed.add((
        slot: slot,
        step: step,
        stepIndex: step.index,
        quest: step.questNumber,
      ));
    }
    if (indexed.isEmpty) return const [];

    indexed.sort((a, b) => a.stepIndex.compareTo(b.stepIndex));

    var pending = [
      for (final entry in indexed)
        if (!roundServed.contains(entry.slot.id)) entry,
    ];
    if (pending.isEmpty) {
      roundServed.clear();
      pending = List.of(indexed);
    }

    int minAttempts(HouseTurnSlot slot) {
      var minVal = mouthAttempts(slot.options.first.coreItemId);
      for (var i = 1; i < slot.options.length; i++) {
        final v = mouthAttempts(slot.options[i].coreItemId);
        if (v < minVal) minVal = v;
      }
      return minVal;
    }

    int minCorrect(HouseTurnSlot slot) {
      var minVal = mouthCorrect(slot.options.first.coreItemId);
      for (var i = 1; i < slot.options.length; i++) {
        final v = mouthCorrect(slot.options[i].coreItemId);
        if (v < minVal) minVal = v;
      }
      return minVal;
    }

    pending.sort((a, b) {
      final c1 = minAttempts(a.slot).compareTo(minAttempts(b.slot));
      if (c1 != 0) return c1;
      final c2 = minCorrect(a.slot).compareTo(minCorrect(b.slot));
      if (c2 != 0) return c2;
      return a.stepIndex.compareTo(b.stepIndex);
    });

    final picked =
        <
          ({HouseTurnSlot slot, FamilyHouseStep step, int stepIndex, int quest})
        >[];
    for (final cand in pending) {
      if (picked.length == 4) break;
      final sameQuest = picked.any((p) => p.quest == cand.quest);
      final isAdjacent = picked.any(
        (p) => _adjacentSteps.contains((p.step, cand.step)),
      );
      if (sameQuest || isAdjacent) continue;
      picked.add(cand);
    }

    picked.sort((a, b) => a.stepIndex.compareTo(b.stepIndex));
    return [for (final p in picked) p.slot.id];
  }

  /// Checks whether [transcript] is usable speech (§2.2): must be recognized,
  /// non-empty, and contain at least one Unicode letter.
  static bool isUsableTranscript(
    String transcript, {
    required bool recognized,
  }) {
    if (!recognized) return false;
    final trimmed = transcript.trim();
    if (trimmed.isEmpty) return false;
    return _unicodeLetter.hasMatch(trimmed);
  }

  /// Matches [transcript] against an `elige` [slot] (§2.2 / §5.5 item 4).
  static EligeMatch matchElige(
    TownPack pack,
    HouseTurnSlot slot,
    String transcript,
  ) {
    final yesOpt = _firstWhereOrNull(slot.options, (o) => o.id == 'yes');
    final noOpt = _firstWhereOrNull(slot.options, (o) => o.id == 'no');
    if (yesOpt == null || noOpt == null) return const EligeMiss();

    final norm = pack.language.normalize(transcript).trim();
    if (norm.isEmpty) return const EligeMiss();

    // 1. Build `yesText` copy and strip negated yes-option phrases longest first.
    var yesText = ' $norm ';
    final yesPhrases = [
      for (final raw in yesOpt.phrases)
        if (pack.language.normalize(raw).trim().isNotEmpty)
          pack.language.normalize(raw).trim(),
    ]..sort((a, b) => b.length.compareTo(a.length));

    final negators = _normalizedForms(pack, noOpt.coreItemId)
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final ph in yesPhrases) {
      for (final neg in negators) {
        final pattern = ' $neg $ph ';
        final replacement = ' $neg ';
        var next = yesText.replaceAll(pattern, replacement);
        while (next != yesText) {
          yesText = next;
          next = yesText.replaceAll(pattern, replacement);
        }
      }
    }

    // 2. Check yes option on `yesText` and no option on full normalized `norm`.
    final yesCoreSaid = FamilyHouseSpeech.matchesTranscript(
      pack,
      yesText,
      yesOpt.coreItemId,
    );
    final yesPhraseSaid = yesPhrases.any((ph) => yesText.contains(' $ph '));
    final yesPicked = yesCoreSaid || yesPhraseSaid;

    final fullPadded = ' $norm ';
    final noCoreSaid = FamilyHouseSpeech.matchesTranscript(
      pack,
      norm,
      noOpt.coreItemId,
    );
    final noPhrases = [
      for (final raw in noOpt.phrases)
        if (pack.language.normalize(raw).trim().isNotEmpty)
          pack.language.normalize(raw).trim(),
    ];
    final noPhraseSaid = noPhrases.any((ph) => fullPadded.contains(' $ph '));
    final noPicked = noCoreSaid || noPhraseSaid;

    if (yesPicked == noPicked) return const EligeMiss();
    if (yesPicked) {
      return EligePicked(
        optionId: 'yes',
        gradedCoreId: yesCoreSaid ? yesOpt.coreItemId : null,
      );
    }
    return EligePicked(
      optionId: 'no',
      gradedCoreId: noCoreSaid ? noOpt.coreItemId : null,
    );
  }

  /// Matches [transcript] against a `plain` [slot] (§2.2 / §5.5 item 4).
  static PlainMatch matchPlain(
    TownPack pack,
    HouseTurnSlot slot,
    String transcript,
  ) {
    final plainOpt =
        _firstWhereOrNull(slot.options, (o) => o.id == 'plain') ??
        slot.options.firstOrNull;
    if (plainOpt != null &&
        FamilyHouseSpeech.matchesTranscript(
          pack,
          transcript,
          plainOpt.coreItemId,
        )) {
      return PlainCore(plainOpt.coreItemId);
    }

    final norm = pack.language.normalize(transcript).trim();
    if (norm.isEmpty) return const PlainMiss();
    final padded = ' $norm ';

    for (final raw in slot.passPhrases) {
      final ph = pack.language.normalize(raw).trim();
      if (ph.isNotEmpty && (norm == ph || padded.contains(' $ph '))) {
        return const PlainPass();
      }
    }

    for (final redirect in slot.redirects) {
      for (final raw in redirect.phrases) {
        final ph = pack.language.normalize(raw).trim();
        if (ph.isNotEmpty && (norm == ph || padded.contains(' $ph '))) {
          return PlainRedirect(redirect.replayLineKey);
        }
      }
    }

    return const PlainMiss();
  }

  static List<String> _normalizedForms(TownPack pack, String itemId) {
    final item = pack.items[itemId];
    if (item == null) return const [];
    final forms = <String>{};
    final lemma = pack.language.normalize(item.lemma).trim();
    if (lemma.isNotEmpty) forms.add(lemma);
    for (final e in item.forms.entries) {
      if (e.key == 'gender' || e.key == 'article' || e.key == 'clipId') {
        continue;
      }
      final nf = pack.language.normalize(e.value).trim();
      if (nf.isNotEmpty) forms.add(nf);
    }
    for (final syn in item.synonyms) {
      final ns = pack.language.normalize(syn).trim();
      if (ns.isNotEmpty) forms.add(ns);
    }
    return forms.toList();
  }
}
