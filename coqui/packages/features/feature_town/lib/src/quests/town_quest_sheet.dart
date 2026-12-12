import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/first_quest_help.dart';
import 'package:feature_town/src/room/first_quest_tips.dart';
import 'package:feature_town/src/town_item_icons.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Widget keys for [TownQuestSheet].
abstract final class TownQuestKeys {
  static const Key questSheetKey = ValueKey<String>('town_quest_sheet');
  static const Key questCloseButtonKey = ValueKey<String>(
    'town_quest_close_button',
  );
  static const Key questWordMeaningKey = ValueKey<String>(
    'town_quest_word_meaning',
  );

  static Key questCardKey(String id) => ValueKey<String>('town_quest_card_$id');
  static Key questCheckKey(String id) =>
      ValueKey<String>('town_quest_check_$id');
  static Key questStrikeKey(String id) =>
      ValueKey<String>('town_quest_strike_$id');
  static Key questIconKey(String questId, String itemId) =>
      ValueKey<String>('town_quest_icon_${questId}_$itemId');

  /// The tappable box round a card's picture.
  static Key questPictureKey(String questId, String itemId) =>
      ValueKey<String>('town_quest_picture_${questId}_$itemId');
}

/// Display model for one Noche Quest Card inside [TownQuestSheet].
final class TownQuestCardItem {
  TownQuestCardItem({
    required this.id,
    required this.sentence,
    List<String> iconItemIds = const <String>[],
    required this.isDone,
    this.isCheeky = false,
    this.iconOnly = false,
  }) : iconItemIds = List.unmodifiable(iconItemIds.take(2));

  final String id;
  final String sentence;
  final List<String> iconItemIds;
  final bool isDone;
  final bool isCheeky;
  final bool iconOnly;

  /// One item per card, in order. A card whose sentence [pack] lacks is left
  /// out unless [QuestCard.iconOnly] is true.
  static List<TownQuestCardItem> fromCards(
    List<QuestCard> cards,
    TownPack pack, {
    CharacterSex learnerSex = CharacterSex.male,
  }) => List.unmodifiable([
    for (final card in cards)
      if (card.iconOnly ||
          resolveCardTitle(card.labelKey, pack, learnerSex: learnerSex) != null)
        TownQuestCardItem(
          id: card.id,
          sentence: card.iconOnly
              ? ''
              : (resolveCardTitle(
                      card.labelKey,
                      pack,
                      learnerSex: learnerSex,
                    ) ??
                    ''),
          iconItemIds: card.iconItemIds,
          isDone: card.isDone,
          isCheeky: card.isCheeky,
          iconOnly: card.iconOnly,
        ),
  ]);

  /// Resolves [key] from [pack.signs] or falls back to matching dialogue rules.
  static String? resolveCardTitle(
    String key,
    TownPack pack, {
    CharacterSex learnerSex = CharacterSex.male,
  }) {
    final direct = pack.signs[key]?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final genderTag = learnerSex == CharacterSex.female ? 'girl' : 'boy';
    for (final rule in pack.dialogueRules) {
      final beat = rule.criteria['beat'];
      final ruleGender = rule.criteria['learnerGender'];
      if (beat == key && (ruleGender == null || ruleGender == genderTag)) {
        final trimmed = rule.template.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    }
    final genderedKey = '${key}_$genderTag';
    for (final rule in pack.dialogueRules) {
      final beat = rule.criteria['beat'];
      final ruleGender = rule.criteria['learnerGender'];
      if (beat == genderedKey &&
          (ruleGender == null || ruleGender == genderTag)) {
        final trimmed = rule.template.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    }
    for (final rule in pack.dialogueRules) {
      if (rule.id == key) {
        final trimmed = rule.template.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    }
    return null;
  }
}

/// Minimal Noche Quest Cards bottom sheet with word-tappable target-language
/// sentences, completion checks/strikethroughs, and up to 2 prop pictures.
class TownQuestSheet extends StatelessWidget {
  const TownQuestSheet({
    super.key,
    required this.items,
    required this.script,
    required this.dir,
    required this.locale,
    required this.onTapWord,
    this.resolveItemSprite,
    this.itemLabel,
    this.onTapPicture,
    this.onTapCard,
    this.selectedWordMeaning,
    this.onClose,
    this.wrapInNocheSheet = true,
  });

  final List<TownQuestCardItem> items;
  final String script;
  final TextDirection dir;
  final Locale locale;
  final void Function(String word, {String? fullSubtitle, int? wordIndex})
  onTapWord;
  final Sprite? Function(String itemId)? resolveItemSprite;

  /// The spoken name of an item, for the picture's label.
  final String Function(String itemId)? itemLabel;

  /// A tap on a card's picture; null leaves the pictures plain.
  final void Function(String itemId)? onTapPicture;

  /// A tap on an `iconOnly` card; closes the sheet and handles [questId].
  final void Function(String questId)? onTapCard;
  final String? selectedWordMeaning;
  final VoidCallback? onClose;
  final bool wrapInNocheSheet;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      key: TownQuestKeys.questSheetKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _QuestSheetHeader(onClose: onClose),
        if (selectedWordMeaning != null && selectedWordMeaning!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: TownQuestKeys.questWordMeaningKey,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: NocheColors.chip,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              child: Text(
                selectedWordMeaning!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 12),
            child: Text(
              TownWording.questSheetEmpty,
              style: NocheType.body.copyWith(color: NocheColors.label),
            ),
          )
        else
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _TownQuestCard(
              item: items[i],
              script: script,
              dir: dir,
              locale: locale,
              onTapWord: onTapWord,
              resolveItemSprite: resolveItemSprite,
              itemLabel: itemLabel,
              onTapPicture: onTapPicture,
              onTapCard: onTapCard,
            ),
          ],
      ],
    );

    if (!wrapInNocheSheet) {
      return Directionality(textDirection: dir, child: body);
    }

    return Directionality(
      textDirection: dir,
      child: NocheSheet(onClose: onClose, showCloseButton: false, child: body),
    );
  }
}

/// Opens [TownQuestSheet] inside a modal [NocheSheet] overlay.
Future<void> showTownQuestSheet(
  BuildContext context, {
  required List<TownQuestCardItem> items,
  required String script,
  required TextDirection dir,
  required Locale locale,
  required void Function(String word, {String? fullSubtitle, int? wordIndex})
  onTapWord,
  Sprite? Function(String itemId)? resolveItemSprite,
  TownItemIcons? itemIcons,
  String Function(String itemId)? itemLabel,
  void Function(String itemId)? onTapPicture,
  void Function(String questId)? onTapCard,
  String? selectedWordMeaning,
  ValueListenable<String?>? selectedWordMeaningListenable,
  FirstQuestTips? tips,
  Listenable? itemsListenable,
  List<TownQuestCardItem> Function()? itemsBuilder,
}) {
  final resolver =
      resolveItemSprite ?? (itemIcons != null ? (id) => itemIcons[id] : null);
  return showNocheSheet<void>(
    context,
    showCloseButton: false,
    builder: (ctx, close) {
      Widget buildSheet(String? meaning) => TownQuestSheet(
        items: itemsBuilder != null ? itemsBuilder() : items,
        script: script,
        dir: dir,
        locale: locale,
        onTapWord: onTapWord,
        resolveItemSprite: resolver,
        itemLabel: itemLabel,
        onTapPicture: onTapPicture == null
            ? null
            : (itemId) {
                close();
                onTapPicture(itemId);
              },
        onTapCard: onTapCard == null
            ? null
            : (questId) {
                close();
                onTapCard(questId);
              },
        selectedWordMeaning: meaning,
        onClose: close,
        wrapInNocheSheet: false,
      );

      Widget buildWithMeaning() {
        final listenable = selectedWordMeaningListenable;
        if (listenable == null) return buildSheet(selectedWordMeaning);
        return ValueListenableBuilder<String?>(
          valueListenable: listenable,
          builder: (_, meaning, _) => buildSheet(meaning),
        );
      }

      final tasks = itemsListenable == null
          ? buildWithMeaning()
          : ListenableBuilder(
              listenable: itemsListenable,
              builder: (_, _) => buildWithMeaning(),
            );
      if (tips == null) return tasks;
      return QuestHelp(tips: tips, tasks: tasks, close: close);
    },
  );
}

class _QuestSheetHeader extends StatelessWidget {
  const _QuestSheetHeader({this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: NocheSize.touch,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Spacer(),
          if (onClose != null)
            Semantics(
              button: true,
              label: TownWording.closeLabel,
              excludeSemantics: true,
              onTap: onClose,
              child: GestureDetector(
                key: TownQuestKeys.questCloseButtonKey,
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                child: const SizedBox(
                  width: NocheSize.touch,
                  height: NocheSize.touch,
                  child: Center(
                    child: NocheIcon(
                      NocheIcons.close,
                      size: 24,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TownQuestCard extends StatelessWidget {
  const _TownQuestCard({
    required this.item,
    required this.script,
    required this.dir,
    required this.locale,
    required this.onTapWord,
    this.resolveItemSprite,
    this.itemLabel,
    this.onTapPicture,
    this.onTapCard,
  });

  final TownQuestCardItem item;
  final String script;
  final TextDirection dir;
  final Locale locale;
  final void Function(String word, {String? fullSubtitle, int? wordIndex})
  onTapWord;
  final Sprite? Function(String itemId)? resolveItemSprite;
  final String Function(String itemId)? itemLabel;
  final void Function(String itemId)? onTapPicture;
  final void Function(String questId)? onTapCard;

  @override
  Widget build(BuildContext context) {
    final bg = item.isDone ? NocheColors.panel : NocheColors.chip;
    final textColor = item.isDone ? NocheColors.label : NocheColors.text;
    final words = item.sentence
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

    final wordStyle = NocheType.forScript(NocheType.bodySmall, script).copyWith(
      color: textColor,
      decoration: item.isDone
          ? TextDecoration.lineThrough
          : TextDecoration.none,
      decorationColor: NocheColors.label,
    );

    Widget wordsWrap = Wrap(
      textDirection: dir,
      spacing: 4,
      runSpacing: 2,
      children: [
        for (var i = 0; i < words.length; i++)
          () {
            final stripped = TownWordLookup.stripSurroundingPunctuation(
              words[i],
            );
            final token = stripped.isNotEmpty ? stripped : words[i];
            void handleTap() =>
                onTapWord(token, fullSubtitle: item.sentence, wordIndex: i);
            return Semantics(
              button: true,
              label: words[i],
              excludeSemantics: true,
              onTap: handleTap,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: handleTap,
                child: Text(
                  words[i],
                  textDirection: dir,
                  locale: locale,
                  style: wordStyle,
                ),
              ),
            );
          }(),
      ],
    );

    if (item.isDone) {
      wordsWrap = KeyedSubtree(
        key: TownQuestKeys.questStrikeKey(item.id),
        child: wordsWrap,
      );
    }

    final icons = item.iconItemIds.take(2).toList();

    if (item.iconOnly) {
      final VoidCallback? tapHandler = onTapCard != null
          ? () => onTapCard!(item.id)
          : null;
      return Semantics(
        button: true,
        label: TownWording.questCardTapSemantic,
        excludeSemantics: true,
        onTap: tapHandler,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tapHandler,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Container(
              key: TownQuestKeys.questCardKey(item.id),
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 10,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _QuestStatusCircle(questId: item.id, isDone: item.isDone),
                  const Spacer(),
                  for (final itemId in icons) ...[
                    const SizedBox(width: 6),
                    _QuestPropThumbnail(
                      questId: item.id,
                      itemId: itemId,
                      sprite: resolveItemSprite?.call(itemId),
                      label: itemLabel?.call(itemId) ?? itemId,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      child: Container(
        key: TownQuestKeys.questCardKey(item.id),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 10,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
          border: Border.all(color: NocheColors.line, width: 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _QuestStatusCircle(questId: item.id, isDone: item.isDone),
            const SizedBox(width: 8),
            Expanded(child: wordsWrap),
            for (final itemId in icons) ...[
              const SizedBox(width: 6),
              _QuestPropThumbnail(
                questId: item.id,
                itemId: itemId,
                sprite: resolveItemSprite?.call(itemId),
                label: itemLabel?.call(itemId) ?? itemId,
                onTap: onTapPicture == null
                    ? null
                    : () => onTapPicture!(itemId),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuestStatusCircle extends StatelessWidget {
  const _QuestStatusCircle({required this.questId, required this.isDone});

  final String questId;
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final statusLabel = isDone
        ? TownWording.questCardDoneLabel
        : TownWording.questCardActiveLabel;
    if (!isDone) {
      return Semantics(
        label: statusLabel,
        excludeSemantics: true,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: NocheColors.line, width: 1.5),
          ),
        ),
      );
    }

    return Semantics(
      label: statusLabel,
      excludeSemantics: true,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: NocheColors.right, width: 1.5),
        ),
        child: KeyedSubtree(
          key: TownQuestKeys.questCheckKey(questId),
          child: const Center(
            child: NocheIcon(
              NocheIcons.check,
              size: 14,
              color: NocheColors.right,
            ),
          ),
        ),
      ),
    );
  }
}

class _QuestPropThumbnail extends StatelessWidget {
  const _QuestPropThumbnail({
    required this.questId,
    required this.itemId,
    required this.sprite,
    required this.label,
    this.onTap,
  });

  final String questId;
  final String itemId;
  final Sprite? sprite;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final picture = Container(
      key: TownQuestKeys.questIconKey(questId, itemId),
      width: 24,
      height: 24,
      alignment: AlignmentDirectional.center,
      decoration: BoxDecoration(
        color: NocheColors.panel,
        borderRadius: BorderRadius.circular(NocheSize.grid),
        border: Border.all(color: NocheColors.line, width: 1),
      ),
      child: sprite != null
          ? SizedBox(
              width: 18,
              height: 18,
              child: PixelView(
                pixels: sprite!.px,
                width: sprite!.w,
                height: sprite!.h,
              ),
            )
          : NocheIcon(
              switch (itemId) {
                'replay' => NocheIcons.replay,
                'need_hungry' => TownIcons.hungry,
                _ => TownIcons.gear,
              },
              size: 14,
              color: NocheColors.label,
            ),
    );
    if (onTap == null) return picture;
    // The 24 px picture sits in a 48 px hit area.
    return Semantics(
      button: true,
      label: TownWording.questPictureSemantic(label),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: TownQuestKeys.questPictureKey(questId, itemId),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: NocheSize.touch,
          child: Center(child: picture),
        ),
      ),
    );
  }
}
