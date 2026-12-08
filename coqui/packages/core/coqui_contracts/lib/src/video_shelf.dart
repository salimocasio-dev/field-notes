/// The Videos shelf that a screen outside the videos feature shows: the
/// learner's saved videos and playlists, or playlists suggested for the
/// learner's level when nothing is saved.
library;

import 'package:collection/collection.dart';

/// What one Videos shelf card stands for.
enum VideoShelfKind { video, playlist }

/// One card on the Videos shelf. Plain data: the screen that draws it builds
/// the thumbnail address, the route and the progress bar from these fields.
class VideoShelfCard {
  const VideoShelfCard({
    required this.id,
    required this.kind,
    this.title = '',
    this.thumbnailVideoId,
    this.openVideoId,
    this.playlistId,
    this.durationSeconds,
    this.watchedSeconds,
    this.totalMinutes,
    this.watchedMinutes,
    this.videoCount,
    this.watchedCount,
    this.cefrLevel,
    this.accent,
    this.suggested = false,
  });

  /// The saved item's id: the YouTube video id of a video, the playlist's id
  /// for a playlist.
  final String id;

  final VideoShelfKind kind;

  /// The title as saved, or empty when it is not known (the screen supplies
  /// its own fallback).
  final String title;

  /// The YouTube video id whose picture the card shows, or null for none.
  final String? thumbnailVideoId;

  /// The YouTube video id the card opens (for a playlist, the video to play
  /// next), or null when it is not known yet.
  final String? openVideoId;

  /// The playlist the card belongs to or opens, or null for a lone video.
  final String? playlistId;

  /// A video's length and how much of it was watched, in seconds.
  final int? durationSeconds;
  final int? watchedSeconds;

  /// A playlist's length and how much of it was watched, in minutes.
  final int? totalMinutes;
  final int? watchedMinutes;

  /// How many videos a playlist has and how many of them were watched.
  final int? videoCount;
  final int? watchedCount;

  /// The level the item is meant for (`A1`, `A2`...), or null.
  final String? cefrLevel;

  /// The speakers' accent label, or null.
  final String? accent;

  /// True for a playlist suggested for the learner's level, false for an item
  /// the learner saved.
  final bool suggested;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VideoShelfCard &&
          other.id == id &&
          other.kind == kind &&
          other.title == title &&
          other.thumbnailVideoId == thumbnailVideoId &&
          other.openVideoId == openVideoId &&
          other.playlistId == playlistId &&
          other.durationSeconds == durationSeconds &&
          other.watchedSeconds == watchedSeconds &&
          other.totalMinutes == totalMinutes &&
          other.watchedMinutes == watchedMinutes &&
          other.videoCount == videoCount &&
          other.watchedCount == watchedCount &&
          other.cefrLevel == cefrLevel &&
          other.accent == accent &&
          other.suggested == suggested;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    title,
    thumbnailVideoId,
    openVideoId,
    playlistId,
    durationSeconds,
    watchedSeconds,
    totalMinutes,
    watchedMinutes,
    videoCount,
    watchedCount,
    cefrLevel,
    accent,
    suggested,
  );

  @override
  String toString() =>
      'VideoShelfCard(id: $id, kind: $kind, title: $title, '
      'thumbnailVideoId: $thumbnailVideoId, openVideoId: $openVideoId, '
      'playlistId: $playlistId, durationSeconds: $durationSeconds, '
      'watchedSeconds: $watchedSeconds, totalMinutes: $totalMinutes, '
      'watchedMinutes: $watchedMinutes, videoCount: $videoCount, '
      'watchedCount: $watchedCount, cefrLevel: $cefrLevel, '
      'accent: $accent, suggested: $suggested)';
}

/// What the Videos shelf shows now.
class VideoShelfData {
  const VideoShelfData({required this.cards, required this.hasSaved});

  /// Nothing saved and nothing suggested.
  static const VideoShelfData empty = VideoShelfData(
    cards: [],
    hasSaved: false,
  );

  /// The cards in shelf order. Callers never change the list.
  final List<VideoShelfCard> cards;

  /// True when [cards] are the learner's saved items, false when they are
  /// suggestions (or there are none).
  final bool hasSaved;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VideoShelfData &&
          const ListEquality<VideoShelfCard>().equals(other.cards, cards) &&
          other.hasSaved == hasSaved;

  @override
  int get hashCode => Object.hash(Object.hashAll(cards), hasSaved);

  @override
  String toString() => 'VideoShelfData(cards: $cards, hasSaved: $hasSaved)';
}

/// Read-only view of the learner's videos for screens outside the videos
/// feature. The videos feature implements it; nobody else reads its storage.
abstract interface class VideoShelfSource {
  /// The shelf now. Never throws: [VideoShelfData.empty] when there is nothing
  /// to show or the videos' data cannot be read.
  VideoShelfData get shelf;

  /// Fires after the saved videos, the watch progress or the playlists change;
  /// listeners read [shelf] again. A broadcast stream that never errors.
  Stream<void> get changes;
}
