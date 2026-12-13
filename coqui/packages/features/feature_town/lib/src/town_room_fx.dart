import 'dart:math' as math;
import 'dart:typed_data';

import 'package:feature_town/src/rooms/town_light.dart';
import 'package:feature_town/src/town_sprite.dart';
import 'package:feature_town/src/town_sprite_scaler.dart';

/// Pure sprite utilities: kid scaling, smooth cropping/resampling, and
/// time-of-day lighting tinting.
abstract final class TownRoomFx {
  /// Children are baked 60 px tall like the adults; in a room they are drawn at this scale.
  static const double kidScale = .8;

  static const Set<String> _kidBodies = {'body_child', 'body_toddler'};

  /// Whether [bodyId] is a child's body.
  static bool isKidBody(String bodyId) =>
      _kidBodies.contains(bodyId) || bodyId.startsWith('body_kid_');

  static final Map<String, Sprite> _kidCache = {};

  static TownPixels? _cropOpaque(Sprite cell) {
    var x0 = cell.w, y0 = cell.h, x1 = -1, y1 = -1;
    for (var y = 0; y < cell.h; y++) {
      final row = y * cell.w;
      for (var x = 0; x < cell.w; x++) {
        if ((cell.px[row + x] >>> 24) == 0) continue;
        x0 = math.min(x0, x);
        x1 = math.max(x1, x);
        y0 = math.min(y0, y);
        y1 = math.max(y1, y);
      }
    }
    if (x1 < 0) return null;
    final w = x1 - x0 + 1;
    final h = y1 - y0 + 1;
    final crop = Uint32List(w * h);
    for (var y = 0; y < h; y++) {
      final srcRow = (y0 + y) * cell.w + x0;
      final dstRow = y * w;
      for (var x = 0; x < w; x++) {
        crop[dstRow + x] = cell.px[srcRow + x];
      }
    }
    return TownPixels(w, h, crop);
  }

  /// Tight-crops the opaque bounding box of [cell] and scales by [factor] with
  /// [TownSpriteScaler.scale], placing feet flush on row `sprite.h - 1`.
  /// Cached by [key] and [cell] pixels, at most 400 figures.
  static Sprite scaleSprite(Sprite cell, String key, {required double factor}) {
    final k = '$key|$factor|${cell.w}x${cell.h}|${Object.hashAll(cell.px)}';
    final hit = _kidCache[k];
    if (hit != null) return hit;
    final cropped = _cropOpaque(cell);
    if (cropped == null) return cell;
    final tw = math.max(1, (cropped.w * factor).round());
    final th = math.max(1, (cropped.h * factor).round());
    final out = TownSpriteScaler.scale(cropped, tw, th);
    final s = Sprite(out.w, out.h, out.px);
    if (_kidCache.length > 400) _kidCache.clear();
    _kidCache[k] = s;
    return s;
  }

  /// Tight-crops the non-transparent bounding box of [cell] (feet flush on
  /// `sprite.h - 1`) and returns it untouched when `factor` is 1.0, or resampled
  /// cleanly with premultiplied-alpha [TownSpriteScaler.smoothScale] (no EPX,
  /// no dark outline). Cached up to 400 figures.
  static Sprite cropAndSmoothScale(
    Sprite cell,
    String key, {
    double factor = 1.0,
  }) {
    final k =
        'smooth|$key|$factor|${cell.w}x${cell.h}|${Object.hashAll(cell.px)}';
    final hit = _kidCache[k];
    if (hit != null) return hit;
    final cropped = _cropOpaque(cell);
    if (cropped == null) return cell;
    final TownPixels out;
    if ((factor - 1.0).abs() < 1e-3) {
      out = cropped;
    } else {
      final tw = math.max(1, (cropped.w * factor).round());
      final th = math.max(1, (cropped.h * factor).round());
      out = TownSpriteScaler.smoothScale(cropped, tw, th);
    }
    final s = Sprite(out.w, out.h, out.px);
    if (_kidCache.length > 400) _kidCache.clear();
    _kidCache[k] = s;
    return s;
  }

  /// A child sprite: the opaque bbox of [cell] scaled by [factor] with the
  /// scaler, feet at the bottom row. Cached by [key] and by the pixels of
  /// [cell], at most 400 figures.
  static Sprite kidSprite(
    Sprite cell,
    String key, {
    double factor = kidScale,
  }) => scaleSprite(cell, key, factor: factor);

  /// [s] with the light of the hour on every pixel.
  static Sprite lit(Sprite s, TownLight light) {
    final out = Uint32List(s.px.length);
    for (var i = 0; i < out.length; i++) {
      final c = s.px[i];
      out[i] = (c >> 24) == 0
          ? 0
          : light.apply(c) & 0x00FFFFFF | (c & 0xFF000000);
    }
    return Sprite(s.w, s.h, out);
  }
}
