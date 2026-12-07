/// Paste / load subtitle editor for [TranscriptPanel].
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/transcripts/transcript_chrome.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class TranscriptEditor extends StatelessWidget {
  const TranscriptEditor({
    super.key,
    required this.controller,
    required this.note,
    required this.canLoadFile,
    required this.onLoadFile,
    required this.onCancel,
    required this.onSave,
  });

  final TextEditingController controller;
  final String? note;
  final bool canLoadFile;
  final VoidCallback onLoadFile;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('transcript-text'),
          controller: controller,
          minLines: 4,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          autocorrect: false,
          enableSuggestions: false,
          cursorColor: NocheColors.next,
          style: transcriptFieldStyle(NocheType.body, NocheColors.text),
          decoration: transcriptFieldDecoration(
            label: VideoWording.subtitlesLabel,
            hint: VideoWording.subtitlesHint,
            fillColor: NocheColors.lessonPanel,
            borderColor: NocheColors.lessonLine,
            focusedColor: NocheColors.listening,
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            container: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NocheIcon(
                  transcriptInfoIcon,
                  size: 20,
                  color: NocheColors.label,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    note!,
                    key: const Key('transcript-editor-note'),
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (canLoadFile)
              TranscriptOutlinePill(
                key: const Key('transcript-file'),
                label: VideoWording.loadFile,
                icon: transcriptFileIcon,
                borderColor: NocheColors.lessonLine,
                onPressed: onLoadFile,
              ),
            Pressable(
              key: const Key('transcript-cancel'),
              semanticLabel: VideoWording.cancel,
              onPressed: onCancel,
              builder: (context, _) => Container(
                constraints: const BoxConstraints(minHeight: NocheSize.touch),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    VideoWording.cancel,
                    style: NocheType.button.copyWith(
                      color: NocheColors.text,
                      decoration: TextDecoration.underline,
                      decorationColor: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ),
            Pressable(
              key: const Key('transcript-save'),
              semanticLabel: VideoWording.addSubtitles,
              onPressed: onSave,
              builder: (context, _) => Container(
                constraints: const BoxConstraints(minHeight: NocheSize.touch),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: NocheColors.next,
                  borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    VideoWording.addSubtitles,
                    textAlign: TextAlign.center,
                    style: NocheType.buttonStrong.copyWith(
                      color: NocheColors.onAccent,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
