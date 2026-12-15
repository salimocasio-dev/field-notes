import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/reading_passage_view.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

class ReadingPassageCard extends StatelessWidget {
  const ReadingPassageCard({
    super.key,
    required this.task,
    required this.passage,
    required this.scoredItems,
    required this.activeItemIndex,
    required this.answers,
    required this.optionsFor,
    required this.onTapGap,
  });

  static final _gapTokenRegex = RegExp(r'\{(\d+)\}');

  final CheckTask task;
  final CheckPassage passage;
  final List<CheckItem> scoredItems;
  final int activeItemIndex;
  final Map<String, Object?> answers;
  final List<CheckOption> Function(CheckItem item) optionsFor;
  final ValueChanged<int> onTapGap;

  @override
  Widget build(BuildContext context) {
    final title = passage.title;
    final body = passage.text ?? '';
    final paragraphs = [
      for (final line in body.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];

    final textStyle = NocheType.lessonPrompt.copyWith(
      color: NocheColors.text,
      height: task.kind == CheckTaskKind.fillGap ? 1.85 : 1.55,
    );

    return Container(
      key: Key('check-passage-${passage.id}'),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title.isNotEmpty) ...[
            Text(
              title.toUpperCase(),
              style: NocheType.label.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 8),
          ],
          for (var i = 0; i < paragraphs.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _buildParagraph(paragraphs[i], textStyle),
          ],
          for (final point in passage.points) ...[
            const SizedBox(height: 8),
            Text(
              point,
              style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParagraph(String paragraph, TextStyle style) {
    if (task.kind != CheckTaskKind.fillGap) {
      return Text(paragraph, style: style);
    }
    final matches = _gapTokenRegex.allMatches(paragraph).toList();
    if (matches.isEmpty) {
      return Text(paragraph, style: style);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: paragraph.substring(cursor, match.start)));
      }
      final gapNumber = int.tryParse(match.group(1)!) ?? 0;
      final gapIndex = gapNumber - 1;
      if (gapIndex >= 0 && gapIndex < scoredItems.length) {
        final item = scoredItems[gapIndex];
        final opts = optionsFor(item);
        final selectedId = answers[item.id] as String?;
        final selectedIdx = selectedId == null
            ? -1
            : opts.indexWhere((o) => o.id == selectedId);
        String label = '$gapNumber';
        if (selectedIdx >= 0) {
          final opt = opts[selectedIdx];
          final text = opt.text ?? opt.label ?? '';
          if (text.isNotEmpty && text.length <= 16 && opts.length <= 4) {
            label = '$gapNumber · $text';
          } else {
            final letter = checkLetterFor(selectedIdx, uppercase: true);
            label = '$gapNumber · $letter';
          }
        }
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _GapChip(
              key: Key('check-gap-$gapNumber'),
              label: label,
              // A fresh task opens at the top, with its instructions visible.
              revealOnMount: gapIndex != 0,
              isCurrent: gapIndex == activeItemIndex,
              semanticLabel: CheckWording.gapOf(gapNumber, scoredItems.length),
              onTap: () => onTapGap(gapIndex),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: match.group(0)));
      }
      cursor = match.end;
    }
    if (cursor < paragraph.length) {
      spans.add(TextSpan(text: paragraph.substring(cursor)));
    }
    return Text.rich(TextSpan(style: style, children: spans));
  }
}

class _GapChip extends StatefulWidget {
  const _GapChip({
    super.key,
    required this.label,
    required this.isCurrent,
    required this.revealOnMount,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final bool isCurrent;
  final bool revealOnMount;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  State<_GapChip> createState() => _GapChipState();
}

class _GapChipState extends State<_GapChip> {
  @override
  void initState() {
    super.initState();
    if (widget.isCurrent && widget.revealOnMount) _revealAfterLayout();
  }

  @override
  void didUpdateWidget(_GapChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isCurrent &&
        (!oldWidget.isCurrent || oldWidget.label != widget.label)) {
      _revealAfterLayout();
    }
  }

  void _revealAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isCurrent) return;
      final scroll = Scrollable.maybeOf(context);
      final target = context.findRenderObject();
      if (scroll == null || target == null || !target.attached) return;
      final viewport = RenderAbstractViewport.of(target);
      final position = scroll.position;
      final top = viewport.getOffsetToReveal(target, 0).offset;
      final bottom = viewport.getOffsetToReveal(target, 1).offset;

      // Only move far enough to clear the viewport edge or the passage fade.
      final lower = bottom + readingPassageFadeHeight + 4;
      final upper = top - 4;
      final offset = position.pixels;
      final reveal = offset < lower
          ? lower
          : offset > upper
          ? upper
          : offset;
      final next = reveal.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (next != offset) position.jumpTo(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    final isCurrent = widget.isCurrent;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 3),
      child: Pressable(
        onPressed: widget.onTap,
        semanticLabel: '${widget.semanticLabel}, $label',
        selected: isCurrent,
        builder: (context, _) => ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 32),
          child: Container(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 10,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: isCurrent ? NocheColors.listening : NocheColors.panel,
              border: Border.all(
                color: isCurrent ? NocheColors.listening : NocheColors.label,
                width: 1.5,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              style: NocheType.rowTitle.copyWith(
                color: isCurrent ? NocheColors.ground : NocheColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
