import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/library_shelf_widgets.dart';
import 'package:feature_library/src/video_shelf.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class LibraryVideosShelf extends StatelessWidget {
  const LibraryVideosShelf({
    super.key,
    required this.videoShelf,
    required this.lang,
    required this.onOpenAllVideos,
    required this.onOpenVideo,
  });

  final LibraryVideoShelfData videoShelf;
  final Language lang;
  final VoidCallback? onOpenAllVideos;
  final ValueChanged<LibraryVideoCard>? onOpenVideo;

  @override
  Widget build(BuildContext context) {
    final cards = videoShelf.visibleCards;
    return Padding(
      key: const Key('library-videos-shelf'),
      padding: const EdgeInsetsDirectional.only(start: 16, top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    LibraryWording.videosSection.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                ),
              ),
              Pressable(
                key: const Key('library-videos-entry'),
                onPressed: onOpenAllVideos,
                semanticLabel: LibraryWording.allVideos,
                builder: (context, _) => SizedBox(
                  height: NocheSize.touch,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 12,
                      end: 16,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NocheLtr(
                          child: Text(
                            LibraryWording.allVideos,
                            maxLines: 1,
                            softWrap: false,
                            style: NocheType.buttonStrong.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const NocheIcon(
                          _forwardChevronIcon,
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
          if (cards.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 16, 16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: NocheLtr(
                  child: Text(
                    LibraryWording.videosEmptyNoSuggestions,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ),
              ),
            )
          else ...[
            if (!videoShelf.hasSaved)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16, bottom: 10),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: NocheLtr(
                    child: Text(
                      LibraryWording.videosEmptyPrompt,
                      style: NocheType.body.copyWith(color: NocheColors.label),
                    ),
                  ),
                ),
              ),
            Stack(
              alignment: AlignmentDirectional.topStart,
              children: [
                const PositionedDirectional(
                  start: 0,
                  end: 0,
                  top: 120,
                  child: LibraryShelfPlank(),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 132,
                  ),
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      key: const Key('library-videos-scroll'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsetsDirectional.only(end: 16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < cards.length; i++) ...[
                            if (i > 0) const SizedBox(width: 12),
                            _VideoShelfCard(
                              card: cards[i],
                              lang: lang,
                              onPressed: onOpenVideo == null
                                  ? null
                                  : () => onOpenVideo!(cards[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

const NocheIconData _forwardChevronIcon = NocheIconData(
  [NocheIconShape('M9 5l7 7-7 7')],
  strokeWidth: 2.4,
  matchTextDirection: true,
);

const NocheIconData _playlistIcon = NocheIconData([
  NocheIconShape('M4 7h11M4 12h11M4 17h7'),
  NocheIconShape('M17 14v6l4-3z', fill: true, stroke: false),
], strokeWidth: 2);

class _VideoShelfCard extends StatelessWidget {
  const _VideoShelfCard({
    required this.card,
    required this.lang,
    required this.onPressed,
  });

  final LibraryVideoCard card;
  final Language lang;
  final VoidCallback? onPressed;

  static const _thumbRadius = BorderRadiusDirectional.only(
    topStart: Radius.circular(10),
    topEnd: Radius.circular(10),
    bottomStart: Radius.circular(3),
    bottomEnd: Radius.circular(3),
  );

  @override
  Widget build(BuildContext context) {
    final isVideo = card.kind == LibraryVideoKind.video;
    final showPlaylistCount =
        !isVideo && card.videoCount != null && card.videoCount! > 0;
    final durationText = isVideo
        ? LibraryWording.videoDurationBadge(
            durationSeconds: card.durationSeconds,
            totalMinutes: card.effectiveTotalMinutes,
          )
        : '';
    final progressFraction = card.progressFraction;
    final thumbnailUrl = card.thumbnailUrl;
    final metaLine = isVideo
        ? LibraryWording.videoMeta(
            watchedMinutes: card.effectiveWatchedMinutes,
            totalMinutes: card.effectiveTotalMinutes,
          )
        : card.suggested
        ? LibraryWording.suggestedPlaylistMeta(
            cefrLevel: card.cefrLevel,
            accent: card.accent,
          )
        : LibraryWording.savedPlaylistMeta(
            watchedCount: card.watchedCount,
            videoCount: card.videoCount,
          );
    final locale = Locale(lang.code);
    final fallbackTitle = isVideo
        ? LibraryWording.savedVideoFallbackTitle
        : LibraryWording.savedPlaylistFallbackTitle;
    final effectiveTitle = card.hasTitle ? card.title.trim() : fallbackTitle;

    return Pressable(
      key: ValueKey('library-video:${card.id}'),
      onPressed: onPressed,
      semanticLabel: '$effectiveTitle, $metaLine',
      builder: (context, _) => SizedBox(
        width: 213,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: LibraryWording.videoThumbnailSemantic,
              image: true,
              child: SizedBox(
                width: 213,
                height: 120,
                child: ClipRRect(
                  borderRadius: _thumbRadius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: NocheColors.panel),
                      if (thumbnailUrl != null)
                        Image.network(
                          thumbnailUrl,
                          key: ValueKey('library-video-thumb:${card.id}'),
                          width: 213,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              _VideoThumbnailFallback(
                                cardId: card.id,
                                showPlayMark: !isVideo,
                                playlistOverlayWidth: showPlaylistCount
                                    ? 66
                                    : 0,
                              ),
                        )
                      else
                        _VideoThumbnailFallback(
                          cardId: card.id,
                          showPlayMark: !isVideo,
                          playlistOverlayWidth: showPlaylistCount ? 66 : 0,
                        ),
                      if (isVideo)
                        Center(child: _VideoPlayMark(cardId: card.id)),
                      if (isVideo && durationText.isNotEmpty)
                        PositionedDirectional(
                          end: 6,
                          bottom: 9,
                          child: Container(
                            key: ValueKey('library-video-duration:${card.id}'),
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: NocheColors.ground.withValues(alpha: 0.86),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: NocheLtr(
                              child: Text(
                                durationText,
                                maxLines: 1,
                                softWrap: false,
                                style: NocheType.label.copyWith(
                                  letterSpacing: 0,
                                  color: NocheColors.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (isVideo &&
                          progressFraction != null &&
                          progressFraction > 0)
                        PositionedDirectional(
                          start: 0,
                          end: 0,
                          bottom: 0,
                          height: 4,
                          child: ColoredBox(
                            key: ValueKey('library-video-progress:${card.id}'),
                            color: NocheColors.text.withValues(alpha: 0.28),
                            child: FractionallySizedBox(
                              alignment: AlignmentDirectional.centerStart,
                              widthFactor: progressFraction,
                              child: const ColoredBox(color: NocheColors.next),
                            ),
                          ),
                        ),
                      if (showPlaylistCount)
                        PositionedDirectional(
                          top: 0,
                          bottom: 0,
                          end: 0,
                          width: 66,
                          child: ColoredBox(
                            key: ValueKey(
                              'library-video-playlist-count:${card.id}',
                            ),
                            color: NocheColors.ground.withValues(alpha: 0.80),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                NocheLtr(
                                  child: Text(
                                    '${card.videoCount}',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: NocheType.rowTitle.copyWith(
                                      color: NocheColors.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const NocheIcon(
                                  _playlistIcon,
                                  size: 20,
                                  color: NocheColors.text,
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: NocheColors.line,
                                width: 1,
                              ),
                              borderRadius: _thumbRadius,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (card.hasTitle)
              Text(
                card.title.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                locale: locale,
                style: NocheType.forScript(
                  NocheType.button.copyWith(height: 18 / 14),
                  lang.script,
                ).copyWith(color: NocheColors.text),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: NocheLtr(
                  child: Text(
                    fallbackTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.button.copyWith(
                      height: 18 / 14,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: NocheLtr(
                child: Text(
                  metaLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.label.copyWith(
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                    height: 16 / 12,
                    color: NocheColors.label,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoPlayMark extends StatelessWidget {
  const _VideoPlayMark({required this.cardId});

  final String cardId;

  @override
  Widget build(BuildContext context) => Container(
    key: ValueKey('library-video-play-mark:$cardId'),
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: NocheColors.ground.withValues(alpha: 0.74),
      shape: BoxShape.circle,
    ),
    alignment: AlignmentDirectional.center,
    child: const NocheIcon(NocheIcons.play, size: 16, color: NocheColors.text),
  );
}

class _VideoThumbnailFallback extends StatelessWidget {
  const _VideoThumbnailFallback({
    required this.cardId,
    required this.showPlayMark,
    required this.playlistOverlayWidth,
  });

  final String cardId;
  final bool showPlayMark;
  final double playlistOverlayWidth;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: ValueKey('library-video-thumb-fallback:$cardId'),
    color: NocheColors.panel,
    child: showPlayMark
        ? Padding(
            padding: EdgeInsetsDirectional.only(end: playlistOverlayWidth),
            child: Center(child: _VideoPlayMark(cardId: cardId)),
          )
        : const SizedBox.expand(),
  );
}
