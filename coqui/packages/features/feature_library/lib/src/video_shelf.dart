import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Storage namespace shared read-only with `feature_video`.
const String libraryVideoStorageSpace = 'video';

/// Key under [libraryVideoStorageSpace] holding saved videos and playlists.
const String libraryVideoSavedKey = 'saved';

/// Returns the YouTube `mqdefault.jpg` thumbnail URL for a valid [videoId],
/// or `null` when [videoId] is null or invalid.
String? youTubeThumbnailUrl(String? videoId) =>
    videoId != null && isYouTubeVideoId(videoId)
    ? 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg'
    : null;

/// Kind of item rendered on the Library Videos shelf.
enum LibraryVideoKind { video, playlist }

/// Display model for one card on the Library Videos shelf.
@immutable
class LibraryVideoCard {
  const LibraryVideoCard({
    required this.id,
    required this.kind,
    required this.title,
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

  final List<LibraryVideoCard> cards;
  final bool hasSaved;
}

class _FallbackVideo {
  const _FallbackVideo({required this.title, required this.minutes});

  final String title;
  final int minutes;
}

class _FallbackPlaylist {
  const _FallbackPlaylist({
    required this.id,
    required this.title,
    required this.language,
    required this.cefrLevel,
    required this.accent,
    this.youTubePlaylistId,
    this.videoCount,
    this.firstVideoId,
    this.videos = const {},
  });

  final String id;
  final String title;
  final String language;
  final String cefrLevel;
  final String accent;
  final String? youTubePlaylistId;
  final int? videoCount;
  final String? firstVideoId;
  final Map<String, _FallbackVideo> videos;
}

const List<_FallbackPlaylist> _fallbackPlaylists = [
  _FallbackPlaylist(
    id: 'spanish-playground-buena-gente',
    title: 'Buena Gente, season 1',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Mexico',
    youTubePlaylistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    videoCount: 9,
    firstVideoId: 'LtCorVH5ukU',
    videos: {
      'LtCorVH5ukU': _FallbackVideo(
        title: 'Learn Spanish Video Series Buena Gente S1 E1',
        minutes: 6,
      ),
      'lTDFYd8OhS8': _FallbackVideo(
        title: 'Learn Spanish Video Series Buena Gente S1 E2',
        minutes: 7,
      ),
      '4UZ0FYAxn0s': _FallbackVideo(
        title: 'Learn Spanish Video Series Buena Gente S1 E3',
        minutes: 4,
      ),
      'Jj0YuP3oxaw': _FallbackVideo(
        title: 'Learn Spanish Video Series Buena Gente S1 E4',
        minutes: 7,
      ),
      'vM-DcZbd2Vc': _FallbackVideo(
        title: 'Learn Spanish Video Series Buena Gente S1 E5',
        minutes: 5,
      ),
      '6tMetbapGPM': _FallbackVideo(
        title: 'Learn Spanish Video Series Buena Gente S1 E6',
        minutes: 10,
      ),
      'FO2VKAnR9yw': _FallbackVideo(
        title: 'Spanish Vocabulary Words | Buena Gente Season 1 | Learn Spanish Video Series',
        minutes: 2,
      ),
      't93pRR2LxM0': _FallbackVideo(
        title: 'Buena Gente Theme Song Lyrics',
        minutes: 2,
      ),
      'DZxWr_rV2Wo': _FallbackVideo(
        title: 'Trailer Buena Gente Season 2',
        minutes: 1,
      ),
    },
  ),
  _FallbackPlaylist(
    id: 'videoele-a1',
    title: 'VideoEle A1',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain',
  ),
  _FallbackPlaylist(
    id: 'fabulaudit-spanish-course',
    title: 'Spanish from nothing',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Argentina',
  ),
  _FallbackPlaylist(
    id: 'easy-spanish-a1',
    title: 'Spanish A1 for absolute beginners',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain, Mexico, Colombia',
  ),
  _FallbackPlaylist(
    id: 'spanish-with-kerry-boricua',
    title: 'Learn Spanish a lo Boricua',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Puerto Rico',
    youTubePlaylistId: 'PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO',
    videoCount: 61,
    firstVideoId: 'vAqMBNWYvW0',
    videos: {
      'vAqMBNWYvW0': _FallbackVideo(
        title: 'Christmas in PUERTO RICO | Ep 1- La Parranda',
        minutes: 19,
      ),
      'Pnj033X6dAA': _FallbackVideo(
        title: 'Have you heard a Puerto Rican “arrastrar la R”?',
        minutes: 1,
      ),
      'LxQYZbPfXyg': _FallbackVideo(
        title: 'Ep 3. Conversación- Los apodos & El Carnaval Ponceño',
        minutes: 23,
      ),
    },
  ),
  _FallbackPlaylist(
    id: 'easy-spanish-a2',
    title: 'Spanish A2 for beginners',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Spain, Mexico, Colombia',
  ),
  _FallbackPlaylist(
    id: 'slow-dominican-spanish',
    title: 'Slow Dominican Spanish',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Dominican Republic',
  ),
];

const List<String> _cefrLevels = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

String? _normalizeCefr(Object? raw) {
  if (raw is! String) return null;
  final upper = raw.trim().toUpperCase();
  return _cefrLevels.contains(upper) ? upper : null;
}

int _cefrRank(String level) {
  final idx = _cefrLevels.indexOf(level);
  return idx >= 0 ? idx : 0;
}

String _resolveLearnerCefr(ProgressStore progress) {
  final result = progress.levelResult;
  final fromMap =
      _normalizeCefr(result?['cefr']) ?? _normalizeCefr(result?['level']);
  if (fromMap != null) return fromMap;
  return _normalizeCefr(progress.cefrLevel) ?? 'A1';
}

String? _nonEmptyString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _intOrNull(Object? value) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.toInt();
  return null;
}

_FallbackVideo? _findFallbackVideo(String videoId) {
  for (final playlist in _fallbackPlaylists) {
    final found = playlist.videos[videoId];
    if (found != null) return found;
  }
  return null;
}

_FallbackPlaylist? _findFallbackPlaylist(String idOrListId) {
  for (final playlist in _fallbackPlaylists) {
    if (playlist.id == idOrListId || playlist.youTubePlaylistId == idOrListId) {
      return playlist;
    }
  }
  return null;
}

/// Reads saved videos/playlists from `storage('video')` or falls back to
/// level-matched suggested playlists for the active course language.
LibraryVideoShelfData loadLibraryVideoShelf(Services services) {
  final savedCards = _loadSavedCards(
    services.storage(libraryVideoStorageSpace).read(libraryVideoSavedKey),
  );
  if (savedCards.isNotEmpty) {
    return LibraryVideoShelfData(cards: savedCards, hasSaved: true);
  }

  final langCode = services.course.language.code;
  final matchingLang = [
    for (final p in _fallbackPlaylists)
      if (p.language == langCode) p,
  ];
  if (matchingLang.isEmpty) {
    return const LibraryVideoShelfData(cards: [], hasSaved: false);
  }

  final learnerCefr = _resolveLearnerCefr(services.progress);
  final learnerRank = _cefrRank(learnerCefr);
  final exact = [
    for (final p in matchingLang)
      if (p.cefrLevel == learnerCefr) p,
  ];
  final indexed = [
    for (var i = 0; i < (exact.isNotEmpty ? exact : matchingLang).length; i++)
      (index: i, playlist: (exact.isNotEmpty ? exact : matchingLang)[i]),
  ];
  indexed.sort((a, b) {
    final distA = (_cefrRank(a.playlist.cefrLevel) - learnerRank).abs();
    final distB = (_cefrRank(b.playlist.cefrLevel) - learnerRank).abs();
    if (distA != distB) return distA.compareTo(distB);
    final hasCountA =
        a.playlist.videoCount != null && a.playlist.videoCount! > 0;
    final hasCountB =
        b.playlist.videoCount != null && b.playlist.videoCount! > 0;
    if (hasCountA != hasCountB) return hasCountA ? -1 : 1;
    return a.index.compareTo(b.index);
  });

  final suggestedCards = [
    for (final entry in indexed)
      LibraryVideoCard(
        id: entry.playlist.id,
        kind: LibraryVideoKind.playlist,
        title: entry.playlist.title,
        thumbnailVideoId: entry.playlist.firstVideoId,
        openVideoId: entry.playlist.firstVideoId,
        playlistId: entry.playlist.youTubePlaylistId,
        videoCount: entry.playlist.videoCount,
        cefrLevel: entry.playlist.cefrLevel,
        accent: entry.playlist.accent,
        suggested: true,
      ),
  ];

  return LibraryVideoShelfData(cards: suggestedCards, hasSaved: false);
}

List<LibraryVideoCard> _loadSavedCards(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const [];
  }
  if (decoded is! List) return const [];

  final parsed = <({int index, int savedAt, LibraryVideoCard card})>[];
  for (var i = 0; i < decoded.length; i++) {
    final item = decoded[i];
    if (item is! Map) continue;
    final id = _nonEmptyString(item['id']);
    if (id == null) continue;

    final kind = item['kind'] == 'playlist'
        ? LibraryVideoKind.playlist
        : LibraryVideoKind.video;
    final savedAt = _intOrNull(item['savedAt']) ?? 0;

    if (kind == LibraryVideoKind.playlist) {
      final catalog = _findFallbackPlaylist(id);
      final openVideoId =
          _nonEmptyString(item['openVideoId']) ?? catalog?.firstVideoId;
      final thumbnailVideoId =
          _nonEmptyString(item['thumbnailVideoId']) ??
          openVideoId ??
          catalog?.firstVideoId;
      final playlistId =
          _nonEmptyString(item['playlistId']) ??
          catalog?.youTubePlaylistId ??
          id;
      final title =
          _nonEmptyString(item['title']) ??
          catalog?.title ??
          LibraryWording.savedPlaylistFallbackTitle;
      parsed.add((
        index: i,
        savedAt: savedAt,
        card: LibraryVideoCard(
          id: id,
          kind: LibraryVideoKind.playlist,
          title: title,
          thumbnailVideoId: thumbnailVideoId,
          openVideoId: openVideoId,
          playlistId: playlistId,
          durationSeconds: _intOrNull(item['durationSeconds']),
          watchedSeconds: _intOrNull(item['watchedSeconds']),
          totalMinutes: _intOrNull(item['totalMinutes']),
          watchedMinutes: _intOrNull(item['watchedMinutes']),
          videoCount: _intOrNull(item['videoCount']) ?? catalog?.videoCount,
          watchedCount: _intOrNull(item['watchedCount']),
          cefrLevel: _nonEmptyString(item['cefrLevel']) ?? catalog?.cefrLevel,
          accent: _nonEmptyString(item['accent']) ?? catalog?.accent,
        ),
      ));
    } else {
      final catalog = _findFallbackVideo(id);
      final durationSeconds = _intOrNull(item['durationSeconds']);
      final totalMinutes =
          _intOrNull(item['totalMinutes']) ??
          (durationSeconds != null && durationSeconds > 0
              ? null
              : catalog?.minutes);
      final openVideoId =
          _nonEmptyString(item['openVideoId']) ??
          (isYouTubeVideoId(id) ? id : null);
      final thumbnailVideoId =
          _nonEmptyString(item['thumbnailVideoId']) ??
          (isYouTubeVideoId(id) ? id : openVideoId);
      final title =
          _nonEmptyString(item['title']) ??
          catalog?.title ??
          LibraryWording.savedVideoFallbackTitle;
      parsed.add((
        index: i,
        savedAt: savedAt,
        card: LibraryVideoCard(
          id: id,
          kind: LibraryVideoKind.video,
          title: title,
          thumbnailVideoId: thumbnailVideoId,
          openVideoId: openVideoId,
          playlistId: _nonEmptyString(item['playlistId']),
          durationSeconds: durationSeconds,
          watchedSeconds: _intOrNull(item['watchedSeconds']),
          totalMinutes: totalMinutes,
          watchedMinutes: _intOrNull(item['watchedMinutes']),
          videoCount: _intOrNull(item['videoCount']),
          watchedCount: _intOrNull(item['watchedCount']),
        ),
      ));
    }
  }

  parsed.sort((a, b) {
    final cmp = b.savedAt.compareTo(a.savedAt);
    return cmp != 0 ? cmp : a.index.compareTo(b.index);
  });

  return [for (final entry in parsed) entry.card];
}
