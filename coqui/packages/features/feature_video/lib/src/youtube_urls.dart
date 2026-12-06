/// YouTube URL builders, external link opener, and shared thumbnail widget.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Opens [url] outside Coquí (or copies it to clipboard as fallback); returns
/// whether the action succeeded.
typedef ExternalUrlOpener = Future<bool> Function(Uri url);

/// Standard medium-quality YouTube thumbnail URL for [videoId].
String youTubeThumbnailUrl(String videoId) =>
    'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';

/// Watch URL for [videoId], optionally carrying a valid [playlistId].
Uri youTubeVideoUrl(String videoId, {String? playlistId}) =>
    Uri.https('www.youtube.com', '/watch', <String, String>{
      'v': videoId,
      if (playlistId != null && isYouTubePlaylistId(playlistId))
        'list': playlistId,
    });

/// Playlist URL when [playlistId] is a YouTube `list=` id, else a YouTube
/// search for [title], else YouTube's home page.
Uri youTubePlaylistUrl({String? playlistId, String? title}) {
  if (playlistId != null && isYouTubePlaylistId(playlistId)) {
    return Uri.https('www.youtube.com', '/playlist', <String, String>{
      'list': playlistId,
    });
  }
  final query = title?.trim();
  if (query != null && query.isNotEmpty) {
    return Uri.https('www.youtube.com', '/results', <String, String>{
      'search_query': query,
    });
  }
  return Uri.https('www.youtube.com', '/');
}

/// Default [ExternalUrlOpener] while `coqui_contracts` has no URL-launcher
/// capability: copies [url] to the clipboard so the learner can open it.
Future<bool> defaultOpenExternalUrl(Uri url) async {
  try {
    await Clipboard.setData(ClipboardData(text: url.toString()));
    return true;
  } on Object {
    return false;
  }
}

/// Rounded YouTube thumbnail with a Noche placeholder when offline or empty.
class YouTubeThumbnail extends StatelessWidget {
  const YouTubeThumbnail({
    super.key,
    required this.videoId,
    required this.width,
    required this.height,
    this.borderRadius = 8,
    this.imageKey,
  });

  final String? videoId;
  final double width;
  final double height;
  final double borderRadius;
  final Key? imageKey;

  @override
  Widget build(BuildContext context) {
    final id = videoId;
    final placeholder = Center(
      child: NocheIcon(NocheIcons.video, size: 20, color: NocheColors.label),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: NocheColors.panel,
          border: Border.all(color: NocheColors.line),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: id != null && id.isNotEmpty
            ? Image.network(
                youTubeThumbnailUrl(id),
                key: imageKey,
                width: width,
                height: height,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }
}
