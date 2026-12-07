// Camera, motion, poke, touch, and answer feedback for StoryRunner.
part of 'story_runner.dart';

extension _StoryRunnerInteraction on StoryRunner {
  // ---------- moving things ----------

  // juego.js: at
  bool _at(String k) {
    final s = spaces;
    if (s == null) return atView(cam, _cams[k]!);
    final v = s.view(k, inSpace: _here.space);
    return v.space == _here.space && atView(cam, _camOf(v));
  }

  // juego.js: camGo
  Future<void> _camGo(String k, [int? n]) {
    if (spaces != null) return _camGoView(k, n);
    if (at(k)) return Future<void>.value();
    final m = _camA = _CamMove(CamSlide(from: cam, to: _cams[k]!, f0: F, n: n));
    return m.done.future;
  }

  // a `cam` step of a frame-2 scene (page 26, section 3): to `space.view`, a view of the current space by its bare
  // name, or an old view name. A change of space shows from the next frame, so the space changes at once, and the
  // camera with it: a view of one space is never read as a place of another (a step that follows before the next frame
  // starts from the new view).
  Future<void> _camGoView(String k, int? n) {
    final from = _here, v = spaces!.view(k, inSpace: from.space);
    final to = _camOf(v);
    if (v.space == from.space && atView(cam, to)) {
      if (_camA == null) _view = v;
      return Future<void>.value();
    }
    final m = _camA = _CamMove(
      CamSlide.inFrame(
        from: cam,
        to: to,
        f0: F,
        frame: _frame,
        fromSpace: from.space,
        toSpace: v.space,
        n: n,
      ),
    );
    _view = v;
    if (v.space != from.space) {
      W['space'] = v.space;
      cam.setAll(0, to);
    }
    return m.done.future;
  }

  // juego.js: hopTo
  Future<void> _hopTo(num x, num y, int hops, [num? s1]) async {
    final q = W['cq'] as Map<String, dynamic>,
        x0 = q['x'] as num,
        y0 = q['y'] as num,
        s0 = q['s'] as num;
    s1 ??= s0;
    for (var h = 0; h < hops; h++) {
      SFX.hop();
      q['s'] = jsRound((s0 + (s1 - s0) * (h + 1) / hops) * 100) / 100;
      const n = 5;
      for (var i = 1; i <= n; i++) {
        final t = (h + i / n) / hops;
        q['x'] = jsRound(x0 + (x - x0) * t);
        q['y'] = jsRound(y0 + (y - y0) * t);
        q['dy'] = -7 * math.sin(math.pi * i / n);
        await wait(TICK);
      }
      q['dy'] = 0;
      await wait(110);
    }
  }

  // juego.js: bounce
  void _bounce([num? h]) {
    final q = W['cq'] as Map<String, dynamic>;
    var i = 0;
    late final int t;
    t = timers.setInterval(() {
      i++;
      q['dy'] = -(h == null || h == 0 ? 6 : h) * math.sin(math.pi * i / 5);
      if (i >= 5) {
        q['dy'] = 0;
        timers.clear(t);
      }
    }, TICK);
  }

  // juego.js: poke
  void _poke(String what, ({int x, int y}) p) {
    if (what == 'coqui') {
      bounce(6);
      final names = S['names'];
      final nm = names is Map ? names['coqui'] as String? : null;
      if (nm != null && nm.isNotEmpty && VOICE && _has(nm)) {
        if (speaking == 0) unawaited(playClip(nm));
      } else {
        SFX.coqui();
      }
      return;
    }
    SFX.blip();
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

  void _emitTouchFeedback(TouchFeedbackKind kind, String thing) {
    if (!_cardsInBand && _isAnswerCard(thing)) {
      view.touchFeedback = TouchFeedback(
        seq: ++_touchSeq,
        kind: kind,
        thing: thing,
        box: const [],
      );
      view.changed();
      return;
    }
    final box = respBox(thing) ?? _signs.hintBoxOf(thing) ?? bx(thing);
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

  void _tap(num x, num y) {
    bool inb(List<num>? b) =>
        b != null &&
        x >= b[0] - 3 &&
        x < b[0] + b[2] + 3 &&
        y >= b[1] - 3 &&
        y < b[1] + b[3] + 3;
    String? what;
    final resp = W['resp'];
    if (resp is List) {
      // a frame-2 scene's cards in the band have their own, narrower room round them
      final band = _band;
      for (final k in resp) {
        if (band != null
            ? band.touches(k as String, x, y)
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
  String _touchedAs(Pending pn, String what) {
    var w = what;
    if (pn.loose && (w == 'puerta' || w == 'ventana')) w = 'casa';
    final al = pn.alias;
    if (al != null && jsTruthy(al[w])) w = al[w] as String;
    return w;
  }

  // juego.js: tap, from the hit test on
  void _tapThing(String what, num x, num y) {
    final p = (x: jsRound(x), y: jsRound(y));
    if (_habOcupado() &&
        !(pending != null &&
            !pending!.done &&
            pending!.kind == 'elige' &&
            pending!.live.contains(what))) {
      return; // listening or processing a speaking turn: a touch does nothing
    }
    final pn = pending;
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
            ? jsRound((now() - pn.tEnd!) * FAST)
            : 0;
        pn.p = p;
        pn.got = w;
        hush();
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
        _emitTouchFeedback(TouchFeedbackKind.miss, what);
      }
      if (nm != null && speaking == 0 && !pn.busy) {
        pn.busy = true;
        // name what was touched, then ask again
        unawaited(() async {
          await playClip(nm!);
          await sleep(300);
          if (identical(pending, pn) &&
              !pn.done &&
              pn.asked &&
              pn.line != null &&
              pn.line!.isNotEmpty) {
            await playClip(pn.line!);
          }
          pn.busy = false;
        }());
      }
      return;
    }
    if (running) {
      final busy = speaking;
      poke(what, p);
      if (what != 'coqui' && nm != null && busy == 0) unawaited(playClip(nm));
    }
  }

  // ---------- the signal for a right move ----------

  // juego.js: senal
  void _senal(String t, ({int x, int y})? p, bool quieto) {
    if (OIR) {
      if (!quieto) bounce(4);
      return;
    }
    final isResp = respBox(t) != null || _isAnswerCard(t);
    List<num> b;
    if (isResp) {
      final f = px.frogBox(W['cq'] as Map<String, dynamic>);
      b = [f.x, f.y, f.w, f.h];
    } else {
      b = bx(t);
    }
    if (isResp || p == null) {
      p = (x: jsRound(b[0] + b[2] / 2), y: jsRound(b[1] + b[3] / 2));
    }
    final callado = jsTruthy(S['callado']);
    if (!callado) SFX.right();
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
  Future<void> _bien([String? id]) {
    if (!options.praise || OIR || jsTruthy(S['callado'])) {
      return Future<void>.value();
    }
    return wait(300).then((_) {
      final own = S['bien'];
      return say(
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
