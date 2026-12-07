/// What shows that a word is one he added: the badge, and the start screen's card of the review's first words
/// (docs/proyecto/noche/Noche-Repaso-Inicio.dc.html).
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show LanguageLayout;
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:material_ui/material_ui.dart';

/// "You added this", in an outline.
class AddedBadge extends StatelessWidget {
  const AddedBadge({super.key});

  static const double padX = 10;
  static const double padY = 4;
  static const double border = 1;

  static final TextStyle style = NocheType.tabLabelOn.copyWith(
    color: NocheColors.listening,
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.symmetric(
      horizontal: padX,
      vertical: padY,
    ),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(NocheSize.chipRadius),
      border: Border.all(color: NocheColors.listening, width: border),
    ),
    child: Text(
      RepasoStrings.youAdded,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      style: style,
    ),
  );
}

/// "IN THIS REVIEW": the first words with what they mean, and how many more.
class RepasoStartCardView extends StatelessWidget {
  const RepasoStartCardView({
    super.key,
    required this.card,
    required this.language,
  });

  final RepasoStartCard card;
  final Language language;

  static const double _row = 52;

  Widget _word(RepasoStartRow r) => Container(
    constraints: const BoxConstraints(minHeight: _row),
    padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: NocheColors.lessonBorder)),
    ),
    alignment: AlignmentDirectional.centerStart,
    // the badge goes under the word when there is no room beside it
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.word,
                textDirection: language.uiTextDirection,
                locale: language.uiLocale,
                style: NocheType.forScript(
                  NocheType.rowTitle,
                  language.script,
                ).copyWith(color: NocheColors.text),
              ),
              if (r.meaning != null)
                Text(
                  r.meaning!,
                  textDirection: TextDirection.ltr,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
            ],
          ),
          if (r.added) const AddedBadge(),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('review-start-card'),
    padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
    decoration: BoxDecoration(
      color: NocheColors.lessonPanel,
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      border: Border.all(color: NocheColors.lessonBorder),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          RepasoStrings.inThisReview,
          style: NocheType.labelStrong.copyWith(color: NocheColors.label),
        ),
        Directionality(
          textDirection: language.uiTextDirection,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final r in card.rows) _word(r)],
          ),
        ),
        if (card.more > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8, bottom: 4),
            child: Text(
              RepasoStrings.andMore(card.more),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ),
      ],
    ),
  );
}
