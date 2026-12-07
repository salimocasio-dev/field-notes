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
import 'package:feature_video/src/transcripts/transcript_panel.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:feature_video/src/youtube_port.dart';
import 'package:feature_video/src/youtube_urls.dart';
import 'package:material_ui/material_ui.dart';

/// The speeds the Speed button steps through, in order.
const videoSpeeds = <double>[0.75, 1, 1.25];

/// The player's smallest side, in points (YouTube's rule for embeds).
const double minPlayerSide = 200;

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

  VideoPlayback _now = const VideoPlayback();
  final _position = ValueNotifier<double>(0);
  Timer? _poll;
  bool _loop = false;

  Services get _s => widget.services;
  String? get _playlistSaveId => _playlist?.youTubePlaylistId ?? _playlist?.id;

  @override
  void initState() {
    super.initState();
    final store = _s.storage(videoStorageSpace);
    _shelf = VideoShelf(store);
    _places = PlaylistPlaceStore(store);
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
      final String feedback;
      if (already) {
        await _shelf.remove(SavedKind.video, targetId);
        feedback = VideoWording.removed;
      } else {
        await _shelf.save(SavedKind.video, targetId, _s.clock.nowMs());
        feedback = VideoWording.saved;
      }
      if (mounted && _videoId == targetId) {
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
    _position.value = 0;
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
    final opener = widget.openExternalUrl ?? defaultOpenExternalUrl;
    final ok = await opener(url);
    if (!mounted) return;
    if (widget.openExternalUrl == null && ok) {
      setState(() => _saveFeedback = VideoWording.youTubeLinkCopied);
    }
  }

  void _onChange(VideoPlayback p) {
    final was = _now.state;
    _played.setPlaying(p.state == VideoPlayState.playing);
    if (p.state != VideoPlayState.playing && was == VideoPlayState.playing) {
      _flush();
    }
    _trackPosition(p.state == VideoPlayState.playing);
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
          if (mounted) return _player.play();
        }),
      );
    }
    if (mounted) setState(() => _now = p);
  }

  /// Keeps [_position] near the player's clock while it plays, and reads it
  /// once on every state change. Only the transcript panel listens.
  void _trackPosition(bool playing) {
    unawaited(_readPosition());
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
  Future<void> _readPosition() async {
    final seek = _seekCount;
    double at;
    try {
      at = await _player.currentSeconds();
    } on Object {
      return;
    }
    if (mounted && seek == _seekCount && at.isFinite) _position.value = at;
  }

  void _seekFromTranscript(double seconds) {
    _seekCount++;
    _position.value = seconds;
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

  /// Hands the minutes played so far to progress. Words do not count.
  void _flush() {
    final m = _played.takeMinutes();
    if (m > 0) _s.progress.addMinutes(m);
  }

  @override
  void dispose() {
    _cancelPendingRemove();
    _tick?.cancel();
    _poll?.cancel();
    _position.dispose();
    unawaited(_sub?.cancel());
    _played.setPlaying(false);
    _flush();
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
    final at = await _player.currentSeconds();
    if (!mounted) return;
    await _player.seekTo(math.max(0, at - 5));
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
    if (_now.state == VideoPlayState.playing) {
      unawaited(_player.pause());
    } else {
      unawaited(_player.play());
    }
  }

  void _toggleLoop() => setState(() => _loop = !_loop);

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
              child: SizedBox(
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
              ),
            );
            final scrollableBody = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_now.state == VideoPlayState.failed) _failedBanner(),
                const SizedBox(height: 16),
                _controls(),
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
                  services: _s,
                  videoId: _videoId,
                  position: _position,
                  onSeek: _seekFromTranscript,
                  bundledAsset: _bundledTranscript,
                  loadAsset: widget.loadAsset ?? loadBundledTranscript,
                  provider: widget.autoTranscriptProvider,
                  autoEnabled: widget.enableAutoTranscripts,
                  autoFetch: widget.autoFetchTranscript,
                  confirmRemove: _confirmRemoveSubtitles,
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
                _info(),
                if (_playlist != null) _queue(_playlist!),
                const SizedBox(height: 16),
                _legal(),
                const SizedBox(height: 24),
              ],
            );
            final scrollView = CustomScrollView(
              key: const Key('video-scroll'),
              slivers: canPin
                  ? [
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _PinnedPlayerHeaderDelegate(
                          height: headerHeight + playerHeight,
                          child: ColoredBox(
                            color: NocheColors.lessonGround,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [_header(), playerBox],
                            ),
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(child: scrollableBody),
                    ]
                  : [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [_header(), playerBox, scrollableBody],
                        ),
                      ),
                    ],
            );
            return Center(
              child: SizedBox(
                width: width,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(bottom: keyboard),
                  child: canPin
                      ? Stack(
                          children: [
                            scrollView,
                            if (_removeCompleter != null)
                              PositionedDirectional(
                                top: headerHeight + playerHeight,
                                start: 0,
                                end: 0,
                                bottom: 0,
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: GestureDetector(
                                        key: const Key(
                                          'transcript-remove-scrim',
                                        ),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _finishRemovePrompt(false),
                                        child: const ColoredBox(
                                          color: NocheColors.scrim,
                                        ),
                                      ),
                                    ),
                                    Align(
                                      alignment: Alignment.bottomCenter,
                                      child: RemoveSubtitlesSheet(
                                        onConfirm: () =>
                                            _finishRemovePrompt(true),
                                        onCancel: () =>
                                            _finishRemovePrompt(false),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        )
                      : scrollView,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header() => SizedBox(
    height: 56,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, end: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Pressable(
            key: const Key('video-back'),
            disc: true,
            onPressed: _goBack,
            semanticLabel: _playlist != null
                ? VideoWording.backToPlaylist
                : NocheA11y.label(
                    NocheA11y.back,
                    courseWords: _s.course.language.a11yWords,
                  ),
            builder: (context, _) => const SizedBox(
              width: NocheSize.touch,
              height: NocheSize.touch,
              child: Center(
                child: NocheIcon(
                  NocheIcons.back,
                  size: 24,
                  strokeWidth: 2.2,
                  color: NocheColors.text,
                ),
              ),
            ),
          ),
          if (_playlist != null) Flexible(child: _playlistSaveButton()),
        ],
      ),
    ),
  );

  Widget _failedBanner() => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
    child: Container(
      key: const Key('video-player-failed'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonLine),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            VideoWording.playerLoadFailed,
            style: NocheType.body.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Pressable(
                  key: const Key('video-retry'),
                  semanticLabel: VideoWording.tryAgain,
                  onPressed: _retryPlayer,
                  builder: (context, _) => Container(
                    constraints: const BoxConstraints(
                      minHeight: NocheSize.touch,
                    ),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color: NocheColors.panel,
                      border: Border.all(color: NocheColors.line),
                      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const NocheIcon(
                          NocheIcons.sentenceAgain,
                          size: 18,
                          color: NocheColors.text,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            VideoWording.tryAgain,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NocheType.button.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Pressable(
                  key: const Key('video-open-youtube'),
                  semanticLabel: VideoWording.openInYouTube,
                  onPressed: () => unawaited(_openInYouTube()),
                  builder: (context, _) => Container(
                    constraints: const BoxConstraints(
                      minHeight: NocheSize.touch,
                    ),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color: NocheColors.panel,
                      border: Border.all(color: NocheColors.line),
                      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            VideoWording.openInYouTube,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NocheType.button.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const NocheIcon(
                          NocheIcons.externalLink,
                          size: 16,
                          color: NocheColors.text,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _playlistSaveButton() {
    final label = _playlistSaved
        ? VideoWording.savedLabel
        : VideoWording.savePlaylist;
    return Pressable(
      key: const Key('video-playlist-save'),
      selected: _playlistSaved,
      semanticLabel: label,
      onPressed: () => unawaited(_toggleSavePlaylist()),
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: NocheSize.touch),
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: NocheColors.lessonPanel,
          border: Border.all(
            color: _playlistSaved ? NocheColors.next : NocheColors.lessonLine,
          ),
          borderRadius: BorderRadius.circular(NocheSize.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NocheIcon(
              _playlistSaved ? NocheIcons.check : NocheIcons.bookmark,
              size: 18,
              color: _playlistSaved ? NocheColors.next : NocheColors.text,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NocheType.button.copyWith(
                  color: _playlistSaved ? NocheColors.next : NocheColors.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int? get _totalMinutes => _now.duration > Duration.zero
      ? (_now.duration.inSeconds / 60).ceil()
      : null;

  Widget _info() {
    final total = _totalMinutes;
    final p = _playlist;
    final i = _index;
    final fallbackTitle = p != null && i >= 0 ? p.items[i].title : '';
    final title = _now.title.isNotEmpty ? _now.title : fallbackTitle;
    final author = _now.author.isNotEmpty ? _now.author : (p?.creator ?? '');
    final byline = [
      if (author.isNotEmpty) author,
      if (total != null) '$total min',
      VideoWording.onYouTube,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty) ...[
            Text(title, style: NocheType.row.copyWith(color: NocheColors.text)),
            const SizedBox(height: 4),
          ],
          Text(
            byline,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
        ],
      ),
    );
  }

  Widget _legal() => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in const [
          VideoWording.youTubeTerms,
          VideoWording.googlePrivacy,
        ])
          Text(
            line,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
      ],
    ),
  );

  /// Previous / Next and a collapsible "Up next" list, below the transcript.
  Widget _queue(Playlist p) {
    final i = _index;
    final last = p.items.length - 1;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
      child: Column(
        key: const Key('video-queue'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _QueueButton(
                  key: const Key('video-prev'),
                  label: VideoWording.previous,
                  enabled: i > 0,
                  onPressed: () => _goTo(i - 1),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _QueueButton(
                  key: const Key('video-next'),
                  label: VideoWording.next,
                  enabled: i >= 0 && i < last,
                  onPressed: () => _goTo(i + 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Pressable(
            key: const Key('video-queue-toggle'),
            onPressed: () => setState(() => _queueOpen = !_queueOpen),
            semanticLabel: _queueOpen
                ? VideoWording.hideQueue
                : VideoWording.showQueue,
            builder: (context, _) => SizedBox(
              height: NocheSize.touch,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${VideoWording.upNext} · ${p.title} · '
                      '${VideoWording.position(i, p.items.length)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NocheType.body.copyWith(
                        color: NocheColors.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  NocheIcon(
                    _queueOpen ? NocheIcons.chevronUp : NocheIcons.chevronDown,
                    size: 20,
                    color: NocheColors.text,
                  ),
                ],
              ),
            ),
          ),
          if (_queueOpen)
            for (var n = 0; n < p.items.length; n++)
              Pressable(
                key: Key('video-queue-item-$n'),
                onPressed: () => _goTo(n),
                semanticLabel: p.items[n].title,
                selected: n == i,
                builder: (context, _) => Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: n == i ? NocheColors.litSentence : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        child: Center(
                          child: Text(
                            '${n + 1}',
                            style: NocheType.bodySmall.copyWith(
                              color: n == i
                                  ? NocheColors.listening
                                  : NocheColors.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      YouTubeThumbnail(
                        videoId: p.items[n].videoId,
                        width: 64,
                        height: 36,
                        borderRadius: 6,
                        imageKey: Key(
                          'video-queue-thumb-${p.items[n].videoId}',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              p.items[n].title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NocheType.body.copyWith(
                                color: n == i
                                    ? NocheColors.next
                                    : NocheColors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${p.items[n].minutes} min',
                              style: NocheType.bodySmall.copyWith(
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _controls() {
    final playing = _now.state == VideoPlayState.playing;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      child: Semantics(
        container: true,
        label: VideoWording.playback,
        child: Container(
          key: const Key('video-controls'),
          height: 88,
          decoration: BoxDecoration(
            color: NocheColors.lessonPanel,
            border: Border.all(color: NocheColors.lessonLine),
            borderRadius: BorderRadius.circular(44),
          ),
          child: Row(
            children: [
              Expanded(
                child: _ControlButton(
                  key: const Key('video-back5'),
                  label: VideoWording.back5,
                  onPressed: () => unawaited(_back5()),
                  top: const NocheIcon(
                    NocheIcons.sentenceAgain,
                    color: NocheColors.text,
                  ),
                ),
              ),
              Expanded(
                child: _ControlButton(
                  key: const Key('video-speed'),
                  label: VideoWording.speed,
                  semanticLabel: VideoWording.speedNow(_now.rate),
                  onPressed: _nextSpeed,
                  top: SizedBox(
                    height: 24,
                    child: Center(
                      child: Text(
                        VideoWording.rate(_now.rate),
                        style: NocheType.bodyLarge.copyWith(
                          color: NocheColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: NochePlayDisc(
                    key: const Key('video-play'),
                    size: 52,
                    onPressed: _playOrPause,
                    semanticLabel: playing
                        ? VideoWording.pause
                        : VideoWording.play,
                    icon: playing ? NocheIcons.pause : NocheIcons.videoPlay,
                    iconSize: 24,
                  ),
                ),
              ),
              Expanded(
                child: _ControlButton(
                  key: const Key('video-loop'),
                  label: VideoWording.loop,
                  selected: _loop,
                  onPressed: _toggleLoop,
                  top: NocheIcon(
                    NocheIcons.loop,
                    color: _loop ? NocheColors.next : NocheColors.text,
                  ),
                ),
              ),
              Expanded(
                child: _ControlButton(
                  key: const Key('video-save'),
                  label: _videoSaved
                      ? VideoWording.savedLabel
                      : VideoWording.save,
                  selected: _videoSaved,
                  onPressed: () => unawaited(_toggleSaveVideo()),
                  top: NocheIcon(
                    NocheIcons.bookmark,
                    color: _videoSaved ? NocheColors.next : NocheColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One labelled button of the playback bar: a 24 icon over a 12 label.
class _ControlButton extends StatelessWidget {
  const _ControlButton({
    super.key,
    required this.label,
    required this.top,
    required this.onPressed,
    this.semanticLabel,
    this.selected,
  });

  final String label;
  final Widget top;
  final VoidCallback onPressed;
  final String? semanticLabel;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: semanticLabel ?? label,
      selected: selected,
      builder: (context, _) => SizedBox(
        height: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            top,
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.tabLabel.copyWith(
                color: on ? NocheColors.next : NocheColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Previous / Next: a pill that greys out when there is nothing that way.
class _QueueButton extends StatelessWidget {
  const _QueueButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: enabled ? onPressed : null,
      semanticLabel: label,
      builder: (context, _) => Container(
        height: NocheSize.touch,
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          color: NocheColors.lessonPanel,
          border: Border.all(color: NocheColors.lessonLine),
          borderRadius: BorderRadius.circular(NocheSize.touch / 2),
        ),
        child: Text(
          label,
          style: NocheType.body.copyWith(
            color: enabled ? NocheColors.text : NocheColors.label,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _PinnedPlayerHeaderDelegate extends SliverPersistentHeaderDelegate {
  _PinnedPlayerHeaderDelegate({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(_PinnedPlayerHeaderDelegate oldDelegate) =>
      oldDelegate.height != height || oldDelegate.child != child;
}
