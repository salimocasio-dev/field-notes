import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/audio/graph.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';

/// Finds a clip's [ClipInfo] (the shell passes `CourseCatalog.clip`).
typedef ClipLookup = ClipInfo? Function(String clipId);

/// Fetches a file as bytes.
typedef FetchBytes = Future<Uint8List> Function(Uri url);

/// The [ClipPlayer] of the web: every sound through one [AudioGraph] (the browser's Web Audio), as
/// juego.js plays it. A clip's file is `base.resolve(ClipInfo.url)`; it is fetched and decoded once
/// ([preload], or the first [play]) and played from its start mark to its end mark, or the whole decoded
/// file when both marks are 0.
///
/// Every [preload] and [play] finishes, and a [play] finishes exactly once: at the clip's end (true),
/// at [stop] or its `limit` (false). A clip's fetch and decode together are bounded by [loadTimeout];
/// its playing by its length at the rate plus [completionSlack], so a source whose "ended" never
/// comes (a context that stays suspended, a lost event) gives false at that deadline instead of
/// leaving the caller waiting.
///
/// A clip the catalog does not know ([clipInfo] gives null) is looked up in [dynamicClips] when there is
/// one. [preload] only checks that the source has it (its `find`; null means not ready and its decoded
/// buffers are dropped): a dynamic clip is read and decoded only when it is played, one clip per play,
/// under [loadTimeout], and the buffer is published only if the clip is still the very version that
/// was decoded (otherwise that play gives false), so a replaced or cleared clip never plays its old
/// audio. The catalog always wins, and a catalog
/// lookup that throws means the clip is not ready. Decoded dynamic clips are kept in RAM
/// (`core.clips`, under a key no catalog id can have) up to [maxDynamicBuffers] over every player of
/// one core, least recently loaded or played first out; a source already playing finishes, and a later
/// play reloads. Static clips are never counted or evicted.
class GraphClipPlayer implements ClipPlayer, VariableSpeedClipPlayer {
  GraphClipPlayer({
    required this.core,
    required this.clipInfo,
    required this.base,
    required this.fetch,
    this.onUnlock,
    this.loadTimeout = const Duration(seconds: 15),
    this.completionSlack = const Duration(seconds: 3),
    this.dynamicClips,
    this.maxDynamicBuffers = defaultMaxDynamicBuffers,
  }) {
    if (maxDynamicBuffers < 1) {
      throw ArgumentError.value(
        maxDynamicBuffers,
        'maxDynamicBuffers',
        'must be at least 1',
      );
    }
  }

  final SoundCore core;
  final ClipLookup clipInfo;
  final Uri base;
  final FetchBytes fetch;

  /// The longest a clip's fetch and decode may take; then it counts as not had (a later call tries
  /// again).
  final Duration loadTimeout;

  /// Added to a clip's length at its rate: past that, a clip whose "ended" never came gives false.
  final Duration completionSlack;

  /// Runs inside [unlock], before the context is made or resumed (web: the iPhone audio session).
  final void Function()? onUnlock;

  /// Where a clip the catalog does not know is found; null: such a clip is not ready.
  final DynamicClipSource? dynamicClips;

  /// The most decoded dynamic clips kept in RAM (counted over every player of the [core]).
  final int maxDynamicBuffers;

  /// Per [SoundCore]: the dynamic buffers in `core.clips`, least recent first. One structure for every
  /// player that shares the core, so the cap holds for all.
  static final Expando<Map<String, _DynBuffer>> _shared = Expando();

  Map<String, _DynBuffer> get _recent =>
      _shared[core] ??= <String, _DynBuffer>{};

  /// The key of version [version] of dynamic clip [id] in `core.clips`: never a plain clip id, so a
  /// player with no source (or a catalog clip) can never see a dynamic buffer.
  String _dynKey(String id, int version) =>
      '\u0000dyn:${identityHashCode(dynamicClips)}:$id:$version';

  void _touchDynamic(String key) {
    final b = _recent.remove(key);
    if (b != null) _recent[key] = b;
  }

  void _publishDynamic(String key, _DynBuffer buffer) {
    final recent = _recent
      ..remove(key)
      ..[key] = buffer;
    while (recent.length > maxDynamicBuffers) {
      final oldest = recent.keys.first;
      recent.remove(oldest);
      core.clips.remove(oldest);
    }
  }

  /// Drops the buffers this player's source has decoded for [id]: all of them, or only those of a
  /// version lower than [below].
  void _dropDynamic(String id, {int? below}) {
    final src = dynamicClips;
    for (final k in [..._recent.keys]) {
      final b = _recent[k]!;
      if (b.id == id &&
          identical(b.source, src) &&
          (below == null || b.version < below)) {
        _recent.remove(k);
        core.clips.remove(k);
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

  final Map<String, Future<GraphClip?>> _loading = {};

  /// The one load attempt of each clip that may still publish its buffer (see [load]).
  final Map<String, Object> _attempts = {};

  /// The loads of dynamic clips, by versioned key (a stale decode is never given for a newer version).
  final Map<String, Future<_Loaded?>> _loadingDyn = {};
  final Map<String, Object> _attemptsDyn = {};

  /// Bumped by [stop]; a [play] whose load finishes in a later epoch does not start.
  int _stopEpoch = 0;

  @override
  Future<void> unlock() async {
    onUnlock?.call();
    try {
      await core.ac().resume();
    } catch (_) {}
  }

  /// Fetches and decodes [clipId] once. Null when the clip is unknown or its file cannot be had; a later
  /// call tries again. An attempt that ran past [loadTimeout] never publishes its buffer, so its late
  /// answer cannot replace the buffer of a retry that already succeeded.
  Future<GraphClip?> load(String clipId) async {
    final cat = _catalog(clipId);
    if (cat.bad) return null;
    final have = core.clips[clipId];
    if (have != null) return have;
    if (cat.info == null) return (await _loadDynamic(clipId))?.clip;
    return _loadStatic(clipId);
  }

  Future<GraphClip?> _loadStatic(String clipId) {
    final going = _loading[clipId];
    if (going != null) return going;
    final attempt = Object();
    _attempts[clipId] = attempt;
    final f = _loading[clipId] = _load(clipId, attempt).timeout(
      loadTimeout,
      onTimeout: () {
        // an expired attempt never publishes: its late buffer cannot replace a retry's
        if (identical(_attempts[clipId], attempt)) _attempts.remove(clipId);
        return null;
      },
    );
    unawaited(
      f.whenComplete(() {
        if (identical(_loading[clipId], f)) _loading.remove(clipId);
      }),
    );
    return f;
  }

  Future<GraphClip?> _load(String id, Object attempt) async {
    try {
      final info = clipInfo(id);
      if (info == null) return null;
      final bytes = await fetch(base.resolve(info.url));
      final buf = await core.ac().decodeAudioData(bytes);
      if (!identical(_attempts[id], attempt)) return null;
      final whole = info.startMs == 0 && info.endMs == 0;
      return core.clips[id] = whole
          ? GraphClip(buf, 0, buf.duration)
          : GraphClip(buf, info.startMs / 1000, info.endMs / 1000);
    } catch (_) {
      return null;
    } finally {
      // every way out (an unknown clip, a failure, a publish) clears this attempt if it is still current
      if (identical(_attempts[id], attempt)) _attempts.remove(id);
    }
  }

  /// The ready dynamic buffer of [id] at the version the source has now, loading it when it is not
  /// ready (or is an older version). Null: the source has no such clip, or it could not be had.
  Future<_Loaded?> _loadDynamic(String id) async {
    final src = dynamicClips;
    if (src == null) return null;
    final StoredClip? stored;
    try {
      stored = await src.find(id).timeout(loadTimeout);
    } catch (_) {
      return null;
    }
    if (stored == null) {
      _dropDynamic(id);
      return null;
    }
    final key = _dynKey(id, stored.version);
    final have = core.clips[key];
    if (have != null && identical(_recent[key]?.source, src)) {
      _touchDynamic(key);
      return _Loaded(key, have);
    }
    final going = _loadingDyn[key];
    if (going != null) return going;
    final attempt = Object();
    _attemptsDyn[key] = attempt;
    final f = _loadingDyn[key] = _readDecode(src, id, key, attempt).timeout(
      loadTimeout,
      onTimeout: () {
        if (identical(_attemptsDyn[key], attempt)) _attemptsDyn.remove(key);
        return null;
      },
    );
    unawaited(
      f.whenComplete(() {
        if (identical(_loadingDyn[key], f)) _loadingDyn.remove(key);
      }),
    );
    return f;
  }

  Future<_Loaded?> _readDecode(
    DynamicClipSource src,
    String id,
    String key,
    Object attempt,
  ) async {
    try {
      final data = await src.readClip(id);
      if (data == null) return null;
      final decoded = await core.ac().decodeAudioData(data.bytes);
      if (!identical(_attemptsDyn[key], attempt)) return null;
      // publish only if the clip is still the very version just decoded
      final again = await src.find(id);
      if (!identical(_attemptsDyn[key], attempt)) return null;
      if (again == null) {
        _dropDynamic(id);
        return null;
      }
      final version = data.clip.version;
      if (again.version != version) return null;
      final at = _dynKey(id, version);
      final clip = core.clips[at] = GraphClip(decoded, 0, decoded.duration);
      _publishDynamic(at, _DynBuffer(id, src, version));
      _dropDynamic(id, below: version);
      return _Loaded(at, clip);
    } catch (_) {
      return null;
    } finally {
      if (identical(_attemptsDyn[key], attempt)) _attemptsDyn.remove(key);
    }
  }

  /// Whether the source has [id] now (no read, no decode); a version it no longer has is dropped.
  Future<bool> _present(String id) async {
    final src = dynamicClips;
    if (src == null) return false;
    try {
      final stored = await src.find(id).timeout(loadTimeout);
      if (stored == null) {
        _dropDynamic(id);
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Loads each catalog clip once (see [load]) and gives back the ids that are not ready, in the order
  /// given and without duplicates: a failed fetch, a failed decode, a clip no source has, a catalog
  /// lookup that throws. A clip already loaded is not reported. A dynamic clip is only checked for
  /// (the source's `find`); it is read and decoded when it is played. Never throws for a clip that
  /// fails.
  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = {...clipIds}.toList();
    final ready = await Future.wait([for (final id in ids) _isReady(id)]);
    return [
      for (var i = 0; i < ids.length; i++)
        if (!ready[i]) ids[i],
    ];
  }

  Future<bool> _isReady(String id) async {
    final cat = _catalog(id);
    if (cat.bad) return false;
    if (core.clips[id] != null) return true;
    if (cat.info == null) return _present(id);
    return await _loadStatic(id) != null;
  }

  @override
  Future<bool> play(String clipId, {Duration? limit, double rate = 1.0}) async {
    if (!rate.isFinite || rate <= 0) {
      throw ArgumentError.value(rate, 'rate', 'must be finite and positive');
    }
    final epoch = _stopEpoch;
    final cat = _catalog(clipId);
    if (cat.bad) return false;
    var key = clipId;
    if (core.clips[clipId] == null) {
      if (cat.info == null) {
        final dyn = await _loadDynamic(clipId);
        if (dyn == null || epoch != _stopEpoch) return false;
        key = dyn.key;
      } else {
        if (await _loadStatic(clipId) == null) return false;
        if (epoch != _stopEpoch) return false;
      }
    }
    final cl = core.clips[key];
    if (cl == null) return false;
    // the safety deadline: the clip's length at its rate (at least 50 ms, as playClip) and the slack
    final seconds = math.max(.05, cl.t1 - cl.t0) / rate;
    final safety =
        Duration(microseconds: (seconds * 1e6).ceil()) + completionSlack;
    final deadline = limit != null && limit < safety ? limit : safety;
    return core.playClip(key, limit: deadline, rate: rate);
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
  }) => core.tone(hz, at, dur, wave, vol, toHz);

  @override
  void noiseBurst({double vol = 1}) => core.trueno(vol);

  /// 'rain' is the only loop juego.js has (SFX.lluvia on, SFX.calla off). Other names do nothing.
  @override
  void loop(String name, bool on) {
    if (name != 'rain') return;
    on ? core.lluvia() : core.calla();
  }

  @override
  bool get muted => core.muted;

  @override
  set muted(bool m) => core.muted = m;

  /// Every clip playing stops and gives false (juego.js: hush). A [play] still loading when stop is
  /// called gives false and never starts. Tones already made and the rain go on.
  @override
  Future<void> stop() async {
    _stopEpoch++;
    core.hush();
  }
}

/// A decoded dynamic buffer in `core.clips`: whose clip it is and the source that loaded it.
class _DynBuffer {
  _DynBuffer(this.id, this.source, this.version);
  final String id;
  final Object source;
  final int version;
}

class _Loaded {
  _Loaded(this.key, this.clip);
  final String key;
  final GraphClip clip;
}
