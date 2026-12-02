import 'dart:async';

import 'package:feature_video/src/player.dart';
import 'package:material_ui/material_ui.dart';

/// A player that records every command and reports what the test tells it to.
class FakePlayer implements VideoPlayerPort {
  FakePlayer(
    this.videoId, {
    required this.captionLanguage,
    this.autoPlay = false,
  });

  final String videoId;
  final String captionLanguage;
  final bool autoPlay;
  final commands = <String>[];
  double at = 0;
  bool closed = false;
  double? lastAspectRatio;

  final _changes = StreamController<VideoPlayback>.broadcast(sync: true);

  /// Reports [p] as YouTube would.
  void report(VideoPlayback p) => _changes.add(p);

  @override
  Stream<VideoPlayback> get changes => _changes.stream;

  @override
  Future<double> currentSeconds() async {
    final e = positionError;
    if (e != null) throw e;
    return at;
  }

  /// When set, [currentSeconds] throws it, as a broken player might.
  Object? positionError;

  @override
  Future<void> play() async => commands.add('play');

  @override
  Future<void> pause() async => commands.add('pause');

  @override
  Future<void> seekTo(double seconds) async => commands.add('seek $seconds');

  @override
  Future<void> setRate(double rate) async => commands.add('rate $rate');

  @override
  Future<void> loadVideo(String videoId) async => commands.add('load $videoId');

  @override
  Widget view({required double aspectRatio}) {
    lastAspectRatio = aspectRatio;
    return const SizedBox.expand(key: Key('fake-player'));
  }

  @override
  Future<void> close() async {
    closed = true;
    await _changes.close();
  }
}
