/// The frame of the play screen: page 12, section 5, as `drawFrame` of coqui_pixel makes it.
library;

import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_story/src/runner/renderer.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:feature_story/src/screen/scene_frame.dart';

/// Draws the story's frame: the baked set for the world's state, the wind, the shadows, the scene's sprite layer, the
/// game's signs, the view cropped to the display picture, the hud and the hand. The sets are baked when first needed
/// (`Scene.setKey` names the one a state needs) and kept.
///
/// An old scene has one engine and a 196 × 216 display picture. A frame-2 scene (page 26: [spaces]) has an engine for
/// each space, draws the space the world names (`W['space']`), and its display picture is the size of [storyFrame],
/// with the answer cards over the view and under the hand.
class FrameRenderer implements StoryRenderer {
  FrameRenderer({
    required this.setup,
    this.spaces,
    this.storyFrame,
    this.reduceMotion = false,
    this.tick = 70,
  }) : _w = spaces == null ? displayW : frameMaxW,
       _h = spaces == null ? displayH : frameMaxH,
       _display = Uint32List(
         (spaces == null ? displayW : frameMaxW) *
             (spaces == null ? displayH : frameMaxH),
       ) {
    _dc = Ctx(_display, _w, _h);
  }

  final SceneFrameSetup setup;

  /// A frame-2 scene's spaces; null for an old scene.
  final SheetSpaces? spaces;

  /// The frame the story is on now, for a frame-2 scene (the runner's). Null: the largest, 216 × 384.
  final StoryFrame Function()? storyFrame;
  final bool reduceMotion;

  /// Ms a tick (the story's `TICK`).
  final int tick;
  PpEngine? _engine;
  Ctx? _c;
  final Map<String, PpEngine> _spaceEngines = {};
  final Map<String, Ctx> _spaceCtx = {};
  final Map<String, BakedSet> _baked = {};

  int _w;
  int _h;
  Uint32List _display;
  late Ctx _dc;

  StoryFrame get _frameNow => spaces == null
      ? StoryFrame.old
      : storyFrame?.call() ?? const StoryFrame(frameMaxW, frameMaxH, 1);

  // the display picture is the size of the frame: made again when that changes
  void _fit() {
    final f = _frameNow;
    if (f.w == _w && f.h == _h) return;
    _w = f.w;
    _h = f.h;
    _display = Uint32List(_w * _h);
    _dc = Ctx(_display, _w, _h);
  }

  /// The display picture, what the screen shows: 196 × 216, or the size of a frame-2 scene's frame.
  Uint32List get display => _display;

  /// Draws on [display].
  Ctx get dc => _dc;

  /// How many sets were baked.
  int bakes = 0;

  /// How long each state's bake took, in ms, by its set key (as `SetBakes.bakeMs` of coqui_scenes keeps them); for a
  /// frame-2 scene by `<space>|<set key>`.
  final Map<String, double> bakeMs = {};

  /// The bake time of the state the last frame was drawn in, in ms (null before the first frame): what the screen's
  /// corner chip shows with `showPerf`.
  final ValueNotifier<double?> currentBakeMs = ValueNotifier(null);

  PpEngine get _e => _engine ??= setup.engine(still: reduceMotion);

  PpEngine _spaceEngine(StorySpace sp) => _spaceEngines[sp.name] ??=
      setup.spaceEngine?.call(sp, still: reduceMotion) ??
      PpEngine(
        w: sp.w,
        h: sp.h,
        s: sp.s ?? 26,
        originX: sp.originX ?? 0,
        originY: sp.originY ?? 0,
        still: reduceMotion,
      );

  // the baked set [key], built on [e] now if it is not yet
  BakedSet _bake(String key, PpEngine e, Scene scene, Map<String, dynamic> W) {
    var baked = _baked[key];
    if (baked == null) {
      final sw = Stopwatch()..start();
      scene.buildSet(e, PpBuild(e), W);
      baked = _baked[key] = BakedSet.capture(e);
      bakeMs[key] = sw.elapsedMicroseconds / 1000;
      bakes++;
    }
    currentBakeMs.value = bakeMs[key];
    return baked;
  }

  @override
  void frame({
    required Scene scene,
    required Map<String, dynamic> W,
    required int F,
    required List<num> cam,
    required void Function(Ctx c, int a) signs,
    List<num>? handPoint,
    void Function(Ctx dc, int a)? overView,
  }) {
    if (spaces != null) {
      return _spaceFrame(scene, W, F, cam, signs, handPoint, overView);
    }
    final e = _e;
    final baked = _bake(scene.setKey(W), e, scene, W);
    drawFrame(
      engine: e,
      baked: baked,
      scene: scene,
      W: W,
      F: F,
      tick: tick,
      cam: cam,
      shadows: setup.shadows(W),
      c: _c ??= Ctx(e.pix, e.W, e.H),
      display: display,
      dc: dc,
      signs: signs,
      handPoint: handPoint,
    );
  }

  void _spaceFrame(
    Scene scene,
    Map<String, dynamic> W,
    int F,
    List<num> cam,
    void Function(Ctx c, int a) signs,
    List<num>? handPoint,
    void Function(Ctx dc, int a)? overView,
  ) {
    _fit();
    final f = _frameNow;
    final sp = spaces!.space(W['space'] as String);
    final e = _spaceEngine(sp);
    final baked = _bake('${sp.name}|${scene.setKey(W)}', e, scene, W);
    drawFrame(
      engine: e,
      baked: baked,
      scene: scene,
      W: W,
      F: F,
      tick: tick,
      cam: cam,
      shadows: setup.shadows(W),
      c: _spaceCtx[sp.name] ??= Ctx(e.pix, e.W, e.H),
      display: _display,
      dc: _dc,
      signs: signs,
      frameW: f.w,
      frameH: f.h,
    );
    overView?.call(_dc, F >> 1);
    // the hand, as drawFrame draws it, after [overView] so that it is over the cards. [signs] has placed [handPoint]
    // with the view as it is now
    if (handPoint != null) {
      const k = 3;
      final z = zoomOf(cam, frameW: f.w, frameH: f.h);
      final hx = ((handPoint[0] - cam[0]) * z + 0.5).floor() - 4 * k,
          hy = ((handPoint[1] - cam[1]) * z + 0.5).floor();
      hand(_dc, hx, hy, (F >> 2) % 2 == 1, k);
    }
  }
}
