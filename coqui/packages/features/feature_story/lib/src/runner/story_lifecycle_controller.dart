// Init, memory persistence, fresh reset, run, leave, and minutes accounting for StoryRunner.
// ignore_for_file: non_constant_identifier_names
library;

import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart'
    show Scene, Sfx, SheetSpaces, jsTruthy;
import 'package:feature_story/src/runner/pending.dart';
import 'package:feature_story/src/runner/story_interaction_controller.dart';
import 'package:feature_story/src/runner/story_options.dart';
import 'package:feature_story/src/runner/story_runner_types.dart';
import 'package:feature_story/src/runner/story_speech_controller.dart';
import 'package:feature_story/src/runner/story_step_executor.dart';
import 'package:feature_story/src/runner/story_turn_controller.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/runner/timers.dart';

/// Owns initialization, story memory persistence, fresh resets, play lifecycle, and minutes accounting.
class StoryLifecycleController {
  StoryLifecycleController({
    required this.storyId,
    required this.S,
    required this.E,
    required this.course,
    required this.clips,
    required this.progress,
    required this.memory,
    required this.options,
    required this.timers,
    required this.view,
    required this.sfx,
    required this.startFrog,
    required this.spaces,
    required this.speechController,
    required this.turnController,
    required this.interaction,
    required this.steps,
    required this.tick,
    required this.getRunId,
    required this.incrementRunId,
    required this.setRunning,
    required this.now,
    required this.sleep,
    required this.loop,
    required this.draw,
    required this.getW,
    required this.setW,
    required this.getV,
    required this.setV,
    required this.setPending,
    required this.getRonda,
    required this.getLog,
    required this.setLog,
    required this.getUlt,
    required this.setUlt,
    required this.getMem,
    required this.setMem,
    required this.step,
    required this.foot,
    required this.estado,
    required this.pantalla,
  });

  final String storyId;
  final Map<String, dynamic> S;
  final Scene E;
  final CourseCatalog course;
  final ClipPlayer clips;
  final ProgressStore progress;
  final KeyValueStore memory;
  final StoryOptions options;
  final StoryTimers timers;
  final StoryView view;
  final Sfx sfx;
  final ({int x, int y, num scale}) Function()? startFrog;
  final SheetSpaces? spaces;
  final StorySpeechController speechController;
  final StoryTurnController turnController;
  final StoryInteractionController interaction;
  final StoryStepExecutor steps;
  final int tick;

  final int Function() getRunId;
  final int Function() incrementRunId;
  final void Function(bool value) setRunning;
  final int Function() now;
  final Future<void> Function(num ms) sleep;
  final void Function() loop;
  final void Function() draw;
  final Map<String, dynamic> Function() getW;
  final void Function(Map<String, dynamic> value) setW;
  final Map<String, dynamic> Function() getV;
  final void Function(Map<String, dynamic> value) setV;
  final void Function(Pending? value) setPending;
  final List<String> Function() getRonda;
  final List<Decision> Function() getLog;
  final void Function(List<Decision> value) setLog;
  final Map<String, dynamic> Function() getUlt;
  final void Function(Map<String, dynamic> value) setUlt;
  final Map<String, dynamic> Function() getMem;
  final void Function(Map<String, dynamic> value) setMem;
  final void Function(num n) step;
  final void Function(bool a, bool b, bool c, [bool d]) foot;
  final void Function(String s, [bool nopic]) estado;
  final void Function(String? h) pantalla;

  int _t0 = 0;

  /// A run has started and its minutes are not in the progress store yet: [leave] (or a new [run]) adds them.
  bool _minutesOwed = false;

  /// The sound being opened by the start disc's tap; [run] waits for it with the voice.
  Future<void> _unlocked = Future<void>.value();

  // juego.js: arranca (after the story is fetched and its scene loaded)
  Future<void> init() async {
    interaction.initCams();
    view.dots = S['dots'] != null && S['dots'] != 0
        ? (S['dots'] as num).toInt()
        : 5;
    view.dotsLit = 0;
    fresh();
    speechController.voiceReady = speechController.loadVoice();
    timers.setInterval(loop, tick);
    draw();
  }

  void loadMemory() {
    try {
      final u = memory.read('ult');
      setUlt(
        u == null || u.isEmpty
            ? {}
            : Map<String, dynamic>.of(
                (jsonDecode(u) as Map).cast<String, dynamic>(),
              ),
      );
      final m = memory.read('mem');
      setMem(
        m == null || m.isEmpty
            ? {}
            : Map<String, dynamic>.of(
                (jsonDecode(m) as Map).cast<String, dynamic>(),
              ),
      );
    } catch (_) {
      // juego.js: `try{...}catch(e){}`
    }
  }

  void saveMemory(String key, Map<String, dynamic> value) {
    try {
      unawaited(memory.write(key, jsonEncode(value)).catchError((Object _) {}));
    } catch (_) {
      // juego.js: `try{localStorage.setItem(...)}catch(e){}`
    }
  }

  // juego.js: fresh
  void fresh() {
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
    setW({...base, ...E.fresh(S)});
    interaction.resetCameraForFreshRun();
    setPending(null);
    setV({});
    getRonda().clear();
    speechController.resetForFreshRun();
    view.touchFeedback = null;
    setLog([]);
    final mem = getMem();
    final V = getV();
    for (final k in mem.keys) {
      V['mem_$k'] = mem[k];
    }
    options.mem.forEach((k, v) => V['mem_$k'] = v);
  }

  // juego.js: the `#go` click (`ac().resume(); run();`)
  /// The start disc. The sound is opened inside the tap (an iPhone opens it only there), and [run] waits for it to be
  /// open, with the voice, before the first beat (6 s at most for both). Unlike juego.js, which did not wait.
  Future<void> start() {
    _unlocked = clips.unlock().catchError((Object _) {});
    return run();
  }

  // juego.js: run
  Future<void> run() async {
    // a run started while another is under way counts that one's minutes first
    _addLeftMinutes();
    _t0 = now();
    _minutesOwed = true;
    final my = incrementRunId();
    speechController.hush();
    turnController.habLimpia();
    turnController.HAB.log = [];
    sfx.calla();
    speechController.callaLetras();
    fresh();
    setRunning(true);
    step(0);
    view.startShown = false;
    foot(false, false, false);
    estado('play');
    pantalla('');
    unawaited(turnController.refreshSpeech());
    await Future.any<void>([
      Future.wait<void>([speechController.voiceReady, _unlocked]),
      sleep(6000),
    ]);
    if (my != getRunId()) return;
    try {
      await steps.pasos(S['beats'] as List<Object?>?);
      await steps.pasos(S['final'] as List<Object?>?);
    } on StopSignal {
      return;
    }
    _minutesOwed = false;
    if (options.recordsProgress) {
      final W = getW();
      if (!options.listen && !jsTruthy(S['tipo'])) {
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
            log: getLog(),
          ),
        );
      } else {
        progress.listened(storyId);
      }
      progress.addMinutes((now() - _t0) / 6e4);
    }
    step(view.dots);
    await sleep(1200 / options.fast);
    if (my != getRunId()) return;
    setRunning(false);
    // juego.js: `!!(S.next&&!OIR)`. One difference, on purpose: a story the course (datos/curso.json) does not name does not
    // exist for the app (the shell opens no address for it), so a `next` that is not one of the course's stories is no next:
    // the end screen is the one of a story with no `next` (Map takes the main place). This is how a story file can lead on to
    // a staged story before the course lists it (coqui/AGENTS.md, "Stories staged by another session").
    final next = S['next'];
    final nx =
        jsTruthy(next) &&
        !options.listen &&
        next is String &&
        course.meta(next) != null;
    estado('end');
    pantalla(S['title'] as String?);
    foot(nx, true, !nx, nx);
  }

  // juego.js: salir
  void leave() {
    _addLeftMinutes();
    incrementRunId();
    try {
      speechController.hush();
      sfx.calla();
    } catch (_) {
      // juego.js: `try{hush();SFX.calla();}catch(e){}`
    }
    turnController.habLimpia();
    view.touchFeedback = null;
    speechController.callaLetras();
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
