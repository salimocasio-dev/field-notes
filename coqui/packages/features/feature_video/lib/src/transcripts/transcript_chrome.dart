/// Shared icons, field styling, pills, loading dots, status row, and removal
/// confirmation sheet for [TranscriptPanel].
library;

import 'dart:math' as math;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

final transcriptInfoIcon = NocheIconData([
  NocheIconShape(nocheSvgCircle(12, 12, 9)),
  const NocheIconShape('M12 7.5v5.5M12 16.5h.01'),
], strokeWidth: 2);

const transcriptFileIcon = NocheIconData([
  NocheIconShape(
    'M7 3h7l5 5v12a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z',
  ),
  NocheIconShape('M14 3v5h5'),
], strokeWidth: 2);

TextStyle transcriptFieldStyle(TextStyle base, Color color) =>
    base.copyWith(color: color, textBaseline: TextBaseline.alphabetic);

/// The look of the panel's text fields.
InputDecoration transcriptFieldDecoration({
  required String label,
  required String hint,
  Color fillColor = NocheColors.panel,
  Color borderColor = NocheColors.line,
  Color focusedColor = NocheColors.text,
}) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(NocheSize.tileRadius),
    borderSide: BorderSide(color: borderColor),
  );
  return InputDecoration(
    filled: true,
    fillColor: fillColor,
    labelText: label,
    labelStyle: transcriptFieldStyle(NocheType.body, NocheColors.label),
    floatingLabelStyle: transcriptFieldStyle(NocheType.label, NocheColors.text),
    hintText: hint,
    hintStyle: transcriptFieldStyle(NocheType.body, NocheColors.label),
    contentPadding: const EdgeInsetsDirectional.symmetric(
      horizontal: 16,
      vertical: 14,
    ),
    border: border,
    enabledBorder: border,
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: BorderSide(color: focusedColor),
    ),
  );
}

/// Confirmation sheet for removing user-added subtitles.
class RemoveSubtitlesSheet extends StatelessWidget {
  const RemoveSubtitlesSheet({
    super.key,
    required this.onConfirm,
    required this.onCancel,
    this.inline = false,
  });

  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final bool inline;

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: !inline,
    explicitChildNodes: true,
    label: VideoWording.removeSubtitlesTitle,
    child: Container(
      key: const Key('transcript-remove-sheet'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonLine),
        borderRadius: inline
            ? BorderRadius.circular(NocheSize.cardRadius)
            : const BorderRadius.vertical(
                top: Radius.circular(NocheSize.primaryRadius),
              ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.fromSTEB(
          16,
          inline ? 16 : 8,
          16,
          inline ? 16 : 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!inline) ...[
              Center(
                child: ExcludeSemantics(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: NocheColors.lessonLine,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
            Semantics(
              header: true,
              child: Text(
                VideoWording.removeSubtitlesTitle,
                style: NocheType.sheetTitle.copyWith(color: NocheColors.text),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              VideoWording.removeSubtitlesBody,
              style: NocheType.body.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 20),
            NochePrimaryButton.text(
              key: const Key('transcript-remove-confirm'),
              label: VideoWording.remove,
              onPressed: onConfirm,
            ),
            const SizedBox(height: 10),
            Pressable(
              key: const Key('transcript-remove-cancel'),
              semanticLabel: VideoWording.cancel,
              onPressed: onCancel,
              builder: (context, _) => Container(
                constraints: const BoxConstraints(
                  minHeight: NocheSize.primaryHeight,
                ),
                width: double.infinity,
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  border: Border.all(color: NocheColors.line),
                  borderRadius: BorderRadius.circular(NocheSize.primaryRadius),
                ),
                child: Text(
                  VideoWording.cancel,
                  textAlign: TextAlign.center,
                  style: NocheType.bodyLarge.copyWith(
                    color: NocheColors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class TranscriptOutlinePill extends StatelessWidget {
  const TranscriptOutlinePill({
    super.key,
    required this.label,
    required this.onPressed,
    required this.borderColor,
    this.fill,
    this.icon,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color borderColor;
  final Color? fill;
  final NocheIconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final fg = enabled ? NocheColors.text : NocheColors.label;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => Container(
        width: expand ? double.infinity : null,
        constraints: const BoxConstraints(minHeight: NocheSize.touch),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(NocheSize.pillRadius),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              NocheIcon(icon!, size: 18, color: fg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: NocheType.button.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TranscriptLoadingDots extends StatefulWidget {
  const TranscriptLoadingDots({super.key});

  @override
  State<TranscriptLoadingDots> createState() => _TranscriptLoadingDotsState();
}

class _TranscriptLoadingDotsState extends State<TranscriptLoadingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: NocheMotion.thinkingCycle,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (NocheMotion.of(context).loops) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating || _controller.value != 0.0) {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _opacityFor(int index, double phase) {
    final angle = 2 * math.pi * (phase - index / 3);
    final wave = 0.5 * (1 + math.cos(angle));
    return 0.25 + 0.75 * wave;
  }

  @override
  Widget build(BuildContext context) {
    final loops = NocheMotion.of(context).loops;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Opacity(
                opacity: loops ? _opacityFor(i, _controller.value) : 1.0,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: NocheColors.text,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class TranscriptStatusRow extends StatelessWidget {
  const TranscriptStatusRow({super.key, this.rowKey, required this.text});

  final Key? rowKey;
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Row(
      key: rowKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NocheIcon(transcriptInfoIcon, size: 22, color: NocheColors.label),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: NocheType.body.copyWith(color: NocheColors.text),
          ),
        ),
      ],
    ),
  );
}
