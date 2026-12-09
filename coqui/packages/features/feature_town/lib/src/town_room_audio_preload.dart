import 'package:coqui_contracts/coqui_contracts.dart';

/// Pure-Dart clip selector that bounds and scopes Town room audio preloading
/// to the current room, time block, learner level, and present speakers.
abstract final class TownRoomAudioPreload {
  static const int defaultMaxClips = 64;

  static const Set<String> _feedbackEvents = {
    'speech_accepted',
    'wrong_item',
    'speech_missed',
    'unrecognized',
  };

  static const Set<String> _teachingEvents = {
    'intro',
    'prompt',
    'listen_prompt',
    'speak_prompt',
  };

  static const Set<String> _eligibleEvents = {
    'greet',
    'scene_beat',
    'need_cue',
    'poke',
    'quietChoice',
    'quest',
    ..._feedbackEvents,
    ..._teachingEvents,
  };

  static List<String> selectRoomClipIds({
    required TownPack pack,
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required List<TownNpc> presentNpcs,
    TownNpc? activeCompanion,
    Set<String> unrecordedClipIds = const {},
    int maxClips = defaultMaxClips,
    bool scriptedRoom = false,
  }) {
    if (maxClips <= 0) return const <String>[];

    final roomId = layout.id;
    final buildingId = layout.buildingId;
    final timeBlockName = snapshot.timeBlock.name;
    final roomItemIds = <String>{
      for (final ta in layout.touchAreas)
        if (ta.itemId != null && ta.itemId!.trim().isNotEmpty)
          ta.itemId!.trim(),
    };

    final presentSpeakerIds = <String>{};
    final presentRoles = <String>{};
    for (final npc in presentNpcs) {
      presentSpeakerIds.add(npc.id);
      final role = npc.role.trim();
      if (role.isNotEmpty) presentRoles.add(role);
    }
    if (activeCompanion != null) {
      presentSpeakerIds.add(activeCompanion.id);
      final role = activeCompanion.role.trim();
      if (role.isNotEmpty) presentRoles.add(role);
    }
    final activePrompt = snapshot.activePrompt;
    if (activePrompt != null) {
      final ps = activePrompt.speakerId?.trim();
      if (ps != null && ps.isNotEmpty) {
        presentSpeakerIds.add(ps);
        final role = pack.npcs[ps]?.role.trim();
        if (role != null && role.isNotEmpty) presentRoles.add(role);
      }
    }

    final activeNeedNames = <String>{
      for (final e in snapshot.areaNeeds.entries)
        if (e.value != NeedSeverity.none) e.key.name,
    };

    final activePromptClips = <String>[];
    if (activePrompt != null) {
      final promptClip = _usableClip(activePrompt.clipId, unrecordedClipIds);
      if (promptClip != null) activePromptClips.add(promptClip);
      final targetId = activePrompt.dueWordId;
      if (targetId != null) {
        final targetClip = _usableClip(
          pack.items[targetId]?.forms['clipId'],
          unrecordedClipIds,
        );
        if (targetClip != null) activePromptClips.add(targetClip);
      }
    }

    final roomPropClips = <String>[];
    for (final ta in layout.touchAreas) {
      final itemId = ta.itemId?.trim();
      if (itemId == null || itemId.isEmpty) continue;
      final propClip = _usableClip(
        pack.items[itemId]?.forms['clipId'],
        unrecordedClipIds,
      );
      if (propClip != null) roomPropClips.add(propClip);
    }

    final primaryGreetPools =
        <String, ({List<String> front, List<String> back})>{};
    final secondaryGreetPools = <String, List<String>>{};
    final feedbackPools =
        <
          String,
          ({
            List<String> exact,
            List<String> generic,
            List<String> otherLevel,
            List<String> itemSpecific,
          })
        >{};
    final activeNeedPools = <String, List<String>>{};
    final roomItemTeachingPools = <String, Map<String, List<String>>>{};
    final sceneBeatClips = <String>[];
    final questClips = <String>[];
    final genericTeachingClips = <String>[];
    final otherNeedByName = <String, List<String>>{};
    final secondaryRoomClips = <String>[];

    for (final rule in pack.dialogueRules) {
      final clipId = _usableClip(rule.clipId, unrecordedClipIds);
      if (clipId == null) continue;

      final c = rule.criteria;
      if (c['petName'] == true || c['dating'] == true) continue;

      final event = c['event'] is String ? (c['event'] as String).trim() : null;
      if (event == 'grow_up_sendoff') continue;
      // A scripted room speaks its own lines: no teacher, feedback or prompt.
      if (scriptedRoom &&
          (event == 'quietChoice' ||
              _teachingEvents.contains(event) ||
              _feedbackEvents.contains(event))) {
        continue;
      }

      final ruleRoom = c['room'] ?? c['roomId'];
      final hasRoom = _hasSpecifiedValue(ruleRoom);
      if (hasRoom && !_matchesStringOrList(ruleRoom, roomId)) continue;

      final ruleBuilding = c['building'] ?? c['buildingId'];
      final hasBuilding = _hasSpecifiedValue(ruleBuilding);
      if (hasBuilding && !_matchesStringOrList(ruleBuilding, buildingId)) {
        continue;
      }

      final ruleTimeBlock = c['timeBlock'];
      final hasTimeBlock = _hasSpecifiedValue(ruleTimeBlock);
      if (hasTimeBlock && !_matchesStringOrList(ruleTimeBlock, timeBlockName)) {
        continue;
      }

      final ruleItemId = c['itemId'];
      final hasItemId = _hasSpecifiedValue(ruleItemId);
      if (hasItemId && !_matchesAnyInSet(ruleItemId, roomItemIds)) continue;

      final ruleLevel = _parseCefrLevel(c['level']);
      if (ruleLevel != null && ruleLevel.index > snapshot.learnerLevel.index) {
        continue;
      }

      // The script decides who speaks, so a quest line needs no one present.
      if (scriptedRoom && event == 'quest') {
        questClips.add(clipId);
        continue;
      }

      final ruleSpeaker = c['speaker'];
      final ruleRole = c['role'];
      final hasSpeaker = _hasSpecifiedValue(ruleSpeaker);
      final hasRole = _hasSpecifiedValue(ruleRole);
      if (hasSpeaker) {
        if (!_matchesAnyInSet(ruleSpeaker, presentSpeakerIds)) continue;
      } else if (hasRole) {
        if (!_matchesAnyInSet(ruleRole, presentRoles)) continue;
      } else {
        final hasRoomScope = hasRoom || hasBuilding || hasItemId;
        final hasPresentSpeakerEvent =
            presentSpeakerIds.isNotEmpty &&
            (event == 'greet' ||
                event == 'need_cue' ||
                (event != null &&
                    (_feedbackEvents.contains(event) ||
                        _teachingEvents.contains(event))));
        if (!hasRoomScope && !hasPresentSpeakerEvent) continue;
      }

      final hasPromptKind =
          !scriptedRoom && _hasSpecifiedValue(c['promptKind']);
      final isEligible =
          (event != null && _eligibleEvents.contains(event)) ||
          hasPromptKind ||
          (!scriptedRoom &&
              ruleLevel == CefrLevel.a1 &&
              (event == null || event.isEmpty));
      if (!isEligible) continue;

      if (event == 'greet') {
        final speakerKey = _speakerKey(
          ruleSpeaker,
          hasSpeaker,
          ruleRole,
          hasRole,
          presentSpeakerIds,
          presentRoles,
        );
        final isPrimary =
            (activeCompanion != null &&
                hasSpeaker &&
                _matchesStringOrList(ruleSpeaker, activeCompanion.id)) ||
            hasRoom ||
            (hasTimeBlock && ruleLevel == snapshot.learnerLevel);
        if (isPrimary) {
          final pool = primaryGreetPools.putIfAbsent(
            speakerKey,
            () => (front: <String>[], back: <String>[]),
          );
          if (hasRoom || ruleLevel == snapshot.learnerLevel) {
            pool.front.add(clipId);
          } else {
            pool.back.add(clipId);
          }
        } else {
          secondaryGreetPools
              .putIfAbsent(speakerKey, () => <String>[])
              .add(clipId);
        }
      } else if (event != null && _feedbackEvents.contains(event)) {
        final speakerKey = _speakerKey(
          ruleSpeaker,
          hasSpeaker,
          ruleRole,
          hasRole,
          presentSpeakerIds,
          presentRoles,
        );
        final pool = feedbackPools.putIfAbsent(
          '$event:$speakerKey',
          () => (
            exact: <String>[],
            generic: <String>[],
            otherLevel: <String>[],
            itemSpecific: <String>[],
          ),
        );
        if (hasItemId) {
          pool.itemSpecific.add(clipId);
        } else if (ruleLevel == snapshot.learnerLevel) {
          pool.exact.add(clipId);
        } else if (ruleLevel == null) {
          pool.generic.add(clipId);
        } else {
          pool.otherLevel.add(clipId);
        }
      } else if (event == 'need_cue') {
        final ruleNeed = c['activeNeed'];
        if (_hasSpecifiedValue(ruleNeed) &&
            _matchesAnyInSet(ruleNeed, activeNeedNames)) {
          final needKey =
              _firstMatchingInSet(ruleNeed, activeNeedNames) ?? '_active_need';
          activeNeedPools.putIfAbsent(needKey, () => <String>[]).add(clipId);
        } else {
          final needKey = _firstNonEmptyString(ruleNeed) ?? '_other_need';
          otherNeedByName.putIfAbsent(needKey, () => <String>[]).add(clipId);
        }
      } else if (event != null && _teachingEvents.contains(event)) {
        if (hasItemId) {
          final eventPools = roomItemTeachingPools.putIfAbsent(
            event,
            () => <String, List<String>>{},
          );
          final itemKey =
              _firstMatchingInSet(ruleItemId, roomItemIds) ?? '_item';
          eventPools.putIfAbsent(itemKey, () => <String>[]).add(clipId);
        } else {
          genericTeachingClips.add(clipId);
        }
      } else if (event == 'scene_beat') {
        if (hasRoom) sceneBeatClips.add(clipId);
      } else {
        secondaryRoomClips.add(clipId);
      }
    }

    final primaryGreetSplit = _splitSubPools({
      for (final e in primaryGreetPools.entries)
        e.key: [...e.value.front, ...e.value.back],
    });
    final secondaryGreetSplit = _splitSubPools(secondaryGreetPools);
    final feedbackSplit = _splitSubPools({
      for (final e in feedbackPools.entries)
        e.key: [
          ...e.value.exact,
          ...e.value.generic,
          ...e.value.otherLevel,
          ...e.value.itemSpecific,
        ],
    });
    final activeNeedSplit = _splitSubPools(activeNeedPools);

    final roomItemTeachingFirstLists = <List<String>>[];
    final roomItemTeachingDepthLists = <List<String>>[];
    for (final eventPools in roomItemTeachingPools.values) {
      final split = _splitSubPools(eventPools);
      if (split.firstPass.isNotEmpty) {
        roomItemTeachingFirstLists.add(split.firstPass);
      }
      if (split.depthPass.isNotEmpty) {
        roomItemTeachingDepthLists.add(split.depthPass);
      }
    }

    final dedupedSceneBeats = _dedupeList(sceneBeatClips);
    final primaryGreetFirst = _ClipCursor(primaryGreetSplit.firstPass);
    final primaryGreetDepth = _ClipCursor(primaryGreetSplit.depthPass);
    final secondaryGreetFirst = _ClipCursor(secondaryGreetSplit.firstPass);
    final secondaryGreetDepth = _ClipCursor(secondaryGreetSplit.depthPass);
    final feedbackFirst = _ClipCursor(feedbackSplit.firstPass);
    final feedbackDepth = _ClipCursor(feedbackSplit.depthPass);
    final activeNeedFirst = _ClipCursor(activeNeedSplit.firstPass);
    final activeNeedDepth = _ClipCursor(activeNeedSplit.depthPass);
    final roomItemTeachingFirst = _ClipCursor(
      _roundRobinFlatten(roomItemTeachingFirstLists),
    );
    final roomItemTeachingDepth = _ClipCursor(
      _roundRobinFlatten(roomItemTeachingDepthLists),
    );
    final sceneBeatFirst = _ClipCursor(
      dedupedSceneBeats.isEmpty ? const <String>[] : [dedupedSceneBeats.first],
    );
    final sceneBeatDepth = _ClipCursor(
      dedupedSceneBeats.length <= 1
          ? const <String>[]
          : dedupedSceneBeats.sublist(1),
    );

    final result = <String>[];
    final seen = <String>{};

    // Pass 0: Immediate essentials drained completely in order.
    for (final clipId in activePromptClips) {
      if (seen.add(clipId)) {
        result.add(clipId);
        if (result.length >= maxClips) return result;
      }
    }
    for (final clipId in roomPropClips) {
      if (seen.add(clipId)) {
        result.add(clipId);
        if (result.length >= maxClips) return result;
      }
    }

    // The room's own quest lines come before every other bucket.
    for (final clipId in _dedupeList(questClips)) {
      if (seen.add(clipId)) {
        result.add(clipId);
        if (result.length >= maxClips) return result;
      }
    }

    // Pass 1: 1-clip minimum seed per essential bucket.
    final pass1Cursors = <_ClipCursor>[
      primaryGreetFirst,
      feedbackFirst,
      activeNeedFirst,
      roomItemTeachingFirst,
      sceneBeatFirst,
      secondaryGreetFirst,
    ];
    for (final cursor in pass1Cursors) {
      if (result.length >= maxClips) return result;
      cursor.takeNextUnique(result, seen);
    }

    // Pass 2: Complete 1-per-sub-pool coverage across essential buckets.
    final pass2Cursors = <_ClipCursor>[
      primaryGreetFirst,
      secondaryGreetFirst,
      feedbackFirst,
      activeNeedFirst,
      roomItemTeachingFirst,
      sceneBeatFirst,
    ];
    for (final cursor in pass2Cursors) {
      if (result.length >= maxClips) return result;
      cursor.drainRemaining(result, seen, maxClips);
    }

    // Pass 3: Fair round-robin variation depth across essential buckets.
    final pass3Cursors = <_ClipCursor>[
      primaryGreetDepth,
      secondaryGreetDepth,
      feedbackDepth,
      activeNeedDepth,
      roomItemTeachingDepth,
      sceneBeatDepth,
    ];
    while (result.length < maxClips) {
      var addedAny = false;
      for (final cursor in pass3Cursors) {
        if (result.length >= maxClips) return result;
        if (cursor.takeNextUnique(result, seen)) {
          addedAny = true;
        }
      }
      if (!addedAny) break;
    }
    if (result.length >= maxClips) return result;

    // Pass 4: Overflow / lower-priority buckets.
    final otherNeedSplit = _splitSubPools(otherNeedByName);
    final overflowLists = <List<String>>[
      genericTeachingClips,
      otherNeedSplit.firstPass,
      otherNeedSplit.depthPass,
      secondaryRoomClips,
    ];
    for (final list in overflowLists) {
      for (final clipId in list) {
        if (seen.add(clipId)) {
          result.add(clipId);
          if (result.length >= maxClips) return result;
        }
      }
    }

    return result;
  }

  static String? _firstMatchingInSet(Object? raw, Set<String> allowed) {
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isNotEmpty && allowed.contains(trimmed) ? trimmed : null;
    }
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! String) continue;
        final trimmed = entry.trim();
        if (trimmed.isNotEmpty && allowed.contains(trimmed)) {
          return trimmed;
        }
      }
    }
    return null;
  }

  static String _speakerKey(
    Object? ruleSpeaker,
    bool hasSpeaker,
    Object? ruleRole,
    bool hasRole,
    Set<String> presentSpeakerIds,
    Set<String> presentRoles,
  ) {
    if (hasSpeaker) {
      return _firstMatchingInSet(ruleSpeaker, presentSpeakerIds) ?? '_speaker';
    }
    if (hasRole) {
      return _firstMatchingInSet(ruleRole, presentRoles) ?? '_role';
    }
    return '_any';
  }

  static String? _firstNonEmptyString(Object? raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isNotEmpty ? trimmed : null;
    }
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! String) continue;
        final trimmed = entry.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    }
    return null;
  }

  static List<String> _dedupeList(List<String> clips) {
    if (clips.length <= 1) return List<String>.of(clips);
    final seen = <String>{};
    return <String>[
      for (final clipId in clips)
        if (seen.add(clipId)) clipId,
    ];
  }

  static List<String> _roundRobinFlatten(List<List<String>> lists) {
    final result = <String>[];
    var index = 0;
    while (true) {
      var addedAny = false;
      for (final list in lists) {
        if (index < list.length) {
          result.add(list[index]);
          addedAny = true;
        }
      }
      if (!addedAny) break;
      index++;
    }
    return result;
  }

  static ({List<String> firstPass, List<String> depthPass}) _splitSubPools(
    Map<String, List<String>> pools,
  ) {
    final dedupedPools = <List<String>>[];
    for (final pool in pools.values) {
      final deduped = _dedupeList(pool);
      if (deduped.isNotEmpty) {
        dedupedPools.add(deduped);
      }
    }
    final firstPass = <String>[for (final pool in dedupedPools) pool.first];
    final depthPass = _roundRobinFlatten(<List<String>>[
      for (final pool in dedupedPools)
        if (pool.length > 1) pool.sublist(1),
    ]);
    return (firstPass: firstPass, depthPass: depthPass);
  }

  static String? _usableClip(String? raw, Set<String> unrecordedClipIds) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || unrecordedClipIds.contains(trimmed)) return null;
    return trimmed;
  }

  static bool _hasSpecifiedValue(Object? raw) {
    if (raw is String) return raw.trim().isNotEmpty;
    if (raw is List) {
      return raw.any((e) => e is String && e.trim().isNotEmpty);
    }
    return false;
  }

  static bool _matchesStringOrList(Object? raw, String actual) {
    if (!_hasSpecifiedValue(raw)) return true;
    if (raw is String) return raw.trim() == actual;
    if (raw is List) {
      return raw.any(
        (e) => e is String && e.trim().isNotEmpty && e.trim() == actual,
      );
    }
    return false;
  }

  static bool _matchesAnyInSet(Object? raw, Set<String> allowed) {
    if (!_hasSpecifiedValue(raw)) return true;
    if (raw is String) return allowed.contains(raw.trim());
    if (raw is List) {
      return raw.any(
        (e) => e is String && e.trim().isNotEmpty && allowed.contains(e.trim()),
      );
    }
    return false;
  }

  static CefrLevel? _parseCefrLevel(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final level in CefrLevel.values) {
      if (level.name == normalized) return level;
    }
    return null;
  }
}

final class _ClipCursor {
  _ClipCursor(this.clips);

  final List<String> clips;
  int _index = 0;

  bool takeNextUnique(List<String> result, Set<String> seen) {
    while (_index < clips.length) {
      final clipId = clips[_index++];
      if (seen.add(clipId)) {
        result.add(clipId);
        return true;
      }
    }
    return false;
  }

  void drainRemaining(List<String> result, Set<String> seen, int maxClips) {
    while (result.length < maxClips && takeNextUnique(result, seen)) {}
  }
}
