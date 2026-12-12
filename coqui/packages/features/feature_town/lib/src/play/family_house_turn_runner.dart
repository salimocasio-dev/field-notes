import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turns.dart';
import 'package:feature_town/src/play/room_script.dart';

T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// Slot-level narrative wiring and outcome handler for V4.1 speaking turns.
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
final class _SlotNarrative {
  const _SlotNarrative({
    required this.speakerId,
    required this.listenerId,
    this.metAtLive = false,
    this.autoStep = false,
    this.leadIn = const [],
    this.followUp = const [],
  });

  final String speakerId;
  final String listenerId;
  final bool metAtLive;
  final bool autoStep;
  final List<({String beatKey, String speakerId, List<String> heard})> leadIn;
  final List<({String beatKey, String speakerId, List<String> heard})> followUp;
}

/// Runs V4.1 listening-first, live `plain`, and live/silent `elige` turns
/// uniformly against [HouseTurnSlot] data and the §2.2 write matrix.
abstract final class FamilyHouseTurnRunner {
  static const Map<FamilyHouseStep, String> _eligePromptBeats = {
    FamilyHouseStep.q6JuiceOffer: 'q06_4_u1',
    FamilyHouseStep.q9HungryChoice: 'q09_3_u1',
    FamilyHouseStep.q9AnotherGuineo: 'q09_6_u1',
    FamilyHouseStep.q12WantPlay: 'q12_5_u1',
  };

  static bool isChoice(FamilyHouseStep step) =>
      _eligePromptBeats.containsKey(step);
  static bool isQuestion(FamilyHouseStep step, String key) =>
      _eligePromptBeats[step] == key;

  static List<String> _modelHeardTokens(String slotId, String optionId) =>
      switch ((slotId, optionId)) {
        ('S02', 'plain') => const ['phrase_thank_you'],
        ('S05', 'yes') => const ['phrase_please'],
        ('S05', 'no') => const ['phrase_thank_you'],
        ('S11', 'yes') => const ['verb_want_1sg'],
        ('S11', 'no') => const ['phrase_thank_you'],
        _ => const [],
      };

  static const Map<FamilyHouseStep, _SlotNarrative> _narratives = {
    FamilyHouseStep.q1MeetAbuela: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      followUp: [
        (
          beatKey: 'q01_3_u2',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
        (
          beatKey: 'q01_3_u3',
          speakerId: FamilyHouseBeats.companionMamaId,
          heard: [],
        ),
        (
          beatKey: 'q01_3_u4',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q2HowAreYou: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      metAtLive: true,
      autoStep: true,
      leadIn: [
        (
          beatKey: 'q02_1_u1',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: ['phrase_how_are_you'],
        ),
      ],
      followUp: [
        (
          beatKey: 'q02_1_u3',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q5WaterSmall: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      followUp: [],
    ),
    FamilyHouseStep.q6AskWater: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      metAtLive: true,
      autoStep: true,
      leadIn: [
        (
          beatKey: 'q06_2_u1',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
      ],
      followUp: [
        (
          beatKey: 'q06_2_u3',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q6JuiceOffer: _SlotNarrative(
      speakerId: FamilyHouseBeats.guestAbuelaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      autoStep: true,
    ),
    FamilyHouseStep.q7Goodbye: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      leadIn: [
        (
          beatKey: 'q07_3_u1',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
      ],
      followUp: [
        (
          beatKey: 'q07_3_u3',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q8GreetPapi: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestPapaId,
      followUp: [
        (
          beatKey: 'q08_3_u3',
          speakerId: FamilyHouseBeats.guestPapaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q9HungryChoice: _SlotNarrative(
      speakerId: FamilyHouseBeats.guestAbuelaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      autoStep: true,
    ),
    FamilyHouseStep.q10GivePapaGuineo: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestPapaId,
      followUp: [
        (
          beatKey: 'q10_2_u4',
          speakerId: FamilyHouseBeats.guestPapaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q12MeetSofia: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestHermanaId,
      followUp: [
        (
          beatKey: 'q12_3_u3',
          speakerId: FamilyHouseBeats.guestHermanaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q12WantPlay: _SlotNarrative(
      speakerId: FamilyHouseBeats.guestHermanaId,
      listenerId: FamilyHouseBeats.guestHermanaId,
      autoStep: true,
    ),
    FamilyHouseStep.q12Goodbye: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestHermanaId,
      leadIn: [
        (
          beatKey: 'q12_10_u1',
          speakerId: FamilyHouseBeats.guestHermanaId,
          heard: [],
        ),
      ],
      followUp: [
        (
          beatKey: 'q12_10_u3',
          speakerId: FamilyHouseBeats.guestHermanaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q13TakeEat: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      followUp: [
        (
          beatKey: 'q13_4_u3',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: ['phrase_youre_welcome'],
        ),
        (
          beatKey: 'q13_4_u4',
          speakerId: FamilyHouseBeats.companionMamaId,
          heard: [],
        ),
      ],
    ),
    FamilyHouseStep.q14HelloAbuela: _SlotNarrative(
      speakerId: FamilyHouseBeats.companionMamaId,
      listenerId: FamilyHouseBeats.guestAbuelaId,
      metAtLive: true,
      autoStep: true,
      leadIn: [
        (
          beatKey: 'q14_5_u1',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: ['phrase_hello'],
        ),
        (
          beatKey: 'q14_5_u2',
          speakerId: FamilyHouseBeats.companionMamaId,
          heard: [],
        ),
      ],
      followUp: [
        (
          beatKey: 'q14_5_u4',
          speakerId: FamilyHouseBeats.guestAbuelaId,
          heard: ['adv_well'],
        ),
      ],
    ),
  };

  /// Whether [step] is an `auto` plain slot (`Q02.1`, `Q06.2`, `Q14.5`).
  static bool isAutoPlainSlot(FamilyHouseStep step) =>
      step == FamilyHouseStep.q2HowAreYou ||
      step == FamilyHouseStep.q6AskWater ||
      step == FamilyHouseStep.q14HelloAbuela;

  /// Listener NPC ID for [step] when [step] is a V4.1 speaking slot.
  static String? listenerSpeakerIdForStep(FamilyHouseStep step) =>
      _narratives[step]?.listenerId;

  /// Records the chosen `elige` option's model key in `usedClipIds` when played.
  static void recordEligeOptionUsed(
    TownPack pack,
    FamilyHouseState s,
    FamilyHouseStep step,
    String optionId,
  ) {
    final slot = FamilyHouseTurns.slotForStep(pack, step);
    final key = slot?.modelLineKeys[optionId];
    if (key != null && key.isNotEmpty) {
      s.usedClipIds.add(key);
    }
  }

  /// Resolves a dialogue beat key (gendered when pack provides `_boy`/`_girl`).
  static String lineKeyForSex(RoomCtx c, String baseKey) {
    final suffixed = c.learnerSex == CharacterSex.female
        ? '${baseKey}_girl'
        : '${baseKey}_boy';
    return c.hasLine(suffixed) ? suffixed : baseKey;
  }

  /// Speaks [baseKey] resolved for [c.learnerSex] with [speakerId].
  static void sayLine(
    RoomCtx c,
    String baseKey,
    String speakerId, {
    bool asksForAction = false,
    bool recordOnComplete = true,
  }) {
    final key = lineKeyForSex(c, baseKey);
    if (!c.hasLine(key)) return;
    c.say(
      key,
      speakerId: speakerId,
      asksForAction: asksForAction,
      recordOnComplete: recordOnComplete,
    );
  }

  /// Starts a `plain` slot turn (either after lead-in or directly).
  ///
  /// Returns `true` if a live speaking turn was started and awaits speech;
  /// `false` if non-live (`P0`) lines were queued (ending at follow-up).
  static bool startPlainSlot(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    FamilyHouseStep step, {
    bool playLeadIn = true,
    String? afterLineKey,
  }) {
    final slot = FamilyHouseTurns.slotForStep(pack, step);
    final info = _narratives[step];
    if (slot == null || info == null) return false;
    final opt =
        _firstWhereOrNull(slot.options, (o) => o.id == 'plain') ??
        slot.options.firstOrNull;
    final modelKey = slot.modelLineKeys['plain'];
    if (opt == null || modelKey == null) return false;

    s.usedClipIds.add(modelKey);
    if (s.lapPlan.contains(slot.id)) {
      s.lapServed.add(slot.id);
      s.roundServed.add(slot.id);
    }
    String? queuedLeadInKey;
    if (playLeadIn) {
      for (final line in info.leadIn) {
        for (final w in line.heard) {
          c.heardInLine(w);
        }
        if (c.hasLine(lineKeyForSex(c, line.beatKey))) {
          queuedLeadInKey = line.beatKey;
        }
        sayLine(c, line.beatKey, line.speakerId);
      }
    }

    final live = FamilyHouseTurns.isSlotLive(c, s, slot);
    if (!live) {
      s.turnActive = false;
      s.turnModelPlaying = false;
      s.turnAwaitingAutoReply = false;
      s.modelHeardWritten = false;
      s.p3bFallbackPending = false;
      s.pendingMicOpenLineKey = null;
      sayLine(c, modelKey, info.speakerId);
      for (final line in info.followUp) {
        for (final w in line.heard) {
          c.heardInLine(w);
        }
        sayLine(
          c,
          line.beatKey,
          line.speakerId,
          asksForAction: line.beatKey == 'q12_3_u3',
        );
      }
      if (step == FamilyHouseStep.q13TakeEat) {
        s.q13PostEatLinesPending = true;
      }
      return false;
    }

    s.turnActive = true;
    s.turnMissCount = 0;
    s.turnRedirectUsed = false;
    s.modelHeardWritten = false;
    s.p3bFallbackPending = false;
    s.q13PostEatLinesPending = false;
    s.pendingMicOpenLineKey = null;

    final pendingKey =
        queuedLeadInKey ??
        (afterLineKey != null && c.hasLine(lineKeyForSex(c, afterLineKey))
            ? afterLineKey
            : null);

    if (c.mouthAttempts(opt.coreItemId) == 0) {
      s.turnModelPlaying = true;
      s.turnAwaitingAutoReply = true;
      sayLine(c, modelKey, info.speakerId);
      sayLine(
        c,
        FamilyHouseBeats.ahoraTuBeatKey,
        FamilyHouseBeats.companionMamaId,
        asksForAction: true,
        recordOnComplete: false,
      );
    } else if (pendingKey != null) {
      s.turnModelPlaying = true;
      s.turnAwaitingAutoReply = true;
      s.pendingMicOpenLineKey = pendingKey;
    } else {
      s.turnModelPlaying = false;
      s.turnAwaitingAutoReply = false;
      s.pendingMicOpenLineKey = null;
    }
    return true;
  }

  /// Starts an `elige` slot turn (`S05`, `S08`, `S11`), optionally live.
  static void startEligeSlot(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    FamilyHouseStep step, {
    required String promptBeatKey,
  }) {
    final slot = FamilyHouseTurns.slotForStep(pack, step);
    final speaker =
        _narratives[step]?.speakerId ?? FamilyHouseBeats.guestAbuelaId;
    if (slot != null && s.lapPlan.contains(slot.id)) {
      s.lapServed.add(slot.id);
      s.roundServed.add(slot.id);
    }
    final live = slot != null && FamilyHouseTurns.isSlotLive(c, s, slot);

    s.turnMissCount = 0;
    s.turnRedirectUsed = false;
    s.modelHeardWritten = false;
    s.p3bFallbackPending = false;
    s.turnAwaitingAutoReply = false;
    s.pendingMicOpenLineKey = null;
    if (live) {
      s.usedClipIds.add(promptBeatKey);
      s.turnActive = true;
      s.turnModelPlaying = true;
    } else {
      s.turnActive = false;
      s.turnModelPlaying = false;
    }
    sayLine(c, promptBeatKey, speaker, asksForAction: true);
  }

  /// Handles a 9s / 10s free-wait timeout on a live turn or `elige` prompt (§2.2).
  ///
  /// Returns `true` if handled within the turn; `false` if Q00's 2nd timeout
  /// ended the tutorial and the caller should advance to Q01.1.
  static bool handleTurnIdleTimeout(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
  ) {
    if (s.step == FamilyHouseStep.q0SayMami && s.turnActive) {
      if (s.q00Strikes == 0) {
        s.q00Strikes = 1;
        s.turnMissCount = 1;
        s.turnModelPlaying = true;
        sayLine(
          c,
          'q00_1_h1',
          FamilyHouseBeats.companionMamaId,
          asksForAction: true,
          recordOnComplete: false,
        );
        return true;
      }
      s.turnActive = false;
      s.turnModelPlaying = false;
      s.q00MicTutorialStarted = false;
      sayLine(
        c,
        'q00_1_h2',
        FamilyHouseBeats.companionMamaId,
        recordOnComplete: false,
      );
      c.playNeutralTone();
      return false;
    }

    final eligePrompt = _eligePromptBeats[s.step];
    if (eligePrompt != null && !s.q06DeclineWalkPending) {
      final speaker = s.step == FamilyHouseStep.q12WantPlay
          ? FamilyHouseBeats.guestHermanaId
          : FamilyHouseBeats.guestAbuelaId;
      if (s.turnActive) s.turnModelPlaying = true;
      sayLine(
        c,
        eligePrompt,
        speaker,
        asksForAction: true,
        recordOnComplete: false,
      );
      return true;
    }

    if (s.turnActive) {
      s.turnModelPlaying = true;
      sayLine(
        c,
        FamilyHouseBeats.ahoraTuBeatKey,
        FamilyHouseBeats.companionMamaId,
        asksForAction: true,
        recordOnComplete: false,
      );
      return true;
    }
    return false;
  }

  /// Records SRS writes for a completed slot model beat (`P0`, `P1`, `P3a`, `P3b`).
  ///
  /// Returns `true` if [lineKey] matched a slot model beat.
  static bool handleModelBeatCompleted(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String lineKey, {
    required bool recordWrites,
    void Function(FamilyHouseStep step)? onPlainFinished,
  }) {
    if (lineKey == FamilyHouseBeats.ahoraTuBeatKey ||
        lineKey == lineKeyForSex(c, FamilyHouseBeats.ahoraTuBeatKey)) {
      s.turnModelPlaying = false;
      s.turnAwaitingAutoReply = false;
      return true;
    }

    if (s.turnActive &&
        s.turnModelPlaying &&
        s.pendingMicOpenLineKey != null &&
        (lineKey == s.pendingMicOpenLineKey ||
            lineKey == lineKeyForSex(c, s.pendingMicOpenLineKey!))) {
      s.turnModelPlaying = false;
      s.turnAwaitingAutoReply = false;
      s.pendingMicOpenLineKey = null;
      return true;
    }

    final eligePrompt = _eligePromptBeats[s.step];
    if (eligePrompt != null &&
        s.turnActive &&
        s.turnModelPlaying &&
        (lineKey == eligePrompt || lineKey == lineKeyForSex(c, eligePrompt))) {
      s.turnModelPlaying = false;
      return true;
    }

    final slot =
        FamilyHouseTurns.slotForStep(pack, s.step) ??
        _firstWhereOrNull(
          pack.houseTurns?.slots ?? const [],
          (sl) => sl.modelLineKeys.values.any(
            (mk) => mk == lineKey || lineKeyForSex(c, mk) == lineKey,
          ),
        );
    if (slot == null) return false;
    final slotStep = FamilyHouseStep.fromName(slot.stepName);
    final info = _narratives[slotStep];
    if (info == null) return false;

    for (final entry in slot.modelLineKeys.entries) {
      if (lineKeyForSex(c, entry.value) != lineKey && entry.value != lineKey) {
        continue;
      }
      final wasP3bFallback = s.p3bFallbackPending;
      if (!recordWrites) {
        if (wasP3bFallback) {
          s.p3bFallbackPending = false;
          if (info.followUp.isEmpty) {
            onPlainFinished?.call(slotStep);
          }
        }
        return false;
      }

      final opt = _firstWhereOrNull(slot.options, (o) => o.id == entry.key);
      if (opt == null) return false;
      final modelTokens = _modelHeardTokens(slot.id, entry.key);

      if (s.turnActive) {
        // P1 (`mouth.n == 0` model): writes ONLY @model tokens once.
        if (!s.modelHeardWritten) {
          for (final token in modelTokens) {
            c.heardInLine(token);
          }
          s.modelHeardWritten = true;
        }
      } else {
        // P0 (non-live) or P3a (touch elige) or P3b (2nd miss model fallback):
        final isPostTurnMissFallback = wasP3bFallback || s.turnMissCount >= 2;
        if (!isPostTurnMissFallback) {
          if (info.metAtLive) {
            c.heardInLine(opt.coreItemId);
          } else {
            c.metContext(opt.coreItemId);
          }
        }
        if (!s.modelHeardWritten) {
          for (final token in modelTokens) {
            c.heardInLine(token);
          }
          s.modelHeardWritten = true;
        }
        if (wasP3bFallback) {
          s.p3bFallbackPending = false;
          if (info.followUp.isEmpty) {
            onPlainFinished?.call(slotStep);
          }
        }
      }
      return true;
    }
    return false;
  }

  /// Handles spoken reply for Q00 tutorial or any live `plain` / `elige` slot.
  ///
  /// [onEligePicked] runs when an `elige` option (`'yes'` / `'no'`) succeeds.
  /// [onPlainFinished] runs after follow-up (or immediate transition if no follow-up).
  static ScriptSpeechOutcome handleSpeechReply(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack,
    String transcript, {
    required bool recognized,
    required bool Function(
      String optionId, {
      required bool spokenModelSuppressed,
    })
    onEligePicked,
    required void Function(FamilyHouseStep step) onPlainFinished,
  }) {
    if (!s.turnActive) return ScriptSpeechOutcome.cancelled;

    // Q00.1 mic tutorial writes nothing (`0` to SRS).
    if (s.step == FamilyHouseStep.q0SayMami) {
      if (!FamilyHouseTurns.isUsableTranscript(
        transcript,
        recognized: recognized,
      )) {
        c.sayUnrecognized(FamilyHouseBeats.companionMamaId);
        return ScriptSpeechOutcome.unusable;
      }
      if (c.hasLine('q00_1_u3')) {
        // Accept any Mami variant / name word from pack.
        final norm = pack.language.normalize(transcript).trim();
        final npcLabel = pack.npcs[FamilyHouseBeats.companionMamaId]?.name
            .split('(')
            .first;
        final normalizedNpc = npcLabel == null
            ? ''
            : pack.language.normalize(npcLabel).trim();
        final padded = ' $norm ';
        final matchesMama =
            _matchesItemInPack(pack, norm, 'item_mom') ||
            (normalizedNpc.isNotEmpty && padded.contains(' $normalizedNpc '));
        if (matchesMama) {
          s.turnActive = false;
          s.turnModelPlaying = false;
          s.q00MicTutorialStarted = false;
          s.q00Strikes = 0;
          sayLine(
            c,
            'q00_1_u3',
            FamilyHouseBeats.companionMamaId,
            recordOnComplete: false,
          );
          c.playRightTone();
          onPlainFinished(FamilyHouseStep.q0SayMami);
          return ScriptSpeechOutcome.correct;
        }
      }
      if (s.q00Strikes == 0) {
        s.q00Strikes = 1;
        s.turnMissCount = 1;
        s.turnModelPlaying = true;
        sayLine(
          c,
          'q00_1_h1',
          FamilyHouseBeats.companionMamaId,
          asksForAction: true,
          recordOnComplete: false,
        );
        return ScriptSpeechOutcome.retry;
      }
      s.turnActive = false;
      s.turnModelPlaying = false;
      s.q00MicTutorialStarted = false;
      sayLine(
        c,
        'q00_1_h2',
        FamilyHouseBeats.companionMamaId,
        recordOnComplete: false,
      );
      c.playNeutralTone();
      onPlainFinished(FamilyHouseStep.q0SayMami);
      return ScriptSpeechOutcome.assisted;
    }

    final slot = FamilyHouseTurns.slotForStep(pack, s.step);
    final info = _narratives[s.step];
    if (slot == null || info == null) return ScriptSpeechOutcome.cancelled;

    if (!FamilyHouseTurns.isUsableTranscript(
      transcript,
      recognized: recognized,
    )) {
      c.sayUnrecognized(info.listenerId);
      return ScriptSpeechOutcome.unusable;
    }

    if (slot.shape == HouseTurnShape.elige) {
      final match = FamilyHouseTurns.matchElige(pack, slot, transcript);
      switch (match) {
        case EligePicked(:final optionId, :final gradedCoreId):
          s.turnActive = false;
          s.turnModelPlaying = false;
          if (gradedCoreId != null) {
            c.gradeMouth(gradedCoreId, ok: true);
          }
          // P2a / P2b both suppress model line on spoken elige pick.
          onEligePicked(optionId, spokenModelSuppressed: true);
          return ScriptSpeechOutcome.correct;
        case EligeMiss():
          return _recordSpeechMiss(
            c,
            s,
            slot,
            info,
            onPlainFinished: onPlainFinished,
          );
      }
    }

    final plainMatch = FamilyHouseTurns.matchPlain(pack, slot, transcript);
    switch (plainMatch) {
      case PlainCore(:final coreItemId):
        s.turnActive = false;
        s.turnModelPlaying = false;
        s.turnAwaitingAutoReply = false;
        s.pendingMicOpenLineKey = null;
        // P2a: gradeMouth(ok: true) + metContext(hear: false) only if met@live.
        c.gradeMouth(coreItemId, ok: true);
        if (info.metAtLive) {
          c.metContext(coreItemId, hear: false);
        }
        c.playRightTone();
        if (info.followUp.isEmpty) {
          onPlainFinished(s.step);
        } else {
          for (final line in info.followUp) {
            for (final w in line.heard) {
              c.heardInLine(w);
            }
            sayLine(
              c,
              line.beatKey,
              line.speakerId,
              asksForAction: line.beatKey == 'q12_3_u3',
            );
          }
          if (s.step == FamilyHouseStep.q13TakeEat) {
            s.q13PostEatLinesPending = true;
          }
        }
        return ScriptSpeechOutcome.correct;
      case PlainPass():
        // P2c: zero grade, zero writes, move past turn cleanly.
        s.turnActive = false;
        s.turnModelPlaying = false;
        s.turnAwaitingAutoReply = false;
        s.pendingMicOpenLineKey = null;
        c.playRightTone();
        if (info.followUp.isEmpty) {
          onPlainFinished(s.step);
        } else {
          for (final line in info.followUp) {
            sayLine(
              c,
              line.beatKey,
              line.speakerId,
              asksForAction: line.beatKey == 'q12_3_u3',
              recordOnComplete: false,
            );
          }
          if (s.step == FamilyHouseStep.q13TakeEat) {
            s.q13PostEatLinesPending = true;
          }
        }
        return ScriptSpeechOutcome.correct;
      case PlainRedirect(:final replayLineKey):
        if (!s.turnRedirectUsed) {
          s.turnRedirectUsed = true;
          s.turnModelPlaying = true;
          sayLine(c, replayLineKey, info.speakerId, recordOnComplete: false);
          sayLine(
            c,
            FamilyHouseBeats.ahoraTuBeatKey,
            FamilyHouseBeats.companionMamaId,
            asksForAction: true,
            recordOnComplete: false,
          );
          return ScriptSpeechOutcome.redirect;
        }
        return _recordSpeechMiss(
          c,
          s,
          slot,
          info,
          onPlainFinished: onPlainFinished,
        );
      case PlainMiss():
        return _recordSpeechMiss(
          c,
          s,
          slot,
          info,
          onPlainFinished: onPlainFinished,
        );
    }
  }

  /// Handles 12s speech timeout, walk-away, or quiet-mode turn abort (`P3c`).
  static bool abortLiveTurn(
    RoomCtx c,
    FamilyHouseState s,
    TownPack pack, {
    required void Function(FamilyHouseStep step) onPlainFinished,
  }) {
    if (!s.turnActive) return false;
    s.turnActive = false;
    s.turnModelPlaying = false;
    s.turnAwaitingAutoReply = false;

    if (s.step == FamilyHouseStep.q0SayMami) {
      s.q00MicTutorialStarted = false;
      sayLine(
        c,
        'q00_1_h2',
        FamilyHouseBeats.companionMamaId,
        recordOnComplete: false,
      );
      c.playNeutralTone();
      onPlainFinished(FamilyHouseStep.q0SayMami);
      return true;
    }

    final slot = FamilyHouseTurns.slotForStep(pack, s.step);
    final info = _narratives[s.step];
    if (slot == null || info == null) return false;

    // P3c on elige: close mic and keep choice dock on screen so touch is P3a.
    if (slot.shape == HouseTurnShape.elige) {
      return true;
    }

    // P3c on plain: close turn with ZERO SRS writes (`recordOnComplete: false`).
    final modelKey = slot.modelLineKeys['plain'];
    if (modelKey != null) {
      sayLine(c, modelKey, info.speakerId, recordOnComplete: false);
    }
    if (info.followUp.isEmpty) {
      onPlainFinished(s.step);
    } else {
      for (final line in info.followUp) {
        sayLine(
          c,
          line.beatKey,
          line.speakerId,
          asksForAction: line.beatKey == 'q12_3_u3',
          recordOnComplete: false,
        );
      }
      if (s.step == FamilyHouseStep.q13TakeEat) {
        s.q13PostEatLinesPending = true;
      }
    }
    return true;
  }

  static ScriptSpeechOutcome _recordSpeechMiss(
    RoomCtx c,
    FamilyHouseState s,
    HouseTurnSlot slot,
    _SlotNarrative info, {
    required void Function(FamilyHouseStep step) onPlainFinished,
  }) {
    s.turnMissCount++;
    if (s.turnMissCount < 2) {
      if (slot.shape == HouseTurnShape.plain) {
        s.turnModelPlaying = true;
        sayLine(
          c,
          FamilyHouseBeats.ahoraTuBeatKey,
          FamilyHouseBeats.companionMamaId,
          asksForAction: true,
          recordOnComplete: false,
        );
      } else {
        c.playNeutralTone();
      }
      return ScriptSpeechOutcome.retry;
    }
    s.turnActive = false;
    s.turnModelPlaying = false;
    s.turnAwaitingAutoReply = false;

    if (slot.shape == HouseTurnShape.elige) {
      // Elige 2nd miss closes mic with zero grade/writes; dock remains for touch (P3a).
      return ScriptSpeechOutcome.touchChoice;
    }

    // P3b: 2nd miss on plain grades ok: false; model writes ONLY @model if !modelHeardWritten.
    final opt = _firstWhereOrNull(slot.options, (o) => o.id == 'plain');
    if (opt != null) {
      c.gradeMouth(opt.coreItemId, ok: false);
    }
    final modelKey = slot.modelLineKeys['plain'];
    s.p3bFallbackPending = false;
    if (modelKey != null && c.hasLine(lineKeyForSex(c, modelKey))) {
      s.p3bFallbackPending = true;
      sayLine(c, modelKey, info.speakerId, recordOnComplete: true);
    }
    if (info.followUp.isEmpty) {
      if (!s.p3bFallbackPending) {
        onPlainFinished(s.step);
      }
    } else {
      for (final line in info.followUp) {
        for (final w in line.heard) {
          c.heardInLine(w);
        }
        sayLine(
          c,
          line.beatKey,
          line.speakerId,
          asksForAction: line.beatKey == 'q12_3_u3',
        );
      }
      if (s.step == FamilyHouseStep.q13TakeEat) {
        s.q13PostEatLinesPending = true;
      }
    }
    return ScriptSpeechOutcome.assisted;
  }

  static bool _matchesItemInPack(TownPack pack, String norm, String itemId) {
    final item = pack.items[itemId];
    if (item == null || norm.isEmpty) return false;
    final candidates = <String>{
      pack.language.normalize(item.lemma).trim(),
      for (final e in item.forms.entries)
        if (e.key != 'gender' && e.key != 'article' && e.key != 'clipId')
          pack.language.normalize(e.value).trim(),
      for (final syn in item.synonyms) pack.language.normalize(syn).trim(),
    }..removeWhere((s) => s.isEmpty);
    final padded = ' $norm ';
    return candidates.any((f) => padded.contains(' $f '));
  }
}
