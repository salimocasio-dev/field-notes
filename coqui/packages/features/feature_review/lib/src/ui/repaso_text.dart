import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show LanguageLayout;
import 'package:feature_review/src/logic/repaso_words.dart' show findWord;
import 'package:flutter/rendering.dart' show RenderParagraph, RenderProxyBox;
import 'package:material_ui/material_ui.dart';

/// The sentence written out, the word lit (Noche lit-sentence colours), following the course's language.
Widget repasoLitText(
  String text,
  String? word, {
  required Language language,
  required TextStyle style,
  bool underline = false,
}) {
  final at = word == null ? null : findWord(text, word, language: language);
  final base = NocheType.forScript(style, language.script);
  final paragraph = Text.rich(
    at == null
        ? TextSpan(text: text, style: base)
        : TextSpan(
            style: base,
            children: [
              TextSpan(text: text.substring(0, at.start)),
              TextSpan(
                text: text.substring(at.start, at.end),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  decoration: underline ? TextDecoration.underline : null,
                  decorationColor: underline ? NocheColors.listening : null,
                  decorationThickness: underline ? 2 : null,
                ),
              ),
              TextSpan(text: text.substring(at.end)),
            ],
          ),
    textAlign: TextAlign.center,
    textDirection: language.uiTextDirection,
    locale: language.uiLocale,
  );
  if (at == null) return paragraph;
  return _WordHighlight(
    range: TextRange(start: at.start, end: at.end),
    child: paragraph,
  );
}

class _WordHighlight extends SingleChildRenderObjectWidget {
  const _WordHighlight({required this.range, required super.child});

  final TextRange range;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWordHighlight(range);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderWordHighlight renderObject,
  ) {
    renderObject.range = range;
  }
}

class _RenderWordHighlight extends RenderProxyBox {
  _RenderWordHighlight(this._range);

  TextRange _range;
  set range(TextRange value) {
    if (_range == value) return;
    _range = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final paragraph = child;
    if (paragraph is RenderParagraph) {
      List<Rect> boxes(int start, int end) => [
        for (final box in paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        ))
          box.toRect(),
      ];

      final text = paragraph.text.toPlainText();
      final neighbors = [
        if (_range.start > 0 && text[_range.start - 1].trim().isNotEmpty)
          ...boxes(_range.start - 1, _range.start),
        if (_range.end < text.length && text[_range.end].trim().isNotEmpty)
          ...boxes(_range.end, _range.end + 1),
      ];
      final paint = Paint()..color = NocheColors.litSentence;
      // Paint behind the laid-out glyphs so wrapping and bidirectional text
      // use the same positions, and keep adjacent punctuation clear.
      for (final word in boxes(_range.start, _range.end)) {
        var left = word.left - 3;
        var right = word.right + 3;
        for (final neighbor in neighbors) {
          if (neighbor.bottom <= word.top || neighbor.top >= word.bottom) {
            continue;
          }
          if (neighbor.right <= word.left && neighbor.right > left) {
            left = neighbor.right;
          }
          if (neighbor.left >= word.right && neighbor.left < right) {
            right = neighbor.left;
          }
        }
        final highlight = Rect.fromLTRB(
          left,
          word.top - 1.5,
          right,
          word.bottom + 1.5,
        );
        context.canvas.drawRRect(
          RRect.fromRectAndRadius(
            highlight.shift(offset),
            const Radius.circular(3),
          ),
          paint,
        );
      }
    }
    super.paint(context, offset);
  }
}
