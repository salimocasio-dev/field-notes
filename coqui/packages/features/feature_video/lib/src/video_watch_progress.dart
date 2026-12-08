/// Per-video watch progress and metadata persisted in `feature_video`'s
/// `'video'` storage space.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_video/src/video_store_changes.dart';
import 'package:material_ui/material_ui.dart';

/// Persisted watch state for one YouTube video.
///
/// `watchedSeconds` tracks the furthest playback position reached for
/// resume/progress-bar display (separate from `PlayTimeCounter` listening
/// minutes), and `completed` marks reaching >= 90% duration or `VideoPlayState.ended`.
@immutable
class VideoWatchProgress {
  const VideoWatchProgress({
    required this.watchedSeconds,
    this.durationSeconds,
    this.completed = false,
    this.title,
  });

  final int watchedSeconds;
  final int? durationSeconds;
  final bool completed;
  final String? title;

  Map<String, Object> toJson() => {
    'watchedSeconds': watchedSeconds,
    'durationSeconds': ?durationSeconds,
    'completed': completed,
    'title': ?title,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VideoWatchProgress &&
          other.watchedSeconds == watchedSeconds &&
          other.durationSeconds == durationSeconds &&
          other.completed == completed &&
          other.title == title;

  @override
  int get hashCode =>
      Object.hash(watchedSeconds, durationSeconds, completed, title);

  @override
  String toString() =>
      'VideoWatchProgress(watchedSeconds: $watchedSeconds, '
      'durationSeconds: $durationSeconds, completed: $completed, '
      'title: $title)';
}

/// Reads and updates per-video watch progress under `'watch_progress'`.
class VideoWatchProgressStore {
  VideoWatchProgressStore(this._store);

  final KeyValueStore _store;
  static const _key = 'watch_progress';

  /// Reads all stored watch progress entries, returning `{}` on missing or
  /// unreadable data.
  Map<String, VideoWatchProgress> readAll() {
    final raw = _store.read(_key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, VideoWatchProgress>{};
      for (final entry in decoded.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || key.isEmpty || value is! Map) continue;
        final rawWatched = value['watchedSeconds'];
        final watched = rawWatched is num && rawWatched.isFinite
            ? math.max(0, rawWatched.toInt())
            : 0;
        final rawDuration = value['durationSeconds'];
        final int? duration;
        if (rawDuration is num && rawDuration.isFinite) {
          final parsed = rawDuration.toInt();
          duration = parsed > 0 ? parsed : null;
        } else {
          duration = null;
        }
        final completed = value['completed'] == true;
        final rawTitle = value['title'];
        final trimmed = rawTitle is String ? rawTitle.trim() : null;
        final title = trimmed != null && trimmed.isNotEmpty ? trimmed : null;
        result[key] = VideoWatchProgress(
          watchedSeconds: watched,
          durationSeconds: duration,
          completed: completed,
          title: title,
        );
      }
      return result;
    } on FormatException {
      return {};
    }
  }

  /// Returns the watch progress for [videoId], or null when none is recorded.
  VideoWatchProgress? read(String videoId) => readAll()[videoId];

  /// Whether [videoId] has recorded watch progress (`completed` or positive
  /// `watchedSeconds`).
  bool isWatched(String videoId) {
    final p = read(videoId);
    return p != null && (p.completed || p.watchedSeconds > 0);
  }

  /// Merges and persists watch progress for [videoId], notifying store
  /// listeners only when the stored entry changes.
  Future<void> record(
    String videoId, {
    int? watchedSeconds,
    int? durationSeconds,
    bool completed = false,
    String? title,
  }) async {
    if (videoId.isEmpty) return;
    final map = readAll();
    final prev = map[videoId];
    final nextDuration = (durationSeconds != null && durationSeconds > 0)
        ? durationSeconds
        : prev?.durationSeconds;
    final incomingWatched = (watchedSeconds != null && watchedSeconds > 0)
        ? watchedSeconds
        : 0;
    var rawWatched = math.max(prev?.watchedSeconds ?? 0, incomingWatched);
    if (completed && nextDuration != null && nextDuration > 0) {
      rawWatched = math.max(rawWatched, nextDuration);
    }
    final nextWatched = (nextDuration != null && nextDuration > 0)
        ? rawWatched.clamp(0, nextDuration)
        : rawWatched;
    final nextCompleted =
        (prev?.completed ?? false) ||
        completed ||
        (nextDuration != null &&
            nextDuration > 0 &&
            nextWatched >= (nextDuration * 0.9).floor());
    final trimmed = title?.trim();
    final nextTitle = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : prev?.title;
    if (nextWatched == 0 &&
        nextDuration == null &&
        !nextCompleted &&
        nextTitle == null) {
      return;
    }
    final next = VideoWatchProgress(
      watchedSeconds: nextWatched,
      durationSeconds: nextDuration,
      completed: nextCompleted,
      title: nextTitle,
    );
    if (next == prev) return;
    map[videoId] = next;
    await _store.write(
      _key,
      jsonEncode({for (final e in map.entries) e.key: e.value.toJson()}),
    );
    notifyVideoStoreChanged(_store);
  }
}
