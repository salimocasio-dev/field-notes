/// Tapped-word definition and "Learn this word" card for [TranscriptPanel].
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/transcript_chrome.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// What lies between the meaning field's caret and the card's foot, the button
/// aside: the field's foot (14), the gap above the button (12) and the card's
/// foot (13).
const double _aroundButton = 14 + 12 + 13;

/// The open card: the word, the one line it was tapped in, whether it
/// opens a sentence there, and its position in the transcript.
typedef TranscriptOpenCard = ({
  WordInfo info,
  String line,
  bool opensSentence,
  int lineIndex,
  int wordIndex,
});

/// The word card sits under the lines, never over the player. Its meaning is
/// the course's, else the one the learner typed when keeping the word.
class TranscriptWordCard extends StatelessWidget {
  const TranscriptWordCard({
    super.key,
    required this.word,
    required this.meaning,
    required this.keepState,
    required this.canKeep,
    required this.askingMeaning,
    required this.meaningMissing,
    required this.buttonHeight,
    required this.keepButtonKey,
    required this.meaningController,
    required this.meaningFocusNode,
    required this.onClose,
    required this.onKeep,
    required this.onMeaningChanged,
    this.margin = const EdgeInsetsDirectional.only(top: 8),
  });

  final String word;
  final String? meaning;
  final KeepState keepState;
  final bool canKeep;
  final bool askingMeaning;
  final bool meaningMissing;
  final double buttonHeight;
  final Key keepButtonKey;
  final TextEditingController meaningController;
  final FocusNode meaningFocusNode;
  final VoidCallback onClose;
  final VoidCallback onKeep;
  final ValueChanged<String> onMeaningChanged;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('transcript-card'),
      margin: margin,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 12),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonBorder),
        borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      word,
                      key: const Key('transcript-card-word'),
                      style: NocheType.row.copyWith(color: NocheColors.text),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meaning ?? VideoWording.noMeaning,
                      key: const Key('transcript-card-meaning'),
                      style: NocheType.body.copyWith(
                        color: meaning == null
                            ? NocheColors.label
                            : NocheColors.text,
                      ),
                    ),
                  ],
                ),
              ),
              Pressable(
                key: const Key('transcript-card-close'),
                onPressed: onClose,
                semanticLabel: VideoWording.closeCard,
                builder: (context, _) => const SizedBox(
                  width: NocheSize.touch,
                  height: NocheSize.touch,
                  child: Center(
                    child: NocheIcon(
                      NocheIcons.close,
                      size: 20,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          ..._repasoRows(),
        ],
      ),
    );
  }

  /// Under the card's own row: the button that keeps the word (below the meaning
  /// field and its note, once asked for), or where the word already stands with
  /// Repaso. Nothing when it can be neither.
  List<Widget> _repasoRows() {
    final Widget row;
    if (keepState == KeepState.notKept) {
      if (!canKeep) return const [];
      // A tap on the button is not a tap away from the meaning field.
      row = TextFieldTapRegion(
        key: keepButtonKey,
        child: Pressable(
          key: const Key('transcript-card-keep'),
          onPressed: onKeep,
          semanticLabel: VideoWording.keepWord,
          builder: (context, _) => const _CardPill(
            icon: NocheIcons.plus,
            label: VideoWording.keepWord,
            color: NocheColors.lessonGround,
            fill: NocheColors.text,
          ),
        ),
      );
    } else {
      final text = keepState == KeepState.inRepasoToday
          ? VideoWording.inRepasoToday
          : VideoWording.inRepaso;
      row = Semantics(
        key: const Key('transcript-card-kept'),
        container: true,
        liveRegion: true,
        label: text,
        excludeSemantics: true,
        child: _CardPill(
          icon: NocheIcons.check,
          label: text,
          color: NocheColors.text,
          outline: NocheColors.lessonBorder,
        ),
      );
    }
    final asking = askingMeaning && keepState == KeepState.notKept;
    return [
      if (asking) _footRow('meaning', 12, _meaningField()),
      if (asking && meaningMissing) _footRow('note', 8, _meaningNote()),
      _footRow('repaso', 12, row),
    ];
  }

  /// The card is inset 16 at its start and 4 at its end; its foot rows are 16 at
  /// both.
  Widget _footRow(String name, double above, Widget child) => Padding(
    key: ValueKey(name),
    padding: EdgeInsetsDirectional.only(top: above, end: 12),
    child: child,
  );

  Widget _meaningField() => TextField(
    key: const Key('transcript-card-meaning-field'),
    controller: meaningController,
    focusNode: meaningFocusNode,
    maxLines: 1,
    textInputAction: TextInputAction.done,
    textCapitalization: TextCapitalization.none,
    cursorColor: NocheColors.next,
    scrollPadding: const EdgeInsets.all(20)
        .copyWith(bottom: _aroundButton + buttonHeight),
    style: transcriptFieldStyle(NocheType.body, NocheColors.text),
    decoration: transcriptFieldDecoration(
      label: VideoWording.meaningLabel,
      hint: VideoWording.meaningHint,
    ),
    onChanged: onMeaningChanged,
    // Done keeps the word. A blank field must not lose focus, so the default
    // (which unfocuses) is replaced.
    onEditingComplete: meaningController.clearComposing,
    onSubmitted: (_) => onKeep(),
  );

  Widget _meaningNote() => Semantics(
    key: const Key('transcript-card-need-meaning'),
    container: true,
    liveRegion: true,
    child: Text(
      VideoWording.needMeaning,
      style: NocheType.bodySmall.copyWith(color: NocheColors.label),
    ),
  );
}

/// The full-width pill at the foot of the word card: an icon and a label that
/// may wrap, at least 48 high.
class _CardPill extends StatelessWidget {
  const _CardPill({
    required this.icon,
    required this.label,
    required this.color,
    this.fill,
    this.outline,
  });

  final NocheIconData icon;
  final String label;
  final Color color;
  final Color? fill;
  final Color? outline;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 8),
    decoration: BoxDecoration(
      color: fill,
      border: outline == null ? null : Border.all(color: outline!, width: 1.5),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        NocheIcon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: NocheType.button.copyWith(color: color),
          ),
        ),
      ],
    ),
  );
}
