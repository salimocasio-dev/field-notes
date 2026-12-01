/// The playlists Coquí knows, and the one way to read them.
///
/// REMOVING A PLAYLIST (no code change elsewhere):
/// - one playlist: set its `enabled:` line to `false`, or delete its entry.
/// - every playlist still waiting on a creator's permission: set
///   [kEnablePendingPermissionPlaylists] to `false`. CC BY and licensed
///   playlists stay, and so do videos a learner pastes in.
library;

import 'package:material_ui/material_ui.dart';

/// Why Coquí may show a playlist.
enum LicenseStatus {
  /// The creator publishes it under a Creative Commons licence that allows this use.
  ccBy,

  /// Personal-use embedding through YouTube's own player only; written
  /// permission has been asked for and has not arrived yet.
  personalUsePendingPermission,

  /// The creator agreed in writing.
  licensed,
}

/// One video of a [Playlist].
@immutable
class VideoItem {
  const VideoItem({
    required this.videoId,
    required this.title,
    required this.minutes,
    this.transcriptAsset,
    this.cefrLevel,
  });

  final String videoId;
  final String title;
  final int minutes;

  /// Asset path of a transcript Coquí may use; null: none.
  final String? transcriptAsset;

  /// Overrides the playlist's level for this video; null: the playlist's.
  final String? cefrLevel;
}

/// A fixed-order list of videos from one creator.
@immutable
class Playlist {
  const Playlist({
    required this.id,
    required this.title,
    required this.creator,
    required this.language,
    required this.cefrLevel,
    required this.accent,
    required this.licenseStatus,
    required this.creatorContact,
    required this.attribution,
    required this.enabled,
    this.youTubePlaylistId,
    this.items = const [],
  });

  final String id;
  final String title;
  final String creator;

  /// Language code of the speech, e.g. `es`.
  final String language;
  final String cefrLevel;
  final String accent;
  final LicenseStatus licenseStatus;

  /// Where to ask for permission (an email or a contact page).
  final String creatorContact;

  /// The credit line shown with the playlist.
  final String attribution;

  /// One word removes the playlist: `false`.
  final bool enabled;

  /// YouTube's own `list=` id, when one was verified.
  final String? youTubePlaylistId;

  /// Verified videos, in order. Empty: nothing to queue yet.
  final List<VideoItem> items;

  /// Index of [videoId] in [items], or -1.
  int indexOf(String videoId) => items.indexWhere((v) => v.videoId == videoId);
}

/// The master switch. `false` drops every
/// [LicenseStatus.personalUsePendingPermission] playlist at once.
const bool kEnablePendingPermissionPlaylists = true;

/// Every playlist. Each has `enabled:` on its own line.
// Sources: docs/proyecto/29-youtube-playlists-transcripts.md (the ledger) and
// Salim's report "Beginner Spanish Channels for Coquí" (Drive
// 1X9lvVQCVdvKxJrAZ01xYF4KR_9ZGG4HuDexdEn73oJc, read 2026-12-01). The report
// marks most YouTube list= and video ids "Not confirmed", so those stay null
// and `items` stays empty until a verified id is added.
const List<Playlist> kPlaylists = [
  Playlist(
    id: 'videoele-a1',
    title: 'VideoEle A1',
    creator: 'VideoEle (Agustín Iruela)',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    // Report: web form only, email not published. Licence CC BY-NC-ND 4.0.
    creatorContact: 'https://videoele.com/Contacto.html',
    attribution: 'VideoEle, videoele.com (CC BY-NC-ND 4.0)',
    enabled: true,
    // Report: exact YouTube list= URLs "Not confirmed".
  ),
  Playlist(
    id: 'spanish-playground-buena-gente',
    title: 'Buena Gente, season 1',
    creator: 'Spanish Playground',
    language: 'es',
    // Doc: beginner, no CEFR label.
    cefrLevel: 'A1',
    accent: 'Mexico (Guanajuato)',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'https://spanishplayground.net/contact',
    attribution: 'Spanish Playground, spanishplayground.net',
    enabled: true,
    // Report: season 1 playlist link (list= id as printed in the report).
    youTubePlaylistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    // Report names no verified per-video titles or lengths for the queue.
  ),
  Playlist(
    id: 'fabulaudit-spanish-course',
    title: 'Spanish from nothing',
    creator: 'Fabulaudit',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Argentina',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    // Doc: the contact address is in the video descriptions.
    creatorContact: 'https://www.youtube.com/@Fabulaudit',
    attribution: 'Fabulaudit on YouTube',
    enabled: true,
    // Report: exact list= URL "Not confirmed".
  ),
  Playlist(
    id: 'easy-spanish-a1',
    title: 'Spanish A1 for absolute beginners',
    creator: 'Easy Spanish',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain, Mexico, Colombia',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'info@easy-spanish.org',
    attribution: 'Easy Spanish on YouTube',
    enabled: true,
    // Report: this list= URL "Not confirmed".
  ),
  Playlist(
    id: 'easy-spanish-a2',
    title: 'Spanish A2 for beginners',
    creator: 'Easy Spanish',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Spain, Mexico, Colombia',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'info@easy-spanish.org',
    attribution: 'Easy Spanish on YouTube',
    enabled: true,
    // Report: this list= URL "Not confirmed".
  ),
  Playlist(
    id: 'spanish-with-kerry-boricua',
    title: 'Learn Spanish a lo Boricua',
    creator: 'Spanish with Kerry',
    language: 'es',
    // Doc: mixed-level podcast, no CEFR label.
    cefrLevel: 'A2',
    accent: 'Puerto Rico',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'https://courses.spanishwithkerry.com/contact',
    attribution: 'Spanish with Kerry on YouTube',
    enabled: true,
    youTubePlaylistId: 'PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO',
  ),
  Playlist(
    id: 'slow-dominican-spanish',
    title: 'Slow Dominican Spanish',
    creator: 'Slow Dominican Spanish',
    language: 'es',
    // Doc: slow learner Spanish, no CEFR label.
    cefrLevel: 'A2',
    accent: 'Dominican Republic',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'https://www.patreon.com/cw/SlowDominicanSpanish',
    attribution: 'Slow Dominican Spanish on YouTube',
    enabled: true,
    // Doc: exact list= URL "Not confirmed".
  ),
];

/// The playlists to show. The only way anything reads [kPlaylists].
List<Playlist> enabledPlaylists({
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) => [
  for (final p in all)
    if (p.enabled &&
        (enablePending ||
            p.licenseStatus != LicenseStatus.personalUsePendingPermission))
      p,
];

/// The playlist [id] when it is enabled; null when missing or removed.
Playlist? playlistById(
  String id, {
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) {
  for (final p in enabledPlaylists(all: all, enablePending: enablePending)) {
    if (p.id == id) return p;
  }
  return null;
}

/// The enabled playlist whose registry id or YouTube `list=` id is
/// [idOrListId]; null when missing or removed.
Playlist? playlistFor(
  String idOrListId, {
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) {
  for (final p in enabledPlaylists(all: all, enablePending: enablePending)) {
    if (p.id == idOrListId || p.youTubePlaylistId == idOrListId) return p;
  }
  return null;
}
