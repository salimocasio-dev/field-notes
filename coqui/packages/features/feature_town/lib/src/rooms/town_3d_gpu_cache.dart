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

/// Bounded LRU cache of decoded GPU [ui.Image]s for 3D room sprites and
/// custom-authored UV textures.
class Town3dGpuImageCache extends ChangeNotifier {
  static const int maxEntries = 320;

  final LinkedHashMap<String, ui.Image> _cache = LinkedHashMap();
  final Map<String, Future<void>> _inFlight = {};
  ({Object key, ui.Picture picture})? _background;
  int _missingImageReads = 0;
  bool _disposed = false;

  /// Number of GPU images currently cached.
  int get cachedCount => _cache.length;

  /// Returns the cached [ui.Image] for [key] (refreshing LRU order), or kicks
  /// off an asynchronous `ui.decodeImageFromPixels` decode once per in-flight
  /// key and returns `null` until ready.
  ui.Image? imageFor(String key, int width, int height, Uint32List rgbaPixels) {
    if (!_disposed &&
        width > 0 &&
        height > 0 &&
        rgbaPixels.length >= width * height) {
      final hit = _takeAndRefresh(key);
      if (hit != null) return hit;
      unawaited(_decode(key, width, height, rgbaPixels));
    }
    _missingImageReads++;
    return null;
  }

  ui.Image? _takeAndRefresh(String key) {
    final hit = _cache.remove(key);
    if (hit != null) _cache[key] = hit;
    return hit;
  }

  Future<void> _decode(String key, int width, int height, Uint32List pixels) {
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final completer = Completer<void>();
    _inFlight[key] = completer.future;
    final bytes = premultiplyRgbaBytes(pixels, width, height);
    ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, (
      ui.Image img,
    ) {
      _inFlight.remove(key);
      if (_disposed) {
        img.dispose();
      } else {
        _insert(key, img);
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

  void _insert(String key, ui.Image img) {
    final prev = _cache.remove(key);
    prev?.dispose();
    _cache[key] = img;
    while (_cache.length > maxEntries) {
      final oldestKey = _cache.keys.first;
      final evicted = _cache.remove(oldestKey);
      evicted?.dispose();
    }
  }

  /// Synchronously awaits GPU decoding for all [entries] (for deterministic tests
  /// and headless test rasterization).
  Future<void> prewarm(
    Iterable<({String key, int width, int height, Uint32List pixels})> entries,
  ) async {
    final pending = <Future<void>>[];
    final seen = <String>{};
    for (final entry in entries) {
      if (_disposed ||
          entry.width <= 0 ||
          entry.height <= 0 ||
          entry.pixels.length < entry.width * entry.height ||
          !seen.add(entry.key)) {
        continue;
      }
      if (_takeAndRefresh(entry.key) != null) continue;
      pending.add(_decode(entry.key, entry.width, entry.height, entry.pixels));
    }
    await Future.wait(pending);
  }

  @override
  void dispose() {
    _disposed = true;
    _background?.picture.dispose();
    _background = null;
    for (final img in _cache.values) {
      img.dispose();
    }
    _cache.clear();
    _inFlight.clear();
    super.dispose();
  }
}
