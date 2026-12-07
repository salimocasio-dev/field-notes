import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show LanguageLayout;
import 'package:feature_review/src/logic/repaso_words.dart' show findWord;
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
  return Text.rich(
    at == null
        ? TextSpan(text: text, style: base)
        : TextSpan(
            style: base,
            children: [
              TextSpan(text: text.substring(0, at.start)),
              TextSpan(
                text: text.substring(at.start, at.end),
                style: base.copyWith(
                  fontWeight: FontWeight.w700,
                  backgroundColor: NocheColors.litSentence,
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
}
