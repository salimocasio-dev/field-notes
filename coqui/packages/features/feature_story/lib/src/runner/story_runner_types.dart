// The names of the old file are kept, Spanish ones and capitals included, so the port reads line for line against it
// (page 12, sections 4 and 6): the lints on names are off in this file and its parts.
// ignore_for_file: non_constant_identifier_names

/// Types used by [StoryRunner] and its speaking/step subsystems.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show jsTruthy;

/// Thrown when a play is left while a wait is going on (juego.js: `throw "stop"`).
class StopSignal implements Exception {
  const StopSignal();

  @override
  String toString() => 'stop';
}

/// A story file the game cannot play: a step it does not know, an act the scene has not, a missing story key.
class StoryError extends Error {
  StoryError(this.message);

  final String message;

  @override
  String toString() => 'StoryError: $message';
}

/// juego.js: the options `espera` takes (its `o`).
class EsperaOpts {
  EsperaOpts({
    this.loose = false,
    this.lock = false,
    this.voces,
    this.orden,
    this.turno,
    this.sign,
    this.kind,
    this.pick,
    this.alias,
    this.mudo = false,
    this.ayuda,
    this.ronda,
  });

  factory EsperaOpts.fromMap(Map<String, dynamic>? o) {
    if (o == null) return EsperaOpts();
    final v = o['voces'];
    final ord = o['orden'];
    return EsperaOpts(
      loose: jsTruthy(o['loose']),
      lock: jsTruthy(o['lock']),
      voces: v == null
          ? null
          : {
              for (final e in (v as Map).entries)
                e.key as String: e.value as String,
            },
      orden: ord == null ? null : [for (final e in ord as List) e as String],
      sign: o['sign'] as String?,
      kind: o['kind'] as String?,
      pick: o['pick'] as String?,
      alias: o['alias'] as Map<String, dynamic>?,
      mudo: jsTruthy(o['mudo']),
      ayuda: o['ayuda'] as String?,
    );
  }

  final bool loose, lock, mudo;
  final Map<String, String>? voces;
  final List<String>? orden;
  final Turno? turno;
  final String? sign, kind, pick, ayuda;
  final Map<String, dynamic>? alias;

  /// A decision's round: the lines said since its `dots` step, said again in order when he waits (null or one line:
  /// the `line` alone, as before).
  final List<String>? ronda;
}

/// The targets of a marked clip (a `tu_turno` entry): a word and the forms that count.
typedef Target = ({String palabra, List<String> formas});

/// A speaking turn waiting inside an ask or an elige (juego.js: `turno`).
class Turno {
  Turno.ask(this.id, this.T)
    : kind = 'ask',
      ids = const [],
      ops = const [],
      Ts = const {};
  Turno.elige(this.ids, this.ops, this.Ts)
    : kind = 'elige',
      id = null,
      T = const [];

  final String kind;
  final String? id;
  final List<Target> T;
  final List<String> ids, ops;
  final Map<String, List<Target>> Ts;
}

/// What speaking turns keep (juego.js: `HAB`).
class Hab {
  /// Turns this play.
  int n = 0;

  /// The clips that have been a turn this play.
  Set<String> hechos = {};

  /// The mic's state: "", dead, ready, listening, processing, ok.
  String est = '';

  /// Where the turn's bubble sits, decided once for the turn: "", "coqui" or "mic".
  String q = '';
  HabAttempt? cur;
  SpeechTurn? rec;

  /// An index into the stub's results.
  int si = 0;

  /// A turn has used the mic: clips then get a time limit.
  bool guard = false;
  List<Map<String, dynamic>> log = [];

  /// The stub's timers.
  List<int> t = [];
}

/// One attempt at a turn (juego.js: `C`).
class HabAttempt {
  HabAttempt(this.res);

  final Completer<HabResult> res;
  int? idle;
  bool listo = false;
}

/// What an attempt gave (juego.js: `{alts, err, ms}` or `{cancel: 1}`).
class HabResult {
  HabResult({this.alts, this.err = '', this.ms = 0, this.cancel = false});

  final List<String>? alts;
  final String err;
  final int ms;
  final bool cancel;
}

/// The words of a line, split as the old page splits them (juego.js: `partes`).
typedef Partes = ({String? cap, String? quien, String? bub, String all});
