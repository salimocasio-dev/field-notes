/// Read-only [VideoShelfSource] backed by `feature_video`'s `'video'`
/// storage space and playlist registry.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/learner.dart';
import 'package:feature_video/src/playlist_place.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_feed.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/video_store_changes.dart';
import 'package:feature_video/src/video_watch_progress.dart';

/// Creates the read-only [VideoShelfSource] backed by `feature_video`'s
/// `'video'` storage space and playlist registry.
VideoShelfSource createVideoShelfSource({
  KeyValueStore Function(String space)? storage,
  KeyValueStore? videoStore,
  ProgressStore? progress,
  String? Function()? languageCode,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) {
  final store = videoStore ?? storage?.call(videoStorageSpace);
  if (store == null) {
    throw ArgumentError(
      'createVideoShelfSource requires either storage or videoStore.',
    );
  }
  return RegistryVideoShelfSource(
    store: store,
    progress: progress,
    languageCode: languageCode,
    enablePending: enablePending,
  );
}

/// [VideoShelfSource] implementation backed by [VideoShelf],
/// [PlaylistPlaceStore], [VideoWatchProgressStore], and [kPlaylists].
class RegistryVideoShelfSource implements VideoShelfSource {
  RegistryVideoShelfSource({
    required KeyValueStore store,
    this._progress,
    this._learnerLevel,
    this._languageCode,
    this._playlists = kPlaylists,
    this._enablePending = kEnablePendingPermissionPlaylists,
  }) : _store = store,
       _videoShelf = VideoShelf(store),
       _watchProgress = VideoWatchProgressStore(store);

  final KeyValueStore _store;
  final ProgressStore? _progress;
  final String? Function()? _learnerLevel;
  final String? Function()? _languageCode;
  final List<Playlist> _playlists;
  final bool _enablePending;
  final VideoShelf _videoShelf;
  final VideoWatchProgressStore _watchProgress;

  late final StreamController<void> _changes = StreamController<void>.broadcast(
    onListen: _attach,
    onCancel: _detach,
  );
  StreamSubscription<void>? _storeSub;
  StreamSubscription<void>? _progressSub;

  @override
  Stream<void> get changes => _changes.stream;

  void _attach() {
    _storeSub ??= videoStoreChanges(_store)
        .listen((_) => _emitChange(), onError: (Object _, StackTrace _) {});
    final progress = _progress;
    if (progress != null && _progressSub == null) {
      try {
        _progressSub = progress.changes.listen(
          (_) => _emitChange(),
          onError: (Object _, StackTrace _) {},
        );
      } on Object {
        // Never allow an upstream stream accessor failure to surface.
      }
    }
  }

  void _detach() {
    unawaited(_storeSub?.cancel());
    _storeSub = null;
    unawaited(_progressSub?.cancel());
    _progressSub = null;
  }

  void _emitChange() {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  @override
  VideoShelfData get shelf {
    try {
      final saved = _videoShelf.read();
      if (saved.isNotEmpty) {
        return _buildSavedShelf(saved);
      }
      return _buildSuggestedShelf();
    } on Object {
      return VideoShelfData.empty;
    }
  }

  VideoShelfData _buildSavedShelf(List<SavedItem> saved) {
    final watchMap = _watchProgress.readAll();
    final places = PlaylistPlaceStore(_store);
    final enabled = enabledPlaylists(
      all: _playlists,
      enablePending: _enablePending,
    );
    final cards = <VideoShelfCard>[];
    final seen = <String>{};

    for (final item in saved) {
      if (item.kind == SavedKind.video) {
        final dedupKey = 'video:${item.id}';
        if (!seen.add(dedupKey)) continue;
        cards.add(_buildSavedVideoCard(item.id, enabled, watchMap));
      } else {
        final p = playlistFor(
          item.id,
          all: _playlists,
          enablePending: _enablePending,
        );
        final dedupKey = 'playlist:${p?.youTubePlaylistId ?? p?.id ?? item.id}';
        if (!seen.add(dedupKey)) continue;
        cards.add(_buildSavedPlaylistCard(item.id, p, places, watchMap));
      }
    }

    return VideoShelfData(
      cards: List<VideoShelfCard>.unmodifiable(cards),
      hasSaved: true,
    );
  }

  VideoShelfCard _buildSavedVideoCard(
    String videoId,
    List<Playlist> enabled,
    Map<String, VideoWatchProgress> watchMap,
  ) {
    VideoItem? knownVideo;
    Playlist? knownPlaylist;
    for (final p in enabled) {
      for (final v in p.items) {
        if (v.videoId == videoId) {
          knownVideo = v;
          knownPlaylist = p;
          break;
        }
      }
      if (knownVideo != null) break;
    }

    final wp = watchMap[videoId];
    final durationSeconds =
        (wp?.durationSeconds != null && wp!.durationSeconds! > 0)
        ? wp.durationSeconds
        : null;
    final watchedSeconds = (wp != null && wp.watchedSeconds > 0)
        ? wp.watchedSeconds
        : null;
    final totalMinutes = (knownVideo != null && knownVideo.minutes > 0)
        ? knownVideo.minutes
        : (durationSeconds != null
              ? (durationSeconds / 60).round().clamp(1, 1000000)
              : null);
    final watchedMinutes = watchedSeconds != null
        ? (watchedSeconds / 60).round().clamp(1, totalMinutes ?? 1000000)
        : null;
    final validVideoId = isYouTubeVideoId(videoId) ? videoId : null;

    return VideoShelfCard(
      id: videoId,
      kind: VideoShelfKind.video,
      title: knownVideo?.title ?? wp?.title ?? '',
      thumbnailVideoId: validVideoId,
      openVideoId: validVideoId,
      playlistId: null,
      durationSeconds: durationSeconds,
      watchedSeconds: watchedSeconds,
      totalMinutes: totalMinutes,
      watchedMinutes: watchedMinutes,
      cefrLevel: knownVideo?.cefrLevel ?? knownPlaylist?.cefrLevel,
      accent: knownPlaylist?.accent,
      suggested: false,
    );
  }

  VideoShelfCard _buildSavedPlaylistCard(
    String savedId,
    Playlist? p,
    PlaylistPlaceStore places,
    Map<String, VideoWatchProgress> watchMap,
  ) {
    if (p == null) {
      return VideoShelfCard(
        id: savedId,
        kind: VideoShelfKind.playlist,
        title: '',
        thumbnailVideoId: null,
        openVideoId: null,
        playlistId: savedId,
        suggested: false,
      );
    }

    final canonicalId = p.youTubePlaylistId ?? p.id;
    final items = p.items;
    final placeIndex = items.isNotEmpty ? places.indexFor(p) : -1;
    final nextVideoId = items.isEmpty
        ? null
        : (placeIndex >= 0 ? items[placeIndex].videoId : items.first.videoId);
    final thumbId = items.isNotEmpty ? items.first.videoId : null;
    final videoCount = items.isNotEmpty ? items.length : null;
    final totalMinutes = _playlistTotalMinutes(items);
    final trackedWatched = items.where((v) {
      final wp = watchMap[v.videoId];
      return wp != null && (wp.completed || wp.watchedSeconds > 0);
    }).length;
    final watchedCount =
        (items.isEmpty || (trackedWatched == 0 && placeIndex < 0))
        ? null
        : math
              .max(trackedWatched, placeIndex > 0 ? placeIndex : 0)
              .clamp(0, items.length);
    final watchedSecSum = items.fold<int>(
      0,
      (sum, v) => sum + (watchMap[v.videoId]?.watchedSeconds ?? 0),
    );
    final watchedMinutes = watchedSecSum > 0
        ? (watchedSecSum / 60).round().clamp(1, totalMinutes ?? 1000000)
        : null;

    return VideoShelfCard(
      id: savedId,
      kind: VideoShelfKind.playlist,
      title: p.title,
      thumbnailVideoId: thumbId,
      openVideoId: nextVideoId,
      playlistId: canonicalId,
      totalMinutes: totalMinutes,
      watchedMinutes: watchedMinutes,
      videoCount: videoCount,
      watchedCount: watchedCount,
      cefrLevel: p.cefrLevel,
      accent: p.accent,
      suggested: false,
    );
  }

  VideoShelfData _buildSuggestedShelf() {
    var enabled = enabledPlaylists(
      all: _playlists,
      enablePending: _enablePending,
    );
    if (_languageCode != null) {
      final code = _safeCall(_languageCode)?.trim().toLowerCase();
      if (code != null && code.isNotEmpty) {
        enabled = [
          for (final p in enabled)
            if (p.language.toLowerCase() == code) p,
        ];
      }
    }
    if (enabled.isEmpty) {
      return VideoShelfData.empty;
    }

    final level = _resolveLevel();
    final ranked = rankFeed([
      for (final p in enabled) FeedEntry(playlist: p),
    ], level);
    final cards = <VideoShelfCard>[
      for (final entry in ranked) _suggestedCard(entry.playlist),
    ];
    return VideoShelfData(
      cards: List<VideoShelfCard>.unmodifiable(cards),
      hasSaved: false,
    );
  }

  VideoShelfCard _suggestedCard(Playlist p) {
    final items = p.items;
    return VideoShelfCard(
      id: p.id,
      kind: VideoShelfKind.playlist,
      title: p.title,
      thumbnailVideoId: items.isNotEmpty ? items.first.videoId : null,
      openVideoId: items.isNotEmpty ? items.first.videoId : null,
      playlistId: p.youTubePlaylistId ?? p.id,
      totalMinutes: _playlistTotalMinutes(items),
      videoCount: items.isNotEmpty ? items.length : null,
      cefrLevel: p.cefrLevel,
      accent: p.accent,
      suggested: true,
    );
  }

  int? _playlistTotalMinutes(List<VideoItem> items) {
    final sumMinutes = items.fold<int>(
      0,
      (sum, v) => sum + (v.minutes > 0 ? v.minutes : 0),
    );
    return sumMinutes > 0 ? sumMinutes : null;
  }

  String? _resolveLevel() {
    final explicit = _safeCall(_learnerLevel)?.trim().toUpperCase();
    if (explicit != null && cefrLevels.contains(explicit)) {
      return explicit;
    }
    return learnerCefrLevel(_safeLevelResult());
  }

  Map<String, dynamic>? _safeLevelResult() {
    final progress = _progress;
    if (progress == null) return null;
    try {
      return progress.levelResult;
    } on Object {
      return null;
    }
  }

  String? _safeCall(String? Function()? fn) {
    if (fn == null) return null;
    try {
      return fn();
    } on Object {
      return null;
    }
  }
}
