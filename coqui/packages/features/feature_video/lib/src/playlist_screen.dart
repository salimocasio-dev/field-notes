/// Playlist detail screen (`docs/proyecto/noche/Noche-Video-Playlist.dc.html`):
/// shows the playlist title, channel, level, Save toggle, Start / Continue CTA,
/// and video list with thumbnails, or an empty-state card with Open in YouTube.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/playlist_place.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/video_store_changes.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:material_ui/material_ui.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    super.key,
    required this.services,
    required this.playlistId,
    this.playlists,
    this.enablePending = kEnablePendingPermissionPlaylists,
    this.personalUseTranscripts = kPersonalUseTranscripts,
    this.openExternalUrl,
  });

  final Services services;
  final String playlistId;
  final List<Playlist>? playlists;
  final bool enablePending;
  final bool personalUseTranscripts;
  final ExternalUrlOpener? openExternalUrl;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late VideoShelf _shelf;
  late TranscriptStore _transcripts;
  late PlaylistPlaceStore _places;
  StreamSubscription<void>? _storeSub;
  Playlist? _playlist;
  bool _saved = false;
  bool _saving = false;
  String? _status;

  Services get _s => widget.services;
  String get _canonicalId =>
      _playlist?.youTubePlaylistId ?? _playlist?.id ?? widget.playlistId;

  @override
  void initState() {
    super.initState();
    final store = _s.storage(videoStorageSpace);
    _shelf = VideoShelf(store);
    _transcripts = TranscriptStore(store);
    _places = PlaylistPlaceStore(store);
    _storeSub = videoStoreChanges(store).listen((_) {
      if (mounted) setState(_syncSaved);
    });
    _playlist = _resolve();
    _syncSaved();
  }

  @override
  void didUpdateWidget(PlaylistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services != widget.services) {
      unawaited(_storeSub?.cancel());
      final store = _s.storage(videoStorageSpace);
      _shelf = VideoShelf(store);
      _transcripts = TranscriptStore(store);
      _places = PlaylistPlaceStore(store);
      _storeSub = videoStoreChanges(store).listen((_) {
        if (mounted) setState(_syncSaved);
      });
    }
    if (oldWidget.services != widget.services ||
        oldWidget.playlistId != widget.playlistId ||
        oldWidget.playlists != widget.playlists ||
        oldWidget.enablePending != widget.enablePending) {
      _playlist = _resolve();
      _status = null;
      _syncSaved();
    }
  }

  @override
  void dispose() {
    unawaited(_storeSub?.cancel());
    super.dispose();
  }

  Playlist? _resolve() => playlistFor(
    widget.playlistId,
    all: widget.playlists ?? kPlaylists,
    enablePending: widget.enablePending,
  );

  bool _matchesCurrentPlaylist(SavedItem i) {
    if (i.kind != SavedKind.playlist) return false;
    if (i.id == _canonicalId ||
        i.id == _playlist?.id ||
        i.id == widget.playlistId) {
      return true;
    }
    final p = _playlist;
    if (p == null) return false;
    return playlistFor(
          i.id,
          all: widget.playlists ?? kPlaylists,
          enablePending: widget.enablePending,
        )?.id ==
        p.id;
  }

  void _syncSaved() {
    final items = _shelf.read();
    _saved = items.any(_matchesCurrentPlaylist);
  }

  Future<void> _toggleSave() async {
    if (_saving) return;
    _saving = true;
    final canonical = _canonicalId;
    final pId = _playlist?.id;
    final rawId = widget.playlistId;
    try {
      final matchingIds = <String>{
        for (final i in _shelf.read())
          if (_matchesCurrentPlaylist(i)) i.id,
      };
      final already = matchingIds.isNotEmpty;
      final String feedback;
      if (already) {
        final idsToRemove = <String>{...matchingIds, canonical, ?pId, rawId};
        for (final id in idsToRemove) {
          await _shelf.remove(SavedKind.playlist, id);
        }
        feedback = VideoWording.removed;
      } else {
        await _shelf.save(SavedKind.playlist, canonical, _s.clock.nowMs());
        feedback = VideoWording.saved;
      }
      if (!mounted) return;
      setState(() {
        _syncSaved();
        _status = feedback;
      });
    } finally {
      _saving = false;
    }
  }

  void _openItem(VideoItem item) {
    final canonical = _canonicalId;
    unawaited(
      _places.save(canonical, item.videoId, alternateId: _playlist?.id),
    );
    _s.nav.go(VideoRoute(item.videoId, playlistId: canonical));
  }

  Future<void> _openInYouTube() async {
    final url = youTubePlaylistUrl(
      playlistId: _playlist != null
          ? _playlist!.youTubePlaylistId
          : widget.playlistId,
      title: _playlist?.title,
    );
    final copied = await openExternalUrlWithFallback(
      url,
      opener: widget.openExternalUrl ?? _s.openExternalUrl,
    );
    if (!mounted) return;
    if (copied) {
      setState(() => _status = VideoWording.youTubeLinkCopied);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _playlist;
    final items = p?.items ?? const <VideoItem>[];
    final currentIndex = p != null ? _places.indexFor(p) : -1;
    final totalMinutes = items.fold<int>(0, (sum, item) => sum + item.minutes);

    return Material(
      color: NocheColors.ground,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: const Key('playlist-list'),
              padding: const EdgeInsetsDirectional.only(bottom: 24),
              children: [
                _header(),
                if (_status != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _status!,
                        key: const Key('playlist-save-status'),
                        style: NocheType.bodySmall.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        VideoWording.playlistLabel.toUpperCase(),
                        style: NocheType.label.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        p?.title ?? VideoWording.savedPlaylist,
                        key: const Key('playlist-title'),
                        style: NocheType.pageTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                      if (p != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          p.creator,
                          key: const Key('playlist-channel'),
                          style: NocheType.body.copyWith(
                            color: NocheColors.label,
                          ),
                        ),
                        Text(
                          VideoWording.levelAccent(p.cefrLevel, p.accent),
                          key: const Key('playlist-level-accent'),
                          style: NocheType.body.copyWith(
                            color: NocheColors.label,
                          ),
                        ),
                      ],
                      if (p != null && items.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          VideoWording.playlistSummary(
                            items.length,
                            totalMinutes,
                          ),
                          key: const Key('playlist-count'),
                          style: NocheType.rowTitle.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _primaryCta(
                          items: items,
                          currentIndex: currentIndex >= 0 ? currentIndex : null,
                        ),
                        const SizedBox(height: 24),
                        Text(
                          VideoWording.videosLabel.toUpperCase(),
                          style: NocheType.label.copyWith(
                            color: NocheColors.label,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (var i = 0; i < items.length; i++)
                          _videoRow(
                            playlist: p,
                            item: items[i],
                            index: i,
                            isCurrent: i == currentIndex,
                          ),
                        const SizedBox(height: 16),
                        Text(
                          p.attribution,
                          style: NocheType.bodySmall.copyWith(
                            color: NocheColors.label,
                          ),
                        ),
                      ] else
                        _emptyCard(),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                _legal(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final label = _saved ? VideoWording.savedLabel : VideoWording.save;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, end: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Pressable(
              key: const Key('playlist-back'),
              disc: true,
              onPressed: _s.nav.back,
              semanticLabel: VideoWording.backToVideos,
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
            Flexible(
              child: Pressable(
                key: const Key('playlist-save'),
                selected: _saved,
                semanticLabel: label,
                onPressed: () => unawaited(_toggleSave()),
                builder: (context, _) => Container(
                  constraints: const BoxConstraints(minHeight: NocheSize.touch),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 14,
                  ),
                  decoration: BoxDecoration(
                    color: NocheColors.panel,
                    border: Border.all(
                      color: _saved ? NocheColors.next : NocheColors.line,
                    ),
                    borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NocheIcon(
                        _saved ? NocheIcons.check : NocheIcons.bookmark,
                        size: 18,
                        color: _saved ? NocheColors.next : NocheColors.text,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NocheType.button.copyWith(
                            color: _saved ? NocheColors.next : NocheColors.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _primaryCta({
    required List<VideoItem> items,
    required int? currentIndex,
  }) {
    final label = VideoWording.playlistAction(
      currentIndex: currentIndex,
      total: items.length,
    );
    final target = items[currentIndex ?? 0];
    return Pressable(
      key: const Key('playlist-go'),
      semanticLabel: label,
      onPressed: () => _openItem(target),
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: NocheSize.primaryHeight),
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: NocheColors.next,
          borderRadius: BorderRadius.circular(NocheSize.primaryRadius),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const NocheIcon(
              NocheIcons.play,
              size: 18,
              color: NocheColors.onAccent,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NocheType.primarySmall.copyWith(
                  color: NocheColors.onAccent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _videoRow({
    required Playlist playlist,
    required VideoItem item,
    required int index,
    required bool isCurrent,
  }) {
    final hasSubs =
        _transcripts.read(item.videoId) != null ||
        bundledTranscriptAssetFor(
              playlist,
              item,
              personalUseTranscripts: widget.personalUseTranscripts,
            ) !=
            null;
    final meta = VideoWording.videoRowMeta(
      minutes: item.minutes,
      hasSubtitles: hasSubs,
      isCurrent: isCurrent,
    );
    return Pressable(
      key: Key('playlist-item-$index'),
      selected: isCurrent,
      semanticLabel: '${index + 1}, ${item.title}, $meta',
      onPressed: () => _openItem(item),
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsetsDirectional.all(8),
        decoration: BoxDecoration(
          color: isCurrent ? NocheColors.panel : null,
          border: isCurrent ? Border.all(color: NocheColors.line) : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Center(
                child: Text(
                  '${index + 1}',
                  style: NocheType.bodySmall.copyWith(
                    color: isCurrent
                        ? NocheColors.listening
                        : NocheColors.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            YouTubeThumbnail(
              videoId: item.videoId,
              width: 80,
              height: 45,
              borderRadius: 8,
              imageKey: Key('playlist-thumb-${item.videoId}'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.body.copyWith(
                      color: NocheColors.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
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
    );
  }

  Widget _emptyCard() => Padding(
    padding: const EdgeInsetsDirectional.only(top: 16),
    child: Container(
      key: const Key('playlist-empty-card'),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: NocheColors.panel,
        border: Border.all(color: NocheColors.line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            VideoWording.noQueueableVideos,
            style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 14),
          Pressable(
            key: const Key('playlist-open-youtube'),
            semanticLabel: VideoWording.openInYouTube,
            onPressed: () => unawaited(_openInYouTube()),
            builder: (context, _) => Container(
              constraints: const BoxConstraints(minHeight: NocheSize.touch),
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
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
                      style: NocheType.button.copyWith(color: NocheColors.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const NocheIcon(
                    NocheIcons.externalLink,
                    size: 16,
                    color: NocheColors.text,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _legal() => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
    child: Column(
      key: const Key('playlist-legal'),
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
