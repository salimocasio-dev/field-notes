import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';

/// Resolves the spoken text and audio clip ID for an A1 teacher listening or
/// speaking prompt from [TownPack.dialogueRules].
abstract final class TownA1PromptLines {
  static const Set<String> _excludedPromptEvents = {
    'warm_poke',
    'poke',
    'grow_up_sendoff',
    'unrecognized',
    'greet',
    'offer',
    'resolve',
    'plan',
    'weather',
    'power_outage',
    'intro',
    'speech_accepted',
    'speech_missed',
    'wrong_item',
    'cheer',
    'retry',
    'correction',
    'need_cue',
    'room_move',
    'come_here',
    'idle_nudge',
    'tap_object',
    'repeat_tap',
    'bedtime',
    'scene_beat',
    'context_cue',
    'quietChoice',
  };

  static String _usableTargetWordPrompt(TownItem item) =>
      TownA1Layer.nonEmpty(item.forms['singular']) ?? item.lemma;

  static CefrLevel? _parseCefrLevel(Object? raw) {
    if (raw is! String) return null;
    final normalized = raw.trim().toLowerCase();
    for (final level in CefrLevel.values) {
      if (level.name == normalized) return level;
    }
    return null;
  }

  /// Picks the best recorded prompt line and clip ID for [targetItem] and
  /// [promptKind], updating [lineDeck] when supplied.
  static ({String text, String? clipId}) resolvePromptLine({
    required TownPack pack,
    required TownItem targetItem,
    required Skill skill,
    required TownPromptKind promptKind,
    TownNpc? speaker,
    TownRoomLayout? room,
    Set<String>? unrecordedClipIds,
    TownA1LineDeck? lineDeck,
  }) {
    final targetEvent = skill == Skill.mouth ? 'speak_prompt' : 'listen_prompt';
    final candidates =
        <
          ({TownDialogueRule rule, String rendered, int score, bool recorded})
        >[];

    void scan({required bool allowSlotlessSpeakingFallback}) {
      for (final rule in pack.dialogueRules) {
        final criteria = rule.criteria;
        final event = criteria['event'];
        final kind = criteria['kind'];
        if ((event is String && _excludedPromptEvents.contains(event)) ||
            kind == 'warm_poke') {
          continue;
        }

        final ruleSpeaker = criteria['speaker'];
        final ruleRole = criteria['role'];
        if (ruleSpeaker is String && ruleSpeaker.isNotEmpty) {
          if (speaker == null || ruleSpeaker != speaker.id) continue;
        } else if (ruleRole is String && ruleRole.isNotEmpty) {
          if (speaker == null || ruleRole != speaker.role) continue;
        }

        final ruleBuilding = criteria['building'];
        if (ruleBuilding is String && ruleBuilding.isNotEmpty) {
          if (room == null || ruleBuilding != room.buildingId) continue;
        }

        final rulePromptKind = criteria['promptKind'];
        if (rulePromptKind is String && rulePromptKind.isNotEmpty) {
          if (rulePromptKind != promptKind.name) continue;
        }

        final ruleItemId = criteria['itemId'];
        if (ruleItemId is String && ruleItemId.isNotEmpty) {
          if (ruleItemId != targetItem.id) continue;
        }

        if (allowSlotlessSpeakingFallback) {
          if (rulePromptKind != TownPromptKind.speaking.name ||
              TownA1Layer.slotPattern.hasMatch(rule.template)) {
            continue;
          }
        } else {
          final ruleItemTags = criteria['itemTags'];
          if (ruleItemTags is List) {
            if (!ruleItemTags.every(
              (t) => t is String && targetItem.tags.contains(t),
            )) {
              continue;
            }
          } else if (ruleItemTags is String && ruleItemTags.isNotEmpty) {
            if (!targetItem.tags.contains(ruleItemTags)) continue;
          }
          final ruleItemTag = criteria['itemTag'];
          if (ruleItemTag is String && ruleItemTag.isNotEmpty) {
            if (!targetItem.tags.contains(ruleItemTag)) continue;
          }
        }

        final rawLevel = criteria['level'];
        if (rawLevel is String && rawLevel.trim().isNotEmpty) {
          final ruleLevel = _parseCefrLevel(rawLevel);
          if (ruleLevel == null || ruleLevel.index > targetItem.level.index) {
            continue;
          }
        }

        final ruleSkill = criteria['skill'];
        if (ruleSkill is String && ruleSkill.isNotEmpty) {
          if (ruleSkill != skill.name) continue;
        }
        if ((event == 'listen_prompt' || event == 'speak_prompt') &&
            event != targetEvent) {
          continue;
        }

        final hasPlaceholder =
            rule.dueWordSlot != null ||
            TownA1Layer.slotPattern.hasMatch(rule.template);
        final matchesSkill =
            ruleSkill == skill.name ||
            event == targetEvent ||
            rulePromptKind == promptKind.name;
        if (!hasPlaceholder && !matchesSkill) continue;

        final ruleCount = criteria['count'] is num
            ? (criteria['count'] as num).toInt()
            : null;

        final rendered = TownA1Layer.renderDialogueTemplate(
          pack: pack,
          template: rule.template,
          targetItem: targetItem,
          dueWordSlot: rule.dueWordSlot,
          count: ruleCount,
          speaker: speaker,
          room: room,
        );
        if (rendered == null) continue;

        final isRecorded = TownA1Teacher.isClipRecorded(
          pack,
          rule.clipId,
          unrecordedClipIds: unrecordedClipIds,
        );
        var score = 0;
        if (isRecorded) score += 6;
        if (ruleItemId is String && ruleItemId == targetItem.id) score += 4;
        if (speaker != null &&
            ruleSpeaker is String &&
            ruleSpeaker == speaker.id) {
          score += 8;
        }
        if (room != null &&
            ruleBuilding is String &&
            ruleBuilding == room.buildingId) {
          score += 4;
        }
        if (TownA1Layer.nonEmpty(rule.clipId) != null) score += 4;
        if (rulePromptKind is String && rulePromptKind == promptKind.name) {
          score += 2;
        }
        if (matchesSkill) score += 1;

        candidates.add((
          rule: rule,
          rendered: rendered,
          score: score,
          recorded: isRecorded,
        ));
      }
    }

    scan(allowSlotlessSpeakingFallback: false);
    if (candidates.isEmpty && promptKind == TownPromptKind.speaking) {
      scan(allowSlotlessSpeakingFallback: true);
    }

    final recordedCandidates = [
      for (final c in candidates)
        if (c.recorded) c,
    ];
    final activePool = recordedCandidates.isNotEmpty
        ? recordedCandidates
        : candidates;

    TownDialogueRule? bestRule;
    String? bestRendered;
    if (activePool.isNotEmpty) {
      var topScore = activePool.first.score;
      for (final c in activePool.skip(1)) {
        if (c.score > topScore) topScore = c.score;
      }
      final topMatches = [
        for (final c in activePool)
          if (c.score == topScore) c,
      ];
      if (lineDeck != null && topMatches.length > 1) {
        final renderedById = {
          for (final c in topMatches) c.rule.id: c.rendered,
        };
        final picked = lineDeck.pickRule(
          poolKey: 'ask:${targetItem.id}',
          candidates: [for (final c in topMatches) c.rule],
          isTeachingLine: true,
          renderText: (rule) => renderedById[rule.id] ?? rule.template,
          recordSelection: false,
        );
        if (picked != null) {
          bestRule = picked;
          bestRendered = renderedById[picked.id];
        }
      }
      if (bestRule == null) {
        bestRule = topMatches.first.rule;
        bestRendered = topMatches.first.rendered;
      }
    }

    late final String finalText;
    late final String? finalClipId;
    var usedRule = false;

    if (promptKind == TownPromptKind.speaking) {
      finalClipId = TownA1Teacher.preferredClipId(
        pack,
        ruleClipId: bestRule?.clipId,
        item: null,
        unrecordedClipIds: unrecordedClipIds,
      );
      if (bestRule == null || bestRendered == null) {
        finalText = _usableTargetWordPrompt(targetItem);
      } else {
        finalText = bestRendered;
        usedRule = true;
      }
    } else {
      final ruleClipRecorded =
          bestRule != null &&
          TownA1Teacher.isClipRecorded(
            pack,
            bestRule.clipId,
            unrecordedClipIds: unrecordedClipIds,
          );
      if (ruleClipRecorded && bestRendered != null) {
        finalText = bestRendered;
        finalClipId = bestRule.clipId!.trim();
        usedRule = true;
      } else {
        final itemClipId = TownA1Layer.nonEmpty(targetItem.forms['clipId']);
        if (itemClipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              itemClipId,
              unrecordedClipIds: unrecordedClipIds,
            )) {
          finalText = TownA1Teacher.spokenItemLabel(targetItem);
          finalClipId = itemClipId.trim();
        } else if (bestRule != null &&
            TownA1Layer.nonEmpty(bestRule.clipId) == null &&
            bestRendered != null) {
          finalText = bestRendered;
          finalClipId = null;
          usedRule = true;
        } else {
          finalText = TownA1Teacher.spokenItemLabel(targetItem);
          finalClipId = null;
        }
      }
    }

    if (lineDeck != null && finalText.isNotEmpty) {
      lineDeck.recordSpoken(finalText, ruleId: usedRule ? bestRule!.id : null);
    }
    return (text: finalText, clipId: finalClipId);
  }
}
