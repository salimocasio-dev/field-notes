/// The only file that knows the YouTube player package.
library;

import 'dart:async';
import 'dart:convert';

import 'package:feature_video/src/player.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

const youtubeNoCookieHost = 'https://www.youtube-nocookie.com';
const youtubeStandardHost = 'https://www.youtube.com';
const webPlayerHostAssetPath =
    'assets/packages/feature_video/assets/youtube_player.html';

final _validPlayerId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
const _allowedYoutubeHosts = {youtubeNoCookieHost, youtubeStandardHost};

/// Builds player params with an explicit mobile embed origin matching [host].
YoutubePlayerParams buildYoutubePlayerParams({
  required String captionLanguage,
  bool privacyEnhancedMode = true,
}) {
  final host = privacyEnhancedMode ? youtubeNoCookieHost : youtubeStandardHost;
  return YoutubePlayerParams(
    // YouTube's own controls, subtitles and logo stay as YouTube shows them.
    showControls: true,
    enableCaption: true,
    captionLanguage: captionLanguage,
    privacyEnhancedMode: privacyEnhancedMode,
    origin: host,
  );
}

/// Builds the same-origin static asset URI that hosts the YouTube player on web.
Uri buildWebPlayerHostUri({
  required YoutubePlayerParams params,
  required String playerId,
  Uri? baseUri,
}) {
  if (!_validPlayerId.hasMatch(playerId)) {
    throw ArgumentError.value(
      playerId,
      'playerId',
      'Must match ${_validPlayerId.pattern}.',
    );
  }
  if (!_allowedYoutubeHosts.contains(params.host)) {
    throw ArgumentError.value(
      params.host,
      'params.host',
      'Must be one of ${_allowedYoutubeHosts.join(', ')}.',
    );
  }

  final resolved = (baseUri ?? Uri.base).resolve(webPlayerHostAssetPath);
  if (!resolved.hasScheme ||
      (resolved.scheme != 'http' && resolved.scheme != 'https')) {
    throw ArgumentError.value(
      resolved.toString(),
      'baseUri',
      'Resolved web player host URI must use http or https.',
    );
  }

  final playerVars = Map<String, dynamic>.from(params.toMap())
    ..['origin'] = resolved.origin
    ..['widget_referrer'] = resolved.origin;

  return resolved.replace(
    queryParameters: <String, String>{
      'playerId': playerId,
      'host': params.host,
      'pointerEvents': params.pointerEvents.name,
      'playerVars': jsonEncode(playerVars),
      'videoStateUpdateInterval': params.videoStateUpdateInterval.toString(),
    },
  );
}

/// Loads the player via the same-origin host page on web or HTML fallback on mobile.
Future<void> loadYoutubePlayer({
  required YoutubePlayerParams params,
  required String id,
  String? baseUrl,
  required bool isWeb,
  Uri? baseUri,
  required Future<void> Function(Uri uri) loadRequest,
  required Future<void> Function(
    YoutubePlayerParams params, {
    String? baseUrl,
    required String id,
  })
  loadHtmlFallback,
}) async {
  if (isWeb) {
    await loadRequest(
      buildWebPlayerHostUri(params: params, playerId: id, baseUri: baseUri),
    );
    return;
  }
  await loadHtmlFallback(params, baseUrl: baseUrl, id: id);
}

/// [YoutubePlayerController] that loads a same-origin static host page on web
/// to comply with strict CSP while preserving the mobile WebView behavior.
class CoquiYoutubePlayerController extends YoutubePlayerController {
  CoquiYoutubePlayerController({
    super.params,
    super.onWebResourceError,
    super.key,
    super.credentialless,
    this.isWeb = kIsWeb,
    this.baseUri,
  });

  factory CoquiYoutubePlayerController.fromVideoId({
    required String videoId,
    YoutubePlayerParams params = const YoutubePlayerParams(),
    ValueChanged<YoutubeWebResourceError>? onWebResourceError,
    bool autoPlay = false,
    double? startSeconds,
    double? endSeconds,
    bool credentialless = false,
    bool isWeb = kIsWeb,
    Uri? baseUri,
  }) {
    final controller = CoquiYoutubePlayerController(
      params: params,
      onWebResourceError: onWebResourceError,
      key: videoId,
      credentialless: credentialless,
      isWeb: isWeb,
      baseUri: baseUri,
    );

    if (autoPlay) {
      unawaited(
        controller.loadVideoById(
          videoId: videoId,
          startSeconds: startSeconds,
          endSeconds: endSeconds,
        ),
      );
    } else {
      unawaited(
        controller.cueVideoById(
          videoId: videoId,
          startSeconds: startSeconds,
          endSeconds: endSeconds,
        ),
      );
    }

    return controller;
  }

  final bool isWeb;
  final Uri? baseUri;

  @override
  Future<void> load({
    required YoutubePlayerParams params,
    String? baseUrl,
    String id = 'player',
  }) {
    return loadYoutubePlayer(
      params: params,
      id: id,
      baseUrl: baseUrl,
      isWeb: isWeb,
      baseUri: baseUri,
      loadRequest: webViewController.loadRequest,
      loadHtmlFallback: (p, {baseUrl, required id}) =>
          super.load(params: p, baseUrl: baseUrl, id: id),
    );
  }
}

/// Maps a [YoutubePlayerValue] to Coquí's [VideoPlayback].
@visibleForTesting
VideoPlayback mapYoutubePlayerValue(YoutubePlayerValue v) => VideoPlayback(
  state: v.hasError
      ? VideoPlayState.failed
      : switch (v.playerState) {
          PlayerState.playing => VideoPlayState.playing,
          PlayerState.paused => VideoPlayState.paused,
          PlayerState.buffering => VideoPlayState.buffering,
          PlayerState.ended => VideoPlayState.ended,
          _ => VideoPlayState.waiting,
        },
  rate: v.playbackRate,
  title: v.metaData.title,
  author: v.metaData.author,
  duration: v.metaData.duration,
);

/// Whether a WebView resource error prevented the player frame itself from loading.
/// Subresource errors (ads, analytics, blocked trackers) have `isForMainFrame == false`
/// and must not show the "didn't load" recovery banner while playback works.
@visibleForTesting
bool isFatalWebResourceError(YoutubeWebResourceError error) =>
    error.isForMainFrame ?? true;

// The IFrame API can accept commands before the initial video is cued.
// Sending playVideo in that gap can fail with player error 2.
enum _InitialCue { waiting, playRequested, complete }

/// [VideoPlayerPort] on YouTube's own embedded player (IFrame API).
class YouTubePort implements VideoPlayerPort {
  YouTubePort(
    String videoId, {
    required String captionLanguage,
    bool autoPlay = false,
  }) {
    _controller = CoquiYoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: autoPlay,
      params: buildYoutubePlayerParams(captionLanguage: captionLanguage),
      onWebResourceError: (error) {
        if (!isFatalWebResourceError(error)) return;
        _cue = _InitialCue.complete;
        if (!_changes.isClosed) {
          _changes.add(const VideoPlayback(state: VideoPlayState.failed));
        }
      },
    );
    _listen(autoPlay);
  }

  @visibleForTesting
  YouTubePort.withController(this._controller, {bool autoPlay = false}) {
    _listen(autoPlay);
  }

  late _InitialCue _cue;

  void _listen(bool autoPlay) {
    _cue = autoPlay ? _InitialCue.complete : _InitialCue.waiting;
    _sub = _controller.stream.listen((v) {
      if (_changes.isClosed) return;
      final playback = mapYoutubePlayerValue(v);
      if (playback.state != VideoPlayState.waiting) {
        // Playback in the embed or an error supersedes a queued tap.
        _cue = _InitialCue.complete;
      } else if (v.playerState == PlayerState.cued) {
        final start = _cue == _InitialCue.playRequested;
        _cue = _InitialCue.complete;
        if (start) unawaited(_controller.playVideo());
      }
      _changes.add(playback);
    });
  }

  late final YoutubePlayerController _controller;
  final StreamController<VideoPlayback> _changes =
      StreamController<VideoPlayback>.broadcast();
  StreamSubscription<YoutubePlayerValue>? _sub;

  @override
  Stream<VideoPlayback> get changes => _changes.stream;

  @override
  Future<double> currentSeconds() => _controller.currentTime;

  @override
  Future<void> play() async {
    if (_cue != _InitialCue.complete) {
      _cue = _InitialCue.playRequested;
      return;
    }
    await _controller.playVideo();
  }

  @override
  Future<void> pause() async {
    if (_cue != _InitialCue.complete) {
      _cue = _InitialCue.waiting;
      return;
    }
    await _controller.pauseVideo();
  }

  @override
  Future<void> seekTo(double seconds) =>
      _controller.seekTo(seconds: seconds, allowSeekAhead: true);

  @override
  Future<void> setRate(double rate) => _controller.setPlaybackRate(rate);

  @override
  Future<void> loadVideo(String videoId) {
    _cue = _InitialCue.complete;
    return _controller.loadVideoById(videoId: videoId);
  }

  @override
  Widget view({required double aspectRatio}) =>
      YoutubePlayer(controller: _controller, aspectRatio: aspectRatio);

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await _changes.close();
    await _controller.close();
  }
}
