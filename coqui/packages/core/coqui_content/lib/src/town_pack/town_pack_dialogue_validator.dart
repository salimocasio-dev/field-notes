import 'package:coqui_content/src/town_pack/town_pack_json.dart'
    show stringKeyMap;
import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show TownPackValidationIssue;
import 'package:coqui_contracts/coqui_contracts.dart';

const Set<String> _contextSlots = {
  'count',
  'speaker',
  'npc',
  'player',
  'place',
  'building',
  'room',
  'timeBlock',
  'day',
  'money',
  'price',
};

const Set<String> _implicitItemForms = {
  'singular',
  'plural',
  'dual',
  'gender',
  'article',
  'measureWord',
  'elided',
  'partitive',
  'sg',
  'pl',
};

final RegExp _placeholderInnerRe = RegExp(
  r'^([A-Za-z_][A-Za-z0-9_]*)(?:[:.]([A-Za-z_][A-Za-z0-9_]*))?$',
);
final RegExp _dueSlotDelimiterRe = RegExp(r'[,;|\s]');
final RegExp _dueSlotSplitRe = RegExp(r'[,;|\s]+');

List<TownDialogueRule> validateDialogueRules(
  Map<String, Map<String, Object?>> rawRules, {
  required Map<String, TownItem> items,
  required Map<int, Map<String, String>> countWords,
  required List<TownPackValidationIssue> issues,
}) {
  final result = <TownDialogueRule>[];

  for (final entry in rawRules.entries) {
    final id = entry.key;
    final raw = entry.value;
    final path = 'dialogueRules.$id';
    final issueCountBefore = issues.length;

    if (id.trim().isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.id',
          message: 'Dialogue rule id must be non-empty.',
        ),
      );
    }

    final rawTemplate = raw['template'];
    String? template;
    if (rawTemplate is! String || rawTemplate.trim().isEmpty) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.template',
          message: 'Dialogue rule "$id" must have a non-empty template.',
        ),
      );
    } else {
      template = rawTemplate;
    }

    String? clipId;
    if (raw['clipId'] != null) {
      final rawClip = raw['clipId'];
      if (rawClip is! String || rawClip.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.clipId',
            message:
                'Dialogue rule "$id" clipId must be a non-empty string when present.',
          ),
        );
      } else {
        clipId = rawClip;
      }
    }

    var cooldownTicks = 0;
    if (raw['cooldownTicks'] != null) {
      final rawCooldown = raw['cooldownTicks'];
      if (rawCooldown is! int || rawCooldown < 0) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.cooldownTicks',
            message:
                'Dialogue rule "$id" cooldownTicks must be a non-negative integer.',
          ),
        );
      } else {
        cooldownTicks = rawCooldown;
      }
    }

    String? dueWordSlot;
    if (raw['dueWordSlot'] != null) {
      final rawSlot = raw['dueWordSlot'];
      if (rawSlot is! String || rawSlot.trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.dueWordSlot',
            message:
                'Dialogue rule "$id" dueWordSlot must be a non-empty string when present.',
          ),
        );
      } else {
        dueWordSlot = rawSlot;
      }
    }

    var criteria = <String, Object?>{};
    if (raw['criteria'] != null) {
      final rawCriteria = raw['criteria'];
      if (rawCriteria is! Map) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.criteria',
            message: 'Dialogue rule "$id" criteria must be a JSON object.',
          ),
        );
      } else {
        criteria = stringKeyMap(rawCriteria);
      }
    }

    final placeholders = template == null
        ? const <_TemplatePlaceholder>[]
        : _parseTemplatePlaceholders(template, '$path.template', issues);

    if (placeholders != null) {
      _checkGradedDueWordCount(
        ruleId: id,
        path: path,
        raw: raw,
        criteria: criteria,
        dueWordSlot: dueWordSlot,
        placeholders: placeholders,
        issues: issues,
      );

      _checkMorphologicalForms(
        ruleId: id,
        path: path,
        criteria: criteria,
        placeholders: placeholders,
        items: items,
        countWords: countWords,
        issues: issues,
      );
    } else {
      // Still validate item-scoped criteria even if template braces were malformed.
      _resolveEligibleItems(
        ruleId: id,
        path: '$path.criteria',
        criteria: criteria,
        items: items,
        issues: issues,
      );
    }

    if (issues.length == issueCountBefore && template != null) {
      result.add(
        TownDialogueRule(
          id: id,
          criteria: criteria,
          template: template,
          clipId: clipId,
          cooldownTicks: cooldownTicks,
          dueWordSlot: dueWordSlot,
        ),
      );
    }
  }

  return result;
}

List<_TemplatePlaceholder>? _parseTemplatePlaceholders(
  String template,
  String path,
  List<TownPackValidationIssue> issues,
) {
  final result = <_TemplatePlaceholder>[];
  var i = 0;
  while (i < template.length) {
    final ch = template.codeUnitAt(i);
    if (ch == 0x7D /* } */ ) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: path,
          message: 'Unmatched "}" at offset $i in template "$template".',
        ),
      );
      return null;
    }
    if (ch == 0x7B /* { */ ) {
      final closeIndex = template.indexOf('}', i + 1);
      final nextOpen = template.indexOf('{', i + 1);
      if (closeIndex == -1 || (nextOpen != -1 && nextOpen < closeIndex)) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: path,
            message: 'Unmatched "{" at offset $i in template "$template".',
          ),
        );
        return null;
      }
      final inner = template.substring(i + 1, closeIndex);
      if (inner.isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: path,
            message: 'Empty placeholder "{}" in template "$template".',
          ),
        );
        return null;
      }
      final match = _placeholderInnerRe.firstMatch(inner);
      if (match == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: path,
            message: 'Invalid placeholder "{$inner}" in template "$template".',
          ),
        );
        return null;
      }
      result.add(
        _TemplatePlaceholder(root: match.group(1)!, modifier: match.group(2)),
      );
      i = closeIndex + 1;
    } else {
      i++;
    }
  }
  return result;
}

void _checkGradedDueWordCount({
  required String ruleId,
  required String path,
  required Map<String, Object?> raw,
  required Map<String, Object?> criteria,
  required String? dueWordSlot,
  required List<_TemplatePlaceholder> placeholders,
  required List<TownPackValidationIssue> issues,
}) {
  final promptKind = criteria['promptKind'];
  final isGraded =
      dueWordSlot != null ||
      raw['dueWordSlots'] != null ||
      criteria['dueWordSlots'] != null ||
      criteria['graded'] == true ||
      promptKind == 'listening' ||
      promptKind == 'speaking' ||
      placeholders.any((p) {
        final lower = p.root.toLowerCase();
        return lower.startsWith('dueword') || lower.startsWith('due_word');
      });

  if (!isGraded) return;

  if (dueWordSlot != null && _dueSlotDelimiterRe.hasMatch(dueWordSlot)) {
    issues.add(
      TownPackValidationIssue(
        code: 'multiple_due_words',
        path: '$path.dueWordSlot',
        message:
            'Graded rule "$ruleId" dueWordSlot "$dueWordSlot" contains multiple slots.',
      ),
    );
    return;
  }

  final maxDue = criteria['maxDueWords'];
  final dueCount = criteria['dueWordCount'];
  if ((maxDue is num && maxDue > 1) || (dueCount is num && dueCount > 1)) {
    issues.add(
      TownPackValidationIssue(
        code: 'multiple_due_words',
        path: '$path.criteria',
        message: 'Graded rule "$ruleId" declares more than 1 due word.',
      ),
    );
    return;
  }

  final distinctSlots = <String>{};
  if (dueWordSlot != null) {
    distinctSlots.add(dueWordSlot);
  }

  void addSlotsField(Object? value) {
    if (value is List) {
      for (final entry in value) {
        if (entry is String && entry.trim().isNotEmpty) {
          distinctSlots.add(entry.trim());
        }
      }
    } else if (value is String && value.trim().isNotEmpty) {
      for (final part in value.trim().split(_dueSlotSplitRe)) {
        if (part.isNotEmpty) {
          distinctSlots.add(part);
        }
      }
    }
  }

  addSlotsField(raw['dueWordSlots']);
  addSlotsField(criteria['dueWordSlots']);

  for (final p in placeholders) {
    if (_contextSlots.contains(p.root)) continue;
    if (p.modifier == null && _implicitItemForms.contains(p.root)) continue;
    distinctSlots.add(p.root);
  }

  if (distinctSlots.length > 1) {
    issues.add(
      TownPackValidationIssue(
        code: 'multiple_due_words',
        path: path,
        message:
            'Graded rule "$ruleId" binds ${distinctSlots.length} due word slots '
            '(${distinctSlots.join(', ')}); at most 1 is allowed.',
      ),
    );
  }
}

void _checkMorphologicalForms({
  required String ruleId,
  required String path,
  required Map<String, Object?> criteria,
  required List<_TemplatePlaceholder> placeholders,
  required Map<String, TownItem> items,
  required Map<int, Map<String, String>> countWords,
  required List<TownPackValidationIssue> issues,
}) {
  final eligibleItems = _resolveEligibleItems(
    ruleId: ruleId,
    path: '$path.criteria',
    criteria: criteria,
    items: items,
    issues: issues,
  );

  final requiredForms = <String>{};
  for (final p in placeholders) {
    if (p.modifier != null && !_contextSlots.contains(p.root)) {
      requiredForms.add(p.modifier!);
    } else if (p.modifier == null && _implicitItemForms.contains(p.root)) {
      requiredForms.add(p.root);
    }
  }

  final rawRequiredForms = criteria['requiredForms'];
  if (rawRequiredForms != null) {
    if (rawRequiredForms is! List) {
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.criteria.requiredForms',
          message:
              'Dialogue rule "$ruleId" criteria.requiredForms must be a list of strings.',
        ),
      );
    } else {
      for (var i = 0; i < rawRequiredForms.length; i++) {
        final f = rawRequiredForms[i];
        if (f is! String || f.trim().isEmpty) {
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.criteria.requiredForms[$i]',
              message:
                  'Dialogue rule "$ruleId" requiredForms entries must be non-empty strings.',
            ),
          );
        } else {
          requiredForms.add(f);
        }
      }
    }
  }

  final hasCountPlaceholder = placeholders.any((p) => p.root == 'count');
  final genderRequiredCounts = <int>[];
  if (hasCountPlaceholder) {
    for (var n = 1; n <= 5; n++) {
      final formsForN = countWords[n];
      if (formsForN == null) {
        issues.add(
          TownPackValidationIssue(
            code: 'missing_morphological_form',
            path: path,
            message:
                'Rule "$ruleId" uses {count}, but countWords[$n] is missing.',
          ),
        );
      } else if (!formsForN.containsKey('default')) {
        genderRequiredCounts.add(n);
      }
    }

    final hasBareItemSlot = placeholders.any(
      (p) =>
          p.modifier == null &&
          !_contextSlots.contains(p.root) &&
          !_implicitItemForms.contains(p.root),
    );
    if (hasBareItemSlot) {
      requiredForms.add('singular');
      requiredForms.add('plural');
    }
  }

  final needsMorphCheck =
      requiredForms.isNotEmpty || genderRequiredCounts.isNotEmpty;
  if (!needsMorphCheck) return;

  if (eligibleItems == null) {
    // Invalid item-scoped criteria already recorded as invalid_dialogue_rule.
    return;
  }

  if (eligibleItems.isEmpty) {
    issues.add(
      TownPackValidationIssue(
        code: 'missing_morphological_form',
        path: path,
        message:
            'Rule "$ruleId" requires morphological forms (${requiredForms.join(', ')}), '
            'but no eligible items match its criteria.',
      ),
    );
    return;
  }

  for (final item in eligibleItems) {
    for (final form in requiredForms) {
      if ((item.forms[form] ?? '').trim().isEmpty) {
        issues.add(
          TownPackValidationIssue(
            code: 'missing_morphological_form',
            path: '$path.forms.$form',
            message:
                'Rule "$ruleId" requires form "$form", missing on eligible item "${item.id}".',
          ),
        );
      }
    }

    if (genderRequiredCounts.isNotEmpty) {
      final itemGender = (item.forms['gender'] ?? '').trim();
      for (final n in genderRequiredCounts) {
        final countMap = countWords[n]!;
        if (itemGender.isEmpty || !countMap.containsKey(itemGender)) {
          issues.add(
            TownPackValidationIssue(
              code: 'missing_morphological_form',
              path: '$path.forms.gender',
              message:
                  'Rule "$ruleId" uses {count} and countWords[$n] lacks "default", '
                  'so item "${item.id}" needs a "gender" form matching one of '
                  '(${countMap.keys.join(', ')}).',
            ),
          );
        }
      }
    }
  }
}

List<TownItem>? _resolveEligibleItems({
  required String ruleId,
  required String path,
  required Map<String, Object?> criteria,
  required Map<String, TownItem> items,
  required List<TownPackValidationIssue> issues,
}) {
  var criteriaValid = true;

  String? requiredItemId;
  if (criteria.containsKey('itemId') && criteria['itemId'] != null) {
    final rawId = criteria['itemId'];
    if (rawId is! String || rawId.trim().isEmpty || !items.containsKey(rawId)) {
      criteriaValid = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.itemId',
          message:
              'Dialogue rule "$ruleId" references unknown itemId "$rawId".',
        ),
      );
    } else {
      requiredItemId = rawId;
    }
  }

  Set<String>? requiredItemIds;
  if (criteria.containsKey('itemIds') && criteria['itemIds'] != null) {
    final rawIds = criteria['itemIds'];
    if (rawIds is! List) {
      criteriaValid = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.itemIds',
          message:
              'Dialogue rule "$ruleId" criteria.itemIds must be a list of strings.',
        ),
      );
    } else {
      final ids = <String>{};
      for (var i = 0; i < rawIds.length; i++) {
        final entryId = rawIds[i];
        if (entryId is! String ||
            entryId.trim().isEmpty ||
            !items.containsKey(entryId)) {
          criteriaValid = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.itemIds[$i]',
              message:
                  'Dialogue rule "$ruleId" references unknown itemIds entry "$entryId".',
            ),
          );
        } else {
          ids.add(entryId);
        }
      }
      requiredItemIds = ids;
    }
  }

  Set<String>? readStringOrList(String key) {
    if (!criteria.containsKey(key) || criteria[key] == null) return null;
    final val = criteria[key];
    if (val is String) {
      if (val.trim().isEmpty) {
        criteriaValid = false;
        issues.add(
          TownPackValidationIssue(
            code: 'invalid_dialogue_rule',
            path: '$path.$key',
            message: 'Dialogue rule "$ruleId" criteria.$key must be non-empty.',
          ),
        );
        return null;
      }
      return {val};
    }
    if (val is List) {
      final set = <String>{};
      for (var i = 0; i < val.length; i++) {
        final elem = val[i];
        if (elem is! String || elem.trim().isEmpty) {
          criteriaValid = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.$key[$i]',
              message:
                  'Dialogue rule "$ruleId" criteria.$key entries must be non-empty strings.',
            ),
          );
        } else {
          set.add(elem);
        }
      }
      return set;
    }
    criteriaValid = false;
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_dialogue_rule',
        path: '$path.$key',
        message:
            'Dialogue rule "$ruleId" criteria.$key must be a string or list of strings.',
      ),
    );
    return null;
  }

  final kinds = readStringOrList('itemKind');
  final levels = readStringOrList('itemLevel');
  final areas = readStringOrList('itemArea');
  final situations = readStringOrList('itemSituationId');
  final tiers = readStringOrList('itemSpeakingTier');

  String? singleTag;
  if (criteria.containsKey('itemTag') && criteria['itemTag'] != null) {
    final rawTag = criteria['itemTag'];
    if (rawTag is! String || rawTag.trim().isEmpty) {
      criteriaValid = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.itemTag',
          message:
              'Dialogue rule "$ruleId" criteria.itemTag must be a non-empty string.',
        ),
      );
    } else {
      singleTag = rawTag;
    }
  }

  Set<String>? multiTags;
  if (criteria.containsKey('itemTags') && criteria['itemTags'] != null) {
    final rawTags = criteria['itemTags'];
    if (rawTags is! List) {
      criteriaValid = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.itemTags',
          message:
              'Dialogue rule "$ruleId" criteria.itemTags must be a list of strings.',
        ),
      );
    } else {
      final tags = <String>{};
      for (var i = 0; i < rawTags.length; i++) {
        final t = rawTags[i];
        if (t is! String || t.trim().isEmpty) {
          criteriaValid = false;
          issues.add(
            TownPackValidationIssue(
              code: 'invalid_dialogue_rule',
              path: '$path.itemTags[$i]',
              message:
                  'Dialogue rule "$ruleId" criteria.itemTags entries must be non-empty strings.',
            ),
          );
        } else {
          tags.add(t);
        }
      }
      multiTags = tags;
    }
  }

  bool? isCore;
  if (criteria.containsKey('itemIsCore') && criteria['itemIsCore'] != null) {
    final rawCore = criteria['itemIsCore'];
    if (rawCore is! bool) {
      criteriaValid = false;
      issues.add(
        TownPackValidationIssue(
          code: 'invalid_dialogue_rule',
          path: '$path.itemIsCore',
          message:
              'Dialogue rule "$ruleId" criteria.itemIsCore must be a boolean.',
        ),
      );
    } else {
      isCore = rawCore;
    }
  }

  if (!criteriaValid) return null;

  return [
    for (final item in items.values)
      if ((requiredItemId == null || item.id == requiredItemId) &&
          (requiredItemIds == null || requiredItemIds.contains(item.id)) &&
          (kinds == null || kinds.contains(item.kind.name)) &&
          (levels == null || levels.contains(item.level.name)) &&
          (areas == null ||
              (item.area != null && areas.contains(item.area!.name))) &&
          (situations == null ||
              (item.situationId != null &&
                  situations.contains(item.situationId))) &&
          (tiers == null || tiers.contains(item.speakingTier.name)) &&
          (singleTag == null || item.tags.contains(singleTag)) &&
          (multiTags == null || item.tags.containsAll(multiTags)) &&
          (isCore == null || item.isCore == isCore))
        item,
  ];
}

final class _TemplatePlaceholder {
  const _TemplatePlaceholder({required this.root, this.modifier});

  final String root;
  final String? modifier;
}
