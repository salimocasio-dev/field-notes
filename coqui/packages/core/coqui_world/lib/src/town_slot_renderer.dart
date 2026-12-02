import 'package:coqui_contracts/coqui_contracts.dart';

/// Language-agnostic, table-driven renderer for inflected Town dialogue
/// templates.
final class SlotRenderer {
  const SlotRenderer(this.pack);

  final TownPack pack;

  /// Matches `{root}`, `{root:modifier}`, and `{root.modifier}` placeholders.
  static final RegExp placeholderPattern = RegExp(
    r'\{([A-Za-z_][A-Za-z0-9_]*)(?:[:.]([A-Za-z_][A-Za-z0-9_]*))?\}',
  );

  /// Reserved context slot roots that do not represent a due vocabulary item.
  static const Set<String> contextSlots = {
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

  /// Implicit item form slot roots that resolve directly against the bound item.
  static const Set<String> implicitItemForms = {
    'singular',
    'plural',
    'dual',
    'dualAcc',
    'definite',
    'indefinite',
    'gender',
    'article',
    'measureWord',
    'measurePlural',
    'measureDual',
    'measureDualAcc',
    'elided',
    'partitive',
    'sg',
    'pl',
  };

  static const Set<String> _measureModifiers = {
    'measureWord',
    'measurePlural',
    'measureDual',
    'measureDualAcc',
  };

  /// Returns `'sg'`, `'dual'`, or `'pl'` for [count].
  static String agreementTagForCount(int? count, {bool supportsDual = false}) {
    if (count == null || count == 1) return 'sg';
    if (count == 2 && supportsDual) return 'dual';
    return 'pl';
  }

  /// Convenience helper equivalent to `SlotRenderer(pack).render(...)`.
  static String renderTemplate(
    TownPack pack,
    String template, {
    TownItem? item,
    String? dueWordSlot,
    int? count,
    bool? useMeasure,
    TownItem? verbItem,
    String? speakerId,
    String? speakerName,
    String? playerName,
    String? buildingId,
    String? placeName,
    String? roomId,
    TownTimeBlock? timeBlock,
    int? townDay,
    int? money,
    int? price,
    Map<String, String> extraSlots = const {},
  }) => SlotRenderer(pack).render(
    template,
    item: item,
    dueWordSlot: dueWordSlot,
    count: count,
    useMeasure: useMeasure,
    verbItem: verbItem,
    speakerId: speakerId,
    speakerName: speakerName,
    playerName: playerName,
    buildingId: buildingId,
    placeName: placeName,
    roomId: roomId,
    timeBlock: timeBlock,
    townDay: townDay,
    money: money,
    price: price,
    extraSlots: extraSlots,
  );

  /// Renders [template] using [pack] lookup tables and supplied slot context.
  String render(
    String template, {
    TownItem? item,
    String? dueWordSlot,
    int? count,
    bool? useMeasure,
    TownItem? verbItem,
    String? speakerId,
    String? speakerName,
    String? playerName,
    String? buildingId,
    String? placeName,
    String? roomId,
    TownTimeBlock? timeBlock,
    int? townDay,
    int? money,
    int? price,
    Map<String, String> extraSlots = const {},
  }) {
    final declaredSlot = dueWordSlot?.trim();
    if (!template.contains('{')) return template;

    var templateUsesMeasure = false;
    if (item != null && useMeasure == null && template.contains('measure')) {
      for (final match in placeholderPattern.allMatches(template)) {
        final root = match.group(1)!;
        final modifier = match.group(2);
        if ((modifier != null && _measureModifiers.contains(modifier)) ||
            (modifier == null && _measureModifiers.contains(root))) {
          templateUsesMeasure = true;
          break;
        }
      }
    }

    final usingMeasure =
        item != null &&
        _shouldUseMeasure(
          item,
          useMeasure: useMeasure,
          templateUsesMeasure: templateUsesMeasure,
          hasCount: count != null,
        );

    return template.replaceAllMapped(placeholderPattern, (match) {
      final root = match.group(1)!;
      final modifier = match.group(2);

      if (root == 'count') {
        if (count == null) {
          if (modifier == null && extraSlots.containsKey('count')) {
            return extraSlots['count']!;
          }
          return match.group(0)!;
        }
        return _resolveCount(
          count,
          modifier: modifier,
          item: item,
          usingMeasure: usingMeasure,
        );
      }

      if (root == 'item' ||
          (declaredSlot != null &&
              declaredSlot.isNotEmpty &&
              root == declaredSlot)) {
        if (item == null) return match.group(0)!;
        return _resolveItemSlot(
          item,
          modifier: modifier,
          count: count,
          usingMeasure: usingMeasure,
        );
      }

      if (root == 'article' && modifier == null) {
        if (item == null) return match.group(0)!;
        return _resolveArticle(item, count: count, usingMeasure: usingMeasure);
      }

      if (root == 'verb' || root == 'agree') {
        return _resolveVerbOrAgree(
          match.group(0)!,
          modifier: modifier,
          count: count,
          item: item,
          verbItem: verbItem,
        );
      }

      if (modifier == null && extraSlots.containsKey(root)) {
        return extraSlots[root]!;
      }

      if (root == 'speaker' || root == 'npc') {
        return speakerName ??
            (speakerId == null ? null : pack.npcs[speakerId]?.name) ??
            match.group(0)!;
      }
      if (root == 'player') {
        return playerName ?? match.group(0)!;
      }
      if (root == 'place' || root == 'building') {
        return placeName ?? buildingId ?? match.group(0)!;
      }
      if (root == 'room') {
        return roomId ?? match.group(0)!;
      }
      if (root == 'timeBlock') {
        return timeBlock?.name ?? match.group(0)!;
      }
      if (root == 'day') {
        return townDay?.toString() ?? match.group(0)!;
      }
      if (root == 'money') {
        return money?.toString() ?? match.group(0)!;
      }
      if (root == 'price') {
        return price?.toString() ?? match.group(0)!;
      }

      if (item != null &&
          modifier == null &&
          implicitItemForms.contains(root)) {
        return _resolveItemSlot(
          item,
          modifier: root,
          count: count,
          usingMeasure: usingMeasure,
        );
      }

      final refItem = pack.items[root];
      if (refItem != null) {
        if (modifier != null) {
          return _nonEmpty(refItem.forms[modifier]) ?? refItem.lemma;
        }
        if (refItem.kind == ItemKind.verbForm ||
            refItem.forms.containsKey('sg') ||
            refItem.forms.containsKey('pl') ||
            refItem.forms.containsKey('dual')) {
          return _resolveAgreementMap(
                refItem.forms,
                count,
                fallback: refItem.lemma,
              ) ??
              refItem.lemma;
        }
        return _nonEmpty(refItem.forms['singular']) ?? refItem.lemma;
      }

      if (modifier == null) {
        final signAgreement = _resolvePrefixedAgreement(
          pack.signs,
          root,
          count,
        );
        if (signAgreement != null) return signAgreement;
        final directSign = _nonEmpty(pack.signs[root]);
        if (directSign != null) return directSign;
      }

      if (item != null && modifier != null) {
        return _nonEmpty(item.forms[modifier]) ?? item.lemma;
      }

      return match.group(0)!;
    });
  }

  static const List<String> _measurePresenceFormKeys = [
    'measureWord',
    'measurePlural',
    'measureDual',
    'measureDualAcc',
    'measureGender',
  ];

  bool _shouldUseMeasure(
    TownItem item, {
    required bool? useMeasure,
    required bool templateUsesMeasure,
    required bool hasCount,
  }) {
    if (useMeasure != null) return useMeasure;
    if (templateUsesMeasure) return true;
    if (!hasCount) return false;
    final hasMeasureForm = _measurePresenceFormKeys.any(
      (key) => _nonEmpty(item.forms[key]) != null,
    );
    if (!hasMeasureForm) return false;
    if (item.tags.contains('measurable')) return true;
    return !item.tags.contains('countable');
  }

  String _resolveCount(
    int count, {
    required String? modifier,
    required TownItem? item,
    required bool usingMeasure,
  }) {
    final formsForCount = pack.countWords[count];
    if (formsForCount != null) {
      if (modifier != null) {
        final direct = _nonEmpty(formsForCount[modifier]);
        if (direct != null) return direct;
      }

      if (item != null) {
        final sortedTags = item.tags.toList()..sort();
        if (usingMeasure) {
          for (final formKey in const [
            'measureGender',
            'measureClassifier',
            'classifier',
          ]) {
            final lookup = _nonEmpty(item.forms[formKey]);
            if (lookup != null) {
              final resolved = _nonEmpty(formsForCount[lookup]);
              if (resolved != null) return resolved;
            }
          }
          for (final tag in sortedTags) {
            if (!tag.startsWith('measure_')) continue;
            final direct = _nonEmpty(formsForCount[tag]);
            if (direct != null) return direct;
            final strippedKey = tag.substring(8);
            if (strippedKey.isNotEmpty) {
              final stripped = _nonEmpty(formsForCount[strippedKey]);
              if (stripped != null) return stripped;
            }
          }
        }

        for (final formKey in const ['countForm', 'classifier']) {
          final lookup = _nonEmpty(item.forms[formKey]);
          if (lookup != null) {
            final resolved = _nonEmpty(formsForCount[lookup]);
            if (resolved != null) return resolved;
          }
        }
        for (final tag in sortedTags) {
          final resolved = _nonEmpty(formsForCount[tag]);
          if (resolved != null) return resolved;
        }
        final gender = _nonEmpty(item.forms['gender']);
        if (gender != null) {
          final resolved = _nonEmpty(formsForCount[gender]);
          if (resolved != null) return resolved;
        }
      }

      final fallback = _nonEmpty(formsForCount['default']);
      if (fallback != null) return fallback;
    }

    return _nonEmpty(pack.digitWords['$count']) ?? '$count';
  }

  String _resolveItemSlot(
    TownItem item, {
    required String? modifier,
    required int? count,
    required bool usingMeasure,
  }) {
    if (modifier != null) {
      if (modifier == 'agree' || modifier == 'verb') {
        if (count == 2) {
          final dual = _nonEmpty(item.forms['dual']);
          if (dual != null) return dual;
        }
        if (count == null || count == 1) {
          return _nonEmpty(item.forms['sg']) ??
              _nonEmpty(item.forms['singular']) ??
              item.lemma;
        }
        return _nonEmpty(item.forms['pl']) ??
            _nonEmpty(item.forms['plural']) ??
            item.lemma;
      }
      if (modifier == 'dualAcc') {
        if (usingMeasure) {
          final measureDualAcc = _nonEmpty(item.forms['measureDualAcc']);
          if (measureDualAcc != null) return measureDualAcc;
        }
        return _nonEmpty(item.forms['dualAcc']) ??
            (usingMeasure ? _nonEmpty(item.forms['measureDual']) : null) ??
            _nonEmpty(item.forms['dual']) ??
            item.lemma;
      }
      if (modifier == 'measureDualAcc') {
        return _nonEmpty(item.forms['measureDualAcc']) ??
            _nonEmpty(item.forms['dualAcc']) ??
            _nonEmpty(item.forms['measureDual']) ??
            _nonEmpty(item.forms['dual']) ??
            item.lemma;
      }
      if (modifier == 'measureDual') {
        return _nonEmpty(item.forms['measureDual']) ??
            _nonEmpty(item.forms['dual']) ??
            item.lemma;
      }
      if (modifier == 'measurePlural') {
        return _nonEmpty(item.forms['measurePlural']) ??
            _nonEmpty(item.forms['plural']) ??
            item.lemma;
      }
      return _nonEmpty(item.forms[modifier]) ?? item.lemma;
    }

    if (usingMeasure) {
      if (count == 2) {
        final measureDual =
            _nonEmpty(item.forms['measureDual']) ??
            _nonEmpty(item.forms['dual']);
        if (measureDual != null) return measureDual;
      }
      if (count != null && count != 1) {
        final measurePlural =
            _nonEmpty(item.forms['measurePlural']) ??
            _nonEmpty(item.forms['plural']);
        if (measurePlural != null) return measurePlural;
      }
      final measureWord = _nonEmpty(item.forms['measureWord']);
      if (measureWord != null) return measureWord;
    }

    if (count == 2) {
      final dual = _nonEmpty(item.forms['dual']);
      if (dual != null) return dual;
    }
    if (count != null && count != 1) {
      final plural = _nonEmpty(item.forms['plural']);
      if (plural != null) return plural;
    }
    return _nonEmpty(item.forms['singular']) ?? item.lemma;
  }

  String _resolveArticle(
    TownItem item, {
    required int? count,
    required bool usingMeasure,
  }) {
    if (usingMeasure) {
      final measureArticle = _nonEmpty(item.forms['measureArticle']);
      if (measureArticle != null) return measureArticle;
    }
    if (count == 2) {
      final articleDual = _nonEmpty(item.forms['articleDual']);
      if (articleDual != null) return articleDual;
    }
    if (count != null && count != 1) {
      final articlePlural = _nonEmpty(item.forms['articlePlural']);
      if (articlePlural != null) return articlePlural;
    }
    return _nonEmpty(item.forms['article']) ?? item.lemma;
  }

  String _resolveVerbOrAgree(
    String rawPlaceholder, {
    required String? modifier,
    required int? count,
    required TownItem? item,
    required TownItem? verbItem,
  }) {
    if (modifier != null) {
      final verb = pack.items[modifier];
      if (verb != null) {
        return _resolveAgreementMap(verb.forms, count, fallback: verb.lemma) ??
            verb.lemma;
      }

      final signAgreement = _resolvePrefixedAgreement(
        pack.signs,
        modifier,
        count,
      );
      if (signAgreement != null) return signAgreement;

      if (item != null) {
        final itemAgreement = _resolveItemFormAgreement(
          item.forms,
          modifier,
          count,
        );
        if (itemAgreement != null) return itemAgreement;
      }

      return rawPlaceholder;
    }

    if (verbItem != null) {
      final fromVerb = _resolveAgreementMap(
        verbItem.forms,
        count,
        fallback: verbItem.lemma,
      );
      if (fromVerb != null) return fromVerb;
    }

    if (item != null) {
      final fromItem = _resolveAgreementMap(item.forms, count);
      if (fromItem != null) return fromItem;
    }

    return rawPlaceholder;
  }

  String? _resolveAgreementMap(
    Map<String, String> forms,
    int? count, {
    String? fallback,
  }) {
    if (count == 2) {
      final dual = _nonEmpty(forms['dual']);
      if (dual != null) return dual;
    }
    if (count == null || count == 1) {
      final sg = _nonEmpty(forms['sg']);
      if (sg != null) return sg;
    } else {
      final pl = _nonEmpty(forms['pl']);
      if (pl != null) return pl;
    }
    return _nonEmpty(forms['sg']) ?? _nonEmpty(forms['default']) ?? fallback;
  }

  String? _resolvePrefixedAgreement(
    Map<String, String> map,
    String key,
    int? count,
  ) {
    if (count == 2) {
      final dual = _nonEmpty(map['$key.dual']) ?? _nonEmpty(map['${key}_dual']);
      if (dual != null) return dual;
    }
    final tag = agreementTagForCount(count);
    return _nonEmpty(map['$key.$tag']) ?? _nonEmpty(map['${key}_$tag']);
  }

  String? _resolveItemFormAgreement(
    Map<String, String> forms,
    String key,
    int? count,
  ) {
    if (count == 2) {
      final dual = _nonEmpty(forms['${key}_dual']);
      if (dual != null) return dual;
    }
    final tag = agreementTagForCount(count);
    return _nonEmpty(forms['${key}_$tag']);
  }

  String? _nonEmpty(String? value) =>
      value != null && value.trim().isNotEmpty ? value : null;
}
