/// Scrolling transcript cue lines and tappable words for [TranscriptPanel].
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/transcript_word_card.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Height of the scrolling list of lines.
const double _listHeight = 260;

class TranscriptCueList extends StatelessWidget {
  const TranscriptCueList({
    super.key,
    required this.cues,
    required this.currentIndex,
    required this.scrollController,
    required this.currentLineKey,
    required this.lookup,
    required this.selectedLineIndex,
    required this.selectedWordIndex,
    required this.onSeek,
    required this.onSelectWord,
  });

  final List<Cue> cues;
  final int currentIndex;
  final ScrollController scrollController;
  final Key currentLineKey;
  final WordLookup lookup;
  final int? selectedLineIndex;
  final int? selectedWordIndex;
  final ValueChanged<double> onSeek;
  final ValueChanged<TranscriptOpenCard> onSelectWord;

  String _time(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) => Container(
    height: _listHeight,
    decoration: BoxDecoration(
      color: NocheColors.lessonPanel,
      border: Border.all(color: NocheColors.lessonLine),
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
    ),
    child: SingleChildScrollView(
      key: const Key('transcript-list'),
      controller: scrollController,
      padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < cues.length; i++) _line(i, cues[i])],
      ),
    ),
  );

  Widget _line(int i, Cue cue) {
    final on = i == currentIndex;
    final time = _time(cue.start);
    final words = cue.text.split(RegExp(r'\s+'));
    return GestureDetector(
      key: on ? currentLineKey : Key('transcript-line-$i'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onSeek(cue.start.inMilliseconds / 1000),
      child: Semantics(
        container: true,
        label: VideoWording.lineLabel(time, cue.text),
        selected: on,
        child: Container(
          key: on ? Key('transcript-line-$i') : null,
          color: on ? NocheColors.litSentence : null,
          padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 12, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 40,
                child: Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Text(
                    time,
                    key: Key('transcript-time-$i'),
                    style: NocheType.bodySmall.copyWith(
                      color: on ? NocheColors.text : NocheColors.label,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Wrap(
                  children: [
                    for (var j = 0; j < words.length; j++)
                      _word(i, j, words, cue.text, on),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _word(int i, int j, List<String> words, String line, bool on) {
    final written = words[j];
    final baseColor = on ? NocheColors.text : NocheColors.dimLine;
    final weight = on ? FontWeight.w700 : null;
    if (lookup.keyOf(written).isEmpty) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
        child: Text(
          '$written ',
          style: NocheType.body.copyWith(
            color: baseColor,
            fontWeight: weight,
            height: 1.3,
          ),
        ),
      );
    }
    final info = lookup.infoFor(written);
    final selected = selectedLineIndex == i && selectedWordIndex == j;
    final textStyle = NocheType.body.copyWith(
      color: selected ? NocheColors.lessonGround : baseColor,
      fontWeight: weight,
      height: 1.3,
    );
    return GestureDetector(
      key: Key('transcript-word-$i-$j'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelectWord((
        info: info,
        line: line,
        opensSentence: WordKeeper.opensSentence(words, j),
        lineIndex: i,
        wordIndex: j,
      )),
      child: Semantics(
        button: true,
        label: VideoWording.wordLabel(info.word),
        excludeSemantics: true,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(vertical: selected ? 6 : 8),
          child: selected
              ? Container(
                  margin: const EdgeInsetsDirectional.only(end: 4),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: NocheColors.listening,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(written, style: textStyle),
                )
              : Text('$written ', style: textStyle),
        ),
      ),
    );
  }
}
