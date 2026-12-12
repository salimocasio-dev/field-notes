/// The "Suggested for your level" ranking. Pure Dart: no Flutter.
library;

import 'package:feature_video/src/learner.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';

/// One playlist card of the feed.
class FeedEntry {
  const FeedEntry({required this.playlist, this.knownPercent});

  final Playlist playlist;

  /// Best score among the playlist's transcribed videos; null: none scored.
  final double? knownPercent;
}

/// Distance of [percent] from the 95 to 98 band; 0 inside it.
double _sweetDistance(double percent) {
  if (percent < 95) return 95 - percent;
  if (percent > 98) return percent - 98;
  return 0;
}

/// Suggest only playlists with videos. Rank by distance from the sweet spot,
/// then unscored playlists by CEFR distance when [learnerLevel] is known.
/// Ties keep registry order.
List<FeedEntry> rankFeed(List<FeedEntry> entries, String? learnerLevel) {
  final indexed = [
    for (final (i, entry) in entries.indexed)
      if (entry.playlist.items.isNotEmpty) (i, entry),
  ];
  int cmp((int, FeedEntry) a, (int, FeedEntry) b) {
    final sa = a.$2.knownPercent;
    final sb = b.$2.knownPercent;
    if (sa != null && sb != null) {
      final c = _sweetDistance(sa).compareTo(_sweetDistance(sb));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    }
    if (sa != null) return -1;
    if (sb != null) return 1;
    if (learnerLevel != null) {
      final la = levelDistance(a.$2.playlist.cefrLevel, learnerLevel);
      final lb = levelDistance(b.$2.playlist.cefrLevel, learnerLevel);
      if (la != lb) return la.compareTo(lb);
    }
    return a.$1.compareTo(b.$1);
  }

  indexed.sort(cmp);
  return [for (final e in indexed) e.$2];
}
