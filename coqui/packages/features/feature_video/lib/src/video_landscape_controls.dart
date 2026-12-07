/// Sideways playback controls and playlist navigation buttons for
/// [VideoLandscapeLayout].
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

const forwardChevronIcon = NocheIconData(
  [NocheIconShape('M9 5l7 7-7 7')],
  strokeWidth: 2.6,
  matchTextDirection: true,
);

/// Primary play/pause pill in the sideways controls panel.
class SidewaysPlayButton extends StatelessWidget {
  const SidewaysPlayButton({
    super.key,
    required this.playing,
    required this.onPressed,
  });

  final bool playing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = playing ? VideoWording.pause : VideoWording.play;
    return Pressable(
      key: const Key('video-play'),
      semanticLabel: label,
      onPressed: onPressed,
      builder: (context, _) => Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 20,
          vertical: 12,
        ),
        decoration: BoxDecoration(
          color: NocheColors.next,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NocheIcon(
              playing ? NocheIcons.pause : NocheIcons.videoPlay,
              size: 20,
              color: NocheColors.onAccent,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NocheType.rowTitle.copyWith(color: NocheColors.onAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Four-button playback bar (5 s back, speed, loop, save) in sideways mode.
class SidewaysControlsBar extends StatelessWidget {
  const SidewaysControlsBar({
    super.key,
    required this.rate,
    required this.loop,
    required this.videoSaved,
    required this.onBack5,
    required this.onNextSpeed,
    required this.onToggleLoop,
    required this.onToggleSaveVideo,
  });

  final double rate;
  final bool loop;
  final bool videoSaved;
  final VoidCallback onBack5;
  final VoidCallback onNextSpeed;
  final VoidCallback onToggleLoop;
  final VoidCallback onToggleSaveVideo;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: VideoWording.playback,
    child: Container(
      key: const Key('video-controls'),
      constraints: const BoxConstraints(minHeight: NocheSize.playBarHeight),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonLine),
        borderRadius: BorderRadius.circular(NocheSize.playBarRadius),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SidewaysControlButton(
              key: const Key('video-back5'),
              label: VideoWording.back5,
              onPressed: onBack5,
              top: const NocheIcon(
                NocheIcons.sentenceAgain,
                size: 22,
                color: NocheColors.text,
              ),
            ),
          ),
          Expanded(
            child: _SidewaysControlButton(
              key: const Key('video-speed'),
              label: VideoWording.speed,
              semanticLabel: VideoWording.speedNow(rate),
              onPressed: onNextSpeed,
              top: SizedBox(
                height: 22,
                child: Center(
                  child: Text(
                    VideoWording.rate(rate),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: _SidewaysControlButton(
              key: const Key('video-loop'),
              label: VideoWording.loop,
              selected: loop,
              onPressed: onToggleLoop,
              top: NocheIcon(
                NocheIcons.loop,
                size: 22,
                color: loop ? NocheColors.next : NocheColors.text,
              ),
            ),
          ),
          Expanded(
            child: _SidewaysControlButton(
              key: const Key('video-save'),
              label: videoSaved ? VideoWording.savedLabel : VideoWording.save,
              selected: videoSaved,
              onPressed: onToggleSaveVideo,
              top: NocheIcon(
                NocheIcons.bookmark,
                size: 20,
                color: videoSaved ? NocheColors.next : NocheColors.text,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SidewaysControlButton extends StatelessWidget {
  const _SidewaysControlButton({
    super.key,
    required this.label,
    required this.top,
    required this.onPressed,
    this.semanticLabel,
    this.selected,
  });

  final String label;
  final Widget top;
  final VoidCallback onPressed;
  final String? semanticLabel;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: semanticLabel ?? label,
      selected: selected,
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 2,
          vertical: 6,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            top,
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.tabLabel.copyWith(
                color: on ? NocheColors.next : NocheColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Previous/Next playlist video pill in sideways mode.
class SidewaysQueueButton extends StatelessWidget {
  const SidewaysQueueButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;
  final NocheIconData? leadingIcon;
  final NocheIconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? NocheColors.text : NocheColors.label;
    return Pressable(
      onPressed: enabled ? onPressed : null,
      semanticLabel: label,
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border.all(color: NocheColors.lessonLine),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (leadingIcon != null) ...[
              NocheIcon(leadingIcon!, size: 16, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NocheType.button.copyWith(color: fg),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 4),
              NocheIcon(trailingIcon!, size: 16, color: fg),
            ],
          ],
        ),
      ),
    );
  }
}
