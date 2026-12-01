/// YouTube links: the video id a pasted link names.
library;

final RegExp _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// Whether [id] has the shape of a YouTube video id (11 letters, digits, `-`
/// or `_`).
bool isYouTubeVideoId(String id) => _videoId.hasMatch(id);

final RegExp _playlistId = RegExp(r'^[A-Za-z0-9_-]{13,64}$');

/// Whether [id] has the shape of a YouTube playlist id (13 to 64 letters,
/// digits, `-` or `_`; any prefix: PL, UU, FL, OL, RD...).
bool isYouTubePlaylistId(String id) => _playlistId.hasMatch(id);

/// The video id in a YouTube link, or null when [link] is not a link to one
/// YouTube video.
///
/// Takes `youtube.com/watch?v=<id>`, `youtu.be/<id>`, `youtube.com/shorts/<id>`,
/// `youtube.com/embed/<id>` and `youtube.com/live/<id>`, with or without
/// `https://`, `www.`, `m.` or `music.`, and with other parameters (`&t=30s`,
/// `?si=...`). Never throws: a link it cannot read gives null.
String? youTubeVideoId(String link) {
  var text = link.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  try {
    final uri = Uri.parse(text);
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String? id;
    if (host == 'youtu.be' || host == 'www.youtu.be') {
      if (segments.length == 1) id = segments.single;
    } else if (host == 'youtube.com' ||
        host == 'www.youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'music.youtube.com') {
      if (segments.length == 1 && segments.single == 'watch') {
        id = uri.queryParameters['v'];
      } else if (segments.length == 2 &&
          const {'shorts', 'embed', 'live'}.contains(segments.first)) {
        id = segments.last;
      }
    }
    return id != null && isYouTubeVideoId(id) ? id : null;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// The playlist id (`list=`) in a YouTube link, or null when [link] has none.
///
/// Takes `youtube.com/playlist?list=<id>`, `youtube.com/watch?v=<id>&list=<id>`
/// and `youtu.be/<id>?list=<id>`, with or without `https://`, `www.`, `m.` or
/// `music.`. Never throws: a link it cannot read gives null.
String? youTubePlaylistId(String link) {
  var text = link.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  try {
    final uri = Uri.parse(text);
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    var ok = false;
    if (host == 'youtu.be' || host == 'www.youtu.be') {
      ok = segments.length == 1;
    } else if (host == 'youtube.com' ||
        host == 'www.youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'music.youtube.com') {
      ok =
          segments.length == 1 &&
          (segments.single == 'watch' || segments.single == 'playlist');
    }
    if (!ok) return null;
    final id = uri.queryParameters['list'];
    return id != null && isYouTubePlaylistId(id) ? id : null;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}
