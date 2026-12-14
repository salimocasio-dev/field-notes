/// Video info, playlist queue, and legal footer sections for [VideoScreen].
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:material_ui/material_ui.dart';

class VideoInfoSection extends StatelessWidget {
  const VideoInfoSection({
    super.key,
    required this.title,
    required this.author,
    required this.totalMinutes,
  });

  final String title;
  final String author;
  final int? totalMinutes;

  @override
  Widget build(BuildContext context) {
    final byline = [
      if (author.isNotEmpty) author,
      if (totalMinutes != null) '$totalMinutes min',
      VideoWording.onYouTube,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty) ...[
            Text(title, style: NocheType.row.copyWith(color: NocheColors.text)),
            const SizedBox(height: 4),
          ],
          Text(
            byline,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
        ],
      ),
    );
  }
}

/// Previous / Next and a collapsible "Up next" list, below the transcript.
class VideoQueueSection extends StatelessWidget {
  const VideoQueueSection({
    super.key,
    required this.playlist,
    required this.currentIndex,
    required this.queueOpen,
    required this.onToggleQueue,
    required this.onSelectIndex,
  });

  final Playlist playlist;
  final int currentIndex;
  final bool queueOpen;
  final VoidCallback onToggleQueue;
  final ValueChanged<int> onSelectIndex;

  @override
  Widget build(BuildContext context) {
    final p = playlist;
    final i = currentIndex;
    final last = p.items.length - 1;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
      child: Column(
        key: const Key('video-queue'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _QueueButton(
                  key: const Key('video-prev'),
                  label: VideoWording.previous,
                  enabled: i > 0,
                  onPressed: () => onSelectIndex(i - 1),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _QueueButton(
                  key: const Key('video-next'),
                  label: VideoWording.next,
                  enabled: i >= 0 && i < last,
                  onPressed: () => onSelectIndex(i + 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Pressable(
            key: const Key('video-queue-toggle'),
            onPressed: onToggleQueue,
            semanticLabel: queueOpen
                ? VideoWording.hideQueue
                : VideoWording.showQueue,
            builder: (context, _) => ConstrainedBox(
              constraints: const BoxConstraints(minHeight: NocheSize.touch),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${VideoWording.upNext} · ${p.title} · '
                      '${VideoWording.position(i, p.items.length)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NocheType.body.copyWith(
                        color: NocheColors.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  NocheIcon(
                    queueOpen ? NocheIcons.chevronUp : NocheIcons.chevronDown,
                    size: 20,
                    color: NocheColors.text,
                  ),
                ],
              ),
            ),
          ),
          if (queueOpen)
            for (var n = 0; n < p.items.length; n++)
              Pressable(
                key: Key('video-queue-item-$n'),
                onPressed: () => onSelectIndex(n),
                semanticLabel: p.items[n].title,
                selected: n == i,
                builder: (context, _) => Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: n == i ? NocheColors.litSentence : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        child: Center(
                          child: Text(
                            '${n + 1}',
                            style: NocheType.bodySmall.copyWith(
                              color: n == i
                                  ? NocheColors.listening
                                  : NocheColors.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      YouTubeThumbnail(
                        videoId: p.items[n].videoId,
                        width: 64,
                        height: 36,
                        borderRadius: 6,
                        imageKey: Key(
                          'video-queue-thumb-${p.items[n].videoId}',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              p.items[n].title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NocheType.body.copyWith(
                                color: n == i
                                    ? NocheColors.next
                                    : NocheColors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${p.items[n].minutes} min',
                              style: NocheType.bodySmall.copyWith(
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Previous / Next: a pill that greys out when there is nothing that way.
class _QueueButton extends StatelessWidget {
  const _QueueButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: enabled ? onPressed : null,
      semanticLabel: label,
      builder: (context, _) => Container(
        height: NocheSize.touch,
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          color: NocheColors.lessonPanel,
          border: Border.all(color: NocheColors.lessonLine),
          borderRadius: BorderRadius.circular(NocheSize.touch / 2),
        ),
        child: Text(
          label,
          style: NocheType.body.copyWith(
            color: enabled ? NocheColors.text : NocheColors.label,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class VideoLegalFooter extends StatelessWidget {
  const VideoLegalFooter({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in const [
          VideoWording.youTubeTerms,
          VideoWording.googlePrivacy,
        ])
          Text(
            line,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
      ],
    ),
  );
}
