// Init, memory persistence, fresh reset, run, leave, and minutes accounting for StoryRunner.
part of 'story_runner.dart';

extension _StoryRunnerLifecycle on StoryRunner {
  // juego.js: arranca (after the story is fetched and its scene loaded)
  Future<void> _init() async {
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
    view.dots = S['dots'] != null && S['dots'] != 0
        ? (S['dots'] as num).toInt()
        : 5;
    view.dotsLit = 0;
    fresh();
    voiceReady = loadVoice();
    timers.setInterval(_loop, TICK);
    draw();
  }

  void _loadMemory() {
    try {
      final u = memory.read('ult');
      ULT = u == null || u.isEmpty
          ? {}
          : Map<String, dynamic>.of(
              (jsonDecode(u) as Map).cast<String, dynamic>(),
            );
      final m = memory.read('mem');
      MEM = m == null || m.isEmpty
          ? {}
          : Map<String, dynamic>.of(
              (jsonDecode(m) as Map).cast<String, dynamic>(),
            );
    } catch (_) {
      // juego.js: `try{...}catch(e){}`
    }
  }

  void _saveMemory(String key, Map<String, dynamic> value) {
    try {
      unawaited(memory.write(key, jsonEncode(value)).catchError((Object _) {}));
    } catch (_) {
      // juego.js: `try{localStorage.setItem(...)}catch(e){}`
    }
  }

  // juego.js: fresh
  void _fresh() {
    final f = startFrog?.call();
    final base = <String, dynamic>{
      'cq': <String, dynamic>{
        'x': f?.x ?? 150,
        'y': f?.y ?? 178,
        's': f?.scale ?? 1,
        'dy': 0,
        'al': 1,
        'vis': 1,
        'bub': null,
      },
      'spot': null,
      'twinkle': null,
      'glow': null,
      'fx': <dynamic>[],
      'heart': 0,
      'lost': 0,
      'resp': null,
    };
    W = {...base, ...E.fresh(S)};
    final s = spaces;
    if (s == null) {
      cam = List<num>.of(_cams['wide']!);
    } else {
      final v = _view = _startView(s);
      W['space'] = v.space;
      cam = _camOf(v);
    }
    _camA = null;
    pending = null;
    V = {};
    ronda.clear();
    _lastLineClip = null;
    _lastSpeaker = '';
    _lastLine = '';
    _turnReplayClip = null;
    view.touchFeedback = null;
    LOG = [];
    for (final k in MEM.keys) {
      V['mem_$k'] = MEM[k];
    }
    options.mem.forEach((k, v) => V['mem_$k'] = v);
  }

  // juego.js: run
  Future<void> _run() async {
    // a run started while another is under way counts that one's minutes first
    _addLeftMinutes();
    _t0 = now();
    _minutesOwed = true;
    runId++;
    final my = runId;
    hush();
    habLimpia();
    HAB.log = [];
    SFX.calla();
    callaLetras();
    fresh();
    running = true;
    step(0);
    view.startShown = false;
    foot(false, false, false);
    estado('play');
    _pantalla('');
    unawaited(_refreshSpeech());
    await Future.any<void>([
      Future.wait<void>([voiceReady, _unlocked]),
      sleep(6000),
    ]);
    if (my != runId) return;
    try {
      await pasos(S['beats'] as List<Object?>?);
      await pasos(S['final'] as List<Object?>?);
    } on StopSignal {
      return;
    }
    _minutesOwed = false;
    if (options.recordsProgress) {
      if (!OIR && !jsTruthy(S['tipo'])) {
        S['_lost'] = W['lost'];
        progress.storyFinished(
          StoryResult(
            id: S['id'] as String,
            focusWords: [
              for (final w in (S['focus_words'] as List?) ?? const [])
                w as String,
            ],
            backAgain: [
              for (final w in (S['back_again'] as List?) ?? const [])
                w as String,
            ],
            lost: (W['lost'] as num).toInt(),
            log: LOG,
          ),
        );
      } else {
        progress.listened(storyId);
      }
      progress.addMinutes((now() - _t0) / 6e4);
    }
    step(view.dots);
    await sleep(1200 / FAST);
    if (my != runId) return;
    running = false;
    // juego.js: `!!(S.next&&!OIR)`. One difference, on purpose: a story the course (datos/curso.json) does not name does not
    // exist for the app (the shell opens no address for it), so a `next` that is not one of the course's stories is no next:
    // the end screen is the one of a story with no `next` (Map takes the main place). This is how a story file can lead on to
    // a staged story before the course lists it (coqui/AGENTS.md, "Stories staged by another session").
    final next = S['next'];
    final nx =
        jsTruthy(next) && !OIR && next is String && course.meta(next) != null;
    estado('end');
    _pantalla(S['title'] as String?);
    foot(nx, true, !nx, nx);
  }

  // juego.js: salir
  void _leave() {
    _addLeftMinutes();
    runId++;
    try {
      hush();
      SFX.calla();
    } catch (_) {
      // juego.js: `try{hush();SFX.calla();}catch(e){}`
    }
    habLimpia();
    view.touchFeedback = null;
    callaLetras();
  }

  /// The minutes of a run left before its end count in "minutes listened" too (PAL.minutos), once. On purpose unlike
  /// juego.js, whose `salir` dropped them. Nothing is added for a run that took no time.
  void _addLeftMinutes() {
    if (!_minutesOwed) return;
    _minutesOwed = false;
    final m = (now() - _t0) / 6e4;
    if (options.recordsProgress && m > 0) progress.addMinutes(m);
  }
}
