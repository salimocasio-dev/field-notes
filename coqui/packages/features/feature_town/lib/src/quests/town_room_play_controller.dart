import 'dart:collection';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter/foundation.dart';

part 'town_room_play_mama.dart';
part 'town_room_play_world.dart';

/// Pure-controller state machine for sandboxed room play, Mamá accompaniment,
/// trouble/prank reactions, state-based quests, and `TownSave.worldFlags`
/// persistence.
class TownRoomPlayController extends ChangeNotifier {
  TownRoomPlayController({
    required this.script,
    required this.pack,
    required this.lineDeck,
    this.progress,
    this.clock,
    Map<String, Object?>? initialWorldFlags,
    this.onSpeak,
    this.deferSpeechWordMarks = false,
  }) {
    _initState();
    if (initialWorldFlags != null) {
      restoreFromWorldFlags(initialWorldFlags);
    }
  }

  /// Key used inside `TownSave.worldFlags` for room [roomId].
  static String worldFlagKey(String roomId) => 'quest.$roomId';

  static const int _maxQuestFixpointIterations = 8;
  static const int _maxReactionCascadePasses = 8;

  final TownRoomPlayScript script;
  final TownPack pack;
  final TownA1LineDeck lineDeck;
  final ProgressStore? progress;
  final Clock? clock;
  final void Function(TownSpokenBeat beat)? onSpeak;

  /// When true, words proven by spoken lines are marked by the audio channel
  /// when the line starts playing, not when it is emitted.
  final bool deferSpeechWordMarks;

  late Map<String, TownRoomThingSpec> _thingSpecs;
  late Map<String, TownRoomFixtureSpec> _fixtureSpecs;
  late Map<String, TownRoomSurfaceSpec> _surfaceSpecs;
  late Map<String, TownRoomGuestSpec> _guestSpecs;

  final Map<String, TownRoomThingState> _things =
      <String, TownRoomThingState>{};
  final Map<String, TownRoomFixtureState> _fixtures =
      <String, TownRoomFixtureState>{};
  final Map<String, TownRoomGuestState> _guests =
      <String, TownRoomGuestState>{};
  final Set<String> _activeCosmetics = <String>{};
  final List<String> _revealedQuestIds = <String>[];
  final List<String> _doneQuestIds = <String>[];
  final Map<String, Object?> _flags = <String, Object?>{};
  final Map<String, int> _counters = <String, int>{};
  final Set<String> _pickedUpOnce = <String>{};
  final Set<String> _firedReactionIds = <String>{};
  final Set<String> _spokenIdleSpots = <String>{};

  final List<TownRoomPlayEvent> _eventsHistory = <TownRoomPlayEvent>[];
  final List<TownSpokenBeat> _spokenHistory = <TownSpokenBeat>[];

  String? _heldThingId;
  TownMamaState _mama = const TownMamaState();
  bool _doorUnlocked = false;
  bool _hasEntered = false;
  TownSpokenBeat? _latestSpeech;
  int _elapsedMs = 0;

  void _initState() {
    _thingSpecs = {for (final t in script.things) t.id: t};
    _fixtureSpecs = {for (final f in script.fixtures) f.id: f};
    _surfaceSpecs = {for (final s in script.surfaces) s.id: s};
    _guestSpecs = {for (final g in script.guests) g.npcId: g};

    _things.clear();
    for (final spec in script.things) {
      _things[spec.id] = TownRoomThingState(
        id: spec.id,
        itemId: spec.itemId,
        visible: spec.initialVisible,
        surfaceId: spec.initialSurfaceId,
        isHeld: false,
        poursLeft: spec.initialPoursLeft,
        maxPours: spec.maxPours,
        liquidId: spec.initialLiquidId,
      );
    }

    _fixtures.clear();
    for (final spec in script.fixtures) {
      _fixtures[spec.id] = TownRoomFixtureState(
        id: spec.id,
        itemId: spec.itemId,
        kind: spec.kind,
        state: spec.initialState,
        locked: spec.initiallyLocked,
      );
    }

    _guests.clear();
    for (final spec in script.guests) {
      _guests[spec.npcId] = TownRoomGuestState(
        npcId: spec.npcId,
        location: spec.initialLocation,
        visible: spec.initialVisible,
        spotId: spec.spotId,
      );
    }
  }

  /// Current immutable snapshot of the room-play session.
  TownRoomPlaySnapshot get snapshot => TownRoomPlaySnapshot(
    roomId: script.roomId,
    heldThingId: _heldThingId,
    things: _things,
    fixtures: _fixtures,
    guests: _guests,
    mama: _mama,
    activeCosmetics: _activeCosmetics,
    revealedQuestIds: _revealedQuestIds,
    doneQuestIds: _doneQuestIds,
    flags: _flags,
    counters: _counters,
    isGatedDoorwayUnlocked: isGatedDoorwayUnlocked,
    latestSpeech: _latestSpeech,
    activeHighlightTargetId: activeHighlightTargetId,
    elapsedMs: _elapsedMs,
  );

  /// All events emitted in chronological order.
  List<TownRoomPlayEvent> get eventsHistory =>
      UnmodifiableListView(_eventsHistory);

  /// All resolved dialogue beats spoken in chronological order.
  List<TownSpokenBeat> get spokenHistory =>
      UnmodifiableListView(_spokenHistory);

  /// Revealed quests ordered as declared in [script.quests].
  List<TownRoomQuest> get revealedQuests => List<TownRoomQuest>.unmodifiable([
    for (final quest in script.quests)
      if (_revealedQuestIds.contains(quest.id)) quest,
  ]);

  /// Whether the gated doorway (if configured) is unlocked.
  bool get isGatedDoorwayUnlocked =>
      script.gatedDoorwayId == null ? true : _doorUnlocked;

  /// One-shot hint target ID currently highlighted by Mamá, if any.
  String? get activeHighlightTargetId => _mama.pointedTargetId;

  int _nowMs() => (clock?.nowMs() ?? 0) + _elapsedMs;

  void _clearHintHighlight() {
    if (_mama.pointedTargetId != null) {
      _mama = _mama.copyWith(pointedTargetId: null);
    }
  }

  void _markWordsMet(Iterable<String> wordIds) {
    final store = progress;
    if (store == null) return;
    for (final id in wordIds) {
      if (id.isNotEmpty) TownA1Layer.recordWordMetInProgress(store, id);
    }
  }

  void _emitEvent(
    TownRoomPlayEventKind kind, {
    TownPlayVerb? verb,
    String? subjectId,
    String? targetId,
    String? stateValue,
    required _ActionTrace trace,
  }) {
    final event = TownRoomPlayEvent(
      kind: kind,
      verb: verb,
      subjectId: subjectId,
      targetId: targetId,
      stateValue: stateValue,
      timestampMs: _nowMs(),
    );
    _eventsHistory.add(event);
    trace.events.add(event);
    trace.pendingReactionEvents.add(event);
  }

  TownPlayActionResult _finish(
    TownPlayActionOutcome outcome,
    _ActionTrace trace,
  ) {
    if (trace.pendingReactionEvents.isNotEmpty) {
      _evaluateWorldAndQuests(trace);
    }
    notifyListeners();
    return TownPlayActionResult(
      outcome: outcome,
      events: trace.events,
      spokenBeats: trace.spokenBeats,
      newlyRevealedQuestIds: trace.newlyRevealedQuestIds,
      newlyCompletedQuestIds: trace.newlyCompletedQuestIds,
    );
  }

  TownPlayActionResult _failAttempt(
    TownPlayActionOutcome outcome,
    _ActionTrace trace,
  ) {
    _recordFailedAttempt(trace);
    _evaluateWorldAndQuests(trace);
    return _finish(outcome, trace);
  }

  TownPlayActionOutcome _troubleOutcome(_TroubleDecision trouble) =>
      trouble.caught
      ? TownPlayActionOutcome.caughtByMama
      : (trouble.gaveUp
            ? TownPlayActionOutcome.gaveUpByMama
            : TownPlayActionOutcome.succeeded);

  /// Marks room entry, triggers `onFirstEntry` reactions once, and evaluates
  /// initial quests.
  TownPlayActionResult enterRoom() {
    final trace = _ActionTrace();
    if (_hasEntered) {
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.succeeded, trace);
    }

    _hasEntered = true;
    _emitEvent(
      TownRoomPlayEventKind.roomEntered,
      targetId: script.roomId,
      trace: trace,
    );
    _matchAndApplyReactions(
      event: trace.events.last,
      reactions: script.onFirstEntry,
      trace: trace,
      ignoreEventFilter: true,
    );
    _evaluateWorldAndQuests(trace);
    return _finish(TownPlayActionOutcome.succeeded, trace);
  }

  /// Picks up [thingId] if visible, carryable, and hands are empty.
  TownPlayActionResult takeThing(String thingId) {
    _clearHintHighlight();
    final trace = _ActionTrace();

    final spec = _thingSpecs[thingId];
    final state = _things[thingId];
    if (spec == null || state == null || !spec.carryable) {
      return _failAttempt(TownPlayActionOutcome.invalidTarget, trace);
    }
    if (!state.visible) {
      return _failAttempt(TownPlayActionOutcome.unavailable, trace);
    }
    if (_heldThingId != null) {
      return _failAttempt(TownPlayActionOutcome.alreadyHoldingItem, trace);
    }

    final trouble = _evaluateTroubleRules(
      verb: TownPlayVerb.take,
      targetId: thingId,
      trace: trace,
    );
    if (trouble.caught && trouble.restoreOnCatch) {
      if (state.surfaceId == null && spec.initialSurfaceId != null) {
        _things[thingId] = state.copyWith(
          isHeld: false,
          surfaceId: spec.initialSurfaceId,
        );
      }
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.caughtByMama, trace);
    }

    _heldThingId = thingId;
    _things[thingId] = state.copyWith(isHeld: true, surfaceId: null);
    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    _markWordsMet(spec.provesWordIds);

    final isFirst = _pickedUpOnce.add(thingId);
    if (isFirst) {
      _emitEvent(
        TownRoomPlayEventKind.firstPickup,
        verb: TownPlayVerb.take,
        subjectId: thingId,
        trace: trace,
      );
    }
    _emitEvent(
      TownRoomPlayEventKind.tookThing,
      verb: TownPlayVerb.take,
      subjectId: thingId,
      trace: trace,
    );

    if (isFirst &&
        _mama.mode == TownMamaMode.withYou &&
        spec.firstPickupLineKey != null) {
      _speak(
        lineKey: spec.firstPickupLineKey,
        speakerNpcId: script.companionNpcId,
        provesWordIds: spec.provesWordIds,
        trace: trace,
      );
    }

    _evaluateWorldAndQuests(trace);

    if (!trouble.caught &&
        !trouble.gaveUp &&
        _mama.mode == TownMamaMode.withYou &&
        trace.spokenBeats.isEmpty &&
        script.verbLineKeys[TownPlayVerb.take] != null) {
      _speak(
        lineKey: script.verbLineKeys[TownPlayVerb.take],
        speakerNpcId: script.companionNpcId,
        trace: trace,
      );
    }

    return _finish(_troubleOutcome(trouble), trace);
  }

  /// Places the currently held thing onto [surfaceId].
  TownPlayActionResult putHeldOnSurface(String surfaceId) {
    _clearHintHighlight();
    final trace = _ActionTrace();

    final heldId = _heldThingId;
    if (heldId == null) {
      return _finish(TownPlayActionOutcome.handsEmpty, trace);
    }

    final surfaceSpec = _surfaceSpecs[surfaceId];
    if (surfaceSpec == null ||
        (surfaceSpec.allowedThingIds.isNotEmpty &&
            !surfaceSpec.allowedThingIds.contains(heldId))) {
      return _failAttempt(TownPlayActionOutcome.invalidTarget, trace);
    }

    final occupiedCount = _things.values
        .where((t) => t.visible && !t.isHeld && t.surfaceId == surfaceId)
        .length;
    if (surfaceSpec.capacity >= 0 && occupiedCount >= surfaceSpec.capacity) {
      return _failAttempt(TownPlayActionOutcome.surfaceFull, trace);
    }

    final heldState = _things[heldId]!;
    final trouble = _evaluateTroubleRules(
      verb: TownPlayVerb.put,
      targetId: surfaceId,
      trace: trace,
    );
    if (trouble.caught && trouble.restoreOnCatch) {
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.caughtByMama, trace);
    }

    _things[heldId] = heldState.copyWith(isHeld: false, surfaceId: surfaceId);
    _heldThingId = null;
    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);

    _emitEvent(
      TownRoomPlayEventKind.putThing,
      verb: TownPlayVerb.put,
      subjectId: heldId,
      targetId: surfaceId,
      trace: trace,
    );
    _evaluateWorldAndQuests(trace);
    return _finish(_troubleOutcome(trouble), trace);
  }

  /// Hands the currently held thing to [npcId] (Mamá or a visible guest).
  TownPlayActionResult giveHeldToNpc(String npcId) {
    _clearHintHighlight();
    final trace = _ActionTrace();

    final heldId = _heldThingId;
    if (heldId == null) {
      return _finish(TownPlayActionOutcome.handsEmpty, trace);
    }

    final isCompanion = npcId == script.companionNpcId;
    final guest = _guests[npcId];
    if (!isCompanion && (guest == null || !guest.visible)) {
      return _finish(TownPlayActionOutcome.unavailable, trace);
    }

    final held = _things[heldId]!;
    final heldSpec = _thingSpecs[heldId]!;
    final snap = snapshot;

    TownNpcGiveRule? matched;
    for (final rule in script.giveRules) {
      if (rule.npcId != npcId) continue;
      if (rule.thingId != null && rule.thingId != held.id) continue;
      if (rule.matchEmptyLiquid && held.liquidId != null) continue;
      if (!rule.matchEmptyLiquid &&
          rule.liquidId != null &&
          rule.liquidId != held.liquidId) {
        continue;
      }
      if (rule.requireEmptyBottle &&
          !(held.maxPours != null && held.poursLeft == 0)) {
        continue;
      }
      if (rule.when != null && !rule.when!.evaluate(snap)) continue;
      matched = rule;
      break;
    }

    if (matched != null) {
      switch (matched.outcome) {
        case TownGiveOutcome.refill:
          if (held.maxPours != null) {
            _things[held.id] = held.copyWith(poursLeft: held.maxPours);
          }
          _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
          if (matched.setFlag != null) {
            _flags[matched.setFlag!] = matched.setFlagValue;
          }
          _markWordsMet(matched.provesWordIds);
          _emitEvent(
            TownRoomPlayEventKind.gaveRefilled,
            verb: TownPlayVerb.give,
            subjectId: held.id,
            targetId: npcId,
            trace: trace,
          );
          _speak(
            lineKey: matched.lineKey,
            speakerNpcId: matched.speakerNpcId ?? npcId,
            provesWordIds: matched.provesWordIds,
            trace: trace,
          );
          _evaluateWorldAndQuests(trace);
          return _finish(TownPlayActionOutcome.refilled, trace);

        case TownGiveOutcome.refuse:
          _markWordsMet(matched.provesWordIds);
          _emitEvent(
            TownRoomPlayEventKind.gaveRefused,
            verb: TownPlayVerb.give,
            subjectId: held.id,
            targetId: npcId,
            trace: trace,
          );
          _speak(
            lineKey: matched.lineKey,
            speakerNpcId: matched.speakerNpcId ?? npcId,
            provesWordIds: matched.provesWordIds,
            trace: trace,
          );
          _recordFailedAttempt(trace);
          _evaluateWorldAndQuests(trace);
          return _finish(TownPlayActionOutcome.refused, trace);

        case TownGiveOutcome.accept:
          if (matched.placeOnSurfaceId != null) {
            _things[held.id] = held.copyWith(
              isHeld: false,
              surfaceId: matched.placeOnSurfaceId,
              visible: true,
            );
          } else if (matched.consumeThing) {
            _things[held.id] = held.copyWith(
              isHeld: false,
              surfaceId: null,
              visible: false,
            );
          } else {
            _things[held.id] = held.copyWith(
              isHeld: false,
              surfaceId: heldSpec.initialSurfaceId,
              visible: heldSpec.initialSurfaceId != null,
            );
          }
          _heldThingId = null;
          _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
          if (matched.setFlag != null) {
            _flags[matched.setFlag!] = matched.setFlagValue;
          }
          _markWordsMet(matched.provesWordIds);
          _emitEvent(
            TownRoomPlayEventKind.gaveAccepted,
            verb: TownPlayVerb.give,
            subjectId: held.id,
            targetId: npcId,
            trace: trace,
          );
          _speak(
            lineKey: matched.lineKey,
            speakerNpcId: matched.speakerNpcId ?? npcId,
            provesWordIds: matched.provesWordIds,
            trace: trace,
          );
          _evaluateWorldAndQuests(trace);
          return _finish(TownPlayActionOutcome.succeeded, trace);
      }
    }

    final guestSpec = _guestSpecs[npcId];
    if (guest != null &&
        guestSpec != null &&
        guestSpec.refillableThingIds.contains(held.id) &&
        held.maxPours != null &&
        held.poursLeft == 0 &&
        (guestSpec.refillAllowedLocations.isEmpty ||
            guestSpec.refillAllowedLocations.contains(guest.location))) {
      _things[held.id] = held.copyWith(poursLeft: held.maxPours);
      _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
      _emitEvent(
        TownRoomPlayEventKind.gaveRefilled,
        verb: TownPlayVerb.give,
        subjectId: held.id,
        targetId: npcId,
        trace: trace,
      );
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.refilled, trace);
    }

    return _failAttempt(TownPlayActionOutcome.refused, trace);
  }

  /// Interacts with fixture [fixtureId] while empty-handed.
  TownPlayActionResult useFixture(String fixtureId) {
    _clearHintHighlight();
    final trace = _ActionTrace();

    final spec = _fixtureSpecs[fixtureId];
    final fixture = _fixtures[fixtureId];
    if (spec == null || fixture == null) {
      return _finish(TownPlayActionOutcome.invalidTarget, trace);
    }
    if (_heldThingId != null) {
      return _failAttempt(TownPlayActionOutcome.handsFull, trace);
    }

    final String nextState;
    if (fixture.locked) {
      nextState = spec.lockedUseState ?? 'knocked';
    } else if (spec.canSit) {
      nextState = fixture.state == 'occupied' ? 'vacant' : 'occupied';
    } else if (spec.toggleStates.isNotEmpty) {
      final rawIdx = spec.toggleStates.indexOf(fixture.state);
      final idx = rawIdx >= 0
          ? rawIdx
          : spec.toggleStates.indexOf(spec.initialState);
      nextState = idx < 0
          ? spec.toggleStates.first
          : spec.toggleStates[(idx + 1) % spec.toggleStates.length];
    } else {
      nextState = fixture.state;
    }

    final trouble = _evaluateTroubleRules(
      verb: TownPlayVerb.useFixture,
      targetId: fixtureId,
      targetFixtureStateAfter: nextState,
      trace: trace,
    );
    if (trouble.caught && trouble.restoreOnCatch) {
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.caughtByMama, trace);
    }

    _fixtures[fixtureId] = fixture.copyWith(state: nextState);
    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    _markWordsMet(spec.provesWordIds);

    _emitEvent(
      TownRoomPlayEventKind.usedFixture,
      verb: TownPlayVerb.useFixture,
      targetId: fixtureId,
      stateValue: nextState,
      trace: trace,
    );
    _evaluateWorldAndQuests(trace);

    if (!trouble.caught &&
        !trouble.gaveUp &&
        _mama.mode == TownMamaMode.withYou &&
        trace.spokenBeats.isEmpty &&
        script.verbLineKeys[TownPlayVerb.useFixture] != null) {
      _speak(
        lineKey: script.verbLineKeys[TownPlayVerb.useFixture],
        speakerNpcId: script.companionNpcId,
        trace: trace,
      );
    }

    return _finish(_troubleOutcome(trouble), trace);
  }

  ({TownRoomThingState held, TownRoomThingSpec spec})? _validatePourer(
    String targetId,
    _ActionTrace trace,
    List<TownPlayActionOutcome> errorOut,
  ) {
    final heldId = _heldThingId;
    if (heldId == null) {
      errorOut.add(TownPlayActionOutcome.handsEmpty);
      return null;
    }
    final held = _things[heldId]!;
    final heldSpec = _thingSpecs[heldId]!;
    if (heldSpec.maxPours == null || heldSpec.pourLiquidId == null) {
      _recordFailedAttempt(trace);
      _evaluateWorldAndQuests(trace);
      errorOut.add(TownPlayActionOutcome.invalidTarget);
      return null;
    }
    if (held.poursLeft <= 0) {
      _emitEvent(
        TownRoomPlayEventKind.pourDry,
        verb: TownPlayVerb.pour,
        subjectId: held.id,
        targetId: targetId,
        trace: trace,
      );
      _recordFailedAttempt(trace);
      _evaluateWorldAndQuests(trace);
      errorOut.add(TownPlayActionOutcome.bottleEmpty);
      return null;
    }
    return (held: held, spec: heldSpec);
  }

  /// Pours from the currently held pourer into another visible thing [targetThingId].
  TownPlayActionResult pourOntoThing(String targetThingId) {
    _clearHintHighlight();
    final trace = _ActionTrace();
    final err = <TownPlayActionOutcome>[];
    final pourer = _validatePourer(targetThingId, trace, err);
    if (pourer == null) return _finish(err.single, trace);

    final target = _things[targetThingId];
    final targetSpec = _thingSpecs[targetThingId];
    if (target == null ||
        targetSpec == null ||
        !target.visible ||
        !targetSpec.canReceiveLiquid) {
      return _failAttempt(TownPlayActionOutcome.invalidTarget, trace);
    }
    if (target.liquidId != null) {
      return _failAttempt(TownPlayActionOutcome.targetAlreadyFull, trace);
    }

    final trouble = _evaluateTroubleRules(
      verb: TownPlayVerb.pour,
      targetId: targetThingId,
      trace: trace,
    );
    if (trouble.caught && trouble.restoreOnCatch) {
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.caughtByMama, trace);
    }

    _things[pourer.held.id] = pourer.held.copyWith(
      poursLeft: pourer.held.poursLeft - 1,
    );
    _things[targetThingId] = target.copyWith(
      liquidId: pourer.spec.pourLiquidId,
    );
    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    _markWordsMet(pourer.spec.provesWordIds);
    _markWordsMet(targetSpec.provesWordIds);

    _emitEvent(
      TownRoomPlayEventKind.pouredIntoThing,
      verb: TownPlayVerb.pour,
      subjectId: pourer.held.id,
      targetId: targetThingId,
      stateValue: pourer.spec.pourLiquidId,
      trace: trace,
    );
    _evaluateWorldAndQuests(trace);
    return _finish(_troubleOutcome(trouble), trace);
  }

  /// Pours from the currently held pourer onto [fixtureId] (e.g. a drooping plant).
  TownPlayActionResult pourOntoFixture(String fixtureId) {
    _clearHintHighlight();
    final trace = _ActionTrace();
    final err = <TownPlayActionOutcome>[];
    final pourer = _validatePourer(fixtureId, trace, err);
    if (pourer == null) return _finish(err.single, trace);

    final fixture = _fixtures[fixtureId];
    final fixtureSpec = _fixtureSpecs[fixtureId];
    if (fixture == null ||
        fixtureSpec == null ||
        !fixtureSpec.acceptsPour ||
        (fixtureSpec.acceptedPourLiquids.isNotEmpty &&
            !fixtureSpec.acceptedPourLiquids.contains(
              pourer.spec.pourLiquidId,
            ))) {
      return _failAttempt(TownPlayActionOutcome.invalidTarget, trace);
    }

    final targetState = fixtureSpec.pouredState ?? 'blooming';
    if (fixture.state == targetState) {
      return _failAttempt(TownPlayActionOutcome.targetAlreadyFull, trace);
    }

    final trouble = _evaluateTroubleRules(
      verb: TownPlayVerb.pour,
      targetId: fixtureId,
      targetFixtureStateAfter: targetState,
      trace: trace,
    );
    if (trouble.caught && trouble.restoreOnCatch) {
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.caughtByMama, trace);
    }

    _things[pourer.held.id] = pourer.held.copyWith(
      poursLeft: pourer.held.poursLeft - 1,
    );
    _fixtures[fixtureId] = fixture.copyWith(state: targetState);
    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    _markWordsMet(pourer.spec.provesWordIds);
    _markWordsMet(fixtureSpec.provesWordIds);

    _emitEvent(
      TownRoomPlayEventKind.pouredOnFixture,
      verb: TownPlayVerb.pour,
      subjectId: pourer.held.id,
      targetId: fixtureId,
      stateValue: targetState,
      trace: trace,
    );
    _evaluateWorldAndQuests(trace);
    return _finish(_troubleOutcome(trouble), trace);
  }

  /// Drinks from the held vessel, or splashes playfully if holding a pour-only bottle.
  TownPlayActionResult drinkHeld() {
    _clearHintHighlight();
    final trace = _ActionTrace();

    final heldId = _heldThingId;
    if (heldId == null) {
      return _finish(TownPlayActionOutcome.handsEmpty, trace);
    }

    final held = _things[heldId]!;
    final heldSpec = _thingSpecs[heldId]!;
    if (heldSpec.maxPours != null && !heldSpec.drinkable) {
      _emitEvent(
        TownRoomPlayEventKind.bottleSplashed,
        verb: TownPlayVerb.drink,
        subjectId: held.id,
        trace: trace,
      );
      if (script.splashLineKey != null) {
        _speak(
          lineKey: script.splashLineKey,
          speakerNpcId: script.companionNpcId,
          trace: trace,
        );
      }
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.splashed, trace);
    }

    if (!heldSpec.drinkable) {
      return _failAttempt(TownPlayActionOutcome.invalidTarget, trace);
    }

    final drankLiquid = held.liquidId;
    if (drankLiquid == null) {
      return _failAttempt(TownPlayActionOutcome.glassEmpty, trace);
    }

    final trouble = _evaluateTroubleRules(
      verb: TownPlayVerb.drink,
      targetId: held.id,
      trace: trace,
    );
    if (trouble.caught && trouble.restoreOnCatch) {
      if (heldSpec.initialSurfaceId != null) {
        _things[held.id] = held.copyWith(
          isHeld: false,
          surfaceId: heldSpec.initialSurfaceId,
        );
        _heldThingId = null;
      }
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.caughtByMama, trace);
    }

    _things[held.id] = held.copyWith(liquidId: null);
    final cosmetic = heldSpec.drinkCosmeticByLiquid[drankLiquid];
    if (cosmetic != null && cosmetic.isNotEmpty) {
      _activeCosmetics.add(cosmetic);
    }
    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    _markWordsMet(heldSpec.provesWordIds);

    _emitEvent(
      TownRoomPlayEventKind.drankLiquid,
      verb: TownPlayVerb.drink,
      subjectId: held.id,
      stateValue: drankLiquid,
      trace: trace,
    );
    _evaluateWorldAndQuests(trace);
    return _finish(_troubleOutcome(trouble), trace);
  }

  /// Taps Mamá for a one-shot hint on a cosy quest, or a warm laugh for pranks.
  TownPlayActionResult tapMama({String? focusedQuestId}) {
    _clearHintHighlight();
    final trace = _ActionTrace();
    _performTapMama(focusedQuestId: focusedQuestId, trace: trace);
    _evaluateWorldAndQuests(trace);
    return _finish(TownPlayActionOutcome.succeeded, trace);
  }

  /// Transitions Mamá into [TownMamaMode.busy] at [idleSpotId].
  TownPlayActionResult setMamaBusy(String idleSpotId) {
    _clearHintHighlight();
    final trace = _ActionTrace();
    if (!_applyMamaBusySpot(idleSpotId, trace)) {
      return _finish(TownPlayActionOutcome.unavailable, trace);
    }
    _evaluateWorldAndQuests(trace);
    return _finish(TownPlayActionOutcome.succeeded, trace);
  }

  /// Returns Mamá from [TownMamaMode.busy] to [TownMamaMode.withYou] and
  /// checks for any undiscovered mischief she notices on return.
  TownPlayActionResult returnMamaToWithYou() {
    _clearHintHighlight();
    final trace = _ActionTrace();
    _applyReturnMamaToWithYou(trace);
    _evaluateWorldAndQuests(trace);
    return _finish(TownPlayActionOutcome.succeeded, trace);
  }

  /// Attempts to walk through [doorwayId], respecting gated doorways.
  TownPlayActionResult tryEnterDoorway(String doorwayId) {
    _clearHintHighlight();
    final trace = _ActionTrace();

    if (doorwayId == script.gatedDoorwayId && !isGatedDoorwayUnlocked) {
      _emitEvent(
        TownRoomPlayEventKind.doorwayBlocked,
        verb: TownPlayVerb.enterDoorway,
        targetId: doorwayId,
        trace: trace,
      );
      if (script.gatedDoorwayBlockedLineKey != null) {
        _speak(
          lineKey: script.gatedDoorwayBlockedLineKey,
          speakerNpcId: script.companionNpcId,
          trace: trace,
        );
      }
      _evaluateWorldAndQuests(trace);
      return _finish(TownPlayActionOutcome.doorwayBlocked, trace);
    }

    _mama = _mama.copyWith(consecutiveFailedAttempts: 0);
    _emitEvent(
      TownRoomPlayEventKind.doorwayEntered,
      verb: TownPlayVerb.enterDoorway,
      targetId: doorwayId,
      trace: trace,
    );
    _evaluateWorldAndQuests(trace);
    return _finish(TownPlayActionOutcome.succeeded, trace);
  }

  /// Advances deterministic elapsed time without mutating Mamá mode, emitting
  /// speech, or creating idle highlights.
  void advanceTime(int deltaMs) {
    if (deltaMs > 0) _elapsedMs += deltaMs;
  }

  /// Encodes persistent quest, cosmetic, doorway, flag, counter, fixture, and
  /// thing state into a JSON-safe map for `TownSave.worldFlags`.
  Map<String, Object?> toWorldFlagPayload() => _encodeWorldFlagPayload();

  /// Returns a copy of [existingWorldFlags] with this room's payload stored
  /// under `quest.<roomId>`.
  Map<String, Object?> writeIntoWorldFlags(
    Map<String, Object?> existingWorldFlags,
  ) => <String, Object?>{
    ...existingWorldFlags,
    worldFlagKey(script.roomId): toWorldFlagPayload(),
  };

  /// Restores persisted quest, fixture, thing, cosmetic, doorway, flag, and
  /// counter state from [worldFlags].
  void restoreFromWorldFlags(Map<String, Object?> worldFlags) =>
      _restoreWorldFlagPayload(worldFlags);
}

final class _TroubleDecision {
  const _TroubleDecision({
    required this.caught,
    required this.restoreOnCatch,
    required this.gaveUp,
  });

  const _TroubleDecision.allow()
    : caught = false,
      restoreOnCatch = false,
      gaveUp = false;

  final bool caught;
  final bool restoreOnCatch;
  final bool gaveUp;
}

final class _ActionTrace {
  final List<TownRoomPlayEvent> events = <TownRoomPlayEvent>[];
  final List<TownRoomPlayEvent> pendingReactionEvents = <TownRoomPlayEvent>[];
  final List<TownSpokenBeat> spokenBeats = <TownSpokenBeat>[];
  final List<String> newlyRevealedQuestIds = <String>[];
  final List<String> newlyCompletedQuestIds = <String>[];
}
