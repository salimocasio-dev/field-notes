/// One YouTube video: YouTube's own player, and Coquí's controls under it
/// (`docs/proyecto/noche/Noche-Video-Ver.dc.html`, without saving, search,
/// transcript or the subtitle switch).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/play_time.dart';
import 'package:feature_video/src/playlist_place.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/bundled_transcripts.dart';
import 'package:feature_video/src/transcripts/heard_words.dart';
import 'package:feature_video/src/transcripts/transcript_panel.dart';
import 'package:feature_video/src/transcripts/transcript_word_card.dart';
import 'package:feature_video/src/video_landscape_layout.dart';
import 'package:feature_video/src/video_playback_controls.dart';
import 'package:feature_video/src/video_queue_section.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/video_watch_progress.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_port.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_video/src/video_landscape_layout.dart'
    show minPlayerSide;

/// The speeds the Speed button steps through, in order.
const videoSpeeds = <double>[0.75, 1, 1.25];

class _PlaylistHandoff {
  const _PlaylistHandoff({
    required this.videoId,
    required this.playlistId,
    required this.rate,
    required this.autoPlay,
    required this.loop,
    required this.queueOpen,
    required this.openedFromHub,
  });

  final String videoId;
  final String? playlistId;
  final double rate;
  final bool autoPlay;
  final bool loop;
  final bool queueOpen;
  final bool openedFromHub;
}

final Expando<_PlaylistHandoff> _playlistHandoffs = Expando<_PlaylistHandoff>(
  'videoPlaylistHandoff',
);

class VideoScreen extends StatefulWidget {
  const VideoScreen({
    super.key,
    required this.services,
    required this.videoId,
    this.player,
    this.playlistId,
    this.playlists,
    this.enablePending = kEnablePendingPermissionPlaylists,
    this.personalUseTranscripts = kPersonalUseTranscripts,
    this.autoTranscriptProvider,
    this.enableAutoTranscripts = kEnableAutoTranscripts,
    this.autoFetchTranscript = false,
    this.loadAsset,
    this.openExternalUrl,
  });

  final Services services;
  final String videoId;

  /// Makes the player; null: YouTube's own. Tests give a fake.
  final VideoPlayerFactory? player;

  /// The playlist this video was opened from; null, or one that is removed
  /// or does not hold [videoId]: the plain single-video screen.
  final String? playlistId;

  /// Where playlists are read from; null: [kPlaylists]. Tests give their own.
  final List<Playlist>? playlists;

  /// Tests flip the master switch here; the app uses the constant.
  final bool enablePending;

  /// Build-time switch gating bundled transcripts for
  /// `personalUsePendingPermission` playlists; tests override here.
  final bool personalUseTranscripts;

  /// Makes subtitles on request (e.g. YouTube caption proxy or Scribe).
  final AutoTranscriptProvider? autoTranscriptProvider;

  /// Tests flip the auto-subtitles switch here; the app uses the constant.
  final bool enableAutoTranscripts;

  /// Automatically triggers [autoTranscriptProvider] once on load when neither
  /// a saved nor a bundled transcript is available.
  final bool autoFetchTranscript;

  /// Reads a bundled transcript asset; null: [loadBundledTranscript].
  final TranscriptAssetLoader? loadAsset;

  /// Opens external YouTube links; null: copies URL to clipboard.
  final ExternalUrlOpener? openExternalUrl;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late VideoPlayerPort _player;
  late final VideoShelf _shelf;
  late final PlaylistPlaceStore _places;
  late final VideoWatchProgressStore _watchProgress;
  late PlayTimeCounter _played;
  late String _videoId;
  Playlist? _playlist;
  bool _queueOpen = false;
  bool _openedFromHub = false;
  int _playerAttempt = 0;
  final GlobalKey _playerKey = GlobalKey();
  final GlobalKey _transcriptKey = GlobalKey();
  bool _videoSaved = false;
  bool _playlistSaved = false;
  bool _savingVideo = false;
  bool _savingPlaylist = false;
  String? _saveFeedback;
  Completer<bool>? _removeCompleter;
  StreamSubscription<VideoPlayback>? _sub;
  Timer? _tick;
  late final TranscriptController _transcript;
  bool _wasPlayingBeforeWord = false;
  bool _pendingWordPause = false;

  VideoPlayback _now = const VideoPlayback();
  final _position = ValueNotifier<double>(0);
  final _playbackSample = ValueNotifier<PlaybackSample?>(null);
  int _sampleSeq = 0;
  Timer? _poll;
  bool _loop = false;

  void _emitPlaybackSample({
    required double seconds,
    required bool playing,
    required double rate,
    bool seek = false,
    bool closing = false,
  }) {
    _playbackSample.value = PlaybackSample(
      seq: ++_sampleSeq,
      seconds: seconds,
      playing: playing,
      rate: rate,
      nowMs: _s.clock.nowMs(),
      seek: seek,
      closing: closing,
    );
  }

  Services get _s => widget.services;
  String? get _playlistSaveId => _playlist?.youTubePlaylistId ?? _playlist?.id;

  @override
  void initState() {
    super.initState();
    final store = _s.storage(videoStorageSpace);
    _shelf = VideoShelf(store);
    _places = PlaylistPlaceStore(store);
    _watchProgress = VideoWatchProgressStore(store);
    _played = PlayTimeCounter(_s.clock.nowMs);
    _videoId = widget.videoId;
    _playlist = _resolvePlaylist();
    if (_playlist != null) {
      unawaited(
        _places.save(_playlistSaveId!, _videoId, alternateId: _playlist!.id),
      );
    }
    _syncSaved();
    final handoff = _takeHandoff();
    final navReturn = peekPlaylistNavReturn(_s.nav);
    if (handoff != null) {
      _loop = handoff.loop;
      _queueOpen = handoff.queueOpen;
      _openedFromHub = handoff.openedFromHub;
    } else {
      _openedFromHub =
          navReturn != null &&
          navReturn.openedFromHub &&
          _playlist != null &&
          (navReturn.playlistId == _playlistSaveId ||
              navReturn.playlistId == _playlist!.id ||
              navReturn.playlistId == widget.playlistId);
    }
    final initialRate = handoff?.rate ?? 1;
    final autoPlay = handoff?.autoPlay ?? false;
    _now = VideoPlayback(rate: initialRate);
    final make = widget.player ?? YouTubePort.new;
    _player = make(
      _videoId,
      captionLanguage: _s.course.language.code,
      autoPlay: autoPlay,
    );
    if (initialRate != 1) {
      unawaited(_player.setRate(initialRate));
    }
    _sub = _player.changes.listen(_onChange);
    _transcript = TranscriptController(
      services: _s,
      videoId: _videoId,
      position: _position,
      playback: _playbackSample,
      bundledAsset: _bundledTranscript,
      loadAsset: widget.loadAsset ?? loadBundledTranscript,
      provider: widget.autoTranscriptProvider,
      autoEnabled: widget.enableAutoTranscripts,
      autoFetch: widget.autoFetchTranscript,
    );
  }

  _PlaylistHandoff? _takeHandoff() {
    final h = _playlistHandoffs[_s.nav];
    _playlistHandoffs[_s.nav] = null;
    if (h == null || h.videoId != _videoId) return null;
    final canonicalListId = _playlist?.youTubePlaylistId ?? widget.playlistId;
    if (h.playlistId != canonicalListId && h.playlistId != widget.playlistId) {
      return null;
    }
    return h;
  }

  @override
  void didUpdateWidget(VideoScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final videoChanged = oldWidget.videoId != widget.videoId;
    final playlistChanged =
        oldWidget.playlistId != widget.playlistId ||
        oldWidget.playlists != widget.playlists ||
        oldWidget.enablePending != widget.enablePending;
    if (videoChanged) {
      _wasPlayingBeforeWord = false;
      _pendingWordPause = false;
      _cancelPendingRemove();
      _playlistHandoffs[_s.nav] = null;
      final rate = _now.rate;
      _flush();
      _played.setPlaying(false);
      _played = PlayTimeCounter(_s.clock.nowMs);
      _tick?.cancel();
      _tick = null;
      _poll?.cancel();
      _poll = null;
      _seekCount++;
      _position.value = 0;
      _emitPlaybackSample(seconds: 0, playing: false, rate: rate, seek: true);
      _videoId = widget.videoId;
      _now = VideoPlayback(rate: rate);
      unawaited(_player.loadVideo(_videoId));
      if (rate != 1) {
        unawaited(_player.setRate(rate));
      }
    }
    if (videoChanged || playlistChanged) {
      _playlist = _resolvePlaylist();
      _saveFeedback = null;
      _syncSaved();
      if (_playlist != null) {
        unawaited(
          _places.save(_playlistSaveId!, _videoId, alternateId: _playlist!.id),
        );
      }
    }
    _transcript.configure(
      services: _s,
      videoId: _videoId,
      position: _position,
      playback: _playbackSample,
      bundledAsset: _bundledTranscript,
      loadAsset: widget.loadAsset ?? loadBundledTranscript,
      provider: widget.autoTranscriptProvider,
      autoEnabled: widget.enableAutoTranscripts,
      autoFetch: widget.autoFetchTranscript,
    );
  }

  void _syncSaved() {
    final items = _shelf.read();
    _videoSaved = items.any(
      (i) => i.kind == SavedKind.video && i.id == _videoId,
    );
    final p = _playlist;
    final canonicalId = _playlistSaveId;
    _playlistSaved =
        p != null &&
        items.any(
          (i) =>
              i.kind == SavedKind.playlist &&
              (i.id == canonicalId || i.id == p.id),
        );
  }

  Future<void> _toggleSaveVideo() async {
    if (_savingVideo) return;
    _savingVideo = true;
    final targetId = _videoId;
    try {
      final already = _shelf.read().any(
        (i) => i.kind == SavedKind.video && i.id == targetId,
      );
      final bool saved;
      final String feedback;
      if (already) {
        await _shelf.remove(SavedKind.video, targetId);
        saved = false;
        feedback = VideoWording.removed;
      } else {
        await _shelf.save(SavedKind.video, targetId, _s.clock.nowMs());
        saved = true;
        feedback = VideoWording.saved;
      }
      if (mounted && _videoId == targetId) {
        if (saved) {
          _recordWatchProgress();
        }
        setState(() {
          _syncSaved();
          _saveFeedback = feedback;
        });
      }
    } finally {
      _savingVideo = false;
    }
  }

  Future<void> _toggleSavePlaylist() async {
    final p = _playlist;
    if (_savingPlaylist || p == null) return;
    _savingPlaylist = true;
    final canonicalId = p.youTubePlaylistId ?? p.id;
    try {
      final already = _shelf.read().any(
        (i) =>
            i.kind == SavedKind.playlist &&
            (i.id == canonicalId || i.id == p.id),
      );
      final String feedback;
      if (already) {
        await _shelf.remove(SavedKind.playlist, canonicalId);
        if (p.id != canonicalId) {
          await _shelf.remove(SavedKind.playlist, p.id);
        }
        feedback = VideoWording.removed;
      } else {
        await _shelf.save(SavedKind.playlist, canonicalId, _s.clock.nowMs());
        feedback = VideoWording.saved;
      }
      if (mounted && _playlist?.id == p.id) {
        setState(() {
          _syncSaved();
          _saveFeedback = feedback;
        });
      }
    } finally {
      _savingPlaylist = false;
    }
  }

  /// The enabled playlist that holds this video and has a queue; else null.
  Playlist? _resolvePlaylist() {
    final id = widget.playlistId;
    if (id == null) return null;
    final p = playlistFor(
      id,
      all: widget.playlists ?? kPlaylists,
      enablePending: widget.enablePending,
    );
    if (p == null || p.items.isEmpty || p.indexOf(widget.videoId) < 0) {
      return null;
    }
    return p;
  }

  int get _index => _playlist?.indexOf(_videoId) ?? -1;

  /// Opens item [i] of the playlist via [VideoRoute] so the playing video stays
  /// in the address across reloads, carrying playback, speed, loop, and queue
  /// state to the next screen.
  void _goTo(int i) {
    final p = _playlist;
    if (p == null || i < 0 || i >= p.items.length || i == _index) return;
    final nextId = p.items[i].videoId;
    final listId = p.youTubePlaylistId ?? widget.playlistId;
    _playlistHandoffs[_s.nav] = _PlaylistHandoff(
      videoId: nextId,
      playlistId: listId,
      rate: _now.rate,
      autoPlay: true,
      loop: _loop,
      queueOpen: _queueOpen,
      openedFromHub: _openedFromHub,
    );
    _s.nav.go(VideoRoute(nextId, playlistId: listId));
  }

  void _goBack() {
    if (_playlist != null) {
      final listId = _playlistSaveId!;
      markPlaylistNavReturn(
        _s.nav,
        playlistId: listId,
        openedFromHub: _openedFromHub,
      );
      if (_openedFromHub) {
        _s.nav.back();
      } else {
        _s.nav.go(const VideosRoute());
      }
      return;
    }
    _s.nav.back();
  }

  void _retryPlayer() {
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    unawaited(_sub?.cancel());
    _sub = null;
    _tick?.cancel();
    _tick = null;
    _poll?.cancel();
    _poll = null;
    _played.setPlaying(false);
    _flush();
    _played = PlayTimeCounter(_s.clock.nowMs);
    unawaited(_player.close());
    final rate = _now.rate;
    _playerAttempt++;
    _now = VideoPlayback(rate: rate);
    _seekCount++;
    _position.value = 0;
    _emitPlaybackSample(seconds: 0, playing: false, rate: rate, seek: true);
    final make = widget.player ?? YouTubePort.new;
    _player = make(
      _videoId,
      captionLanguage: _s.course.language.code,
      autoPlay: false,
    );
    if (rate != 1) {
      unawaited(_player.setRate(rate));
    }
    _sub = _player.changes.listen(_onChange);
    setState(() {});
  }

  Future<void> _openInYouTube() async {
    final url = youTubeVideoUrl(_videoId, playlistId: _playlistSaveId);
    final copied = await openExternalUrlWithFallback(
      url,
      opener: widget.openExternalUrl ?? _s.openExternalUrl,
    );
    if (!mounted) return;
    if (copied) {
      setState(() => _saveFeedback = VideoWording.youTubeLinkCopied);
    }
  }

  void _onChange(VideoPlayback p) {
    final was = _now.state;
    final wasRate = _now.rate;
    _played.setPlaying(p.state == VideoPlayState.playing);
    if (p.state != VideoPlayState.playing && was == VideoPlayState.playing) {
      _flush();
    }
    if (p.state == VideoPlayState.ended) {
      _recordWatchProgress(completed: true, playback: p);
    } else if ((p.title.trim().isNotEmpty && p.title != _now.title) ||
        (p.duration > Duration.zero && p.duration != _now.duration)) {
      _recordWatchProgress(playback: p);
    }
    _trackPosition(
      p.state == VideoPlayState.playing,
      closingFromPlaying:
          was == VideoPlayState.playing && p.state != VideoPlayState.playing,
      rate: p.state == VideoPlayState.playing ? p.rate : wasRate,
      endedDuration: p.state == VideoPlayState.ended ? p.duration : null,
    );
    if (p.state != VideoPlayState.playing &&
        p.state != VideoPlayState.buffering) {
      _pendingWordPause = false;
    } else if (p.state == VideoPlayState.playing && !_pendingWordPause) {
      _wasPlayingBeforeWord = false;
    }
    if (p.state == VideoPlayState.playing) {
      _tick ??= Timer.periodic(
        const Duration(seconds: 15), // non-motion
        (_) {
          _flush();
          if (mounted) setState(() {});
        },
      );
    } else {
      _tick?.cancel();
      _tick = null;
    }
    if (p.state == VideoPlayState.ended &&
        was != VideoPlayState.ended &&
        _loop) {
      unawaited(
        _player.seekTo(0).then((_) {
          if (!mounted) return null;
          _seekCount++;
          _position.value = 0;
          _emitPlaybackSample(
            seconds: 0,
            playing: false,
            rate: _now.rate,
            seek: true,
          );
          return _player.play();
        }),
      );
    }
    if (mounted) setState(() => _now = p);
  }

  /// Keeps [_position] near the player's clock while it plays, and reads it
  /// once on every state change. Only the transcript panel listens.
  void _trackPosition(
    bool playing, {
    bool closingFromPlaying = false,
    double? rate,
    Duration? endedDuration,
  }) {
    unawaited(
      _readPosition(
        closing: closingFromPlaying,
        rate: rate,
        endedDuration: endedDuration,
      ),
    );
    if (!playing) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    _poll ??= Timer.periodic(
      const Duration(milliseconds: 500), // non-motion
      (_) => unawaited(_readPosition()),
    );
  }

  /// Bumped on every transcript seek, so a read already in flight cannot
  /// snap the highlight back to the old line.
  int _seekCount = 0;

  /// A failed read leaves the position as it was; the panel keeps working.
  Future<void> _readPosition({
    bool closing = false,
    double? rate,
    Duration? endedDuration,
  }) async {
    final seek = _seekCount;
    double at;
    try {
      at = await _player.currentSeconds();
    } on Object {
      return;
    }
    if (!mounted || seek != _seekCount || !at.isFinite) return;
    _position.value = at;
    final sampleSeconds =
        closing && endedDuration != null && endedDuration > Duration.zero
        ? math.max(at, endedDuration.inMilliseconds / 1000.0)
        : at;
    _emitPlaybackSample(
      seconds: sampleSeconds,
      playing: !closing && _now.state == VideoPlayState.playing,
      rate: rate ?? _now.rate,
      closing: closing,
    );
  }

  void _seekFromTranscript(double seconds) {
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    _seekCount++;
    _position.value = seconds;
    _emitPlaybackSample(
      seconds: seconds,
      playing: _now.state == VideoPlayState.playing,
      rate: _now.rate,
      seek: true,
    );
    unawaited(_player.seekTo(seconds));
  }

  /// The registry transcript of this video, only while its playlist is
  /// enabled (both per-playlist `enabled` and [widget.enablePending] hold) and
  /// allowed by [widget.personalUseTranscripts]. Also resolves known playlist
  /// videos opened without a [playlistId].
  String? get _bundledTranscript {
    final p = _playlist;
    final i = _index;
    if (p != null && i >= 0) {
      return bundledTranscriptAssetFor(
        p,
        p.items[i],
        personalUseTranscripts: widget.personalUseTranscripts,
      );
    }
    return transcriptAssetForVideo(
      _videoId,
      all: widget.playlists ?? kPlaylists,
      enablePending: widget.enablePending,
      personalUseTranscripts: widget.personalUseTranscripts,
    );
  }

  void _recordWatchProgress({bool completed = false, VideoPlayback? playback}) {
    final pb = playback ?? _now;
    final durationSec = pb.duration > Duration.zero
        ? pb.duration.inSeconds
        : null;
    final pos = _position.value;
    final posSec = pos.isFinite && pos > 0 ? pos.floor() : 0;
    final watchedSec = completed && durationSec != null
        ? math.max(posSec, durationSec)
        : posSec;
    unawaited(
      _watchProgress
          .record(
            _videoId,
            watchedSeconds: watchedSec,
            durationSeconds: durationSec,
            completed: completed,
            title: pb.title,
          )
          .catchError((Object _, StackTrace _) {}),
    );
  }

  /// Hands the minutes played so far to progress (without marking a streak day)
  /// and persists watch progress.
  void _flush() {
    final m = _played.takeMinutes();
    if (m > 0) _s.progress.addLearningMinutes(m);
    _recordWatchProgress();
  }

  @override
  void dispose() {
    _cancelPendingRemove();
    _tick?.cancel();
    _poll?.cancel();
    _played.setPlaying(false);
    _flush();
    _transcript.dispose();
    _position.dispose();
    _playbackSample.dispose();
    unawaited(_sub?.cancel());
    unawaited(_player.close());
    super.dispose();
  }

  void _cancelPendingRemove() {
    final pending = _removeCompleter;
    _removeCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(false);
    }
  }

  Future<bool> _confirmRemoveSubtitles() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_removeCompleter != null && !_removeCompleter!.isCompleted) {
      return false;
    }
    final completer = Completer<bool>();
    setState(() => _removeCompleter = completer);
    return completer.future;
  }

  void _finishRemovePrompt(bool confirmed) {
    final completer = _removeCompleter;
    _removeCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(confirmed);
    }
    if (mounted) setState(() {});
  }

  Future<void> _back5() async {
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    final at = await _player.currentSeconds();
    if (!mounted) return;
    final target = math.max(0.0, at - 5);
    _seekCount++;
    _position.value = target;
    _emitPlaybackSample(
      seconds: target,
      playing: _now.state == VideoPlayState.playing,
      rate: _now.rate,
      seek: true,
    );
    await _player.seekTo(target);
  }

  void _nextSpeed() {
    final i = videoSpeeds.indexOf(_now.rate);
    final next = videoSpeeds[(i + 1) % videoSpeeds.length];
    setState(() => _now = _withRate(next));
    unawaited(_player.setRate(next));
  }

  VideoPlayback _withRate(double r) => VideoPlayback(
    state: _now.state,
    rate: r,
    title: _now.title,
    author: _now.author,
    duration: _now.duration,
  );

  void _playOrPause() {
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    if (_now.state == VideoPlayState.playing) {
      unawaited(_player.pause());
    } else {
      unawaited(_player.play());
    }
  }

  void _toggleLoop() => setState(() => _loop = !_loop);

  void _selectWordInLandscape(TranscriptOpenCard card) {
    if (_now.state == VideoPlayState.playing ||
        _now.state == VideoPlayState.buffering) {
      _wasPlayingBeforeWord = true;
      _pendingWordPause = true;
      unawaited(_player.pause());
    }
    _transcript.showCard(card);
  }

  void _closeWordCard() {
    final resume = _wasPlayingBeforeWord;
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    _transcript.closeCard();
    if (resume) {
      unawaited(_player.play());
    }
  }

  void _playOrPauseInLandscape() {
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    if (_now.state == VideoPlayState.playing) {
      unawaited(_player.pause());
    } else {
      if (_transcript.card != null) {
        _transcript.closeCard();
      }
      unawaited(_player.play());
    }
  }

  void _replayLineInLandscape(double seconds) {
    _wasPlayingBeforeWord = false;
    _pendingWordPause = false;
    if (_transcript.card != null) {
      _transcript.closeCard();
    }
    _seekFromTranscript(seconds);
    unawaited(_player.play());
  }

  @override
  Widget build(BuildContext context) {
    // Nothing above makes room for the keyboard, so the page does. What
    // SafeArea already keeps clear at the foot is not added again.
    final keyboard = math.max(
      0.0,
      MediaQuery.viewInsetsOf(context).bottom -
          MediaQuery.paddingOf(context).bottom,
    );
    return Material(
      color: NocheColors.lessonGround,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final p = _playlist;
            final i = _index;
            final fallbackTitle = p != null && i >= 0 ? p.items[i].title : '';
            final infoTitle = _now.title.isNotEmpty
                ? _now.title
                : fallbackTitle;
            final infoAuthor = _now.author.isNotEmpty
                ? _now.author
                : (p?.creator ?? '');
            final backSemanticLabel = p != null
                ? VideoWording.backToPlaylist
                : NocheA11y.label(
                    NocheA11y.back,
                    courseWords: _s.course.language.a11yWords,
                  );

            Widget buildPlayerBox(double playerWidth, double playerHeight) =>
                SizedBox(
                  key: const Key('video-player'),
                  width: playerWidth,
                  height: playerHeight,
                  child: KeyedSubtree(
                    key: _playerKey,
                    child: KeyedSubtree(
                      key: ValueKey('video-player-attempt-$_playerAttempt'),
                      child: _player.view(
                        aspectRatio: playerWidth / playerHeight,
                      ),
                    ),
                  ),
                );

            final sideways = computeSidewaysMetrics(
              box.maxWidth,
              box.maxHeight,
            );
            if (sideways != null) {
              final playerBox = buildPlayerBox(
                sideways.playerWidth,
                sideways.playerHeight,
              );
              return ListenableBuilder(
                listenable: _transcript,
                builder: (context, _) => VideoLandscapeLayout(
                  metrics: sideways,
                  playerBox: playerBox,
                  transcript: _transcript,
                  playing: _now.state == VideoPlayState.playing,
                  failed: _now.state == VideoPlayState.failed,
                  rate: _now.rate,
                  loop: _loop,
                  videoSaved: _videoSaved,
                  title: infoTitle,
                  author: infoAuthor,
                  totalMinutes: _totalMinutes,
                  playlist: p,
                  currentIndex: i,
                  backSemanticLabel: backSemanticLabel,
                  saveFeedback: _saveFeedback,
                  keyboard: keyboard,
                  onBack: _goBack,
                  onOpenInYouTube: () => unawaited(_openInYouTube()),
                  onPlayOrPause: _playOrPauseInLandscape,
                  onBack5: () => unawaited(_back5()),
                  onNextSpeed: _nextSpeed,
                  onToggleLoop: _toggleLoop,
                  onToggleSaveVideo: () => unawaited(_toggleSaveVideo()),
                  onRetry: _retryPlayer,
                  onSelectIndex: _goTo,
                  onSelectWord: _selectWordInLandscape,
                  onCloseCard: _closeWordCard,
                  onReplayLine: _replayLineInLandscape,
                  onGenerate: () => unawaited(_transcript.generate()),
                  confirmingRemove: _removeCompleter != null,
                  onRequestRemoveSubtitles: () => unawaited(
                    _transcript.requestRemove(
                      confirmRemove: _confirmRemoveSubtitles,
                    ),
                  ),
                  onConfirmRemoveSubtitles: () => _finishRemovePrompt(true),
                  onCancelRemoveSubtitles: () => _finishRemovePrompt(false),
                ),
              );
            }

            final width = math.min(box.maxWidth, 720.0);
            const headerHeight = 56.0;
            final availableAfterHeader = box.maxHeight - headerHeight;
            final availableAboveKeyboard = availableAfterHeader - keyboard;
            final canPin = keyboard > 0
                ? availableAboveKeyboard >= minPlayerSide + 220
                : availableAfterHeader >= minPlayerSide + 80;
            final naturalPlayerHeight = math.max(minPlayerSide, width * 9 / 16);
            final maxPinnedHeight = math.max(
              minPlayerSide,
              availableAboveKeyboard - 120,
            );
            final playerHeight = canPin
                ? math.min(naturalPlayerHeight, maxPinnedHeight)
                : naturalPlayerHeight;
            final playerWidth = canPin && playerHeight < naturalPlayerHeight
                ? math.min(width, playerHeight * 16 / 9)
                : width;
            final playerBox = Center(
              child: buildPlayerBox(playerWidth, playerHeight),
            );
            final header = VideoScreenHeader(
              hasPlaylist: p != null,
              playlistSaved: _playlistSaved,
              backSemanticLabel: backSemanticLabel,
              onBack: _goBack,
              onToggleSavePlaylist: () => unawaited(_toggleSavePlaylist()),
            );
            final scrollableBody = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_now.state == VideoPlayState.failed)
                  VideoPlayerFailedBanner(
                    onRetry: _retryPlayer,
                    onOpenInYouTube: () => unawaited(_openInYouTube()),
                  ),
                const SizedBox(height: 16),
                VideoPlaybackControls(
                  playing: _now.state == VideoPlayState.playing,
                  rate: _now.rate,
                  loop: _loop,
                  videoSaved: _videoSaved,
                  onBack5: () => unawaited(_back5()),
                  onNextSpeed: _nextSpeed,
                  onPlayOrPause: _playOrPause,
                  onToggleLoop: _toggleLoop,
                  onToggleSaveVideo: () => unawaited(_toggleSaveVideo()),
                ),
                if (_saveFeedback != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _saveFeedback!,
                        key: const Key('video-save-status'),
                        style: NocheType.bodySmall.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                    ),
                  ),
                TranscriptPanel(
                  key: _transcriptKey,
                  controller: _transcript,
                  services: _s,
                  videoId: _videoId,
                  position: _position,
                  playback: _playbackSample,
                  onSeek: _seekFromTranscript,
                  bundledAsset: _bundledTranscript,
                  loadAsset: widget.loadAsset ?? loadBundledTranscript,
                  provider: widget.autoTranscriptProvider,
                  autoEnabled: widget.enableAutoTranscripts,
                  autoFetch: widget.autoFetchTranscript,
                  confirmRemove: _confirmRemoveSubtitles,
                  onCloseCard: _closeWordCard,
                ),
                if (!canPin && _removeCompleter != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      12,
                      16,
                      0,
                    ),
                    child: RemoveSubtitlesSheet(
                      inline: true,
                      onConfirm: () => _finishRemovePrompt(true),
                      onCancel: () => _finishRemovePrompt(false),
                    ),
                  ),
                VideoInfoSection(
                  title: infoTitle,
                  author: infoAuthor,
                  totalMinutes: _totalMinutes,
                ),
                if (p != null)
                  VideoQueueSection(
                    playlist: p,
                    currentIndex: i,
                    queueOpen: _queueOpen,
                    onToggleQueue: () =>
                        setState(() => _queueOpen = !_queueOpen),
                    onSelectIndex: _goTo,
                  ),
                const SizedBox(height: 16),
                const VideoLegalFooter(),
                const SizedBox(height: 24),
              ],
            );
            return VideoPortraitView(
              width: width,
              headerHeight: headerHeight,
              playerHeight: playerHeight,
              canPin: canPin,
              keyboard: keyboard,
              header: header,
              playerBox: playerBox,
              scrollableBody: scrollableBody,
              showRemoveOverlay: _removeCompleter != null,
              onConfirmRemove: () => _finishRemovePrompt(true),
              onCancelRemove: () => _finishRemovePrompt(false),
            );
          },
        ),
      ),
    );
  }

  int? get _totalMinutes => _now.duration > Duration.zero
      ? (_now.duration.inSeconds / 60).ceil()
      : null;
}
