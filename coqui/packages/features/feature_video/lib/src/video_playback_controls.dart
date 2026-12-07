/// Header, playback bar, failure banner, and pinned player delegate for
/// [VideoScreen].
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/transcripts/transcript_chrome.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class VideoScreenHeader extends StatelessWidget {
  const VideoScreenHeader({
    super.key,
    required this.hasPlaylist,
    required this.playlistSaved,
    required this.backSemanticLabel,
    required this.onBack,
    required this.onToggleSavePlaylist,
  });

  final bool hasPlaylist;
  final bool playlistSaved;
  final String backSemanticLabel;
  final VoidCallback onBack;
  final VoidCallback onToggleSavePlaylist;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, end: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Pressable(
            key: const Key('video-back'),
            disc: true,
            onPressed: onBack,
            semanticLabel: backSemanticLabel,
            builder: (context, _) => const SizedBox(
              width: NocheSize.touch,
              height: NocheSize.touch,
              child: Center(
                child: NocheIcon(
                  NocheIcons.back,
                  size: 24,
                  strokeWidth: 2.2,
                  color: NocheColors.text,
                ),
              ),
            ),
          ),
          if (hasPlaylist) Flexible(child: _playlistSaveButton()),
        ],
      ),
    ),
  );

  Widget _playlistSaveButton() {
    final label = playlistSaved
        ? VideoWording.savedLabel
        : VideoWording.savePlaylist;
    return Pressable(
      key: const Key('video-playlist-save'),
      selected: playlistSaved,
      semanticLabel: label,
      onPressed: onToggleSavePlaylist,
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: NocheSize.touch),
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: NocheColors.lessonPanel,
          border: Border.all(
            color: playlistSaved ? NocheColors.next : NocheColors.lessonLine,
          ),
          borderRadius: BorderRadius.circular(NocheSize.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NocheIcon(
              playlistSaved ? NocheIcons.check : NocheIcons.bookmark,
              size: 18,
              color: playlistSaved ? NocheColors.next : NocheColors.text,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NocheType.button.copyWith(
                  color: playlistSaved ? NocheColors.next : NocheColors.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VideoPlaybackControls extends StatelessWidget {
  const VideoPlaybackControls({
    super.key,
    required this.playing,
    required this.rate,
    required this.loop,
    required this.videoSaved,
    required this.onBack5,
    required this.onNextSpeed,
    required this.onPlayOrPause,
    required this.onToggleLoop,
    required this.onToggleSaveVideo,
  });

  final bool playing;
  final double rate;
  final bool loop;
  final bool videoSaved;
  final VoidCallback onBack5;
  final VoidCallback onNextSpeed;
  final VoidCallback onPlayOrPause;
  final VoidCallback onToggleLoop;
  final VoidCallback onToggleSaveVideo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      child: Semantics(
        container: true,
        label: VideoWording.playback,
        child: Container(
          key: const Key('video-controls'),
          height: 88,
          decoration: BoxDecoration(
            color: NocheColors.lessonPanel,
            border: Border.all(color: NocheColors.lessonLine),
            borderRadius: BorderRadius.circular(44),
          ),
          child: Row(
            children: [
              Expanded(
                child: _ControlButton(
                  key: const Key('video-back5'),
                  label: VideoWording.back5,
                  onPressed: onBack5,
                  top: const NocheIcon(
                    NocheIcons.sentenceAgain,
                    color: NocheColors.text,
                  ),
                ),
              ),
              Expanded(
                child: _ControlButton(
                  key: const Key('video-speed'),
                  label: VideoWording.speed,
                  semanticLabel: VideoWording.speedNow(rate),
                  onPressed: onNextSpeed,
                  top: SizedBox(
                    height: 24,
                    child: Center(
                      child: Text(
                        VideoWording.rate(rate),
                        style: NocheType.bodyLarge.copyWith(
                          color: NocheColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: NochePlayDisc(
                    key: const Key('video-play'),
                    size: 52,
                    onPressed: onPlayOrPause,
                    semanticLabel: playing
                        ? VideoWording.pause
                        : VideoWording.play,
                    icon: playing ? NocheIcons.pause : NocheIcons.videoPlay,
                    iconSize: 24,
                  ),
                ),
              ),
              Expanded(
                child: _ControlButton(
                  key: const Key('video-loop'),
                  label: VideoWording.loop,
                  selected: loop,
                  onPressed: onToggleLoop,
                  top: NocheIcon(
                    NocheIcons.loop,
                    color: loop ? NocheColors.next : NocheColors.text,
                  ),
                ),
              ),
              Expanded(
                child: _ControlButton(
                  key: const Key('video-save'),
                  label: videoSaved
                      ? VideoWording.savedLabel
                      : VideoWording.save,
                  selected: videoSaved,
                  onPressed: onToggleSaveVideo,
                  top: NocheIcon(
                    NocheIcons.bookmark,
                    color: videoSaved ? NocheColors.next : NocheColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One labelled button of the playback bar: a 24 icon over a 12 label.
class _ControlButton extends StatelessWidget {
  const _ControlButton({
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
      builder: (context, _) => SizedBox(
        height: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            top,
            const SizedBox(height: 6),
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

class VideoPlayerFailedBanner extends StatelessWidget {
  const VideoPlayerFailedBanner({
    super.key,
    required this.onRetry,
    required this.onOpenInYouTube,
  });

  final VoidCallback onRetry;
  final VoidCallback onOpenInYouTube;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
    child: Container(
      key: const Key('video-player-failed'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonLine),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            VideoWording.playerLoadFailed,
            style: NocheType.body.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Pressable(
                  key: const Key('video-retry'),
                  semanticLabel: VideoWording.tryAgain,
                  onPressed: onRetry,
                  builder: (context, _) => Container(
                    constraints: const BoxConstraints(
                      minHeight: NocheSize.touch,
                    ),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color: NocheColors.panel,
                      border: Border.all(color: NocheColors.line),
                      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const NocheIcon(
                          NocheIcons.sentenceAgain,
                          size: 18,
                          color: NocheColors.text,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            VideoWording.tryAgain,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NocheType.button.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Pressable(
                  key: const Key('video-open-youtube'),
                  semanticLabel: VideoWording.openInYouTube,
                  onPressed: onOpenInYouTube,
                  builder: (context, _) => Container(
                    constraints: const BoxConstraints(
                      minHeight: NocheSize.touch,
                    ),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color: NocheColors.panel,
                      border: Border.all(color: NocheColors.line),
                      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            VideoWording.openInYouTube,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NocheType.button.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const NocheIcon(
                          NocheIcons.externalLink,
                          size: 16,
                          color: NocheColors.text,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class PinnedPlayerHeaderDelegate extends SliverPersistentHeaderDelegate {
  PinnedPlayerHeaderDelegate({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(PinnedPlayerHeaderDelegate oldDelegate) =>
      oldDelegate.height != height || oldDelegate.child != child;
}

/// Portrait layout scaffold for [VideoScreen]: pins the header and player when
/// [canPin] is true, and hosts [PinnedRemoveSubtitlesOverlay] below the player.
class VideoPortraitView extends StatelessWidget {
  const VideoPortraitView({
    super.key,
    required this.width,
    required this.headerHeight,
    required this.playerHeight,
    required this.canPin,
    required this.keyboard,
    required this.header,
    required this.playerBox,
    required this.scrollableBody,
    required this.showRemoveOverlay,
    required this.onConfirmRemove,
    required this.onCancelRemove,
  });

  final double width;
  final double headerHeight;
  final double playerHeight;
  final bool canPin;
  final double keyboard;
  final Widget header;
  final Widget playerBox;
  final Widget scrollableBody;
  final bool showRemoveOverlay;
  final VoidCallback onConfirmRemove;
  final VoidCallback onCancelRemove;

  @override
  Widget build(BuildContext context) {
    final scrollView = CustomScrollView(
      key: const Key('video-scroll'),
      slivers: canPin
          ? [
              SliverPersistentHeader(
                pinned: true,
                delegate: PinnedPlayerHeaderDelegate(
                  height: headerHeight + playerHeight,
                  child: ColoredBox(
                    color: NocheColors.lessonGround,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [header, playerBox],
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(child: scrollableBody),
            ]
          : [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header, playerBox, scrollableBody],
                ),
              ),
            ],
    );
    return Center(
      child: SizedBox(
        width: width,
        child: Padding(
          padding: EdgeInsetsDirectional.only(bottom: keyboard),
          child: canPin
              ? Stack(
                  children: [
                    scrollView,
                    if (showRemoveOverlay)
                      PinnedRemoveSubtitlesOverlay(
                        topOffset: headerHeight + playerHeight,
                        onConfirm: onConfirmRemove,
                        onCancel: onCancelRemove,
                      ),
                  ],
                )
              : scrollView,
        ),
      ),
    );
  }
}

/// Below-player scrim + confirmation sheet when removing user subtitles on a
/// pinned portrait player.
class PinnedRemoveSubtitlesOverlay extends StatelessWidget {
  const PinnedRemoveSubtitlesOverlay({
    super.key,
    required this.topOffset,
    required this.onConfirm,
    required this.onCancel,
  });

  final double topOffset;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    top: topOffset,
    start: 0,
    end: 0,
    bottom: 0,
    child: Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const Key('transcript-remove-scrim'),
            behavior: HitTestBehavior.opaque,
            onTap: onCancel,
            child: const ColoredBox(color: NocheColors.scrim),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: RemoveSubtitlesSheet(onConfirm: onConfirm, onCancel: onCancel),
        ),
      ],
    ),
  );
}
