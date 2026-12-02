/// Gate #2 Town phone speed bench scene built on T2.1 primitives
/// (`TownRoomRuntime`, `DynamicOverlaySet`, `BakedSet`).
///
/// Uses the real El colmado inside (`mostrador`, `ColmadoDentro`) `SetScene`
/// bake, paired with bench-only fixture data (walkable floor polygon, sign
/// anchor, door sprite, and 4 stand-in walkers) rather than Town content.
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:app/src/town_bench_metrics.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle;

/// Runs the `colmado_dentro` (`mostrador`) benchmark scene at 14 fps without
/// mid-play set re-bakes, reusing its [display] pixel buffer, pre-baked actor
/// sprites, and fixed-length actor list across ticks.
class TownBenchRunner extends ChangeNotifier {
  TownBenchRunner({this.bundle, this.sceneLoader});

  /// Full baked engine width of `mostrador`.
  static const int sceneW = 240;

  /// Full baked engine height of `mostrador`.
  static const int sceneH = 216;

  /// Cropped visible display width (`dentro` window).
  static const int frameW = 196;

  /// Cropped visible display height (`dentro` window).
  static const int frameH = 216;

  /// Display camera window `[x, y, w, h]` into the 240×216 room buffer.
  static const List<int> cam = [21, 0, frameW, frameH];

  /// Inside lighting states pre-baked during map travel transition.
  static const List<String> prebakeStates = ['manana-shut-0', 'tarde-shut-0'];

  /// Cyclic dynamic overlay flags toggled every `toggleIntervalMs`.
  static const List<Set<String>> overlayFlagSchedule = [
    <String>{},
    {'door_open'},
    {'door_open', 'lamp_on'},
    {'lamp_on'},
  ];

  /// Bench-only fixture room layout for `colmado_dentro` Gate #2 testing
  /// (not Town content).
  static final TownRoomLayout roomLayout = TownRoomLayout(
    id: 'colmado_dentro',
    buildingId: 'colmado',
    level: CefrLevel.a2,
    sizeW: sceneW,
    sizeH: sceneH,
    walkablePolygon: const [
      (x: 42.0, y: 120.0),
      (x: 118.0, y: 140.0),
      (x: 162.0, y: 162.0),
      (x: 132.0, y: 192.0),
      (x: 56.0, y: 168.0),
      (x: 34.0, y: 138.0),
    ],
    signAnchors: const [
      TownSignAnchor(
        id: 'shop_sign',
        textKey: 'shop_sign',
        x: 100,
        y: 20,
        w: 92,
        h: 20,
      ),
    ],
    dynamicOverlays: const [
      TownOverlaySpec(
        id: 'street_door',
        kind: 'door',
        stateFlag: 'door_open',
        x: 24,
        y: 54,
      ),
      TownOverlaySpec(
        id: 'shop_lamp',
        kind: 'light',
        stateFlag: 'lamp_on',
        x: 132,
        y: 112,
      ),
    ],
  );

  static const List<List<TownPoint>> _actorLoops = [
    [
      (x: 50.0, y: 140.0),
      (x: 110.0, y: 148.0),
      (x: 142.0, y: 166.0),
      (x: 120.0, y: 182.0),
      (x: 66.0, y: 162.0),
    ],
    [
      (x: 140.0, y: 164.0),
      (x: 96.0, y: 146.0),
      (x: 54.0, y: 138.0),
      (x: 72.0, y: 164.0),
      (x: 124.0, y: 180.0),
    ],
    [
      (x: 62.0, y: 158.0),
      (x: 136.0, y: 168.0),
      (x: 108.0, y: 144.0),
      (x: 48.0, y: 134.0),
    ],
    [
      (x: 126.0, y: 178.0),
      (x: 84.0, y: 142.0),
      (x: 58.0, y: 154.0),
      (x: 146.0, y: 164.0),
    ],
  ];

  static const List<double> _actorSpeeds = [2.4, 2.8, 2.1, 3.1];

  final AssetBundle? bundle;
  final Future<SetScene> Function()? sceneLoader;

  /// Reused 196×216 RGBA output buffer read by `PixelView`.
  final Uint32List display = Uint32List(frameW * frameH);

  final Stopwatch _fallbackWatch = Stopwatch();
  SetScene? _scene;
  SetBakes? _bakes;
  BakedSet? _defaultBaked;
  TownRoomRuntime? _runtime;
  List<List<Sprite>>? _actorFrames;
  List<TownSpriteActor>? _actors;

  final List<TownPoint> _positions = List<TownPoint>.filled(4, (
    x: 0.0,
    y: 0.0,
  ));
  final List<int> _waypointIdx = List<int>.filled(4, 1);
  final List<bool> _flipX = List<bool>.filled(4, false);

  bool _initialized = false;
  bool _prebaked = false;
  int _prebakedKeyCount = 0;
  Set<String> _activeFlags = const <String>{};
  int _scheduleIndex = 0;
  int? _nextToggleAtMs;
  int _simTick = 0;

  /// Repaint trigger passed to `PixelView.repaint`.
  Listenable get repaint => this;

  /// Active dynamic overlay state flags.
  Set<String> get activeFlags => _activeFlags;

  /// Current actor positions in picture coordinates.
  List<TownPoint> get actorPositions => UnmodifiableListView(_positions);

  /// Number of `SetBakes` keys present after travel pre-bake.
  @visibleForTesting
  int get prebakedKeyCount => _prebakedKeyCount;

  /// Display-space rectangles for crisp Flutter `TownSignOverlay` rendering.
  List<TownDisplayRect> get signRects => _initialized && _runtime != null
      ? _runtime!.signRects(cam, frameW: frameW, frameH: frameH)
      : const [];

  int _defaultNowMicros() => (_fallbackWatch..start()).elapsedMicroseconds;

  static Future<SetScene> _loadDefaultScene(AssetBundle? bundle) async {
    await loadPlaceScenes('colmado');
    final loaded = await loadScene('mostrador', bundle: bundle);
    return loaded as SetScene;
  }

  DynamicOverlaySet _buildOverlays(PpEngine engine) {
    final doorSprite = _buildDoorOpenSprite(engine);
    return DynamicOverlaySet([
      SpriteOverlayLayer.fromSpec(
        roomLayout.dynamicOverlays[0],
        sprite: doorSprite,
        pass: OverlayPass.underSprites,
      ),
      TintOverlayLayer.fromSpec(
        roomLayout.dynamicOverlays[1],
        radius: 68,
        rMul: 1.15,
        gMul: 1.08,
        bMul: 0.90,
        rAdd: 14,
        gAdd: 9,
        bAdd: 0,
        pass: OverlayPass.overSprites,
      ),
    ]);
  }

  /// Loads `mostrador` and pre-builds sprites and dynamic overlays.
  Future<void> init() async {
    if (_initialized) return;
    final loader = sceneLoader;
    final scene = loader != null
        ? await loader()
        : await _loadDefaultScene(bundle);
    _scene = scene;
    final bakes = SetBakes(scene, still: false);
    final engine = bakes.engine;
    _actorFrames = _buildActorSprites(engine);
    _bakes = bakes;
    _runtime = TownRoomRuntime(
      layout: roomLayout,
      overlays: _buildOverlays(engine),
    );
    _resetActors();
    _initialized = true;
  }

  void _resetActors() {
    _simTick = 0;
    _scheduleIndex = 0;
    _activeFlags = overlayFlagSchedule[0];
    _nextToggleAtMs = null;
    for (var i = 0; i < 4; i++) {
      _positions[i] = _actorLoops[i][0];
      _waypointIdx[i] = 1;
      _flipX[i] = false;
    }
    _actors = List<TownSpriteActor>.generate(
      4,
      (i) => _makeActor(i, animPhase: 0),
      growable: false,
    );
  }

  TownSpriteActor _makeActor(int i, {required int animPhase}) {
    final pos = _positions[i];
    final bakes = _bakes!;
    final actorFrames = _actorFrames!;
    final g = bakes.engine.unproject(pos.x, pos.y);
    return TownSpriteActor(
      id: 'bench_actor_$i',
      sprite: actorFrames[i][(animPhase + i) & 1],
      x: pos.x,
      y: pos.y,
      flipX: _flipX[i],
      shadow: (x: g.x, y: g.y, z: 0.9, r: 0.42),
    );
  }

  /// Pre-bakes the room states during the map travel transition and records both
  /// cold first-bake and cached-restore timings in [recorder].
  void prebakeDuringTravel(
    TownBenchRecorder recorder, {
    int Function()? nowMicros,
  }) {
    assert(_initialized, 'Call init() before prebakeDuringTravel().');
    if (!_initialized || _scene == null) {
      throw StateError('Call init() before prebakeDuringTravel().');
    }
    if (_bakes == null || _bakes!.keys.isNotEmpty) {
      _bakes = SetBakes(_scene!);
      _runtime = TownRoomRuntime(
        layout: roomLayout,
        overlays: _buildOverlays(_bakes!.engine),
      );
    }
    final bakes = _bakes!;
    _prebaked = false;
    _defaultBaked = null;
    _prebakedKeyCount = 0;
    _resetActors();
    final clock = nowMicros ?? _defaultNowMicros;
    for (final key in prebakeStates) {
      final firstStart = clock();
      final baked = bakes.bakeKey(key);
      final firstEnd = clock();
      final measuredFirstMs = (firstEnd - firstStart) / 1000.0;
      final firstMs = measuredFirstMs > 0
          ? measuredFirstMs
          : (bakes.bakeMs[key] ?? 0.01);
      recorder.recordRoomBake(
        stateKey: key,
        durationMs: firstMs,
        isCached: false,
      );

      final cachedStart = clock();
      final cached = bakes.bakeKey(key);
      cached.restoreInto(bakes.engine);
      final cachedEnd = clock();
      final cachedMs = (cachedEnd - cachedStart) >= 0
          ? (cachedEnd - cachedStart) / 1000.0
          : 0.0;
      recorder.recordRoomBake(
        stateKey: key,
        durationMs: cachedMs,
        isCached: true,
      );

      if (key == prebakeStates.first) {
        _defaultBaked = baked;
      }
    }
    _defaultBaked?.restoreInto(bakes.engine);
    _prebakedKeyCount = bakes.keys.length;
    _prebaked = true;
  }

  /// Draws the initial room frame into [display] without incrementing play ticks.
  void renderInitialFrame() {
    assert(
      _prebaked,
      'Call prebakeDuringTravel() before renderInitialFrame().',
    );
    final bakes = _bakes;
    final defaultBaked = _defaultBaked;
    final runtime = _runtime;
    final actors = _actors;
    if (!_prebaked ||
        bakes == null ||
        defaultBaked == null ||
        runtime == null ||
        actors == null) {
      throw StateError(
        'Call prebakeDuringTravel() before renderInitialFrame().',
      );
    }
    runtime.renderTick(
      engine: bakes.engine,
      baked: defaultBaked,
      activeFlags: _activeFlags,
      actors: actors,
      cam: cam,
      display: display,
      frameW: frameW,
      frameH: frameH,
    );
  }

  /// Advances the 4 actors, toggles dynamic overlays on schedule, renders a
  /// frame into [display], records tick compute time, and notifies listeners.
  void stepTick({
    required int elapsedPlayMs,
    required int toggleIntervalMs,
    required TownBenchRecorder recorder,
    int Function()? nowMicros,
  }) {
    assert(_prebaked, 'Call prebakeDuringTravel() before stepTick().');
    final bakes = _bakes;
    final defaultBaked = _defaultBaked;
    final runtime = _runtime;
    final actors = _actors;
    if (!_prebaked ||
        bakes == null ||
        defaultBaked == null ||
        runtime == null ||
        actors == null) {
      throw StateError('Call prebakeDuringTravel() before stepTick().');
    }
    final clock = nowMicros ?? _defaultNowMicros;
    final startUs = clock();

    if (toggleIntervalMs > 0) {
      var nextToggle = _nextToggleAtMs ?? toggleIntervalMs;
      while (elapsedPlayMs >= nextToggle) {
        nextToggle += toggleIntervalMs;
        _scheduleIndex = (_scheduleIndex + 1) % overlayFlagSchedule.length;
        _activeFlags = overlayFlagSchedule[_scheduleIndex];
        recorder.recordOverlayToggle();
      }
      _nextToggleAtMs = nextToggle;
    }

    _simTick++;
    final animPhase = (_simTick ~/ 3) & 1;
    for (var i = 0; i < 4; i++) {
      final loop = _actorLoops[i];
      final targetIdx = _waypointIdx[i];
      final target = loop[targetIdx];
      final current = _positions[i];
      final next = runtime.moveTowards(current, target, _actorSpeeds[i]);
      final dx = next.x - current.x;
      if (dx.abs() > 0.05) {
        _flipX[i] = dx < 0;
      }
      _positions[i] = next;
      final remX = target.x - next.x;
      final remY = target.y - next.y;
      if (remX * remX + remY * remY < 0.25) {
        _waypointIdx[i] = (targetIdx + 1) % loop.length;
      }
      actors[i] = _makeActor(i, animPhase: animPhase);
    }

    final keysBefore = bakes.keys.length;
    runtime.renderTick(
      engine: bakes.engine,
      baked: defaultBaked,
      activeFlags: _activeFlags,
      actors: actors,
      cam: cam,
      display: display,
      frameW: frameW,
      frameH: frameH,
    );

    final endUs = clock();
    final tickMs = (endUs - startUs) > 0 ? (endUs - startUs) / 1000.0 : 0.0;
    if (bakes.keys.length > keysBefore ||
        bakes.keys.length > _prebakedKeyCount) {
      _prebakedKeyCount = bakes.keys.length;
      recorder.recordRoomBake(
        stateKey: 'unexpected_play_bake',
        durationMs: tickMs,
        isCached: false,
      );
    }
    recorder.recordTickCompute(tickMs);
    notifyListeners();
  }

  static Sprite _buildDoorOpenSprite(PpEngine engine) {
    final b = Buf(22, 54);
    final outline = engine.rgb(16, 24, 42);
    final frameWood = engine.rgb(122, 76, 44);
    final frameLight = engine.rgb(166, 114, 72);
    final streetGap = engine.rgb(42, 64, 92);
    final leafWood = engine.rgb(92, 56, 32);
    final handleGold = engine.rgb(236, 194, 84);

    b.rect(1, 1, 20, 52, frameWood);
    b.rect(2, 2, 18, 2, frameLight);
    b.rect(3, 4, 14, 48, streetGap);
    b.rect(14, 4, 5, 48, leafWood);
    b.rect(15, 26, 2, 4, handleGold);
    return b.outline(outline).done();
  }

  static List<List<Sprite>> _buildActorSprites(PpEngine engine) {
    final outline = engine.rgb(16, 24, 42);
    final pants = engine.rgb(44, 56, 78);
    final shoes = engine.rgb(28, 30, 38);
    final eye = engine.rgb(16, 24, 42);
    final specs = [
      (
        skin: engine.rgb(214, 166, 128),
        hair: engine.rgb(48, 32, 24),
        shirt: engine.rgb(220, 98, 72),
      ),
      (
        skin: engine.rgb(176, 122, 88),
        hair: engine.rgb(34, 28, 34),
        shirt: engine.rgb(74, 152, 214),
      ),
      (
        skin: engine.rgb(232, 190, 152),
        hair: engine.rgb(126, 72, 36),
        shirt: engine.rgb(54, 168, 134),
      ),
      (
        skin: engine.rgb(142, 94, 66),
        hair: engine.rgb(26, 24, 30),
        shirt: engine.rgb(230, 168, 52),
      ),
    ];

    return [
      for (final s in specs)
        [
          _buildWalkFrame(
            skin: s.skin,
            hair: s.hair,
            shirt: s.shirt,
            pants: pants,
            shoes: shoes,
            eye: eye,
            outline: outline,
            stride: 0,
          ),
          _buildWalkFrame(
            skin: s.skin,
            hair: s.hair,
            shirt: s.shirt,
            pants: pants,
            shoes: shoes,
            eye: eye,
            outline: outline,
            stride: 1,
          ),
        ],
    ];
  }

  static Sprite _buildWalkFrame({
    required int skin,
    required int hair,
    required int shirt,
    required int pants,
    required int shoes,
    required int eye,
    required int outline,
    required int stride,
  }) {
    final b = Buf(20, 38);
    // Head & hair
    b.rect(6, 2, 8, 3, hair);
    b.rect(6, 5, 8, 7, skin);
    b.px(8, 8, eye);
    b.px(11, 8, eye);
    // Torso & arms
    b.rect(5, 12, 10, 11, shirt);
    b.rect(3, 13 + stride, 2, 8, shirt);
    b.rect(15, 14 - stride, 2, 8, shirt);
    b.rect(3, 21 + stride, 2, 2, skin);
    b.rect(15, 22 - stride, 2, 2, skin);
    // Legs & shoes with alternating walk stride
    final leftLegH = stride == 0 ? 11 : 9;
    final rightLegH = stride == 0 ? 9 : 11;
    b.rect(6, 23, 3, leftLegH, pants);
    b.rect(11, 23, 3, rightLegH, pants);
    b.rect(6, 23 + leftLegH, 3, 2, shoes);
    b.rect(11, 23 + rightLegH, 3, 2, shoes);
    return b.outline(outline).done();
  }
}
