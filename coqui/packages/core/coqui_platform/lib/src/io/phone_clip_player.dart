import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/audio/graph_clip_player.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/io/just_audio_sink.dart';
import 'package:just_audio/just_audio.dart';

/// Minimal playback surface of [AudioPlayer] used by [PhoneClipPlayer], allowing
/// tests to inject a fake without platform audio channels.
abstract interface class PhoneAudioPlayer {
  /// Loads [path] to play from [start] to [end]. A null [end] with a zero [start] plays the whole file.
  /// Gives the loaded source's length when the player knows it (just_audio's `setAudioSource`).
  Future<Duration?> setClip(String path, Duration start, Duration? end);
  Future<void> setSpeed(double speed);
  Future<void> setVolume(double volume);
  Future<void> play();
  Future<void> stop();
  Stream<bool> get completed;
}

class _JustAudioClipPlayer implements PhoneAudioPlayer {
  _JustAudioClipPlayer(this._player);
  final AudioPlayer _player;

  @override
  Future<Duration?> setClip(String path, Duration start, Duration? end) =>
      _player.setAudioSource(
        end == null && start == Duration.zero
            ? AudioSource.file(path)
            : ClippingAudioSource(
                child: AudioSource.file(path),
                start: start,
                end: end,
              ),
      );

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> stop() => _player.stop();

  @override
  Stream<bool> get completed => _player.processingStateStream
      .where((s) => s == ProcessingState.completed)
      .map((_) => true);
}

class _PhonePlayerPool {
  _PhonePlayerPool(this._make);
  final PhoneAudioPlayer Function() _make;
  final List<PhoneAudioPlayer> _idle = [];

  PhoneAudioPlayer take() => _idle.isNotEmpty ? _idle.removeLast() : _make();

  Future<void> give(PhoneAudioPlayer p) async {
    try {
      await p.stop();
    } catch (_) {}
    _idle.add(p);
  }
}

/// The [ClipPlayer] of a phone build. The made sounds are juego.js's own code ([SoundCore]) on a
/// [PcmGraph] (each rendered once, then played by the plugin). A clip's file is fetched once into the
/// phone's temporary storage ([preload], or the first [play]) and played by just_audio from its start
/// mark to its end mark (at least 50 ms, as juego.js's `Math.max(.05, t1 - t0)`), or the whole file when
/// both marks are 0.
///
/// Every [preload] and [play] finishes, and a [play] finishes exactly once: at the clip's end (true),
/// at [stop], at its `limit`, when the player fails (a throw, an error event, its events closing), or
/// at a safety deadline (all false). A clip's fetch is bounded by [loadTimeout], each player setup
/// call by [setupTimeout], and its playing by its length at the rate plus [completionSlack] (or
/// [unknownLengthCap] when neither the marks nor the player give a length), so a native player that
/// never sends its completion cannot leave a caller waiting. A player whose setup is still pending is
/// not reused until that setup settles, and one whose setup timed out is dropped, so a late answer
/// from it cannot touch a newer clip.
class PhoneClipPlayer implements ClipPlayer, VariableSpeedClipPlayer {
  PhoneClipPlayer({
    required this.effects,
    required this.clipInfo,
    required this.base,
    HttpClient? http,
    PhoneAudioPlayer Function()? makePlayer,
    this.loadTimeout = const Duration(seconds: 15),
    this.setupTimeout = const Duration(seconds: 10),
    this.completionSlack = const Duration(seconds: 3),
    this.unknownLengthCap = const Duration(seconds: 60),
  }) : _http = http ?? HttpClient(),
       _pool = _PhonePlayerPool(
         makePlayer ?? (() => _JustAudioClipPlayer(AudioPlayer())),
       );

  /// The made sounds (on a PcmGraph).
  final SoundCore effects;
  final ClipLookup clipInfo;
  final Uri base;

  /// The longest a clip's file may take to fetch; then it counts as not had (a later call tries again).
  final Duration loadTimeout;

  /// The longest each player call before `play` (setClip, setSpeed, setVolume) may take.
  final Duration setupTimeout;

  /// Added to a clip's length at its rate: past that, a clip whose completion never came gives false.
  final Duration completionSlack;

  /// The safety deadline of a clip whose length is not known.
  final Duration unknownLengthCap;

  final HttpClient _http;
  final _PhonePlayerPool _pool;
  final Map<String, File> _files = {};
  final Map<String, Future<File?>> _loading = {};
  final Set<_Playing> _live = {};

  /// Bumped by [stop]; a [play] whose load finishes in a later epoch does not start.
  int _stopEpoch = 0;
  late final Directory _dir = cacheDir('clips');

  @override
  Future<void> unlock() async {}

  Future<File?> _load(String id) {
    final have = _files[id];
    if (have != null) return Future.value(have);
    final going = _loading[id];
    if (going != null) return going;
    final f = _loading[id] = _fetch(id)
        .timeout(loadTimeout, onTimeout: () => null);
    unawaited(
      f.whenComplete(() {
        if (identical(_loading[id], f)) _loading.remove(id);
      }),
    );
    return f;
  }

  Future<File?> _fetch(String id) async {
    try {
      final info = clipInfo(id);
      if (info == null) return null;
      final url = base.resolve(info.url);
      final rq = await _http.getUrl(url);
      final rs = await rq.close();
      if (rs.statusCode != 200) {
        await rs.drain<void>();
        return null;
      }
      final bytes = <int>[];
      await rs.forEach(bytes.addAll);
      final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = File('${_dir.path}/$safe.mp3');
      await file.writeAsBytes(bytes, flush: true);
      return _files[id] = file;
    } catch (_) {
      return null;
    }
  }

  /// Fetches each clip's file once and gives back the ids that are not ready, in the order given and
  /// without duplicates: no [ClipInfo], a file that cannot be had (the phone decodes at [play], not
  /// here). A clip already fetched is not reported. Never throws for a clip that fails.
  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = {...clipIds}.toList();
    final files = await Future.wait([for (final id in ids) _load(id)]);
    return [
      for (var i = 0; i < ids.length; i++)
        if (files[i] == null) ids[i],
    ];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit, double rate = 1.0}) async {
    if (!rate.isFinite || rate <= 0) {
      throw ArgumentError.value(rate, 'rate', 'must be finite and positive');
    }
    final epoch = _stopEpoch;
    final info = clipInfo(clipId);
    if (info == null) return false;
    final file = await _load(clipId);
    if (file == null) return false;
    if (epoch != _stopEpoch) return false;
    final p = _pool.take();
    final playing = _Playing(p);
    _live.add(playing);
    final setup = _start(playing, file.path, info, limit, rate);
    try {
      return await playing.done.future;
    } finally {
      playing.close();
      _live.remove(playing);
      // the player goes back once its own setup has settled, so a late answer cannot reach a newer clip
      if (playing.setupSettled) {
        unawaited(_release(playing));
      } else {
        unawaited(setup.whenComplete(() => _release(playing)));
      }
    }
  }

  /// A player whose setup never answered is stopped and dropped, never reused.
  Future<void> _release(_Playing playing) async {
    final p = playing.player;
    if (!playing.abandoned) return _pool.give(p);
    try {
      await p.stop();
    } catch (_) {}
  }

  Future<void> _start(
    _Playing playing,
    String path,
    ClipInfo info,
    Duration? limit,
    double rate,
  ) async {
    final p = playing.player;
    try {
      Duration? length;
      if (info.startMs == 0 && info.endMs == 0) {
        length = await p
            .setClip(path, Duration.zero, null)
            .timeout(setupTimeout);
      } else {
        final len = math.max(50, info.endMs - info.startMs);
        await p
            .setClip(
              path,
              Duration(milliseconds: info.startMs),
              Duration(milliseconds: info.startMs + len),
            )
            .timeout(setupTimeout);
        length = Duration(milliseconds: len);
      }
      if (playing.isDone) return;
      await p.setSpeed(rate).timeout(setupTimeout);
      if (playing.isDone) return;
      await p.setVolume(muted ? 0 : 1).timeout(setupTimeout);
      if (playing.isDone) return;
      playing.sub = p.completed.listen(
        (done) {
          // a completion from before this clip's play() is not this clip's
          if (done && playing.started) playing.end(true);
        },
        onError: (Object _) => playing.end(false),
        onDone: () => playing.end(false),
      );
      final safety = length == null || length <= Duration.zero
          ? unknownLengthCap
          : Duration(microseconds: (length.inMicroseconds / rate).ceil()) +
                completionSlack;
      final deadline = limit != null && limit < safety ? limit : safety;
      playing.timer = Timer(deadline, () => playing.end(false));
      playing.started = true;
      unawaited(
        p.play().then((_) {}, onError: (Object _) => playing.end(false)),
      );
    } on TimeoutException {
      playing.abandoned = true;
      playing.end(false);
    } catch (_) {
      playing.end(false);
    } finally {
      playing.setupSettled = true;
    }
  }

  @override
  Future<bool> playAtRate(
    String clipId, {
    double rate = 1.0,
    Duration? limit,
  }) => play(clipId, limit: limit, rate: rate);

  @override
  void tone(
    double hz, {
    double at = 0,
    double dur = .1,
    String wave = 'square',
    double vol = .05,
    double? toHz,
  }) => effects.tone(hz, at, dur, wave, vol, toHz);

  @override
  void noiseBurst({double vol = 1}) => effects.trueno(vol);

  @override
  void loop(String name, bool on) {
    if (name != 'rain') return;
    on ? effects.lluvia() : effects.calla();
  }

  @override
  bool get muted => effects.muted;

  @override
  set muted(bool m) {
    effects.muted = m;
    for (final l in _live) {
      unawaited(l.player.setVolume(m ? 0 : 1).catchError((Object _) {}));
    }
  }

  /// Every clip playing ends with false. A [play] still loading its file when stop is called gives
  /// false and never starts (no pooled player is taken).
  @override
  Future<void> stop() async {
    _stopEpoch++;
    for (final l in [..._live]) {
      l.end(false);
    }
  }
}

class _Playing {
  _Playing(this.player);
  final PhoneAudioPlayer player;
  final Completer<bool> done = Completer();
  StreamSubscription<bool>? sub;
  Timer? timer;

  /// play() has been called: completions count from here.
  bool started = false;

  /// The player calls before play() have all answered (or failed, or timed out).
  bool setupSettled = false;

  /// A setup call timed out: the player may still be busy and is not reused.
  bool abandoned = false;

  bool get isDone => done.isCompleted;

  /// The one end: the first call wins, every later one is ignored.
  void end(bool v) {
    if (!done.isCompleted) done.complete(v);
  }

  void close() {
    timer?.cancel();
    timer = null;
    final s = sub;
    sub = null;
    if (s != null) unawaited(s.cancel());
  }
}
