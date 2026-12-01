/// The only file that knows the YouTube player package.
library;

import 'dart:async';

import 'package:feature_video/src/player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

/// [VideoPlayerPort] on YouTube's own embedded player (IFrame API).
class YouTubePort implements VideoPlayerPort {
  YouTubePort(String videoId, {required String captionLanguage})
    : _controller = YoutubePlayerController.fromVideoId(
        videoId: videoId,
        params: YoutubePlayerParams(
          // YouTube's own controls, subtitles and logo stay as YouTube shows them.
          showControls: true,
          enableCaption: true,
          captionLanguage: captionLanguage,
        ),
      );

  final YoutubePlayerController _controller;

  @override
  Stream<VideoPlayback> get changes => _controller.stream.map(
    (v) => VideoPlayback(
      state: switch (v.playerState) {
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
    ),
  );

  @override
  Future<double> currentSeconds() => _controller.currentTime;

  @override
  Future<void> play() => _controller.playVideo();

  @override
  Future<void> pause() => _controller.pauseVideo();

  @override
  Future<void> seekTo(double seconds) =>
      _controller.seekTo(seconds: seconds, allowSeekAhead: true);

  @override
  Future<void> setRate(double rate) => _controller.setPlaybackRate(rate);

  @override
  Future<void> loadVideo(String videoId) =>
      _controller.loadVideoById(videoId: videoId);

  @override
  Widget view({required double aspectRatio}) =>
      YoutubePlayer(controller: _controller, aspectRatio: aspectRatio);

  @override
  Future<void> close() => _controller.close();
}
