import 'package:feature_town/src/rooms/town_room_3d.dart';

/// Single-slot dynamic draw-op cache for `Town3dSpecRoomScene` pre/post hooks.
final class Town3dDynamicOpsCache {
  Town3dCornerBake? _bake;
  Set<String> _flags = const {};
  Map<String, String> _propStates = const {};
  String? _guestKey;
  int _animTick = -1;
  double _animTime = -1.0;
  bool _dependsOnTime = false;
  List<Town3dDrawOp>? _ops;

  bool get dependsOnTime => _dependsOnTime;

  /// Returns cached ops if all inputs match (ignoring tick/time when the last
  /// evaluation did not read `e.animTime`), otherwise `null`.
  List<Town3dDrawOp>? hit({
    required Town3dCornerBake bake,
    required Set<String> activeFlags,
    required Map<String, String> propStates,
    required String? guestKey,
    required int animTick,
    required double animTime,
  }) {
    final ops = _ops;
    if (ops == null || !identical(_bake, bake) || _guestKey != guestKey) {
      return null;
    }
    if (_dependsOnTime && (_animTick != animTick || _animTime != animTime)) {
      return null;
    }
    if (_flags.length != activeFlags.length ||
        !_flags.containsAll(activeFlags)) {
      return null;
    }
    if (_propStates.length != propStates.length) return null;
    for (final entry in propStates.entries) {
      if (_propStates[entry.key] != entry.value) return null;
    }
    return ops;
  }

  /// Returns cached ops if unchanged, else runs [build] on a fresh engine,
  /// caches the unmodifiable result, and returns it.
  List<Town3dDrawOp> resolve({
    required Town3dCornerBake bake,
    required Set<String> activeFlags,
    required Map<String, String> propStates,
    required String? guestKey,
    required int animTick,
    required double animTime,
    required void Function(Town3dCanvasEngine e) build,
  }) {
    final cached = hit(
      bake: bake,
      activeFlags: activeFlags,
      propStates: propStates,
      guestKey: guestKey,
      animTick: animTick,
      animTime: animTime,
    );
    if (cached != null) return cached;
    final temp = Town3dCanvasEngine(bake.projection, rawAnimTime: animTime);
    build(temp);
    return store(
      bake: bake,
      activeFlags: activeFlags,
      propStates: propStates,
      guestKey: guestKey,
      animTick: animTick,
      animTime: animTime,
      dependsOnTime: temp.usedAnimTime,
      ops: List<Town3dDrawOp>.unmodifiable(temp.ops),
    );
  }

  /// Stores [ops] and returns the same unmodifiable list.
  List<Town3dDrawOp> store({
    required Town3dCornerBake bake,
    required Set<String> activeFlags,
    required Map<String, String> propStates,
    required String? guestKey,
    required int animTick,
    required double animTime,
    required bool dependsOnTime,
    required List<Town3dDrawOp> ops,
  }) {
    _bake = bake;
    _flags = Set<String>.of(activeFlags);
    _propStates = Map<String, String>.of(propStates);
    _guestKey = guestKey;
    _animTick = animTick;
    _animTime = animTime;
    _dependsOnTime = dependsOnTime;
    _ops = ops;
    return ops;
  }
}

/// Frame-level O(1) cache for topologically merged interior draw ops.
final class Town3dSortedInteriorCache {
  Town3dCornerBake? _bake;
  List<Town3dDrawOp>? _pre;
  List<Town3dDrawOp>? _post;
  List<Town3dSpriteOp> _actors = const [];
  List<Town3dDrawOp>? _sorted;

  /// Returns the cached sorted interior op list if [bake], [scenePreOps],
  /// [dynamicPostOps], and [actorOps] are unchanged; otherwise merges
  /// dynamically in `O(N * K + K^2)` and caches the result.
  List<Town3dDrawOp> resolve({
    required Town3dCornerBake bake,
    required List<Town3dDrawOp> scenePreOps,
    required List<Town3dSpriteOp> actorOps,
    required List<Town3dDrawOp> dynamicPostOps,
  }) {
    final cached = _sorted;
    if (cached != null &&
        identical(_bake, bake) &&
        identical(_pre, scenePreOps) &&
        identical(_post, dynamicPostOps) &&
        _actorsMatch(_actors, actorOps)) {
      return cached;
    }
    final dynamicInterior = <Town3dDrawOp>[
      for (final op in scenePreOps)
        if (op.layer != Town3dDrawLayer.shadow &&
            op.layer != Town3dDrawLayer.floor &&
            op.layer != Town3dDrawLayer.slab &&
            op.layer != Town3dDrawLayer.overlay)
          op,
      ...actorOps,
      for (final op in dynamicPostOps)
        if (op.layer != Town3dDrawLayer.overlay) op,
    ];
    final sorted = List<Town3dDrawOp>.unmodifiable(
      mergeDynamicOpsIntoSorted(bake.canvasScene.interior, dynamicInterior),
    );
    _bake = bake;
    _pre = scenePreOps;
    _post = dynamicPostOps;
    _actors = actorOps;
    _sorted = sorted;
    return sorted;
  }

  static bool _actorsMatch(
    List<Town3dSpriteOp> prev,
    List<Town3dSpriteOp> next,
  ) {
    if (prev.length != next.length) return false;
    for (var i = 0; i < prev.length; i++) {
      final a = prev[i];
      final b = next[i];
      if (a.sx != b.sx ||
          a.sy != b.sy ||
          a.sortDepth != b.sortDepth ||
          a.order != b.order ||
          a.sortAtFoot != b.sortAtFoot ||
          a.minCx != b.minCx ||
          a.maxCx != b.maxCx ||
          a.minCy != b.minCy ||
          a.maxCy != b.maxCy ||
          a.minZ != b.minZ ||
          a.maxZ != b.maxZ ||
          a.anchorX != b.anchorX ||
          a.anchorY != b.anchorY ||
          a.cacheKey != b.cacheKey ||
          a.slotKey != b.slotKey ||
          a.dstW != b.dstW ||
          a.dstH != b.dstH ||
          !identical(a.sprite, b.sprite)) {
        return false;
      }
    }
    return true;
  }
}
