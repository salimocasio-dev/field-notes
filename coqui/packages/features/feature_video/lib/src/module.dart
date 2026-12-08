import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/playlist_screen.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/bundled_transcripts.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/transcripts/youtube_caption_transcript.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:material_ui/material_ui.dart';

/// feature_video's module: no tab; it answers [VideoRoute] with the video
/// screen, [PlaylistRoute] with the playlist screen (falling back to the
/// Videos hub for unrecognized non-YouTube ids), and [VideosRoute] with the
/// Videos hub.
class VideoModule implements FeatureModule {
  const VideoModule({
    this.captionProxyUrl = kCaptionProxyUrl,
    this.personalUseTranscripts = kPersonalUseTranscripts,
  });

  /// Build-time URL for the live YouTube caption proxy; empty disables live
  /// caption fetching while bundled playlist transcripts and manual subtitle
  /// imports stay active.
  final String captionProxyUrl;

  /// Build-time switch enabling bundled transcripts for
  /// `personalUsePendingPermission` playlists and live YouTube caption fetching
  /// (`--dart-define=COQUI_PERSONAL_TRANSCRIPTS=true`). Off by default for
  /// public builds.
  final bool personalUseTranscripts;

  @override
  String get id => 'video';

  @override
  FeatureTab? tab(Services s) => null;

  AutoTranscriptProvider? _captionProvider(Services s) {
    if (!kEnableAutoTranscripts || !personalUseTranscripts) return null;
    final webPages = s.webPages;
    if (webPages == null) return null;
    final config = CaptionProxyConfig(proxyUrl: captionProxyUrl);
    if (!config.isConfigured) return null;
    return YouTubeCaptionTranscriptProvider(
      fetcher: webPages,
      store: TranscriptStore(s.storage(videoStorageSpace)),
      config: config,
      personalUseTranscripts: personalUseTranscripts,
    );
  }

  VideosScreen _videosScreen(Services s) => VideosScreen(
    key: const ValueKey('videos'),
    services: s,
    loadTranscript: loadBundledTranscript,
    personalUseTranscripts: personalUseTranscripts,
    openExternalUrl: s.openExternalUrl,
  );

  @override
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    VideosRoute() => _videosScreen(s),
    PlaylistRoute(:final playlistId) =>
      playlistFor(playlistId) != null || isYouTubePlaylistId(playlistId)
          ? PlaylistScreen(
              key: ValueKey('playlist:$playlistId'),
              services: s,
              playlistId: playlistId,
              personalUseTranscripts: personalUseTranscripts,
              openExternalUrl: s.openExternalUrl,
            )
          : _videosScreen(s),
    VideoRoute(:final videoId, :final playlistId) => () {
      final provider = _captionProvider(s);
      return VideoScreen(
        key: ValueKey('video:$videoId'),
        services: s,
        videoId: videoId,
        playlistId: playlistId,
        personalUseTranscripts: personalUseTranscripts,
        autoTranscriptProvider: provider,
        openExternalUrl: s.openExternalUrl,
      );
    }(),
    _ => null,
  };
}
