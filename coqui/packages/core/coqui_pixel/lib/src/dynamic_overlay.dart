import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/src/pp_engine.dart';
import 'package:coqui_pixel/src/sprite.dart';
import 'package:coqui_pixel/src/sprite_blit.dart';

/// Render pass at which a [DynamicOverlayLayer] composites onto the engine buffer.
enum OverlayPass { underSprites, overSprites }

/// A dynamic per-tick visual overlay that composites onto a [PpEngine] without re-baking the set.
sealed class DynamicOverlayLayer {
  const DynamicOverlayLayer({
    required this.id,
    required this.stateFlag,
    this.activeWhenTrue = true,
    this.pass = OverlayPass.underSprites,
    this.zOrder = 0,
  });

  final String id;
  final String stateFlag;
  final bool activeWhenTrue;
  final OverlayPass pass;
  final int zOrder;

  /// Composites this overlay directly onto [engine].
  void applyTo(PpEngine engine);
}

/// Blits a pre-baked [Sprite] at picture coordinates `([x], [y])` when its flag matches.
final class SpriteOverlayLayer extends DynamicOverlayLayer {
  const SpriteOverlayLayer({
    required super.id,
    required super.stateFlag,
    required this.sprite,
    required this.x,
    required this.y,
    this.alpha = 255,
    this.depth,
    this.flipX = false,
    super.activeWhenTrue = true,
    super.pass = OverlayPass.underSprites,
    super.zOrder = 0,
  });

  /// Creates a [SpriteOverlayLayer] positioned from a contract [TownOverlaySpec].
  factory SpriteOverlayLayer.fromSpec(
    TownOverlaySpec spec, {
    required Sprite sprite,
    int offsetX = 0,
    int offsetY = 0,
    int alpha = 255,
    double? depth,
    bool flipX = false,
    bool activeWhenTrue = true,
    OverlayPass pass = OverlayPass.underSprites,
    int zOrder = 0,
  }) => SpriteOverlayLayer(
    id: spec.id,
    stateFlag: spec.stateFlag,
    sprite: sprite,
    x: (spec.x + 0.5).floor() + offsetX,
    y: (spec.y + 0.5).floor() + offsetY,
    alpha: alpha,
    depth: depth,
    flipX: flipX,
    activeWhenTrue: activeWhenTrue,
    pass: pass,
    zOrder: zOrder,
  );

  final Sprite sprite;
  final int x;
  final int y;
  final int alpha;
  final double? depth;
  final bool flipX;

  @override
  void applyTo(PpEngine engine) {
    blitSpriteToEngine(
      engine,
      sprite,
      x,
      y,
      alpha: alpha,
      depth: depth,
      flipX: flipX,
    );
  }
}

/// Applies a rectangular colour tint or a radial Bayer-dithered light pool in place on [PpEngine.pix].
final class TintOverlayLayer extends DynamicOverlayLayer {
  /// Rectangular (or full-frame when [w] or [h] is null) integer colour tint.
  TintOverlayLayer.rect({
    required super.id,
    required super.stateFlag,
    this.x = 0,
    this.y = 0,
    this.w,
    this.h,
    double rMul = 1.0,
    double gMul = 1.0,
    double bMul = 1.0,
    int rAdd = 0,
    int gAdd = 0,
    int bAdd = 0,
    super.activeWhenTrue = true,
    super.pass = OverlayPass.overSprites,
    super.zOrder = 0,
  }) : isRadial = false,
       cx = 0.0,
       cy = 0.0,
       radius = 0.0,
       dither = false,
       rMulFp = _toMulFp(rMul),
       gMulFp = _toMulFp(gMul),
       bMulFp = _toMulFp(bMul),
       rAdd = rAdd.clamp(-255, 255),
       gAdd = gAdd.clamp(-255, 255),
       bAdd = bAdd.clamp(-255, 255),
       _rmLevels = null,
       _gmLevels = null,
       _bmLevels = null,
       _raLevels = null,
       _gaLevels = null,
       _baLevels = null;

  /// Radial lamp/light pool centered at `([cx], [cy])` with [radius] and optional 4x4 Bayer dithering.
  TintOverlayLayer.radialLight({
    required super.id,
    required super.stateFlag,
    required this.cx,
    required this.cy,
    required this.radius,
    double rMul = 1.0,
    double gMul = 1.0,
    double bMul = 1.0,
    int rAdd = 0,
    int gAdd = 0,
    int bAdd = 0,
    this.dither = true,
    super.activeWhenTrue = true,
    super.pass = OverlayPass.overSprites,
    super.zOrder = 0,
  }) : isRadial = true,
       x = 0,
       y = 0,
       w = null,
       h = null,
       rMulFp = _toMulFp(rMul),
       gMulFp = _toMulFp(gMul),
       bMulFp = _toMulFp(bMul),
       rAdd = rAdd.clamp(-255, 255),
       gAdd = gAdd.clamp(-255, 255),
       bAdd = bAdd.clamp(-255, 255),
       _rmLevels = _buildMulLevels(_toMulFp(rMul)),
       _gmLevels = _buildMulLevels(_toMulFp(gMul)),
       _bmLevels = _buildMulLevels(_toMulFp(bMul)),
       _raLevels = _buildAddLevels(rAdd.clamp(-255, 255)),
       _gaLevels = _buildAddLevels(gAdd.clamp(-255, 255)),
       _baLevels = _buildAddLevels(bAdd.clamp(-255, 255));

  /// Creates a [TintOverlayLayer] from a contract [TownOverlaySpec] (radial when [radius] is non-null, else rect).
  factory TintOverlayLayer.fromSpec(
    TownOverlaySpec spec, {
    double? radius,
    int? w,
    int? h,
    double rMul = 1.0,
    double gMul = 1.0,
    double bMul = 1.0,
    int rAdd = 0,
    int gAdd = 0,
    int bAdd = 0,
    bool dither = true,
    bool activeWhenTrue = true,
    OverlayPass pass = OverlayPass.overSprites,
    int zOrder = 0,
  }) {
    if (radius != null) {
      return TintOverlayLayer.radialLight(
        id: spec.id,
        stateFlag: spec.stateFlag,
        cx: spec.x,
        cy: spec.y,
        radius: radius,
        rMul: rMul,
        gMul: gMul,
        bMul: bMul,
        rAdd: rAdd,
        gAdd: gAdd,
        bAdd: bAdd,
        dither: dither,
        activeWhenTrue: activeWhenTrue,
        pass: pass,
        zOrder: zOrder,
      );
    }
    return TintOverlayLayer.rect(
      id: spec.id,
      stateFlag: spec.stateFlag,
      x: (spec.x + 0.5).floor(),
      y: (spec.y + 0.5).floor(),
      w: w,
      h: h,
      rMul: rMul,
      gMul: gMul,
      bMul: bMul,
      rAdd: rAdd,
      gAdd: gAdd,
      bAdd: bAdd,
      activeWhenTrue: activeWhenTrue,
      pass: pass,
      zOrder: zOrder,
    );
  }

  static int _toMulFp(double mul) => (mul * 256).round().clamp(0, 1024);

  static Int32List _buildMulLevels(int mulFp) => Int32List.fromList([
    256,
    256 + ((mulFp - 256) ~/ 4),
    256 + ((mulFp - 256) ~/ 2),
    256 + (((mulFp - 256) * 3) ~/ 4),
    mulFp,
  ]);

  static Int32List _buildAddLevels(int add) =>
      Int32List.fromList([0, add ~/ 4, add ~/ 2, (add * 3) ~/ 4, add]);

  final bool isRadial;
  final int x;
  final int y;
  final int? w;
  final int? h;
  final double cx;
  final double cy;
  final double radius;
  final bool dither;
  final int rMulFp;
  final int gMulFp;
  final int bMulFp;
  final int rAdd;
  final int gAdd;
  final int bAdd;
  final Int32List? _rmLevels;
  final Int32List? _gmLevels;
  final Int32List? _bmLevels;
  final Int32List? _raLevels;
  final Int32List? _gaLevels;
  final Int32List? _baLevels;

  @override
  void applyTo(PpEngine engine) {
    if (rMulFp == 256 &&
        gMulFp == 256 &&
        bMulFp == 256 &&
        rAdd == 0 &&
        gAdd == 0 &&
        bAdd == 0) {
      return;
    }
    if (isRadial) {
      _applyRadial(engine);
    } else {
      _applyRect(engine);
    }
  }

  void _applyRect(PpEngine engine) {
    final ew = engine.W;
    final eh = engine.H;
    final full = w == null || h == null;
    final x0 = full ? 0 : math.max(0, x);
    final y0 = full ? 0 : math.max(0, y);
    final x1 = full ? ew : math.min(ew, x + w!);
    final y1 = full ? eh : math.min(eh, y + h!);
    if (x0 >= x1 || y0 >= y1) return;

    final pix = engine.pix;
    final rm = rMulFp;
    final gm = gMulFp;
    final bm = bMulFp;
    final ra = rAdd;
    final ga = gAdd;
    final ba = bAdd;

    for (var iy = y0; iy < y1; iy++) {
      final row = iy * ew;
      for (var ix = x0; ix < x1; ix++) {
        final i = row + ix;
        final c = pix[i];
        final ca = c & 0xFF000000;
        if (ca == 0) continue;
        final r = (((c & 0xFF) * rm) >> 8) + ra;
        final g = ((((c >> 8) & 0xFF) * gm) >> 8) + ga;
        final b = ((((c >> 16) & 0xFF) * bm) >> 8) + ba;
        final cr = r < 0 ? 0 : (r > 255 ? 255 : r);
        final cg = g < 0 ? 0 : (g > 255 ? 255 : g);
        final cb = b < 0 ? 0 : (b > 255 ? 255 : b);
        pix[i] = (ca | (cb << 16) | (cg << 8) | cr) & 0xFFFFFFFF;
      }
    }
  }

  void _applyRadial(PpEngine engine) {
    if (radius <= 0) return;
    final ew = engine.W;
    final eh = engine.H;
    final x0 = math.max(0, (cx - radius).floor());
    final x1 = math.min(ew - 1, (cx + radius).ceil());
    final y0 = math.max(0, (cy - radius).floor());
    final y1 = math.min(eh - 1, (cy + radius).ceil());
    if (x0 > x1 || y0 > y1) return;

    final rSq = radius * radius;
    final invRadius = 1.0 / radius;
    final pix = engine.pix;
    final bayer = engine.BAYER;

    if (dither) {
      final rmLevels = _rmLevels!;
      final gmLevels = _gmLevels!;
      final bmLevels = _bmLevels!;
      final raLevels = _raLevels!;
      final gaLevels = _gaLevels!;
      final baLevels = _baLevels!;
      for (var iy = y0; iy <= y1; iy++) {
        final dy = iy + 0.5 - cy;
        final dySq = dy * dy;
        final row = iy * ew;
        final bRow = (iy & 3) * 4;
        for (var ix = x0; ix <= x1; ix++) {
          final dx = ix + 0.5 - cx;
          final distSq = dx * dx + dySq;
          if (distSq >= rSq) continue;

          final t = 1.0 - math.sqrt(distSq) * invRadius;
          final q = (t * 4.5 + (bayer[bRow + (ix & 3)] - 0.5) * 0.8)
              .floor()
              .clamp(0, 4);
          if (q == 0) continue;

          final i = row + ix;
          final c = pix[i];
          final ca = c & 0xFF000000;
          if (ca == 0) continue;

          final r = (((c & 0xFF) * rmLevels[q]) >> 8) + raLevels[q];
          final g = ((((c >> 8) & 0xFF) * gmLevels[q]) >> 8) + gaLevels[q];
          final b = ((((c >> 16) & 0xFF) * bmLevels[q]) >> 8) + baLevels[q];
          final cr = r < 0 ? 0 : (r > 255 ? 255 : r);
          final cg = g < 0 ? 0 : (g > 255 ? 255 : g);
          final cb = b < 0 ? 0 : (b > 255 ? 255 : b);
          pix[i] = (ca | (cb << 16) | (cg << 8) | cr) & 0xFFFFFFFF;
        }
      }
      return;
    }

    final rmDelta = rMulFp - 256;
    final gmDelta = gMulFp - 256;
    final bmDelta = bMulFp - 256;

    for (var iy = y0; iy <= y1; iy++) {
      final dy = iy + 0.5 - cy;
      final dySq = dy * dy;
      final row = iy * ew;
      for (var ix = x0; ix <= x1; ix++) {
        final dx = ix + 0.5 - cx;
        final distSq = dx * dx + dySq;
        if (distSq >= rSq) continue;

        final t = 1.0 - math.sqrt(distSq) * invRadius;
        final k = (t * 256.0 + 0.5).floor().clamp(0, 256);
        if (k == 0) continue;

        final i = row + ix;
        final c = pix[i];
        final ca = c & 0xFF000000;
        if (ca == 0) continue;

        final int rm, gm, bm, ra, ga, ba;
        if (k == 256) {
          rm = rMulFp;
          gm = gMulFp;
          bm = bMulFp;
          ra = rAdd;
          ga = gAdd;
          ba = bAdd;
        } else {
          rm = 256 + ((rmDelta * k) >> 8);
          gm = 256 + ((gmDelta * k) >> 8);
          bm = 256 + ((bmDelta * k) >> 8);
          ra = (rAdd * k) ~/ 256;
          ga = (gAdd * k) ~/ 256;
          ba = (bAdd * k) ~/ 256;
        }

        final r = (((c & 0xFF) * rm) >> 8) + ra;
        final g = ((((c >> 8) & 0xFF) * gm) >> 8) + ga;
        final b = ((((c >> 16) & 0xFF) * bm) >> 8) + ba;
        final cr = r < 0 ? 0 : (r > 255 ? 255 : r);
        final cg = g < 0 ? 0 : (g > 255 ? 255 : g);
        final cb = b < 0 ? 0 : (b > 255 ? 255 : b);
        pix[i] = (ca | (cb << 16) | (cg << 8) | cr) & 0xFFFFFFFF;
      }
    }
  }
}

/// Manages a deterministic `(zOrder, insertionIndex)`-ordered set of [DynamicOverlayLayer]s.
class DynamicOverlaySet {
  DynamicOverlaySet([Iterable<DynamicOverlayLayer>? initialLayers]) {
    if (initialLayers != null) {
      addAll(initialLayers);
    }
  }

  final List<({DynamicOverlayLayer layer, int order})> _entries = [];
  List<DynamicOverlayLayer> _ordered = const [];
  int _nextOrder = 0;

  /// All registered layers in deterministic `(zOrder, insertionIndex)` order.
  List<DynamicOverlayLayer> get layers => _ordered;

  /// Adds [layer] and maintains deterministic `(zOrder, insertionIndex)` order.
  void add(DynamicOverlayLayer layer) {
    _entries.add((layer: layer, order: _nextOrder++));
    _rebuildOrder();
  }

  /// Adds all [layers] and maintains deterministic `(zOrder, insertionIndex)` order.
  void addAll(Iterable<DynamicOverlayLayer> layers) {
    var added = false;
    for (final layer in layers) {
      _entries.add((layer: layer, order: _nextOrder++));
      added = true;
    }
    if (added) {
      _rebuildOrder();
    }
  }

  /// Removes every layer whose `id` equals [id]. Returns whether any layer was removed.
  bool removeById(String id) {
    final before = _entries.length;
    _entries.removeWhere((e) => e.layer.id == id);
    if (_entries.length == before) return false;
    _rebuildOrder();
    return true;
  }

  /// Removes all layers from this set.
  void clear() {
    _entries.clear();
    _ordered = const [];
  }

  void _rebuildOrder() {
    _entries.sort((a, b) {
      final byZ = a.layer.zOrder.compareTo(b.layer.zOrder);
      return byZ != 0 ? byZ : a.order.compareTo(b.order);
    });
    _ordered = UnmodifiableListView([for (final e in _entries) e.layer]);
  }

  /// Whether [layer] is active given the current [activeFlags].
  bool isLayerActive(DynamicOverlayLayer layer, Set<String> activeFlags) =>
      layer.stateFlag.isEmpty
      ? layer.activeWhenTrue
      : activeFlags.contains(layer.stateFlag) == layer.activeWhenTrue;

  /// Composites all active layers (optionally filtered to [pass]) onto [engine].
  void composite(
    PpEngine engine, {
    required Set<String> activeFlags,
    OverlayPass? pass,
  }) {
    for (var i = 0; i < _ordered.length; i++) {
      final layer = _ordered[i];
      if (pass != null && layer.pass != pass) continue;
      if (isLayerActive(layer, activeFlags)) {
        layer.applyTo(engine);
      }
    }
  }
}
