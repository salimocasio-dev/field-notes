/// Featured next-call card and 2-column other-calls grid for the Noche Speak tab.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/hablar_model.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Featured next-call card on the Speak tab.
class HablarNextCallCard extends StatelessWidget {
  const HablarNextCallCard({
    super.key,
    required this.featured,
    required this.previewWords,
    required this.lang,
    required this.courseLocale,
    required this.callsEntitled,
    required this.onShowLockedCallHint,
  });

  final HablarCallItem featured;
  final List<String> previewWords;
  final Language lang;
  final Locale courseLocale;
  final bool callsEntitled;
  final ValueChanged<HablarCallItem> onShowLockedCallHint;

  List<Widget> _previewWordsSection() {
    if (!callsEntitled || previewWords.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      Text(
        SpeakWording.wordsYouCanUse.toUpperCase(),
        textDirection: TextDirection.ltr,
        style: NocheType.label.copyWith(color: NocheColors.label),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final w in previewWords)
            NocheChip(
              label: CallTexts.chip(w),
              script: lang.script,
              locale: courseLocale,
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = lang.direction == LanguageDirection.rtl;
    final englishAlign = isRtl ? TextAlign.end : TextAlign.start;
    final isDone = featured.state == HablarCallState.done;
    final eyebrow =
        (isDone
                ? SpeakWording.doneCallEyebrow(
                    lang.partnerName,
                    featured.spec.minutes,
                  )
                : SpeakWording.nextCallEyebrow(
                    lang.partnerName,
                    featured.spec.minutes,
                  ))
            .toUpperCase();
    final eyebrowText = Text(
      eyebrow,
      textAlign: englishAlign,
      textDirection: TextDirection.ltr,
      style: NocheType.label.copyWith(
        color: featured.state == HablarCallState.ready
            ? NocheColors.next
            : NocheColors.label,
      ),
    );
    final titleStyle = NocheType.forScript(
      NocheType.placeTitle.copyWith(height: 36 / 32),
      lang.script,
    ).copyWith(color: NocheColors.text);

    final isLockedCard =
        !featured.canStart && featured.state != HablarCallState.tierLocked;
    if (isLockedCard) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
        child: NocheQuietLock(
          key: const Key('speak-next-call-card'),
          borderRadius: NocheSize.cardRadius,
          padding: const EdgeInsetsDirectional.all(15),
          semanticLabel: featured.lockedHintLine != null
              ? SpeakWording.lockedCallSemantic(
                  featured.spec.titleEs,
                  featured.lockedHintLine!,
                )
              : featured.spec.titleEs,
          onTap: featured.lockedHintLine != null
              ? () => onShowLockedCallHint(featured)
              : null,
          builder: (context, reasonColor) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  NocheIcon(
                    NocheIcons.lock,
                    key: const Key('speak-next-call-lock'),
                    size: 18,
                    color: reasonColor,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      eyebrow,
                      textAlign: englishAlign,
                      textDirection: TextDirection.ltr,
                      style: NocheType.label.copyWith(color: reasonColor),
                    ),
                  ),
                  if (!callsEntitled) ...[
                    const SizedBox(width: 8),
                    const NochePill.planTag(
                      key: Key('speak-plan-tag'),
                      label: SpeakWording.planTag,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                featured.spec.titleEs,
                locale: courseLocale,
                style: titleStyle.copyWith(color: reasonColor),
              ),
              const SizedBox(height: 8),
              Text(
                featured.spec.jobEn,
                textDirection: TextDirection.ltr,
                style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
              ),
              ..._previewWordsSection(),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
      child: NocheCard(
        key: const Key('speak-next-call-card'),
        padding: const EdgeInsetsDirectional.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (callsEntitled)
              eyebrowText
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: eyebrowText),
                  const SizedBox(width: 8),
                  const NochePill.planTag(
                    key: Key('speak-plan-tag'),
                    label: SpeakWording.planTag,
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Text(
              featured.spec.titleEs,
              locale: courseLocale,
              style: titleStyle,
            ),
            const SizedBox(height: 8),
            Text(
              featured.spec.jobEn,
              textDirection: TextDirection.ltr,
              style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
            ),
            ..._previewWordsSection(),
          ],
        ),
      ),
    );
  }
}

/// Two-column grid of other calls for the selected place on the Speak tab.
class HablarOtherCallsGrid extends StatelessWidget {
  const HablarOtherCallsGrid({
    super.key,
    required this.others,
    required this.lang,
    required this.courseLocale,
    required this.onStartCall,
    required this.onShowLockedCallHint,
  });

  final List<HablarCallItem> others;
  final Language lang;
  final Locale courseLocale;
  final ValueChanged<HablarCallItem> onStartCall;
  final ValueChanged<HablarCallItem> onShowLockedCallHint;

  Widget _buildCard(HablarCallItem item) {
    final isRtl = lang.direction == LanguageDirection.rtl;
    final englishAlign = isRtl ? TextAlign.end : TextAlign.start;

    if (item.state == HablarCallState.upcoming ||
        item.state == HablarCallState.soon ||
        item.state == HablarCallState.later) {
      return NocheQuietLock(
        key: Key('speak-other-call-${item.spec.id}'),
        borderRadius: NocheSize.cardRadius,
        padding: const EdgeInsetsDirectional.all(15),
        semanticLabel: SpeakWording.lockedOtherCallSemantic(
          item.spec.titleEs,
          item.lockedHintLine ?? item.cardMetaLine,
        ),
        onTap: item.lockedHintLine != null
            ? () => onShowLockedCallHint(item)
            : null,
        builder: (context, reasonColor) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.spec.titleEs,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                locale: courseLocale,
                style: NocheType.forScript(
                  NocheType.rowTitle,
                  lang.script,
                ).copyWith(color: reasonColor),
              ),
              const SizedBox(height: 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  NocheIcon(NocheIcons.lock, size: 18, color: reasonColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: NocheLtr(
                      child: Text(
                        item.cardMetaLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: englishAlign,
                        style: NocheType.body.copyWith(
                          height: 1,
                          color: reasonColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final isReachedCard =
        item.canStart || item.state == HablarCallState.tierLocked;
    final titleColor = isReachedCard ? NocheColors.text : NocheColors.label;
    final titleStyle = NocheType.forScript(
      NocheType.rowTitle,
      lang.script,
    ).copyWith(color: titleColor);
    final metaStyle = NocheType.body.copyWith(
      height: 1,
      color: NocheColors.label,
    );

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.spec.titleEs,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            locale: courseLocale,
            style: titleStyle,
          ),
          const SizedBox(height: 2),
          NocheLtr(
            child: Text(
              item.cardMetaLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: englishAlign,
              textDirection: TextDirection.ltr,
              style: metaStyle,
            ),
          ),
        ],
      ),
    );

    if (item.canStart) {
      return NocheCard(
        key: Key('speak-other-call-${item.spec.id}'),
        variant: NocheCardVariant.standard,
        padding: const EdgeInsetsDirectional.all(15),
        onPressed: () => onStartCall(item),
        semanticLabel: SpeakWording.otherCallSemantic(
          item.spec.titleEs,
          item.cardMetaLine,
        ),
        child: content,
      );
    }
    if (item.state == HablarCallState.tierLocked) {
      return NocheCard(
        key: Key('speak-other-call-${item.spec.id}'),
        variant: NocheCardVariant.standard,
        padding: const EdgeInsetsDirectional.all(15),
        child: content,
      );
    }
    return NocheCard(
      key: Key('speak-other-call-${item.spec.id}'),
      variant: NocheCardVariant.dashed,
      padding: const EdgeInsetsDirectional.all(15),
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < others.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 16));
      final first = others[i];
      final second = i + 1 < others.length ? others[i + 1] : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildCard(first)),
              const SizedBox(width: 16),
              Expanded(
                child: second != null
                    ? _buildCard(second)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }
}
