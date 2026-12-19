import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/audio/graph_clip_player.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/io/just_audio_sink.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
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

  /// Releases the player for good (its audio session and its event subscriptions).
  Future<void> dispose();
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
  Future<void> dispose() => _player.dispose();

  @override
  Stream<bool> get completed => _player.processingStateStream
      .where((s) => s == ProcessingState.completed)
      .map((_) => true);
}

class _PhonePlayerPool {
  _PhonePlayerPool(this._make, this._callTimeout);
  final PhoneAudioPlayer Function() _make;

  /// The longest a stop() or dispose() of a player going back or being released may take.
  final Duration _callTimeout;
  final List<PhoneAudioPlayer> _idle = [];

  PhoneAudioPlayer take() => _idle.isNotEmpty ? _idle.removeLast() : _make();

  /// Pooled again only when it stops in time; a player whose stop fails or hangs is released.
  Future<void> give(PhoneAudioPlayer p) async {
    if (await _stop(p)) {
      _idle.add(p);
    } else {
      await _dispose(p);
    }
  }

  /// A player that may still send an event of its last clip is never reused: it is released (a stop
  /// that hangs does not keep it from being disposed).
  Future<void> retire(PhoneAudioPlayer p) async {
    await _stop(p);
    await _dispose(p);
  }

  Future<bool> _stop(PhoneAudioPlayer p) async {
    try {
      await p.stop().timeout(_callTimeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _dispose(PhoneAudioPlayer p) async {
    try {
      await p.dispose().timeout(_callTimeout);
    } catch (_) {}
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
/// never sends its completion cannot leave a caller waiting.
///
/// A player's completion events carry no clip identity, so a player goes back to the pool only after
/// its clip ended with its own completion and its setup settled. A clip ended any other way (stop, its
/// limit, the safety deadline, a failure, a setup timeout) retires its player: it is stopped and
/// disposed once its setup settles (at once when the setup timed out), so a late completion or error
/// of that clip can never reach a newer one. A fetch that ran past [loadTimeout] is expired: it writes
/// to its own temporary file and publishes it (an atomic rename) only while it is still the clip's
/// current attempt, so its late answer cannot replace the file of a retry that already succeeded.
///
/// Every player of the process shares one cache folder. Each fetch writes a temporary file whose name
/// no other attempt of any player can have (created exclusively), and deletes only that file. A
/// clip's cached file is named by its id and its url; once any player of this process has published
/// it, a later fetch of another player drops its own copy and uses that file, so a file another
/// player may be reading is never replaced. (A file left by an earlier run is replaced.) The cached
/// file keeps the extension of the url's last path segment when it is one of [dynamicClipExtensions],
/// else `mp3`.
///
/// A clip the catalog does not know is looked up in [dynamicClips] when there is one, at every
/// [play] and [preload] and never remembered here (the store may evict its file at any time): the
/// store's own file plays directly as a whole clip; a store with no file (memory) has its bytes
/// written, as `<id>_<hash>.<source>.<version>.dyn.<ext>`, to this player's folder first (an expired
/// lookup can only publish its own version's file). A catalog lookup that throws means the clip is
/// not ready. The lookup is bounded by
/// [loadTimeout]. The catalog always wins.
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
    this.dynamicClips,
  }) : _http = http ?? HttpClient(),
       _pool = _PhonePlayerPool(
         makePlayer ?? (() => _JustAudioClipPlayer(AudioPlayer())),
         setupTimeout,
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

  /// Where a clip the catalog does not know is found; null: such a clip is not ready.
  final DynamicClipSource? dynamicClips;

  final HttpClient _http;
  final _PhonePlayerPool _pool;
  final Map<String, File> _files = {};
  final Map<String, Future<File?>> _loading = {};

  /// The one fetch attempt of each clip that may still publish its file (see [_load]).
  final Map<String, int> _attempts = {};
  int _attemptSeq = 0;

  /// Makes each temporary file name unique in this process (with [pid] and the time, across runs).
  static int _nextTempId = 0;

  /// The cached files published in this process, by any player: never replaced while it runs.
  static final Set<String> _published = {};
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
    final attempt = ++_attemptSeq;
    _attempts[id] = attempt;
    final f = _loading[id] = _fetch(id, attempt).timeout(
      loadTimeout,
      onTimeout: () {
        // an expired attempt never publishes: its late file cannot replace a retry's
        if (_attempts[id] == attempt) _attempts.remove(id);
        return null;
      },
    );
    unawaited(
      f.whenComplete(() {
        if (identical(_loading[id], f)) _loading.remove(id);
      }),
    );
    return f;
  }

  Future<File?> _fetch(String id, int attempt) async {
    File? part;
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
      if (_attempts[id] != attempt) return null;
      final name =
          '${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}_${_fnv(url.toString())}';
      final tmp = File(
        '${_dir.path}/$name.$pid-${DateTime.now().microsecondsSinceEpoch}-${_nextTempId++}.part',
      )..createSync(exclusive: true);
      part = tmp; // only a file this attempt created is ever deleted here
      await tmp.writeAsBytes(bytes, mode: FileMode.writeOnly, flush: true);
      // the checks and the rename run with no await between them: no other attempt can publish in between
      if (_attempts[id] != attempt) return null;
      final target = '${_dir.path}/$name.${_extensionOf(url)}';
      final File file;
      if (_published.contains(target) && File(target).existsSync()) {
        file = File(target); // another player published it: ours is dropped, theirs is never replaced
      } else {
        file = tmp.renameSync(target);
        part = null;
        _published.add(target);
      }
      _attempts.remove(id);
      return _files[id] = file;
    } catch (_) {
      return null;
    } finally {
      if (_attempts[id] == attempt) _attempts.remove(id);
      final left = part;
      if (left != null) {
        try {
          await left.delete();
        } catch (_) {}
      }
    }
  }

  /// The extension of [url]'s last path segment when it is one of [dynamicClipExtensions] (lower
  /// case), else `mp3`.
  static String _extensionOf(Uri url) {
    final segs = url.pathSegments;
    final last = segs.isEmpty ? '' : segs.last;
    final dot = last.lastIndexOf('.');
    if (dot < 0) return 'mp3';
    final ext = last.substring(dot + 1).toLowerCase();
    return dynamicClipExtensions.contains(ext) ? ext : 'mp3';
  }

  String _safeName(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  /// The file that plays dynamic clip [id], or null when the store has none (or it cannot be had in
  /// [loadTimeout]).
  Future<String?> _dynamicFile(String id) =>
      _resolveDynamic(id).timeout(loadTimeout, onTimeout: () => null);

  /// Deletes this player's copies of [source]'s clip [id]: all of them, or only those of a version
  /// lower than [below]. A failure is ignored.
  void _cleanCopies(DynamicClipSource source, String id, {int? below}) {
    try {
      final prefix =
          '${_safeName(id)}_${_fnv(id)}.${identityHashCode(source)}.';
      final rest = RegExp(r'^(\d+)\.dyn\.[a-z0-9]+$');
      for (final e in _dir.listSync()) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        if (!name.startsWith(prefix)) continue;
        final m = rest.firstMatch(name.substring(prefix.length));
        if (m == null) continue;
        if (below != null && int.parse(m.group(1)!) >= below) continue;
        try {
          e.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<String?> _resolveDynamic(String id) async {
    final source = dynamicClips;
    if (source == null) return null;
    File? part;
    try {
      final stored = await source.find(id);
      if (stored == null) {
        _cleanCopies(source, id);
        return null;
      }
      final path = stored.path;
      if (path != null && File(path).existsSync()) return path;
      final data = await source.readClip(id);
      if (data == null || data.bytes.isEmpty) return null;
      final ext = dynamicClipExtensions.contains(data.clip.extension)
          ? data.clip.extension
          : 'mp3';
      // the name carries the source and the version: an expired lookup can only publish its own
      // version's bytes under its own version's name
      final name =
          '${_safeName(id)}_${_fnv(id)}.${identityHashCode(source)}.${data.clip.version}.dyn.$ext';
      final target = '${_dir.path}/$name';
      final tmp = File(
        '$target.$pid-${DateTime.now().microsecondsSinceEpoch}-${_nextTempId++}.part',
      )..createSync(exclusive: true);
      part = tmp;
      await tmp.writeAsBytes(data.bytes, mode: FileMode.writeOnly, flush: true);
      // no await between the check and the rename
      if (File(target).existsSync()) {
        // same source and version: same bytes; ours is dropped (the finally deletes it)
        _cleanCopies(source, id, below: data.clip.version);
        return target;
      }
      tmp.renameSync(target);
      part = null;
      _cleanCopies(source, id, below: data.clip.version);
      return target;
    } catch (_) {
      return null;
    } finally {
      final left = part;
      if (left != null) {
        try {
          await left.delete();
        } catch (_) {}
      }
    }
  }

  /// [clipInfo] guarded: [bad] is true when the lookup threw (the clip is then not ready, and the
  /// dynamic source is not asked).
  ({bool bad, ClipInfo? info}) _catalog(String id) {
    try {
      return (bad: false, info: clipInfo(id));
    } catch (_) {
      return (bad: true, info: null);
    }
  }

  Future<bool> _isReady(String id) async {
    final cat = _catalog(id);
    if (cat.bad) return false;
    if (cat.info == null) return await _dynamicFile(id) != null;
    return await _load(id) != null;
  }

  /// A stable 32-bit FNV-1a hash of [s] (the clip's url in its cached file name).
  static String _fnv(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  /// Fetches each clip's file once and gives back the ids that are not ready, in the order given and
  /// without duplicates: no [ClipInfo], a file that cannot be had (the phone decodes at [play], not
  /// here). A clip already fetched is not reported. Never throws for a clip that fails.
  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = {...clipIds}.toList();
    final ready = await Future.wait([for (final id in ids) _isReady(id)]);
    return [
      for (var i = 0; i < ids.length; i++)
        if (!ready[i]) ids[i],
    ];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit, double rate = 1.0}) async {
    if (!rate.isFinite || rate <= 0) {
      throw ArgumentError.value(rate, 'rate', 'must be finite and positive');
    }
    final epoch = _stopEpoch;
    final cat = _catalog(clipId);
    if (cat.bad) return false;
    final info = cat.info;
    final String path;
    final int startMs;
    final int endMs;
    if (info == null) {
      final dyn = await _dynamicFile(clipId);
      if (dyn == null || epoch != _stopEpoch) return false;
      path = dyn;
      startMs = 0;
      endMs = 0;
    } else {
      final file = await _load(clipId);
      if (file == null) return false;
      if (epoch != _stopEpoch) return false;
      path = file.path;
      startMs = info.startMs;
      endMs = info.endMs;
    }
    final PhoneAudioPlayer p;
    try {
      p = _pool.take();
    } catch (_) {
      return false; // no player could be made
    }
    final playing = _Playing(p);
    _live.add(playing);
    final setup = _start(playing, path, startMs, endMs, limit, rate);
    try {
      return await playing.done.future;
    } finally {
      playing.close();
      _live.remove(playing);
      // a timed-out setup may never settle: that player is retired at once. Any other player is
      // released once its own setup has settled, so a late setup answer cannot reach a newer clip.
      if (playing.setupSettled || playing.abandoned) {
        unawaited(_release(playing));
      } else {
        unawaited(setup.whenComplete(() => _release(playing)));
      }
    }
  }

  /// Back to the pool only after the clip's own completion; otherwise stopped and disposed.
  Future<void> _release(_Playing playing) {
    final p = playing.player;
    if (playing.completedOwn && !playing.abandoned) return _pool.give(p);
    return _pool.retire(p);
  }

  Future<void> _start(
    _Playing playing,
    String path,
    int startMs,
    int endMs,
    Duration? limit,
    double rate,
  ) async {
    final p = playing.player;
    try {
      Duration? length;
      if (startMs == 0 && endMs == 0) {
        length = await p
            .setClip(path, Duration.zero, null)
            .timeout(setupTimeout);
      } else {
        final len = math.max(50, endMs - startMs);
        await p
            .setClip(
              path,
              Duration(milliseconds: startMs),
              Duration(milliseconds: startMs + len),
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
          if (done && playing.started && !playing.isDone) {
            playing.completedOwn = true;
            playing.end(true);
          }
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

  /// The clip ended with its own completion: the player has nothing more of it to send and may be reused.
  bool completedOwn = false;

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
