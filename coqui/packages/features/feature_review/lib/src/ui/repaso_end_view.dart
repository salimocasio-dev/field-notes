import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show LanguageLayout;
import 'package:feature_review/src/logic/repaso_session.dart'
    show RepasoEnd, RepasoEndRow;
import 'package:feature_review/src/motion.dart';
import 'package:feature_review/src/ui/lesson_parts.dart' show LessonBox;
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/ui/repaso_added.dart' show AddedBadge;
import 'package:feature_review/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The end of a session: "Done", how many of its scored words he got right the first time, and every one of them in
/// one of two lists, "Got it the first time" and "Coming back soon" ("Right" and "Missed" in a practice), each row
/// the word, the sentence it was asked in and its speaker; a touch on a row plays its sentence. The list scrolls above
/// the 56 px button (always there) and shows that it does: a scroll bar, and a fade at both ends.
class RepasoEndView extends StatefulWidget {
  const RepasoEndView({
    super.key,
    required this.box,
    required this.end,
    required this.onRow,
    this.language,
    this.controller,
    this.schedule,
  });

  final LessonBox box;
  final RepasoEnd end;
  final void Function(RepasoEndRow r) onRow;
  final Language? language;
  final ScrollController? controller;
  final ReviewEndSchedule? schedule;

  @override
  State<RepasoEndView> createState() => _RepasoEndViewState();
}

class _RepasoEndViewState extends State<RepasoEndView> {
  ScrollController? _own;
  ScrollController get _c => widget.controller ?? (_own ??= ScrollController());
  Language get _lang => widget.language ?? Language.spanish;

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  Widget _row(RepasoEndRow r, Duration wordStart) {
    final end = widget.end;
    final animateFrom = (r.ok && r.newStage > r.oldStage && end.stageMax > 0)
        ? (r.oldStage / end.stageMax).clamp(0.0, 1.0)
        : null;
    final hasSubtitle = r.text.isNotEmpty && r.text != r.word;
    // a word of his own with no sentence says what he typed it means
    final meaning = hasSubtitle ? null : r.meaning;
    final days = r.days;
    final back = days == null ? null : RepasoStrings.back(days);
    final label = [
      hasSubtitle ? '${r.word}: ${r.text}' : r.word,
      ?meaning,
      ?back,
      if (r.added) RepasoStrings.youAdded,
    ].join(', ');
    return NocheRiseIn(
      key: ValueKey('end_word_${r.word}'),
      delay: wordStart,
      child: Directionality(
        textDirection: _lang.uiTextDirection,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Pressable(
              onPressed: () => widget.onRow(r),
              semanticLabel: label,
              builder: (context, pressed) => Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: pressed ? NocheColors.lessonPanel : null,
                  borderRadius: BorderRadius.circular(NocheSize.tileRadius),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.word,
                            textDirection: _lang.uiTextDirection,
                            locale: _lang.uiLocale,
                            style: NocheType.forScript(
                              NocheType.row,
                              _lang.script,
                            ).copyWith(color: NocheColors.text),
                          ),
                          if (hasSubtitle) ...[
                            const SizedBox(height: 2),
                            Text(
                              r.text,
                              textDirection: _lang.uiTextDirection,
                              locale: _lang.uiLocale,
                              style: NocheType.forScript(
                                NocheType.bodyLarge,
                                _lang.script,
                              ).copyWith(color: NocheColors.label),
                            ),
                          ],
                          if (meaning != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              meaning,
                              textDirection: TextDirection.ltr,
                              style: NocheType.bodyLarge.copyWith(
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                          if (back != null || r.added) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (back != null)
                                  Text(
                                    back,
                                    textDirection: TextDirection.ltr,
                                    style: NocheType.body.copyWith(
                                      color: NocheColors.label,
                                    ),
                                  ),
                                if (r.added) const AddedBadge(),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const NocheIcon(
                      NocheIcons.speaker,
                      size: 22,
                      color: NocheColors.lessonLabel,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: NocheStageBar(
                key: ValueKey('end_stage_bar_${r.word}'),
                stage: r.newStage,
                max: end.stageMax,
                animateFrom: animateFrom,
                delay: wordStart + ReviewMotion.stageBarDelay,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.box;
    final end = widget.end;
    final timing =
        widget.schedule ??
        ReviewEndSchedule(NocheMotion.of(context), [
          for (final g in end.groups) g.rows.length,
        ]);
    return PositionedDirectional(
      start: 0,
      end: 0,
      top: 0,
      bottom: 96,
      child: FadingEdges(
        top: 16,
        bottom: 16,
        child: Scrollbar(
          controller: _c,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _c,
            padding: EdgeInsetsDirectional.fromSTEB(
              box.landscape ? 0 : 16,
              box.landscape ? 8 : 16,
              box.landscape ? 0 : 16,
              24,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NocheLessonFrame.columnMax,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NocheRiseIn(
                      key: const ValueKey('end_done_title'),
                      delay: timing.doneStart,
                      child: Text(
                        RepasoStrings.doneTitle,
                        style: NocheType.pageTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    NocheRiseIn(
                      key: const ValueKey('end_summary'),
                      delay: timing.summaryStart,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: NocheLtr(
                          child: Text(
                            end.summary,
                            style: NocheType.bodyLarge.copyWith(
                              color: NocheColors.label,
                            ),
                          ),
                        ),
                      ),
                    ),
                    for (var gi = 0; gi < end.groups.length; gi++) ...[
                      const SizedBox(height: 24),
                      NocheRiseIn(
                        key: ValueKey('end_group_header_$gi'),
                        delay: timing.groupHeaderStart[gi],
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              end.groups[gi].title,
                              style: NocheType.row.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                            if (end.groups[gi].sub.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                end.groups[gi].sub,
                                style: NocheType.body.copyWith(
                                  color: NocheColors.label,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (var ri = 0; ri < end.groups[gi].rows.length; ri++)
                        _row(end.groups[gi].rows[ri], timing.wordStart[gi][ri]),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
