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
/// one: its bytes are read and decoded as a whole clip under the same load rules. The catalog always
/// wins. Decoded dynamic clips are kept in RAM (`core.clips`) up to [maxDynamicBuffers], least recently
/// loaded or played first out; a source already playing finishes, and a later play reloads. Static clips
/// are never counted or evicted.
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

  /// Per [SoundCore]: the dynamic buffers in `core.clips`, key to the source that loaded it, least
  /// recent first. One structure for every player that shares the core, so the cap holds for all.
  static final Expando<Map<String, Object>> _shared = Expando();

  Map<String, Object> get _recent => _shared[core] ??= <String, Object>{};

  /// The key of dynamic clip [id] in `core.clips`: never a plain clip id, so a player with no source
  /// (or a catalog clip) can never see a dynamic buffer.
  String? _dynKey(String id) {
    final src = dynamicClips;
    return src == null ? null : '\u0000dyn:${identityHashCode(src)}:$id';
  }

  void _touchDynamic(String key) {
    final src = _recent.remove(key);
    if (src != null) _recent[key] = src;
  }

  void _publishDynamic(String key, Object source) {
    final recent = _recent
      ..remove(key)
      ..[key] = source;
    while (recent.length > maxDynamicBuffers) {
      final oldest = recent.keys.first;
      recent.remove(oldest);
      core.clips.remove(oldest);
    }
  }

  /// The key under which [id] is ready in `core.clips`: its plain id, or this player's dynamic key
  /// when the buffer there was loaded by this player's own source. Null when it is not ready.
  String? _readyKey(String id) {
    if (core.clips[id] != null) return id;
    if (clipInfo(id) != null) return null;
    final key = _dynKey(id);
    if (key != null &&
        core.clips[key] != null &&
        identical(_recent[key], dynamicClips)) {
      return key;
    }
    return null;
  }

  final Map<String, Future<GraphClip?>> _loading = {};

  /// The one load attempt of each clip that may still publish its buffer (see [load]).
  final Map<String, Object> _attempts = {};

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
  Future<GraphClip?> load(String clipId) {
    final ready = _readyKey(clipId);
    if (ready != null) {
      _touchDynamic(ready);
      return Future.value(core.clips[ready]);
    }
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
      if (info == null) {
        final source = dynamicClips;
        if (source == null) return null;
        final data = await source.readBytes(id);
        if (data == null) return null;
        final decoded = await core.ac().decodeAudioData(data);
        if (!identical(_attempts[id], attempt)) return null;
        final key = _dynKey(id)!;
        final clip = core.clips[key] = GraphClip(decoded, 0, decoded.duration);
        _publishDynamic(key, source);
        return clip;
      }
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

  /// Loads each clip once (see [load]) and gives back the ids that are not ready, in the order given and
  /// without duplicates: no [ClipInfo], a failed fetch, a failed decode. A clip already loaded is not
  /// reported. Never throws for a clip that fails.
  @override
  Future<List<String>> preload(Iterable<String> clipIds) async {
    final ids = {...clipIds}.toList();
    final loaded = await Future.wait([for (final id in ids) load(id)]);
    return [
      for (var i = 0; i < ids.length; i++)
        if (loaded[i] == null) ids[i],
    ];
  }

  @override
  Future<bool> play(String clipId, {Duration? limit, double rate = 1.0}) async {
    if (!rate.isFinite || rate <= 0) {
      throw ArgumentError.value(rate, 'rate', 'must be finite and positive');
    }
    final epoch = _stopEpoch;
    var key = _readyKey(clipId);
    if (key == null) {
      if (await load(clipId) == null) return false;
      if (epoch != _stopEpoch) return false;
      key = _readyKey(clipId);
      if (key == null) return false;
    } else {
      _touchDynamic(key);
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
