import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:feature_town/src/town_sprite.dart'
    show Sprite, premultiplyRgbaBytes;
import 'package:flutter/foundation.dart' show ChangeNotifier, visibleForTesting;

final Expando<String> _spritePixelHashCache = Expando<String>(
  'townSpritePixelHash',
);

/// Deterministic FNV-1a 32-bit content key (`'${w}x${h}_<hex>'`) for [sprite].
///
/// Results are cached per [Sprite] instance via [Expando] so static sprites
/// resolve in O(1) without re-scanning pixels every frame.
String spritePixelHash(Sprite sprite) {
  final cached = _spritePixelHashCache[sprite];
  if (cached != null) return cached;
  final px = sprite.px;
  var h = 0x811c9dc5;
  h = ((h ^ sprite.w) * 0x01000193) & 0xFFFFFFFF;
  h = ((h ^ sprite.h) * 0x01000193) & 0xFFFFFFFF;
  for (var i = 0; i < px.length; i++) {
    h = ((h ^ px[i]) * 0x01000193) & 0xFFFFFFFF;
  }
  final token = '${sprite.w}x${sprite.h}_${h.toRadixString(16)}';
  _spritePixelHashCache[sprite] = token;
  return token;
}

typedef Town3dGpuPrewarmEntry = ({
  String key,
  int width,
  int height,
  Uint32List pixels,
  String? slotKey,
});

/// Bounded partitioned LRU cache of decoded GPU [ui.Image]s for 3D room
/// sprites and custom-authored UV textures.
class Town3dGpuImageCache extends ChangeNotifier {
  static const int maxActorEntries = 512;
  static const int maxStaticEntries = 512;
  static const int maxEntries = maxStaticEntries;

  final LinkedHashMap<String, ui.Image> _actorCache = LinkedHashMap();
  final LinkedHashMap<String, ui.Image> _staticCache = LinkedHashMap();
  final Map<String, ui.Image> _slotFallback = {};
  final Map<String, String> _slotFallbackKey = {};
  final Map<String, Future<void>> _inFlight = {};
  final Map<String, Set<String>> _inFlightSlots = {};
  final Map<String, bool> _inFlightIsActor = {};
  ({Object key, ui.Picture picture})? _background;
  int _missingImageReads = 0;
  int _debugSlotFallbackWrites = 0;
  bool _disposed = false;

  /// Number of GPU images currently cached across both buckets.
  int get cachedCount => _actorCache.length + _staticCache.length;

  @visibleForTesting
  int get actorCachedCount => _actorCache.length;

  @visibleForTesting
  int get staticCachedCount => _staticCache.length;

  @visibleForTesting
  bool hasFallbackForSlot(String slotKey) => _slotFallback.containsKey(slotKey);

  @visibleForTesting
  int get debugSlotFallbackWrites => _debugSlotFallbackWrites;

  static bool _isActorSlot(String? slotKey) =>
      slotKey != null &&
      (slotKey.startsWith('actor:') || slotKey.startsWith('map:'));

  static bool _isActorCacheKey(String key) =>
      key.startsWith('actor|') ||
      key.startsWith('player3d|') ||
      key.startsWith('npc3d|') ||
      key.startsWith('winguest|');

  /// Returns the cached [ui.Image] for [key] (refreshing LRU order), or kicks
  /// off an asynchronous `ui.decodeImageFromPixels` decode once per in-flight
  /// key. When [slotKey] is provided and a previous frame for that slot is
  /// cached, returns the fallback [ui.Image] so animated actors never flicker.
  ui.Image? imageFor(
    String key,
    int width,
    int height,
    Uint32List rgbaPixels, {
    String? slotKey,
  }) {
    if (!_disposed &&
        width > 0 &&
        height > 0 &&
        rgbaPixels.length >= width * height) {
      final isActor = _isActorSlot(slotKey);
      final hit = _takeAndRefresh(key, isActor: isActor);
      if (hit != null) {
        if (slotKey != null) _setSlotFallback(slotKey, key, hit);
        return hit;
      }
      if (slotKey != null) {
        (_inFlightSlots[key] ??= <String>{}).add(slotKey);
      }
      unawaited(_decode(key, width, height, rgbaPixels, isActor: isActor));
      final fallback = slotKey == null ? null : _slotFallback[slotKey];
      if (fallback != null) return fallback;
    }
    _missingImageReads++;
    return null;
  }

  ui.Image? _takeAndRefresh(String key, {required bool isActor}) {
    if (isActor) {
      final hit = _actorCache.remove(key);
      if (hit != null) {
        _actorCache[key] = hit;
        return hit;
      }
      final moved = _staticCache.remove(key);
      if (moved != null) {
        _insert(key, moved, isActor: true);
        return moved;
      }
      return null;
    }
    final hit = _staticCache.remove(key);
    if (hit != null) {
      _staticCache[key] = hit;
      return hit;
    }
    final actorHit = _actorCache.remove(key);
    if (actorHit != null) {
      _actorCache[key] = actorHit;
      return actorHit;
    }
    return null;
  }

  void _setSlotFallback(String slotKey, String key, ui.Image image) {
    if (_slotFallbackKey[slotKey] == key &&
        _slotFallback.containsKey(slotKey)) {
      return;
    }
    final prev = _slotFallback[slotKey];
    if (prev != null && prev.isCloneOf(image)) {
      _slotFallbackKey[slotKey] = key;
      return;
    }
    _slotFallback[slotKey] = image.clone();
    _slotFallbackKey[slotKey] = key;
    _debugSlotFallbackWrites++;
    prev?.dispose();
  }

  Future<void> _decode(
    String key,
    int width,
    int height,
    Uint32List pixels, {
    required bool isActor,
  }) {
    if (isActor) _inFlightIsActor[key] = true;
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final completer = Completer<void>();
    _inFlight[key] = completer.future;
    final bytes = premultiplyRgbaBytes(pixels, width, height);
    ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, (
      ui.Image img,
    ) {
      _inFlight.remove(key);
      final waitingSlots = _inFlightSlots.remove(key);
      final targetActor = (_inFlightIsActor.remove(key) ?? false) || isActor;
      if (_disposed) {
        img.dispose();
      } else {
        _insert(key, img, isActor: targetActor);
        if (waitingSlots != null) {
          for (final slot in waitingSlots) {
            _setSlotFallback(slot, key, img);
          }
        }
        notifyListeners();
      }
      completer.complete();
    });
    return completer.future;
  }

  @visibleForTesting
  ui.Picture? get cachedBackground => _background?.picture;

  /// Replays the room background or records it in picture coordinates.
  /// A recording that missed an async texture is only used for this paint.
  void paintBackground(
    ui.Canvas canvas,
    Object key,
    void Function(ui.Canvas canvas) paint,
  ) {
    final previous = _background;
    if (previous != null && previous.key == key) {
      canvas.drawPicture(previous.picture);
      return;
    }
    _background = null;
    previous?.picture.dispose();
    final recorder = ui.PictureRecorder();
    final recordingCanvas = ui.Canvas(recorder);
    final missingBefore = _missingImageReads;
    try {
      paint(recordingCanvas);
      final picture = recorder.endRecording();
      if (_disposed || _missingImageReads != missingBefore) {
        try {
          canvas.drawPicture(picture);
        } finally {
          picture.dispose();
        }
      } else {
        _background = (key: key, picture: picture);
        canvas.drawPicture(picture);
      }
    } finally {
      if (recorder.isRecording) recorder.endRecording().dispose();
    }
  }

  void _insert(String key, ui.Image img, {required bool isActor}) {
    final prevActor = _actorCache.remove(key);
    if (prevActor != null && !identical(prevActor, img)) prevActor.dispose();
    final prevStatic = _staticCache.remove(key);
    if (prevStatic != null && !identical(prevStatic, img)) prevStatic.dispose();
    final bucket = isActor ? _actorCache : _staticCache;
    final limit = isActor ? maxActorEntries : maxStaticEntries;
    bucket[key] = img;
    while (bucket.length > limit) {
      final oldestKey = bucket.keys.first;
      final evicted = bucket.remove(oldestKey);
      evicted?.dispose();
    }
  }

  /// Synchronously awaits GPU decoding for all [entries] (for deterministic tests
  /// and headless test rasterization).
  Future<void> prewarm(
    Iterable<({String key, int width, int height, Uint32List pixels})>
    entries, {
    String? slotKey,
    Map<String, String>? slotKeys,
  }) => prewarmSlots([
    for (final entry in entries)
      (
        key: entry.key,
        width: entry.width,
        height: entry.height,
        pixels: entry.pixels,
        slotKey: slotKeys?[entry.key] ?? slotKey,
      ),
  ]);

  /// Synchronously awaits GPU decoding for [entries] with optional per-entry
  /// [slotKey]s.
  Future<void> prewarmSlots(
    Iterable<
      ({String key, int width, int height, Uint32List pixels, String? slotKey})
    >
    entries,
  ) async {
    final pending = <Future<void>>[];
    final seen = <String>{};
    for (final entry in entries) {
      if (_disposed ||
          entry.width <= 0 ||
          entry.height <= 0 ||
          entry.pixels.length < entry.width * entry.height) {
        continue;
      }
      final isActor =
          _isActorSlot(entry.slotKey) || _isActorCacheKey(entry.key);
      final hit = _takeAndRefresh(entry.key, isActor: isActor);
      if (hit != null) {
        if (entry.slotKey != null) {
          _setSlotFallback(entry.slotKey!, entry.key, hit);
        }
        continue;
      }
      if (entry.slotKey != null) {
        (_inFlightSlots[entry.key] ??= <String>{}).add(entry.slotKey!);
      }
      if (!seen.add(entry.key)) continue;
      pending.add(
        _decode(
          entry.key,
          entry.width,
          entry.height,
          entry.pixels,
          isActor: isActor,
        ),
      );
    }
    await Future.wait(pending);
  }

  @override
  void dispose() {
    _disposed = true;
    _background?.picture.dispose();
    _background = null;
    for (final img in _actorCache.values) {
      img.dispose();
    }
    _actorCache.clear();
    for (final img in _staticCache.values) {
      img.dispose();
    }
    _staticCache.clear();
    for (final img in _slotFallback.values) {
      img.dispose();
    }
    _slotFallback.clear();
    _slotFallbackKey.clear();
    _inFlight.clear();
    _inFlightSlots.clear();
    _inFlightIsActor.clear();
    super.dispose();
  }
}
