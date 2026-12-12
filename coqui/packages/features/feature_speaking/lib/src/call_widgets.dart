import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class MinutesPill extends StatelessWidget {
  const MinutesPill(this.minutes, {super.key, this.onPressed});
  final int minutes;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final low = minutes <= 5;
    final inCall = onPressed == null;
    final tint = low ? NocheColors.next : NocheColors.text;
    final label = SpeakWording.minutesLeft(minutes);
    final pill = Container(
      key: const Key('minutes-pill'),
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: low
            ? NocheColors.callHalo
            : inCall
            ? NocheColors.lessonPanel
            : NocheColors.panel,
        border: Border.all(
          color: low
              ? tint
              : inCall
              ? NocheColors.lessonBorder
              : NocheColors.line,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NocheIcon(NocheIcons.clock, size: 16, color: tint),
          const SizedBox(width: 6),
          Text(label, style: NocheType.buttonStrong.copyWith(color: tint)),
        ],
      ),
    );
    if (inCall) return pill;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => SizedBox(height: 48, child: Center(child: pill)),
    );
  }
}

class CallWord extends StatelessWidget {
  const CallWord(this.word, this.language, {super.key, this.lesson = false});
  final String word;
  final Language language;
  final bool lesson;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.symmetric(vertical: 8, horizontal: 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      color: lesson ? NocheColors.litSentence : NocheColors.chip,
    ),
    child: Text(
      CallTexts.chip(word),
      locale: Locale(language.code),
      style: NocheType.forScript(
        NocheType.rowTitle,
        language.script,
      ).copyWith(color: NocheColors.text),
    ),
  );
}
