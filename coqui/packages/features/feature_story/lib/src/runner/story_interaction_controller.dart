// Camera, motion, poke, touch, and answer feedback for StoryRunner.
// ignore_for_file: non_constant_identifier_names
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' as px show frogBox;
import 'package:coqui_pixel/coqui_pixel.dart'
    show
        CamSlide,
        Scene,
        Sfx,
        SheetSpaces,
        Signs,
        SpaceView,
        StoryFrame,
        atView,
        jsTruthy;
import 'package:feature_story/src/runner/band_signs.dart';
import 'package:feature_story/src/runner/js.dart';
import 'package:feature_story/src/runner/pending.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/runner/story_speech_controller.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/runner/timers.dart';

/// The one camera move in progress (juego.js: `camA`).
class _CamMove {
  _CamMove(this.slide) : done = Completer<void>();

  final CamSlide slide;
  final Completer<void> done;
}

/// Owns camera state/transitions, frog motion, touch handling, and feedback for a [StoryRunner] run.
class StoryInteractionController {
  StoryInteractionController({
    required this.S,
    required this.E,
    required this.course,
    required this.options,
    required this.timers,
    required this.view,
    required this.sfx,
    required this.spaces,
    required this.signs,
    required this.band,
    required this.speechController,
    required this.tick,
    required this.getFrame,
    required this.getCardsInBand,
    required this.isAnswerCard,
    required this.getF,
    required this.now,
    required this.getW,
    required this.getCam,
    required this.setCam,
    required this.getPending,
    required this.isRunning,
    required this.isTurnBusy,
    required this.sleep,
    required this.wait,
    required this.fx,
    required this.respBox,
    required this.bx,
  });

  final Map<String, dynamic> S;
  final Scene E;
  final CourseCatalog course;
  final StoryOptions options;
  final StoryTimers timers;
  final StoryView view;
  final Sfx sfx;
  final SheetSpaces? spaces;
  final Signs signs;
  final BandSigns? band;
  final StorySpeechController speechController;
  final int tick;

  final StoryFrame Function() getFrame;
  final bool Function() getCardsInBand;
  final bool Function(String k) isAnswerCard;
  final int Function() getF;
  final int Function() now;
  final Map<String, dynamic> Function() getW;
  final List<num> Function() getCam;
  final void Function(List<num> c) setCam;
  final Pending? Function() getPending;
  final bool Function() isRunning;
  final bool Function() isTurnBusy;
  final Future<void> Function(num ms) sleep;
  final Future<void> Function(num ms) wait;
  final void Function(Map<String, dynamic> e) fx;
  final List<num>? Function(String k) respBox;
  final List<num> Function(String k) bx;

  _CamMove? _camA;
  Map<String, List<num>> _cams = {};

  /// The view of a frame-2 scene the camera is at or is going to; null before the first play.
  SpaceView? _view;
  int _touchSeq = 0;

  bool get _oir => options.listen;

  SpaceView get here => _view ?? spaces!.startView;

  // ---------- camera helpers ----------

  void initCams() {
    if (spaces == null) {
      final camOver = S['cam'];
      _cams = {for (final e in E.CAM.entries) e.key: List<num>.of(e.value)};
      if (camOver is Map) {
        camOver.forEach((k, v) {
          _cams[k as String] = List<num>.of(
            E.remap([for (final n in v as List) n as num]),
          );
        });
      }
    }
  }

  List<num> camOf(SpaceView v) =>
      List<num>.of(spaces!.space(v.space).camOf(v, getFrame()));

  // the story's own `cam` when it names a view (page 26: a story's start view), else the sheet's `start`. A story's map
  // of old view rectangles is nothing to a frame-2 scene: its old names reach the new views through `old_views`.
  SpaceView startView(SheetSpaces s) {
    final k = S['cam'];
    return k is String ? s.view(k, inSpace: s.startView.space) : s.startView;
  }

  void resetCameraForFreshRun() {
    final s = spaces;
    if (s == null) {
      setCam(List<num>.of(_cams['wide']!));
    } else {
      final v = _view = startView(s);
      getW()['space'] = v.space;
      setCam(camOf(v));
    }
    _camA = null;
  }

  void onFrameChanged() {
    final m = _camA;
    _camA = null;
    setCam(camOf(here));
    m?.done.complete();
  }

  void advanceCameraMove(int frame) {
    final m = _camA;
    if (m != null) {
      final r = m.slide.at(frame);
      getCam().setAll(0, r.cam);
      if (r.done) {
        _camA = null;
        m.done.complete();
      }
    }
  }

  // ---------- moving things ----------

  // juego.js: at
  bool at(String k) {
    final s = spaces;
    final cam = getCam();
    if (s == null) return atView(cam, _cams[k]!);
    final v = s.view(k, inSpace: here.space);
    return v.space == here.space && atView(cam, camOf(v));
  }

  // juego.js: camGo
  Future<void> camGo(String k, [int? n]) {
    if (spaces != null) return _camGoView(k, n);
    if (at(k)) return Future<void>.value();
    final m = _camA = _CamMove(
      CamSlide(from: getCam(), to: _cams[k]!, f0: getF(), n: n),
    );
    return m.done.future;
  }

  // a `cam` step of a frame-2 scene (page 26, section 3): to `space.view`, a view of the current space by its bare
  // name, or an old view name. A change of space shows from the next frame, so the space changes at once, and the
  // camera with it: a view of one space is never read as a place of another (a step that follows before the next frame
  // starts from the new view).
  Future<void> _camGoView(String k, int? n) {
    final from = here, v = spaces!.view(k, inSpace: from.space);
    final to = camOf(v);
    final cam = getCam();
    if (v.space == from.space && atView(cam, to)) {
      if (_camA == null) _view = v;
      return Future<void>.value();
    }
    final m = _camA = _CamMove(
      CamSlide.inFrame(
        from: cam,
        to: to,
        f0: getF(),
        frame: getFrame(),
        fromSpace: from.space,
        toSpace: v.space,
        n: n,
      ),
    );
    _view = v;
    if (v.space != from.space) {
      getW()['space'] = v.space;
      cam.setAll(0, to);
    }
    return m.done.future;
  }

  // juego.js: hopTo
  Future<void> hopTo(num x, num y, int hops, [num? s1]) async {
    final q = getW()['cq'] as Map<String, dynamic>,
        x0 = q['x'] as num,
        y0 = q['y'] as num,
        s0 = q['s'] as num;
    s1 ??= s0;
    for (var h = 0; h < hops; h++) {
      sfx.hop();
      q['s'] = jsRound((s0 + (s1 - s0) * (h + 1) / hops) * 100) / 100;
      const n = 5;
      for (var i = 1; i <= n; i++) {
        final t = (h + i / n) / hops;
        q['x'] = jsRound(x0 + (x - x0) * t);
        q['y'] = jsRound(y0 + (y - y0) * t);
        q['dy'] = -7 * math.sin(math.pi * i / n);
        await wait(tick);
      }
      q['dy'] = 0;
      await wait(110);
    }
  }

  // juego.js: bounce
  void bounce([num? h]) {
    final q = getW()['cq'] as Map<String, dynamic>;
    var i = 0;
    late final int t;
    t = timers.setInterval(() {
      i++;
      q['dy'] = -(h == null || h == 0 ? 6 : h) * math.sin(math.pi * i / 5);
      if (i >= 5) {
        q['dy'] = 0;
        timers.clear(t);
      }
    }, tick);
  }

  // juego.js: poke
  void poke(String what, ({int x, int y}) p) {
    if (what == 'coqui') {
      bounce(6);
      final names = S['names'];
      final nm = names is Map ? names['coqui'] as String? : null;
      if (nm != null &&
          nm.isNotEmpty &&
          speechController.VOICE &&
          speechController.hasClip(nm)) {
        if (speechController.speaking == 0) {
          unawaited(speechController.playClipPublic(nm));
        }
      } else {
        sfx.coqui();
      }
      return;
    }
    sfx.blip();
    fx({
      't': 'star',
      'n': 7,
      'pts': [
        [p.x - 7, p.y - 4],
        [p.x + 8, p.y + 2],
        [p.x, p.y - 10],
      ],
    });
    E.poke(what);
  }

  void emitTouchFeedback(TouchFeedbackKind kind, String thing) {
    if (!getCardsInBand() && isAnswerCard(thing)) {
      view.touchFeedback = TouchFeedback(
        seq: ++_touchSeq,
        kind: kind,
        thing: thing,
        box: const [],
      );
      view.changed();
      return;
    }
    final box = respBox(thing) ?? signs.hintBoxOf(thing) ?? bx(thing);
    if (box.length < 4) return;
    view.touchFeedback = TouchFeedback(
      seq: ++_touchSeq,
      kind: kind,
      thing: thing,
      box: List<num>.unmodifiable(box),
    );
    view.changed();
  }

  // ---------- a touch ----------

  void tap(num x, num y) {
    bool inb(List<num>? b) =>
        b != null &&
        x >= b[0] - 3 &&
        x < b[0] + b[2] + 3 &&
        y >= b[1] - 3 &&
        y < b[1] + b[3] + 3;
    String? what;
    final W = getW();
    final resp = W['resp'];
    if (resp is List) {
      // a frame-2 scene's cards in the band have their own, narrower room round them
      final b = band;
      for (final k in resp) {
        if (b != null
            ? b.touches(k as String, x, y)
            : inb(respBox(k as String))) {
          what = k;
          break;
        }
      }
    }
    what ??= E.hit(x, y, W);
    if (what == null) return;
    tapThing(what, x, y);
  }

  // juego.js: tap (the start of its `if(pn&&!pn.done)` branch)
  String touchedAs(Pending pn, String what) {
    var w = what;
    if (pn.loose && (w == 'puerta' || w == 'ventana')) w = 'casa';
    final al = pn.alias;
    if (al != null && jsTruthy(al[w])) w = al[w] as String;
    return w;
  }

  // juego.js: tap, from the hit test on
  void tapThing(String what, num x, num y) {
    final p = (x: jsRound(x), y: jsRound(y));
    final pending = getPending();
    if (isTurnBusy() &&
        !(pending != null &&
            !pending.done &&
            pending.kind == 'elige' &&
            pending.live.contains(what))) {
      return; // listening or processing a speaking turn: a touch does nothing
    }
    final pn = pending;
    final W = getW();
    final apodo = W['apodo'];
    final names = S['names'];
    String? nm;
    if (apodo is Map && jsTruthy(apodo[what])) {
      nm = apodo[what] as String;
    } else if (names is Map && jsTruthy(names[what])) {
      nm = names[what] as String;
    }
    if (pn != null && !pn.done) {
      final w = touchedAs(pn, what);
      if (pn.live.contains(w) && !(pn.lock && !pn.asked)) {
        pn.done = true;
        pn.ms = pn.tEnd != null && pn.tEnd != 0
            ? jsRound((now() - pn.tEnd!) * options.fast)
            : 0;
        pn.p = p;
        pn.got = w;
        speechController.hush();
        pn.res();
        return;
      }
      final resp = W['resp'];
      if (resp is List && resp.contains(what)) {
        return; // a bubble that is still speaking
      }
      if (pn.voz && what == 'coqui' && pn.asked) {
        bounce(5);
        pn.repite(); // touch the frog: the bubbles speak again
        return;
      }
      poke(what, p);
      if (what == 'coqui') return;
      if (pn.asked && !pn.turnoOn) {
        emitTouchFeedback(TouchFeedbackKind.miss, what);
      }
      if (nm != null && speechController.speaking == 0 && !pn.busy) {
        pn.busy = true;
        // name what was touched, then ask again
        unawaited(() async {
          await speechController.playClipPublic(nm!);
          await sleep(300);
          if (identical(getPending(), pn) &&
              !pn.done &&
              pn.asked &&
              pn.line != null &&
              pn.line!.isNotEmpty) {
            await speechController.playClipPublic(pn.line!);
          }
          pn.busy = false;
        }());
      }
      return;
    }
    if (isRunning()) {
      final busy = speechController.speaking;
      poke(what, p);
      if (what != 'coqui' && nm != null && busy == 0) {
        unawaited(speechController.playClipPublic(nm));
      }
    }
  }

  // ---------- the signal for a right move ----------

  // juego.js: senal
  void senal(String t, ({int x, int y})? p, bool quieto) {
    if (_oir) {
      if (!quieto) bounce(4);
      return;
    }
    final isResp = respBox(t) != null || isAnswerCard(t);
    List<num> b;
    if (isResp) {
      final f = px.frogBox(getW()['cq'] as Map<String, dynamic>);
      b = [f.x, f.y, f.w, f.h];
    } else {
      b = bx(t);
    }
    if (isResp || p == null) {
      p = (x: jsRound(b[0] + b[2] / 2), y: jsRound(b[1] + b[3] / 2));
    }
    final callado = jsTruthy(S['callado']);
    if (!callado) sfx.right();
    if (!quieto && !callado) bounce(8);
    fx({
      't': 'star',
      'n': 16,
      'pts': [
        [b[0] + 4, b[1] + 2],
        [b[0] + b[2] - 4, b[1] + 4],
        [jsRound(b[0] + b[2] / 2), b[1] - 6],
        [b[0] - 4, jsRound(b[1] + b[3] / 2)],
        [b[0] + b[2] + 4, jsRound(b[1] + b[3] / 2)],
        [p.x, p.y - 9],
      ],
    });
  }

  // juego.js: bien
  // The app plays it only under `StoryOptions.praise`.
  Future<void> bien([String? id]) {
    if (!options.praise || _oir || jsTruthy(S['callado'])) {
      return Future<void>.value();
    }
    return wait(300).then((_) {
      final own = S['bien'];
      return speechController.sayPublic(
        id != null && id.isNotEmpty
            ? id
            : (own is String && own.isNotEmpty
                  ? own
                  : course.fixedClip('story_praise')),
        350,
      );
    });
  }
}
