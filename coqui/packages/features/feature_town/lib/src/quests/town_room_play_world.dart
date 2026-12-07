part of 'town_room_play_controller.dart';

extension _TownRoomPlayWorld on TownRoomPlayController {
  void _applyWorldMutations({
    Map<String, Object?> setFlags = const <String, Object?>{},
    Map<String, String> setFixtureStates = const <String, String>{},
    Map<String, String> setGuestLocations = const <String, String>{},
    List<String> revealThingIds = const <String>[],
    List<String> unlockFixtureIds = const <String>[],
  }) {
    for (final entry in setFlags.entries) {
      _flags[entry.key] = entry.value;
    }
    for (final entry in setFixtureStates.entries) {
      final fixture = _fixtures[entry.key];
      if (fixture != null) {
        _fixtures[entry.key] = fixture.copyWith(state: entry.value);
      }
    }
    for (final entry in setGuestLocations.entries) {
      final guest = _guests[entry.key];
      if (guest != null) {
        _guests[entry.key] = guest.copyWith(
          location: entry.value,
          visible: true,
        );
      }
    }
    for (final thingId in revealThingIds) {
      final thing = _things[thingId];
      if (thing != null) {
        _things[thingId] = thing.copyWith(visible: true);
      }
    }
    for (final fixtureId in unlockFixtureIds) {
      final fixture = _fixtures[fixtureId];
      if (fixture != null) {
        _fixtures[fixtureId] = fixture.copyWith(locked: false);
      }
    }
  }

  void _runReactionCascade(_ActionTrace trace) {
    var pass = 0;
    while (trace.pendingReactionEvents.isNotEmpty &&
        pass < TownRoomPlayController._maxReactionCascadePasses) {
      pass++;
      final batch = List<TownRoomPlayEvent>.of(trace.pendingReactionEvents);
      trace.pendingReactionEvents.clear();
      for (final event in batch) {
        _matchAndApplyReactions(
          event: event,
          reactions: _allActiveReactions(),
          trace: trace,
        );
      }
    }
  }

  List<TownRoomReaction> _allActiveReactions() => <TownRoomReaction>[
    ...script.reactions,
    for (final quest in script.quests)
      if (_revealedQuestIds.contains(quest.id)) ...quest.reactions,
  ];

  void _matchAndApplyReactions({
    required TownRoomPlayEvent event,
    required List<TownRoomReaction> reactions,
    required _ActionTrace trace,
    bool ignoreEventFilter = false,
  }) {
    for (final reaction in reactions) {
      if (reaction.once && _firedReactionIds.contains(reaction.id)) continue;
      if (!ignoreEventFilter) {
        if (reaction.eventKind != event.kind) continue;
        if (reaction.subjectId != null &&
            reaction.subjectId != event.subjectId) {
          continue;
        }
        if (reaction.targetId != null && reaction.targetId != event.targetId) {
          continue;
        }
        if (reaction.stateValue != null &&
            reaction.stateValue != event.stateValue) {
          continue;
        }
      }
      if (reaction.when != null && !reaction.when!.evaluate(snapshot)) {
        continue;
      }

      if (reaction.once) {
        _firedReactionIds.add(reaction.id);
      }
      _applyReaction(reaction, trace);
    }
  }

  void _applyReaction(TownRoomReaction reaction, _ActionTrace trace) {
    _applyWorldMutations(
      setFlags: reaction.setFlags,
      setFixtureStates: reaction.setFixtureStates,
      setGuestLocations: reaction.setGuestLocations,
      revealThingIds: reaction.revealThingIds,
      unlockFixtureIds: reaction.unlockFixtureIds,
    );

    if (reaction.actorNpcId != null) {
      final actorId = reaction.actorNpcId!;
      if (actorId == script.companionNpcId) {
        _mama = _mama.copyWith(
          currentSpotId: reaction.walkToSpotId ?? _mama.currentSpotId,
          pose: reaction.pose ?? _mama.pose,
        );
      } else {
        final guest = _guests[actorId];
        if (guest != null) {
          _guests[actorId] = guest.copyWith(
            spotId: reaction.walkToSpotId ?? guest.spotId,
            pose: reaction.pose ?? guest.pose,
          );
        }
      }
    }

    if (reaction.setMamaBusySpotId != null) {
      _applyMamaBusySpot(reaction.setMamaBusySpotId!, trace, speakLine: false);
    } else if (reaction.returnMamaToWithYou &&
        _mama.mode != TownMamaMode.withYou) {
      _applyReturnMamaToWithYou(trace);
    }

    final isAmbientEntry =
        reaction.eventKind == TownRoomPlayEventKind.roomEntered;
    if (deferSpeechWordMarks) {
      TownSpokenBeat? spoken;
      if (reaction.lineKey != null) {
        spoken = _speak(
          lineKey: reaction.lineKey,
          speakerNpcId:
              reaction.speakerNpcId ??
              reaction.actorNpcId ??
              script.companionNpcId,
          provesWordIds: reaction.provesWordIds,
          markWords: !isAmbientEntry,
          trace: trace,
        );
      }
      if (spoken == null && !isAmbientEntry) {
        _markWordsMet(reaction.provesWordIds);
      }
      return;
    }
    if (!isAmbientEntry) {
      _markWordsMet(reaction.provesWordIds);
    }
    if (reaction.lineKey != null) {
      _speak(
        lineKey: reaction.lineKey,
        speakerNpcId:
            reaction.speakerNpcId ??
            reaction.actorNpcId ??
            script.companionNpcId,
        provesWordIds: reaction.provesWordIds,
        markWords: !isAmbientEntry,
        trace: trace,
      );
    }
  }

  void _evaluateWorldAndQuests(_ActionTrace trace) {
    for (
      var i = 0;
      i < TownRoomPlayController._maxQuestFixpointIterations;
      i++
    ) {
      var changed = false;

      _runReactionCascade(trace);

      for (final quest in script.quests) {
        if (_revealedQuestIds.contains(quest.id)) continue;
        if (quest.revealWhen.evaluate(snapshot)) {
          _revealedQuestIds.add(quest.id);
          trace.newlyRevealedQuestIds.add(quest.id);
          _emitEvent(
            TownRoomPlayEventKind.questRevealed,
            subjectId: quest.id,
            trace: trace,
          );
          changed = true;
        }
      }

      for (final quest in script.quests) {
        if (!_revealedQuestIds.contains(quest.id) ||
            _doneQuestIds.contains(quest.id)) {
          continue;
        }
        if (quest.doneWhen.evaluate(snapshot)) {
          _doneQuestIds.add(quest.id);
          trace.newlyCompletedQuestIds.add(quest.id);

          _applyWorldMutations(
            setFlags: quest.onDoneSetFlags,
            setGuestLocations: quest.onDoneGuestLocations,
            revealThingIds: quest.onDoneRevealThings,
            unlockFixtureIds: quest.onDoneUnlockFixtures,
          );

          _markWordsMet(quest.provesWordIds);
          _emitEvent(
            TownRoomPlayEventKind.questCompleted,
            subjectId: quest.id,
            trace: trace,
          );
          if (quest.onDoneLineKey != null) {
            _speak(
              lineKey: quest.onDoneLineKey,
              speakerNpcId: quest.onDoneSpeakerNpcId ?? script.companionNpcId,
              provesWordIds: quest.provesWordIds,
              trace: trace,
            );
          }
          changed = true;
        }
      }

      if (!_doorUnlocked && script.gatedDoorwayId != null) {
        final requiredDone = script.gatedDoorwayRequiredQuestIds.every(
          _doneQuestIds.contains,
        );
        final condMet =
            script.gatedDoorwayUnlockWhen?.evaluate(snapshot) ?? true;
        if (requiredDone && condMet) {
          _doorUnlocked = true;
          _emitEvent(
            TownRoomPlayEventKind.doorwayUnlocked,
            targetId: script.gatedDoorwayId,
            trace: trace,
          );
          changed = true;
        }
      }

      _runReactionCascade(trace);
      if (!changed) break;
    }
  }

  Map<String, Object?> _encodeWorldFlagPayload() {
    final persistentFixtures = <String, Map<String, Object?>>{};
    for (final spec in script.fixtures) {
      if (!spec.persistent) continue;
      final state = _fixtures[spec.id];
      if (state == null) continue;
      persistentFixtures[spec.id] = <String, Object?>{
        'state': state.state,
        'locked': state.locked,
      };
    }

    final persistentThings = <String, Map<String, Object?>>{};
    for (final spec in script.things) {
      if (!spec.persistent) continue;
      final state = _things[spec.id];
      if (state == null) continue;
      persistentThings[spec.id] = <String, Object?>{
        'visible': state.visible,
        'surfaceId': state.surfaceId,
        'poursLeft': state.poursLeft,
        'liquidId': state.liquidId,
      };
    }

    final guestsPayload = <String, Map<String, Object?>>{};
    for (final spec in script.guests) {
      final state = _guests[spec.npcId];
      if (state == null) continue;
      guestsPayload[spec.npcId] = <String, Object?>{
        'location': state.location,
        'visible': state.visible,
        if (state.spotId != null) 'spotId': state.spotId,
      };
    }

    final revealedThings = <String>[
      for (final spec in script.things)
        if (!spec.initialVisible && (_things[spec.id]?.visible ?? false))
          spec.id,
    ]..sort();

    final unlockedFixtures = <String>[
      for (final spec in script.fixtures)
        if (spec.initiallyLocked && !(_fixtures[spec.id]?.locked ?? true))
          spec.id,
    ]..sort();

    final heldId = _heldThingId;
    final persistedHeldThingId =
        heldId != null && (_thingSpecs[heldId]?.persistent ?? false)
        ? heldId
        : null;

    return <String, Object?>{
      'v': 1,
      'hasEntered': _hasEntered,
      'doneQuestIds': List<String>.from(_doneQuestIds),
      'revealedQuestIds': List<String>.from(_revealedQuestIds),
      'activeCosmetics': _activeCosmetics.toList()..sort(),
      'doorUnlocked': _doorUnlocked,
      'flags': Map<String, Object?>.from(_flags),
      'counters': Map<String, int>.from(_counters),
      'persistentFixtures': persistentFixtures,
      'persistentThings': persistentThings,
      'guests': guestsPayload,
      'revealedThings': revealedThings,
      'unlockedFixtures': unlockedFixtures,
      'heldThingId': ?persistedHeldThingId,
    };
  }

  void _restoreWorldFlagPayload(Map<String, Object?> worldFlags) {
    final raw = worldFlags[TownRoomPlayController.worldFlagKey(script.roomId)];
    if (raw is! Map) return;

    _initState();
    _heldThingId = null;
    _mama = const TownMamaState();
    _doorUnlocked = false;
    _latestSpeech = null;
    _doneQuestIds.clear();
    _revealedQuestIds.clear();
    _activeCosmetics.clear();
    _flags.clear();
    _counters.clear();
    _pickedUpOnce.clear();
    _firedReactionIds.clear();
    _spokenIdleSpots.clear();

    final validQuestIds = {for (final q in script.quests) q.id};

    _hasEntered = raw['hasEntered'] == true || raw['entered'] == true;

    final rawDone = raw['doneQuestIds'] ?? raw['doneQuests'];
    if (rawDone is List) {
      for (final id in rawDone) {
        if (id is String &&
            validQuestIds.contains(id) &&
            !_doneQuestIds.contains(id)) {
          _doneQuestIds.add(id);
        }
      }
    }

    final rawCosmetics = raw['activeCosmetics'] ?? raw['cosmetics'];
    if (rawCosmetics is List) {
      for (final c in rawCosmetics) {
        if (c is String && c.isNotEmpty) {
          _activeCosmetics.add(c);
        }
      }
    }

    // Silently reapply durable mutations from completed quests before
    // overlaying explicitly persisted state so later mutations win.
    for (final quest in script.quests) {
      if (!_doneQuestIds.contains(quest.id)) continue;
      _applyWorldMutations(
        setFlags: quest.onDoneSetFlags,
        setGuestLocations: quest.onDoneGuestLocations,
        revealThingIds: quest.onDoneRevealThings,
        unlockFixtureIds: quest.onDoneUnlockFixtures,
      );
    }

    _doorUnlocked = raw['doorUnlocked'] == true;

    final rawFlags = raw['flags'];
    if (rawFlags is Map) {
      for (final entry in rawFlags.entries) {
        if (entry.key is String) {
          _flags[entry.key as String] = entry.value;
        }
      }
    }

    final rawCounters = raw['counters'];
    if (rawCounters is Map) {
      for (final entry in rawCounters.entries) {
        final k = entry.key;
        final v = entry.value;
        if (k is String && v is num) {
          _counters[k] = v.toInt();
        }
      }
    }

    final rawFixtures = raw['persistentFixtures'];
    if (rawFixtures is Map) {
      for (final entry in rawFixtures.entries) {
        final id = entry.key;
        final data = entry.value;
        if (id is! String || data is! Map) continue;
        final spec = _fixtureSpecs[id];
        final current = _fixtures[id];
        if (spec == null || !spec.persistent || current == null) continue;
        final stateVal = data['state'];
        final lockedVal = data['locked'];
        _fixtures[id] = current.copyWith(
          state: stateVal is String ? stateVal : current.state,
          locked: lockedVal is bool ? lockedVal : current.locked,
        );
      }
    }

    final rawThings = raw['persistentThings'];
    if (rawThings is Map) {
      for (final entry in rawThings.entries) {
        final id = entry.key;
        final data = entry.value;
        if (id is! String || data is! Map) continue;
        final spec = _thingSpecs[id];
        final current = _things[id];
        if (spec == null || !spec.persistent || current == null) continue;
        final visibleVal = data['visible'];
        final hasSurface = data.containsKey('surfaceId');
        final surfaceVal = data['surfaceId'];
        final poursVal = data['poursLeft'];
        final hasLiquid = data.containsKey('liquidId');
        final liquidVal = data['liquidId'];
        _things[id] = current.copyWith(
          visible: visibleVal is bool ? visibleVal : current.visible,
          surfaceId:
              (hasSurface && (surfaceVal == null || surfaceVal is String))
              ? surfaceVal as String?
              : current.surfaceId,
          poursLeft: poursVal is num ? poursVal.toInt() : current.poursLeft,
          liquidId: (hasLiquid && (liquidVal == null || liquidVal is String))
              ? liquidVal as String?
              : current.liquidId,
        );
      }
    }

    final rawGuests = raw['guests'];
    if (rawGuests is Map) {
      for (final entry in rawGuests.entries) {
        final npcId = entry.key;
        final data = entry.value;
        if (npcId is! String || data is! Map) continue;
        final current = _guests[npcId];
        if (current == null) continue;
        final locVal = data['location'];
        final visVal = data['visible'];
        final hasSpot = data.containsKey('spotId');
        final spotVal = data['spotId'];
        _guests[npcId] = current.copyWith(
          location: locVal is String ? locVal : current.location,
          visible: visVal is bool ? visVal : current.visible,
          spotId: (hasSpot && (spotVal == null || spotVal is String))
              ? spotVal as String?
              : current.spotId,
        );
      }
    }

    final rawRevealedThings = raw['revealedThings'];
    if (rawRevealedThings is List) {
      for (final id in rawRevealedThings) {
        if (id is String) {
          final current = _things[id];
          if (current != null) {
            _things[id] = current.copyWith(visible: true);
          }
        }
      }
    }

    final rawUnlockedFixtures = raw['unlockedFixtures'];
    if (rawUnlockedFixtures is List) {
      for (final id in rawUnlockedFixtures) {
        if (id is String) {
          final current = _fixtures[id];
          if (current != null) {
            _fixtures[id] = current.copyWith(locked: false);
          }
        }
      }
    }

    final rawHeldThingId = raw['heldThingId'];
    if (rawHeldThingId is String) {
      final heldSpec = _thingSpecs[rawHeldThingId];
      final heldState = _things[rawHeldThingId];
      if (heldSpec != null &&
          heldState != null &&
          heldSpec.carryable &&
          heldState.visible) {
        _heldThingId = rawHeldThingId;
        _things[rawHeldThingId] = heldState.copyWith(
          isHeld: true,
          surfaceId: null,
        );
      }
    }

    // Defensive invariant: a visible, carryable, non-held item with an initial
    // surface must never be left orphaned without a surfaceId on restore.
    for (final spec in script.things) {
      final state = _things[spec.id];
      if (state != null &&
          state.visible &&
          spec.carryable &&
          !state.isHeld &&
          state.surfaceId == null &&
          spec.initialSurfaceId != null) {
        _things[spec.id] = state.copyWith(surfaceId: spec.initialSurfaceId);
      }
    }

    final rawRevealed = raw['revealedQuestIds'];
    if (rawRevealed is List) {
      for (final id in rawRevealed) {
        if (id is String &&
            validQuestIds.contains(id) &&
            !_revealedQuestIds.contains(id)) {
          _revealedQuestIds.add(id);
        }
      }
    }
    for (final id in _doneQuestIds) {
      if (!_revealedQuestIds.contains(id)) {
        _revealedQuestIds.add(id);
      }
    }
    if (_hasEntered ||
        _revealedQuestIds.isNotEmpty ||
        _doneQuestIds.isNotEmpty) {
      for (final quest in script.quests) {
        if (!_revealedQuestIds.contains(quest.id) &&
            quest.revealWhen.evaluate(snapshot)) {
          _revealedQuestIds.add(quest.id);
        }
      }
    }
  }
}
