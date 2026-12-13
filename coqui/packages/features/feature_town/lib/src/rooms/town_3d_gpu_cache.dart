import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:feature_town/src/town_sprite.dart' show Sprite;
import 'package:flutter/foundation.dart' show ChangeNotifier;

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
  final Set<String> _inFlight = {};
  bool _disposed = false;

  /// Number of GPU images currently cached.
  int get cachedCount => _cache.length;

  /// Returns the cached [ui.Image] for [key] (refreshing LRU order), or kicks
  /// off an asynchronous `ui.decodeImageFromPixels` decode once per in-flight
  /// key and returns `null` until ready.
  ui.Image? imageFor(String key, int width, int height, Uint32List rgbaPixels) {
    if (_disposed ||
        width <= 0 ||
        height <= 0 ||
        rgbaPixels.length < width * height) {
      return null;
    }
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    if (_inFlight.contains(key)) return null;
    _inFlight.add(key);

    final bytes = Uint8List.fromList(
      Uint8List.view(
        rgbaPixels.buffer,
        rgbaPixels.offsetInBytes,
        width * height * 4,
      ),
    );
    ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, (
      ui.Image img,
    ) {
      _inFlight.remove(key);
      if (_disposed) {
        img.dispose();
        return;
      }
      _insert(key, img);
      notifyListeners();
    });
    return null;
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
    for (final entry in entries) {
      if (_disposed ||
          entry.width <= 0 ||
          entry.height <= 0 ||
          entry.pixels.length < entry.width * entry.height) {
        continue;
      }
      final hit = _cache.remove(entry.key);
      if (hit != null) {
        _cache[entry.key] = hit;
        continue;
      }
      final bytes = Uint8List.fromList(
        Uint8List.view(
          entry.pixels.buffer,
          entry.pixels.offsetInBytes,
          entry.width * entry.height * 4,
        ),
      );
      final completer = Completer<void>();
      ui.decodeImageFromPixels(
        bytes,
        entry.width,
        entry.height,
        ui.PixelFormat.rgba8888,
        (ui.Image img) {
          if (_disposed) {
            img.dispose();
          } else {
            _insert(entry.key, img);
          }
          if (!completer.isCompleted) completer.complete();
        },
      );
      pending.add(completer.future);
    }
    if (pending.isNotEmpty) {
      await Future.wait(pending);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final img in _cache.values) {
      img.dispose();
    }
    _cache.clear();
    _inFlight.clear();
    super.dispose();
  }
}
