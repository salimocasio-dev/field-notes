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

    final primaryGreetClips = <String>[];
    final secondaryGreetClips = <String>[];
    final feedbackClips = <String>[];
    final activeNeedClips = <String>[];
    final roomItemTeachingClips = <String>[];
    final sceneBeatClips = <String>[];
    final genericTeachingClips = <String>[];
    final otherNeedClips = <String>[];
    final secondaryRoomClips = <String>[];

    for (final rule in pack.dialogueRules) {
      final clipId = _usableClip(rule.clipId, unrecordedClipIds);
      if (clipId == null) continue;

      final c = rule.criteria;
      if (c['petName'] == true || c['dating'] == true) continue;

      final event = c['event'] is String ? (c['event'] as String).trim() : null;
      if (event == 'grow_up_sendoff') continue;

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

      final hasPromptKind = _hasSpecifiedValue(c['promptKind']);
      final isEligible =
          (event != null && _eligibleEvents.contains(event)) ||
          hasPromptKind ||
          (ruleLevel == CefrLevel.a1 && (event == null || event.isEmpty));
      if (!isEligible) continue;

      if (event == 'greet') {
        final isPrimary =
            (activeCompanion != null &&
                hasSpeaker &&
                _matchesStringOrList(ruleSpeaker, activeCompanion.id)) ||
            hasRoom ||
            (hasTimeBlock && ruleLevel == snapshot.learnerLevel);
        if (isPrimary) {
          primaryGreetClips.add(clipId);
        } else {
          secondaryGreetClips.add(clipId);
        }
      } else if (event != null && _feedbackEvents.contains(event)) {
        feedbackClips.add(clipId);
      } else if (event == 'need_cue') {
        final ruleNeed = c['activeNeed'];
        if (_hasSpecifiedValue(ruleNeed) &&
            _matchesAnyInSet(ruleNeed, activeNeedNames)) {
          activeNeedClips.add(clipId);
        } else {
          otherNeedClips.add(clipId);
        }
      } else if (event != null && _teachingEvents.contains(event)) {
        if (hasItemId) {
          roomItemTeachingClips.add(clipId);
        } else {
          genericTeachingClips.add(clipId);
        }
      } else if (event == 'scene_beat') {
        if (hasRoom) sceneBeatClips.add(clipId);
      } else {
        secondaryRoomClips.add(clipId);
      }
    }

    final result = <String>[];
    final seen = <String>{};
    final buckets = <List<String>>[
      activePromptClips,
      roomPropClips,
      primaryGreetClips,
      secondaryGreetClips,
      feedbackClips,
      activeNeedClips,
      roomItemTeachingClips,
      sceneBeatClips,
      genericTeachingClips,
      otherNeedClips,
      secondaryRoomClips,
    ];

    for (final bucket in buckets) {
      for (final clipId in bucket) {
        if (seen.add(clipId)) {
          result.add(clipId);
          if (result.length >= maxClips) return result;
        }
      }
    }

    return result;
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
