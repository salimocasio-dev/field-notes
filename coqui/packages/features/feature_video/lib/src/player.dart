/// The player behind a small interface, so the screen and its tests do not
/// need the real YouTube player.
library;

import 'package:material_ui/material_ui.dart';

/// What the player is doing, as far as Coquí cares.
enum VideoPlayState { waiting, playing, paused, buffering, ended, failed }

/// One moment of the player: state, speed, and what YouTube says about the video.
@immutable
class VideoPlayback {
  const VideoPlayback({
    this.state = VideoPlayState.waiting,
    this.rate = 1,
    this.title = '',
    this.author = '',
    this.duration = Duration.zero,
  });

  final VideoPlayState state;
  final double rate;
  final String title;
  final String author;

  /// Zero until YouTube knows it.
  final Duration duration;
}

/// The commands Coquí's controls give the player, and what it reports back.
abstract interface class VideoPlayerPort {
  /// Every change the player reports.
  Stream<VideoPlayback> get changes;

  /// Where the video is now, in seconds.
  Future<double> currentSeconds();

  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(double seconds);
  Future<void> setRate(double rate);

  /// Cues another video in the same player (playlist next / previous).
  Future<void> loadVideo(String videoId);

  /// The player itself, to put on screen.
  Widget view({required double aspectRatio});

  Future<void> close();
}

/// Makes the player for one video. [captionLanguage] is a preference only:
/// YouTube's own menu still offers every subtitle track the video has.
/// [autoPlay] starts playback immediately (e.g. when advancing in a playlist)
/// instead of only cueing the video.
typedef VideoPlayerFactory = VideoPlayerPort Function(
  String videoId, {
  required String captionLanguage,
  bool autoPlay,
});
