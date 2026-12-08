/// Persisted playlist position ("place") and session return handoff between
/// [VideosScreen] / [PlaylistScreen] and [VideoScreen].
library;

import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_store_changes.dart';

/// Persists the last opened `videoId` per playlist in `video` storage so the
/// playlist screen shows `Continue · X of N` and highlights `You are here`.
class PlaylistPlaceStore {
  PlaylistPlaceStore(this._store);

  final KeyValueStore _store;
  static const _key = 'playlist_places';

  Map<String, String> _readAll() {
    final raw = _store.read(_key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String &&
              (entry.key as String).isNotEmpty &&
              entry.value is String &&
              (entry.value as String).isNotEmpty)
            entry.key as String: entry.value as String,
      };
    } on FormatException {
      return {};
    }
  }

  /// Returns the stored `videoId` for [playlistId] (or [alternateId] if
  /// present), or `null` when missing or unreadable.
  String? read(String playlistId, {String? alternateId}) {
    final map = _readAll();
    return map[playlistId] ?? (alternateId != null ? map[alternateId] : null);
  }

  /// Saves [videoId] under canonical [playlistId] and removes any stale
  /// [alternateId] key when different.
  Future<void> save(
    String playlistId,
    String videoId, {
    String? alternateId,
  }) async {
    final map = _readAll();
    if (map[playlistId] == videoId &&
        (alternateId == null ||
            alternateId == playlistId ||
            !map.containsKey(alternateId))) {
      return;
    }
    map[playlistId] = videoId;
    if (alternateId != null && alternateId != playlistId) {
      map.remove(alternateId);
    }
    await _store.write(_key, jsonEncode(map));
    notifyVideoStoreChanged(_store);
  }

  /// Returns the 0-based index of the saved video in [playlist], or `-1` if
  /// none or no longer in [playlist].
  int indexFor(Playlist playlist) {
    final videoId = read(
      playlist.youTubePlaylistId ?? playlist.id,
      alternateId: playlist.id,
    );
    if (videoId == null) return -1;
    return playlist.indexOf(videoId);
  }
}

/// Session handoff recorded when stepping between [PlaylistScreen] and
/// [VideoScreen] so Back returns to the playlist screen first.
class PlaylistNavReturn {
  const PlaylistNavReturn({
    required this.playlistId,
    required this.openedFromHub,
  });

  final String playlistId;
  final bool openedFromHub;
}

final Expando<PlaylistNavReturn> _navReturns = Expando<PlaylistNavReturn>(
  'playlistNavReturn',
);

/// Records that [nav] should show [playlistId] in [PlaylistScreen] next time
/// [VideosScreen] mounts or resumes.
void markPlaylistNavReturn(
  AppNavigator nav, {
  required String playlistId,
  required bool openedFromHub,
}) {
  _navReturns[nav] = PlaylistNavReturn(
    playlistId: playlistId,
    openedFromHub: openedFromHub,
  );
}

/// Reads the current [PlaylistNavReturn] for [nav] without clearing it.
PlaylistNavReturn? peekPlaylistNavReturn(AppNavigator nav) => _navReturns[nav];

/// Reads and clears the current [PlaylistNavReturn] for [nav].
PlaylistNavReturn? takePlaylistNavReturn(AppNavigator nav) {
  final value = _navReturns[nav];
  _navReturns[nav] = null;
  return value;
}

/// Clears any pending [PlaylistNavReturn] for [nav].
void clearPlaylistNavReturn(AppNavigator nav) {
  _navReturns[nav] = null;
}
