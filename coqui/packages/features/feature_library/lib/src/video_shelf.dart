import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// Returns the YouTube `mqdefault.jpg` thumbnail URL for a valid [videoId],
/// or `null` when [videoId] is null or invalid.
String? youTubeThumbnailUrl(String? videoId) =>
    videoId != null && isYouTubeVideoId(videoId)
    ? 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg'
    : null;

/// Kind of item rendered on the Library Videos shelf.
enum LibraryVideoKind {
  video,
  playlist;

  static LibraryVideoKind fromContract(VideoShelfKind kind) => switch (kind) {
    VideoShelfKind.video => LibraryVideoKind.video,
    VideoShelfKind.playlist => LibraryVideoKind.playlist,
  };
}

/// Display model for one card on the Library Videos shelf.
@immutable
class LibraryVideoCard {
  const LibraryVideoCard({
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

  factory LibraryVideoCard.fromContract(VideoShelfCard card) =>
      LibraryVideoCard(
        id: card.id,
        kind: LibraryVideoKind.fromContract(card.kind),
        title: card.title,
        thumbnailVideoId: card.thumbnailVideoId,
        openVideoId: card.openVideoId,
        playlistId: card.playlistId,
        durationSeconds: card.durationSeconds,
        watchedSeconds: card.watchedSeconds,
        totalMinutes: card.totalMinutes,
        watchedMinutes: card.watchedMinutes,
        videoCount: card.videoCount,
        watchedCount: card.watchedCount,
        cefrLevel: card.cefrLevel,
        accent: card.accent,
        suggested: card.suggested,
      );

  final String id;
  final LibraryVideoKind kind;
  final String title;
  final String? thumbnailVideoId;
  final String? openVideoId;
  final String? playlistId;
  final int? durationSeconds;
  final int? watchedSeconds;
  final int? totalMinutes;
  final int? watchedMinutes;
  final int? videoCount;
  final int? watchedCount;
  final String? cefrLevel;
  final String? accent;
  final bool suggested;

  /// Whether this card carries a non-empty title rather than needing an English fallback.
  bool get hasTitle => title.trim().isNotEmpty;

  /// Whether this card is an unpopulated (0-video) playlist that should be
  /// hidden from the Biblioteca home Videos shelf.
  bool get isEmptyPlaylist {
    if (kind != LibraryVideoKind.playlist) return false;
    if (videoCount != null) return videoCount! <= 0;
    return openVideoId == null || !isYouTubeVideoId(openVideoId!);
  }

  String? get thumbnailUrl => youTubeThumbnailUrl(thumbnailVideoId);

  int? get effectiveTotalMinutes {
    if (totalMinutes != null && totalMinutes! > 0) return totalMinutes;
    if (durationSeconds != null && durationSeconds! > 0) {
      return (durationSeconds! / 60).round().clamp(1, 1000000);
    }
    return null;
  }

  int? get effectiveWatchedMinutes {
    if (watchedMinutes != null && watchedMinutes! > 0) return watchedMinutes;
    if (watchedSeconds != null && watchedSeconds! > 0) {
      return (watchedSeconds! / 60).round().clamp(
        1,
        effectiveTotalMinutes ?? 1000000,
      );
    }
    return null;
  }

  double? get progressFraction {
    if (kind != LibraryVideoKind.video) return null;
    if (durationSeconds != null &&
        durationSeconds! > 0 &&
        watchedSeconds != null &&
        watchedSeconds! > 0) {
      return (watchedSeconds! / durationSeconds!).clamp(0.0, 1.0);
    }
    final total = effectiveTotalMinutes;
    final watched = effectiveWatchedMinutes;
    if (total != null && total > 0 && watched != null && watched > 0) {
      return (watched / total).clamp(0.0, 1.0);
    }
    return null;
  }

  AppRoute get route {
    if (openVideoId != null && isYouTubeVideoId(openVideoId!)) {
      return VideoRoute(
        openVideoId!,
        playlistId: kind == LibraryVideoKind.playlist
            ? (playlistId ?? id)
            : playlistId,
      );
    }
    return const VideosRoute();
  }
}

/// Snapshot of cards to show on the Library Videos shelf.
@immutable
class LibraryVideoShelfData {
  const LibraryVideoShelfData({required this.cards, required this.hasSaved});

  factory LibraryVideoShelfData.fromContract(VideoShelfData data) {
    final filtered = <LibraryVideoCard>[];
    for (final raw in data.cards) {
      final card = LibraryVideoCard.fromContract(raw);
      if (!card.isEmptyPlaylist) filtered.add(card);
    }
    if (filtered.isEmpty && !data.hasSaved) {
      return LibraryVideoShelfData.empty;
    }
    return LibraryVideoShelfData(
      cards: List<LibraryVideoCard>.unmodifiable(filtered),
      hasSaved: data.hasSaved,
    );
  }

  /// Empty Videos shelf shown when no saved videos or suggested playlists exist.
  static const LibraryVideoShelfData empty = LibraryVideoShelfData(
    cards: [],
    hasSaved: false,
  );

  final List<LibraryVideoCard> cards;
  final bool hasSaved;

  /// Cards eligible to render on the Biblioteca home Videos shelf (excludes
  /// unpopulated 0-video playlists).
  List<LibraryVideoCard> get visibleCards => [
    for (final card in cards)
      if (!card.isEmptyPlaylist) card,
  ];
}

/// Contract/adapter callback supplying Videos shelf data for [services].
typedef LibraryVideoShelfSource = LibraryVideoShelfData Function(
  Services services,
);
